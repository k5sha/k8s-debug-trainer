from base import NS, Scenario, kubectl


class KillPod(Scenario):
    id = "kill_pod"
    title = "Pod killed"
    hint = "The pod was recreated automatically by the ReplicaSet. Check restarts and events to see whether the service degraded."

    def inject(self):
        kubectl(
            "delete", "pod", "-n", NS,
            "-l", "app.kubernetes.io/name=catalog,app.kubernetes.io/component=service",
            "--wait=false",
        )
        return {}

    def revert(self, snapshot):
        pass
