# CrowdStrike + Dynatrace shop demo

The same symptom (checkouts failing) can be an app problem, an attack, or both. **CrowdStrike says whether
it is a threat. Dynatrace says what it hurt.** This demo runs a small, safe shop on any Kubernetes cluster
and four scripted scenarios so you can show what each tool sees alone and what they decide together.
Nothing here is a real attack, and it does not touch the OpenTelemetry demo.
You need a Kubernetes cluster with the Falcon sensor installed. The sensor install for AKS is in
[astroshop/aks/crowdstrike](../astroshop/aks/crowdstrike/README.md).

## The four scenarios

| Story | Together |
|---|---|
| Security event disguised as an app problem | Miner flagged, and customers still fail. A security incident with a measured blast radius |
| Security event takes the app down | The eviction loop is a security event; the Medium alerts were the explanation |
| Alert, no impact | Security, no application impact yet: review, don't page |
| App degradation, not a security event | Performance problem: the SOC stands down, the SRE owns it |

The presenter narrative for each one is in [DEMO.md](DEMO.md).

## The pieces

```mermaid
%%{init: {"sequence": {"mirrorActors": false}}}%%
sequenceDiagram
  box rgb(255,243,176) Kubernetes cluster
    participant A as shop-client pod<br/>shop-api pod
    participant P as Kubernetes<br/>platform
    participant S as Falcon sensor<br/>(on the node)
  end
  box rgb(255,243,176) Dynatrace
    participant DT as Dynatrace
  end
  box rgb(255,243,176) CrowdStrike
    participant CS as CrowdStrike Falcon
  end
  A->>DT: application traces, logs
  P->>DT: Kubernetes platform monitoring
  S->>CS: falcon detections
  CS->>DT: Dynatrace extension for CrowdStrike ingests High detections
  CS->>DT: federated search
  Note over DT: Where to look:<br/>Dashboards · Problems app<br/>Kubernetes app<br/>Triage with Dynatrace Assist
  Note over CS: Where to look:<br/>Dashboard · Federated search
```

The link between the tools is the pod: Falcon's `PodId` equals Dynatrace's `k8s.pod.uid`.

## Documentation

| File | Purpose |
|---|---|
| [SETUP.md](SETUP.md) | Prerequisites, OneAgent injection, deploy, Falcon rule, dashboards, skills, clean up |
| [DEMO.md](DEMO.md) | The presenter narrative: what to run, where to look, what to say |
| [SCENARIOS.md](SCENARIOS.md) | One picture per scenario: what runs, what goes wrong, what each tool sees |
| [REFERENCE.md](REFERENCE.md) | How scenarios work, verification queries, troubleshooting, open items |
| [dynatrace/](dynatrace/) | Everything you upload into Dynatrace: dashboard, detectors ([alerting/](dynatrace/alerting/)), [workflows](dynatrace/workflows/README.md) and the Assist triage [skill](dynatrace/skills/README.md) |
| [crowdstrike/](crowdstrike/) | Everything you import into Falcon: Next-Gen SIEM dashboards, including the [Federated Search dashboard](crowdstrike/dashboards/ShopDemo-ContainmentNeighborhood.md) |
