# CrowdStrike runtime detection test for the Astroshop AKS cluster

Repeatable, harmless test that gives CrowdStrike Falcon something to detect in the
`otel-demo` namespace, shows the result in Falcon, and shows how Dynatrace lines up
with it. Nothing here is a real attack.

Files in this folder:

| File | Purpose |
|---|---|
| `falcon-sim-test.yaml` | Throwaway pod (unprivileged, no service account token, 15 minute lifetime) |
| `run-detection-test.sh` | Deploys the pod, sets its lifetime, runs two tests with a wait between them |
| `README.md` | This guide |

Status: written from a working run on 2026-12-06. Items marked **(unverified)** were
not confirmed against vendor documentation or a live check.

## 1. Test overview

Falcon runs on the AKS nodes as a DaemonSet sensor in **User Mode** (eBPF). The
tests start a small pod and run two things inside it:

| Test | What it does | Why it is detectable |
|---|---|---|
| **Test 1** | Copies `/bin/busybox` to `/tmp/busybox-x` and runs it | A file created and then executed in a running container (container drift) |
| **Test 2** | Downloads BusyBox from `busybox.net`, `chmod +x`, runs it from `/tmp` | Same pattern, and mirrors MITRE T1105 (Ingress Tool Transfer) |

Note on the file names: the container image is Alpine, and BusyBox picks its command from
its own file name. The copy is named `busybox-x` so BusyBox accepts it as `busybox` plus a
command. A copy with an unrelated name (for example `lsx`) fails with "applet not found",
but still counts as a new file that was executed, and Falcon still flagged it.

Safety: the pod runs as a non-root user with all capabilities dropped, no service
account token, no privileged mode, and `activeDeadlineSeconds` ends it on its own.
Only standard BusyBox and the `ls` command run. The only network access is the Test 2
download.

What was observed on the first full run (all three runs, 2026-12-06):

- Falcon sensor events: one `RecentlyModifiedFileExecutedInContainer` event per run.
- Falcon Cloud Security: informational drift alerts of the same name (two alerts for three runs).
- NG-SIEM correlation rule (section 4): one Medium alert per test, about 20 seconds after the event.
- Dynatrace: no problem, event or log entry caused by the tests (section 3).

## 2. Prerequisites

- `kubectl` pointed at the AKS cluster (`kubectl config current-context`).
- Falcon sensor installed and applied on the nodes (see `../README.md`).
- The nodes can reach `docker.io` (image pull) and `busybox.net` (Test 2).
- Falcon console access to Next-Gen SIEM, and permission to create a correlation rule.
- Optional, for Dynatrace checks: `dtctl` with a context for your environment.

Note: the `.env` file in the parent folder holds credentials and is git-ignored. This
folder does not need it.

## 3. How CrowdStrike and Dynatrace complement each other

They see different things about the same pod:

| | CrowdStrike Falcon | Dynatrace |
|---|---|---|
| Sees | Behavior on the node: process and file events, drift, detections | Health and context: cluster, node, pod, container, metrics, logs, problems |
| In this test | Flagged the file created and executed in the container | Showed the pod and container, with no problems, restarts or error logs |
| Strength | "Something suspicious ran" | "What is that workload, and is the app affected" |

Dynatrace did not react to the tests, which is expected. The tests do not crash a
container, use CPU, or change Kubernetes state, and Dynatrace does not watch process
behavior unless OneAgent monitors the process. A real attack that hurt the application
would show up as a Dynatrace problem.

**Join keys** between a Falcon alert and Dynatrace:

| Falcon | Dynatrace | Note |
|---|---|---|
| `PodId` (sensor event) | `k8s.pod.uid` | Exact and unique. Best key. |
| `k8s_cluster_id` (host record) | `k8s.cluster.uid` | Scopes to one cluster |
| `ComputerName` | `k8s.node.name` | Node name |
| `OciContainerId` | `CONTAINER-...` entity | Not confirmed to be stored in Dynatrace. Match on pod UID plus container name (`sim`). |

The alert record itself carries only the device ID (`agent_id`), not the pod or
container. The pod and container IDs are in the underlying sensor event, so a rule or
query that uses them must output those fields.

