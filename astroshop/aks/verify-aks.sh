#!/usr/bin/env bash
# Infrastructure and application checks for the Astroshop AKS deployment.
# Run from the astroshop/aks directory, on a network that is in ALLOWED_CIDRS
# (for example connected to the VPN). Reads ./.env.
set -uo pipefail

# First check that .env exists and every value is provided (no empty or placeholder values)
# The DT_* values are not needed here: they are only used by the README commands that create the Kubernetes secrets,
# and this script checks the deployed state, not the secrets.
source ./check-env.sh AZURE_SUBSCRIPTION_ID AZURE_LOCATION RESOURCE_GROUP CLUSTER_NAME DNS_LABEL ALLOWED_CIDRS NODE_COUNT || exit 1
echo

DEMO_DOMAIN_NAME="${DNS_LABEL}.${AZURE_LOCATION}.cloudapp.azure.com"
BASE_URL="http://${DEMO_DOMAIN_NAME}"
echo "Demo URL: ${BASE_URL}/"
echo
FAILS=0

pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; FAILS=$((FAILS + 1)); }
check() { # check "description" command...
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then pass "$desc"; else fail "$desc"; fi
}

echo "== Infrastructure =="

state=$(az aks show -g "$RESOURCE_GROUP" -n "$CLUSTER_NAME" --query provisioningState -o tsv 2>/dev/null)
[ "$state" = "Succeeded" ] && pass "AKS provisioningState is Succeeded" || fail "AKS provisioningState is '${state:-unknown}'"

ready=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2=="Ready"{n++} END{print n+0}')
[ "$ready" -ge "$NODE_COUNT" ] && pass "$ready nodes Ready" || fail "only $ready nodes Ready (expected $NODE_COUNT)"

default_sc=$(kubectl get storageclass -o jsonpath='{range .items[?(@.metadata.annotations.storageclass\.kubernetes\.io/is-default-class=="true")]}{.metadata.name}{end}' 2>/dev/null)
[ -n "$default_sc" ] && pass "default StorageClass: $default_sc" || fail "no default StorageClass"

check "Dynatrace Operator pods exist in namespace dynatrace" kubectl -n dynatrace get pods --no-headers
not_running=$(kubectl -n dynatrace get pods --no-headers 2>/dev/null | awk '$3!="Running" && $3!="Completed"{n++} END{print n+0}')
[ "$not_running" -eq 0 ] && pass "all Dynatrace pods Running" || fail "$not_running Dynatrace pods not Running (check the ActiveGate memory request)"

ext_ip=$(kubectl -n otel-demo get svc frontend-proxy-public -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)
[ -n "$ext_ip" ] && pass "frontend-proxy-public external IP: $ext_ip" || fail "frontend-proxy-public has no external IP yet"

resolved=$(getent hosts "$DEMO_DOMAIN_NAME" 2>/dev/null | awk '{print $1}' | head -1)
[ -z "$resolved" ] && resolved=$(dig +short "$DEMO_DOMAIN_NAME" 2>/dev/null | tail -1)
[ -n "$ext_ip" ] && [ "$resolved" = "$ext_ip" ] && pass "$DEMO_DOMAIN_NAME resolves to the external IP" || fail "$DEMO_DOMAIN_NAME does not resolve to the external IP (got '${resolved:-nothing}')"

node_rg=$(az aks show -g "$RESOURCE_GROUP" -n "$CLUSTER_NAME" --query nodeResourceGroup -o tsv 2>/dev/null)
nsg_rules=$(az network nsg list -g "$node_rg" --query "[].securityRules[?access=='Allow' && direction=='Inbound'][].[sourceAddressPrefix, join(',', sourceAddressPrefixes || \`[]\`)]" -o tsv 2>/dev/null)
IFS=',' read -ra cidrs <<< "$ALLOWED_CIDRS"
for cidr in "${cidrs[@]}"; do
  cidr="${cidr// /}"
  echo "$nsg_rules" | grep -qF "$cidr" && pass "NSG allows $cidr" || fail "NSG has no allow rule for $cidr"
done
echo "$nsg_rules" | awk '{print $1}' | grep -qxE '\*|Internet|0\.0\.0\.0/0' \
  && fail "NSG has an allow-all inbound rule" || pass "no allow-all inbound rule in the node NSG"

echo
echo "== Application =="

kubectl -n otel-demo wait --for=condition=Ready pods --all --timeout=60s >/dev/null 2>&1 \
  && pass "all otel-demo pods Ready" || fail "some otel-demo pods are not Ready"

agent_err=$(kubectl -n otel-demo get pods -l app=otel-collector-agent --no-headers 2>/dev/null | grep -c CreateContainerConfigError)
[ "$agent_err" -eq 0 ] && pass "otel-collector-agent pods have no CreateContainerConfigError" || fail "otel-collector-agent has CreateContainerConfigError (recreate the secret)"

for path in / /feature /jaeger/ui/ /loadgen/; do
  code=$(curl -sS -L -o /dev/null -m 15 -w '%{http_code}' "${BASE_URL}${path}" 2>/dev/null)
  [ "$code" = "200" ] && pass "GET ${path} -> 200" || fail "GET ${path} -> ${code:-no response} (run from an allowed network?)"
done

code=$(curl -sS -o /dev/null -m 15 -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d '{}' "${BASE_URL}/otlp-http/v1/traces" 2>/dev/null)
case "$code" in
  404|502|503|000|"") fail "POST /otlp-http/v1/traces -> ${code:-no response}" ;;
  *) pass "POST /otlp-http/v1/traces -> $code (reaches the collector)" ;;
esac

echo
echo "Manual checks: from a network NOT in ALLOWED_CIDRS (VPN off) 'curl --max-time 10 ${BASE_URL}/' must time out;"
echo "in Dynatrace confirm the cluster, the frontend browser spans, and the primary tags (primary-tags-notebook.json)."

echo
[ "$FAILS" -eq 0 ] && echo "All checks passed." || echo "$FAILS check(s) failed."
exit "$FAILS"
