# 🌐 05. Traffic blocked by NetworkPolicy (`network_deny`)

[📋 All problems](README.md)

| | |
|---|---|
| **Chaos scenario** | `network_deny` |
| **Component** | NetworkPolicy `chaos-deny-catalog` (namespace `retail`) |
| **What is broken** | a NetworkPolicy was created that denies all inbound traffic to `catalog` pods (`policyTypes: Ingress`, no ingress rules) |
| **Typical symptom** | timeouts when calling `catalog`; the `chaos-deny-catalog` policy exists |

## Symptom

- requests from `ui` (and other services) to `catalog` time out; UI/checkout show errors, and `ui`/`checkout` logs contain timeouts;
- a test from a temporary pod hangs or fails:

  ```bash
  kubectl run nettest --rm -i --restart=Never --image=busybox:1.36 -n retail -- wget -qO- -T 5 http://catalog/health
  ```

  You'll see `wget: download timed out` / `can't connect to remote host (timed out)`;
- the `catalog` pod is `1/1 Running`, and readiness may still pass (the kubelet probe comes from the node), but pod-to-pod traffic is blocked.

## Diagnosis

1. Check the policies:

   ```bash
   kubectl get networkpolicy -n retail
   kubectl describe networkpolicy chaos-deny-catalog -n retail
   ```

   You'll see a `PodSelector` for `app.kubernetes.io/name: catalog`, `policyTypes: Ingress`, and no ingress rules.

2. Check that the `catalog` pod is alive:

   ```bash
   kubectl get pods -n retail -l app.kubernetes.io/name=catalog
   kubectl get endpoints catalog -n retail
   ```

3. Check `ui` / `checkout` logs (timeouts):

   ```bash
   kubectl logs deploy/ui -n retail --tail=30
   ```

4. Make sure Calico is running (without it, NetworkPolicy doesn't work):

   ```bash
   kubectl get pods -n kube-system | grep calico
   # Windows PowerShell:
   kubectl get pods -n kube-system | Select-String calico
   ```

5. Test from a temporary pod (see Symptom). If `nettest` is left over, delete it:

   ```bash
   kubectl delete pod nettest -n retail --ignore-not-found
   ```

## Fix

### A. Delete the policy

```bash
kubectl delete networkpolicy chaos-deny-catalog -n retail
```

### B. Allow the required traffic with a separate policy

NetworkPolicies are additive: allowed traffic is the union of rules from all policies that select the pod. Example policy allowing `ui` to reach `catalog` on port `8080`:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-ui-to-catalog
  namespace: retail
spec:
  podSelector:
    matchLabels:
      app.kubernetes.io/name: catalog
      app.kubernetes.io/component: service
  policyTypes:
    - Ingress
  ingress:
    - from:
        - podSelector:
            matchLabels:
              app.kubernetes.io/name: ui
      ports:
        - protocol: TCP
          port: 8080
```

Save it as `allow-ui-to-catalog.yaml` and apply:

```bash
kubectl apply -f allow-ui-to-catalog.yaml
```

### C. Revert chaos

```bash
python chaos/chaos.py reset network_deny
```

Deletes the `chaos-deny-catalog` policy.

## Verify

- the same `wget` returns the `catalog/health` response (HTTP 200) without timing out;
- `kubectl get networkpolicy -n retail` does not list `chaos-deny-catalog` (if you chose A or C);
- the UI loads the catalog; the *Retail: timeouts and refused connections* search in Kibana stops receiving new hits;
- clean up test resources: `kubectl delete pod nettest -n retail --ignore-not-found`.

## Notes

- NetworkPolicy does not appear in pod events: investigate via `get networkpolicy`, `describe networkpolicy`, and a traffic test from another pod.
- This scenario only makes sense with Calico: `kind/kind-config.yaml` disables the default kindnet, which ignores NetworkPolicy.
