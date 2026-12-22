#!/usr/bin/env bash
# Seed SPAR id_fa_mappings from farmer registry internal_record_id values.
# PBMS/Bridge beneficiary_id = registry internal_record_id (UUID).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

compose() {
  docker compose -f "${ROOT}/docker/compose.yaml" "$@"
}

if [ "${SPAR_SEED_FARMER_LINKS}" != "true" ]; then
  echo "[spar-seed] farmer links disabled in config/spar-seed.json"
  exit 0
fi

registry_psql() {
  if command -v psql >/dev/null 2>&1; then
    PGPASSWORD="${REGISTRY_DB_PASSWORD}" psql \
      -h "${REGISTRY_DB_HOST}" -p "${REGISTRY_DB_PORT}" \
      -U "${REGISTRY_DB_USER}" -d "${REGISTRY_DB_NAME}" "$@"
    return
  fi
  docker run --rm --network host \
    -e PGPASSWORD="${REGISTRY_DB_PASSWORD}" \
    "${POSTGRES_IMAGE}" \
    psql -h "${REGISTRY_DB_HOST}" -p "${REGISTRY_DB_PORT}" \
    -U "${REGISTRY_DB_USER}" -d "${REGISTRY_DB_NAME}" "$@"
}

spar_psql() {
  compose exec -T -e PGPASSWORD="${SPAR_DB_PASSWORD}" postgres \
    psql -U "${DB_USER_SPAR}" -d "${DB_NAME_SPAR}" "$@"
}

if ! registry_psql -tAc "SELECT 1" >/dev/null 2>&1; then
  echo "[spar-seed] registry DB ${REGISTRY_DB_HOST}:${REGISTRY_DB_PORT}/${REGISTRY_DB_NAME} is not reachable; skip farmer ID→FA links"
  exit 0
fi

table_ok="$(registry_psql -tAc "SELECT to_regclass('public.${SPAR_SEED_REGISTER_TABLE}')" | tr -d '[:space:]')"
if [ -z "$table_ok" ] || [ "$table_ok" = "" ]; then
  echo "[spar-seed] registry table ${SPAR_SEED_REGISTER_TABLE} not found; skip farmer ID→FA links"
  exit 0
fi

mapped="$(spar_psql -tAc "SELECT to_regclass('public.id_fa_mappings')" | tr -d '[:space:]')"
if [ -z "$mapped" ]; then
  echo "[spar-seed] SPAR id_fa_mappings table missing; skip farmer ID→FA links" >&2
  exit 1
fi

LIMIT="${SPAR_SEED_LIMIT}"
BANK_CODE="${EXAMPLE_BANK_CODE}"
BRANCH_CODE="${EXAMPLE_BANK_PROGRAM_ACCOUNT_BRANCH_CODE}"
STRATEGY_ID="${SPAR_SEED_STRATEGY_ID}"

echo "[spar-seed] linking up to ${LIMIT} farmer registry IDs to example bank accounts ..."

TMP_SQL="$(mktemp)"
trap 'rm -f "$TMP_SQL"' EXIT

{
  echo "BEGIN;"
  registry_psql -At -F $'\t' \
    -c "SELECT internal_record_id, functional_record_id, COALESCE(first_name,''), COALESCE(last_name,'')
        FROM ${SPAR_SEED_REGISTER_TABLE}
        ORDER BY internal_record_id
        LIMIT ${LIMIT};" \
  | while IFS=$'\t' read -r internal_id functional_id first_name last_name; do
      [ -z "$internal_id" ] && continue
      account_number="${functional_id//-/}"
      fa_value="account_number:${account_number}.branch_code:${BRANCH_CODE}.bank_code:${BANK_CODE}.mobile_number:.email_address:.fa_type:BANK_ACCOUNT"
      name="$(printf '%s %s' "$first_name" "$last_name" | sed "s/'/''/g")"
      internal_id="${internal_id//\'/\'\'}"
      fa_value="${fa_value//\'/\'\'}"
      printf "INSERT INTO id_fa_mappings (id_value, fa_value, name, additional_info, active, created_at, updated_at)
VALUES ('%s', '%s', '%s', '[{\"strategy_id\": %s}]'::json, true, NOW(), NOW())
ON CONFLICT (id_value) DO UPDATE SET fa_value = EXCLUDED.fa_value, name = EXCLUDED.name, additional_info = EXCLUDED.additional_info, active = true, updated_at = NOW();\n" \
        "$internal_id" "$fa_value" "$name" "$STRATEGY_ID"
    done
  echo "COMMIT;"
} > "$TMP_SQL"

spar_psql -v ON_ERROR_STOP=1 < "$TMP_SQL"

linked="$(spar_psql -tAc "SELECT COUNT(*) FROM id_fa_mappings WHERE active = true;" | tr -d '[:space:]')"
echo "[spar-seed] SPAR now has ${linked} active ID→FA mappings."
