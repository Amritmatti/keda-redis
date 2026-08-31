#!/usr/bin/env bash
# Removes the demo. Pass --all to remove the KEDA operator too.
set -euo pipefail

NAMESPACE="${NAMESPACE:-keda-demo}"
RELEASE="${RELEASE:-demo}"

helm uninstall "$RELEASE" -n "$NAMESPACE" 2>/dev/null || true
kubectl delete namespace "$NAMESPACE" --ignore-not-found

if [ "${1:-}" = "--all" ]; then
  helm uninstall keda -n keda 2>/dev/null || true
  kubectl delete namespace keda --ignore-not-found
fi
echo "done"
