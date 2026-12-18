# 🤝 Contributing

Thanks for wanting to improve **K8s Debug Trainer**! This is an open-source learning project, and any contribution is welcome — a new chaos scenario, runbook, docs fix, or bug fix.

## 💡 Ideas for contributions

- 🧨 A new chaos scenario (for example, a wrong Service selector, a missing ConfigMap, a broken Ingress).
- 📝 A new runbook or an improvement to an existing one.
- 🐛 Bug fixes in `lab.ps1` / `lab.sh`.
- 📚 Documentation improvements, translations, or examples.
- 🎨 Improvements to the Grafana dashboard or Kibana saved searches.

## 🧨 Adding a new chaos scenario

1. Create `chaos/scenarios/<your_scenario>.py` with a subclass of `Scenario`:
   - `id` — unique identifier (Latin, `snake_case`);
   - `title` — short spoiler-free description;
   - `hint` — short hint (a direction, not the full answer);
   - `inject()` — breaks the system and returns a JSON-serializable snapshot for rollback;
   - `revert(snapshot)` — restores resources to their original state.
2. Register the scenario in `chaos/scenarios/__init__.py` (import and `ALL_SCENARIOS`).
3. Verify on a live cluster:
   ```bash
   python chaos/chaos.py inject <id>
   python chaos/chaos.py status
   python chaos/chaos.py answer
   python chaos/chaos.py reset <id>
   ```
   After `reset`, the cluster must be healthy again (`kubectl get pods -n retail`).
4. Write a runbook `docs/runbooks/NN-<slug>.md` following the structure of existing ones: symptom, diagnosis, fix options, verification, cleanup.
5. Update the scenario tables in `README.md`, `docs/chaos-game.md`, `docs/runbooks/README.md`, and `docs/troubleshooting.md`.
6. If the fix needs a patch, add it to `docs/runbooks/patches/`.

## 📝 Adding or editing a runbook

- One file — one problem.
- Required sections: **Symptom**, **Diagnosis**, **Fix**, **Verify** (and **Notes** when needed).
- Commands must be cross-platform (paths with `/`) or include a note for PowerShell.
- Write instructions so a person can follow them independently, without outside help.

## ✅ Pull request checklist

- [ ] `python chaos/chaos.py inject <id>` and `reset <id>` work on a live cluster.
- [ ] `python chaos/chaos.py status` is empty after `reset`.
- [ ] Scenario tables and documentation links are updated.
- [ ] `chaos/.chaos_state.json` and `__pycache__/` are not committed.
- [ ] Documentation is in English; avoid unrelated changes.

## 🐛 Bug report

Please include:

- OS and versions (`kind version`, `kubectl version --client`, `helm version`, `docker version`);
- what you did and what you expected to see;
- output of `kubectl get pods -A` and relevant `kubectl describe` / logs;
- whether it reproduces after `.\lab.ps1 down` + `.\lab.ps1 up`.

## 📄 License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
