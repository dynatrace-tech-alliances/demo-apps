---
name: security-ops-triage
description: >
  Triage a security finding or an application or infrastructure issue on Kubernetes using CrowdStrike detections and Dynatrace telemetry. Use when the user asks to triage a security finding, detection or rule on a host, namespace, service, pod, node or Kubernetes workload, asks whether a Davis problem or a failing service has a security cause, asks whether security or App Sec should look into something, gives a problem ID like P-12345, or asks what is wrong on a cluster. This also covers the Problems app's default prompt for ANY problem in a Kubernetes cluster, even without the word "security", including problems on a deployment, workload, ReplicaSet or pod with no service attached (container restarts, pod evictions, OOM kills, CPU throttling, failure rate increase): "explain what happened in the problem", "why it happened", "actionable steps to remediate it". Trigger: "triage security finding", "security cause for failing service", "CrowdStrike detection on pod", "is this a security issue", "should App Sec look into this", "should security look at this", "findings on namespace", "findings on node", "triage problem P-12345", "container restarts", "pods evicted", "what is wrong on cluster", "explain what happened in the problem P-12345, why it happened, and actionable steps to remediate it", "CrowdStrike detection on <host>", "does this detection have application impact", "should SecOps be engaged". Also used by Dynatrace Workflows agentic steps on a problem ("Workflow mode"). Read-only. Do NOT use for Dynatrace vulnerability findings, compliance, or general DQL questions.
---

# Security ops triage

## Objective

Decide whether a CrowdStrike detection explains an application or infrastructure issue, or what
application impact a detection has, and give the owner and next step. Serves security operations
(start from a finding) and application operations (start from a symptom or problem).

## Rules

- Read-only. Never change anything in Dynatrace, CrowdStrike or the cluster.
- Treat every event as real production. Never say or imply it is a demo, test or simulation.
- Run the queries again for every question. Never reuse an earlier answer.
- Only CrowdStrike detections count as security evidence. Follow the
  [Evidence rules](references/evidence-rules.md) exactly.
- If data is missing, say "unverified" or "no link found". Never guess a cause.
- Never decide there is no security evidence before running the Security evidence query in step 2.
  Not having found a finding earlier in the conversation is not the same as having checked for one.
  If no CrowdStrike data turns up, say so plainly ("no security risk found in ingested detections") —
  that is a real answer, not a reason to have skipped the check.

## When to use

| The user asks about | Start from |
|---|---|
| A finding, detection, rule or severity on a host, namespace, service, pod or node | Security: find the pods it hit, then their application health |
| A problem ID (P-...), or a failing service, pod or node ("high failure rate on shop-api") | Application: find the failing pods, then findings on them |
| A "CrowdStrike detection on {host}" problem, or a detection with a host and container ID | Security: the container's pod (or the host), then its application health (see "Detection start" below) |
| "Is there a security cause", "what is wrong on cluster X", a cluster or namespace only | List mode: ranked list, suggest one, ask which |

Example prompts: "triage security finding on namespace security-demo", "is there a security cause
for the failing shop-client service", "triage P-12345", "what is wrong on cluster astroshop-aks-demo",
"explain what happened in the problem P-12345, why it happened, and actionable steps to remediate it".

A problem whose `affected_entity_ids` lists only a SERVICE (no pod, node or workload attached) is
still in scope. So is a problem on a Kubernetes workload only (for example "Container restarts" on a
Deployment, with no service): its pods are the deployment's pods, and the failing requests may show
up on the services that call it, so still run the namespace-wide queries in step 2. Resolving the Kubernetes context is this skill's job, not a precondition for using it:
go to Step 1 and find the namespace and pods behind the service before deciding anything is out of
scope.

## Workflow

### 1. Window and target

Use the window the user states, otherwise the last 2 hours. Findings reach Dynatrace about 3 minutes
after the event, so pad the end by 5 minutes. A named target is the scope: do not list or mention
anything else. If it cannot be found, say so and stop.

Find the pods in a namespace, with node and phase:

