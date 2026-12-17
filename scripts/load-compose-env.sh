# shellcheck shell=bash
# Shared JSON → export loader for run-stack.sh and check-images.sh.

load_compose_env() {
  local ext_override="${1:-}"
  local root
  root=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
  local base="${root}/config/base-docker.json"
  local ext="${root}/config/extension-docker.json"

  if ! command -v jq >/dev/null 2>&1; then
    echo "[localstack] jq is required" >&2
    return 1
  fi

  local active="${ext_override:-${LOCALSTACK_EXTENSION:-$(jq -r '.active' "$ext")}}"
  if ! jq -e --arg a "$active" '.profiles[$a]' "$ext" >/dev/null; then
    echo "[localstack] unknown extension: ${active}" >&2
    return 1
  fi

  jq_val() { jq -r "$1" "$base"; }
  jq_ext() { jq -r --arg a "$active" "$1" "$ext"; }

  export COMPOSE_PROJECT_NAME="$(jq_val '.projectName')"
  export POSTGRES_IMAGE="$(jq_val '.images.postgres')"
  export REDIS_IMAGE="$(jq_val '.images.redis')"
  export MINIO_IMAGE="$(jq_val '.images.minio')"
  if [ "$(jq_val '.minioBundled // true')" = true ]; then
    export MINIO_BUNDLED=true
    export MINIO_ENDPOINT="minio:9000"
  else
    export MINIO_BUNDLED=false
    export MINIO_ENDPOINT="$(jq_val '.minioEndpoint // "host.docker.internal:9000"')"
  fi
  # Per-service on/off flags (config/base-docker.json → services.required|optional).
  # Every compose service carries a profile named after itself; only the enabled
  # ones are activated. A disabled 'required' service is honoured but warned about.
  local profiles
  profiles="$(jq -r '[.services.required, .services.optional] | add | to_entries[] | select(.value == true) | .key' "$base" | paste -sd, -)"
  local off_required
  off_required="$(jq -r '.services.required | to_entries[] | select(.value != true) | .key' "$base" | paste -sd, -)"
  if [ -n "$off_required" ]; then
    echo "[localstack] WARNING: required services disabled (Staff UI will not work): ${off_required}" >&2
  fi
  if [ "$(jq_val '.minioBundled // true')" = true ]; then
    profiles="${profiles},bundled-minio"
  fi
  export COMPOSE_PROFILES="$profiles"
  export KEYCLOAK_IMAGE="$(jq_val '.images.keycloak')"
  export DOCKER_IMAGE_IAM_STAFF_API="$(jq_val '.images.iamStaffApi')"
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
  export KEYCLOAK_HOST_PORT="$(jq_val '.ports.keycloak')"
  export PORT_IAM="$(jq_val '.ports.iam')"
  export PORT_STAFF_API="$(jq_val '.ports.staffApi')"
  export PORT_PARTNER_API="$(jq_val '.ports.partnerApi')"
  export PORT_PM_PARTNER="$(jq_val '.ports.pmPartner')"
  export PORT_PM_STAFF="$(jq_val '.ports.pmStaff')"
  export PORT_CONSENT_STAFF="$(jq_val '.ports.consentStaff')"
  export PORT_CONSENT_PARTNER="$(jq_val '.ports.consentPartner')"
  export PORT_STAFF_UI="$(jq_val '.ports.staffUi')"
  export POSTGRES_PASSWORD="$(jq_val '.secrets.postgresPassword')"
  export MINIO_ROOT_USER="$(jq_val '.secrets.minioUser')"
  export MINIO_ROOT_PASSWORD="$(jq_val '.secrets.minioPassword')"
  export KEYCLOAK_ADMIN="$(jq_val '.secrets.keycloakAdmin')"
  export KEYCLOAK_ADMIN_PASSWORD="$(jq_val '.secrets.keycloakAdminPassword')"
  export KEYCLOAK_INTERNAL_BASE="$(jq_val '.urls.keycloakInternal')"
  export KEYCLOAK_LOCAL_BASE="$(jq_val '.urls.keycloakLocal')"
  export KEYCLOAK_LOGOUT_URL="${KEYCLOAK_LOCAL_BASE}/realms/$(jq_val '.urls.keycloakRealm')/protocol/openid-connect/logout"
  export KEYCLOAK_REALM="$(jq_val '.urls.keycloakRealm')"
  export KEYCLOAK_HOSTNAME_URL="$(jq_val '.urls.keycloakInternal')"
  export MDS_API_URL="$(jq_val '.urls.masterDataApiInternal')"
  export MDS_API_URL_LOCAL="$(jq_val '.urls.masterDataApiLocal')"
  export MDS_TOKEN_URL="$(jq_val '.urls.keycloakTokenInternal')"
  export MDS_TOKEN_URL_LOCAL="$(jq_val '.urls.keycloakTokenLocal')"
  export PORT_MASTER_DATA="$(jq_val '.ports.masterData')"
  export OIDC_CLIENT_ID="$(jq_val '.secrets.oidcClientId')"
  export OIDC_CLIENT_SECRET="$(jq_val '.secrets.oidcClientSecret')"
  export IAM_OAUTH_CALLBACK_URL="$(jq_val '.urls.iamOAuthCallback')"
  export STAFF_APPLICATION_MNEMONIC="$(jq_val '.staffPortal.applicationMnemonic')"
  export LOGIN_PROVIDER_ID="$(jq_val '.staffPortal.loginProviderId')"
  export STAFF_UI_APP_URL="$(jq_val '.urls.staffUiApp')"
  export STAFF_UI_COOKIE_DOMAIN="$(jq_val '.urls.staffUiCookieDomain')"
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
  if jq_ext '.profiles[$a].dbSeedLoadSampleData' | grep -q true; then
    export EXT_DB_SEED_LOAD_SAMPLE_DATA=true
  else
    export EXT_DB_SEED_LOAD_SAMPLE_DATA=false
  fi
  # Approval policies in AWE (awe_meta_data); independent of the sample registry data.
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
}