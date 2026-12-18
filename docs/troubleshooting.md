# 🧭 Troubleshooting

A universal workflow for finding the root cause of an incident in this trainer. The runbooks in [runbooks/](runbooks/README.md) are ready-made solutions for specific problems; first learn to follow this workflow, and use the runbooks for self-checking.

## How to think about an incident

Kubernetes has a **desired state** (manifests in the repository: `app/kubernetes.yaml`, `backup/backup-cronjob.yaml`) and an **actual state** (the cluster). A symptom is a mismatch between them. The cause always shows up in one of these layers:

```text
desired state · ReplicaSet · scheduler · kubelet/image · container
· readiness · Service/Endpoints · Ingress · NetworkPolicy · dependencies (DB, secrets, PVC)
```

Quick chain of questions:

1. **Who is affected?** The UI, a single service, backups, or the whole cluster?
2. **Does the pod exist?** If not — why isn't it created (Deployment, ReplicaSet, quotas)?
3. **Is the pod scheduled?** If `Pending` — why can't the scheduler place it (resources, PVC)?
4. **Is the container created?** If `CreateContainerConfigError` / `ImagePullBackOff` — what do the Events in `describe pod` say?
5. **Is the container running?** If `CrashLoopBackOff` — what do the logs say (`--previous`)?
6. **Is the pod Ready?** If `Running 0/1` — what does the readiness probe say, and is the pod in `Endpoints`?
7. **Does traffic reach it?** If the pod is Ready but requests fail — Service, Ingress, NetworkPolicy, DNS.
8. **What do monitoring and logs say?** Grafana shows symptoms (restarts, 5xx, waiting reason); Kibana shows application errors.

## Investigation workflow

### 1. Capture the symptom

```bash
kubectl get pods -n retail
kubectl get events -n retail --sort-by=.lastTimestamp
kubectl get deploy,rs,statefulset,pvc,cronjob,job -n retail
```

Look at the `READY`, `STATUS`, `RESTARTS`, and `AGE` columns. The most recent events are at the bottom of the `events` output.

### 2. Describe the affected resource

```bash
kubectl describe pod <pod> -n retail
kubectl describe deploy <name> -n retail
```

In `describe pod`, **Events** at the bottom is the most important part: `FailedScheduling`, `Failed to pull image`, `Readiness probe failed`, `CreateContainerConfigError`, `Back-off restarting failed container`, and so on. For a Deployment, look at conditions and rollout events.

### 3. Check the logs

```bash
kubectl logs <pod> -n retail --tail=100
kubectl logs <pod> -n retail --previous --tail=100    # previous container run
kubectl logs deploy/<name> -n retail --tail=50
```

`--previous` is needed when the container has already crashed and restarted (`CrashLoopBackOff`).

### 4. Check the rollout

```bash
kubectl rollout status deploy/<name> -n retail
kubectl rollout history deploy/<name> -n retail
```

`rollout status` hangs if the new pod never becomes available. `rollout history` shows revisions if changes were made via `kubectl`.

### 5. Check Services, Endpoints, and the network

```bash
kubectl get svc,endpoints -n retail
kubectl get ingress -n retail
kubectl get networkpolicy -n retail
```

If `endpoints <service>` is empty (`<none>`), the Service has nowhere to send traffic — usually because pods aren't Ready or the selector doesn't match.

Test from a temporary pod (clean it up after the test):

```bash
kubectl run nettest --rm -i --restart=Never --image=busybox:1.36 -n retail -- wget -qO- -T 5 http://catalog/health
```

### 6. Check configuration and storage

Compare actual values with the manifests in the repository:

```bash
# image and tag
kubectl get deploy ui -n retail -o jsonpath="{.spec.template.spec.containers[0].image}"

# readiness probe path
kubectl get deploy catalog -n retail -o jsonpath="{.spec.template.spec.containers[0].readinessProbe.httpGet.path}"

# securityContext
kubectl get deploy catalog -n retail -o jsonpath="{.spec.template.spec.containers[0].securityContext}"

# secret
kubectl get secret catalog-db -n retail -o go-template='{{index .data "RETAIL_CATALOG_PERSISTENCE_PASSWORD" | base64decode}}'

# backup PVC
kubectl get cronjob catalog-db-backup -n retail -o jsonpath="{.spec.jobTemplate.spec.template.spec.volumes[0].persistentVolumeClaim.claimName}"
kubectl get pvc -n retail
```

