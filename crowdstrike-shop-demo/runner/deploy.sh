#!/usr/bin/env bash
# Deploy, update, pause or resume the scheduled demo scenarios (see cronjobs.yaml).
#   ./runner/deploy.sh           create/update the script ConfigMap from ../demo.sh and apply cronjobs.yaml
#   ./runner/deploy.sh pause     suspend every scenario CronJob (do this before a live demo)
#   ./runner/deploy.sh resume    un-suspend them
#   ./runner/deploy.sh status    list CronJobs and recent jobs
#   ./runner/deploy.sh delete    remove the runner (namespace, roles in the shop namespaces)
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NS=demo-runner
case "${1:-apply}" in
  apply)
    kubectl get namespace "$NS" >/dev/null 2>&1 || kubectl create namespace "$NS"
    kubectl -n "$NS" create configmap demo-runner-script --from-file=demo.sh="$DIR/../demo.sh" \
      --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply -f "$DIR/cronjobs.yaml"
    ;;
  pause|resume)
    v=$([[ "$1" == pause ]] && echo true || echo false)
    for cj in $(kubectl -n "$NS" get cronjob -l app=demo-runner -o name); do
      kubectl -n "$NS" patch "$cj" -p "{\"spec\":{\"suspend\":$v}}" >/dev/null; echo "$cj suspend=$v"
    done
    ;;
  status)
    kubectl -n "$NS" get cronjob -l app=demo-runner
    echo; kubectl -n "$NS" get jobs --sort-by=.metadata.creationTimestamp | tail -n 10
    ;;
  delete)
    kubectl delete -f "$DIR/cronjobs.yaml" --ignore-not-found
    ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
