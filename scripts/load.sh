#!/usr/bin/env bash
# Push work onto the queue, or read its depth, without touching the Helm release.
#
#   ./load.sh 100      push 100 messages
#   ./load.sh depth    print current queue depth
#   ./load.sh drain    empty the queue
set -euo pipefail

NAMESPACE="${NAMESPACE:-keda-demo}"
RELEASE="${RELEASE:-demo}"
LIST_NAME="${LIST_NAME:-jobs}"
ARG="${1:-50}"

SECRET="${RELEASE}-redis-auth"
PASSWORD="$(kubectl get secret "$SECRET" -n "$NAMESPACE" -o jsonpath='{.data.redis_password}' | base64 -d)"

# Run redis-cli inside the Redis pod itself -- no port-forward, no local client.
POD="$(kubectl get pod -n "$NAMESPACE" \
        -l "app.kubernetes.io/instance=${RELEASE},app.kubernetes.io/component=redis" \
        -o jsonpath='{.items[0].metadata.name}')"

rcli() { kubectl exec -n "$NAMESPACE" "$POD" -- redis-cli -a "$PASSWORD" --no-auth-warning "$@"; }

case "$ARG" in
  depth) rcli LLEN "$LIST_NAME" ;;
  drain) rcli DEL "$LIST_NAME" >/dev/null; echo "queue '$LIST_NAME' emptied" ;;
  *)
    # One exec that pushes the whole burst; a kubectl exec per message would be
    # far slower than KEDA's polling interval and blunt the scale-up.
    kubectl exec -n "$NAMESPACE" "$POD" -- sh -c \
      "for i in \$(seq 1 $ARG); do redis-cli -a '$PASSWORD' --no-auth-warning LPUSH '$LIST_NAME' \"job-\$i\" > /dev/null; done"
    echo "pushed $ARG message(s); queue depth is now $(rcli LLEN "$LIST_NAME")"
    ;;
esac