### 7. Look at Grafana and Kibana

- Grafana: dashboard **Retail store overview** (panels below).
- Kibana: saved searches *Retail: ...* (below).

### 8. One hypothesis · one change · verification

Don't make several changes at once. Fix one thing, verify the symptom is gone, and only then move on.

## Pod state reference

| State | Meaning | Where to look |
|---|---|---|
| `Pending` | Pod isn't scheduled yet or is waiting for a resource/volume | `describe pod`, Events (`FailedScheduling`); check nodes, resources, PVC |
| `ContainerCreating` | Image is pulling or a volume is mounting | Events; may soon become `ImagePullBackOff` |
| `ImagePullBackOff` / `ErrImagePull` | Image cannot be pulled (wrong tag, no access, registry unavailable) | `describe pod`: `Failed to pull image`, `Back-off pulling image` |
| `CreateContainerConfigError` | Container cannot be created: config/secret/securityContext | `describe pod`, Events (e.g., `runAsNonRoot and image will run as root`) |
| `CrashLoopBackOff` | Container starts and crashes; kubelet backs off between restarts | `kubectl logs <pod> --previous`, `RESTARTS` grows |
| `Running 0/1` (or `0/2`) | Process is alive, but the pod isn't Ready | `describe pod`: `Readiness probe failed`; `endpoints`; probe path/port |
| `Running 1/1` | Healthy | Check endpoints, logs, UI |
| `Completed` | Container exited successfully (normal for a Job/CronJob) | `kubectl logs job/<name> -n retail` |
| `Error` | Container exited with an error | `kubectl logs`, `describe pod`, `describe job` |
| `Evicted` | Pod was evicted due to resource pressure | `describe pod`, `kubectl describe node`, Docker memory |
| `Terminating` | Pod is shutting down | If stuck for a long time — finalizers, volumes, node |

Deployment specifics:

- **`Unavailable` replicas** — the new pod isn't passing readiness or isn't being created; see `rollout status`, `get replicaset`, `describe pod`.
- **`rollout undo` and `kubectl apply`** — if the Deployment was managed via `kubectl apply`, `rollout undo` does not update the `last-applied-configuration` annotation. After a manual rollback, apply the repository manifest (`kubectl apply -n retail -f app/kubernetes.yaml`) to avoid surprises.

## Grafana: *Retail store overview* dashboard

Launch: `.\lab.ps1 grafana` or `./lab.sh grafana` at <http://localhost:3000> (`admin` / `admin`). The dashboard is provisioned automatically from ConfigMap `retail-dashboards`.

