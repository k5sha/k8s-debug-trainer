import json

from base import NS, Scenario, kubectl


def _patch_user(uid):
    return json.dumps({
        "spec": {"template": {"spec": {"containers": [
            {"name": "catalog", "securityContext": {"runAsUser": uid}}
        ]}}}
    })


class SecurityContext(Scenario):
    id = "security_context"
    title = "Broken container security context"
    hint = "runAsUser: 0 with runAsNonRoot: true. New pod in CreateContainerConfigError, rollout stuck. Check kubectl rollout status and describe pod -> Events."

    def inject(self):
        uid = kubectl(
            "get", "deploy", "catalog", "-n", NS,
            "-o", "jsonpath={.spec.template.spec.containers[0].securityContext.runAsUser}",
        )
        kubectl("patch", "deploy", "catalog", "-n", NS, "--type=strategic", "-p", _patch_user(0))
        return {"uid": int(uid)}

    def revert(self, snapshot):
        kubectl("patch", "deploy", "catalog", "-n", NS, "--type=strategic", "-p", _patch_user(snapshot["uid"]))
