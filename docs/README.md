# 📚 Documentation

This is the documentation hub for the trainer. A quick start is also duplicated in the root [README.md](../README.md).

## 🗺️ Sections

| Section | File | What you'll find |
|---|---|---|
| **Quick Start** | [getting-started.md](getting-started.md) | Prerequisites, installation, launch, access, health checks |
| **Architecture** | [architecture.md](architecture.md) | Trainer components, traffic, log and metric flows, defaults |
| **Operations** | [operations.md](operations.md) | `lab.ps1` / `lab.sh` commands, partial restarts, known caveats |
| **Troubleshooting** | [troubleshooting.md](troubleshooting.md) | General diagnostic workflow, pod state reference, Grafana panels, Kibana searches |
| **Game** | [chaos-game.md](chaos-game.md) | `chaos.py` commands, scenario descriptions, how to play solo or in a group, hints |
| **Runbooks** | [runbooks/README.md](runbooks/README.md) | Step-by-step solutions split by problem |

## 🚦 Recommended order

1. [getting-started.md](getting-started.md) — bring up the trainer.
2. [architecture.md](architecture.md) — understand what's running and how it works.
3. [troubleshooting.md](troubleshooting.md) — learn the general diagnostic workflow.
4. [chaos-game.md](chaos-game.md) — how to play the game.
5. [runbooks/README.md](runbooks/README.md) — solution cheat sheet for every problem (for self-checking after your attempt).

## 🩺 Runbooks by problem

| # | Problem | File | Chaos scenario |
|---|---|---|---|
| 1 | Pod disappeared / restarted | [01-kill-pod.md](runbooks/01-kill-pod.md) | `kill_pod` |
| 2 | Non-existent image tag | [02-bad-image.md](runbooks/02-bad-image.md) | `bad_image` |
| 3 | Readiness probe failing | [03-readiness-probe.md](runbooks/03-readiness-probe.md) | `readiness_broken` |
| 4 | Wrong database password | [04-wrong-db-password.md](runbooks/04-wrong-db-password.md) | `wrong_db_password` |
| 5 | Traffic blocked by NetworkPolicy | [05-network-policy.md](runbooks/05-network-policy.md) | `network_deny` |
| 6 | Broken container security context | [06-security-context.md](runbooks/06-security-context.md) | `security_context` |
| 7 | Backup cannot mount PVC | [07-pvc-backup.md](runbooks/07-pvc-backup.md) | `pvc_wrong_claim` |

## 📐 Conventions

- All commands run **from the repository root**.
- Windows examples use `.\lab.ps1 ...` and `python ...`; Linux / macOS use `./lab.sh ...` and `python3 ...` (if `python3` is available).
- Paths in commands use `/` — they work in PowerShell too.
- In Windows PowerShell 5.1, `curl` is an alias for `Invoke-WebRequest`; if you need real curl, use `curl.exe`.
- `kubectl` commands assume the current context is `kind-retail-lab` (`kubectl config current-context`).
- Chaos scenario IDs are listed in the table above and in [chaos-game.md](chaos-game.md).
