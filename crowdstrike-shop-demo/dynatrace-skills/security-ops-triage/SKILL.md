---
name: security-ops-triage
description: >
  Triage a security finding or an application issue on Kubernetes using CrowdStrike detections and Dynatrace telemetry. Use when the user asks to triage a security finding, detection or rule on a host, namespace, service, pod or node, asks whether a Davis problem or a failing service has a security cause, gives a problem ID like P-12345, or asks what is wrong on a cluster. This also covers the Problems app's default prompt for any problem on a host, namespace, service, pod or node, even without the word "security": "explain what happened in the problem", "why it happened", "actionable steps to remediate it". Trigger: "triage security finding", "security cause for failing service", "CrowdStrike detection on pod", "is this a security issue", "findings on namespace", "findings on node", "triage problem P-12345", "what is wrong on cluster", "explain what happened in the problem P-12345, why it happened, and actionable steps to remediate it". Read-only. Do NOT use for Dynatrace vulnerability findings, compliance, or general DQL questions.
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
| "Is there a security cause", "what is wrong on cluster X", a cluster or namespace only | List mode: ranked list, suggest one, ask which |

Example prompts: "triage security finding on namespace security-demo", "is there a security cause
for the failing shop-client service", "triage P-12345", "what is wrong on cluster astroshop-aks-demo",
"explain what happened in the problem P-12345, why it happened, and actionable steps to remediate it".

A problem whose `affected_entity_ids` lists only a SERVICE (no pod, node or workload attached) is
still in scope. Resolving the Kubernetes context is this skill's job, not a precondition for using it:
go to Step 1 and find the namespace and pods behind the service before deciding anything is out of
scope.

## Workflow

### 1. Window and target

Use the window the user states, otherwise the last 2 hours. Findings reach Dynatrace about 3 minutes
after the event, so pad the end by 5 minutes. A named target is the scope: do not list or mention
anything else. If it cannot be found, say so and stop.

Find the pods in a namespace, with node and container ID (pods that already ended are included):

```dql
smartscapeNodes K8S_POD
| filter k8s.namespace.name == "{namespace}"
| fieldsAdd obj = parse(k8s.object, "JSON:o")
| fieldsAdd cs = obj[status][containerStatuses]
| expand cs
| fieldsAdd container_id = replaceString(toString(cs[containerID]), "containerd://", "")
| fields id, k8s.pod.name, k8s.pod.uid, k8s.node.name, k8s.namespace.name, k8s.pod.phase, container_id
```

`id` (K8S_POD-...) builds the pod link. For one pod, filter on `k8s.pod.name` or `k8s.pod.uid`.

### 2. Gather evidence in one pass

Run these together:
- **Security:** the findings-joined-to-pods query in [Security findings](references/security-findings.md),
  then the finding-detail query for every finding on a serving pod (command line, parent, action).
- **Failing requests by pod:** spans with a failed request, grouped by `k8s.pod.name` and `k8s.pod.uid`,
  for the service or workload in the window.
- **Application health:** failure rate and latency over time for the service, pod restarts and
  Kubernetes events for the pods, CPU usage and throttling of the serving pods, and Davis problems
  (`fetch dt.davis.problems`). Always run the CPU and restart checks, and never judge a failure-rate
  issue from CPU alone.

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
2. Open the queries in a notebook (use "Edit in Notebooks" on a result)
3. Done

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
