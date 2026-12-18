# Security findings

## What this adds

How CrowdStrike detections appear in Dynatrace, how to link a finding to a pod, and what is not
available. Read this before writing a security query.

## Details

**Source.** The CrowdStrike extension writes findings to `security.events` with
`event.provider == "CrowdStrike"` and `event.type == "DETECTION_FINDING"`. Only endpoint
detections (`crowdstrike.type == "ldt"`) are ingested, about 3 minutes after the event.

**Fields.** `rule.name`, `finding.severity` (Critical, High, Medium, Low), `finding.url` (link to
the CrowdStrike console), `finding.id`, `finding.time.created`, `host.name` (the node name),
`process.command_line`, `process.parent.command_line`, `threat.attack.tactic.names`,
`threat.attack.technique.names`, `detection.action`, `crowdstrike.agent_id`.
Severity mapping: 80-100 Critical, 60-79 High, 40-59 Medium, 20-39 Low.

**Activity time.** `finding.time.created` is when CrowdStrike created the detection, which can be 1
to 8 minutes after the command ran. The time the command ran is `timestamp` in the raw JSON in
`event.original_content`. Call it the activity time, and use it to compare with the failures. Use
`finding.time.created` only when the activity time is missing.

**Pod link.** Findings have no pod field. The container ID is in the raw JSON in
`event.original_content` (field `container_id`). Match it to `container.id` of
`smartscapeNodes CONTAINER` queried with the window: those nodes keep the pod name after the pod was
evicted or deleted. Never match on the pod's `k8s.object` container statuses: Kubernetes clears the
container ID there when a pod is evicted, so the link is lost.

Findings joined to pods (add one filter line after the join: namespace, pod or node):

```dql
fetch security.events, from:{window_start}, to:{window_end}
| filter event.provider == "CrowdStrike" and event.type == "DETECTION_FINDING"
| fieldsAdd raw = parse(event.original_content, "JSON:c")
| fieldsAdd container_id = toString(raw[container_id]),
    activity_time = coalesce(toTimestamp(toString(raw[timestamp])), finding.time.created)
| summarize {findings = count(), activity = min(activity_time), created = min(finding.time.created),
    latest = max(timestamp), link = takeLast(finding.url)},
    by:{rule.name, finding.severity, host.name, container_id}
| join [
    smartscapeNodes CONTAINER, from:{window_start}, to:{window_end}
    | filter isNotNull(container.id)
    | dedup container.id
    | fields container_id = container.id, k8s.pod.name, k8s.pod.uid, k8s.namespace.name, k8s.workload.name
  ], kind:leftOuter, on:{container_id},
    fields:{k8s.pod.name, k8s.pod.uid, k8s.namespace.name, k8s.workload.name}
| filter k8s.namespace.name == "{namespace}"
| fieldsAdd severity_rank = if(finding.severity == "Critical", 4, else: if(finding.severity == "High", 3, else: if(finding.severity == "Medium", 2, else: 1)))
| sort severity_rank desc, activity asc
| fields rule.name, finding.severity, k8s.namespace.name, k8s.pod.name, host.name, container_id,
    findings, activity, created, link
```

With `kind:leftOuter`, findings that match no pod keep an empty pod: call them "node-level, not
linked to a pod". To start from a node with no pod known, use the same `fetch` and `filter`, then
`summarize` by `rule.name, finding.severity` where `host.name == "{node}"`.

Finding detail (command, parent, action, MITRE). Run it for every finding on a serving pod:

```dql
fetch security.events, from:{window_start}, to:{window_end}
| filter event.provider == "CrowdStrike" and event.type == "DETECTION_FINDING" and host.name == "{node}"
| fieldsAdd raw = parse(event.original_content, "JSON:c")
| fieldsAdd activity = coalesce(toTimestamp(toString(raw[timestamp])), finding.time.created)
| fieldsAdd grandparent = toString(raw[grandparent_details][cmdline])
| fieldsAdd started_by_exec = contains(grandparent, "runc") and contains(grandparent, " exec ")
| sort timestamp desc
| fields activity, finding.time.created, rule.name, finding.severity, detection.action, process.command_line, process.parent.command_line, started_by_exec, threat.attack.tactic.names, threat.attack.technique.names, finding.url
| limit 10
```

`detection.action` tells whether CrowdStrike only detected ("Detection") or also stopped the
process ("Prevention, process killed"). A killed process does not mean the application impact stopped:
check what is still running or consuming CPU on the pod.

**How the command started.** `started_by_exec` is true when the parent is `runc init` and the
grandparent is a `runc ... exec` call. That means the command was started inside the running container
through the container runtime's exec, which is what `kubectl exec` does, and not by the application's
own processes. Before saying so, check that the pod has no `exec`-type liveness, readiness or startup
probe running that command (probes also use runc exec). If it is an exec, say "started through a
container exec (for example `kubectl exec`), not by the application", and add to the next action:
"Check the Kubernetes audit log for `pods/exec` on <pod> around <time> to find who ran it." This is
detail of the finding, not separate evidence: it never creates a security link on its own.

**Not available.** Raw sensor and process events, Next-Gen SIEM correlation alerts (for example a
Medium alert about a file executed from /tmp) and informational cloud alerts are not in Dynatrace.
"No finding" does not prove nothing happened in CrowdStrike. Say "check this in the CrowdStrike
console" and give the Falcon link from a finding. Findings can still be arriving when a symptom is
under 5 minutes old: say "findings may still be arriving".

## Examples

- `rule.name` CryptoMiningLin, `finding.severity` High, tactic "Impact". `finding.url` becomes the
  "CrowdStrike Detection" link in the answer.
- "Triage findings on namespace shop": run the join with the namespace filter, then check the
  application health of the pods that have a finding.

## When this does not apply

- Dynatrace's own vulnerability findings (`event.provider == "Dynatrace"`).
