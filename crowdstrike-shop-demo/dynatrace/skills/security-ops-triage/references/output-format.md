# Output format

## What this adds

The exact shape of the answer, the severity wording and the link patterns. Keep it readable in a few
seconds.

## Details

These rules hold in every answer shape, including the Problems app prompt ("explain what happened,
why it happened, and actionable steps"): when you use its headings, keep the type, owner, step order,
security wording and Open-line rules below. Never name or link findings that are not on the target's
pods (see [Evidence rules](evidence-rules.md)).

Start directly with the first headline, about 8 lines per issue. Say each fact once: the finding and
the numbers live in the **What I saw** bullets, so the headlines stay bare.

1. Three headlines, each ONE line, bold label then at most 12 words, NO bullets under them:
   - **What is the issue:** symptom, workload and key number (for example "failure rate peaked at 75%").
   - **Type:** root cause first, then owner.
   - **Next action:** the single most important step (its fuller detail goes in the Next-action rules below).
2. **What I saw:** 2 to 3 one-line bullets with an icon: 🔴 serious or high severity, 🟠 degraded or
   medium, 🟢 healthy, ⚪ nothing found or unverified, 🔗 the link line. One Dynatrace line (problem or
   measured rate), one CrowdStrike line (the finding on a serving pod: rule, pod, severity, activity
   time and the action CrowdStrike took — or "no security risk found in ingested detections; check the
   CrowdStrike console for lower-severity alerts"), and the Link line.
3. **Open:** one line of markdown links separated by " · ", each named with its product. Only what
   you found. Never invent an ID. Only the target's problem, services and pods, and findings on those
   pods. Every Dynatrace link must be a full URL that starts with `__DT_TENANT_URL__`. Never write a
   link that starts with `/`: a relative link opens inside the Assist frame and breaks. Patterns:
   - CrowdStrike Detection: the `finding.url` value (only for a finding on the target's pods)
   - Dynatrace Problem: `__DT_TENANT_URL__/ui/apps/dynatrace.davis.problems/problem/<P-id>`
   - Dynatrace Pod: `__DT_TENANT_URL__/ui/apps/dynatrace.kubernetes/smartscape/workload/K8S_POD?perspective=Health&detailsId=<K8S_POD-id>&detailsTab=Utilization`
   - Dynatrace Service: `__DT_TENANT_URL__/ui/apps/dynatrace.services/explorer/services?perspective=performance&detailsId=<SERVICE-id>`

**Workflow verdict** (Workflow mode only, first line, bold, exactly one of these):
- Starting from a problem (is SecOps needed?):
  - `**SecOps: ENGAGE**`: a finding on a serving pod ("SECURITY (likely), with application impact").
  - `**SecOps: CHECK**`: the "Ask App Sec to check" rule applies.
  - `**SecOps: NOT NEEDED**`: no finding on the serving pods ("PERFORMANCE/APP", owner SRE). Still
    add the "check the CrowdStrike console" line from the Evidence rules.
- Starting from a CrowdStrike detection (is the application affected?):
  - `**App impact: YES**`: a problem, raised failure rate or latency, or restarts, evictions or
    not-ready pods on the finding's pod, workload or host in the impact window (from 5 minutes
    before the earliest finding's activity time). Impact that ended before it does not count.
  - `**App impact: NO**`: none of those ("SECURITY, no application impact yet", owner App Sec),
    even when the pod failed or was evicted earlier.
  - `**App impact: UNVERIFIED**`: Dynatrace has no telemetry for the pod or host.
After the verdict, one line of at most 15 words saying why, then the normal answer shape.

**Severity wording:** use the label for the HIGHEST severity found. Critical "Page the App Sec team
now", High "Review within the hour", Medium "Review today", Low "Note only". Never use the Critical
wording for a High finding.

**Type and owner:** finding on a serving pod with impact: "SECURITY (likely), with application impact",
owner App Sec + SRE. Finding with no symptom: "SECURITY, no application impact yet", owner App Sec.
No finding on the serving pods: "PERFORMANCE/APP", owner SRE. When the "Ask App Sec to check" rule in
the [Evidence rules](evidence-rules.md) applies: "PERFORMANCE/APP", owner "SRE, App Sec to check".

**Next action:** for security, first inform the App Sec team and hand over the CrowdStrike details
(rule, command or file, pod, severity, time) and say whether customers are affected now; then what
SRE should review or restore. When the finding's command started through a container exec (see
[Security findings](security-findings.md)), add the Kubernetes audit log check for `pods/exec`.
When a problem holds several bursts, give one short block per burst, the most serious first. For performance, SRE reviews the cause shown by Dynatrace. When "App Sec to check" applies, the
first next action is: "Ask App Sec to check CrowdStrike Falcon for lower-severity alerts (for example
a file written or run from /tmp, or container drift) on host <node name> between <start> and <end>
(UTC), for containers <container IDs, first 12 characters> (<workload> pods in <namespace>).
Dynatrace does not receive those alerts." Falcon identifies the Kubernetes node as the host and does
not filter by pod name, so give the node name(s) and container IDs. Take the container IDs from the
container lookup query in SKILL.md step 1 (evicted pods are included), but ONLY for the pods in
`pod_names` of the Evictions query for this burst. Never list containers of pods from other bursts or
earlier days. Skip pods with no container ID (evicted before the container
started). List at most 5 container IDs, and add "and N more" if there are more. Then the SRE step (what filled the disk, the storage limit). No separate "Do I care" line.

**List mode** (cluster, namespace or no target): one table, newest first: #, rule or symptom,
severity, namespace, pod or service, count, last seen. Then "Suggested: #n, because ..." and "Which
should I examine?". Run nothing else until the user answers.

**Follow-up** (when asked): the query text is the queries you ran, short lines with the window and
namespace filled in. More detail is node and pod identifiers, key metrics with min and max, a 2 to 3
sentence ticket summary, a timeline, and the reasoning for the link. Give only what was asked.

## Examples

**What is the issue:** shop-api checkouts failing, failure rate peaked at 75%
**Type:** SECURITY (likely), with application impact — App Sec + SRE
**Next action:** App Sec reviews the miner on shop-api; SRE confirms checkout recovery
🔴 Dynatrace: P-123 failure-rate problem on shop-api, 75% peak, CPU pinned
🔴 CrowdStrike: High CryptoMiningLin on shop-api-bqvvh, ran 13:49:58 — plausible cause
🔗 Open: [Problem](…) · [Pod](…) · [Falcon detection](…)

## When this does not apply

- Plain data questions ("count findings by rule"): answer with a table.
