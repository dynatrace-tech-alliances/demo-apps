#!/usr/bin/env bash
# Create the EKS cluster for Astroshop. Run from the astroshop/eks directory (reads ./.env).

# Load .env and check the values this script needs
source ./check-env.sh AWS_REGION CLUSTER_NAME NODEGROUP_NAME || exit 1

# Generate config and pipe directly to eksctl
eksctl create cluster -f - <<EOF
apiVersion: eksctl.io/v1alpha5
kind: ClusterConfig

metadata:
  name: "$CLUSTER_NAME"
  region: "$AWS_REGION"
  version: "1.36"

upgradePolicy:
  supportType: STANDARD

managedNodeGroups:
  - name: "$NODEGROUP_NAME"
    instanceType: t3.xlarge
    minSize: 3
    desiredCapacity: 3
    maxSize: 5

iam:
  withOIDC: true
EOF
