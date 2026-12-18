# 🔐 04. Wrong database password (`wrong_db_password`)

[📋 All problems](README.md)

| | |
|---|---|
| **Chaos scenario** | `wrong_db_password` |
| **Component** | Secret `catalog-db` and Deployment `catalog` (namespace `retail`) |
| **What is broken** | key `RETAIL_CATALOG_PERSISTENCE_PASSWORD` was replaced with an invalid password; `catalog` was restarted |
| **Typical symptom** | `catalog` in `CrashLoopBackOff`, logs show `Error 1045 (28000): Access denied for user ...` |

## Symptom

- `kubectl get pods -n retail -l app.kubernetes.io/name=catalog` shows `CrashLoopBackOff`, `RESTARTS` is growing;
- logs show: `failed to initialize database, got error Error 1045 (28000): Access denied for user 'catalog'@'...' (using password: YES)`;
- <http://localhost> opens, but the catalog/product page returns an error (5xx) or is empty;
- in Grafana: **Container restarts (5m)** > 0, **Unavailable replicas** = 1, possibly 5xx;
- in Kibana, the *Retail: errors* and *Retail: database access and startup* searches show `Access denied`.

## Diagnosis

1. `catalog` pods:

   ```bash
   kubectl get pods -n retail -l app.kubernetes.io/name=catalog
   ```

2. Logs from the current and previous container:

   ```bash
   kubectl logs deploy/catalog -n retail --tail=50
   kubectl logs <catalog-pod> -n retail --previous --tail=50
   ```

   Look for `Access denied` / `1045` / `failed to initialize database`.

3. Make sure MySQL is healthy (the problem is not there):

   ```bash
   kubectl get statefulset catalog-mysql -n retail
   kubectl get pods -n retail
   kubectl logs statefulset/catalog-mysql -n retail --tail=20
   ```

   Pod `catalog-mysql-0` should be `1/1 Running`.

4. Check the Secret and compare with the manifest:

   ```bash
   kubectl get secret catalog-db -n retail -o go-template='{{index .data "RETAIL_CATALOG_PERSISTENCE_PASSWORD" | base64decode}}'
   ```

   In `app/kubernetes.yaml` (Secret `catalog-db`) there should be the correct value. `catalog` gets environment variables from the Secret via `envFrom`, so it reads the password only when the container starts.

## Fix

### A. Restore the manifest and restart `catalog`

```bash
kubectl apply -n retail -f app/kubernetes.yaml
kubectl rollout restart deploy/catalog -n retail
```

> **Important.** The restart is required: changing a Secret alone does not update environment variables in already running containers.

### B. Revert chaos

```bash
python chaos/chaos.py reset wrong_db_password
```

Restores the original (base64) Secret value from the snapshot and runs `rollout restart deploy/catalog` itself.

## Verify

```bash
kubectl rollout status deploy/catalog -n retail --timeout=300s
kubectl get pods -n retail -l app.kubernetes.io/name=catalog
kubectl logs deploy/catalog -n retail --tail=30
```

- pod `1/1 Running`, `RESTARTS` stops growing (the counter may stay > 0 from before — that's history);
- logs have no `Access denied` and show a successful startup (`Database migration complete` / application startup);
- <http://localhost> shows products; Grafana 5xx and restarts drop.

## Notes

- `RESTARTS` is a cumulative counter: it does not reset to zero after the fix; watch that no new restarts appear.
- If the Secret is already correct but the pod hasn't updated, check whether `rollout restart` ran and whether the Deployment created a new pod.
- MySQL does not need a restart: the server is healthy; the problem is the client credentials.
