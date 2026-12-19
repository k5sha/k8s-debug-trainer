#!/usr/bin/env bash
# Linux / macOS version of lab.ps1. Usage: ./lab.sh <command>
set -eo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLUSTER_NAME="retail-lab"
CALICO_VERSION="v3.28.2"
POD_SUBNET="10.244.0.0/16"
INGRESS_URL="https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml"
CALICO_URL="https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests/calico.yaml"
METRICS_SERVER_URL="https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml"

if command -v python3 >/dev/null 2>&1; then
    PYTHON=python3
else
    PYTHON=python
fi

step() { printf '\n\033[36m==> %s\033[0m\n' "$1"; }

preload() {
    step "Preload images: pull once on the host, load into all kind nodes"
    local images=()
    local line
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        case "$line" in
            ''|'#'*) continue ;;
        esac
        images+=("$line")
    done < "$ROOT/kind/images.txt"

    if [ "${#images[@]}" -eq 0 ]; then
        echo "kind/images.txt is empty" >&2
        return 1
    fi

    printf '%s\n' "${images[@]}" | xargs -P 4 -I{} sh -c \
        'out=$(docker pull "$1" 2>&1) || true; printf "%s\n" "$out" | grep -Ei "error|denied|not found" || true' _ {}

    kind load docker-image --name "$CLUSTER_NAME" "${images[@]}"
}

ready() {
    step "Waiting for Grafana"
    kubectl wait -n monitoring --for=condition=available deployment/monitoring-grafana --timeout=900s

    step "Kibana: data view and saved searches"
    kubectl wait -n logging --for=condition=ready pod -l kibana.k8s.elastic.co/name=lab --timeout=900s
    local pw
    pw="$(kubectl get secret -n logging lab-es-elastic-user -o go-template='{{.data.elastic | base64decode}}')"
    kubectl port-forward -n logging svc/lab-kb-http 5601:5601 >/dev/null 2>&1 &
    local pf_pid=$!
    sleep 5
    local rc=0
    curl -sk -u "elastic:${pw}" -H "kbn-xsrf: true" \
        -F "file=@${ROOT}/kibana/saved-objects.ndjson" \
        "https://localhost:5601/api/saved_objects/_import?overwrite=true" || rc=$?
    printf '\n'
    kill "$pf_pid" 2>/dev/null || true
    wait "$pf_pid" 2>/dev/null || true
    if [ "$rc" -ne 0 ]; then
        echo "Kibana import failed (curl exit $rc)" >&2
        return "$rc"
    fi
}

cluster() {
    step "kind cluster"
    if ! kind get clusters | grep -qx "$CLUSTER_NAME"; then
        kind create cluster --config "$ROOT/kind/kind-config.yaml"
    else
        echo "Cluster $CLUSTER_NAME already exists"
    fi

    step "Calico (CNI with NetworkPolicy support)"
    local calico_manifest="/tmp/calico-${CALICO_VERSION}.yaml"
    curl -fsSL "$CALICO_URL" | awk -v cidr="$POD_SUBNET" '
        BEGIN { patched = 0; prev_cidr = 0 }
        prev_cidr && $0 ~ /^[[:space:]]*#[[:space:]]*value:[[:space:]]*"192\.168\.0\.0\/16"[[:space:]]*$/ {
            print indent "  value: \"" cidr "\""
            prev_cidr = 0
            patched++
            next
        }
        { prev_cidr = 0 }
        $0 ~ /^[[:space:]]*#[[:space:]]*- name: CALICO_IPV4POOL_CIDR[[:space:]]*$/ {
            match($0, /^[[:space:]]*/)
            indent = substr($0, RSTART, RLENGTH)
            print indent "- name: CALICO_IPV4POOL_CIDR"
            prev_cidr = 1
            next
        }
        { print }
        END {
            if (patched != 1) {
                print "Error: expected 1 CALICO_IPV4POOL_CIDR block, patched " patched > "/dev/stderr"
                exit 1
            }
        }
    ' > "$calico_manifest"
    grep -n -A1 'CALICO_IPV4POOL_CIDR' "$calico_manifest"
    kubectl apply -f "$calico_manifest"
    kubectl wait --for=condition=Ready nodes --all --timeout=300s
    kubectl rollout status daemonset/calico-node -n kube-system --timeout=300s
    kubectl rollout status deployment/calico-kube-controllers -n kube-system --timeout=300s

    step "ingress-nginx"
    kubectl apply -f "$INGRESS_URL"
    kubectl patch deployment ingress-nginx-controller -n ingress-nginx --type=strategic \
        --patch-file "$ROOT/kind/ingress-nodeselector-patch.yaml"
    kubectl rollout status deployment/ingress-nginx-controller -n ingress-nginx --timeout=300s
    kubectl wait --namespace ingress-nginx --for=condition=ready pod \
        --selector=app.kubernetes.io/component=controller --timeout=300s

    step "metrics-server (kubectl top)"
    kubectl apply -f "$METRICS_SERVER_URL"
    kubectl patch deployment metrics-server -n kube-system --type=json \
        --patch-file "$ROOT/app/metrics-server-patch.json"
}

