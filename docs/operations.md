# ⚙️ Operations

A reference of commands and caveats for running the trainer. Commands are the same for Windows (`.\lab.ps1`) and Linux / macOS (`./lab.sh`).

## lab.ps1 / lab.sh commands

| Command | What it does |
|---|---|
| `up` | full trainer launch: `cluster · app · backup · monitoring · logging · ready · status`; prints `Total time` |
| `cluster` | creates the kind cluster (if missing), installs Calico, ingress-nginx, metrics-server |
| `app` | applies `app/kubernetes.yaml`, waits for Deployments, applies the Ingress |
| `backup` | applies PVC `db-backups` and CronJob `catalog-db-backup` |
| `monitoring` | Helm release `monitoring` (kube-prometheus-stack), alerts, dashboard ConfigMap |
| `logging` | ECK + Elasticsearch/Kibana, index template, Fluent Bit |
| `ready` | waits for Grafana, waits for Kibana, and imports Kibana saved objects (part of `up`) |
| `status` | shows `retail` pods, CronJob/Jobs, and `monitoring` and `logging` pods |
| `preload` | pulls images from `kind/images.txt` on the host and loads them into kind nodes (optional, slow) |
| `grafana` | port-forward for Grafana at <http://localhost:3000> |
| `kibana` | port-forward for Kibana at <https://localhost:5601> |
| `chaos ...` | wrapper for `chaos/chaos.py` |
| `down` | deletes the kind cluster completely |
| `help` | lists commands |

## How `up` works

```text
cluster · app · backup · monitoring · logging · ready · status
```

- `up` is safe to rerun: an existing cluster is topped up, Helm releases use `helm upgrade --install`, and manifests use `kubectl apply`.
- The first run takes up to 60 minutes (images ~4.5 GB); subsequent runs take a few minutes.
- `ready` at the end guarantees that Grafana is reachable and Kibana has the data view and saved searches.

## Partial runs

When you only need to restart part of the trainer:

```powershell
.\lab.ps1 app           # after editing app/kubernetes.yaml or app/ingress.yaml
.\lab.ps1 monitoring    # after editing monitoring/values.yaml, alerts, or dashboards
.\lab.ps1 logging       # after editing logging/elk.yaml or fluent-bit-values.yaml
.\lab.ps1 ready         # after editing kibana/saved-objects.ndjson or if import failed
```

Typical cases:

- **Dashboard changed** in `monitoring/dashboards/retail-overview.json`: run `.\lab.ps1 monitoring`. ConfigMap `retail-dashboards` is updated, and Grafana's sidecar picks up the change within ~30 seconds.
- **Alerts changed** in `monitoring/alerts.yaml`: run `.\lab.ps1 monitoring` (or `kubectl apply -f monitoring/alerts.yaml`).
- **Kibana saved search changed** in `kibana/saved-objects.ndjson`: run `.\lab.ps1 ready`.
- **App manifest changed** in `app/kubernetes.yaml`: run `.\lab.ps1 app`.

## The `ready` command

`ready` does two things:

1. **Waits for Grafana** — `kubectl wait -n monitoring --for=condition=available deployment/monitoring-grafana --timeout=900s`. This is just a wait: Grafana starts slowly in the trainer, and without it `up` would finish while Grafana is still not ready.
2. **Imports Kibana objects** — waits for Kibana readiness (`label kibana.k8s.elastic.co/name=lab`), reads the `elastic` password from Secret `lab-es-elastic-user`, starts a port-forward on 5601, and sends:

   ```bash
   curl -sk -u "elastic:<password>" -H "kbn-xsrf: true" \
     -F "file=@kibana/saved-objects.ndjson" \
     "https://localhost:5601/api/saved_objects/_import?overwrite=true"
   ```

   The port-forward is stopped after the import.

Why it's needed:

- Grafana picks up dashboards automatically from the ConfigMap via its sidecar, but **Kibana cannot do that** — without a Saved Objects API request, the `k8s-*` data view and saved searches don't exist.
- `overwrite=true` makes the import idempotent: rerunning it is safe.
- If you ran `monitoring` and `logging` manually (without `up`), run `.\lab.ps1 ready` separately.

## The `preload` command

Optional command for pre-pulling images:

