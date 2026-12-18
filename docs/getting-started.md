# 🚀 Quick Start

A step-by-step guide from a clean machine to a running trainer.

## 1. Prerequisites

Common requirements:

- Docker with at least **11 GB RAM** available (12–14 GB recommended) and 6 CPUs.
- Ports **80** and **443** free on the host.
- Python 3.11+ and `curl`.
- Enough free disk space (trainer images are about 4.5 GB plus cluster volumes).

### Windows

1. Install **Docker Desktop** with the WSL2 backend.
2. Limit WSL resource usage in `%USERPROFILE%\.wslconfig` (create the file if it doesn't exist):

   ```ini
   [wsl2]
   memory=11GB
   processors=6
   swap=4GB
   ```

   Restart Docker Desktop after changing the file.
3. Install the tools:

   ```powershell
   winget install Kubernetes.kind Kubernetes.kubectl Helm.Helm
   ```

4. Make sure Python is available in PATH (`python --version`).

### Linux

- Docker Engine (rootless Docker cannot bind ports 80/443 without extra configuration) plus `kind`, `kubectl`, `helm`, `python3`, `curl`.
- If Docker rejects your user after installation, add the user to the `docker` group and log in again.

### macOS

- Docker Desktop (or another Docker with localhost port mapping support) with 11+ GB RAM allocated.
- Install tools via Homebrew:

  ```bash
  brew install kind kubectl helm python
  ```

Verify the tools:

```bash
kind version
kubectl version --client
helm version
python --version   # or python3 --version
```

## 2. Launch the trainer

Windows (PowerShell):

```powershell
cd E:\k8s-troubleshooting
.\lab.ps1 up
```

Linux / macOS:

```bash
cd k8s-troubleshooting
chmod +x lab.sh
./lab.sh up
```

What happens during `up`:

1. `cluster` — creates the `retail-lab` kind cluster (3 nodes), installs Calico, ingress-nginx, and metrics-server.
2. `app` — deploys retail-store-sample-app and the Ingress.
3. `backup` — creates PVC `db-backups` and CronJob `catalog-db-backup`.
4. `monitoring` — installs kube-prometheus-stack, alerts, and the Grafana dashboard.
5. `logging` — installs ECK (Elasticsearch, Kibana), the index template, and Fluent Bit.
6. `ready` — waits for Grafana and imports Kibana saved objects.
7. `status` — prints pod status.

> **Time.** The first run takes up to **60 minutes**: images (~4.5 GB) are downloaded from the internet. Subsequent runs on a live cluster take a few minutes. `Total time: N.N min` is printed at the end.

## 3. Accessing the interfaces

| What | Windows command | Linux / macOS command | URL | Login |
|---|---|---|---|---|
| Store (UI) | — | — | <http://localhost> | — |
| Grafana | `.\lab.ps1 grafana` | `./lab.sh grafana` | <http://localhost:3000> | `admin` / `admin` |
| Kibana | `.\lab.ps1 kibana` | `./lab.sh kibana` | <https://localhost:5601> | `elastic` / password |

Elasticsearch / Kibana password:

```bash
kubectl get secret -n logging lab-es-elastic-user -o go-template="{{.data.elastic | base64decode}}"
```

Notes:

- Kibana uses **HTTPS** with a self-signed certificate (ECK default) — accept the browser warning.
- `grafana` and `kibana` run `kubectl port-forward` in the foreground, so keep them in separate terminal windows.
- The UI is reachable on port 80 only because Docker maps 80/443 to the control-plane node. If `localhost` doesn't open, see [operations.md](operations.md#known-caveats).

## 4. Health check

```powershell
.\lab.ps1 status      # or ./lab.sh status
```

Expected result:

- in `retail`, all pods are `Running`, and Job pods are `Completed` (new backup pods appear periodically);
- in `monitoring`, all pods are `Running`;
- in `logging`, Elasticsearch and Kibana are `Running` (Kibana may take a few minutes to start).

Additionally:

```bash
kubectl get nodes
kubectl top nodes
```

## 5. First steps

1. Open <http://localhost> — the store should load.
2. Open Grafana and go to the **Retail store overview** dashboard.
3. Open Kibana and go to **Discover** (data view `k8s-*`), then check the *Retail: ...* saved searches.
4. Read [troubleshooting.md](troubleshooting.md) and [chaos-game.md](chaos-game.md).

## 6. Stop and clean up

```powershell
.\lab.ps1 down        # or ./lab.sh down
```

This deletes the kind cluster completely, including all data (PVCs, logs, cluster state). The next `up` creates everything from scratch.

To delete the cluster manually:

```bash
kind delete cluster --name retail-lab
```
