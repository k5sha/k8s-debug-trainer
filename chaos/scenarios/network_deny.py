from base import NS, Scenario, kubectl

POLICY_NAME = "chaos-deny-catalog"

POLICY = f"""
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {POLICY_NAME}
  namespace: {NS}
  labels:
    chaos: "true"
spec:
  podSelector:
    matchLabels:
      app.kubernetes.io/name: catalog
      app.kubernetes.io/component: service
  policyTypes:
    - Ingress
"""


class NetworkDeny(Scenario):
    id = "network_deny"
    title = "Traffic blocked"
    hint = "NetworkPolicy chaos-deny-catalog blocks all inbound traffic to catalog. Timeouts in ui/checkout, check kubectl get networkpolicy -n retail. Requires Calico (policies don't work with kindnet)."

    def inject(self):
        kubectl("apply", "-f", "-", input_text=POLICY)
        return {}

    def revert(self, snapshot):
        kubectl("delete", "networkpolicy", POLICY_NAME, "-n", NS, "--ignore-not-found")
