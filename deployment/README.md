# Habits – nightly DB backup to GCS & secondary sync

Daily `pg_dump` of the PostgreSQL database `habits` on the **primary** home server → `gs://pwujczyk-pt-db-backup/pthabits.sql.gz` → restore on the **secondary** home server. Orchestrated by GitHub Actions ([backup-and-sync-db.yml](../.github/workflows/backup-and-sync-db.yml)) on self-hosted runners, same pattern as `ProductivityTools.Journal.Api`.

## Which machine is primary?

**Primary = the machine that serves `https://habit-api.productivitytools.top`** (router port-forward / reverse proxy points at it). Secondary runs the same app + DB but receives no traffic, so it is safe to overwrite every night.

How to check:
- open the web app – the grey chip next to your e-mail in the top bar shows the API hostname, or
- `curl -s https://habit-api.productivitytools.top/debug/servername` and compare with `hostname` on each server.

The decision is recorded **only** in the workflow:

```yaml
env:
  PRIMARY_HOST: '<runner name of the primary>'
  SECONDARY_HOST: '<runner name of the secondary>'
```

Runner names are printed by the `resolve-runners` job (or see *Settings → Actions → Runners*). Fill these in before the first run.

### Guards against restoring onto production
1. `backup-db-to-gcs.sh` refuses to run unless `hostname == PRIMARY_HOST`.
2. `restore-db-from-gcs.sh` refuses to run if `hostname == PRIMARY_HOST` or `hostname != SECONDARY_HOST`.
3. `restore-db-from-gcs.sh` additionally calls `PUBLIC_API_URL/debug/servername`; if the public API answers with **this** hostname, the machine is live primary and the restore aborts – even if the workflow env is stale.

When you promote the secondary (move DNS/port-forward), swap the two env values **before** the next nightly run.

## Flow

1. **Schedule** `02:41 UTC` daily, or *Actions → Backup and Sync Database → Run workflow* with `both` / `backup-only` / `restore-only`.
2. **`resolve-runners`** finds online self-hosted runners matching `PRIMARY_HOST` / `SECONDARY_HOST`.
3. **`backup-primary`** – `pg_dump --clean --if-exists --no-owner | gzip`, `gzip -t`, row counts logged, upload with the *writer* service account ([backup-db-to-gcs.sh](backup-db-to-gcs.sh)).
4. **`restore-secondary`** (only after a successful backup) – download with the *reader* key, `gzip -t`, `systemctl stop habits`, `DROP/CREATE DATABASE`, `psql < dump`, `systemctl start habits`, local smoke check ([restore-db-from-gcs.sh](restore-db-from-gcs.sh)).
5. **`secondary-runner-check`** fails the run when the secondary was offline, so a missed restore is visible.

Object Versioning on the bucket keeps previous generations, so a bad dump can be rolled back from the GCS console.

## One-time setup

### Service-account keys
Both scripts look for the key in this order: `GCP_KEY_FILE` env (set from GitHub secrets `GCS_BACKUP_WRITER_KEY` / `GCS_BACKUP_READER_KEY` if present) → `/etc/habits-backup/<key>.json` → `~/github/Home.Configuration/<key>.json`.

- Reader: `PT-pwujczyk-pt-db-backup-reader.json` – already in `Home.Configuration`.
- Writer: `PT-pwujczyk-pt-db-backup-writer.json` – created for Journal; extend its IAM condition so it may also write `pthabits*`:

```bash
gcloud storage buckets add-iam-policy-binding gs://pwujczyk-pt-db-backup \
  --member="serviceAccount:pwujczyk-pt-db-backup-writer@ptprojectsweb.iam.gserviceaccount.com" \
  --role="roles/storage.objectUser" \
  --condition="expression=resource.name.startsWith('projects/_/buckets/pwujczyk-pt-db-backup/objects/pthabits'),title=pthabits-backup-writer,description=Upload/overwrite pthabits backup objects"
```

### Sudo for the runner user (both servers)
The runner needs password-less sudo for Postgres and the service:

```text
# /etc/sudoers.d/gha-runner-habits-backup
gha-runner ALL=(postgres) NOPASSWD: /usr/bin/pg_dump, /usr/bin/psql
gha-runner ALL=(ALL) NOPASSWD: /usr/bin/systemctl stop habits, /usr/bin/systemctl start habits, /usr/bin/mkdir, /usr/bin/python3, /opt/habits-db-backup/.venv/bin/pip, /usr/bin/apt-get
```

(Adjust the user name; the deploy workflow already requires a similar entry.)

### Manual run / debugging

```bash
# on primary
EXPECTED_HOSTNAME=$(hostname) ./deployment/backup-db-to-gcs.sh
# on secondary
EXPECTED_HOSTNAME=$(hostname) FORBIDDEN_HOSTNAME=<primary> ./deployment/restore-db-from-gcs.sh
```
