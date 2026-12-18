# 🖼️ 02. Non-existent image tag (`bad_image`)

[📋 All problems](README.md)

| | |
|---|---|
| **Chaos scenario** | `bad_image` |
| **Component** | Deployment `ui` (namespace `retail`) |
| **What is broken** | the `ui` image tag was changed to `public.ecr.aws/aws-containers/retail-store-sample-ui:9.9.9-nonexistent` |
| **Typical symptom** | new `ui` pod in `ImagePullBackOff` / `ErrImagePull`; the old pod keeps running |

## Symptom

- `kubectl get pods -n retail -l app.kubernetes.io/name=ui` shows the old pod `1/1 Running` and a new pod in `ImagePullBackOff` (or `ErrImagePull` / `ContainerCreating`);
- `kubectl describe pod <new-ui-pod> -n retail` (Events): `Failed to pull image "...:9.9.9-nonexistent" ... not found`, `Error: ErrImagePull`, `Back-off pulling image`;
- `kubectl rollout status deploy/ui -n retail` does not finish: new replicas are unavailable;
- the site may still load because the old pod is serving traffic;
- in Grafana, the **Containers waiting by reason** panel shows `ImagePullBackOff`; after 2 minutes the `ContainerWaiting` alert fires.

## Diagnosis

1. `ui` pods:

   ```bash
   kubectl get pods -n retail -l app.kubernetes.io/name=ui
   ```

2. Image in the Deployment:

   ```bash
   kubectl get deploy ui -n retail -o jsonpath="{.spec.template.spec.containers[0].image}"
   ```

   It should be `...:9.9.9-nonexistent` instead of `...:1.6.3`.

3. Events of the new pod:

   ```bash
   kubectl describe pod <new-ui-pod> -n retail
   ```

4. The correct tag from the manifest is in `app/kubernetes.yaml` (`retail-store-sample-ui:1.6.3`).

5. Rollout status:

   ```bash
   kubectl rollout status deploy/ui -n retail
   ```

## Fix

### A. Roll back the rollout

```bash
kubectl rollout undo deploy/ui -n retail
```

> **Warning.** `ui` is managed via `kubectl apply`, so `rollout undo` does not update the `kubectl.kubernetes.io/last-applied-configuration` annotation. After a manual rollback, apply the manifest: `kubectl apply -n retail -f app/kubernetes.yaml`.

### B. Fix the image tag manually

First check the container name:

```bash
kubectl get deploy ui -n retail -o jsonpath="{.spec.template.spec.containers[*].name}"
```

Then set the correct image (the container name is `ui`):

```bash
kubectl set image deploy/ui ui=public.ecr.aws/aws-containers/retail-store-sample-ui:1.6.3 -n retail
```

### C. Revert chaos

```bash
python chaos/chaos.py reset bad_image
```

Restores the image from the snapshot and triggers a new rollout.

## Verify

```bash
kubectl rollout status deploy/ui -n retail --timeout=300s
kubectl get pods -n retail -l app.kubernetes.io/name=ui
```

Expect the `ui` pod to be `1/1 Running`; the old ReplicaSet scales to 0. Open <http://localhost>. The **Containers waiting by reason** panel becomes empty, and the `ContainerWaiting` alert resolves.

## Notes

- `ImagePullBackOff` and `ErrImagePull` are phases of one issue: the image could not be pulled.
- If the tag is correct but the image still doesn't pull, check registry access and `imagePullSecrets` (in this trainer all images are public, so there is no `imagePullSecrets`).
