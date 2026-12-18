import json

from base import NS, Scenario, kubectl

CRONJOB = "catalog-db-backup"


def _patch_claim(claim):
    return json.dumps({
        "spec": {"jobTemplate": {"spec": {"template": {"spec": {"volumes": [
            {"name": "backups", "persistentVolumeClaim": {"claimName": claim}}
        ]}}}}}
    })


class PvcWrongClaim(Scenario):
    id = "pvc_wrong_claim"
    title = "Backup cannot mount PVC"
    hint = "claimName in the CronJob points to a non-existent PVC (db-backups-old). Backup pod is Pending, Events: persistentvolumeclaim not found. Run a job manually: kubectl create job --from=cronjob/catalog-db-backup test-1 -n retail."

    def inject(self):
        claim = kubectl(
            "get", "cronjob", CRONJOB, "-n", NS,
            "-o", "jsonpath={.spec.jobTemplate.spec.template.spec.volumes[0].persistentVolumeClaim.claimName}",
        )
        kubectl("patch", "cronjob", CRONJOB, "-n", NS, "--type=strategic", "-p", _patch_claim("db-backups-old"))
        return {"claim": claim}

    def revert(self, snapshot):
        kubectl("patch", "cronjob", CRONJOB, "-n", NS, "--type=strategic", "-p", _patch_claim(snapshot["claim"]))
