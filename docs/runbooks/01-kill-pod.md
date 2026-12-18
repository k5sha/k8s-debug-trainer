# 💀 01. Pod disappeared / restarted (`kill_pod`)

[📋 All problems](README.md)

| | |
|---|---|
| **Chaos scenario** | `kill_pod` |
| **Component** | Deployment `catalog` (namespace `retail`) |
| **What is broken** | pod `catalog` was deleted; the ReplicaSet creates a new one |
| **Typical symptom** | new `catalog` pod in `ContainerCreating`; events show `Killing` and `SuccessfulCreate` |

## Symptom

- the `catalog` pod has a low `AGE` (seconds or minutes), and the old pod is gone;
- `kubectl get events -n retail --sort-by=.lastTimestamp` shows `Killing pod/...` and `SuccessfulCreate replicaset/catalog-...`;
- the new pod's `RESTARTS` is `0`, and it quickly becomes `Running 1/1`;
- a brief UI error spike is possible: `catalog` has one replica and `maxUnavailable: 1`, so the service is unavailable while the pod is being recreated.

## Diagnosis

1. `catalog` pods and their age:

   ```bash
   kubectl get pods -n retail -l app.kubernetes.io/name=catalog
   ```

2. Recent events in the namespace:

   ```bash
   kubectl get events -n retail --sort-by=.lastTimestamp
   ```

3. Make sure the new pod was created by the ReplicaSet and isn't crashing:

   ```bash
   kubectl describe pod <catalog-pod> -n retail
   kubectl rollout status deploy/catalog -n retail
   ```

4. Distinguish from `CrashLoopBackOff`: if `RESTARTS` is growing and the pod is old, it's not `kill_pod`. See [04-wrong-db-password.md](04-wrong-db-password.md) and [troubleshooting.md](../troubleshooting.md).

## Fix

### A. Do nothing (fastest)

The ReplicaSet creates a new pod on its own. Wait until it's ready:

```bash
kubectl rollout status deploy/catalog -n retail --timeout=180s
kubectl wait -n retail --for=condition=ready pod -l app.kubernetes.io/name=catalog --timeout=180s
```

### B. Investigate who deleted the pod

`kubectl get events` shows `Killing` but not who initiated it. If this wasn't an expected rollout or chaos, check rollout history and audit/actions from other tools:

```bash
kubectl rollout history deploy/catalog -n retail
```

### C. Revert chaos

```bash
python chaos/chaos.py reset kill_pod
```

The scenario is one-shot: `revert` changes nothing, and `reset` only removes the active record from game state.

## Verify

- `kubectl get pods -n retail -l app.kubernetes.io/name=catalog` shows `1/1 Running`;
- `RESTARTS` is not growing (0 for the new pod);
- <http://localhost> opens;
- recent events have no repeated `Killing`;
- the brief errors in Kibana have stopped (see [troubleshooting.md](../troubleshooting.md)).

## Notes

- This scenario checks your understanding that a pod is a non-declarative object: if it disappears, the ReplicaSet compensates automatically.
- If the pod stays `Pending` for a long time or keeps restarting, the cause is different — look at `describe pod` (Events).
