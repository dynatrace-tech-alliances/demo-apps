# Scenario pictures

One picture per scenario: what is running, what goes wrong, and what each tool sees. How to run and present each one is in [DEMO.md](DEMO.md).

## 1. Security event disguised as an app problem

Someone gets a shell in the pod and burns the CPU. Falcon detects the miner-style launcher (with the detect-only policy it is not killed; with a prevention policy it is, and it sounds handled), but customers are failing either way: the CPU burn is a separate process.

```mermaid
sequenceDiagram
  autonumber
  participant U as Shop customers
  participant Pod as shop-api pod
  actor Pres as Presenter
  participant CS as CrowdStrike Falcon
  participant DT as Dynatrace
  participant Ops as App ops / SecOps
  rect rgb(230,245,230)
    Note over U,DT: Normal: shop is healthy
    U->>Pod: checkout requests
    Pod-->>U: 200 OK
    Pod-->>DT: traces, logs, low CPU
  end
  rect rgb(255,235,220)
    Note over Pres,Pod: Simulated attack
    Pres->>Pod: ./demo.sh attack
    Pod->>Pod: copies shell to /tmp/svc-helper
    Pod->>Pod: miner-style and reverse-shell command lines
    Pod->>Pod: CPU busy loop (5 min)
  end
  rect rgb(255,225,225)
    Note over Pod,CS: Falcon reacts
    Pod-->>CS: process events
    CS->>Pod: detects the miner-style launcher (killed only with prevention)
    CS-->>DT: 2 High detections + Medium drift alert (1-2 min)
  end
  rect rgb(255,245,200)
    Note over U,DT: Customers still hurt
    U->>Pod: checkout requests
    Pod--xU: errors and timeouts (about 70%)
    Pod-->>DT: failure rate up, CPU pinned at limit
    DT->>Ops: 2 Davis problems
  end
  rect rgb(225,235,255)
    Note over CS,Ops: Together
    Ops->>CS: threat? yes, miner-style command
    Ops->>DT: impact? still failing
    Note over CS,DT: join on the pod: PodId = k8s.pod.uid
  end
  rect rgb(240,240,240)
    Note over Pres,Pod: Clean up
    Pres->>Pod: ./demo.sh reset
  end
```

## 2. Security event takes the app down

A dropped binary fills the pod disk until the pod is evicted, and it repeats on every replacement pod. Dynatrace sees evictions, Falcon sees only a Medium alert on each new pod.

```mermaid
sequenceDiagram
  autonumber
  participant U as Shop customers
  participant Pod as shop-api pods
  actor Pres as Presenter
  participant CS as CrowdStrike Falcon
  participant DT as Dynatrace
  participant Ops as App ops / SecOps
  rect rgb(230,245,230)
    Note over U,DT: Normal: shop is healthy
    U->>Pod: checkout requests
    Pod-->>U: 200 OK
    Pod-->>DT: traces, logs, stable pods
  end
  rect rgb(255,235,220)
    Note over Pres,Pod: Simulated attack, on every new pod
    Pres->>Pod: ./demo.sh outage
    Pod->>Pod: copies shell to /tmp/svc-helper
    Pod->>Pod: writes 2.1 GB to /tmp (limit is 2 GiB)
    Pod-->>Pod: pod evicted, replacement pod starts
    Pres->>Pod: script repeats it on the replacement pod (5 min)
  end
  rect rgb(255,225,225)
    Note over Pod,CS: Falcon sees only a Medium alert
    Pod-->>CS: dropped file run
    CS-->>CS: Medium alert about once a minute, new pod each time
    Note over CS,DT: no High detection, nothing reaches Dynatrace
  end
  rect rgb(255,245,200)
    Note over U,DT: Customers hurt
    U->>Pod: checkout requests
    Pod--xU: failures (about 50%), throughput drops
    Pod-->>DT: evictions, restarts, new pod UIDs
    DT->>Ops: Davis problems
  end
  rect rgb(225,235,255)
    Note over CS,Ops: Together
    Ops->>DT: why do pods keep dying? looks like resource limits
    Ops->>CS: the same dropped binary ran on every new pod
    Note over CS,DT: the eviction loop is a security event
  end
  rect rgb(240,240,240)
    Note over Pres,Pod: Clean up
    Pres->>Pod: ./demo.sh reset
  end
```

