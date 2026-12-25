# Single-server release

This package runs one API, PostgreSQL, private MinIO, Caddy, and isolated maintenance. It does **not** run the sending worker, outbox, Bale/Safir, or receipt-object deletion. Maintenance expires VIP drafts, recovers VIP uploads (including their orphan-object cleanup), and quarantines interrupted receipts. It can change domain state; do not point rehearsal configuration at the existing database.

## Prepare a new host

Install Docker Engine with Compose. Set DNS for the API hostname to the host. Open SSH to operators only and public TCP 80/443; do not publish PostgreSQL, MinIO, or its console. Check disk capacity and arrange encrypted off-host backups before accepting customers. Docker restart policies cover process/daemon restarts; they do not replace external uptime monitoring or a host recovery plan.

Check out a reviewed commit. Create independent secrets with the actual domain and commit:

```sh
python3 scripts/release/prepare.py create \
  --domain api.YOUR-DOMAIN.example --revision REVIEWED_COMMIT
```

The generated `infra/production/deploy.env` contains metadata; `private/` holds secrets. Keep both out of Git and backups accessible to others. The private directory is mode 0700. Its mounted files are 0644 because local Compose bind secrets preserve host ownership and the application runs as non-root UID 1000; directory traversal on the host remains restricted. Protect the host Docker socket as root-equivalent. Signing keys are separate and must never be mounted into runtime services.

The default network is 172.30.0.0/24 and Caddy is 172.30.0.10. If this overlaps a host network, change NETWORK_SUBNET/PROXY_ADDRESS in deployment metadata **and** TRUSTED_PROXY_IPS in the private API JSON together. Do not trust arbitrary forwarded headers.

Commands below assume the generated defaults. Use an explicit `--env-file /private/path/deploy.env` consistently when selecting another deployment.

```sh
docker compose --env-file infra/production/deploy.env -f infra/production/compose.yml build
docker compose --env-file infra/production/deploy.env -f infra/production/compose.yml up -d postgres minio
python3 scripts/release/prepare.py enroll
docker compose --env-file infra/production/deploy.env -f infra/production/compose.yml --profile setup run --rm storage-init
docker compose --env-file infra/production/deploy.env -f infra/production/compose.yml --profile setup run --rm migrate
docker compose --env-file infra/production/deploy.env -f infra/production/compose.yml up -d api maintenance caddy
```

Enrollment verifies the new database name/comment and records its system identifier. It refuses to overwrite an enrolled identity. Migration uses salon_migrator and verifies identity first; API and maintenance use salon_app. Migrations never run implicitly on API startup. Runtime privileges are applied after migration; audit remains append-only and the migration ledger inaccessible to salon_app. Do not start API or maintenance when migration/ACL verification fails. Compose does not run migration automatically or enforce completion of that separate operator step; do not bypass assertions.

Do not use this fresh-host initializer to overwrite or silently import the Mac database. Data transfer needs its own inventory, preflight, backup/restore proof, secrets/evidence-key preservation, and approval. Existing receipts and contracts need their original links and cryptographic keys. Publish CONTRACT_V2 explicitly and create the platform admin using the existing operator workflow after reviewing the target. Signup, agreement acceptance and manual transfer default off. OTP and evidence encryption settings are deliberately absent: configure reviewed private values before enabling those flows. Keep provider sends and automatic receipt deletion off. Never copy a development account/password into production.

## Verify and operate

Check `/health` and `/health/ready` over the real HTTPS hostname, the reported revision, runtime identity, migration ledger and restricted ACL. Readiness covers PostgreSQL, so separately verify authenticated object PUT/read-back, OTP readiness, and each enabled business flow. `/metrics` and `/docs` are blocked by Caddy. Only 80/443 should be externally reachable. Caddy overwrites forwarded client IPs; Express trusts only that proxy. Login/OTP limits still assume one API instance.

Before maintenance starts, inspect old drafts, receipt uploads, VIP cleanup rows and pending outbox work. Establish the finite accepted-PUT lifetime and settlement bound required by the existing VIP recovery contract in architecture/operations.md; the client timeout alone is not that proof. The outbox remains untouched by this module. A queued row is not a provider send. Observe maintenance startup and a complete polling interval. Stop with `docker compose ... stop maintenance`; SIGTERM drains its bounded work. The normal worker is intentionally absent.

For an update: save the old revision/config, take database **and** object backups, restore them to a separate private environment and verify counts plus representative object checksums, run read-only historical preflight, then build the reviewed image, run controlled migration, and replace API/maintenance. Keep previous images. Never run `down -v` on production. Downgrading code after additive schema migration is allowed only after checking compatibility; do not improvise SQL rollback or assume a previous image understands new data. If incompatible, stop mutations and follow the verified restore procedure, accounting for writes since the backup.

The rehearsal overlay binds only 127.0.0.1:18080/18443 when corresponding metadata is supplied and uses Caddy's private test CA. It is not a public TLS certificate. Production uses the normal Caddyfile with ACME and requires working DNS/ports.

## Backup and recovery

Use the [encrypted backup runbook](BACKUP.md) for a quiescent database/object/config snapshot and verified extraction. Its complete restore was rehearsed on separate PostgreSQL and MinIO resources. Off-host storage, scheduling, retention and WAL recovery remain deployment work.

## Android release

Owner supplies a durable signing identity and backs it up separately. Create a private Java properties file containing `storeFile` (absolute keystore path), `storePassword`, `keyAlias`, `keyPassword`; restrict it and the keystore to mode 0600. Do not commit them. Losing the signing key prevents compatible direct APK updates.

```sh
API_BASE_URL=https://api.YOUR-DOMAIN.example \
SALON_SIGNING_PROPERTIES=/private/path/android.properties \
  bash scripts/release/build-android.sh
```

Output: `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`. Release tasks reject missing signing properties and missing/insecure API addresses; debug keeps local development support. Main manifest enables Internet and forbids cleartext. Verify APK signer, application ID/version and merged manifest before distribution. The build toolchain requires AGP 9.1.1 for compile SDK 37.0; this is compilation support, not a change to the target SDK.

A QA key or `.invalid` endpoint is only a build rehearsal. Before customer delivery build with the owner key and actual HTTPS domain, install on a physical Android device, and test fresh install, login/OTP, contract/payment, image upload, VIP/manual work, report reconciliation and upgrade retaining session/data. Increment versionCode for each distributed update. No store publication, signing-key rotation, iOS or update notifier is implied by this package.

References: [Docker Compose secrets](https://docs.docker.com/compose/how-tos/use-secrets/), [Caddy reverse proxy headers](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy), [Flutter Android release](https://docs.flutter.dev/deployment/android), [Android AGP/API compatibility](https://developer.android.com/build/releases/about-agp).
