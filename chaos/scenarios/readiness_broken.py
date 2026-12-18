import json

from base import NS, Scenario, kubectl


def _patch_path(path):
    return json.dumps({
        "spec": {"template": {"spec": {"containers": [
            {"name": "catalog", "readinessProbe": {"httpGet": {"path": path, "port": 8080}}}
        ]}}}
    })


class ReadinessBroken(Scenario):
    id = "readiness_broken"
    title = "Readiness probe failing"
    hint = "Wrong path in readinessProbe (/healthz instead of /health). Pod 0/1 Ready, Endpoints empty, Events show Readiness probe failed (404)."

    def inject(self):
        path = kubectl(
            "get", "deploy", "catalog", "-n", NS,
            "-o", "jsonpath={.spec.template.spec.containers[0].readinessProbe.httpGet.path}",
        )
        kubectl("patch", "deploy", "catalog", "-n", NS, "--type=strategic", "-p", _patch_path("/healthz"))
        return {"path": path}

    def revert(self, snapshot):
        kubectl("patch", "deploy", "catalog", "-n", NS, "--type=strategic", "-p", _patch_path(snapshot["path"]))
