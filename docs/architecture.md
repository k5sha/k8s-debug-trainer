# 🏗️ Architecture

The trainer is a full 3-node Kubernetes cluster in Docker running the retail-store app, monitoring, logging, backups, and the chaos tool.

```text
Browser
   │  http://localhost:80
   ▼
ingress-nginx (control-plane, hostPort 80/443)
   │  Ingress retail-ui
   ▼
Service ui:80 ──► ui (Deployment)
                    │
     ┌──────────────┼──────────────┬─────────────┐
     ▼              ▼              ▼             ▼
  catalog         carts         orders       checkout
     │              │              │             │
  catalog-mysql   dynamodb    postgresql +    redis
  (StatefulSet     local       rabbitmq
   + PVC)

CronJob catalog-db-backup ── mysqldump ──► PVC db-backups
```

## kind cluster

| Component | Choice | Where it's defined |
|---|---|---|
| Cluster | `kind` cluster named `retail-lab`, 3 nodes: `retail-lab-control-plane`, `retail-lab-worker`, `retail-lab-worker2` | `kind/kind-config.yaml`, `lab.ps1` / `lab.sh` |
| CNI | Calico `v3.28.2`; default kindnet disabled (`disableDefaultCNI: true`), `podSubnet: 192.168.0.0/16` | `kind/kind-config.yaml`, Calico manifest |
| Ingress | `ingress-nginx` (provider's kind manifest) | `lab.ps1` / `lab.sh`, `kind/ingress-nodeselector-patch.yaml` |
| Resource metrics | `metrics-server` with `--kubelet-insecure-tls` | `app/metrics-server-patch.json` |
| kubelet | `serializeImagePulls: false`, `maxParallelImagePulls: 10` — images are pulled in parallel | `kind/kind-config.yaml` |

Details that matter for the game:

- **Calico is required.** `kindnet` ignores `NetworkPolicy`, so without Calico the `network_deny` scenario would have no effect. With Calico, the policy actually blocks traffic.
- **Ingress only on the control-plane.** The controller has a `nodeSelector` for `ingress-ready: "true"` (patch `kind/ingress-nodeselector-patch.yaml`), and Docker only maps ports 80/443 to `retail-lab-control-plane` (see `extraPortMappings` in `kind/kind-config.yaml`).

## Application (namespace `retail`)

Deployed from `app/kubernetes.yaml` (the retail-store-sample-app release manifest, image tags pinned to `1.6.3`); external traffic enters through `app/ingress.yaml`.

| Component | Resource | Talks to |
|---|---|---|
| `ui` | Deployment + Service `ui:80` | entry point; exposed via Ingress `retail-ui` at `http://localhost` |
| `catalog` | Deployment + Service `catalog:80` | MySQL `catalog-mysql` |
| `catalog-mysql` | StatefulSet | PVC `data-catalog-mysql-0` (1 Gi); data survives pod restarts |
| `carts` | Deployment + Service | DynamoDB Local (`carts-dynamodb`) |
| `orders` | Deployment + Service | PostgreSQL (`orders-postgresql`) + RabbitMQ (`orders-rabbitmq`) |
| `checkout` | Deployment + Service | Redis (`checkout-redis`) |

Manifest details useful for troubleshooting:

- all Deployments have `replicas: 1` and use the `RollingUpdate` strategy with `maxUnavailable: 1` — during an update, the old pod can disappear before the new one becomes Ready;
- containers run with `runAsNonRoot: true`, `runAsUser: 1000`; `catalog` also has `readOnlyRootFilesystem: true` and `capabilities.drop: [ALL]`;
- `catalog` and `checkout` have readinessProbe `/health` on port `8080`; `carts` and `orders` use `/actuator/health/readiness`, `ui` uses `/actuator/health/readiness`;
- Secret `catalog-db` contains `RETAIL_CATALOG_PERSISTENCE_USER` and `RETAIL_CATALOG_PERSISTENCE_PASSWORD`, read by both `catalog` and `catalog-mysql`;
- some pods have annotations `prometheus.io/scrape: "true"`, `prometheus.io/path`, `prometheus.io/port` — Prometheus scrapes those.

## Database backups

| Resource | File | Details |
|---|---|---|
| PVC `db-backups` | `backup/backup-pvc.yaml` | 1 Gi, `ReadWriteOnce` |
| CronJob `catalog-db-backup` | `backup/backup-cronjob.yaml` | every 5 minutes (`*/5 * * * *`), `concurrencyPolicy: Forbid`, history of 3 successful and 3 failed Jobs |

How the Job works: container `dump` from the `mysql:8.0` image reads credentials from Secret `catalog-db`, runs `mysqldump` for the `catalog` database on host `catalog-mysql`, and writes the dump to `/backups` (mounted PVC `db-backups`) as `catalog-YYYYMMDD-HHMMSS.sql`. Job logs show `backup OK: catalog-....sql`.

Old dumps are not deleted automatically — the volume is only 1 Gi.

## Monitoring (namespace `monitoring`)

Installed via Helm release `monitoring` (`prometheus-community/kube-prometheus-stack`) with values from `monitoring/values.yaml`:

- **Prometheus** — retention `2h`; `ServiceMonitor`/`PodMonitor`/`PrometheusRule` selectors are not restricted by Helm release labels;
- an extra scrape job `retail-annotated-pods` collects metrics from `retail` pods that have the `prometheus.io/scrape: "true"` annotation (the `app` label is taken from `app.kubernetes.io/name`);
- **Grafana** — `admin` / `admin`; liveness/readiness probes use large `initialDelaySeconds` (120/30 s) and `timeoutSeconds: 30` because Grafana starts slowly on a slow disk;
- **Alertmanager**, `node-exporter`, `kube-state-metrics`, `prometheus-operator` — included in the chart.

Dashboards as code: `monitoring/dashboards/*.json` are packed into ConfigMap `retail-dashboards` in `monitoring` with the `grafana_dashboard=1` label, and Grafana's sidecar automatically picks up the **Retail store overview** dashboard.

Alerts: `PrometheusRule` `retail-lab-alerts` from `monitoring/alerts.yaml`.

| Alert | Condition | Severity |
|---|---|---|
| `PodCrashLooping` | container restart increase over 5m > 0, pending for 1m | warning |
| `PodNotReady` | `kube_pod_status_ready == 0` for 2m | warning |
| `ContainerWaiting` | container waiting with reason `ImagePullBackOff`, `ErrImagePull`, `CrashLoopBackOff`, or `CreateContainerConfigError` for 2m | critical |
| `DeploymentUnavailable` | Deployment has unavailable replicas for 3m | critical |
| `JobFailed` | Job finished with an error for 1m | critical |
| `HighErrorRate` | 5xx response ratio over 5m > 5%, pending for 3m | critical |

A detailed description of dashboard panels and alerts in a troubleshooting context is in [troubleshooting.md](troubleshooting.md).

## Logging (namespace `logging`)

| Component | Details |
|---|---|
| ECK Operator | Helm release `eck` (`elastic/eck-operator`) in `elastic-system` |
| Elasticsearch `lab` | version `8.15.0`, 1 node, requests 1 Gi / limits 2 Gi, `node.store.allow_mmap: false` (`logging/elk.yaml`) |
| Kibana `lab` | version `8.15.0`, 1 replica, points to Elasticsearch `lab`; exposed over **HTTPS** (self-signed certificate, default ECK behavior) |
| User | `elastic`, password in Secret `lab-es-elastic-user` (key `elastic`) |
| Fluent Bit | DaemonSet (`fluent/fluent-bit`), values in `logging/fluent-bit-values.yaml` |
| Index template | `k8s-logs` for `k8s-*`, `number_of_replicas: 0` (single ES node) |

Log flow:

```text
/var/log/containers/*.log (on every node)
        │  Fluent Bit: tail + kubernetes filter
        ▼
Elasticsearch lab-es-http:9200 (TLS, user elastic)
        │  k8s-* indices
        ▼
Kibana: data view k8s-* and saved searches *Retail: ...*
```

Fluent Bit settings that matter for stability: `Merge_Log Off`, `Labels Off`, `Annotations Off` (avoids field mapping conflicts in ES), `Logstash_Format On`, `Logstash_Prefix k8s`, `Suppress_Type_Name On`.

Kibana saved objects (`kibana/saved-objects.ndjson`): data view `k8s-*` and searches *Retail: all logs*, *Retail: errors*, *Retail: timeouts and refused connections*, *Retail: database access and startup*, *Retail: backup job logs*. They are imported by the `ready` command via the Saved Objects API with `overwrite=true`.

## Chaos tool

- `chaos/chaos.py` — CLI: `list`, `inject <id>`, `random`, `status`, `answer`, `reset [id]`.
- `chaos/scenarios/*.py` — each scenario has `inject()` (breaks the system and returns a snapshot) and `revert(snapshot)` (rolls the change back).
- Game state is stored in `chaos/.chaos_state.json` (the file is in `.gitignore`).
- Scenario details and game rules are in [chaos-game.md](chaos-game.md).

## Defaults

- **Grafana:** *Retail store overview* dashboard (11 panels) + 6 alerts in `retail-lab-alerts`.
- **Kibana:** data view `k8s-*` and 5 saved searches.
- **Backups:** CronJob `catalog-db-backup` every 5 minutes writes a dump to PVC `db-backups`.
- **Catalog MySQL:** PVC `data-catalog-mysql-0`, so data survives pod restarts.
- **Prometheus:** keeps metrics for 2 hours.
- **Calico:** active CNI, so `NetworkPolicy` works.
- **Versions:** Calico is pinned (`v3.28.2`) in the scripts, Elasticsearch/Kibana are `8.15.0` in `logging/elk.yaml`, app images are `1.6.3`, and the full image list for preload is in `kind/images.txt`.
