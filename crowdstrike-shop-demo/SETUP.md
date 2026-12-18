# Setup

Everything needed to run the demo. To present it, see [DEMO.md](DEMO.md).

## 1. Prerequisites

- `kubectl` access to a Kubernetes cluster with the **Falcon sensor** installed and **Dynatrace Operator** running.
  For AKS, the Falcon sensor install is in [astroshop/aks/crowdstrike](../astroshop/aks/crowdstrike/README.md)
  and the cluster itself in [astroshop/aks](../astroshop/aks/README.md).
- Falcon console access with permission to create a correlation rule.
- A Dynatrace environment with the Dynatrace extension for CrowdStrike ingesting Falcon detections, and `dtctl`
  for checks.

## 2. Configure and deploy

The shop runs on `node:22-slim` and Dynatrace OneAgent instruments it, so there are no credentials to set.
Two Dynatrace settings must be in place first.

**OneAgent injection.** The DynaKube (`cloudNativeFullStack`) must select the demo namespace,
before the pods start:

```yaml
spec:
  oneAgent:
    cloudNativeFullStack:
      namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: security-demo-node
```

If the pods were already running, restart them after changing it (`kubectl -n security-demo-node rollout restart deploy`).

**Faster CPU events.** By default Dynatrace raises CPU usage and throttling events only after 10 of
15 (usage) or 20 of 30 (throttling) minutes, longer than a scenario runs. Add a namespace-level
override (settings schema `builtin:anomaly-detection.kubernetes.workload`, in the Kubernetes app's
anomaly detection settings) on the `security-demo-node` namespace
(create the namespace first with `./demo.sh up`, then wait a few minutes for it to appear), and set
**High CPU usage** (90%) and **High CPU throttling** (100%) to 3 of 5 minutes. Leave the rest at the defaults.

```bash
kubectl get nodes                                               # pick the node your Falcon rule will cover
./demo.sh up -y --node <node-name> -n security-demo-node        # about 30 seconds; creates the namespace and pods
./demo.sh status -n security-demo-node                          # pods and the live shop-api pod UID
```

`demo.sh` defaults to the namespace `security-demo`; pass `-n security-demo-node` to every command.
Let it run healthy for at least an hour, ideally a day, before the first scenario: Davis needs normal traffic
on new services before it raises a failure-rate problem.

`up` requires `--node`: the shop-api pod is pinned there, and it must be covered by your Falcon rule.
The other modes use the live pod's node.

## 3. Falcon correlation rule

Falcon's own alert for this event is Informational. A Next-Gen SIEM correlation rule gives a
Medium alert. Menu names may differ in your console.

1. Next-Gen SIEM, then Detections (or Rules), then Correlation rules, then **Create rule**.
2. **Rule details**
   - Name: `Container drift: file created and executed from /tmp`
   - Description: "Detects a file being created or modified and then executed from /tmp inside a
     running Kubernetes container. Attackers commonly drop a tool into a writable temp directory
     after gaining access to a container, then run it. Triage: check the container image and normal
     behavior, review the command line and parent process, and look for follow-on activity such as
     high CPU or outbound connections. Correlate with application impact in the observability
     platform. Demo environment: raised by scripted test activity, not a real intrusion."
   - Search query (`<NODE_AID>` is the Falcon device ID of the node, from Host management). Use the node you
     pass to `demo.sh up --node`: the shop-api pod is pinned there, so only that node's events match:
     ```
     #event_simpleName=RecentlyModifiedFileExecutedInContainer
     | aid=<NODE_AID>
     | FilePath=/tmp/*
     ```
     The `FilePath=/tmp/*` line matters: without it, the shop pod's own start-up (pip-installed
     scripts in `/usr/local/bin/`) raises an alert on every restart.
   - Click **Test query** to confirm it returns events from earlier runs.
3. **Outcome**: Real-time execution; Suppress based on field value `CommandLine` for 1 minute;
   Create case off (turn it on for a run if you want to show a case); Severity **Medium**;
   MITRE optional (Execution, TA0002).