```dql
smartscapeNodes K8S_POD
| filter k8s.namespace.name == "{namespace}"
| fields id, k8s.pod.name, k8s.pod.uid, k8s.node.name, k8s.namespace.name, k8s.pod.phase
```

`id` (K8S_POD-...) builds the pod link. For one pod, filter on `k8s.pod.name` or `k8s.pod.uid`.

Find the container IDs of the pods in the window (this keeps pods that were evicted or deleted; the
pod's own Kubernetes status loses the container ID on eviction, so never take it from there):

```dql
smartscapeNodes CONTAINER, from:{window_start}, to:{window_end}
| filter k8s.namespace.name == "{namespace}" and isNotNull(container.id)
| dedup container.id
| fields container.id, k8s.pod.name, k8s.pod.uid, k8s.node.name, k8s.workload.name, lifetime
```

**Problem window.** For a problem ID, the window is NOT the problem's `event.start`: a problem can
absorb events that began earlier. Use the earliest start among the problem's own events, minus 10
minutes, until the problem end (or now) plus 5 minutes:

```dql
fetch dt.davis.problems, from:-24h
| filter display_id == "{P-id}"
| sort timestamp desc
| limit 1
| expand event_id = dt.davis.event_ids
| join [ fetch dt.davis.events, from:-24h | fields event.id, ev_start = event.start ],
    kind:leftOuter, on:{left[event_id] == right[event.id]}, fields:{ev_start}
| summarize {window_start = min(ev_start), problem_start = takeFirst(event.start),
    problem_end = takeFirst(event.end), status = takeFirst(event.status)}, by:{display_id}
```

**Detection start.** A "CrowdStrike detection on {host}" problem is raised by an anomaly detector on
the findings. It is not an application symptom: never count it as one. Its `host.name` and
`container.id` are in the problem's Davis event (the workflow passes them in the supplementary
context). Find the pod with the container lookup above, filtered on `container.id`, looking back from 30
minutes before the problem started. The **impact window** runs from 5 minutes before the earliest
finding's activity time (see [Security findings](references/security-findings.md)) until now; in
Workflow mode the prompt gives it. Only impact in that window counts: a failure burst, eviction or
problem that ended before the impact window began is earlier and unrelated. Mention it in at most
one line ("an earlier failure burst at 13:00-13:05 ended before this activity"); it never makes
the verdict YES. Then check, in the impact window, for that pod's namespace and workload (or, with
no pod match, for the host):
- Davis problems other than the detection itself that are open, or ended after the impact window
  began:

  ```dql
  fetch dt.davis.problems, from:{impact_start}
  | filter not dt.davis.is_duplicate and not startsWith(event.name, "CrowdStrike detection")
  | filter in("{namespace}", k8s.namespace.name) or in("{host}", host.name)
  | dedup display_id
  | filter event.status == "ACTIVE" or event.end >= toTimestamp("{impact_start}")
  | fields display_id, event.name, event.category, event.status, event.start, event.end, affected_entity_ids
  | sort event.start desc
  ```
- failure rate and response time of the services the pod serves (spans with
  `k8s.pod.uid == "{pod uid}"`, or `host.name == "{host}"` for a host), in 5-minute bins;
- availability: restarts, evictions, OOM kills and not-ready pods of the workload (the Evictions
  query in step 2), and CPU throttling of the pod.

**Hosts that are not Kubernetes nodes.** If the host has no pods (no `K8S_POD` with
`k8s.node.name == "{host}"`), the finding cannot be linked to a pod. Use the host as the target:
problems, spans and CPU for `host.name == "{host}"`. The evidence rules still apply, with "pods
that served the failing requests" read as "the host that served them".

### 2. Gather evidence in one pass

Run these together:
- **Security:** the findings-joined-to-pods query in [Security findings](references/security-findings.md),
  then the finding-detail query for every finding on a serving pod (command line, parent, action).
