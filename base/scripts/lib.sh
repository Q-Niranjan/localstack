# shellcheck shell=bash
# Shared helpers for localstack stacks.
# Each product stack stays independently runnable: cd localstack/<stack> && ./run-stack.sh
# Postgres and Redis live in localstack/base.

if [ -n "${LOCALSTACK_COMMON_LOADED:-}" ]; then
  return 0 2>/dev/null || true
fi
LOCALSTACK_COMMON_LOADED=1

LOCALSTACK_BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCALSTACK_HOME="$(cd "${LOCALSTACK_BASE}/.." && pwd)"
LOCALSTACK_COMMON="$LOCALSTACK_BASE"

# service_mode <compose-service> → docker | local | off
service_mode() {
  local name="$1"
  local base="${LOCALSTACK_BASE_JSON:?}"
  local raw
  raw="$(jq -r --arg n "$name" '
    if (.services.required | has($n)) then .services.required[$n]
    elif (.services.optional | has($n)) then .services.optional[$n]
    else "missing" end
    | if type == "boolean" then (if . then "docker" else "off" end) else tostring end
  ' "$base")"
  case "$raw" in
    docker|local|off) printf '%s' "$raw" ;;
    *)
      echo "[localstack] service ${name}: expected docker, local, or false (got ${raw})" >&2
      return 1
      ;;
  esac
}

docker_services() {
  local s mode
  for s in "$@"; do
    mode="$(service_mode "$s")"
    if [ "$mode" = "docker" ]; then
      printf '%s\n' "$s"
    fi
  done
}

service_on() {
  local mode
  mode="$(service_mode "$1")"
  [ "$mode" = "docker" ] || [ "$mode" = "local" ]
}

print_section() {
  printf '\n'
  printf '  %s\n' "$1"
  printf '  ─────────────────────────────────────────────────────────────────────────\n'
}

check_images_begin() {
  CHECK_IMAGES_MISSING=""
}

append_missing_image() {
  CHECK_IMAGES_MISSING="${CHECK_IMAGES_MISSING}  - ${1}: ${2}"$'\n'
}

ensure_image() {
  local label=$1 ref=$2
  if [ -z "$ref" ] || [ "$ref" = null ]; then
    append_missing_image "$label" '(not resolved)'
    return 1
  fi
  if docker image inspect "$ref" >/dev/null 2>&1; then
    return 0
  fi
  echo "[check-images] pulling ${label}: ${ref}" >&2
  if ! docker pull "$ref" >&2; then
    append_missing_image "$label" "$ref"
    return 1
  fi
  if docker image inspect "$ref" >/dev/null 2>&1; then
    return 0
  fi
  append_missing_image "$label" "$ref"
  return 1
}

consider_image() {
  local label=$1 svc=$2 ref=$3
  if [ "$(service_mode "$svc")" != "docker" ]; then
    return 0
  fi
  ensure_image "$label" "$ref" || true
}

check_images_end() {
  local ok_msg=$1
  local fail_hint=${2:-Pull failed. Check the image names in config.}
  if [ -z "${CHECK_IMAGES_MISSING}" ]; then
    echo "[check-images] ${ok_msg}"
    return 0
  fi
  local count
  count=$(printf '%s' "$CHECK_IMAGES_MISSING" | grep -c '^' || true)
  echo "[check-images] missing ${count} image(s):" >&2
  printf '%s' "$CHECK_IMAGES_MISSING" >&2
  echo >&2
  echo "$fail_hint" >&2
  return 1
}

load_base_env() {
  local cfg="${LOCALSTACK_BASE}/config/config.json"
  if [ ! -f "$cfg" ]; then
    echo "[base] missing ${cfg}" >&2
    return 1
  fi
  export POSTGRES_IMAGE="$(jq -r '.images.postgres' "$cfg")"
  export REDIS_IMAGE="$(jq -r '.images.redis' "$cfg")"
  export POSTGRES_HOST_PORT="$(jq -r '.ports.postgres' "$cfg")"
  export PORT_REDIS="$(jq -r '.ports.redis' "$cfg")"
  export POSTGRES_PASSWORD="$(jq -r '.secrets.postgresPassword' "$cfg")"
  export BASE_NETWORK="$(jq -r '.network' "$cfg")"
  export BASE_PROJECT_NAME="$(jq -r '.projectName' "$cfg")"
}

base_compose() {
  docker compose -p "${BASE_PROJECT_NAME:-openg2p-base}" -f "${LOCALSTACK_BASE}/docker-compose/compose.yaml" "$@"
}

base_psql() {
  base_compose exec -T -e PGPASSWORD="${POSTGRES_PASSWORD}" postgres \
    psql -U postgres "$@"
}

ensure_base() {
  bash "${LOCALSTACK_BASE}/scripts/run-base.sh" up
}

base_psql_admin() {
  base_psql -d postgres -v ON_ERROR_STOP=1 "$@"
}

postgres_running() {
  docker inspect -f '{{.State.Running}}' openg2p-base-postgres 2>/dev/null | grep -qx true
}

ensure_pg_role() {
  local user=$1 password=$2 extra=${3:-}
  base_psql_admin -tAc "SELECT 1 FROM pg_roles WHERE rolname='${user}'" | grep -q 1 \
    || base_psql_admin -c "CREATE USER ${user} WITH PASSWORD '${password}' ${extra};"
  base_psql_admin -c "ALTER USER ${user} WITH PASSWORD '${password}';"
}

ensure_pg_db() {
  local db=$1 owner=$2
  base_psql_admin -tAc "SELECT 1 FROM pg_database WHERE datname='${db}'" | grep -q 1 \
    || base_psql_admin -c "CREATE DATABASE ${db} OWNER ${owner};"
}

ensure_pg_ext() {
  local db=$1
  base_psql -d "$db" -v ON_ERROR_STOP=1 -c "CREATE EXTENSION IF NOT EXISTS pg_trgm;"
}

drop_pg_db() {
  local db=$1
  base_psql_admin -c "DROP DATABASE IF EXISTS ${db} WITH (FORCE);"
}

drop_pg_role() {
  local user=$1
  base_psql_admin -c "DROP USER IF EXISTS ${user};"
}

flush_redis_db() {
  local db=$1
  base_compose exec -T redis redis-cli -n "$db" FLUSHDB >/dev/null
}
