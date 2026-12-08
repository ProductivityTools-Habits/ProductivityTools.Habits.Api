#!/usr/bin/env bash
set -euo pipefail

# Restores the local PostgreSQL "habits" database from the daily dump in Google Cloud Storage.
# Runs ONLY on the SECONDARY home server. Several guards protect the primary:
#   1. hostname must equal EXPECTED_HOSTNAME and must NOT equal FORBIDDEN_HOSTNAME
#   2. the public API (PUBLIC_API_URL/debug/servername) must not report this hostname
#
# Required env (set by the GitHub Actions workflow):
#   EXPECTED_HOSTNAME   - secondary hostname this script may run on
#   FORBIDDEN_HOSTNAME  - primary hostname (never restore there)
# Optional env:
#   GCS_BUCKET          (default pwujczyk-pt-db-backup)
#   GCS_OBJECT          (default pthabits.sql.gz)
#   DB_NAME             (default habits)
#   SERVICE_NAME        (default habits)
#   PUBLIC_API_URL      (default https://habit-api.productivitytools.top)
#   GCP_KEY_FILE        - path to the reader service-account JSON (otherwise resolved below)
#   PYTHON_BIN          (default: python3 from /opt/habits-db-backup/.venv if present)

GCS_BUCKET="${GCS_BUCKET:-pwujczyk-pt-db-backup}"
GCS_OBJECT="${GCS_OBJECT:-pthabits.sql.gz}"
DB_NAME="${DB_NAME:-habits}"
SERVICE_NAME="${SERVICE_NAME:-habits}"
PUBLIC_API_URL="${PUBLIC_API_URL:-https://habit-api.productivitytools.top}"
EXPECTED_HOSTNAME="${EXPECTED_HOSTNAME:-}"
FORBIDDEN_HOSTNAME="${FORBIDDEN_HOSTNAME:-}"
KEY_FILENAME="PT-pwujczyk-pt-db-backup-reader.json"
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

same_host() { # same_host <a> <b>  (case-insensitive, tolerates FQDN suffix)
  local a="${1,,}" b="${2,,}"
  [[ -n "${a}" && -n "${b}" ]] && { [[ "${a}" == "${b}" || "${a}" == "${b}."* || "${b}" == "${a}."* ]]; }
}

THIS_HOST="$(hostname)"
if [[ -z "${EXPECTED_HOSTNAME}" || -z "${FORBIDDEN_HOSTNAME}" ]]; then
  echo "ERROR: EXPECTED_HOSTNAME and FORBIDDEN_HOSTNAME must both be set." >&2
  exit 1
fi
if same_host "${THIS_HOST}" "${FORBIDDEN_HOSTNAME}"; then
  echo "ERROR: Refusing to restore on PRIMARY host '${THIS_HOST}'. This would destroy production data." >&2
  exit 1
fi
if ! same_host "${THIS_HOST}" "${EXPECTED_HOSTNAME}"; then
  echo "ERROR: This script must run on the secondary host '${EXPECTED_HOSTNAME}', but hostname is '${THIS_HOST}'." >&2
  exit 1
fi

# Guard 2: ask the public endpoint who is serving production right now.
PUBLIC_SERVER="$(curl -fsS --max-time 15 "${PUBLIC_API_URL}/debug/servername" 2>/dev/null \
  | sed -n 's/.*"serverName"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' || true)"
if [[ -z "${PUBLIC_SERVER}" ]]; then
  echo "WARNING: Could not read ${PUBLIC_API_URL}/debug/servername; continuing based on hostname guards only."
elif same_host "${PUBLIC_SERVER}" "${THIS_HOST}"; then
  echo "ERROR: ${PUBLIC_API_URL} is served by THIS machine ('${PUBLIC_SERVER}'). It is the live primary - refusing to restore." >&2
  echo "       Update PRIMARY_HOST/SECONDARY_HOST in .github/workflows/backup-and-sync-db.yml." >&2
  exit 1
else
  echo "Public API is served by '${PUBLIC_SERVER}' (not this host) - OK to restore here."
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
SERVICE_STOPPED=0
cleanup() {
  rm -f "${TMP_DUMP}" "${TMP_DUMP}.part"
  if [[ "${SERVICE_STOPPED}" -eq 1 ]]; then
    echo "Starting ${SERVICE_NAME}..."
    sudo systemctl start "${SERVICE_NAME}" || true
  fi
}
trap cleanup EXIT

echo "[$(date -Iseconds)] Restoring '${DB_NAME}' on ${THIS_HOST} from gs://${GCS_BUCKET}/${GCS_OBJECT}"
echo "Using service account key: ${KEY_FILE}"

"${PYTHON_BIN}" "${TOOL}" download "${KEY_FILE}" "${GCS_BUCKET}" "${GCS_OBJECT}" "${TMP_DUMP}"

if [[ ! -s "${TMP_DUMP}" ]]; then
  echo "ERROR: Downloaded dump is empty. Aborting restore." >&2
  exit 1
fi
echo "Verifying gzip integrity..."
gzip -t "${TMP_DUMP}"

echo "Stopping ${SERVICE_NAME}..."
sudo systemctl stop "${SERVICE_NAME}" || true
SERVICE_STOPPED=1

echo "Recreating local database '${DB_NAME}'..."
sudo -u postgres psql -v ON_ERROR_STOP=1 <<SQL
SELECT pg_terminate_backend(pid) FROM pg_stat_activity
WHERE datname = '${DB_NAME}' AND pid <> pg_backend_pid();
DROP DATABASE IF EXISTS "${DB_NAME}";
CREATE DATABASE "${DB_NAME}";
SQL

echo "Loading dump into '${DB_NAME}'..."
gunzip -c "${TMP_DUMP}" | sudo -u postgres psql -d "${DB_NAME}" -v ON_ERROR_STOP=1 -q

HABIT_COUNT="$(sudo -u postgres psql -d "${DB_NAME}" -tAc "SELECT COUNT(*) FROM habits;" 2>/dev/null || echo unknown)"
EXEC_COUNT="$(sudo -u postgres psql -d "${DB_NAME}" -tAc "SELECT COUNT(*) FROM executions;" 2>/dev/null || echo unknown)"
echo "Restore complete: habits=${HABIT_COUNT}, executions=${EXEC_COUNT}"

echo "Starting ${SERVICE_NAME}..."
sudo systemctl start "${SERVICE_NAME}"
SERVICE_STOPPED=0

# Smoke check: the local API should come back and answer with this hostname.
for i in $(seq 1 20); do
  PORT="$(sed -n 's/^server\.port=//p' "$HOME/github/Home.Configuration/ProductivityTools.Habits.Api.properties" 2>/dev/null | tr -d '[:space:]' | tail -1)"
  if curl -fsS --max-time 3 "http://localhost:${PORT:-8080}/debug/servername" >/dev/null 2>&1; then
    echo "Local API is up on port ${PORT:-8080}."
    break
  fi
  sleep 3
done

echo "[$(date -Iseconds)] Restore finished successfully."
