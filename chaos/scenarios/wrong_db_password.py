import base64
import json

from base import NS, Scenario, kubectl

SECRET = "catalog-db"
KEY = "RETAIL_CATALOG_PERSISTENCE_PASSWORD"


def _set_secret(value_b64):
    kubectl("patch", "secret", SECRET, "-n", NS, "--type=merge",
            "-p", json.dumps({"data": {KEY: value_b64}}))
    kubectl("rollout", "restart", "deploy/catalog", "-n", NS)


class WrongDbPassword(Scenario):
    id = "wrong_db_password"
    title = "Wrong database password"
    hint = "Secret catalog-db contains a password that does not match MySQL. catalog logs: Access denied for user. UI shows errors loading products (5xx)."

    def inject(self):
        original = kubectl("get", "secret", SECRET, "-n", NS, "-o", f"jsonpath={{.data.{KEY}}}")
        _set_secret(base64.b64encode(b"wrong-password").decode())
        return {"value": original}

    def revert(self, snapshot):
        _set_secret(snapshot["value"])
