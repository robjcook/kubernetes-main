#!/usr/bin/env bash
# Recreate the kubelab cluster and its workloads from nothing. Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/.."

CLUSTER=kubelab
CONTEXT="kind-$CLUSTER"
# Pinned by digest: the default node image of kind v0.33.0.
NODE_IMAGE=kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5

if ! grep -qx "$CLUSTER" <<<"$(kind get clusters 2>/dev/null)"; then
  # kind also makes the new cluster your current kubectl context.
  kind create cluster --config kind/cluster.yaml --image "$NODE_IMAGE" --wait 120s
fi

# Default namespace for this context only; other contexts are untouched.
kubectl config set-context "$CONTEXT" --namespace="$CLUSTER" >/dev/null

# --context everywhere, so this can never hit another cluster.
kubectl --context "$CONTEXT" apply --server-side -f manifests/
kubectl --context "$CONTEXT" rollout status deployment/web --timeout=180s
kubectl --context "$CONTEXT" get nodes,pods -o wide