**Bringing Falcon detections into Dynatrace (unverified in this environment):**
Dynatrace has a CrowdStrike extension (Hub, runs on an ActiveGate) that polls the
Falcon API for endpoint detections, threat reports and audit logs and stores them as
security events. Prerequisites per its docs: a Falcon API client with read scopes for
Alerts, Reports and Indicators (Falcon Intelligence) and Event streams; an ActiveGate
that can reach the Falcon API; a Dynatrace token with the `openpipeline.events_security`
scope. The docs do not say how a detection is matched to a host or pod, and they do not
mention Kubernetes. Expect a manual join on the keys above. Not installed here.
Reference: Dynatrace docs, "Ingest CrowdStrike data".

## 4. CrowdStrike rule setup

The sensor already produces events and informational Cloud Security alerts. This
NG-SIEM rule turns the event into a visible, higher-severity detection. Menu names may
differ in your console.

1. Next-Gen SIEM, then Detections (or Rules), then Correlation rules, then **Create rule**.
2. **Rule details**
   - Name: `otel-demo container drift (test)`
   - Description: "Fires when a file is created and then executed in a container on node `<node>`. Falcon demo test, not a real threat."
   - Search query:
     ```
     #event_simpleName=RecentlyModifiedFileExecutedInContainer
     | aid=<NODE_AID>
     ```
     `<NODE_AID>` is the Falcon device ID of the node (Host management, search the node name). To cover all three nodes, list their IDs or drop the `aid` filter.
   - Click **Test query** to confirm it returns events from earlier runs.
3. **Outcome**
   - Execution mode: **Real-time** (recommended by the console for this query). The alert appears within about a minute. A scheduled rule also works but waits for its next run.
   - Suppression: either **Suppress based on field value** with `CommandLine`, or keep the default 1 minute and wait more than a minute between tests (the script waits 90 seconds).
   - Create case: off.
   - Severity: **Medium**. The console default of Critical is too loud for informational drift, and Critical alerts can notify other people.
   - MITRE: optional. T1105 (Ingress Tool Transfer) fits Test 2 only.
4. Save and make sure the rule is **active**.

A real-time rule only sees events that arrive after it is active. Re-run the tests after
you create it.

Caution: the rule matches every drift event on the scoped node, not only these tests.
Normal container activity (updates, init steps) can match too. Review its output for a
day before raising severity or widening the scope.

## 5. Run the test

```bash
cd detection-test
./run-detection-test.sh --dry-run        # print the steps, change nothing
./run-detection-test.sh                  # asks for confirmation, then runs
```

Options: `-n <namespace>` (default `otel-demo`), `-t <seconds>` pod lifetime (default 900),
`-w <seconds>` wait between tests (default 90), `-y` skip the confirmation,
`--cleanup` delete the pod at the end.

The script: deletes any old pod, applies the manifest with the chosen lifetime, waits for
it to be ready, prints the node and pod UID, runs Test 1, waits, runs Test 2, then prints
the start times. Write down the node name: the rule is scoped to one device ID, so the
pod must land on that node. If it does not, delete the pod and run again, or widen the rule.

Remove the pod when finished (or let it expire):

```bash
kubectl delete pod falcon-sim-test -n otel-demo
```

## 6. Verify

### In CrowdStrike

Times in the console are in your local time zone; the script prints UTC.

1. **Your rule's alerts.** Next-Gen SIEM, then **Detections**. Search for `otel-demo container drift (test)`.
   Expect one Medium alert per test, type Correlation, with the node as the host. Detect time
   is when the alert was created, about 20 seconds after the event.
2. **Raw sensor events.** Next-Gen SIEM, then **Advanced event search**, source Falcon, last day.
   Match the event name exactly:
   ```
   #event_simpleName=RecentlyModifiedFileExecutedInContainer
   | aid=<NODE_AID>
   ```
   Expect one event per test. These carry `ComputerName`, `OciContainerId`, `PodId` and `CommandLine`.
