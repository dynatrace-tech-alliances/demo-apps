# After containment: the neighborhood (Falcon Federated Search to Dynatrace)

A Falcon dashboard for the moment right after a critical detection. The SOC analyst has contained
the host and asks: **what else is affected?** Falcon knows what ran. Dynatrace knows what runs
around it: the pods and services on that node, the processes it talks to on other hosts, and where
else the same binary appeared. Federated Search brings those answers into Falcon. The Dynatrace data
stays in Grail; only the query result comes back.

| File | Purpose |
|---|---|
| [ShopDemo-ContainmentNeighborhood.yaml](ShopDemo-ContainmentNeighborhood.yaml) | Falcon Next-Gen SIEM dashboard, 8 query tiles and 2 notes |

## The two stories

**Story 1: contain the node, then scope it.** A High `CryptoMiningLin` fires on
`aks-nodepool1-14451415-vmss000000`, where shop-api runs. The analyst network-contains the host in
Falcon, then uses the dashboard to answer three questions:

1. **What did containment take down?** About 40 pods across 5 namespaces and a dozen services, mostly the
   astroshop storefront. Isolation has a price, and Dynatrace shows it.
2. **Who was the node talking to?** Process-level network connections to other hosts: kafka,
   opensearch and flagd on vmss000001, and cart, checkout and astronomy-db on vmss000002. Check these next.
3. **Where else did the dropped binary run?** Dynatrace OneAgent recorded `svc-helper` as a process
   in every pod it ran in, across both shop namespaces, over the past week.

**Story 2: contain the pod, not the node.** Same detection, smaller response. Starting from Falcon's
`PodId` (the same value as Dynatrace's `k8s.pod.uid`), Dynatrace shows who calls that pod. The only
caller is the shop's own `shop-client`. Killing the pod is enough; isolating a node that serves a
dozen services is not needed.

## Tiles

`[Falcon]` tiles are native CQL. `[Dynatrace]` tiles run DQL in Grail through `remoteTable()`.
`[Falcon x Dynatrace]` tiles join the two, matching Falcon `PodId` to Dynatrace `k8s.pod.uid`.
Each query tile also has a description (hover the ? icon next to the tile title) that tells the analyst what to look for and what it means.

| # | Tile | Source | Answers |
|---|---|---|---|
| 1 | Detections on the contained node | Falcon | What fired, how often, on how many pods |
| 2 | Which workloads is Falcon flagging? | Falcon x Dynatrace | Each flagged `PodId` resolved to namespace and workload |
| 3 | Cost of containment: what runs on this node | Dynatrace | Pods and workloads per namespace on the node |
| 4 | Services that lose capacity | Dynatrace | Services with a pod on the node |
| 5 | Outbound neighbors on other hosts | Dynatrace | Process connections from this node to other hosts |
| 6 | Inbound neighbors from other hosts | Dynatrace | Process connections into this node |
| 7 | Where else did the dropped binary run? | Dynatrace | `svc-helper` / `xmrig` processes, all hosts, 7 days |
| 8 | Who calls each pod Falcon flagged | Falcon x Dynatrace | Story 2: callers of each flagged pod |

**Parameters:** **Contained node** (a list of hosts with Falcon detections; default
`aks-nodepool1-14451415-vmss000000`) scopes tiles 1 to 6. **Pod name or Falcon PodId** (default `*`)
scopes tile 8 to one pod; it accepts the pod name or the pod UID.

## Before you upload

- **Federated Search connection.** The tiles use the connection name
  `Federated Search - Dynatrace NFR`. If yours is named differently, replace it in the YAML (8 places).
- **What must be running.** At least one shop namespace (`security-demo-node`) with the runner
  CronJobs or a manual `./demo.sh attack`, so there are fresh detections. Keep astroshop
  (`otel-demo`) running: it is what makes the node's neighborhood interesting. Dynatrace OneAgent
  must run cloudNativeFullStack, since tiles 5 to 8 use its process network data.
- **Detections from the runner.** The `demo-runner` CronJob pods (on vmss000002) also raise Falcon
  detections. Tile 2 makes this visible: they resolve to namespace `demo-runner`. To keep them out of
  the story, use vmss000000 as the contained node.

## Upload and test

1. In Falcon, open **Next-Gen SIEM > Dashboards**, choose **Import**, and select
   `ShopDemo-ContainmentNeighborhood.yaml`.
2. Check that each tile loads. The Dynatrace tiles take a few seconds longer.
3. Copy a shop-api pod name (or its `target_pod_uid`) from tile 8 into **Pod name or Falcon PodId**,
   choose **Apply**, and check that tile 8 narrows to that pod.
4. Check that tiles 2 and 8 sort newest first. The queries sort on the detection time; this was not
   confirmed in the UI.

Every query was run through Federated Search against the live environment on 2026-12-18 before the
dashboard was written.

## How to present it

1. Open a CryptoMiningLin detection on vmss000000 in Falcon. *"Critical, on a production node. The
   playbook says contain the host."* Network-contain it, or describe doing so.
2. Open the dashboard. **Tile 1:** *"This is what Falcon saw."*
3. **Tiles 3 and 4:** *"This is what we just cut off: a dozen services, most of them not ours. Falcon
   can't tell you that. Dynatrace can, and we asked it without leaving Falcon."*
4. **Tiles 5 and 6:** *"These are the hosts and workloads it was talking to. That is our list of
   what to check next."*
5. **Tile 7:** *"The dropped binary ran in 40-plus pods this week, in two namespaces. This is not a
   one-off."*
6. **Story 2, tile 8:** *"Could we have done less? The only thing calling this pod is the shop's own
   client. Killing the pod would have been enough."*

## Writing DQL for Federated Search

Lessons from building these tiles. A query that works in Dynatrace can still fail through
`remoteTable()` with a 515 error and no message.

- **No nulls in the result.** Wrap any field that can be empty in `coalesce(field, "-")`. This was
  the main cause of failures.
- **Convert record values to strings.** `process.metadata[...]` and `dt.traverse.history[-1][...]`
  must be wrapped in `toString()`.
- **Arrays come back as strings.** `collectDistinct()` arrives as a JSON-looking string. Wrap it in
  `toString()` to be explicit.
- **Sort on the Falcon side.** Row order from `remoteTable()` is not kept; add `| sort()` after
  `readFile()`.
- **Escape inner quotes.** DQL string literals inside `query="..."` are written `\"...\"`.
- **Parameters go in the CQL, not the DQL.** The remote queries return data for all nodes or pods,
  and the CQL part filters with `?Node` / `?PodId`. Whether dashboard parameters are substituted
  inside the DQL string was not tested, so the tiles don't rely on it.
- **Topology is current state.** `smartscapeNodes` without `from:` reflects recent topology. Run the
  dashboard soon after a detection, or add `from:` for history.
