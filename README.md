# KEDA + Redis: event-driven autoscaling on queue depth

A worker drains a Redis list. KEDA watches **how deep that list is** and scales the
worker Deployment between 0 and 10 replicas. Nothing scales on CPU or memory.

The manifests are built against the [official KEDA Redis Lists scaler
reference](https://keda.sh/docs/latest/scalers/redis-lists/) and the [ScaledObject
spec](https://keda.sh/docs/latest/reference/scaledobject-spec/).

Every manifest here was deployed to a live cluster and the scaling run at the bottom
is real output, not illustrative.

## Layout

```
charts/keda-redis-demo/
  templates/redis.yaml          Redis Deployment + Service + password Secret
  templates/worker.yaml         the scale target: a BRPOP loop, no KEDA awareness
  templates/scaledobject.yaml   TriggerAuthentication + ScaledObject (the actual KEDA wiring)
  templates/producer-job.yaml   optional one-shot burst generator
scripts/install-keda.sh         installs the KEDA operator + CRDs
scripts/load.sh                 push N messages / read depth / drain
scripts/watch.sh                live queue-depth vs replica-count table
scripts/cleanup.sh              tear down
```

Both workloads run the stock public `redis:7-alpine` image — `redis-cli` *is* the
worker — so there is nothing to build, no registry, and no image pull secret.

## Reproduce

**Prerequisites:** a running cluster, `kubectl` pointed at it, Helm 3. Tested on
Kubernetes v1.33 with Helm v3.19 and KEDA 2.20.2.

### 1. Install the KEDA operator

KEDA is cluster-scoped and owns the CRDs the demo chart references, so it must go in
first — `helm install` of the demo will fail with `no matches for kind "ScaledObject"`
otherwise.

```bash
./scripts/install-keda.sh
```

Expect three Deployments Ready in the `keda` namespace (`keda-operator`,
`keda-operator-metrics-apiserver`, `keda-admission-webhooks`) and six `keda.sh` CRDs.

### 2. Install the demo

```bash
helm upgrade --install demo charts/keda-redis-demo \
  -n keda-demo --create-namespace --wait
```

### 3. Confirm it scaled to zero

```bash
kubectl get scaledobject,hpa,deploy -n keda-demo
```

`READY=True`, `ACTIVE=False`, and the worker at `0/0`. KEDA created an HPA named
`keda-hpa-demo-worker` and then scaled the Deployment to zero because the queue is
empty. **Wait for `READY=True` before moving on** — if it says `False`, see
Troubleshooting.

### 4. Watch and generate load

In one terminal:

```bash
./scripts/watch.sh
```

In another:

```bash
./scripts/load.sh 100      # push 100 messages
./scripts/load.sh depth    # current depth
./scripts/load.sh drain    # empty the queue
```

Or push from inside the cluster as a Helm-managed Job:

```bash
helm upgrade demo charts/keda-redis-demo -n keda-demo \
  --set producer.enabled=true --set producer.count=60
```

### 5. What you should see

Real output from `scripts/watch.sh` after `./scripts/load.sh 100`:

```
TIME         DEPTH   DESIRED   READY
13:26:28        97         1       1     <- 0 -> 1, KEDA activates on the first message
13:26:39        94         2       1
13:26:50        88         4       2     <- doubling every 15s per the scaleUp policy
13:27:07        65         8       5
13:27:13        52         8       8
13:27:36         0         8       8     <- queue drained, ~68s for 100 jobs
13:27:58         0         8       8     <- cooldownPeriod still running
13:28:04         0         0       0     <- back to zero
```

Scale-up stops at 8 rather than reaching `maxReplicaCount: 10` because the queue
drained before KEDA needed another doubling — not a cap being hit.

### 6. Clean up

```bash
./scripts/cleanup.sh          # demo only
./scripts/cleanup.sh --all    # also removes the KEDA operator
```

## How the scaling decision is made

```
desired replicas = clamp( ceil(queue_depth / listLength), minReplicaCount, maxReplicaCount )
```

`listLength` is an **average target per replica**, not a total. With `listLength: "5"`
and 100 queued jobs KEDA asks for 20 and the HPA clamps to `maxReplicaCount`.

Two distinct mechanisms, which is why there are two sets of knobs:

- **0 → 1** is KEDA's own; it fires when depth exceeds `activationListLength` (0 here,
  so any single message wakes it) and is *not* governed by the HPA behavior policies.
