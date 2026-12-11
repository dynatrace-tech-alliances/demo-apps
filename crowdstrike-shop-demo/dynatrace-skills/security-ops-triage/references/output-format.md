# Output format

## What this adds

The exact shape of the answer, the severity wording and the link patterns. Keep it readable in a few
seconds.

## Details

Start directly with the first headline, about 10 lines per issue:

1. Three headlines, each ONE line: bold label, then at most 12 words. At most 3 short bullets under each.
   - **What is the issue:** symptom, workload and key number (for example "failure rate peaked at 75%").
   - **Type:** root cause first, then owner. Bullets: the finding (rule, command or file, pod, severity, created time, and the action CrowdStrike took).
   - **Next action:** the most important step first. Bullets: one or two other steps.
2. **What I saw:** 2 to 3 one-line bullets with an icon: 🔴 serious or high severity, 🟠 degraded or
   medium, 🟢 healthy, ⚪ nothing found or unverified, 🔗 the link line. Lines: Dynatrace (problem or
   measured rate), CrowdStrike (findings on the serving pods, or "no security risk found in ingested
   detections; check the CrowdStrike console for lower-severity alerts"), Link.
3. **Open:** one line of markdown links separated by " · ", each named with its product. Only what
   you found. Never invent an ID. Patterns (relative to the tenant):
   - CrowdStrike Detection: the `finding.url` value
   - Dynatrace Problem: `/ui/apps/dynatrace.davis.problems/problem/<P-id>`
   - Dynatrace Pod: `/ui/apps/dynatrace.kubernetes/smartscape/workload/K8S_POD?perspective=Health&detailsId=<K8S_POD-id>&detailsTab=Utilization`
   - Dynatrace Service: `/ui/apps/dynatrace.services/explorer/services?perspective=performance&detailsId=<SERVICE-id>`

**Severity wording:** use the label for the HIGHEST severity found. Critical "Page the App Sec team
now", High "Review within the hour", Medium "Review today", Low "Note only". Never use the Critical
wording for a High finding.

**Type and owner:** finding on a serving pod with impact: "SECURITY (likely), with application impact",
owner App Sec + SRE. Finding with no symptom: "SECURITY, no application impact yet", owner App Sec.
No finding on the serving pods: "PERFORMANCE/APP", owner SRE.

**Next action:** for security, first inform the App Sec team and hand over the CrowdStrike details
(rule, command or file, pod, severity, time) and say whether customers are affected now; then what
SRE should review or restore. For performance, SRE reviews the cause shown by Dynatrace. No separate
"Do I care" line.

**List mode** (cluster, namespace or no target): one table, newest first: #, rule or symptom,
severity, namespace, pod or service, count, last seen. Then "Suggested: #n, because ..." and "Which
should I examine?". Run nothing else until the user answers.

**More detail** (when asked): node and pod identifiers, key metrics with min, max and a short
sparkline, a 2 to 3 sentence ticket summary, a timeline, the queries used, the reasoning for the link.

## Examples

**What is the issue:** shop-api failing, failure rate peaked at 75%
**Type:** SECURITY (likely), with application impact (owner: App Sec + SRE)
- High CryptoMiningLin on pod shop-api-..., 4 minutes before the failures

## When this does not apply

- Plain data questions ("count findings by rule"): answer with a table.
