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
      echo "[bridge-spar] service ${name}: expected docker, local, or false (got ${raw})" >&2
      return 1
      ;;
  esac
}

load_compose_env() {
  local root
  root=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
  local base="${root}/config/base-docker.json"
  local seed="${root}/config/spar-seed.json"

  if ! command -v jq >/dev/null 2>&1; then
    echo "[bridge-spar] jq is required" >&2
    return 1
  fi

  export LOCALSTACK_ROOT="$root"
  export LOCALSTACK_BASE_JSON="$base"
  export LOCALSTACK_SEED_JSON="$seed"

  jq_val() { jq -r "$1" "$base"; }

  local invalid
  invalid="$(jq -r '
    [.services.required, .services.optional] | add | to_entries[]
    | select(.value != true and .value != false and .value != "docker" and .value != "local")
    | "\(.key)=\(.value | tostring)"
  ' "$base")"
  if [ -n "$invalid" ]; then
    echo "[bridge-spar] invalid service mode (use \"docker\", \"local\", or false):" >&2
    printf '%s\n' "$invalid" >&2
    return 1
  fi

  export COMPOSE_PROJECT_NAME="$(jq_val '.projectName')"
  export POSTGRES_IMAGE="$(jq_val '.images.postgres')"
  export REDIS_IMAGE="$(jq_val '.images.redis')"
  export DOCKER_IMAGE_BRIDGE_PARTNER_API="$(jq_val '.images.bridgePartnerApi')"
  export DOCKER_IMAGE_BRIDGE_CELERY="$(jq_val '.images.bridgeCelery')"
  export DOCKER_IMAGE_EXAMPLE_BANK="$(jq_val '.images.exampleBank')"
  export DOCKER_IMAGE_SPAR_MAPPER_API="$(jq_val '.images.sparMapperApi')"
  export DOCKER_IMAGE_SPAR_BENE_API="$(jq_val '.images.sparBeneApi')"

  export POSTGRES_HOST_PORT="$(jq_val '.ports.postgres')"
  export PORT_REDIS="$(jq_val '.ports.redis')"
  export PORT_BRIDGE_API="$(jq_val '.ports.bridgeApi')"
  export PORT_EXAMPLE_BANK="$(jq_val '.ports.exampleBank')"
  export PORT_SPAR_MAPPER="$(jq_val '.ports.sparMapper')"
  export PORT_SPAR_BENE="$(jq_val '.ports.sparBene')"

  export POSTGRES_PASSWORD="$(jq_val '.secrets.postgresPassword')"
  export BRIDGE_DB_PASSWORD="$(jq_val '.secrets.bridgeDbPassword')"
  export SPAR_DB_PASSWORD="$(jq_val '.secrets.sparDbPassword')"

  export DB_USER_BRIDGE="$(jq_val '.database.bridgeUser')"
  export DB_NAME_BRIDGE="$(jq_val '.database.bridgeName')"
  export DB_NAME_EXAMPLE_BANK="$(jq_val '.database.exampleBankName')"
  export DB_USER_SPAR="$(jq_val '.database.sparUser')"
  export DB_NAME_SPAR="$(jq_val '.database.sparName')"

  export BRIDGE_REDIS_DB="$(jq_val '.redisDb.bridge')"
  export EXAMPLE_BANK_REDIS_DB="$(jq_val '.redisDb.exampleBank')"
  export BRIDGE_REDIS_URL="redis://redis:6379/${BRIDGE_REDIS_DB}"
  export EXAMPLE_BANK_REDIS_URL="redis://redis:6379/${EXAMPLE_BANK_REDIS_DB}"

  export BRIDGE_QUEUE="$(jq_val '.queues.bridge')"
  export EXAMPLE_BANK_QUEUE="$(jq_val '.queues.exampleBank')"

  export EXAMPLE_BANK_CODE="$(jq_val '.exampleBank.bankCode')"
  export EXAMPLE_BANK_TREASURY_ACCOUNT_NUMBER="$(jq_val '.exampleBank.treasuryAccountNumber')"
  export EXAMPLE_BANK_TREASURY_ACCOUNT_CURRENCY="$(jq_val '.exampleBank.treasuryAccountCurrency')"
  export EXAMPLE_BANK_TREASURY_AVAILABLE_BALANCE="$(jq_val '.exampleBank.treasuryAvailableBalance')"
  export EXAMPLE_BANK_TREASURY_ACCOUNT_HOLDER_NAME="$(jq_val '.exampleBank.treasuryAccountHolderName')"
  export EXAMPLE_BANK_PROGRAM_ACCOUNT_TYPE="$(jq_val '.exampleBank.programAccountType')"
  export EXAMPLE_BANK_PROGRAM_ACCOUNT_BRANCH_CODE="$(jq_val '.exampleBank.programAccountBranchCode')"
  export SPONSOR_BANK_CONFIGURATIONS="$(jq -c '{
    default: {
      sponsor_bank_code: .exampleBank.bankCode,
      program_account_number: .exampleBank.treasuryAccountNumber,
      program_account_type: .exampleBank.programAccountType,
      program_account_branch_code: .exampleBank.programAccountBranchCode
    }
  }' "$base")"

  if [ -f "$seed" ]; then
    export SPAR_SEED_FARMER_LINKS="$(jq -r '.farmerLinks.enabled' "$seed")"
    export SPAR_SEED_LIMIT="$(jq -r '.farmerLinks.limit' "$seed")"
    export SPAR_SEED_STRATEGY_ID="$(jq -r '.farmerLinks.strategyId' "$seed")"
    export SPAR_SEED_REGISTER_TABLE="$(jq -r '.farmerLinks.registerTable' "$seed")"
    export REGISTRY_DB_HOST="$(jq -r '.registry.host' "$seed")"
    export REGISTRY_DB_PORT="$(jq -r '.registry.port' "$seed")"
    export REGISTRY_DB_USER="$(jq -r '.registry.user' "$seed")"
    export REGISTRY_DB_PASSWORD="$(jq -r '.registry.password' "$seed")"
    export REGISTRY_DB_NAME="$(jq -r '.registry.name' "$seed")"
  fi

  local profiles
  profiles="$(jq -r '
    [.services.required, .services.optional] | add
    | to_entries[]
    | select(.value == true or .value == "docker")
    | .key
  ' "$base" | paste -sd, -)"
  export COMPOSE_PROFILES="$profiles"
}
