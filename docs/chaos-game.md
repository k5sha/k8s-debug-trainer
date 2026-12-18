# 🎮 Break & Fix Game

This is practice for everyone: nobody shows the solution upfront. You inject a failure, find the cause yourself, fix it, verify the result, and only then compare with the runbook. Play solo or with a team.

## How to play solo

1. **Prepare the trainer.** `.\lab.ps1 up` (or `./lab.sh up`) and check: `.\lab.ps1 status`, <http://localhost> opens.
2. **Break a random scenario:**
   ```powershell
   python chaos\chaos.py random
   ```
   The script prints only `Injected a random scenario. Find what is broken.` — it doesn't say what exactly is broken.
3. **Diagnose it like a real incident.** Facts first, then hypothesis:
   - what's failing from the outside (`http://localhost`, Grafana, Kibana);
   - `kubectl get pods -n retail` and `kubectl get events -n retail --sort-by=.lastTimestamp`;
   - `kubectl describe pod <pod> -n retail`, logs, `endpoints`, `networkpolicy`, secrets, PVCs.
   Workflow and references — in [troubleshooting.md](troubleshooting.md).
4. **Don't peek at the runbook right away.** If you're stuck:
   - `python chaos\chaos.py answer` — a short hint for active scenarios (direction, not the solution);
   - `python chaos\chaos.py status` — IDs of active scenarios (also a hint; use it when you're ready).
5. **Fix the failure** however you think is right: via `kubectl`, a patch, `rollout undo`, restoring the repository manifest, or `reset`.
6. **Verify the symptom is gone:** pod `1/1 Running`, `endpoints` has an IP, logs have no errors, UI works.
7. **Compare with the runbook** in [runbooks/README.md](runbooks/README.md): was your diagnosis correct, was the fix complete, what else should you have checked? Compare your path with the fix options in the runbook.
8. **Clean up and go again.** If you fixed it manually, `python chaos\chaos.py reset` clears the active record and brings resources back to their initial state (if you already fixed everything, it usually changes nothing, but the game state becomes consistent). `status` must be empty.

> **Tip.** Write down your diagnostic path: symptom, check, conclusion. After 3–4 different scenarios, that's the most valuable thing you'll take away from the game.

## How to play as a group

- One participant controls injection (`random` or `inject <id>`), the rest diagnose without looking at the `status`/`answer` output. Then swap roles.
- If everyone is stuck, look at `answer` (the hint) together, not the full runbook.
- After the fix — `reset`, a quick debrief on who got stuck where, and the next scenario.
- Harder mode — several different scenarios at once: `inject` won't activate the same ID twice, but allows adding others. For the first time, stick to one at a time.

## chaos.py commands

Windows:

```powershell
python chaos\chaos.py list
python chaos\chaos.py inject <id>
python chaos\chaos.py random
python chaos\chaos.py status
python chaos\chaos.py answer
python chaos\chaos.py reset            # all active scenarios
python chaos\chaos.py reset <id>       # a single scenario
```

Linux / macOS: same with `python3` and `/` paths:

```bash
python3 chaos/chaos.py random
```

| Command | What it does |
|---|---|
| `list` | lists scenarios with a short description (no solutions) |
| `inject <id>` | break a specific scenario — good for practicing a topic |
| `random` | break a random inactive scenario without revealing its ID |
| `status` | show `ACTIVE: <id>` for active scenarios |
| `answer` | short hint for each active scenario |
| `reset` | revert all active scenarios |
| `reset <id>` | revert a single scenario |

Game state is stored in `chaos/.chaos_state.json` (the file is in `.gitignore`). If you fixed a failure manually instead of via chaos, the active record remains — `reset` synchronizes it with the cluster. For `kill_pod`, rollback changes nothing: the scenario is one-shot and heals itself (ReplicaSet creates a new pod).

## Scenarios

| # | id | What is broken | What you'll notice | Runbook |
|---|---|---|---|---|
| 1 | `kill_pod` | `catalog` pod deleted; ReplicaSet creates a new one | new pod in `ContainerCreating`, events show `Killing` and `SuccessfulCreate` | [01-kill-pod.md](runbooks/01-kill-pod.md) |
| 2 | `bad_image` | `ui` image tag changed to `9.9.9-nonexistent` | `ImagePullBackOff` / `ErrImagePull`, `Back-off pulling image` | [02-bad-image.md](runbooks/02-bad-image.md) |
| 3 | `readiness_broken` | `catalog` readinessProbe changed from `/health` to `/healthz` (404) | pod `0/1 Running`, `endpoints catalog` empty, `Readiness probe failed ... 404` | [03-readiness-probe.md](runbooks/03-readiness-probe.md) |
| 4 | `wrong_db_password` | password in Secret `catalog-db` changed and `catalog` restarted | `catalog` in `CrashLoopBackOff`, logs show `Access denied ... (1045)` | [04-wrong-db-password.md](runbooks/04-wrong-db-password.md) |
| 5 | `network_deny` | NetworkPolicy `chaos-deny-catalog` denies all inbound traffic to `catalog` | timeouts to `catalog`, `wget` from a test pod hangs/fails | [05-network-policy.md](runbooks/05-network-policy.md) |
| 6 | `security_context` | `securityContext.runAsUser: 0` with `runAsNonRoot: true` | new `catalog` pod in `CreateContainerConfigError` | [06-security-context.md](runbooks/06-security-context.md) |
| 7 | `pvc_wrong_claim` | backup CronJob points to non-existent PVC `db-backups-old` | Job pod `Pending`, `persistentvolumeclaim "db-backups-old" not found` | [07-pvc-backup.md](runbooks/07-pvc-backup.md) |

## Fair-play rules

- **Eyes first, hands second.** Don't change resources until you've gathered facts: pod status, events, `describe`, logs. One hypothesis · one change · verification.
- **`answer` is a direction, not a solution.** It tells you where to look, not the full command sequence.
- **`status` also reveals the answer.** The scenario ID hints at the topic, so only look at it when you're truly stuck or checking whether any active scenarios remain.
- **The runbook is for self-checking.** After reading a solution, try the next similar scenario without it.
- **Verify the outcome.** "Pod is Running" isn't enough: check `READY`, `endpoints`, logs, and the UI.
- **Restore the manifest as the source of truth.** After manual experiments with `kubectl set image` or `rollout undo`, apply `kubectl apply -n retail -f app/kubernetes.yaml` so the cluster matches the repository.
- **Clean up test resources.** Delete pods and Jobs created for checks (`nettest`, `test-1`, `test-2`). After `pvc_wrong_claim`, an already-created Job with the non-existent PVC may stay `Pending` even after the CronJob is reverted — delete it too (see [07-pvc-backup.md](runbooks/07-pvc-backup.md)).

## Practical notes

- The first `up` pulls 4.5 GB of images and can take up to 60 minutes. Subsequent runs on a live cluster take minutes.
- `kubectl` may return `EOF` or `connection refused` if Docker Desktop lost the API port proxy. Check `docker port retail-lab-control-plane`; if the port is missing — `kind delete cluster --name retail-lab`, then `.\lab.ps1 up`. Details in [operations.md](operations.md#known-caveats).
- After recreating the cluster, kubeconfig is updated automatically, but the API port may change.
- Logs from pods that never started a container (`ImagePullBackOff`, `CreateContainerConfigError`, `Pending`) won't appear in Kibana — inspect them with `kubectl describe pod` (Events section).
