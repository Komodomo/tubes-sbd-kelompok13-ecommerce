#!/usr/bin/env bash
# Automated MySQL full backup with 7-day retention rotation (Linux/Docker cron compatible).
# The dump goes to salinan1_utama, then is copied to salinan2_media_lain and salinan3_offsite (3-2-1 simulation).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

BACKUP_DIR="${BACKUP_DIR:-${REPO_ROOT}/backups}"
RETENTION_DAYS="${RETENTION_DAYS:-7}"
DB_HOST="${DB_HOST:-127.0.0.1}"
DB_USER="${DB_USER:-root}"
DOCKER_CONTAINER="${DOCKER_CONTAINER:-omnistore-mysql}"

if ! [[ "${RETENTION_DAYS}" =~ ^[0-9]+$ ]] || [ "${RETENTION_DAYS}" -lt 1 ]; then
    echo "RETENTION_DAYS must be an integer >= 1 (got: ${RETENTION_DAYS})" >&2
    exit 1
fi

COPY_DIRS=("${BACKUP_DIR}/salinan1_utama" "${BACKUP_DIR}/salinan2_media_lain" "${BACKUP_DIR}/salinan3_offsite")
mkdir -p "${COPY_DIRS[@]}"
LOG_FILE="${BACKUP_DIR}/backup_rotate.log"

log_msg() {
    local level="$1"
    local msg="$2"
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    printf '[%s] [%s] %s\n' "${ts}" "${level}" "${msg}" | tee -a "${LOG_FILE}"
}

read_env_var() {
    local key="$1"
    local env_file="${REPO_ROOT}/.env"
    if [ ! -f "${env_file}" ]; then
        return 0
    fi
    awk -F= -v k="${key}" '
        $0 ~ /^[[:space:]]*#/ || NF < 2 { next }
        {
            cur = $1
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", cur)
            if (cur == k) {
                val = substr($0, index($0, "=") + 1)
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
                gsub(/^["'\'']|["'\'']$/, "", val)
                print val
                exit
            }
        }
    ' "${env_file}"
}

DB_NAME="${DB_NAME:-$(read_env_var MYSQL_DATABASE)}"
DB_NAME="${DB_NAME:-omnistore_db}"
DB_PORT="${DB_PORT:-$(read_env_var MYSQL_PORT)}"
DB_PORT="${DB_PORT:-3306}"
DB_PASSWORD="${MYSQL_PWD:-$(read_env_var MYSQL_ROOT_PASSWORD)}"

if [ -z "${DB_PASSWORD}" ]; then
    log_msg "ERROR" "MYSQL_ROOT_PASSWORD is missing in .env and MYSQL_PWD is not set."
    exit 1
fi

TIMESTAMP="$(date '+%Y%m%d_%H%M%S')"
BACKUP_FILE="${COPY_DIRS[0]}/${DB_NAME}_full_${TIMESTAMP}.sql"
START_TS="$(date +%s)"

log_msg "INFO" "Starting full backup of '${DB_NAME}' -> ${BACKUP_FILE}"

DUMP_OK=0
if command -v mysqldump >/dev/null 2>&1; then
    if MYSQL_PWD="${DB_PASSWORD}" mysqldump \
        -h "${DB_HOST}" -P "${DB_PORT}" -u "${DB_USER}" \
        --single-transaction --routines --triggers --source-data=2 \
        --result-file="${BACKUP_FILE}" "${DB_NAME}"; then
        DUMP_OK=1
    fi
elif command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' | grep -qx "${DOCKER_CONTAINER}"; then
    if docker exec -e MYSQL_PWD="${DB_PASSWORD}" "${DOCKER_CONTAINER}" \
        mysqldump -u "${DB_USER}" --single-transaction --routines --triggers --source-data=2 \
        "${DB_NAME}" > "${BACKUP_FILE}"; then
        DUMP_OK=1
    fi
else
    log_msg "ERROR" "Neither local mysqldump nor running container '${DOCKER_CONTAINER}' is available."
    exit 1
fi

END_TS="$(date +%s)"
DURATION="$((END_TS - START_TS))"

if [ "${DUMP_OK}" -ne 1 ] || [ ! -s "${BACKUP_FILE}" ]; then
    rm -f "${BACKUP_FILE}"
    log_msg "ERROR" "Backup failed (duration: ${DURATION}s). Retention cleanup skipped."
    exit 1
fi

SIZE_BYTES="$(wc -c < "${BACKUP_FILE}")"
SIZE_MB="$(awk -v b="${SIZE_BYTES}" 'BEGIN { printf "%.2f", b / 1048576 }')"
log_msg "INFO" "Backup completed: $(basename "${BACKUP_FILE}") (${SIZE_MB} MB in ${DURATION}s)"

# Copy to the other two locations and verify each copy before any old backup is removed.
for copy_dir in "${COPY_DIRS[@]:1}"; do
    copy_name="$(basename "${copy_dir}")"
    if cp -p "${BACKUP_FILE}" "${copy_dir}/" && cmp -s "${BACKUP_FILE}" "${copy_dir}/$(basename "${BACKUP_FILE}")"; then
        log_msg "INFO" "Copied to ${copy_name} (content match)"
    else
        log_msg "ERROR" "Copy to ${copy_name} failed. Retention cleanup skipped."
        exit 1
    fi
done

for copy_dir in "${COPY_DIRS[@]}"; do
    copy_name="$(basename "${copy_dir}")"
    DELETED_COUNT=0
    while IFS= read -r -d '' old_file; do
        rm -f "${old_file}"
        DELETED_COUNT=$((DELETED_COUNT + 1))
        log_msg "INFO" "Rotated ${copy_name} (deleted > ${RETENTION_DAYS} days): $(basename "${old_file}")"
    done < <(find "${copy_dir}" -maxdepth 1 -type f -name "${DB_NAME}_full_*.sql" -mtime +"${RETENTION_DAYS}" -print0)

    REMAINING_COUNT="$(find "${copy_dir}" -maxdepth 1 -type f -name "${DB_NAME}_full_*.sql" | wc -l | tr -d ' ')"
    log_msg "INFO" "Rotation summary ${copy_name}: deleted=${DELETED_COUNT}, remaining=${REMAINING_COUNT} (retention=${RETENTION_DAYS} days)"
done