1. runs `docker pull` in parallel for images listed in `kind/images.txt` (comments and blank lines are ignored);
2. loads them into all kind nodes via `kind load docker-image --name retail-lab ...`.

The command is slow and is not part of `up`. It helps on a slow internet connection, but can be sensitive to ingress-nginx image digest tags. If you don't need it, just let `up` pull images itself.

## Known caveats

### Kibana

- **HTTPS** only, with a self-signed certificate — this is standard ECK behavior. Accept the warning in the browser.
- If object import failed (for example, Kibana wasn't ready yet), simply rerun `.\lab.ps1 ready` / `./lab.sh ready`.
- To read the `elastic` user's password:

  ```bash
  kubectl get secret -n logging lab-es-elastic-user -o go-template="{{.data.elastic | base64decode}}"
  ```

### Ingress and UI on `localhost`

- Docker only maps ports 80/443 to `retail-lab-control-plane`, so the ingress controller must run on the control-plane:

  ```bash
  kubectl get pods -n ingress-nginx -o wide
  ```

- If `http://localhost` doesn't open, check that the `ingress-nginx-controller` pod is `Running` and its `NODE` is `retail-lab-control-plane`.

### API / kubeconfig access lost

- If `kubectl` returns `EOF` or `connection refused` to `127.0.0.1:<port>`, Docker Desktop may have lost the API port proxy. Check:

  ```bash
  docker port retail-lab-control-plane
  ```

- If the port mapping is missing, recreate the cluster:

  ```powershell
  kind delete cluster --name retail-lab
  .\lab.ps1 up
  ```

- If `kubectl config current-context` is empty or no context is set (for example, `~/.kube/config` was lost) while the cluster is still alive:

  ```bash
  kind export kubeconfig --name retail-lab
  ```

  If `kind export kubeconfig` fails with `container ... is not running`, the control-plane container is stopped or broken; check `docker ps -a`, restart Docker Desktop if needed, or recreate the cluster.

### Grafana

- Grafana starts slowly; liveness/readiness probes in `monitoring/values.yaml` are relaxed (`initialDelaySeconds: 120` / `30`, `timeoutSeconds: 30`). If Grafana is `Restarting`, wait a few minutes and check `kubectl logs -n monitoring deploy/monitoring-grafana --tail=50`.
- If a Helm release is stuck in `pending-install` or `pending-upgrade` after an interrupted run, uninstall it and install it again:

  ```bash
  helm uninstall monitoring -n monitoring
  .\lab.ps1 monitoring
  ```

  The same applies to other releases: `eck` in `elastic-system`, `fluent-bit` in `logging`.

### Windows / PowerShell

- PowerShell 5.1 breaks inline JSON in `kubectl patch -p '{"..."}'` — use `--patch-file` with YAML (all runbook patches are already in `docs/runbooks/patches/`).
- `curl` in PowerShell 5.1 is an alias for `Invoke-WebRequest`; if you need real curl (as in `lab.ps1`), use `curl.exe`.
- If Docker Desktop / WSL runs out of memory (pods `OOMKilled`, `Evicted`, slow starts), check `%USERPROFILE%\.wslconfig`: `memory=11GB`, `processors=6`, `swap=4GB`, then restart Docker Desktop.

### Linux / macOS

- Rootless Docker cannot bind ports 80/443 without extra configuration — use regular (rootful) Docker Engine or configure `net.ipv4.ip_unprivileged_port_start`.
- Ports 80/443 must be free on the host.
- On macOS, Docker Desktop must be allocated enough memory (11+ GB) in its settings.

### Leftovers from experiments

- Pods and Jobs created manually for checks (`nettest`, `test-1`, `test-2`) should be cleaned up:

  ```bash
  kubectl get pods -n retail
  kubectl get jobs -n retail
  kubectl delete pod nettest -n retail --ignore-not-found
  kubectl delete job test-1 test-2 -n retail --ignore-not-found
  ```

- Chaos game state can drift from the cluster if you fixed a failure manually. `python chaos/chaos.py status` shows active scenarios; `python chaos/chaos.py reset` reverts them. For `kill_pod`, rollback changes nothing (it's a one-shot scenario).
- After `pvc_wrong_claim`, an already-created Job may stay `Pending` with the non-existent PVC even after the CronJob is reverted — delete it manually (see [runbooks/07-pvc-backup.md](runbooks/07-pvc-backup.md)).
