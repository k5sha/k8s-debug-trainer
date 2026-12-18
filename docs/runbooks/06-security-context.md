# 👤 06. Broken container security context (`security_context`)

[📋 All problems](README.md)

| | |
|---|---|
| **Chaos scenario** | `security_context` |
| **Component** | Deployment `catalog` (namespace `retail`) |
| **What is broken** | `securityContext.runAsUser` was changed from `1000` to `0` while `runAsNonRoot: true` |
| **Typical symptom** | new `catalog` pod in `CreateContainerConfigError`; rollout is stuck |

## Symptom

- `kubectl get pods -n retail -l app.kubernetes.io/name=catalog` shows a new pod in `CreateContainerConfigError`;
- `kubectl rollout status deploy/catalog -n retail` hangs waiting for available replicas;
- `kubectl describe pod` (Events): `Error: container has runAsNonRoot and image will run as root` (or a similar `runAsNonRoot` message);
- the container is never created, so there are no application logs;
- the old pod may still be running while the new one isn't ready (depends on update timing).

## Diagnosis

1. Pods:

   ```bash
   kubectl get pods -n retail -l app.kubernetes.io/name=catalog
   ```

2. Describe (Events section):

   ```bash
   kubectl describe pod <catalog-pod> -n retail
   ```

   Look for `CreateContainerConfigError` / `runAsNonRoot`.

3. securityContext in the Deployment:

   ```bash
   kubectl get deploy catalog -n retail -o jsonpath="{.spec.template.spec.containers[0].securityContext}"
   ```

   You'll see `runAsUser: 0` and `runAsNonRoot: true`. In `app/kubernetes.yaml` it's `runAsUser: 1000`.

4. Rollout status:

   ```bash
   kubectl rollout status deploy/catalog -n retail
   ```

## Fix

### A. Roll back the rollout

```bash
kubectl rollout undo deploy/catalog -n retail
```

### B. Fix the UID with a patch

```bash
kubectl patch deploy catalog -n retail --type=strategic --patch-file docs/runbooks/patches/catalog-runasuser.yaml
```

The patch restores `runAsUser: 1000`.

### C. Restore the manifest

```bash
kubectl apply -n retail -f app/kubernetes.yaml
```

### D. Revert chaos

```bash
python chaos/chaos.py reset security_context
```

Restores the saved UID from the snapshot and triggers a rollout.

## Verify

```bash
kubectl rollout status deploy/catalog -n retail --timeout=300s
kubectl get pods -n retail -l app.kubernetes.io/name=catalog
```

The pod is `1/1 Running`, logs appear, and there are no new `CreateContainerConfigError` events. The UI works.

## Notes

- `CreateContainerConfigError` can also be caused by a missing ConfigMap/Secret or a wrong key; here the reason is written directly in Events (`runAsNonRoot`).
- `runAsNonRoot: true` forbids running as root (`runAsUser: 0`); the safe value is `runAsUser: 1000`, as in this manifest.
- After `rollout undo`, remember the `last-applied-configuration` annotation (see [02-bad-image.md](02-bad-image.md)).
