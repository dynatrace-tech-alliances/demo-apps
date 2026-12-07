# Claude prompts: CrowdStrike and Dynatrace triage

Two copy-paste prompts for a demo of one idea: an alert fires in one tool, and you use the
other tool to decide what it means.

| Prompt | Starts from | Answers |
|---|---|---|
| A | CrowdStrike alerts: list them, you pick, then dig in | Is it a real security issue, and did it hurt the application? |
| B | Dynatrace problems: list them, you pick, then dig in | Did a security event cause it? |

Both are read-only. The one exception is the optional Dynatrace notebook, which Claude
creates only if you say yes.

## Before you start

| Need | Check |
|---|---|
| CrowdStrike Falcon MCP server (`cs-mcp`) connected | `/mcp` in Claude Code; sign in again if it asks |
| `dtctl` with a context for your Dynatrace environment | `dtctl config get-contexts` (current one is marked `*`) |
| Dynatrace skills | `dt-obs-kubernetes`, `dt-obs-problems`, `dt-dql-essentials` (for the notebook, `dt-app-notebooks`) |

## How to use

Each prompt starts with one editable line. Change the line, paste the prompt, and Claude
starts straight away. Both prompts work in three phases:

| Phase | What Claude does | Waits for you? |
|---|---|---|
| 1 | Lists the alerts (A) or active problems (B) | Yes: pick one or more |
| 2 | Fast core: a "Findings at a glance" box first (✅ FOUND / ❌ NOT FOUND for CrowdStrike detections and Dynatrace problems), then evidence, pod match, verdict, key metrics, timeline, next steps, and a paste-ready summary | Yes: deep dive, notebook, or done |
| 3 | Optional full impact deep dive | Then offers the notebook |

Phase 2 is kept small so it runs quickly. Phase 3 holds the longer checks. Leave the dtctl
context as "current" to use whichever context is marked `*`.

## Prompt A: CrowdStrike alert to security and application impact

Phase 1 lists the alerts with the cluster and host each one comes from. To narrow it to one
alert name, put the name after "Alerts:" in the first line.

