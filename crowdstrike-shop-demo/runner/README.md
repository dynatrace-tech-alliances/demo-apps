# Scheduled demo scenarios

Kubernetes CronJobs run `demo.sh` in the shop namespace (`security-demo-node`) on a fixed cycle, so Dynatrace always has
fresh problems and workflow comments to show. No image to build: a stock `alpine/k8s` image runs
`demo.sh`, mounted from a ConfigMap.

| Scenario | Every day ET | Expected comments |
|---|---|---|
| attack | 00:00, 02:00 … 22:00 | A: SecOps ENGAGE, B: App impact YES |
| drift | 00:30, 02:30 … 22:30 | B: App impact NO |
| degrade (300 s) | 01:00, 03:00 … 23:00 | A: SecOps NOT NEEDED |
| outage (300 s), then reset | 01:30, 03:30 … 23:30 | A: SecOps CHECK |

One scenario runs every 30 minutes, so the findings of one scenario are older than
the next scenario's detection window. Change times in `cronjobs.yaml` (Kubernetes cron syntax, `timeZone`).

## Use

```bash
./runner/deploy.sh            # create or update (re-run after editing demo.sh or cronjobs.yaml)
./runner/deploy.sh status     # CronJobs, last schedule, recent jobs
./runner/deploy.sh pause      # suspend all scenarios, for example before a live demo
./runner/deploy.sh resume
./runner/deploy.sh delete     # remove the runner namespace and its roles
kubectl -n demo-runner create job --from=cronjob/oneagent-attack manual-$(date +%s)   # run one now
kubectl -n demo-runner logs -l scenario=attack --tail=50                         # output of recent runs
```

Jobs are kept for 24 hours (last 3 successful and 3 failed per CronJob).

## What it can do

The `demo-runner` service account (namespace `demo-runner`) may only, in `security-demo-node`:
list, get and delete pods, exec into pods, and read pod logs and deployments. Nothing outside that namespace. Runner pods are excluded from OneAgent injection.

## Before you leave it on

- Every attack and drift raises High CrowdStrike detections. Tell whoever watches the Falcon console.
- Falcon also flags the runner itself (its bash, and kubectl when it sends the attack commands).
  The runner pods are kept off the demo node (`vmss000000`) and the CrowdStrike detector only watches
  that node, so the runner's own detections show in the Falcon console but raise no Dynatrace problem.
- 48 scenarios a day, weekends included: expect a matching volume of Davis
  problems, workflow runs (AI) and comments. Pause it when you do not need it.
