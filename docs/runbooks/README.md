# 🩺 Runbooks by Problem

Each file covers one problem: symptom, diagnosis, fix options, verification, cleanup.

How to use:

1. First try on your own using the workflow in [troubleshooting.md](../troubleshooting.md).
2. Stuck? `python chaos/chaos.py answer` gives a short hint (a direction, not the solution).
3. Open the runbook for self-checking or when you want to see all fix options.

## Problem index

| # | Problem | Typical symptom | Chaos scenario | Runbook |
|---|---|---|---|---|
| 1 | Pod disappeared / restarted | `ContainerCreating`; events show `Killing` and `SuccessfulCreate` | `kill_pod` | [01-kill-pod.md](01-kill-pod.md) |
| 2 | Non-existent image tag | `ImagePullBackOff` / `ErrImagePull`, `Back-off pulling image` | `bad_image` | [02-bad-image.md](02-bad-image.md) |
| 3 | Readiness probe failing | pod `0/1 Running`, `endpoints` empty, `Readiness probe failed ... 404` | `readiness_broken` | [03-readiness-probe.md](03-readiness-probe.md) |
| 4 | Wrong database password | `catalog` in `CrashLoopBackOff`, logs show `Access denied ... (1045)` | `wrong_db_password` | [04-wrong-db-password.md](04-wrong-db-password.md) |
| 5 | Traffic blocked by NetworkPolicy | timeouts to `catalog`, `NetworkPolicy chaos-deny-catalog` exists | `network_deny` | [05-network-policy.md](05-network-policy.md) |
| 6 | Broken container security context | `CreateContainerConfigError`, `runAsNonRoot and image will run as root` | `security_context` | [06-security-context.md](06-security-context.md) |
| 7 | Backup cannot mount PVC | Job pod `Pending`, `persistentvolumeclaim "db-backups-old" not found` | `pvc_wrong_claim` | [07-pvc-backup.md](07-pvc-backup.md) |

## Conventions

- Commands run from the repository root.
- Windows: `python chaos\chaos.py ...`; Linux / macOS: `python3 chaos/chaos.py ...`.
- Paths in commands use `/` — they work in PowerShell too.
- Patches for `kubectl patch --patch-file` live in [patches/](patches/).
- After a manual fix, sync the game state: `python chaos/chaos.py reset` (and check `python chaos/chaos.py status`).

## Quick runbook chooser

- 🚦 Pod not `Running` / not `Ready`: start with [troubleshooting.md](../troubleshooting.md#pod-state-reference), then the table above.
- 🛍️ UI loads but pages show errors: `catalog` or database issues — [04](04-wrong-db-password.md), [05](05-network-policy.md).
- 🌐 Service unreachable while pods are `Running`: readiness or network — [03](03-readiness-probe.md), [04](04-wrong-db-password.md), [05](05-network-policy.md).
- 💾 Backups are not updating: [07-pvc-backup.md](07-pvc-backup.md).
