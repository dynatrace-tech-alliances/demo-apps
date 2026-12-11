# Demo

The presenter narrative. Deploy and configure first: [SETUP.md](SETUP.md). How each scenario works and what Falcon
reliably detects: [REFERENCE.md](REFERENCE.md).

**The point:** CrowdStrike knows what ran on the host and whether it was blocked. Dynatrace knows whether customers are
hurt, on which service, and who owns it. Neither alone can answer "is this a security incident, and how bad is it for
customers?"

## Before you present

- `./demo.sh up -y --node <node-name>`, then `./demo.sh status` and note the shop-api pod UID. Let it run healthy for 10 to 15 minutes so the charts show a "before".
- Open: Falcon **Next-Gen SIEM > Detections**, Dynatrace (the **Dashboards** from `dashboards/`, the **Problems** app, the **Kubernetes** app, service `shop-api`), and Dynatrace Assist.
- Time zones: Falcon console times are local; Dynatrace and the scripts use UTC.
- Run one scenario at a time. End each with `./demo.sh reset` and wait over a minute before repeating the same one.
- Dynatrace data lags 1 to 2 minutes. Use the wait for the talk track, and run the skill while the scenario is still going.

Triage options, per scenario:
- **Dynatrace Assist** (`triage P-<id>` or `triage security finding on namespace security-demo`). Sees High endpoint detections only, 1 to 2 minutes after they fire.
- **Claude Code skills** (`/demo-dt-triage`, `/demo-falcon-triage`; local only, see [SETUP.md](SETUP.md)). See everything in Falcon, including the Medium alert.

## 1. Security event disguised as an app problem

**Run:** `./demo.sh attack` (5 minutes, or `-d 240`)

**Look for**
- Falcon: two High detections (miner-style, "Prevention, process killed") and the Medium drift alert, all on the shop-api pod.
- Dynatrace: failures about 70%, slow responses, CPU pinned on the same pod, two Davis problems.

**Triage:** App ops: `/demo-dt-triage why is the shop-client service failing?` or Assist `triage P-<id>`.
Sec ops: `/demo-falcon-triage` with the pasted alert, or Assist `triage security finding on namespace security-demo`.

**Say:** "Falcon says the miner was killed, so it sounds handled. Dynatrace says the failure rate is still 70% and customers are affected right now, because the CPU burn kept running. Together: a security incident, App Sec and the SRE both own it."

## 2. Security event takes the app down

**Run:** `./demo.sh outage` (5 minutes, or `-d 240`). Watch with `kubectl -n security-demo get pods -w`.

**Look for**
- Dynatrace: `shop-client` failure rate about 50%, `shop-api` throughput dropping, a series of evicted pods with new pod UIDs.
- Falcon: a Medium alert about once a minute, each on a different pod. No High detection.

**Triage:** `/demo-dt-triage what is my shop-client service failing?` then `/demo-falcon-triage`. The Assist skill will say "no security risk found in the ingested detections": accurate, since no High detection exists, and it points to the CrowdStrike console. Use it to show why the Claude Code path (or federated search) matters.

**Say:** "Dynatrace shows evictions. Falcon shows why: a binary dropped and run on every new pod, again and again."

## 3. Alert, no impact

**Run:** `./demo.sh drift`

**Look for**
- Falcon: the Medium alert and two High detections within about a minute.
- Dynatrace: shop-api healthy, 0% failures, about 12 ms checkouts, no new Davis problem.

**Triage:** `/demo-falcon-triage` or Assist `triage security finding on namespace security-demo` (add "in the last 10 minutes" so earlier runs don't show).

**Say:** "Falcon sees a miner-style command on a pod. Dynatrace says the app is fine, so this is triage: App Sec reviews it within the hour, and nobody pages the SRE."

## 4. App degradation, not a security event

**Run:** `./demo.sh degrade` (5 minutes, or `-d 240`)

**Look for**
- Dynatrace (at about 2 minutes): failure rate about 60%, latency 10 to 15 times higher, CPU at its limit.
- Falcon: no new alert.

**Triage:** `/demo-dt-triage application issues in service shop-api` or Assist `triage P-<id>`. Assist should answer "PERFORMANCE/APP, owner SRE, no security risk found in the ingested detections".

**Say:** "Without the CrowdStrike check, the SRE would escalate to security. With it, the SOC can stand down and the SRE owns the fix."

## Review the results

The dashboards in `dashboards/` cover all four scenarios: counts and severity over time, detections by host and technique,
the process tree, container drift events, and Davis problems on the same hosts. Use them after a run to compare scenarios.
To query Dynatrace data from CrowdStrike, use **federated search** in the Falcon console.

## Recap to close with

| Scenario | CrowdStrike alone | Dynatrace alone | Together |
|---|---|---|---|
| `attack` | Miner-style process, killed. Sounds contained. | Checkouts failing about 70%. Looks like capacity. | Security incident, plausible cause of the outage. Customers affected now. |
| `outage` | Medium alert on every new pod. Easy to leave in the queue. | Pods evicted again and again. Looks like resource limits. | The eviction loop is a security event. |
| `drift` | Miner-style command on a pod. | Healthy shop. | Security, no application impact yet. Review, don't page. |
| `degrade` | Nothing. | Failure rate and latency up. | Performance problem. SOC stands down, SRE owns it. |

1. **Each tool answers a different question.** CrowdStrike: what ran, was it blocked. Dynatrace: who is affected, which service, which team.
2. **Triage gets faster in both directions.** From a Falcon alert, Dynatrace measures the blast radius. From a Davis problem, CrowdStrike says whether it is a security cause or can be ruled out.
3. **The link is the pod.** `PodId` equals `k8s.pod.uid`, and the container ID in the ingested finding links it even after the pod ends.

Known limit: only High endpoint detections are ingested into Dynatrace. Medium correlation alerts such as container drift are visible in the Falcon console and to the Claude Code skills, not in Dynatrace.

## Reset and tear down

- `./demo.sh reset` stops the degradation and removes the copied files (about 8 seconds).
- `./demo.sh down -y` removes everything; `./demo.sh up -y --node <node-name>` rebuilds it (about 75 seconds).
