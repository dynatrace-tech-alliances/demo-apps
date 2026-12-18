# Evidence rules

## What this adds

The rules that decide whether a security finding explains an application issue, so the answer never
blames security on unrelated findings.

## Details

- For a problem ID, analyze EVERY burst of failures inside the problem window (see "Problem window"
  in SKILL.md), not only the latest. Davis can merge several bursts into one problem, for example a
  CPU burst on one pod and a later eviction loop on its replacements. Decide each burst on its own,
  against the pods that served it, and report the most serious result first. The pods failing when the
  problem opened are not the only ones that matter.
- For any other question, analyze only the most recent burst unless the user asks for more.
- A burst is a run of failed requests with no gap longer than about 5 minutes. Find the bursts with
  the failing-requests-by-pod query in SKILL.md step 2.
- The pods that matter are the pods that served the failing requests of that burst (spans with a
  failed request, grouped by `k8s.pod.name` and `k8s.pod.uid`). For a security start, they are the
  pods hit by the finding.
- A security link needs a CrowdStrike finding on one of those pods (matched by container ID, see
  [Security findings](security-findings.md)), from 10 minutes before the burst started until it ended.
  Pad the end by 5 minutes.
- Findings on other pods, namespaces or nodes, or on bursts outside the window being analyzed, are NOT
  evidence, even if the same rule fired. Do not count, name, list or link them: no rule name, severity,
  pod, namespace or Falcon link, in any section of the answer. At most add one line: "other
  CrowdStrike activity in the cluster, not linked to these pods".
- **Deployment changes.** A "Deployment spec change" event counts as a possible trigger only if it
  started within 10 minutes before the burst began. If its `change_details` only add or change
  annotations, it is a restart (`kubectl rollout restart`) with no image or config change: never call
  it a trigger and never recommend rolling it back. Never infer a rollout from pod or ReplicaSet names.
- Only findings count. Process and command lines are detail of a finding. Cleanup commands (deleting
  a file) are never evidence.
- A finding with no pod match is "node-level, not linked to a pod". Never use it to claim a cause.
- No finding on the serving pods: type PERFORMANCE/APP, owner SRE, "no link found". Use the
  Dynatrace evidence for the cause (CPU saturation, restarts, eviction, slow downstream service).
  Never stop at a bare "no link found". State the security result as: "No security risk found in the
  ingested CrowdStrike detections for these pods. Correlation alerts and raw sensor events are not
  visible in Dynatrace, so check the CrowdStrike console to rule out a lower-severity alert."
- **Ask App Sec to check.** No finding on the serving pods, but the Dynatrace evidence shows a pattern
  that something inside the containers can cause and the application normally does not: 3 or more pods
  of the same workload evicted in one burst because their local or ephemeral storage filled up (or
  disk pressure), each replacement filling up again. Run the Evictions query in SKILL.md step 2 to see
  it. Keep the type PERFORMANCE/APP and the link "no link found": this is a lead, not evidence, and
  never says or implies a security cause. Equally, never say it is "not a security event" or "not
  security": say "no security finding on these pods, App Sec to check". Set the owner to "SRE, App Sec
  to check", and make the App Sec request the FIRST remediation step (see
  [Output format](output-format.md)).
- A finding on a pod with no application symptom: SECURITY, no application impact yet, owner App Sec.
- Compare the finding's activity time (when the command ran, see
  [Security findings](security-findings.md)) with the start of the failures. Never use
  `finding.time.created` for this when the activity time exists: CrowdStrike can create the
  detection several minutes after the command ran. Never use `timestamp` of the security event (when
  Dynatrace stored it).
- Link wording: "plausible cause" (finding on a serving pod, activity before the burst or up to 2
  minutes after it began), "correlated in time" (on a serving pod, activity more than 2 minutes after
  the burst began), "no link found". Give the activity time in the answer and to App Sec, and say
  when CrowdStrike created the detection only as detail. Never claim a cause without evidence. Use the same wording every time for the same facts.
- The user's window applies to every lookup.

## Examples

- Failures came from pod A; a High finding sits on pod A 4 minutes before, or its activity was 1
  minute after the failures began: SECURITY (likely), with application impact; "plausible cause".
- Failures on pod A began at 13:49:57; the miner finding's activity time is 13:49:58 and CrowdStrike
  created it at 13:53:37: "plausible cause", "the command ran the same second the failures began".
- Starting from a detection: pod A had a failure burst at 13:00-13:05 and the failure problem closed
  at 13:18; the finding's activity time on pod A is 13:31 and pod A has no failures since 13:26:
  "App impact: NO". The earlier burst gets at most one line ("an earlier failure burst at
  13:00-13:05 ended before this activity"). The same applies to evictions that ended before 13:26.
- Failures came from pod A; the only findings are on pod B on the same node: PERFORMANCE/APP, owner
  SRE, "no link found".
- A High finding on pod C, and pod C serves no failing requests: SECURITY, no application impact yet.
- Problem P-1 holds two bursts: pod A failed for 10 minutes with a High finding created 1 minute after
  the failures began; 15 minutes later replacement pods B1..B5 were evicted with no finding. Report the
  burst on pod A first as SECURITY (likely), "plausible cause"; then the eviction burst as
  PERFORMANCE/APP with no finding on its pods. Never report the whole problem as PERFORMANCE/APP
  because the latest burst has no finding.
- Failures on shop-client; 8 shop-api pods evicted in 4 minutes for exceeding their ephemeral-storage
  limit, no finding on them: PERFORMANCE/APP, "no link found", owner "SRE, App Sec to check". Next
  action asks App Sec to check Falcon for lower-severity alerts on those pods in that time.
- "Deployment spec change" on shop-api 40 minutes before the eviction burst, `change_details` "Entry
  'annotations' was added": a restart, not a trigger. Do not mention it as a cause or a rollback.
- A High finding on a pod in another namespace during the window: not named or linked. At most "other
  CrowdStrike activity in the cluster, not linked to these pods".
- One pod evicted once for disk pressure on a full node: PERFORMANCE/APP, owner SRE. No App Sec
  request (fewer than 3 pods, no repeat).

## When this does not apply

- Pure inventory questions ("list findings by rule") with no issue to explain.
