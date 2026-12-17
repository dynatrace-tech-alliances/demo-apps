# Scheduled demo scenarios

Kubernetes CronJobs run `demo.sh` in both shop namespaces on a fixed cycle, so Dynatrace always has
fresh problems and workflow comments to show. No image to build: a stock `alpine/k8s` image runs
`demo.sh`, mounted from a ConfigMap.

| Scenario | security-demo (OpenTelemetry), Mon-Fri ET | security-demo-node (OneAgent), 15 min later | Expected comments |
|---|---|---|---|
| attack | 07:45, 09:45 … 17:45 | 08:00, 10:00 … 18:00 | A: SecOps ENGAGE, B: App impact YES |
| drift | 08:15, 10:15 … 18:15 | 08:30, 10:30 … 18:30 | B: App impact NO |
| degrade (300 s) | 08:45, 10:45 … 18:45 | 09:00, 11:00 … 17:00 | A: SecOps NOT NEEDED |
| outage (300 s), then reset | 09:15, 11:15 … 17:15 | 09:30, 11:30 … 17:30 | A: SecOps CHECK |

Each namespace gets one scenario every 30 minutes, so the findings of one scenario are older than
the next scenario's detection window. Change times in `cronjobs.yaml` (Kubernetes cron syntax, `timeZone`).

## Use

```bash
./runner/deploy.sh            # create or update (re-run after editing demo.sh or cronjobs.yaml)
./runner/deploy.sh status     # CronJobs, last schedule, recent jobs
./runner/deploy.sh pause      # suspend all scenarios, for example before a live demo
./runner/deploy.sh resume
./runner/deploy.sh delete     # remove the runner namespace and its roles
kubectl -n demo-runner create job --from=cronjob/otel-attack manual-$(date +%s)   # run one now
kubectl -n demo-runner logs -l scenario=attack --tail=50                         # output of recent runs
```

Jobs are kept for 24 hours (last 3 successful and 3 failed per CronJob).

## What it can do

The `demo-runner` service account (namespace `demo-runner`) may only, in `security-demo` and
`security-demo-node`: list, get and delete pods, exec into pods, and read pod logs and deployments.
Nothing outside those two namespaces. Runner pods are excluded from OneAgent injection.

## Before you leave it on

- Every attack and drift raises High CrowdStrike detections. Tell whoever watches the Falcon console.
- Falcon also flags the runner itself (its bash, and kubectl when it sends the attack commands).
  The runner pods are kept off the demo node (`vmss000000`) and the CrowdStrike detector only watches
  that node, so the runner's own detections show in the Falcon console but raise no Dynatrace problem.
- About 44 scenarios per weekday: expect a matching volume of Davis problems, workflow runs (AI) and
  comments. Pause it when you do not need it.