## 3. Alert, no impact

An attacker-style process runs in the pod but the shop is unaffected. Falcon raises alerts, Dynatrace stays healthy, so this is for review and nobody gets paged.

```mermaid
sequenceDiagram
  autonumber
  participant U as Shop customers
  participant Pod as shop-api pod
  actor Pres as Presenter
  participant CS as CrowdStrike Falcon
  participant DT as Dynatrace
  participant Ops as App ops / SecOps
  rect rgb(230,245,230)
    Note over U,DT: Normal: shop is healthy
    U->>Pod: checkout requests
    Pod-->>U: 200 OK (about 12 ms)
    Pod-->>DT: traces, logs, low CPU
  end
  rect rgb(255,235,220)
    Note over Pres,Pod: Simulated attack, no load
    Pres->>Pod: ./demo.sh drift
    Pod->>Pod: copies a binary to /tmp and runs it once
    Pod->>Pod: miner-style, reverse-shell and obfuscated command lines
  end
  rect rgb(255,225,225)
    Note over Pod,CS: Falcon reacts
    Pod-->>CS: process events
    CS-->>DT: Medium alert + 2 High detections (about 1 min)
  end
  rect rgb(230,245,230)
    Note over U,DT: Customers not affected
    U->>Pod: checkout requests
    Pod-->>U: 200 OK
    Pod-->>DT: 0% failures, no new Davis problem
  end
  rect rgb(225,235,255)
    Note over CS,Ops: Together
    Ops->>CS: threat? yes, miner-style command
    Ops->>DT: impact? none yet
    Note over Ops: security, no application impact: review, don't page
  end
  rect rgb(240,240,240)
    Note over Pres,Pod: Clean up
    Pres->>Pod: ./demo.sh reset
  end
```

## 4. App degradation, not a security event

The CPU is pinned by a busy loop in the pod, which looks like an attack but isn't. Falcon raises nothing, so the SOC stands down and the SRE owns the fix.

```mermaid
sequenceDiagram
  autonumber
  actor Pres as Presenter
  participant U as Shop customers
  participant Pod as shop-api pod
  participant CS as CrowdStrike Falcon
  participant DT as Dynatrace
  participant Ops as App ops / SecOps
  rect rgb(230,245,230)
    Note over U,DT: Normal: shop is healthy
    U->>Pod: checkout requests
    Pod-->>U: 200 OK
    Pod-->>DT: traces, logs, low CPU
  end
  rect rgb(255,235,220)
    Note over Pres,Pod: Simulated performance problem, no attacker
    Pres->>Pod: ./demo.sh degrade
    Pod->>Pod: CPU busy loop with the in-place shell (5 min)
    Pod-->>Pod: CPU at its limit
  end
  rect rgb(255,245,200)
    Note over U,DT: Customers hurt
    U->>Pod: checkout requests
    Pod--xU: errors and slow responses (about 60%)
    Pod-->>DT: failure rate up, latency 10 to 15 times higher
    DT->>Ops: Davis problem
  end
  rect rgb(230,245,230)
    Note over Pod,CS: Falcon sees nothing to flag
    Pod-->>CS: raw process events only
    CS-->>Ops: no alert
  end
  rect rgb(225,235,255)
    Note over CS,Ops: Together
    Ops->>CS: threat? no
    Ops->>DT: impact? yes
    Note over Ops: performance problem: SOC stands down, SRE owns it
  end
  rect rgb(240,240,240)
    Note over Pres,Pod: Clean up
    Pres->>Pod: ./demo.sh reset
  end
```
