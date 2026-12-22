# shellcheck shell=bash
# Load config/base-docker.json into the environment for docker compose.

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
      echo "[pbms] service ${name}: expected docker, local, or false (got ${raw})" >&2
      return 1
      ;;
  esac
}

load_compose_env() {
  local root
  root=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
  local base="${root}/config/base-docker.json"

  if ! command -v jq >/dev/null 2>&1; then
    echo "[pbms] jq is required" >&2
    return 1
  fi

  export LOCALSTACK_ROOT="$root"
  export LOCALSTACK_BASE_JSON="$base"

  jq_val() { jq -r "$1" "$base"; }

  local invalid
  invalid="$(jq -r '
    [.services.required, .services.optional] | add | to_entries[]
    | select(.value != true and .value != false and .value != "docker" and .value != "local")
    | "\(.key)=\(.value | tostring)"
  ' "$base")"
  if [ -n "$invalid" ]; then
    echo "[pbms] invalid service mode (use \"docker\", \"local\", or false):" >&2
    printf '%s\n' "$invalid" >&2
    return 1
  fi

  export COMPOSE_PROJECT_NAME="$(jq_val '.projectName')"
  export POSTGRES_IMAGE="$(jq_val '.images.postgres')"
  export REDIS_IMAGE="$(jq_val '.images.redis')"
  export DOCKER_IMAGE_ODOO="$(jq_val '.images.odoo')"
  export DOCKER_IMAGE_STAFF_API="$(jq_val '.images.staffApi')"
  export DOCKER_IMAGE_CELERY="$(jq_val '.images.celery')"

  export POSTGRES_HOST_PORT="$(jq_val '.ports.postgres')"
  export PORT_REDIS="$(jq_val '.ports.redis')"
  export PORT_ODOO="$(jq_val '.ports.odoo')"
  export PORT_STAFF_API="$(jq_val '.ports.staffApi')"

  export POSTGRES_PASSWORD="$(jq_val '.secrets.postgresPassword')"
  export PBMS_DB_PASSWORD="$(jq_val '.secrets.pbmsDbPassword')"
  export ODOO_ADMIN_PASSWORD="$(jq_val '.secrets.odooAdminPassword')"

  export DB_USER_PBMS="$(jq_val '.database.pbmsUser')"
  export DB_NAME_PBMS="$(jq_val '.database.pbmsName')"
  export DB_USER_BGTASK="$(jq_val '.database.bgTaskUser')"
  export DB_NAME_BGTASK="$(jq_val '.database.bgTaskName')"

  export REGISTRY_DB_HOST="$(jq_val '.registry.host')"
  export REGISTRY_DB_PORT="$(jq_val '.registry.port')"
  export REGISTRY_DB_USER="$(jq_val '.registry.user')"
  export REGISTRY_DB_PASSWORD="$(jq_val '.registry.password')"
  export REGISTRY_DB_NAME="$(jq_val '.registry.name')"
  export REGISTRY_CONNECTOR="$(jq_val '.registry.connector')"
  export REGISTRY_CONNECTION_STRING="postgresql://${REGISTRY_DB_USER}:${REGISTRY_DB_PASSWORD}@${REGISTRY_DB_HOST}:${REGISTRY_DB_PORT}/${REGISTRY_DB_NAME}"

  export BRIDGE_API_URL="$(jq_val '.bridge.apiUrl')"
  export REDIS_DB="$(jq_val '.redisDb')"
  export REDIS_URL="redis://redis:6379/${REDIS_DB}"

  local seed="${root}/config/odoo-seed.json"
  export ODOO_BOOTSTRAP_MODULES="$(jq -r '.bootstrapModules' "$seed")"
  export ODOO_ADMIN_LOGIN="$(jq -r '.adminLogin' "$seed")"
  export STAFF_API_URL_FROM_ODOO="$(jq -r '.staffApiUrlFromOdoo' "$seed")"
  export PBMS_ADMIN_GROUPS="$(jq -r '.adminGroups | join(",")' "$seed")"

  local profiles
  profiles="$(jq -r '
    [.services.required, .services.optional] | add
    | to_entries[]
    | select(.value == true or .value == "docker")
    | .key
  ' "$base" | paste -sd, -)"
  export COMPOSE_PROFILES="$profiles"
}
