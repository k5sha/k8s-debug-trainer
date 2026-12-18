param(
    [Parameter(Position = 0)]
    [ValidateSet("up", "cluster", "app", "backup", "monitoring", "logging", "status",
                 "preload", "ready", "grafana", "kibana", "chaos", "down", "help")]
    [string]$Command = "help",

    [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
    [string[]]$Rest
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$ClusterName = "retail-lab"
$CalicoVersion = "v3.28.2"
$IngressUrl = "https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml"
$CalicoUrl = "https://raw.githubusercontent.com/projectcalico/calico/$CalicoVersion/manifests/calico.yaml"
$MetricsServerUrl = "https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml"

function Step($text) { Write-Host "`n==> $text" -ForegroundColor Cyan }

function Preload {
    Step "Preload images: pull once on the host, load into all kind nodes"
    $images = Get-Content "$Root\kind\images.txt" |
        Where-Object { $_.Trim() -and $_ -notmatch '^\s*#' } | ForEach-Object { $_.Trim() }

    $jobs = @()
    foreach ($image in $images) {
        while ((Get-Job -State Running).Count -ge 4) { Start-Sleep -Seconds 2 }
        $jobs += Start-Job -ScriptBlock { param($i) docker pull $i 2>&1 } -ArgumentList $image
    }
    Wait-Job -Job $jobs | Out-Null
    $jobs | Receive-Job | Select-String -Pattern "Error|denied|not found" | ForEach-Object { Write-Host $_ -ForegroundColor Yellow }
    $jobs | Remove-Job

    kind load docker-image --name $ClusterName $images
}

function Ready {
    Step "Waiting for Grafana"
    kubectl wait -n monitoring --for=condition=available deployment/monitoring-grafana --timeout=900s

    Step "Kibana: data view and saved searches"
    kubectl wait -n logging --for=condition=ready pod -l kibana.k8s.elastic.co/name=lab --timeout=900s
    $pw = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(
        (kubectl get secret -n logging lab-es-elastic-user -o jsonpath="{.data.elastic}")))
    $forward = Start-Job -ScriptBlock { kubectl port-forward -n logging svc/lab-kb-http 5601:5601 }
    Start-Sleep -Seconds 5
    curl.exe -sk -u "elastic:$pw" -H "kbn-xsrf: true" -F "file=@$Root\kibana\saved-objects.ndjson" `
        "https://localhost:5601/api/saved_objects/_import?overwrite=true"
    Write-Host ""
    Stop-Job -Job $forward
    Remove-Job -Job $forward
}

function Cluster {
    Step "kind cluster"
    if (-not ((kind get clusters) -contains $ClusterName)) {
        kind create cluster --config "$Root\kind\kind-config.yaml"
    } else {
        Write-Host "Cluster $ClusterName already exists"
    }

    Step "Calico (CNI with NetworkPolicy support)"
    kubectl apply -f $CalicoUrl
    kubectl wait --for=condition=Ready nodes --all --timeout=300s

    Step "ingress-nginx"
    kubectl apply -f $IngressUrl
    kubectl patch deployment ingress-nginx-controller -n ingress-nginx --type=strategic --patch-file "$Root\kind\ingress-nodeselector-patch.yaml"
    kubectl rollout status deployment/ingress-nginx-controller -n ingress-nginx --timeout=300s
    kubectl wait --namespace ingress-nginx --for=condition=ready pod `
        --selector=app.kubernetes.io/component=controller --timeout=300s

    Step "metrics-server (kubectl top)"
    kubectl apply -f $MetricsServerUrl
    kubectl patch deployment metrics-server -n kube-system --type=json --patch-file "$Root\app\metrics-server-patch.json"
}

function App {
    Step "retail-store"
    kubectl create namespace retail --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply -n retail -f "$Root\app\kubernetes.yaml"
    kubectl wait -n retail --for=condition=available deployments --all --timeout=600s
    kubectl apply -n retail -f "$Root\app\ingress.yaml"
    Write-Host "UI: http://localhost"
}

function Backup {
    Step "DB backup (PVC + CronJob)"
    kubectl apply -f "$Root\backup\backup-pvc.yaml"
    kubectl apply -f "$Root\backup\backup-cronjob.yaml"
}

function Monitoring {
    Step "Prometheus + Grafana"
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts 2>$null
    helm repo update prometheus-community
    helm upgrade --install monitoring prometheus-community/kube-prometheus-stack `
        -n monitoring --create-namespace -f "$Root\monitoring\values.yaml"
    kubectl apply -f "$Root\monitoring\alerts.yaml"

    Step "Grafana dashboards as code"
    kubectl create configmap retail-dashboards -n monitoring `
        --from-file="$Root\monitoring\dashboards" --dry-run=client -o yaml | kubectl apply -f -
    kubectl label configmap retail-dashboards -n monitoring grafana_dashboard=1 --overwrite
}

function Logging {
    Step "ECK operator, Elasticsearch, Kibana"
    helm repo add elastic https://helm.elastic.co 2>$null
    helm repo add fluent https://fluent.github.io/helm-charts 2>$null
    helm repo update elastic fluent
    helm upgrade --install eck elastic/eck-operator -n elastic-system --create-namespace
    kubectl create namespace logging --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply -n logging -f "$Root\logging\elk.yaml"
    kubectl wait -n logging --for=create pod/lab-es-default-0 --timeout=300s
    kubectl wait -n logging --for=condition=ready pod/lab-es-default-0 --timeout=900s

    Step "Elasticsearch index template (0 replicas on a single node)"
    $pw = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(
        (kubectl get secret -n logging lab-es-elastic-user -o jsonpath="{.data.elastic}")))
    '{"index_patterns":["k8s-*"],"template":{"settings":{"number_of_replicas":0}}}' |
        kubectl exec -i -n logging lab-es-default-0 -c elasticsearch -- `
        curl -sk -u "elastic:$pw" -X PUT "https://localhost:9200/_index_template/k8s-logs" `
        -H "Content-Type: application/json" --data-binary "@-"

    Step "Fluent Bit (logs to Elasticsearch)"
    helm upgrade --install fluent-bit fluent/fluent-bit -n logging -f "$Root\logging\fluent-bit-values.yaml"
}

