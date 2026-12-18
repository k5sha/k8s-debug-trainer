# 💾 07. Backup cannot mount PVC (`pvc_wrong_claim`)

[📋 All problems](README.md)

| | |
|---|---|
| **Chaos scenario** | `pvc_wrong_claim` |
| **Component** | CronJob `catalog-db-backup`, PVC `db-backups` (namespace `retail`) |
| **What is broken** | the volume's `claimName` in the CronJob was changed from `db-backups` to the non-existent `db-backups-old` |
| **Typical symptom** | Job pod `Pending`, events show `persistentvolumeclaim "db-backups-old" not found` |

## Symptom

- `kubectl get cronjob,job -n retail`: new `catalog-db-backup-*` Jobs don't complete (`Running 0/1` or `Pending`);
- `kubectl get pods -n retail`: the Job pod is `0/1 Pending`;
- `kubectl describe pod` (Events): `FailedScheduling ... persistentvolumeclaim "db-backups-old" not found`;
- in Grafana, the **Minutes since last successful backup** panel keeps growing (normal interval is 5 minutes);
- the `JobFailed` alert does not fire: the Job isn't Failed, it's Pending;
- in Kibana, the *Retail: backup job logs* search gets no new logs because the container never started.

## Diagnosis

1. CronJob, Jobs, pods:

   ```bash
   kubectl get cronjob,job -n retail
   kubectl get pods -n retail
   ```

2. Describe the failing Job pod:

   ```bash
   kubectl describe pod <backup-job-pod> -n retail
   ```

3. `claimName` in the CronJob:

   ```bash
   kubectl get cronjob catalog-db-backup -n retail -o jsonpath="{.spec.jobTemplate.spec.template.spec.volumes[0].persistentVolumeClaim.claimName}"
   ```

   It should be `db-backups`; you'll see `db-backups-old`.

4. Check that PVC `db-backups` exists and is `Bound`:

   ```bash
   kubectl get pvc -n retail
   ```

5. Manual test (reproduces the problem):

   ```bash
   kubectl create job --from=cronjob/catalog-db-backup test-1 -n retail
   kubectl get pods -n retail -l job-name=test-1
   kubectl describe pod -n retail -l job-name=test-1
   ```

## Fix

### A. Restore the CronJob manifest

```bash
kubectl apply -n retail -f backup/backup-cronjob.yaml
```

### B. Fix `claimName` with a patch

```bash
kubectl patch cronjob catalog-db-backup -n retail --type=strategic --patch-file docs/runbooks/patches/backup-claim.yaml
```

### C. Revert chaos

```bash
python chaos/chaos.py reset pvc_wrong_claim
```

Restores `claimName` from the snapshot.

## Cleaning up stale Jobs

A Job that already exists keeps its pod template with `db-backups-old`, even after the CronJob is fixed. While such a Job is active, `concurrencyPolicy: Forbid` prevents the CronJob from creating new ones. Delete stale and test Jobs:

```bash
kubectl get jobs -n retail
kubectl delete job <stale-job> -n retail
kubectl delete job test-1 -n retail --ignore-not-found
```

## Verify

```bash
kubectl create job --from=cronjob/catalog-db-backup test-2 -n retail
kubectl wait -n retail --for=condition=complete job/test-2 --timeout=300s
kubectl logs job/test-2 -n retail --tail=20
kubectl delete job test-2 -n retail
kubectl get jobs -n retail
```

- `test-2` logs contain `backup OK: catalog-....sql` (and the file listing from `ls -la /backups`);
- the `test-2` pod finished as `Completed`;
- the next scheduled Job within 5 minutes should also finish as `Complete`;
- in Grafana, **Minutes since last successful backup** resets.

## Notes

- `db-backups` is a `ReadWriteOnce` PVC: only one pod can mount it at a time. Completed pods release the volume, so serial backups work fine.
- If a new Job is still `Pending` after fixing the CronJob, check whether an old Job or the test Job `test-1` is still active.
- The correct PVC is defined in `backup/backup-pvc.yaml`: `db-backups`, 1 Gi, `ReadWriteOnce`.
- Pod `catalog-mysql-0` is healthy here: the backup fails to start solely because of the wrong `claimName`.
