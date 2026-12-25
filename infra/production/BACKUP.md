# Encrypted backup and isolated recovery

Use `scripts/release/backup.py` with the single-server Compose package. It creates an encrypted Restic snapshot containing a PostgreSQL custom-format dump, the stopped MinIO data volume, deployment metadata, and the ten runtime secret files consumed by Compose. A SHA-256 manifest covers each payload. Android signing keys and Caddy's certificate cache are not included. Back up the owner signing key independently; Caddy can obtain new certificates after DNS/ingress recovery.

This is an **on-demand maintenance-window** backup. It does not configure WAL archiving, scheduled jobs, off-host storage, retention, alerts, or a 15-minute RPO. Do not mark those operational items complete. No snapshot pruning or business-data deletion is implemented.

## Capture

Pull the reviewed helper images before scheduling downtime:

```sh
docker pull restic/restic:0.20.0
docker pull alpine:3.20
```

The script pins the Restic image digest. It does not download tools while services are paused. Create a random backup password in a mode-0600 file **outside** the repository and keep a separate, owner-controlled recovery copy. For example, on a private host:

```sh
python3 - <<'PY'
import os, secrets
path = '/PRIVATE/PATH/backup-password'
fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
with os.fdopen(fd, 'w') as output:
    output.write(secrets.token_urlsafe(48))
PY
```

Record which services are running. In an agreed maintenance window stop API and maintenance first, let their active work drain, then stop MinIO. Keep PostgreSQL running. Caddy can also be stopped to avoid exposing errors during the window. Ensure no external process or operator writes to this deployment during capture.

```sh
python3 scripts/release/backup.py capture \
  --env-file /PRIVATE/PATH/deploy.env \
  --repository /PRIVATE/BACKUPS/restic-repository \
  --password-file /PRIVATE/PATH/backup-password
```

The script checks Compose container/volume ownership, the exact enrolled PostgreSQL identity, absence of unfinished migrations, stopped services and absence of runtime/transactional clients. It never stops, starts or reconfigures a service. It refuses to initialize a nonempty directory as a repository, runs the encrypted backup and `restic check --read-data`, then reports the exact successful snapshot ID. An incomplete Restic backup is a failure even if Restic has recorded a partial snapshot; never select `latest` blindly.

Temporary plaintext staging is created under the deployment's private directory, mode 0700, and removed on normal completion/failure. Use encrypted host storage and reserve space for roughly twice the combined dump/object archive. Temporary-file deletion is not secure erasure. Restic runs as the invoking UID; only the read-only, network-isolated volume reader gets the capability needed to read MinIO files owned by another UID. The archive is passed to Restic on stdin, avoiding host-filesystem-specific file-read semantics in Docker.

After capture, resume only the services that were running before the window, in dependency order. A failed backup does not imply a rollback or permission to start a sending worker. Copy the encrypted repository to an independent storage location while no backup is modifying it, then verify it and rehearse a restore there. A local encrypted repository still shares the host's failure risk. Keep its password separately; copying the repository without a recovery password is insufficient.

## Extract without changing a service

```sh
python3 scripts/release/backup.py extract \
  --repository /PRIVATE/BACKUPS/restic-repository \
  --password-file /PRIVATE/PATH/backup-password \
  --snapshot EXACT_SUCCESSFUL_SNAPSHOT_ID \
  --destination /PRIVATE/NEW-RESTORE-DIRECTORY
```

Extraction requires a fresh destination and an explicit snapshot ID. Restic verifies restored bytes; the script accepts only the expected regular-file archive entries and checks the payload manifest. It never imports into PostgreSQL or MinIO. Extracted runtime files contain passwords, JWT/OTP/evidence keys and storage credentials: keep this directory private and out of Git, logs and support attachments.

## Rehearse a complete restore

Use an independent, task-owned Compose project/network and fresh volumes, with no public ports or sending processes. Use the PostgreSQL major version and exact MinIO release recorded in `bundle/manifest.json`. Preserve the source backup and original enrollment.

1. Copy `bundle/runtime/` into a new mode-0700 private directory. Keep passwords and evidence keys unchanged. For the new target configuration only, set its system-identifier fields to `ENROLL_BEFORE_START`; retain the intended logical database name/comment. Use a distinct Compose project and network, update secret paths, and keep ingress private. Do not point the copied metadata at the original project's volumes.
2. Initialize the fresh PostgreSQL service, which creates the operator/migrator/app roles from the recovered passwords. Verify its Compose labels, database name/comment and a system identifier different from the source. Restore `postgres.dump` with `pg_restore --clean --if-exists --exit-on-error` as the operator **only on that verified empty target**. Existing target data must never be replaced by an inferred destination.
3. Create, but do not start, the target MinIO container. Verify its data volume belongs to the new project and is empty. Extract `objects.tar` into that volume, then start MinIO. Never merge this raw archive into a populated/live volume or another MinIO version. Its private IAM state is part of the backup.
4. Enroll the new target using `prepare.py enroll` and the target metadata/private directory. This is a deliberate new identity, not a bypass of the original enrollment guard. Verify restricted runtime ACL, migration ledger, business counts, pending work, representative receipt/sample bytes and their digests through the actual storage adapter.
5. Keep API/maintenance/senders stopped until reconciliation and an explicit target rollout. Restored outbox rows remain pending; a restore is not authorization to send or change receipt decisions. For production recovery also preserve evidence-key history, apply reviewed configuration, reestablish DNS/TLS and perform the full acceptance journey.

The local rehearsal passed encrypted capture, full repository check, verified extraction, restore into a different PostgreSQL cluster and fresh MinIO volume, runtime ACL checks and an actual adapter read with the original object digest. The outbox sentinel remained PENDING with zero attempts. Incorrect backup passwords, a wrong source database identity, running-storage capture, an existing extraction destination and unsafe archive entries were rejected. These are synthetic task-owned fixtures, not a restore of customer production data.

References: [Restic installation and official binaries](https://restic.readthedocs.io/en/stable/020_installation.html), [Restic repository preparation](https://restic.readthedocs.io/en/stable/030_preparing_a_new_repo.html), [Restic backup](https://restic.readthedocs.io/en/stable/040_backup.html), [Restic restore](https://restic.readthedocs.io/en/stable/050_restore.html).
