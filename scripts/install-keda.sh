#!/usr/bin/env bash
# Installs the KEDA operator (cluster-scoped, includes the CRDs the demo needs).
# Idempotent: safe to re-run.
set -euo pipefail

KEDA_NAMESPACE="${KEDA_NAMESPACE:-keda}"
KEDA_VERSION="${KEDA_VERSION:-2.20.2}"

helm repo add kedacore https://kedacore.github.io/charts >/dev/null 2>&1 || true
helm repo update kedacore >/dev/null

helm upgrade --install keda kedacore/keda \
  --namespace "$KEDA_NAMESPACE" --create-namespace \
  --version "$KEDA_VERSION" \
  --wait --timeout 5m

echo
kubectl get deploy -n "$KEDA_NAMESPACE"
echo
echo "CRDs registered:"
kubectl get crd | grep keda.sh
