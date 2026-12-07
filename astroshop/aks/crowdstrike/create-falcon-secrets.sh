#!/usr/bin/env bash
# Create the Falcon namespaces and the credential secrets on the AKS cluster.
# Run from the astroshop/aks/crowdstrike directory (reads ./.env there, not the AKS one).
#
# The image pull secrets are NOT created here: the Helm charts build them from
# FALCON_PULL_TOKEN (global.containerRegistry.configJSON), see README step 4.
set -euo pipefail

source ../check-env.sh FALCON_CID FALCON_CLIENT_ID FALCON_CLIENT_SECRET FALCON_PULL_TOKEN

# FALCON_PULL_TOKEN must be the base64 docker config printed by the pull script,
# not an arbitrary string. Check its shape (the password is not printed).
if ! printf '%s' "$FALCON_PULL_TOKEN" | base64 -d 2>/dev/null \
     | jq -e '.auths["registry.crowdstrike.com"].auth' >/dev/null 2>&1; then
  echo "ERROR: FALCON_PULL_TOKEN is not a CrowdStrike pull token." >&2
  echo "       Generate it with falcon-container-sensor-pull.sh --get-pull-token (README, 'Getting the pull token')." >&2
  exit 1
fi

for ns in falcon-system falcon-kac falcon-image-analyzer; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
done

apply() { kubectl "$@" --dry-run=client -o yaml | kubectl apply -f -; }

# Falcon CID (sensor and KAC)
for ns in falcon-system falcon-kac; do
  apply create secret generic falcon-credentials -n "$ns" \
    --from-literal=FALCONCTL_OPT_CID="$FALCON_CID"
done

# Image analyzer (CID plus API client)
apply create secret generic falcon-credentials -n falcon-image-analyzer \
  --from-literal=AGENT_CID="$FALCON_CID" \
  --from-literal=AGENT_CLIENT_ID="$FALCON_CLIENT_ID" \
  --from-literal=AGENT_CLIENT_SECRET="$FALCON_CLIENT_SECRET"

echo "Falcon namespaces and credential secrets are ready."
