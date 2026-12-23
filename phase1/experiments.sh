#!/usr/bin/env bash
# Phase 1 experiments: watch the API and the control loop at work.
# Needs `make up` first. Ends with the cluster matching manifests/ again.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

k() { kubectl --context kind-kubelab -n kubelab "$@"; }
section() { printf '\n=== %s\n' "$*"; }
run() { printf '$ kubectl %s\n' "$*"; k "$@"; }
pods() { k get pods -l app=web --sort-by=.metadata.name -o custom-columns='POD:.metadata.name,UID:.metadata.uid,IP:.status.podIP,NODE:.spec.nodeName'; }
owners() {
  k get deployment,replicaset,pod -l app=web -o json | jq -r '
    .items[] | "\(.kind)/\(.metadata.name)  <-  " +
      ((.metadata.ownerReferences // []) | map("\(.kind)/\(.name)") | join(",") | if . == "" then "(no owner)" else . end)'
}
managers() {
  k get deployment web -o json --show-managed-fields | jq -r '
    .metadata.managedFields[] |
      "\(.manager)  op=\(.operation)  subresource=\(.subresource // "-")  owns replicas: \(.fieldsV1["f:spec"]["f:replicas"] != null)"'
}

k get deployment web >/dev/null || { echo "Run 'make up' first." >&2; exit 1; }

section "1. The control plane is itself Pods"
run -n kube-system get pods -o wide

section "2. Everything is an API object"
printf 'resource kinds served: '; k api-resources --no-headers | wc -l | tr -d ' '
printf 'API groups besides core: '; k get --raw /apis | jq '.groups | length'
run explain deployment.spec.strategy.type

section "3. Ownership chain"
owners

section "4. Delete every Pod; the ReplicaSet replaces them"
echo "before:"; pods
run delete pod -l app=web --wait=true
k rollout status deployment/web --timeout=120s
echo "after:"; pods

section "5. Relabel one Pod; it stops counting and a replacement appears"
victim=$(k get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
run label pod "$victim" app=quarantined --overwrite
k rollout status deployment/web --timeout=120s
k wait --for=condition=Ready pod -l app=web --timeout=120s >/dev/null
k get pods -L app
printf 'owner of %s: ' "$victim"
k get pod "$victim" -o json | jq -c '.metadata.ownerReferences // "none"'
run delete pod "$victim"

section "6. Field ownership: who owns spec.replicas?"
echo "after server-side apply:"; managers
run scale deployment web --replicas=4
echo "after kubectl scale:"; managers

section "7. The file and the cluster now disagree"
echo '$ kubectl diff --server-side -f manifests/   (without --force-conflicts)'
k diff --server-side -f manifests/; echo "exit code: $?"
echo '$ kubectl apply --server-side -f manifests/'
k apply --server-side -f manifests/; echo "exit code: $?"
echo '$ kubectl apply --server-side --force-conflicts -f manifests/'
k apply --server-side --force-conflicts -f manifests/; echo "exit code: $?"
k rollout status deployment/web --timeout=120s
managers

section "8. Delete the Deployment; its dependents are garbage-collected"
run delete deployment web --cascade=foreground
k get deployment,replicaset,pod
echo "recreate it from the file:"
k apply --server-side -f manifests/
k rollout status deployment/web --timeout=120s

section "9. Recent events"
k get events --sort-by=.lastTimestamp -o custom-columns='REASON:.reason,OBJECT:.involvedObject.kind,MESSAGE:.message' | tail -15