```text
Alert triage (three phases): Alerts: all CrowdStrike alerts (or name: otel-demo container drift (test)) | Window: last 2 hours | Dynatrace: current dtctl context

You are helping an analyst triage CrowdStrike alerts on a Kubernetes cluster. Read-only:
do not change, close, assign or tag any detection, and do not change anything in the
cluster, CrowdStrike or Dynatrace. Use the line above as your inputs. Work in phases and
STOP where told to wait for the analyst.

Hints so you do not have to discover them:
- Run independent lookups in ONE parallel batch of tool calls. Prefer one combined query per
  topic over many small ones. Do not load extra skills or search for tools; use what is
  below.
- Falcon tools (cs-mcp): falcon_search_detections (filter like
  agent_id:'<aid>'+timestamp:>'<ISO UTC>', or q for a name), falcon_search_hosts (filter
  hostname:'<node>*'), falcon_get_host_details (large payload: call once, keep only
  hostname, k8s_cluster_id, pod fields, tags), falcon_search_ngsiem (start is required, ISO
  UTC; @timestamp in results is epoch milliseconds).
- NG-SIEM: Falcon ComputerName = Dynatrace node name = Falcon hostname. Start with a narrow
  window and a count, for example
  PodId=<uid> | groupBy([#event_simpleName], function=count())
  then fetch detail for the event types that matter, for example
  #event_simpleName=RecentlyModifiedFileExecutedInContainer aid=<aid> | table([@timestamp, PodId, OciContainerId, FileName, FilePath, CommandLine, ParentCommandLine, SHA256HashData], limit=100)
  Widen the window only if nothing is found, and say which window and event type you used.
- The join to Dynatrace is Falcon PodId = Dynatrace k8s.pod.uid. A Falcon k8s_cluster_id
  equals Dynatrace k8s.cluster.uid.
- Dynatrace: dtctl --context <name> query -o json '<DQL>'. Quote timestamps, use UTC, and
  write the query inline (no shell variables for the whole command). Known-good patterns:
  - Pod match: smartscapeNodes K8S_POD | filter k8s.pod.uid == "<uid>" | fields k8s.cluster.name, k8s.cluster.uid, k8s.namespace.name, k8s.node.name, k8s.pod.name, k8s.pod.phase, lifetime, k8s.object
    (the image is in the k8s.object JSON, spec.containers[].image; phase Failed or
    Succeeded means the pod has ended)
  - Key metrics in ONE call: timeseries {cpu=avg(dt.kubernetes.container.cpu_usage), mem=avg(dt.kubernetes.container.memory_working_set)}, by:{k8s.pod.uid}, filter: k8s.pod.uid == "<uid>", from:"<ISO>", to:"<ISO>", interval:<N>m
    (CPU is millicores, memory is bytes. Choose the interval so there are at most 24
    buckets.) Restarts and OOM: sum(dt.kubernetes.container.restarts) and
    sum(dt.kubernetes.container.oom_kills); no rows means none happened.
  - Problems: fetch dt.davis.problems, from:"<ISO>", to:"<ISO>" | fields display_id, event.name, event.category, event.status, event.start, event.end, k8s.cluster.name, k8s.namespace.name, affected_entity_names, root_cause_entity_name
    (k8s.cluster.name is a list: filter with in("<cluster>", k8s.cluster.name))
  - Events: fetch events | filter k8s.pod.uid == "<uid>" or k8s.workload.name == "<w>"
  - Logs: fetch logs | filter k8s.namespace.name == "<ns>" | summarize total=count(), errors=countIf(loglevel=="ERROR" or loglevel=="SEVERE" or loglevel=="FATAL"), by:{k8s.workload.name}
  - Service errors: fetch spans | filter k8s.namespace.name == "<ns>" and span.kind == "server" | summarize total=count(), failed=countIf(request.is_failed == true), by:{k8s.workload.name}
- Falcon console times are local; tool results are UTC. Use UTC.
- Dynatrace does not see process behavior unless OneAgent monitors the process, so "no
  impact" there does not mean the activity was harmless.
- Restart and OOM metrics exist only when one happened. A pod that already ended has little
  metric history, so say so rather than inventing a baseline.

PHASE 1: List the alerts (do only this, then stop)
1. Search CrowdStrike detections in the window, filtered by the name if the line gives one.
2. Work out where each alert comes from. Look up every distinct device ID once in Falcon.
   You may run ONE cheap Dynatrace lookup to turn cluster UIDs into cluster names. If a
   device has no Kubernetes cluster, show "not Kubernetes" in the Cluster column. If an
   alert has no device (identity or cloud alerts), show "no device".
3. Show one table, newest first, with these columns and no others:
   # | Last seen UTC | Alert name | Severity | Product | Count (first to last) | Cluster | Host (hostname, last 4 of device ID) | Status
   Group repeats of the same name and device on one row with a count and the first and last
   time. Do not show full device IDs in the table; give them only if the analyst asks.
   Sort so alerts on a Kubernetes cluster you can name come first, then the rest.
4. Add one line per cluster or host that has more than one alert type, saying so (for
   example "5 alert types on host X"), without guessing whether they are related.
5. Keep what you learned (device, hostname, cluster, pod ID if known) to reuse in phase 2.
6. Ask the analyst which alert or alerts to examine, for example "1", "1,3", or "all".
   Say you will not search NG-SIEM or query Dynatrace for impact until they answer.
7. Do not run any NG-SIEM search or Dynatrace impact query in this phase.

PHASE 2: Short answer on the chosen alert(s), after the analyst answers
This is for a live demo: keep it SHORT (about 15 lines per alert, no long prose). Reuse the
phase 1 results; do not repeat lookups. Run the CrowdStrike and Dynatrace lookups in one
parallel batch, but show only the bottom line below. Keep the detail for phase 3.
Show, per alert, in this order:
0. "Findings at a glance": two lines, each starting with ✅ FOUND or ❌ NOT FOUND:
   - CrowdStrike detections on this pod (and on its node): count and highest severity. If NOT
     FOUND, name the filter and NG-SIEM search you used. Never leave "no detections" implied.
   - Dynatrace problems on this pod's workload or namespace, and restarts/OOM, in the window.
1. Bottom line, four short labeled lines:
   - What happened: one plain sentence (command, file or hash, pod, node).
   - Type: SECURITY, PERFORMANCE/APP, or BOTH, plus risk low/medium/high in a few words.
   - Do I care: yes/no and the single reason (is the application affected?).
   - Next action: one to three concrete steps (contain, tune, or tell whom).
2. One row of CPU and memory for the pod: min, max, short sparkline (▁▂▃▄▅▆▇█, at most 12
   buckets). No timeline table, no marker row.
3. A 2 to 3 sentence summary to paste into a ticket.
4. Under "CrowdStrike queries", the detection filter and NG-SIEM query you ran (not the
   Dynatrace queries).
Mark anything you could not verify as "unverified". If several alerts were chosen, add one
comparison table (alert, pod, type, do I care, action) at the top and keep each section tiny.

End of phase 2: ask which to do next and wait:
  1) More detail (phase 3: events, logs, service errors, sibling pods, full timeline)
  2) Create a Dynatrace notebook with the views shown so far
  3) Done

PHASE 3: Full impact deep dive, only if the analyst chose it
Also show here the detail left out of phase 2: a UTC timeline table (time, source, event),
full metric sparklines with a ▲ marker row under the alert or problem start (at most 24
buckets), and the reasoning behind the risk or link judgment.
From 15 minutes before the first alert to now, add: Davis problems, Kubernetes events, error
logs and service errors for the same workload or namespace, other active problems on the
cluster, and a comparison with the other pods in the namespace. State plainly whether
Dynatrace shows impact, and update the risk and the summary if anything changed.

End of phase 3: ask "Want me to create a Dynatrace notebook with all these views?" If I say
yes, create it with the dt-app-notebooks skill and give me its URL. That is the only write
you may do. A notebook chosen at the end of phase 2 uses the same rule and contains only
the views shown so far. A notebook covers all the alerts chosen.
```

