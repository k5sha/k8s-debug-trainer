<div align="center">

# 🧪 K8s Debug Trainer

**A hands-on Kubernetes debugging trainer: 🧨 break it, 🔍 diagnose it, 🛠️ fix it.**

A local kind cluster with real incidents on demand — no lectures, just practice.

[![Platforms](https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20macOS-blue?style=flat-square)](docs/getting-started.md)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-kind-326CE5?style=flat-square&logo=kubernetes&logoColor=white)](https://kind.sigs.k8s.io/)
[![Observability](https://img.shields.io/badge/observability-Prometheus%20%2B%20Grafana%20%2B%20ELK-orange?style=flat-square)](docs/architecture.md)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen?style=flat-square)](CONTRIBUTING.md)
[![License: MIT](https://img.shields.io/badge/license-MIT-green?style=flat-square)](LICENSE)

</div>

> 👋 **New here? Don't worry.** This is a local Docker sandbox: break things as much as you want, and recreate the cluster with one command. No lectures or grades — you inject the failure, find the root cause, and fix it yourself.

## 🎯 About

**K8s Debug Trainer** is an open-source (MIT) trainer for practicing Kubernetes troubleshooting and incident response on top of [retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app).

One `up` command brings up a full 3-node kind cluster: a sample retail store, Prometheus/Grafana, Elasticsearch/Kibana with Fluent Bit, and database backups to a PVC. Then chaos scenarios break the cluster while you learn to read real signals — pod states, events, `describe`, logs, endpoints, NetworkPolicy, secrets, PVCs, metrics, and logs.

**Who it's for:**

- 🧑‍💻 DevOps / SRE / backend engineers who want to feel more confident with Kubernetes;
- 🎓 anyone preparing for interviews or wanting to practice realistic failure scenarios without fear of breaking things;
- 👥 teams — play together: one person injects a failure, the others diagnose it.

## ✨ Why it's fun

- 🧨 **7 real failure scenarios** — from `ImagePullBackOff` and `CrashLoopBackOff` to NetworkPolicy, `securityContext`, and a broken backup PVC.
- 🔍 **Real signals, not mocks** — a real broken app, real events, logs, endpoints, and metrics.
- 📊 **Observability out of the box** — Grafana dashboard *Retail store overview* (11 panels), 6 alerts, Kibana data view `k8s-*`, and 5 saved searches.
- 🧭 **Hints without spoilers** — `random` doesn't tell you what broke; `answer` gives direction; runbooks are for self-checking.
- 🖥️ **Windows, Linux, and macOS** — `.\lab.ps1` for PowerShell, `./lab.sh` for bash/zsh.
- 🔁 **Easy rollback** — `reset` restores game state, `down` deletes the cluster completely.
- 📚 **Docs for every step** — quick start, architecture, troubleshooting workflow, and per-problem runbooks.

## 🧰 What's inside

| Layer | Components |
|---|---|
| 🏗️ **Cluster** | kind (1 control-plane + 2 workers), Calico (CNI with NetworkPolicy support), ingress-nginx, metrics-server |
| 🛒 **Application** | retail-store-sample-app: `ui`, `catalog`, `carts`, `checkout`, `orders`; catalog MySQL on a PVC |
| 📈 **Monitoring** | kube-prometheus-stack: Prometheus, Grafana, Alertmanager; *Retail store overview* dashboard and 6 alerts |
| 📝 **Logging** | ECK (Elasticsearch + Kibana) and Fluent Bit; data view `k8s-*` and 5 saved searches |
| 💾 **Backups** | CronJob `catalog-db-backup` every 5 minutes: `mysqldump` of the catalog DB into PVC `db-backups` |
| 🧨 **Chaos** | Python CLI `chaos/chaos.py`: 7 failure scenarios with rollback |

## ⚡ Quick start

**Prerequisites:**

- 🐳 Docker: Windows — Docker Desktop with WSL2 (allocate ≥ 11 GB RAM); Linux — Docker Engine; macOS — Docker Desktop;
- 🛠️ `kind`, `kubectl`, `helm`, Python 3.11+, and `curl`;
- 🔌 ports **80** and **443** free on the host.

Detailed prerequisites (`.wslconfig`, `winget`, `brew`, installation) — in [docs/getting-started.md](docs/getting-started.md).

**Windows (PowerShell):**

```powershell
cd E:\k8s-troubleshooting
.\lab.ps1 up
```

**Linux / macOS:**

```bash
cd k8s-troubleshooting
chmod +x lab.sh
./lab.sh up
```

`up` runs everything in order: `cluster · app · backup · monitoring · logging · ready · status`.
🚀 The first run takes up to 60 minutes (it downloads ~4.5 GB of images); subsequent runs take a few minutes. `Total time` is printed at the end.

## 🔌 Access

| What | Windows | Linux / macOS | URL | Login |
|---|---|---|---|---|
| 🛍️ Store (UI) | — | — | <http://localhost> | — |
| 📊 Grafana | `.\lab.ps1 grafana` | `./lab.sh grafana` | <http://localhost:3000> | `admin` / `admin` |
| 🔎 Kibana | `.\lab.ps1 kibana` | `./lab.sh kibana` | <https://localhost:5601> | `elastic` / password below |

Kibana uses HTTPS with a self-signed certificate — accept the browser warning. Password:

```bash
kubectl get secret -n logging lab-es-elastic-user -o go-template="{{.data.elastic | base64decode}}"
```

`grafana` and `kibana` keep a port-forward in the foreground, so run them in separate terminal windows. 

## 🎮 How to play

```text
🧨 random  ·  🔍 diagnose  ·  🛠️ fix  ·  ✅ verify  ·  🔁 reset
```

```powershell
python chaos\chaos.py random    # 🧨 break a random scenario (no spoilers)
python chaos\chaos.py status    # 👀 see which scenarios are currently active
python chaos\chaos.py answer    # 💡 get a hint if you're stuck (active scenarios only)
python chaos\chaos.py reset     # 🔁 revert changes and start over
```

On Linux / macOS use `python3 chaos/chaos.py ...` (paths with `/`).

Not sure where to start? Open [docs/troubleshooting.md](docs/troubleshooting.md) for the troubleshooting workflow, pod state reference, Grafana panels, and Kibana saved searches. Game rules and tips are in [docs/chaos-game.md](docs/chaos-game.md).

## 🩺 Problems and runbooks

Each problem has a dedicated step-by-step walkthrough: symptom, diagnosis, fix options, and verification.

| # | 💥 Problem | 👀 What you'll see | Runbook |
|---|---|---|---|
| 1 | 💀 Pod disappeared / restarted | `ContainerCreating`; events show `Killing` and `SuccessfulCreate` | [01-kill-pod.md](docs/runbooks/01-kill-pod.md) |
| 2 | 🖼️ Non-existent image tag | `ImagePullBackOff` / `ErrImagePull`, `Back-off pulling image` | [02-bad-image.md](docs/runbooks/02-bad-image.md) |
| 3 | 🚦 Readiness probe failing | pod `0/1`, empty `endpoints`, `Readiness probe failed ... 404` | [03-readiness-probe.md](docs/runbooks/03-readiness-probe.md) |
| 4 | 🔐 Wrong database password | `catalog` in `CrashLoopBackOff`, logs show `Access denied (1045)` | [04-wrong-db-password.md](docs/runbooks/04-wrong-db-password.md) |
| 5 | 🌐 Traffic blocked by NetworkPolicy | timeouts to `catalog`, `NetworkPolicy chaos-deny-catalog` exists | [05-network-policy.md](docs/runbooks/05-network-policy.md) |
| 6 | 👤 Broken container security context | `CreateContainerConfigError`, `runAsNonRoot` | [06-security-context.md](docs/runbooks/06-security-context.md) |
| 7 | 💾 Backup cannot mount PVC | Job `Pending`, `persistentvolumeclaim "db-backups-old" not found` | [07-pvc-backup.md](docs/runbooks/07-pvc-backup.md) |

Index of all problems — [docs/runbooks/README.md](docs/runbooks/README.md).

## 📚 Documentation

| Document | What it covers |
|---|---|
| 🚀 [Quick Start](docs/getting-started.md) | Prerequisites, installation, first launch, access, health checks |
| 🏗️ [Architecture](docs/architecture.md) | Trainer components, traffic and metric flows, defaults |
| ⚙️ [Operations](docs/operations.md) | `lab.ps1` / `lab.sh` commands, partial runs, known caveats |
| 🧭 [Troubleshooting](docs/troubleshooting.md) | Diagnostic workflow, pod states, Grafana, Kibana |
| 🎮 [Game](docs/chaos-game.md) | Chaos commands, scenarios, how to play solo or with a team |
| 📖 [Runbooks](docs/runbooks/README.md) | Step-by-step solutions by problem |
| 🤝 [Contributing](CONTRIBUTING.md) | How to add a scenario, runbook, or fix |
| 📄 [License](LICENSE) | MIT |

## 🗂️ Repository layout

```text
docs/                  documentation
  runbooks/            one file per problem + patches/
kind/                  kind cluster config, ingress patch, image list
app/                   retail-store manifest, Ingress, metrics-server patch
backup/                backup PVC and CronJob
monitoring/            kube-prometheus-stack values, alerts, dashboard
logging/               ECK (Elasticsearch/Kibana) and Fluent Bit values
kibana/                Kibana saved objects
chaos/                 chaos.py, scenarios, and game state
lab.ps1                trainer control script (Windows)
lab.sh                 trainer control script (Linux / macOS)
CONTRIBUTING.md        how to contribute
LICENSE                MIT
```

## 🧯 Known caveats

- 🔐 **Kibana** — HTTPS only, with a self-signed certificate. If object import fails, rerun `.\lab.ps1 ready` or `./lab.sh ready`.
- 🧭 **UI on `localhost`** doesn't respond — check that the ingress controller runs on `retail-lab-control-plane`: `kubectl get pods -n ingress-nginx -o wide`. Docker only maps ports 80/443 to the control-plane node.
- 🐛 **`kubectl` returns `EOF` or `connection refused`** — Docker Desktop sometimes loses the API port proxy. Check `docker port retail-lab-control-plane`; if the port isn't there, recreate the cluster: `kind delete cluster --name retail-lab`, then `.\lab.ps1 up`.
- 🪟 **Windows PowerShell 5.1** breaks inline JSON in `kubectl patch -p` — use `--patch-file` (all runbook patches are already in `docs/runbooks/patches/`).

Full list — in [docs/operations.md](docs/operations.md#known-caveats).

## 🤝 Contributing

Ideas, new chaos scenarios, runbooks, and fixes are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) for how to add a scenario or improve the docs.

## 📄 License

Trainer code is distributed under the [MIT License](LICENSE). [retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app) belongs to AWS and is used under its own license.

<div align="center">

**⭐ If this trainer helped you get better at Kubernetes, share it with your team.**

</div>