3. **Per-test dashboard queries.** Paste each into its own widget or run it in event search:
   ```
   #event_simpleName=RecentlyModifiedFileExecutedInContainer aid=<NODE_AID> FileName=/^(lsx|busybox-x)$/
   | TestCase := "Test 1 - copy a binary to /tmp and run (drift)"
   | table([@timestamp, TestCase, #event_simpleName, ComputerName, aid, OciContainerId, PodId, CommandLine], sortby=@timestamp, order=asc)
   ```
   ```
   #event_simpleName=RecentlyModifiedFileExecutedInContainer aid=<NODE_AID> FileName=bb
   | TestCase := "Test 2 - download, chmod +x and run (T1105)"
   | table([@timestamp, TestCase, #event_simpleName, ComputerName, aid, OciContainerId, PodId, CommandLine], sortby=@timestamp, order=asc)
   ```
   The `PodId` should equal the pod UID the script printed.
4. **Cloud Security drift alerts (not the rule).** These are informational, name
   `RecentlyModifiedFileExecutedInContainer`, source Falcon Cloud Security. They carry the device ID but
   no hostname, so a host filter in the Cloud Security Detections page did not match them. Search by device ID or look for the
   name. Not every run produced one, and they are not reliable for a demo. Use the rule's alerts (step 1).

### In Dynatrace

Run with `dtctl query '<DQL>' -o json`, using the context for your environment.

Find the pod by the UID the script printed:

```
smartscapeNodes K8S_POD, from: now()-24h
| filter k8s.pod.uid == "<POD_UID>"
| fields id, k8s.cluster.name, k8s.namespace.name, k8s.pod.name, k8s.pod.uid, k8s.node.name
```

Find its container:

```
smartscapeNodes K8S_POD, from: now()-24h
| filter k8s.pod.uid == "<POD_UID>"
| traverse edgeTypes: {is_part_of}, targetTypes: {CONTAINER}, direction: backward, fieldsKeep: {id, name}
| fields k8s.cluster.name, k8s.namespace.name, k8s.pod.name, container.id = id, container.name = name
```

Check for problems on the pod, node or cluster (expect none):

```
fetch dt.davis.problems, from: now()-6h
| filter not(dt.davis.is_duplicate)
| filter in("<POD_ENTITY_ID>", smartscape.affected_entity.ids)
| fields display_id, event.name, event.status, event.start
```

The pod name is always `falcon-sim-test`, so earlier runs also appear under the same name.
Always match on the pod UID.

## 7. Troubleshooting

| Symptom | Likely cause |
|---|---|
| `Completed` pod, cannot exec | The pod hit its lifetime. Run the script again. |
| `ImagePullBackOff` | Nodes cannot reach Docker Hub for `curlimages/curl`. |
| Test 2 fails on `curl` | No outbound access to `busybox.net`, or the URL or architecture is wrong. |
| Pod admission rejected | The Falcon admission controller refused it. The error message names the policy. |
| No rule alert | Rule inactive; pod on a different node than the rule's device ID; events older than the rule's activation; second test suppressed. |
| Host filter finds nothing in Cloud Security | Those alerts carry no hostname. Filter by name or device ID. |

## 8. Clean up when finished

1. **Test pod.** Delete it, or let it expire:
   ```bash
   kubectl delete pod falcon-sim-test -n otel-demo
   ```
   Nothing persists after the pod is removed (`/tmp` goes with it).
2. **Correlation rule.** Next-Gen SIEM, then Detections (or Rules), then Correlation rules.
   Find `otel-demo container drift (test)` and either set it to inactive (keeps it for the next
   run) or delete it. A real-time rule counts toward the tenant's real-time rule limit and keeps
   alerting on every drift event on its scoped node while it is active.
3. **Alerts.** The alerts it created stay in Detections. Close them, or tag them as test
   data, so they are not mistaken for real findings.
4. **Dashboard.** If you built widgets from the section 6 queries, delete them or keep them
   for the next run. They match on file names, so they only show these tests.
5. **Dynatrace.** Nothing was created there. The test pod entities age out of Dynatrace on
   their own.

## 9. Open items

- **(unverified)** Which behaviors User Mode detects beyond drift. Only drift was seen. No attack-style endpoint detection fired.
- Why only two Cloud Security alerts appeared for three runs, and none for a later run.
- Kubernetes misconfiguration rules may be disabled (a root container showed zero misconfigurations).
- The Falcon prevention policy toggles were never read through the API; confirm them in the console.
- Dynatrace has no host entity for the AKS node, only a Kubernetes node, so there is no host-level data to join.
- The Dynatrace CrowdStrike extension and an OpenTelemetry or Bindplane log path into NG-SIEM were researched, not built.
