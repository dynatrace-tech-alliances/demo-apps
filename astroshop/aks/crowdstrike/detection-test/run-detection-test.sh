#!/usr/bin/env bash
#
# Deploys a throwaway test pod and runs two harmless "container drift" tests so
# CrowdStrike Falcon has runtime events to detect. Nothing here is a real attack:
#   Test 1: copy a BusyBox binary to /tmp and run it   (file created, then executed)
#   Test 2: download BusyBox from busybox.net, chmod +x, run it  (mimics MITRE T1105)
#
# The pod is unprivileged, has no service account token, and expires on its own.
#
# Usage: ./run-detection-test.sh [-n namespace] [-t timeout_seconds] [-w wait_seconds]
#                                [-y] [--cleanup] [--dry-run] [-h]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="${SCRIPT_DIR}/falcon-sim-test.yaml"

NAMESPACE="otel-demo"
POD="falcon-sim-test"
TIMEOUT=900        # pod lifetime in seconds (activeDeadlineSeconds and sleep)
WAIT=90            # seconds between tests (longer than the rule's suppression window)
ASSUME_YES=false
CLEANUP=false
DRY_RUN=false

# Source of the file used in Test 2. Check the URL and your node architecture
# (amd64 assumed) and compare the file hash with the one busybox.net publishes.
BUSYBOX_URL="https://busybox.net/downloads/binaries/1.35.0-x86_64-linux-musl/busybox"

usage() {
  sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n) NAMESPACE="$2"; shift 2 ;;
    -t) TIMEOUT="$2"; shift 2 ;;
    -w) WAIT="$2"; shift 2 ;;
    -y) ASSUME_YES=true; shift ;;
    --cleanup) CLEANUP=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    -h|--help) usage 0 ;;
    *) echo "Unknown option: $1" >&2; usage 1 ;;
  esac
done

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || { echo "Timeout must be a whole number of seconds" >&2; exit 1; }
[[ "$WAIT" =~ ^[0-9]+$ ]] || { echo "Wait must be a whole number of seconds" >&2; exit 1; }
[[ -f "$MANIFEST" ]] || { echo "Manifest not found: $MANIFEST" >&2; exit 1; }
command -v kubectl >/dev/null || { echo "kubectl is not installed" >&2; exit 1; }

# Both tests plus the wait must finish before the pod expires.
NEEDED=$((WAIT + 60))
if (( TIMEOUT < NEEDED )); then
  echo "Timeout (${TIMEOUT}s) is too short for a ${WAIT}s wait between tests; use at least ${NEEDED}s." >&2
  exit 1
fi

# Print and run a command, or only print it with --dry-run.
run() {
  printf '+'; printf ' %q' "$@"; printf '\n'
  if [[ "$DRY_RUN" == false ]]; then "$@"; fi
}

utc() { date -u '+%Y-%m-%d %H:%M:%S UTC'; }

CONTEXT="$(kubectl config current-context 2>/dev/null || echo '<none>')"
echo "kubectl context : ${CONTEXT}"
echo "namespace / pod : ${NAMESPACE} / ${POD}"
echo "pod lifetime    : ${TIMEOUT}s   wait between tests: ${WAIT}s"
[[ "$DRY_RUN" == true ]] && echo "DRY RUN: commands are printed, not executed."

if [[ "$ASSUME_YES" == false && "$DRY_RUN" == false ]]; then
  read -r -p "Deploy the test pod and run both tests on this cluster? [y/N] " answer
  [[ "$answer" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 0; }
fi

echo
echo "== 1. Deploy the pod (lifetime ${TIMEOUT}s) =="
run kubectl delete pod "$POD" -n "$NAMESPACE" --ignore-not-found --wait=true
echo "+ render manifest with ${TIMEOUT}s lifetime | kubectl apply -f -"
if [[ "$DRY_RUN" == false ]]; then
  sed -e "s/activeDeadlineSeconds: 900/activeDeadlineSeconds: ${TIMEOUT}/" \
      -e "s/\"sleep\", \"900\"/\"sleep\", \"${TIMEOUT}\"/" "$MANIFEST" \
    | kubectl apply -f -
fi
run kubectl wait --for=condition=Ready "pod/${POD}" -n "$NAMESPACE" --timeout=120s

if [[ "$DRY_RUN" == false ]]; then
  NODE="$(kubectl get pod "$POD" -n "$NAMESPACE" -o jsonpath='{.spec.nodeName}')"
  POD_UID="$(kubectl get pod "$POD" -n "$NAMESPACE" -o jsonpath='{.metadata.uid}')"
else
  NODE="<node>"; POD_UID="<pod-uid>"
fi
echo "Pod is on node ${NODE} (pod UID ${POD_UID})"
echo "If your Falcon rule is scoped to one node's device ID, make sure this is that node."

echo
echo "== 2. Test 1: copy a binary to /tmp and run it (drift) =="
T1_START="$(utc)"
run kubectl exec -n "$NAMESPACE" "$POD" -c sim -- sh -c \
  'date -u; cp /bin/busybox /tmp/busybox-x && /tmp/busybox-x ls /tmp'

echo
echo "== Waiting ${WAIT}s so the second test is not suppressed =="
if [[ "$DRY_RUN" == false ]]; then sleep "$WAIT"; else echo "+ sleep ${WAIT}"; fi

echo
echo "== 3. Test 2: download, chmod +x, run (T1105-style) =="
T2_START="$(utc)"
run kubectl exec -n "$NAMESPACE" "$POD" -c sim -- sh -c \
  "date -u; curl -sSfo /tmp/bb '${BUSYBOX_URL}' && chmod +x /tmp/bb && /tmp/bb ls /tmp"

echo
echo "== Done =="
echo "Test 1 started : ${T1_START}  (command line: /tmp/busybox-x ls /tmp)"
echo "Test 2 started : ${T2_START}  (command line: /tmp/bb ls /tmp)"
echo "Node           : ${NODE}"
echo "Pod UID        : ${POD_UID}   (join key to Dynatrace: k8s.pod.uid)"
echo
echo "Verify in CrowdStrike and Dynatrace: see README.md, sections 5 and 6."
echo "Expect the rule's alerts within about a minute of each test."

if [[ "$CLEANUP" == true ]]; then
  echo
  echo "== Cleanup =="
  run kubectl delete pod "$POD" -n "$NAMESPACE" --ignore-not-found
else
  echo
  echo "The pod expires after ${TIMEOUT}s. To remove it now:"
  echo "  kubectl delete pod ${POD} -n ${NAMESPACE}"
fi
