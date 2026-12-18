# 🚦 03. Readiness probe failing (`readiness_broken`)

[📋 All problems](README.md)

| | |
|---|---|
| **Chaos scenario** | `readiness_broken` |
| **Component** | Deployment `catalog` (namespace `retail`) |
| **What is broken** | the readinessProbe path was changed from `/health` to `/healthz` (returns 404) |
| **Typical symptom** | `catalog` pod in `Running 0/1`, `endpoints catalog` is `<none>`, events show `Readiness probe failed ... 404` |

## Symptom

- `kubectl get pods -n retail -l app.kubernetes.io/name=catalog` shows a new pod `0/1 Running`, `RESTARTS` is usually `0`;
- `kubectl get endpoints catalog -n retail` shows `<none>`: the Service has no ready backends;
- because of the single replica and `maxUnavailable: 1`, the old pod terminates during the update and `catalog` becomes unreachable: `ui` and `checkout` may return errors when calling `catalog`;
- `kubectl rollout status deploy/catalog -n retail` hangs: `Waiting for deployment "catalog" rollout to finish: 0 of 1 updated replicas are available...`;
- in Grafana: **Pods not Ready** = 1, **Unavailable replicas** for `catalog` = 1, **Ready endpoints per service** for `catalog` = 0; Kibana shows errors / timeouts in `ui`.

## Diagnosis

1. Pod state:

   ```bash
   kubectl get pods -n retail -l app.kubernetes.io/name=catalog
   ```

2. Pod events:

   ```bash
   kubectl describe pod <catalog-pod> -n retail
   ```

   Look for `Readiness probe failed: HTTP probe failed with statuscode: 404`.

3. readinessProbe path in the Deployment:

   ```bash
   kubectl get deploy catalog -n retail -o jsonpath="{.spec.template.spec.containers[0].readinessProbe.httpGet.path}"
   ```

   It will be `/healthz`; the correct value in `app/kubernetes.yaml` is `/health`.

4. Service endpoints:

   ```bash
   kubectl get endpoints catalog -n retail
   ```

5. Pod logs:

   ```bash
   kubectl logs <catalog-pod> -n retail --tail=30
   ```

   The application is still alive and may log normally: a readiness failure doesn't mean the container crashed.

## Fix

### A. Fix the probe with a patch

```bash
kubectl patch deploy catalog -n retail --type=strategic --patch-file docs/runbooks/patches/catalog-readiness.yaml
```

The patch restores `path: /health`, after which the Deployment creates a new pod.

### B. Roll back the rollout

```bash
kubectl rollout undo deploy/catalog -n retail
```

Works if the change was made via `kubectl` (including the chaos patch). Remember the `last-applied-configuration` annotation: after a manual rollback, apply `kubectl apply -n retail -f app/kubernetes.yaml`.

### C. Restore the manifest from the repository

```bash
kubectl apply -n retail -f app/kubernetes.yaml
```

Restores the probe (and other Deployment fields) from `app/kubernetes.yaml`.

### D. Revert chaos

```bash
python chaos/chaos.py reset readiness_broken
```

Restores the saved `/health` path and triggers a rollout.

## Verify

```bash
kubectl rollout status deploy/catalog -n retail --timeout=300s
kubectl get endpoints catalog -n retail
kubectl get pods -n retail -l app.kubernetes.io/name=catalog
```

`endpoints catalog` shows the pod IP, the pod is `1/1 Running`, and the rollout completes. The UI loads the catalog again.

## Notes

- A readiness failure does not stop the container: the pod is `Running` but not `Ready`, so it is removed from `Endpoints`.
- If `endpoints` is empty while the pod is `1/1 Running`, check the Service `selector` and pod labels.
- Don't panic over `Pending` instead of `0/1 Running`: check `describe pod`.