- **1 → N** is a standard HPA that KEDA creates and feeds, so
  `advanced.horizontalPodAutoscalerConfig.behavior` applies there.

Key values in `values.yaml`:

| Value | Default | Effect |
|---|---|---|
| `keda.listLength` | `"5"` | target queued jobs per replica |
| `keda.activationListLength` | `"0"` | depth that lifts the workload off zero |
| `keda.minReplicaCount` | `0` | `0` enables scale-to-zero |
| `keda.maxReplicaCount` | `10` | ceiling |
| `keda.pollingInterval` | `5` | how often KEDA reads `LLEN` (KEDA default: 30) |
| `keda.cooldownPeriod` | `30` | idle time before the last replica goes (KEDA default: 300) |
| `worker.processingSeconds` | `3` | simulated work per message |

`pollingInterval` and `cooldownPeriod` are tuned short so the demo reacts on a
human timescale. **Raise both toward the KEDA defaults for anything real** — a 5s
poll against a production Redis is a lot of pointless traffic, and a 30s cooldown
will thrash replicas on bursty queues.

## Troubleshooting

**`ScaledObject` stuck at `READY=False`.** Check the reason:

```bash
kubectl get scaledobject demo-worker -n keda-demo \
  -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.message}{"\n"}{end}'
```

The one you are most likely to hit — and which this chart is specifically written to
avoid — is:

```
ScaledObjectCheckFailed: connection to redis failed:
  dial tcp: lookup demo-redis on 10.96.0.10:53: no such host
```

**The KEDA operator resolves the trigger's `address` from its own namespace, not from
the workload's.** A short service name like `demo-redis` works fine for the worker
(same namespace) but is NXDOMAIN for the operator sitting in `keda`, so no HPA is ever
created and nothing scales. `templates/_helpers.tpl` always emits the fully qualified
`<release>-redis.<namespace>.svc.cluster.local:6379` for this reason. If you point
`redis.address` at your own Redis, qualify it the same way.

**Nothing scales but the ScaledObject is Ready.** Confirm the trigger is watching the
key the worker actually drains — `keda.listName` and the worker's `LIST_NAME` both come
from `worker.listName`, so they only diverge if you override one:

```bash
./scripts/load.sh depth
kubectl logs -n keda deploy/keda-operator --tail=50 | grep demo-worker
```

**Worker replicas snap back after `helm upgrade`.** `templates/worker.yaml` deliberately
omits `spec.replicas`. The HPA owns that field; setting it in the chart means every
upgrade stomps the live count and fights the autoscaler.

## Notes for adapting this beyond a demo

- **`BRPOP` loses in-flight messages.** A message popped but not finished when the pod
  gets SIGTERM is gone — and scale-down sends SIGTERM by design. Real queues use
  `BRPOPLPUSH` onto a processing list plus an ack, so an interrupted message is
  recoverable. The worker here traps SIGTERM and finishes its current message, which
  narrows the window but does not close it.
- **Redis here is a single pod with an `emptyDir`.** A restart loses the queue. Fine for
  a demo, not for anything else.
- **The password is in plain `values.yaml`.** Real deployments should source that Secret
  from External Secrets or Sealed Secrets; KEDA's `TriggerAuthentication` reads whatever
  Secret you point it at, so nothing else in the chart changes.
- **`fallback`** is set to hold 1 replica after 3 consecutive scaler failures, so a Redis
  outage degrades to a fixed replica count instead of collapsing the workload to zero.
