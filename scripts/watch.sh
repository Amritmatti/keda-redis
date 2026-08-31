#!/usr/bin/env bash
# Side-by-side view of queue depth vs. replica count -- the whole point of the demo.
set -euo pipefail

NAMESPACE="${NAMESPACE:-keda-demo}"
RELEASE="${RELEASE:-demo}"
LIST_NAME="${LIST_NAME:-jobs}"

SECRET="${RELEASE}-redis-auth"
PASSWORD="$(kubectl get secret "$SECRET" -n "$NAMESPACE" -o jsonpath='{.data.redis_password}' | base64 -d)"
POD="$(kubectl get pod -n "$NAMESPACE" \
        -l "app.kubernetes.io/instance=${RELEASE},app.kubernetes.io/component=redis" \
        -o jsonpath='{.items[0].metadata.name}')"

printf '%-10s %8s %10s %8s\n' TIME DEPTH REPLICAS READY
while true; do
  depth="$(kubectl exec -n "$NAMESPACE" "$POD" -- redis-cli -a "$PASSWORD" --no-auth-warning LLEN "$LIST_NAME" 2>/dev/null || echo '?')"
  spec="$(kubectl get deploy "${RELEASE}-worker" -n "$NAMESPACE" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo '?')"
  ready="$(kubectl get deploy "${RELEASE}-worker" -n "$NAMESPACE" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo 0)"
  printf '%-10s %8s %10s %8s\n' "$(date +%H:%M:%S)" "$depth" "$spec" "${ready:-0}"
  sleep 3
done