4. Save and make sure the rule is **active**. A real-time rule only sees events that arrive after it is active.

Caution: it matches every file executed from `/tmp` on the scoped node, not only this demo.

### Falcon dashboards

Everything you import into Falcon is in [crowdstrike/](crowdstrike/). In Falcon open **Next-Gen SIEM >
Dashboards**, choose **Import**, and select each YAML file in `crowdstrike/dashboards/`:

- `ShopDemo-FalconDetections.yaml`: detections and drift events for the shop scenarios (work in progress).
- `ShopDemo-ContainmentNeighborhood.yaml`: after containment, what else is affected, with Dynatrace data
  through Federated Search. Set up the connection first: see
  [ShopDemo-ContainmentNeighborhood.md](crowdstrike/dashboards/ShopDemo-ContainmentNeighborhood.md).

Importing a dashboard whose name already exists adds a copy with a number on the end (`...Detections2`).
Delete the old one first so the repo file stays the only version.

## 4. Dynatrace pieces

Everything you upload into Dynatrace is in [dynatrace/](dynatrace/).

**Dashboard.** In Dynatrace open **Dashboards**, choose **Upload**, and select
`dynatrace/dashboards/CrowdStrikeFalcon-SecurityAwareOperations.yaml` (Falcon detections correlated with
Davis problems, services and logs; work in progress). It reads the CrowdStrike findings that the
extension ingests into `security.events`.

**Dynatrace Assist skill.** Add `security-ops-triage` to the Knowledge Base: see
[dynatrace/skills/README.md](dynatrace/skills/README.md) (build the zip, upload it).

**Agentic workflows (optional).** A CrowdStrike detection detector and two workflows that run the
skill on every problem and comment the answer on it: see [dynatrace/workflows/README.md](dynatrace/workflows/README.md).

### Optional: scheduled scenarios

To keep fresh problems and workflow comments in the tenant, run the scenarios on a schedule in both
namespaces with Kubernetes CronJobs: see [runner/README.md](runner/README.md).

If you build the shop on another node than `aks-nodepool1-14451415-vmss000000`, change that node name
in two places: the `host.name` filter in `dynatrace/alerting/crowdstrike-detection-detector.yaml` and the
`NotIn` node rule in `runner/cronjobs.yaml`.

### Optional: Davis alert (opens a Dynatrace problem)

`dynatrace/alerting/shop-failure-detector.json.template` is a static-threshold detector: failures above 30 per minute
for a few samples. Davis detectors must run as a **service user**, not a person, and that service
user needs permission to read metrics and run analyzers. If the alert shows "Failure" with "unauthorized
request" in Dynatrace system events, the service user lacks permissions. Ask your Dynatrace admin.
You can also create the alert in the UI (Analyze and alert, Custom alerts) with this query:

```
timeseries fail = sum(dt.service.request.failure_count), by: {dt.smartscape_source.id = dt.smartscape.service}, filter: dt.service.name == "shop-api", interval: 1m
```
Threshold 30, alert if above, event type **Error**. Davis already raises failure-rate problems on the
OneAgent services, so this alert is optional.

### Falcon MCP for Claude Code

The triage skills query CrowdStrike through the Falcon MCP server. Create a `.mcp.json` at the repo root (`demo-apps/`)
(it is gitignored, so each person keeps their own) and sign in with `/mcp` in Claude Code. Use the URL
for your Falcon cloud region; `us-2` is the example here:

```json
{
  "mcpServers": {
    "cs-mcp": {
      "type": "http",
      "url": "https://mcp.us-2.crowdstrike.com/v1"
    }
  }
}
```

## 5. Clean up

- `./demo.sh down -y -n security-demo-node` removes the namespace and pods.
- Set the correlation rule to inactive (or delete it) when finished: a real-time rule counts toward the
  tenant's limit and keeps alerting on drift on its node.
- Close or tag the demo alerts in Falcon so they are not mistaken for real findings.
- If you created the Davis alert, disable or delete it in Dynatrace.
