# Demo

The presenter narrative. Deploy and configure first: [SETUP.md](SETUP.md). How each scenario works and what Falcon
reliably detects: [REFERENCE.md](REFERENCE.md).

**The point:** CrowdStrike knows what ran on the host and whether it was blocked. Dynatrace knows whether customers are
hurt, on which service, and who owns it. Neither alone can answer "is this a security incident, and how bad is it for
customers?"

## Before you present

- `./demo.sh up -y --node <node-name>`, then `./demo.sh status` and note the shop-api pod UID. Let it run healthy for at least an hour before the first scenario, ideally from the day before: Davis needs normal traffic on new services before it raises a failure-rate problem.
- Open: Falcon **Next-Gen SIEM > Detections**, Dynatrace (the dashboard from `dynatrace/dashboards/`, plus the Falcon dashboards from `crowdstrike/dashboards/` in **Next-Gen SIEM > Dashboards**, the **Problems** app, the **Kubernetes** app, service `shop-api`), and Dynatrace Assist.
- Time zones: Falcon console times are local; Dynatrace and the scripts use UTC.
- Run one scenario at a time, in the order and with the waits in [Run order and timing](#run-order-and-timing).
- Dynatrace data lags 1 to 2 minutes. Use the wait for the talk track, and run the skill while the scenario is still going.
- For a live audience, consider running degrade and attack beforehand (about 45 minutes) and presenting the finished problems and triage answers: each scenario takes 5 to 15 minutes before Dynatrace has something to show.

Triage options, per scenario:
- **Dynatrace Assist** (`triage P-<id>` or `triage security finding on namespace security-demo`). Sees High endpoint detections only, 1 to 2 minutes after they fire.
- **Claude Code skills** (`/demo-dt-triage`, `/demo-falcon-triage`; local only, see [SETUP.md](SETUP.md)). See everything in Falcon, including the Medium alert.

## Run order and timing

Run degrade, then attack. The order matters: the triage skill counts a CrowdStrike finding on a pod as a possible
cause for failures on that pod up to 10 minutes later, so a degrade run straight after `attack` on the same pod
inherits its findings.

| Order | Command | Then wait | Why this position |
|---|---|---|---|
| 1 | `./demo.sh degrade -d 300` | `./demo.sh reset`, then about 15 minutes, until the Davis problem is closed | Runs first, on a pod with no findings, so it is correctly "not a security event". |
| 2 | `./demo.sh attack -d 420` | `./demo.sh reset`, then about 15 minutes, until both Davis problems are closed | 7 minutes of CPU burn gives the CPU events (about 3 to 4 minutes in) time to fire while checkouts still fail. |

`drift` (alert, no impact) and `outage` (Medium alert behind pod evictions) are extra scenarios to showcase when there
is time. Run them after the two above, one at a time, waiting until any open problem is closed before each:
- `./demo.sh drift`: no Davis problem is expected. Its findings reach Dynatrace 1 to 2 minutes after the command.
  Wait about 15 minutes before the next scenario on the same pod, so its findings are not mixed into the next answer.
- `./demo.sh outage` (5 minutes), then `./demo.sh reset`: it replaces every shop-api pod and is the noisiest, so run
  it last. The problem closes about 6 minutes after the loop ends.

What to expect, measured on a test run:

| What | When |
|---|---|
| CrowdStrike finding in Dynatrace | 1 to 2 minutes after the command |
| Davis failure-rate problem | about 3 minutes after the impact starts |
| CPU usage and throttling events | about 5 minutes after the burn starts (needs the short-window workload anomaly detection settings for the demo namespace) |
| Problem closes | about 5 to 6 minutes after recovery |

- Never start a scenario while a problem from the previous one is still open: Davis merges them into one problem, and
  the triage answer then covers both.
- Never run `kubectl rollout restart` between scenarios. Davis records it as a deployment change and shows it as a
  possible cause in the next problem. For a fresh shop-api pod, delete it instead:
  `kubectl -n security-demo delete pod -l app=shop-api`.
- The waits above come from single test runs. Confirm them in one full rehearsal before presenting.

## 1. App degradation, not a security event

**Run:** `./demo.sh degrade -d 300` (5 minutes)

**Look for**
- Dynatrace (at about 2 minutes): failure rate about 60%, latency 10 to 15 times higher, CPU at its limit.
- Falcon: no new alert.

**Triage:** `/demo-dt-triage application issues in service shop-api` or Assist `triage P-<id>`. Assist should answer "PERFORMANCE/APP, owner SRE, no security risk found in the ingested detections".

**Say:** "Without the CrowdStrike check, the SRE would escalate to security. With it, the SOC can stand down and the SRE owns the fix."

## 2. Alert, no impact

**Run:** `./demo.sh drift`

**Look for**
- Falcon: the Medium alert and two High detections within about a minute.
- Dynatrace: shop-api healthy, 0% failures, about 12 ms checkouts, no new Davis problem.

**Triage:** `/demo-falcon-triage` or Assist `triage security finding on namespace security-demo` (add "in the last 10 minutes" so earlier runs don't show).

**Say:** "Falcon sees a miner-style command on a pod. Dynatrace says the app is fine, so this is triage: App Sec reviews it within the hour, and nobody pages the SRE."

## 3. Security event disguised as an app problem

**Run:** `./demo.sh attack -d 420` (7 minutes)

**Look for**
- Falcon: High detections (miner-style, plus a persistence detection from the reverse-shell lines) and the Medium drift alert, all on the shop-api pod. With the detect-only sensor policy the action is "Detection": the process is not killed (the finding says it would have been if prevention were enabled).
- Dynatrace: failures about 70%, slow responses, CPU pinned on the same pod, two Davis problems.

**Triage:** App ops: `/demo-dt-triage why is the shop-client service failing?` or Assist `triage P-<id>`.
Sec ops: `/demo-falcon-triage` with the pasted alert, or Assist `triage security finding on namespace security-demo`.

**Say:** "Falcon flags a miner-style command on the pod. On its own that is a detection to review. Dynatrace says checkouts are failing and customers are affected right now, on the same pod, from the second the command ran. Together: a security incident, App Sec and the SRE both own it." With a prevention policy, Falcon kills the launcher, but the CPU burn runs as a separate process and keeps running, so the point becomes: "Falcon says the miner was killed, so it sounds handled, but customers are still failing."

## 4. Security event takes the app down

**Run:** `./demo.sh outage` (5 minutes, or `-d 240`). Watch with `kubectl -n security-demo get pods -w`.

**Look for**
- Dynatrace: `shop-client` failure rate about 50%, `shop-api` throughput dropping, a series of evicted pods with new pod UIDs.
- Falcon: a Medium alert about once a minute, each on a different pod. No High detection.

**Triage:** `/demo-dt-triage what is my shop-client service failing?` then `/demo-falcon-triage`. The Assist skill will say "no security risk found in the ingested detections": accurate, since no High detection exists, and it points to the CrowdStrike console. Use it to show why the Claude Code path (or federated search) matters.

**Say:** "Dynatrace shows evictions. Falcon shows why: a binary dropped and run on every new pod, again and again."

## Review the results

With the [agentic workflows](dynatrace/workflows/README.md) on, open each scenario's Davis problem in the
Problems app: the comment already holds the verdict (**SecOps: ENGAGE / CHECK / NOT NEEDED**, or
**App impact: YES / NO** on the "CrowdStrike detection" problem that `drift` and `attack` raise).

The dashboards in `dynatrace/dashboards/` and `crowdstrike/dashboards/` cover all four scenarios: counts and severity over time, detections by host and technique,
the process tree, container drift events, and Davis problems on the same hosts. Use them after a run to compare scenarios.
To query Dynatrace data from CrowdStrike, use **federated search** in the Falcon console.

## Recap to close with

| Scenario | CrowdStrike alone | Dynatrace alone | Together |
|---|---|---|---|
| `degrade` | Nothing. | Failure rate and latency up. | Performance problem. SOC stands down, SRE owns it. |
| `drift` | Miner-style command on a pod. | Healthy shop. | Security, no application impact yet. Review, don't page. |
| `attack` | Miner-style process detected (killed only with a prevention policy). A detection to review. | Checkouts failing about 70%. Looks like capacity. | Security incident, plausible cause of the outage. Customers affected now. |
| `outage` | Medium alert on every new pod. Easy to leave in the queue. | Pods evicted again and again. Looks like resource limits. | The eviction loop is a security event. |

1. **Each tool answers a different question.** CrowdStrike: what ran, was it blocked. Dynatrace: who is affected, which service, which team.
2. **Triage gets faster in both directions.** From a Falcon alert, Dynatrace measures the blast radius. From a Davis problem, CrowdStrike says whether it is a security cause or can be ruled out.
3. **The link is the pod.** `PodId` equals `k8s.pod.uid`, and the container ID in the ingested finding links it even after the pod ends.

Known limit: only High endpoint detections are ingested into Dynatrace. Medium correlation alerts such as container drift are visible in the Falcon console and to the Claude Code skills, not in Dynatrace.

## Reset and tear down

- `./demo.sh reset` stops the degradation and removes the copied files (about 8 seconds).
- `./demo.sh down -y` removes everything; `./demo.sh up -y --node <node-name>` rebuilds it (about 75 seconds).
