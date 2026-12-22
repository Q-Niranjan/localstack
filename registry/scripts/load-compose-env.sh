# shellcheck shell=bash
# Shared JSON → export loader for run-stack.sh.
#
# Optional services (config/base-docker.json → services.optional) take
# "docker", "local", or false. "local" means the process runs on the host;
# containers reach it at host.docker.internal:<published port>, and the host
# process reaches Docker services at localhost:<published port>.

# service_mode <compose-service> → docker | local | off
service_mode() {
  local name="$1"
  local base="${LOCALSTACK_BASE_JSON:?}"
  local raw
  # `//` treats false as empty, so test key presence instead.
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

# peer_url <docker|host> <compose-service> <container-port> <host-port>
# docker audience: service DNS when that service is a container, otherwise host.docker.internal.
# host audience: always localhost on the published port (container or host process).
peer_url() {
  local audience="$1" svc="$2" cport="$3" hport="$4" mode
  mode="$(service_mode "$svc")"
  if [ "$audience" = "host" ]; then
    printf 'http://localhost:%s' "$hport"
    return
  fi
  if [ "$mode" = "docker" ]; then
    printf 'http://%s:%s' "$svc" "$cport"
  else
    printf 'http://host.docker.internal:%s' "$hport"
  fi
}

load_compose_env() {
  local ext_override="${1:-}"
  local root
  root=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
  local base="${LOCALSTACK_BASE_JSON_OVERRIDE:-${root}/config/base-docker.json}"
  local ext="${root}/config/extension-docker.json"

  if ! command -v jq >/dev/null 2>&1; then
    echo "[localstack] jq is required" >&2
    return 1
  fi

  export LOCALSTACK_ROOT="$root"
  export LOCALSTACK_BASE_JSON="$base"

  local active="${ext_override:-${LOCALSTACK_EXTENSION:-$(jq -r '.active' "$ext")}}"
  if ! jq -e --arg a "$active" '.profiles[$a]' "$ext" >/dev/null; then
    echo "[localstack] unknown extension: ${active}" >&2
    return 1
  fi

  jq_val() { jq -r "$1" "$base"; }
  jq_ext() { jq -r --arg a "$active" "$1" "$ext"; }

  local invalid
  invalid="$(jq -r '
    [.services.required, .services.optional] | add | to_entries[]
    | select(.value != true and .value != false and .value != "docker" and .value != "local")
    | "\(.key)=\(.value | tostring)"
  ' "$base")"
  if [ -n "$invalid" ]; then
    echo "[localstack] invalid service mode (use \"docker\", \"local\", or false):" >&2
    printf '%s\n' "$invalid" >&2
    return 1
  fi

  export COMPOSE_PROJECT_NAME="$(jq_val '.projectName')"
  export POSTGRES_IMAGE="$(jq_val '.images.postgres')"
  export REDIS_IMAGE="$(jq_val '.images.redis')"
  export MINIO_IMAGE="$(jq_val '.images.minio')"
  # jq `//` treats false as empty, so test the boolean itself.
  if [ "$(jq_val '.minioBundled')" = "false" ]; then
    export MINIO_BUNDLED=false
    export MINIO_ENDPOINT="$(jq_val '.minioEndpoint // "host.docker.internal:9000"')"
  else
    export MINIO_BUNDLED=true
    export MINIO_ENDPOINT="minio:9000"
  fi
  export MINIO_ENDPOINT_FROM_DOCKER="$MINIO_ENDPOINT"
  # Host-local processes: bundled MinIO is published on ports.minio; external host MinIO uses minioEndpoint.
  export MINIO_ENDPOINT_FROM_HOST="${MINIO_ENDPOINT//host.docker.internal/localhost}"

  # Compose profiles = services whose mode is docker. "local" and false are omitted
  # so their containers are not started. required:false on depends_on lets the
  # rest of the stack come up and call host.docker.internal instead.
  local profiles off_required
  profiles="$(jq -r '
    [.services.required, .services.optional] | add
    | to_entries[]
    | select(.value == true or .value == "docker")
    | .key
  ' "$base" | paste -sd, -)"
  off_required="$(jq -r '
    .services.required | to_entries[]
    | select(.value != true and .value != "docker")
    | .key
  ' "$base" | paste -sd, -)"
  if [ -n "$off_required" ]; then
    echo "[localstack] WARNING: required services must run in Docker: ${off_required}" >&2
  fi
  if [ "$MINIO_BUNDLED" = true ]; then
    profiles="${profiles},bundled-minio"
  fi
  export COMPOSE_PROFILES="$profiles"
  export LOCAL_SERVICES="$(jq -r '
    [.services.required, .services.optional] | add
    | to_entries[]
    | select(.value == "local")
    | .key
  ' "$base" | paste -sd' ' -)"

  local awe_mode awe_ui_mode
  awe_mode="$(service_mode awe)"
  awe_ui_mode="$(service_mode awe-ui)"
  if { [ "$awe_mode" = "local" ] && [ "$awe_ui_mode" = "docker" ]; } \
    || { [ "$awe_mode" = "docker" ] && [ "$awe_ui_mode" = "local" ]; }; then
    echo "[localstack] WARNING: the AWE admin UI proxies to the awe container name. Run awe and awe-ui both \"docker\" or both \"local\"." >&2
  fi

  export KEYCLOAK_IMAGE="$(jq_val '.images.keycloak')"
  export DOCKER_IMAGE_IAM_STAFF_API="$(jq_val '.images.iamStaffApi')"
  export DOCKER_IMAGE_IAM_STAFF_UI="$(jq_val '.images.iamStaffUi')"
  export DOCKER_IMAGE_MASTER_DATA_API="$(jq_val '.images.masterDataApi')"
  export DOCKER_IMAGE_MASTER_DATA_DB_SEED="$(jq_val '.images.masterDataDbSeed')"
  local mds_seed="${root}/config/master-data-seed.json"
  export MDS_SEED_PACK_ROOT="$(jq -r '.packRoot // "/openg2p-data/packs"' "$mds_seed")"
  export MDS_SEED_COUNTRY_PACK="$(jq -r '.countryPack // "XKM"' "$mds_seed")"
  export MDS_SEED_LOAD="$(jq -r '.load // "geo,codelists,samples"' "$mds_seed")"
  export MDS_SEED_DOMAINS="$(jq -r '.domains // ""' "$mds_seed")"
  export MDS_SEED_PUBLISH_INITIAL="$(jq -r '.publishInitial // true' "$mds_seed")"
  export MDS_SEED_AUTO_PUBLISH="$(jq -r '.autoPublish // false' "$mds_seed")"
  export DOCKER_IMAGE_MASTER_DATA_UI="$(jq_val '.images.masterDataUi')"
  export DOCKER_IMAGE_AWE_UI="$(jq_val '.images.aweUi')"
  export PORT_MASTER_DATA_UI="$(jq_val '.ports.masterDataUi')"
  export PORT_AWE_UI="$(jq_val '.ports.aweUi')"
  export PORT_IAM_UI="$(jq_val '.ports.iamUi')"
  export DOCKER_IMAGE_AWE="$(jq_val '.images.awe')"
  export DOCKER_IMAGE_PM_PARTNER_API="$(jq_val '.images.pmPartnerApi')"
  export DOCKER_IMAGE_PM_STAFF_API="$(jq_val '.images.pmStaffApi')"
  export DOCKER_IMAGE_CONSENT_MANAGER="$(jq_val '.images.consentManager')"
  export DOCKER_IMAGE_ID_GENERATOR="$(jq_val '.images.idGenerator')"
  export DOCKER_IMAGE_STAFF_API="$(jq_ext '.profiles[$a].images.staffApi')"
  export DOCKER_IMAGE_PARTNER_API="$(jq_ext '.profiles[$a].images.partnerApi')"
  export DOCKER_IMAGE_CELERY="$(jq_ext '.profiles[$a].images.celery')"
  export DOCKER_IMAGE_DB_SEED="$(jq_ext '.profiles[$a].images.dbSeed')"
  export DOCKER_IMAGE_STAFF_UI="$(jq_ext '.profiles[$a].images.staffUi')"
  export POSTGRES_HOST_PORT="$(jq_val '.ports.postgres')"
  export PORT_REDIS="$(jq_val '.ports.redis')"
  export KEYCLOAK_HOST_PORT="$(jq_val '.ports.keycloak')"
  export PORT_IAM="$(jq_val '.ports.iam')"
  export PORT_MASTER_DATA="$(jq_val '.ports.masterData')"
  export PORT_AWE="$(jq_val '.ports.awe')"
  export PORT_ID_GENERATOR="$(jq_val '.ports.idGenerator')"
  export PORT_STAFF_API="$(jq_val '.ports.staffApi')"
  export PORT_PARTNER_API="$(jq_val '.ports.partnerApi')"
  export PORT_PM_PARTNER="$(jq_val '.ports.pmPartner')"
  export PORT_PM_STAFF="$(jq_val '.ports.pmStaff')"
  export PORT_CONSENT_STAFF="$(jq_val '.ports.consentStaff')"
  export PORT_CONSENT_PARTNER="$(jq_val '.ports.consentPartner')"
  export PORT_STAFF_UI="$(jq_val '.ports.staffUi')"
  export PORT_EDGE="$(jq_val '.ports.edge // 3080')"
  export PORT_MINIO="$(jq_val '.ports.minio // 9000')"
  export PORT_MINIO_CONSOLE="$(jq_val '.ports.minioConsole // 9001')"
  if [ "$MINIO_BUNDLED" = true ]; then
    export MINIO_ENDPOINT_FROM_HOST="localhost:${PORT_MINIO}"
  fi
  export POSTGRES_PASSWORD="$(jq_val '.secrets.postgresPassword')"
  export MINIO_ROOT_USER="$(jq_val '.secrets.minioUser')"
  export MINIO_ROOT_PASSWORD="$(jq_val '.secrets.minioPassword')"
  export KEYCLOAK_ADMIN="$(jq_val '.secrets.keycloakAdmin')"
  export KEYCLOAK_ADMIN_PASSWORD="$(jq_val '.secrets.keycloakAdminPassword')"
  export KEYCLOAK_INTERNAL_BASE="$(jq_val '.urls.keycloakInternal')"
  export KEYCLOAK_LOCAL_BASE="$(jq_val '.urls.keycloakLocal')"
  export KEYCLOAK_REALM="$(jq_val '.urls.keycloakRealm')"
  export KEYCLOAK_LOGOUT_URL="${KEYCLOAK_LOCAL_BASE}/realms/${KEYCLOAK_REALM}/protocol/openid-connect/logout"
  export KEYCLOAK_HOSTNAME_URL="$(jq_val '.urls.keycloakInternal')"
  export OIDC_CLIENT_ID="$(jq_val '.secrets.oidcClientId')"
  export OIDC_CLIENT_SECRET="$(jq_val '.secrets.oidcClientSecret')"
  export IAM_OAUTH_CALLBACK_URL="$(jq_val '.urls.iamOAuthCallback')"
  export STAFF_APPLICATION_MNEMONIC="$(jq_val '.staffPortal.applicationMnemonic')"
  export LOGIN_PROVIDER_ID="$(jq_val '.staffPortal.loginProviderId')"
  export STAFF_UI_APP_URL="$(jq_val '.urls.staffUiApp')"
  export STAFF_UI_COOKIE_DOMAIN="$(jq_val '.urls.staffUiCookieDomain')"
  export IAM_UI_APP_URL="http://localhost:${PORT_IAM_UI}"

  export PG_HOST_FROM_DOCKER=postgres
  export PG_PORT_FROM_DOCKER=5432
  export PG_HOST_FROM_HOST=localhost
  export PG_PORT_FROM_HOST="$POSTGRES_HOST_PORT"
  export REDIS_URL_FROM_DOCKER="redis://redis:6379/0"
  export REDIS_URL_FROM_HOST="redis://localhost:${PORT_REDIS}/0"
  export IAM_URL_FROM_DOCKER="http://iam-staff-portal-api:8000"
  export IAM_URL_FROM_HOST="http://localhost:${PORT_IAM}"
  export KEYCLOAK_URL_FROM_DOCKER="http://keycloak:8080"
  export KEYCLOAK_URL_FROM_HOST="$KEYCLOAK_LOCAL_BASE"
  export KEYCLOAK_TOKEN_URL_FROM_DOCKER="${KEYCLOAK_URL_FROM_DOCKER}/realms/${KEYCLOAK_REALM}/protocol/openid-connect/token"
  export KEYCLOAK_TOKEN_URL_FROM_HOST="${KEYCLOAK_URL_FROM_HOST}/realms/${KEYCLOAK_REALM}/protocol/openid-connect/token"
  export KEYCLOAK_JWKS_URL_FROM_DOCKER="${KEYCLOAK_URL_FROM_DOCKER}/realms/${KEYCLOAK_REALM}/protocol/openid-connect/certs"
  export KEYCLOAK_JWKS_URL_FROM_HOST="${KEYCLOAK_URL_FROM_HOST}/realms/${KEYCLOAK_REALM}/protocol/openid-connect/certs"

  export STAFF_API_URL_FROM_DOCKER="$(peer_url docker staff-api 8000 "$PORT_STAFF_API")"
  export STAFF_API_URL_FROM_HOST="$(peer_url host staff-api 8000 "$PORT_STAFF_API")"
  export STAFF_API_INTERNAL_URL="$STAFF_API_URL_FROM_DOCKER"
  # Staff UI (container or host process) is on ports.staffUi. staff-edge nginx is
  # on ports.edge: it takes the IAM callback, and the cookie it sets is per host,
  # so it also applies to localhost:${PORT_STAFF_UI}.
  export STAFF_UI_URL_FROM_HOST="http://localhost:${PORT_STAFF_UI}"
  if [ "$(service_mode staff-ui)" = "docker" ]; then
    export STAFF_UI_URL_FROM_DOCKER="http://staff-ui:3000"
  else
    export STAFF_UI_URL_FROM_DOCKER="http://host.docker.internal:${PORT_STAFF_UI}"
  fi
  export STAFF_UI_INTERNAL_URL="$STAFF_UI_URL_FROM_DOCKER"
  export MDS_API_URL_FROM_DOCKER="$(peer_url docker master-data-api 8000 "$PORT_MASTER_DATA")"
  export MDS_API_URL_FROM_HOST="$(peer_url host master-data-api 8000 "$PORT_MASTER_DATA")"
  export MDS_API_URL="$MDS_API_URL_FROM_DOCKER"
  export MDS_API_URL_LOCAL="$MDS_API_URL_FROM_HOST"
  export MDS_TOKEN_URL="$KEYCLOAK_TOKEN_URL_FROM_DOCKER"
  export MDS_TOKEN_URL_LOCAL="$KEYCLOAK_TOKEN_URL_FROM_HOST"
  export AWE_URL_FROM_DOCKER="$(peer_url docker awe 8000 "$PORT_AWE")"
  export AWE_URL_FROM_HOST="$(peer_url host awe 8000 "$PORT_AWE")"
  export PARTNER_API_URL_FROM_DOCKER="$(peer_url docker partner-api 8000 "$PORT_PARTNER_API")"
  export PARTNER_API_URL_FROM_HOST="$(peer_url host partner-api 8000 "$PORT_PARTNER_API")"
  export PM_PARTNER_URL_FROM_DOCKER="$(peer_url docker pm-partner-api 8000 "$PORT_PM_PARTNER")"
  export PM_PARTNER_URL_FROM_HOST="$(peer_url host pm-partner-api 8000 "$PORT_PM_PARTNER")"
  export PM_STAFF_URL_FROM_DOCKER="$(peer_url docker pm-staff-api 8000 "$PORT_PM_STAFF")"
  export PM_STAFF_URL_FROM_HOST="$(peer_url host pm-staff-api 8000 "$PORT_PM_STAFF")"
  export CONSENT_STAFF_URL_FROM_DOCKER="$(peer_url docker consent-manager-api 8000 "$PORT_CONSENT_STAFF")"
  export CONSENT_STAFF_URL_FROM_HOST="$(peer_url host consent-manager-api 8000 "$PORT_CONSENT_STAFF")"
  export CONSENT_PARTNER_URL_FROM_DOCKER="$(peer_url docker consent-manager-partner-api 8000 "$PORT_CONSENT_PARTNER")"
  export CONSENT_PARTNER_URL_FROM_HOST="$(peer_url host consent-manager-partner-api 8000 "$PORT_CONSENT_PARTNER")"
  export ID_GENERATOR_URL_FROM_DOCKER="$(peer_url docker id-generator 8000 "$PORT_ID_GENERATOR")"
  export ID_GENERATOR_URL_FROM_HOST="$(peer_url host id-generator 8000 "$PORT_ID_GENERATOR")"

  # Callback is invoked by AWE, so the URL must be reachable from wherever AWE runs.
  if [ "$(service_mode awe)" = "local" ]; then
    export AWE_CALLBACK_URL="${STAFF_API_URL_FROM_HOST}/awe/webhooks/decision"
  else
    export AWE_CALLBACK_URL="${STAFF_API_URL_FROM_DOCKER}/awe/webhooks/decision"
  fi

  export DB_USER_REGISTRY="$(jq_val '.database.registryUser')"
  export DB_NAME_REGISTRY="$(jq_val '.database.registryName')"
  export DB_USER_MASTER_DATA="$(jq_val '.database.masterDataUser')"
  export DB_NAME_MASTER_DATA="$(jq_val '.database.masterDataName')"
  export DB_USER_IAM="$(jq_val '.database.iamUser')"
  export DB_NAME_IAM="$(jq_val '.database.iamName')"
  export DB_USER_AWE="$(jq_val '.database.aweUser')"
  export DB_NAME_AWE="$(jq_val '.database.aweName')"
  export DB_USER_KEYCLOAK="$(jq_val '.database.keycloakUser')"
  export DB_NAME_KEYCLOAK="$(jq_val '.database.keycloakName')"
  export DB_USER_PM="$(jq_val '.database.pmUser')"
  export DB_NAME_PM="$(jq_val '.database.pmName')"
  export DB_USER_CONSENT="$(jq_val '.database.consentUser')"
  export DB_NAME_CONSENT="$(jq_val '.database.consentName')"
  export DB_USER_IDGEN="$(jq_val '.database.idGenUser')"
  export DB_NAME_IDGEN="$(jq_val '.database.idGenName')"
  export LOCALSTACK_EXTENSION="$active"
  case "$active" in
    farmer) export REGISTRY_EXTENSION_MODULE=openg2p_registry_farmer_extension ;;
    reference) export REGISTRY_EXTENSION_MODULE=openg2p_registry_reference_extension ;;
    *) export REGISTRY_EXTENSION_MODULE=openg2p_registry_extensions ;;
  esac
  if jq_ext '.profiles[$a].dbSeedLoadSampleData' | grep -q true; then
    export EXT_DB_SEED_LOAD_SAMPLE_DATA=true
  else
    export EXT_DB_SEED_LOAD_SAMPLE_DATA=false
  fi
  if jq_ext '.profiles[$a].dbSeedLoadAwePolicies' | grep -q true; then
    export EXT_DB_SEED_LOAD_AWE_POLICIES=true
  else
    export EXT_DB_SEED_LOAD_AWE_POLICIES=false
  fi
  if jq_ext '.profiles[$a].dbSeedLoadImages' | grep -q true; then
    export EXT_DB_SEED_LOAD_IMAGES=true
  else
    export EXT_DB_SEED_LOAD_IMAGES=false
  fi

  export AWE_ADMIN_CLIENT_SECRET="$(jq_val '.secrets.aweAdminClientSecret')"
  export PM_ADMIN_CLIENT_SECRET="$(jq_val '.secrets.pmAdminClientSecret')"
  export AWE_CALLBACK_SECRET_ID="$(jq_val '.secrets.aweCallbackSecretId')"
  export AWE_CALLBACK_HMAC_SECRET="$(jq_val '.secrets.aweCallbackHmacSecret')"

  bash "${root}/scripts/write-local-env.sh"

  if [ -n "$LOCAL_SERVICES" ]; then
    echo "[localstack] host processes (not started by compose): ${LOCAL_SERVICES}" >&2
    echo "[localstack] env: ${root}/.local/<service>.env  —  seeds: ./run-stack.sh run <service>" >&2
  fi
}
