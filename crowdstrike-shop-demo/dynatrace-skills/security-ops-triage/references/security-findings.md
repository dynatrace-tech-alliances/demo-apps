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

**Pod link.** Findings have no pod field. The container ID is in the raw JSON in
`event.original_content` (field `container_id`). It equals the pod's container ID in
`smartscapeNodes K8S_POD` (`status.containerStatuses[].containerID` without `containerd://`).
This also works for pods that already ended.

Findings joined to pods (add one filter line after the join: namespace, pod or node):

```dql
fetch security.events, from:-2h
| filter event.provider == "CrowdStrike" and event.type == "DETECTION_FINDING"
| fieldsAdd container_id = toString(parse(event.original_content, "JSON:c")[container_id])
| summarize {findings = count(), latest = max(timestamp), created = min(finding.time.created), link = takeLast(finding.url)},
    by:{rule.name, finding.severity, host.name, container_id}
| join [
    smartscapeNodes K8S_POD
    | fieldsAdd obj = parse(k8s.object, "JSON:o")
    | fieldsAdd cs = obj[status][containerStatuses]
    | expand cs
    | fieldsAdd container_id = replaceString(toString(cs[containerID]), "containerd://", "")
    | fields container_id, k8s.pod.name, k8s.pod.uid, k8s.namespace.name
  ], kind:leftOuter, on:{container_id}, fields:{k8s.pod.name, k8s.pod.uid, k8s.namespace.name}
| filter k8s.namespace.name == "{namespace}"
| fieldsAdd severity_rank = if(finding.severity == "Critical", 4, else: if(finding.severity == "High", 3, else: if(finding.severity == "Medium", 2, else: 1)))
| sort severity_rank desc, latest desc
| fields rule.name, finding.severity, k8s.namespace.name, k8s.pod.name, host.name, findings, created, latest, link
```

With `kind:leftOuter`, findings that match no pod keep an empty pod: call them "node-level, not
linked to a pod". To start from a node with no pod known, use the same `fetch` and `filter`, then
`summarize` by `rule.name, finding.severity` where `host.name == "{node}"`.

Finding detail (command, parent, action, MITRE). Run it for every finding on a serving pod:

```dql
fetch security.events, from:-2h
| filter event.provider == "CrowdStrike" and event.type == "DETECTION_FINDING" and host.name == "{node}"
| sort timestamp desc
| fields finding.time.created, rule.name, finding.severity, detection.action, process.command_line, process.parent.command_line, threat.attack.tactic.names, threat.attack.technique.names, finding.url
| limit 10
```

`detection.action` tells whether CrowdStrike only detected ("Detection") or also stopped the
process ("Prevention, process killed"). A killed process does not mean the application impact stopped:
check what is still running or consuming CPU on the pod.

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