## Prompt B: Dynatrace problem to possible security cause

Phase 1 lists the active problems. Pick one or more for phase 2.

```text
Problem triage (three phases): ACTIVE problems on cluster astroshop-aks-demo | Window: last 2 hours | Dynatrace: current dtctl context

You are helping an analyst check whether a security event could have caused a Dynatrace
problem on a Kubernetes cluster. Read-only: change nothing in Dynatrace, CrowdStrike or the
cluster. Use the line above as your inputs. Work in phases and STOP where told to wait for
the analyst.

Hints so you do not have to discover them:
- Run independent lookups in ONE parallel batch of tool calls. Prefer one combined query per
  topic over many small ones. Do not load extra skills or search for tools; use what is
  below.
- Falcon tools (cs-mcp): falcon_search_detections (filter like
  agent_id:'<aid>'+timestamp:>'<ISO UTC>', or q for a name), falcon_search_hosts (filter
  hostname:'<node>*'), falcon_get_host_details (large payload: call once, keep only
  hostname, k8s_cluster_id, pod fields, tags), falcon_search_ngsiem (start is required, ISO
  UTC; @timestamp in results is epoch milliseconds).
- NG-SIEM: Falcon ComputerName = Dynatrace node name = Falcon hostname. Start with a narrow
  window and a count, for example
  PodId=<uid> | groupBy([#event_simpleName], function=count())
  then fetch detail for the event types that matter, for example
  #event_simpleName=RecentlyModifiedFileExecutedInContainer aid=<aid> | table([@timestamp, PodId, OciContainerId, FileName, FilePath, CommandLine, ParentCommandLine, SHA256HashData], limit=100)
  Widen the window only if nothing is found, and say which window and event type you used.
- The join to Dynatrace is Falcon PodId = Dynatrace k8s.pod.uid. A Falcon k8s_cluster_id
  equals Dynatrace k8s.cluster.uid.
- Dynatrace: dtctl --context <name> query -o json '<DQL>'. Quote timestamps, use UTC, and
  write the query inline (no shell variables for the whole command). Known-good patterns:
  - Pod match: smartscapeNodes K8S_POD | filter k8s.pod.uid == "<uid>" | fields k8s.cluster.name, k8s.cluster.uid, k8s.namespace.name, k8s.node.name, k8s.pod.name, k8s.pod.phase, lifetime, k8s.object
    (the image is in the k8s.object JSON, spec.containers[].image; phase Failed or
    Succeeded means the pod has ended)
  - Key metrics in ONE call: timeseries {cpu=avg(dt.kubernetes.container.cpu_usage), mem=avg(dt.kubernetes.container.memory_working_set)}, by:{k8s.pod.uid}, filter: k8s.pod.uid == "<uid>", from:"<ISO>", to:"<ISO>", interval:<N>m
    (CPU is millicores, memory is bytes. Choose the interval so there are at most 24
    buckets.) Restarts and OOM: sum(dt.kubernetes.container.restarts) and
    sum(dt.kubernetes.container.oom_kills); no rows means none happened.
  - Problems: fetch dt.davis.problems, from:"<ISO>", to:"<ISO>" | fields display_id, event.name, event.category, event.status, event.start, event.end, k8s.cluster.name, k8s.namespace.name, affected_entity_names, root_cause_entity_name
    (k8s.cluster.name is a list: filter with in("<cluster>", k8s.cluster.name))
  - Events: fetch events | filter k8s.pod.uid == "<uid>" or k8s.workload.name == "<w>"
  - Logs: fetch logs | filter k8s.namespace.name == "<ns>" | summarize total=count(), errors=countIf(loglevel=="ERROR" or loglevel=="SEVERE" or loglevel=="FATAL"), by:{k8s.workload.name}
  - Service errors: fetch spans | filter k8s.namespace.name == "<ns>" and span.kind == "server" | summarize total=count(), failed=countIf(request.is_failed == true), by:{k8s.workload.name}
- Falcon console times are local; tool results are UTC. Use UTC.
- Dynatrace does not see process behavior unless OneAgent monitors the process, so "no
  impact" there does not mean the activity was harmless.
- Restart and OOM metrics exist only when one happened. A pod that already ended has little
  metric history, so say so rather than inventing a baseline.

PHASE 1: List the active problems (do only this, then stop)
1. List every ACTIVE problem on the cluster, plus any problem that started or closed in the
   window. Show one table, newest first: number, problem ID (P-...), name, category, start
   time UTC, status, namespace, workload or entity.
2. Keep what you learned (entities, namespaces) to reuse in phase 2.
3. Ask the analyst which problem or problems to examine, for example "1", "1,3", or "all".
   Say you will not query CrowdStrike or look deeper until they answer.
4. Do not run any CrowdStrike search or per-problem deep dive in this phase.

PHASE 2: Short answer on the chosen problem(s), after the analyst answers
This is for a live demo: keep it SHORT (about 15 lines per problem, no long prose). Reuse the
phase 1 results; do not repeat lookups. Run the CrowdStrike and Dynatrace lookups in one
parallel batch, but show only the bottom line below. Keep the detail for phase 3.
Show, per problem, in this order:
0. "Findings at a glance": two lines, each starting with ✅ FOUND or ❌ NOT FOUND:
   - Dynatrace problem (ID, name, status).
   - CrowdStrike detections on the affected pod(s) and, separately, the node, from 30 minutes
     before the problem start until now: count and highest severity. If NOT FOUND, name the
     detection filter and NG-SIEM search you used. Never leave "no detections" implied.
   Then one line with the link judgment: "no link found", "correlated in time" or "plausible
   cause". Do not claim cause without evidence.
1. Bottom line, four short labeled lines:
   - What is the issue: one plain sentence (symptom, workload, node).
   - Type: SECURITY or PERFORMANCE/APP, with the one-phrase reason (for example "resource
     limit", "deployment change", "miner on the pod").
   - Do I care: yes/no and the single reason.
   - Next action: one to three concrete steps, and whether to treat it as a security incident.
2. One row for the key metric of the problem: min, max, short sparkline (▁▂▃▄▅▆▇█, at most 12
   buckets). No timeline table, no marker row.
3. A 2 to 3 sentence summary to paste into a ticket.
4. Under "CrowdStrike queries", the detection filter and NG-SIEM query you ran (not the
   Dynatrace queries).
Mark anything you could not verify as "unverified". If several problems were chosen, add one
comparison table (problem, node, pod, type, do I care, action) at the top and keep each
section tiny.

End of phase 2: ask which to do next and wait:
  1) More detail (phase 3: events, logs, service errors, sibling pods, full timeline)
  2) Create a Dynatrace notebook with the views shown so far
  3) Done

PHASE 3: Full impact deep dive, only if the analyst chose it
Also show here the detail left out of phase 2: a UTC timeline table (time, source, event),
full metric sparklines with a ▲ marker row under the alert or problem start (at most 24
buckets), and the reasoning behind the risk or link judgment.
For each chosen problem, add: Kubernetes events, other active problems on the same cluster
and namespace, error logs and service errors for the same workload or namespace, and a
comparison with sibling pods. State plainly what the Dynatrace data shows and update the
link judgment and the summary if anything changed.

End of phase 3: ask "Want me to create a Dynatrace notebook with all these views?" If I say
yes, create it with the dt-app-notebooks skill and give me its URL. That is the only write
you may do. A notebook chosen at the end of phase 2 uses the same rule and contains only
the views shown so far. A notebook covers all the problems chosen.
```

## Notes

- If a lookup returns nothing, ask Claude which key it used and to show the query. Do not
  let it guess an ID.
- To triage a real alert, change the alert name in the first line of Prompt A, or leave "all
  CrowdStrike alerts" to see everything first. If the alert is built on a different sensor
  event than `RecentlyModifiedFileExecutedInContainer`, add that event name to the line. The
  pod UID join works for any container workload that both tools monitor.
- None of these prompts close or change alerts. If you want Claude to tag or close detections
  after review, say so in a follow-up. Tag changes are visible to other analysts.