app() {
    step "retail-store"
    kubectl create namespace retail --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply -n retail -f "$ROOT/app/kubernetes.yaml"
    kubectl wait -n retail --for=condition=available deployments --all --timeout=600s
    kubectl apply -n retail -f "$ROOT/app/ingress.yaml"
    echo "UI: http://localhost"
}

backup() {
    step "DB backup (PVC + CronJob)"
    kubectl apply -f "$ROOT/backup/backup-pvc.yaml"
    kubectl apply -f "$ROOT/backup/backup-cronjob.yaml"
}

monitoring() {
    step "Prometheus + Grafana"
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts 2>/dev/null || true
    helm repo update prometheus-community
    helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
        -n monitoring --create-namespace -f "$ROOT/monitoring/values.yaml"
    kubectl apply -f "$ROOT/monitoring/alerts.yaml"

    step "Grafana dashboards as code"
    kubectl create configmap retail-dashboards -n monitoring \
        --from-file="$ROOT/monitoring/dashboards" --dry-run=client -o yaml | kubectl apply -f -
    kubectl label configmap retail-dashboards -n monitoring grafana_dashboard=1 --overwrite
}

logging() {
    step "ECK operator, Elasticsearch, Kibana"
    helm repo add elastic https://helm.elastic.co 2>/dev/null || true
    helm repo add fluent https://fluent.github.io/helm-charts 2>/dev/null || true
    helm repo update elastic fluent
    helm upgrade --install eck elastic/eck-operator -n elastic-system --create-namespace
    kubectl create namespace logging --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply -n logging -f "$ROOT/logging/elk.yaml"
    kubectl wait -n logging --for=create pod/lab-es-default-0 --timeout=300s
    kubectl wait -n logging --for=condition=ready pod/lab-es-default-0 --timeout=900s

    step "Elasticsearch index template (0 replicas on a single node)"
    local pw
    pw="$(kubectl get secret -n logging lab-es-elastic-user -o go-template='{{.data.elastic | base64decode}}')"
    printf '%s' '{"index_patterns":["k8s-*"],"template":{"settings":{"number_of_replicas":0}}}' |
        kubectl exec -i -n logging lab-es-default-0 -c elasticsearch -- \
            curl -sk -u "elastic:${pw}" -X PUT "https://localhost:9200/_index_template/k8s-logs" \
            -H "Content-Type: application/json" --data-binary "@-"

    step "Fluent Bit (logs to Elasticsearch)"
    helm upgrade --install fluent-bit fluent/fluent-bit -n logging -f "$ROOT/logging/fluent-bit-values.yaml"
}

status() {
    kubectl get pods -n retail
    kubectl get cronjob,job -n retail
    kubectl get pods -n monitoring
    kubectl get pods -n logging
}

chaos() {
    "$PYTHON" "$ROOT/chaos/chaos.py" "$@"
}

down() {
    step "Deleting cluster"
    kind delete cluster --name "$CLUSTER_NAME"
}

help() {
    cat <<'EOF'
Commands:
  ./lab.sh up          full stack (cluster, app, backup, monitoring, logging)
  ./lab.sh cluster     kind + Calico + ingress only
  ./lab.sh app         retail-store + ingress only
  ./lab.sh backup      PVC + backup CronJob
  ./lab.sh monitoring  Prometheus / Grafana / alerts
  ./lab.sh logging     ECK / Kibana / Fluent Bit
  ./lab.sh status      state of all components
  ./lab.sh ready       wait for Grafana and import Kibana saved objects (part of up)
  ./lab.sh preload     load images from kind/images.txt into the kind nodes (optional, slow)
  ./lab.sh grafana     port-forward Grafana to localhost:3000 (admin/admin)
  ./lab.sh kibana      port-forward Kibana to localhost:5601
  ./lab.sh chaos list|inject <id>|random|status|answer|reset [id]
  ./lab.sh down        delete the cluster
EOF
}

case "${1:-help}" in
    up)
        start=$(date +%s)
        cluster; app; backup; monitoring; logging; ready; status
        elapsed=$(( $(date +%s) - start ))
        printf '\n\033[32mTotal time: %s min\033[0m\n' "$(awk -v s="$elapsed" 'BEGIN { printf "%.1f", s / 60 }')"
        ;;
    cluster)    cluster ;;
    app)        app ;;
    backup)     backup ;;
    monitoring) monitoring ;;
    logging)    logging ;;
    status)     status ;;
    preload)    preload ;;
    ready)      ready ;;
    grafana)    kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80 ;;
    kibana)
        echo "Kibana uses HTTPS: open https://localhost:5601 (accept the self-signed certificate)"
        kubectl port-forward -n logging svc/lab-kb-http 5601:5601
        ;;
    chaos)
        shift
        chaos "$@"
        ;;
    down)       down ;;
    help|-h|--help) help ;;
    *)
        echo "Unknown command: $1" >&2
        help
        exit 1
        ;;
esac