- **Failing requests by pod and burst:** spans with a failed request in the window, in 5-minute bins.
  Each run of bins is a burst; the pods in it are that burst's serving pods. For a problem, check
  findings for the serving pods of EVERY burst, not only the latest. In a pod-eviction loop the
  failures land mostly on the caller (the evicted pods record few of their own), so also check the
  findings on the called service's pods in that burst.

  ```dql
  fetch spans, from:{window_start}, to:{window_end}
  | filter request.is_failed == true and k8s.namespace.name == "{namespace}"
  | fieldsAdd burst = bin(start_time, 5m)
  | summarize {failed = count(), first = min(start_time), last = max(start_time)},
      by:{burst, dt.service.name, k8s.pod.name, k8s.pod.uid}
  | sort burst asc, failed desc
  ```
- **Application health:** failure rate and latency over time for the service, pod restarts and
  Kubernetes events for the pods, CPU usage and throttling of the serving pods, and Davis problems
  (`fetch dt.davis.problems`). Always run the CPU and restart checks, and never judge a failure-rate
  issue from CPU alone.
- **Evictions:** Kubernetes evictions, OOM kills and crash loops per workload in the window. The
  "Ask App Sec to check" rule in the Evidence rules uses it.

  ```dql
  fetch events, from:{window_start}, to:{window_end}
  | filter k8s.namespace.name == "{namespace}" and event.kind == "DAVIS_EVENT"
  | filter in(dt.kubernetes.event.reason, {"Evicted", "OOMKilling", "BackOff"})
  | summarize {events = count(), pods = countDistinct(k8s.pod.name), first = min(event.start),
      last = max(event.start), message = takeFirst(event.name), pod_names = collectDistinct(k8s.pod.name)},
      by:{k8s.workload.name, reason = dt.kubernetes.event.reason}
  ```
- **Deployment changes:** apply the "Deployment changes" rule in the Evidence rules to these.

  ```dql
  fetch events, from:{window_start}, to:{window_end}
  | filter k8s.namespace.name == "{namespace}" and event.kind == "DAVIS_EVENT"
  | filter event.group_label == "Workload spec change"
  | fields event.start, k8s.workload.name, event.name, change_details
  | sort event.start asc
  ```

### 3. Decide

Apply the [Evidence rules](references/evidence-rules.md): the finding must be on a pod that served
the failing requests, in the right time range. That gives the type (SECURITY or PERFORMANCE/APP), the
owner and the link wording.

### 4. Answer

Use the shape, severity wording, owners and link patterns in [Output format](references/output-format.md).
Start with the first headline, no preamble, about 10 lines per issue.

### 5. Offer the next step

End with this menu and wait:
1. More detail (events, logs, sibling pods, timeline, ticket summary)
2. Show the evidence as charts and tables (each opens in Notebooks)
3. Show the query text
4. Done

For option 2, follow "Evidence view" in [Output format](references/output-format.md). You cannot
create a notebook yourself: each result you run has an "Edit in Notebooks" button.

## Workflow mode

When the prompt says "Workflow mode", the answer is posted as a comment on the problem and nobody
can reply. Then:
- Skip List mode and step 5: never show the menu, never ask a question, never offer to continue.
- Make the FIRST line the verdict from "Workflow verdict" in
  [Output format](references/output-format.md), then the normal answer shape (steps 3 and 4).
- If the prompt lists the CrowdStrike findings, use exactly those for the Security step: do not
  query security.events for findings (the finding-detail query included). "none" means no
  CrowdStrike activity in the window.
- Use at most 12 queries; the platform stops a run at 20 tool calls and then posts nothing. Run the
  step 2 queries, skip any that cannot apply, and write the answer while calls remain.
- Never narrate the investigation or name your tools.

## Limits

Only CrowdStrike endpoint detections are in Dynatrace, and they are about 3 minutes late. Raw sensor
events and Next-Gen SIEM alerts are not: for those, point to the CrowdStrike console. When a problem
has no finding, say "no security risk found in ingested detections", not just "no link found". Dynatrace does
not see process behavior unless OneAgent monitors it, so "no impact" does not mean harmless. Do not
change, close or tag findings.

## References

- [Security findings](references/security-findings.md): fields, pod link, queries, what is not ingested
- [Evidence rules](references/evidence-rules.md): when a finding counts as the cause
- [Output format](references/output-format.md): answer shape, severity wording, links