| Panel | What it shows | When it's useful |
|---|---|---|
| **Pods not Ready** | Number of non-Ready pods in `retail` | Any failure: immediately shows the scope |
| **Container restarts (5m)** | Container restarts over 5m | `CrashLoopBackOff`, unstable application |
| **Unavailable replicas** | Unavailable Deployment replicas | Stuck rollout, new pod not created or not Ready |
| **Failed backup jobs** | Backup Jobs with Failed status | Do **not** show a Pending pod (it isn't Failed); `mysqldump` errors |
| **Restarts per pod** | Restart graph per pod | Find which exact pod is crash-looping |
| **Ready endpoints per service** | Number of ready endpoints per Service | `readiness_broken`, `network_deny` (if endpoints disappear) |
| **CPU per pod (cores)** | CPU usage per pod | Baseline, looking for saturation |
| **Memory per pod (bytes)** | Memory usage per pod | Memory leaks, OOM, resource pressure |
| **HTTP 5xx per pod (Java services, if exposed)** | 5xx responses if the app exposes HTTP metrics | UI/API errors after a DB or network failure |
| **Containers waiting by reason** | `kube_pod_container_status_waiting_reason`: `ImagePullBackOff`, `ErrImagePull`, `CrashLoopBackOff`, `CreateContainerConfigError` | Directly shows **why** a container isn't starting; an empty panel means nobody is waiting |
| **Minutes since last successful backup** | Minutes since the last successful backup | `pvc_wrong_claim`: the value keeps growing because new Jobs don't complete |

The *Containers waiting by reason* panel only appears when a container is actually waiting; after the fix it becomes empty again.

### Alerts

`PrometheusRule` `retail-lab-alerts` (see [architecture.md](architecture.md#monitoring-namespace-monitoring) for conditions):

| Alert | Meaning |
|---|---|
| `PodCrashLooping` | Container restarts have become frequent |
| `PodNotReady` | Pod has been not Ready for more than 2m |
| `ContainerWaiting` | Container is waiting with a reason from the list (`ImagePullBackOff`, `CrashLoopBackOff`, ...) |
| `DeploymentUnavailable` | Deployment has unavailable replicas |
| `JobFailed` | Job finished with an error |
| `HighErrorRate` | 5xx share exceeded 5% |

You can view alerts in Prometheus/Grafana (check the rules in Prometheus), but for learning, focus on the primary sources: `kubectl describe`, events, logs.

## Kibana: saved searches

Launch: `.\lab.ps1 kibana` or `./lab.sh kibana` at <https://localhost:5601> (self-signed certificate), user `elastic`, password:

```bash
kubectl get secret -n logging lab-es-elastic-user -o go-template="{{.data.elastic | base64decode}}"
```

Data view — `k8s-*`. Saved searches (Discover, *Retail: ...*):

| Search | What it looks for | When it's useful |
|---|---|---|
| *Retail: all logs* | All logs from the `retail` namespace | General overview of what happened |
| *Retail: errors* | Lines containing `error` | `wrong_db_password` (`Access denied`), application crashes |
| *Retail: timeouts and refused connections* | Timeout / refused / connection errors | `network_deny`, unreachable services |
| *Retail: database access and startup* | Database access and application startup | `wrong_db_password`: check whether `catalog` came up after the fix |
| *Retail: backup job logs* | Backups Job logs | Verify `backup OK: catalog-....sql`, look for `mysqldump` errors |

Important: logs from pods that never started a container (`ImagePullBackOff`, `CreateContainerConfigError`, `Pending`) **do not appear** in Kibana — use `kubectl describe pod` (Events) for those. Also, shipping logs to Elasticsearch has a small delay.

## Common pitfalls

- **`Running` ≠ healthy.** Look at the `READY` column (`0/1` means not Ready) and `endpoints`.
- **`RESTARTS` is historical.** After a fix, the counter may stay > 0; watch the trend over time and look at new logs.
- **Events are short-lived.** If the incident happened a while ago, some events are already gone — rely on `describe`, logs, and metrics.
- **Pod not Ready ≠ broken container.** A readiness failure only removes the pod from `Endpoints`; the process inside can still be running.
- **Logs, not statuses.** `CrashLoopBackOff` is a consequence; the cause is in the container logs (often with `--previous`).
- **Secrets are read at startup.** Changing a Secret does not update already running containers — run `rollout restart deploy/...`.
- **NetworkPolicy doesn't appear in events.** It's only visible via `kubectl get networkpolicy` / `describe networkpolicy` and a traffic test from another pod. Without Calico, policies don't work.
- **Backup Pending ≠ Failed.** A Pending Job doesn't trigger `JobFailed`; the sign of trouble is the growing *Minutes since last successful backup* panel and a `Pending` pod in `kubectl get pods`.
- **Compare with the manifest.** `app/kubernetes.yaml` and `backup/backup-cronjob.yaml` are the source of truth. If the cluster drifted from them, restore the manifest: `kubectl apply -n retail -f app/kubernetes.yaml` or `kubectl apply -n retail -f backup/backup-cronjob.yaml`.
- **Clean up experiments.** `nettest`, `test-1`, `test-2`, and Pending Jobs after `pvc_wrong_claim` can all be deleted.

## 🩺 Symptom to runbook

| Symptom | Runbook |
|---|---|
| Pod disappeared / restarted without a clear reason | [01-kill-pod.md](runbooks/01-kill-pod.md) |
| `ImagePullBackOff` / `ErrImagePull` | [02-bad-image.md](runbooks/02-bad-image.md) |
| Pod `0/1`, empty `endpoints`, `Readiness probe failed` | [03-readiness-probe.md](runbooks/03-readiness-probe.md) |
| `catalog` in `CrashLoopBackOff`, `Access denied (1045)` | [04-wrong-db-password.md](runbooks/04-wrong-db-password.md) |
| Timeouts to a service, NetworkPolicy present | [05-network-policy.md](runbooks/05-network-policy.md) |
| `CreateContainerConfigError`, `runAsNonRoot` | [06-security-context.md](runbooks/06-security-context.md) |
| Backup Job `Pending`, PVC `not found` | [07-pvc-backup.md](runbooks/07-pvc-backup.md) |