function Status {
    kubectl get pods -n retail
    kubectl get cronjob,job -n retail
    kubectl get pods -n monitoring
    kubectl get pods -n logging
}

function Chaos {
    python "$Root\chaos\chaos.py" @Rest
}

function Down {
    Step "Deleting cluster"
    kind delete cluster --name $ClusterName
}

function Help {
    @"
Commands:
  .\lab.ps1 up          full stack (cluster, app, backup, monitoring, logging)
  .\lab.ps1 cluster     kind + Calico + ingress only
  .\lab.ps1 app         retail-store + ingress only
  .\lab.ps1 backup      PVC + backup CronJob
  .\lab.ps1 monitoring  Prometheus / Grafana / alerts
  .\lab.ps1 logging     ECK / Kibana / Fluent Bit
  .\lab.ps1 status      state of all components
  .\lab.ps1 ready       wait for Grafana and import Kibana saved objects (part of up)
  .\lab.ps1 preload     load images from kind\images.txt into the kind nodes (optional, slow)
  .\lab.ps1 grafana     port-forward Grafana to localhost:3000 (admin/admin)
  .\lab.ps1 kibana      port-forward Kibana to localhost:5601
  .\lab.ps1 chaos list|inject <id>|random|status|answer|reset [id]
  .\lab.ps1 down        delete the cluster
"@
}

switch ($Command) {
    "up"         {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        Cluster; App; Backup; Monitoring; Logging; Ready; Status
        Write-Host ("`nTotal time: {0:N1} min" -f $timer.Elapsed.TotalMinutes) -ForegroundColor Green
    }
    "cluster"    { Cluster }
    "app"        { App }
    "backup"     { Backup }
    "monitoring" { Monitoring }
    "logging"    { Logging }
    "status"     { Status }
    "preload"    { Preload }
    "ready"      { Ready }
    "grafana"    { kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80 }
    "kibana"     {
        Write-Host "Kibana uses HTTPS: open https://localhost:5601 (accept the self-signed certificate)" -ForegroundColor Yellow
        kubectl port-forward -n logging svc/lab-kb-http 5601:5601
    }
    "chaos"      { Chaos }
    "down"       { Down }
    "help"       { Help }
}
