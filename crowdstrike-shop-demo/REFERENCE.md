# Reference

Details behind the demo. Setup is in [SETUP.md](SETUP.md); the presenter narrative is in [DEMO.md](DEMO.md).

## How it works

- `shop-api` (Python image, 250 m CPU and 256 Mi limits) is pinned to the node your Falcon rule
  covers. It installs its packages at start (about 30 seconds), then serves `/checkout`. It sends
  traces and logs straight to your Dynatrace OTLP endpoint. No collector is used.
- Resource attributes carry `k8s.pod.uid`, so Dynatrace data joins to Falcon's `PodId`.
- `demo.sh drift` copies a binary to `/tmp`, runs it, and launches a miner-style command line (no load).
  `degrade` spins the CPU with the in-place shell. `attack` does drift plus the CPU burn. `outage` runs a copied binary that fills the pod disk until it is evicted (limit 2 Gi). All of it stays inside the pod and stops itself (the degradation is capped at 600 s).

| Falcon | Dynatrace | Note |
|---|---|---|
| `PodId` (sensor event) | `k8s.pod.uid` | Exact and unique. Best key. |
| `k8s_cluster_id` | `k8s.cluster.uid` | Scopes to one cluster |
| `ComputerName` | `k8s.node.name` | Node name |

## How each scenario is created

| # | Story | How the problem is created (inside the `shop-api` pod) | What Dynatrace sees | Detected in CrowdStrike? |
|---|---|---|---|---|
| 1 | **Security event disguised as an app problem** | `./demo.sh attack`<br>Copies a shell to `/tmp/svc-helper` and runs a CPU busy loop with it for 5 minutes, then launches five separate command lines: a miner-style one, a bash reverse-shell one-liner, a python reverse-shell one-liner (both pointed at the pod's own loopback on an unused port — neither ever opens a real shell), a base64-obfuscated command, and a command-history-clearing command | Sees the symptoms: failures, slow checkouts and CPU at its limit, with Davis problems on shop-api and shop-client. On its own it looks like a capacity problem: it has no view of the processes inside the container. With the CrowdStrike extension it also holds the High findings, linked to the same pod. | **Yes, reliably for two of the five.** `CryptoMiningLin` + `LinuxScriptCryptoMining` (High) fire on every run. With the detect-only sensor policy the action is "Detection" and the launcher is not killed; with a prevention policy it is ("Prevention, process killed"). The bash + python reverse-shell pair reliably produces one more High Persistence/C2-style detection — but which name varies run to run (`BashReverseShell` one time, `GenPersistenceLin` the next; confirmed across 2 test runs). The base64 and history-clearing commands produced a single `GenDefenseEvasionLin` once across two test runs — not reliably reproduced, treat as a bonus, not a guarantee. The Medium "Container drift: file created and executed from /tmp" alert and a native Informational twin also appear. |
| 2 | **Security event takes the app down** | `./demo.sh outage`<br>Copies a shell to `/tmp/svc-helper`, then writes 2.1 GB to `/tmp`. That alone exceeds the 2 GiB disk limit, so the pod is evicted. The script repeats it on each replacement pod for 5 minutes | Sees the evictions, restarts, the drop in throughput and "disk limit exceeded" events. It looks like a resource-limit problem. It can't see what wrote to the disk or why it repeats on every new pod. No CrowdStrike finding reaches Dynatrace in this scenario. | **Yes, for the dropped file, but only as a Medium alert.** The same Medium alert, about once a minute, each on a different pod. There is no High detection, so only the Claude Code skills (via the Falcon MCP) see it. The disk fill itself is not detected. |
| 3 | **Alert, no impact** | `./demo.sh drift`<br>Copies a binary to `/tmp`, runs it once, then launches the same five command lines as `attack` (miner-style, bash + python reverse shell, base64-obfuscated, history-clearing). No CPU load, so no app impact | Sees a healthy shop, with 0% failures and normal response times, and no Davis problem. The High findings show in `security.events` on the shop-api pod, so the Assist skill reports "security, no application impact yet". | **Yes — same reliability profile as `attack`.** `CryptoMiningLin`/`LinuxScriptCryptoMining` every run; one High Persistence/C2 detection from the reverse-shell pair (`BashReverseShell` or `GenPersistenceLin`); the base64/history-clear pair is a non-reliable bonus. Plus the Medium alert and its Informational twin. |
| 4 | **App degradation, not a security event** | `./demo.sh degrade`<br>Runs a CPU busy loop with the in-place shell for 5 minutes. No file is copied | Sees the whole problem: failures, latency and CPU at its limit, with a Davis problem. Falcon isn't needed to detect it, only to rule out a security cause, so the SRE owns it. | **No.** Falcon records the shell loop as raw process events but raises no detection. This is the deliberate "no security signal" case. |

## Verify


**CrowdStrike** (console times are local; scripts and prompts use UTC)

- Next-Gen SIEM, then **Detections**: filter by host or status New. Expect one Medium alert per
  `drift` or `attack`, a native Informational alert of the same event, and two High endpoint detections
  (CryptoMiningLin, LinuxScriptCryptoMining) from the miner-style launcher. With the detect-only sensor policy the action is "Detection";
  with a prevention policy Falcon also kills the launcher ("Prevention, process killed"). Only the High detections are ingested into Dynatrace `security.events`.
- Raw events, Advanced event search:
  ```
  #event_simpleName=RecentlyModifiedFileExecutedInContainer aid=<NODE_AID>
  | table([@timestamp, PodId, FilePath, FileName, CommandLine], limit=20)
  ```
  `PodId` should equal the pod UID that `demo.sh` printed.

**Dynatrace** (`dtctl query -o json '<DQL>'`)

```
fetch spans | filter service.name == "shop-api" and span.kind == "server" | summarize reqs=count(), failed=countIf(request.is_failed == true), p95_ms=percentile(duration, 95)/1000000, by:{t=bin(start_time, 30s)} | sort t asc
```
In the UI: Kubernetes app (namespace `security-demo`) for pod CPU and throttling, Services for
`shop-api` failure rate and response time, Logs for `service.name = "shop-api"`. Data lags 1 to 2 minutes.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Alert on every shop-api restart | The rule is missing `FilePath=/tmp/*` |
| No Medium alert after `drift` | Rule inactive; pod on a node other than the rule's device ID; repeat of the same command inside 1 minute |
| No data in Dynatrace after `up` | Wait 1 to 2 minutes; check `kubectl -n security-demo logs deploy/shop-api` for exporter errors |
| Burn seems to do nothing | `demo.sh` targets the live pod, not a terminating one; run `./demo.sh status` and check the pod UID |
| Alert state "Failure", no problem | The service user lacks permissions (see SETUP.md) |
| `ImagePullBackOff` | Nodes cannot reach Docker Hub for `python:3.12-slim` |

## Open items

- Which behaviors beyond drift and the miner-style command line Falcon detects in these containers is unverified.
- `memfill` (OOM and restart for an availability story) is not built or tested.
- The Dynatrace CrowdStrike extension (Hub) and a CrowdStrike-to-Dynatrace alert join were researched, not built.
