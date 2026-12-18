import json
import subprocess
from pathlib import Path

NS = "retail"
STATE_FILE = Path(__file__).parent / ".chaos_state.json"


def kubectl(*args, input_text=None):
    try:
        result = subprocess.run(
            ["kubectl", *args],
            input=input_text,
            text=True,
            capture_output=True,
            check=True,
        )
    except subprocess.CalledProcessError as e:
        raise RuntimeError(f"kubectl {' '.join(args)} failed: {e.stderr.strip()}") from e
    return result.stdout.strip()


def load_state():
    if STATE_FILE.exists():
        return json.loads(STATE_FILE.read_text(encoding="utf-8"))
    return {"active": {}}


def save_state(state):
    STATE_FILE.write_text(json.dumps(state, indent=2, ensure_ascii=False), encoding="utf-8")


class Scenario:
    id = ""
    title = ""
    hint = ""  # short hint for an active scenario (when stuck)

    def inject(self) -> dict:
        """Breaks the system and returns a JSON-serializable snapshot needed for revert()."""
        raise NotImplementedError

    def revert(self, snapshot: dict):
        """Restores the system from the snapshot."""
        raise NotImplementedError
