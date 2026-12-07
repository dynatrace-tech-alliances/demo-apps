#!/usr/bin/env bash
# Create the resource group and AKS cluster for Astroshop.
# Run from the astroshop/aks directory (reads ./.env).
set -euo pipefail

# Load .env and check the values this script needs (the Dynatrace tokens come later, in steps 5-6)
source ./check-env.sh AZURE_SUBSCRIPTION_ID AZURE_LOCATION RESOURCE_GROUP CLUSTER_NAME DNS_LABEL ALLOWED_CIDRS NODE_VM_SIZE NODE_COUNT

az account set --subscription "$AZURE_SUBSCRIPTION_ID"

# --- Check that the public DNS name is free before creating anything -------------------------
# The demo is reached at <DNS_LABEL>.<AZURE_LOCATION>.cloudapp.azure.com. Azure DNS labels are unique per
# region, and if the label is taken the frontend-proxy-public Service stays <pending> much later (README step 6).
DEMO_HOST="${DNS_LABEL}.${AZURE_LOCATION}.cloudapp.azure.com"
available=$(az rest --method get \
  --url "https://management.azure.com/subscriptions/${AZURE_SUBSCRIPTION_ID}/providers/Microsoft.Network/locations/${AZURE_LOCATION}/CheckDnsNameAvailability?domainNameLabel=${DNS_LABEL}&api-version=2023-09-01" \
  --query available -o tsv 2>/dev/null || true)
if [ "$available" = "false" ]; then
  echo "ERROR: ${DEMO_HOST} is already in use. Choose another DNS_LABEL in .env," >&2
  echo "       or delete the existing public IP / cluster that owns it. Nothing was created." >&2
  exit 1
elif [ "$available" != "true" ]; then
  # The Azure check failed (for example no permission); fall back to a DNS lookup.
  echo "WARNING: could not ask Azure whether ${DEMO_HOST} is free; checking DNS instead." >&2
  if [ -n "$(dig +short "$DEMO_HOST" 2>/dev/null | head -1)" ]; then
    echo "ERROR: ${DEMO_HOST} already resolves, so it is in use. Choose another DNS_LABEL in .env. Nothing was created." >&2
    exit 1
  fi
fi
echo "OK: ${DEMO_HOST} is available"
# ---------------------------------------------------------------------------------------------

az group create \
  --name "$RESOURCE_GROUP" \
  --location "$AZURE_LOCATION"

# Node size and count come from .env (NODE_VM_SIZE, NODE_COUNT). The env.template default,
# 3 x Standard_D4s_v5 (4 vCPU, 16 GiB), mirrors the 3 x t3.xlarge nodes used on EKS.
# The default Azure Disk CSI driver and the default managed-csi StorageClass are
# included, so no storage add-on is needed (the Dynatrace ActiveGate needs a volume).
az aks create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$CLUSTER_NAME" \
  --location "$AZURE_LOCATION" \
  --node-count "$NODE_COUNT" \
  --node-vm-size "$NODE_VM_SIZE" \
  --load-balancer-sku standard \
  --generate-ssh-keys

az aks get-credentials \
  --resource-group "$RESOURCE_GROUP" \
  --name "$CLUSTER_NAME" \
  --overwrite-existing

echo
echo "Cluster ${CLUSTER_NAME} is ready."
echo "The demo will be reachable at: http://${DNS_LABEL}.${AZURE_LOCATION}.cloudapp.azure.com/"
