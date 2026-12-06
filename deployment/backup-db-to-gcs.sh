#!/usr/bin/env bash
set -euo pipefail

# Dumps the local PostgreSQL "habits" database and uploads it to Google Cloud Storage.
# Runs ONLY on the PRIMARY home server (the one behind habit-api.productivitytools.top).
#
# Required env (set by the GitHub Actions workflow):
#   EXPECTED_HOSTNAME  - hostname this script is allowed to run on (primary)
# Optional env:
#   GCS_BUCKET         (default pwujczyk-pt-db-backup)
#   GCS_OBJECT         (default pthabits.sql.gz)
#   DB_NAME            (default habits)
#   GCP_KEY_FILE       - path to the writer service-account JSON (otherwise resolved below)
#   PYTHON_BIN         (default: python3 from /opt/habits-db-backup/.venv if present)

GCS_BUCKET="${GCS_BUCKET:-pwujczyk-pt-db-backup}"
GCS_OBJECT="${GCS_OBJECT:-pthabits.sql.gz}"
DB_NAME="${DB_NAME:-habits}"
EXPECTED_HOSTNAME="${EXPECTED_HOSTNAME:-}"
KEY_FILENAME="PT-pwujczyk-pt-db-backup-writer.json"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="${SCRIPT_DIR}/gcs-backup-tool.py"
PYTHON_BIN="${PYTHON_BIN:-}"
if [[ -z "${PYTHON_BIN}" ]]; then
  if [[ -x /opt/habits-db-backup/.venv/bin/python3 ]]; then
    PYTHON_BIN=/opt/habits-db-backup/.venv/bin/python3
  else
    PYTHON_BIN=python3
  fi
fi

THIS_HOST="$(hostname)"
if [[ -z "${EXPECTED_HOSTNAME}" ]]; then
  echo "ERROR: EXPECTED_HOSTNAME is not set. Refusing to run without knowing which host is primary." >&2
  exit 1
fi
if [[ "${THIS_HOST,,}" != "${EXPECTED_HOSTNAME,,}" && "${THIS_HOST,,}" != "${EXPECTED_HOSTNAME,,}."* ]]; then
  echo "ERROR: This script must run on the primary host '${EXPECTED_HOSTNAME}', but hostname is '${THIS_HOST}'." >&2
  exit 1
fi

resolve_key_file() {
  if [[ -n "${GCP_KEY_FILE:-}" && -f "${GCP_KEY_FILE}" ]]; then
    echo "${GCP_KEY_FILE}"; return 0
  fi
  local candidates=(
    "/etc/habits-backup/${KEY_FILENAME}"
    /home/*/github/Home.Configuration/"${KEY_FILENAME}"
    /home/*/Home.Configuration/"${KEY_FILENAME}"
    /home/*/repos/Home.Configuration/"${KEY_FILENAME}"
  )
  for c in "${candidates[@]}"; do
    [[ -f "${c}" ]] && { echo "${c}"; return 0; }
  done
  return 1
}

KEY_FILE="$(resolve_key_file || true)"
if [[ -z "${KEY_FILE}" ]]; then
  echo "ERROR: Could not find ${KEY_FILENAME}. Put it in /etc/habits-backup/ or pull Home.Configuration, or set GCP_KEY_FILE." >&2
  exit 1
fi

if ! "${PYTHON_BIN}" -c "import google.cloud.storage" >/dev/null 2>&1; then
  echo "ERROR: ${PYTHON_BIN} lacks google-cloud-storage (pip install google-cloud-storage)." >&2
  exit 1
fi

TMP_DUMP="$(mktemp /tmp/pthabits-XXXXXX.sql.gz)"
trap 'rm -f "${TMP_DUMP}"' EXIT

echo "[$(date -Iseconds)] Backing up '${DB_NAME}' on ${THIS_HOST} -> gs://${GCS_BUCKET}/${GCS_OBJECT}"
echo "Using service account key: ${KEY_FILE}"

# --clean/--if-exists so the restore can be applied onto a freshly created DB
# or on top of an existing one; --no-owner/--no-privileges avoids role mismatches.
sudo -u postgres pg_dump --clean --if-exists --no-owner --no-privileges "${DB_NAME}" | gzip -9 > "${TMP_DUMP}"

if [[ ! -s "${TMP_DUMP}" ]]; then
  echo "ERROR: dump is empty. Aborting upload." >&2
  exit 1
fi
echo "Verifying gzip integrity..."
gzip -t "${TMP_DUMP}"

HABIT_COUNT="$(sudo -u postgres psql -d "${DB_NAME}" -tAc "SELECT COUNT(*) FROM habits;" 2>/dev/null || echo unknown)"
EXEC_COUNT="$(sudo -u postgres psql -d "${DB_NAME}" -tAc "SELECT COUNT(*) FROM executions;" 2>/dev/null || echo unknown)"
echo "Dump size: $(du -h "${TMP_DUMP}" | cut -f1); habits=${HABIT_COUNT}, executions=${EXEC_COUNT}"

"${PYTHON_BIN}" "${TOOL}" upload "${KEY_FILE}" "${GCS_BUCKET}" "${GCS_OBJECT}" "${TMP_DUMP}"

echo "[$(date -Iseconds)] Backup finished successfully."
