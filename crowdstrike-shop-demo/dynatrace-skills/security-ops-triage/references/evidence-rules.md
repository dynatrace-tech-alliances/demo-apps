# Evidence rules

## What this adds

The rules that decide whether a security finding explains an application issue, so the answer never
blames security on unrelated findings.

## Details

- Analyze only the most recent burst of the issue unless the user asks for more.
- The pods that matter are the pods that served the failing requests (spans with a failed request,
  grouped by `k8s.pod.name` and `k8s.pod.uid`). For a security start, they are the pods hit by the finding.
- A security link needs a CrowdStrike finding on one of those pods (matched by container ID, see
  [Security findings](security-findings.md)), from 10 minutes before the burst started until it ended.
  Pad the end by 5 minutes.
- Findings on other pods, namespaces, nodes or earlier bursts are NOT evidence, even if the same rule
  fired. Do not count, name or list them. At most add one line: "older activity on other pods, not linked".
- Only findings count. Process and command lines are detail of a finding. Cleanup commands (deleting
  a file) are never evidence.
- A finding with no pod match is "node-level, not linked to a pod". Never use it to claim a cause.
- No finding on the serving pods: type PERFORMANCE/APP, owner SRE, "no link found". Use the
  Dynatrace evidence for the cause (CPU saturation, restarts, eviction, slow downstream service).
  Never stop at a bare "no link found". State the security result as: "No security risk found in the
  ingested CrowdStrike detections for these pods. Correlation alerts and raw sensor events are not
  visible in Dynatrace, so check the CrowdStrike console to rule out a lower-severity alert."
- A finding on a pod with no application symptom: SECURITY, no application impact yet, owner App Sec.
- Use `finding.time.created` (when CrowdStrike created the finding), not `timestamp` (when Dynatrace
  stored it, about a minute or more later), to compare with the start of the failures.
- Link wording: "plausible cause" (finding on a serving pod, created before the burst or up to 2
  minutes after it began, because CrowdStrike detections lag the event by about a minute),
  "correlated in time" (on a serving pod, created more than 2 minutes after the burst began),
  "no link found". Never claim a cause without evidence. Use the same wording every time for the same facts.
- The user's window applies to every lookup.

## Examples

- Failures came from pod A; a High finding sits on pod A 4 minutes before, or was created 1 minute
  after the failures began: SECURITY (likely), with application impact; "plausible cause".
- Failures came from pod A; the only findings are on pod B on the same node: PERFORMANCE/APP, owner
  SRE, "no link found".
- A High finding on pod C, and pod C serves no failing requests: SECURITY, no application impact yet.

## When this does not apply

- Pure inventory questions ("list findings by rule") with no issue to explain.
