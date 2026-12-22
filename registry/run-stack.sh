#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"

usage() {
  cat <<EOF
usage: $(basename "$0") {up|down|reset|status|logs|seed|run|check-images|urls|help} [reference|farmer|nsr]

Config (edit these):
  config/base-docker.json        images, ports, secrets, per-service docker|local|false
  config/extension-docker.json   extension profile (active + profiles)
  config/iam-seed.json           IAM RBAC
  config/master-data-seed.json   Master Data country pack (geo, code lists, samples)
  config/keycloak-seed.json      Keycloak realm

  services.optional.<name> = "docker" | "local" | false
  "local" skips the container and writes .local/<name>.env for a process on the host.
  ./run-stack.sh run db-seed          one-shot seed image on the host network
  ./run-stack.sh run master-data-seed

  echo '127.0.0.1 keycloak' | sudo tee -a /etc/hosts
EOF
}

# Services whose container should be waited on (mode docker only).
docker_services() {
  local s mode
  for s in "$@"; do
    mode="$(service_mode "$s")"
    if [ "$mode" = "docker" ]; then
      printf '%s\n' "$s"
    fi
  done
}

# COMPOSE_PROFILES (enabled services from config/base-docker.json → services)
# is exported by load_compose_env.
compose() {
  docker compose -f "${ROOT}/docker/compose.yaml" "$@"
}

check_images() {
  local ext="${LOCALSTACK_EXTENSION:-}"
  local missing_list="" label ref svc

  consider() {
    local label=$1 svc=$2 ref=$3
    if [ "$(service_mode "$svc")" != "docker" ]; then
      return 0
    fi
    ensure_image "$label" "$ref" || true
  }

  append_missing() {
    missing_list="${missing_list}  - ${1}: ${2}"$'\n'
  }

  ensure_image() {
    label=$1 ref=$2
    if [ -z "$ref" ] || [ "$ref" = null ]; then
      append_missing "$label" '(not resolved)'
      return 1
    fi
    if docker image inspect "$ref" >/dev/null 2>&1; then
      return 0
    fi
    echo "[check-images] pulling ${label}: ${ref}" >&2
    if ! docker pull "$ref" >&2; then
      append_missing "$label" "$ref"
      return 1
    fi
    if docker image inspect "$ref" >/dev/null 2>&1; then
      return 0
    fi
    append_missing "$label" "$ref"
    return 1
  }

  consider staff-api staff-api "${DOCKER_IMAGE_STAFF_API}"
  consider partner-api partner-api "${DOCKER_IMAGE_PARTNER_API}"
  if [ "$(service_mode celery-worker)" = "docker" ] || [ "$(service_mode celery-beat)" = "docker" ]; then
    ensure_image celery "${DOCKER_IMAGE_CELERY}" || true
  fi
  consider db-seed db-seed "${DOCKER_IMAGE_DB_SEED}"
  consider master-data-seed master-data-seed "${DOCKER_IMAGE_MASTER_DATA_DB_SEED}"
  consider staff-ui staff-ui "${DOCKER_IMAGE_STAFF_UI}"
  consider iam-ui iam-ui "${DOCKER_IMAGE_IAM_STAFF_UI}"
  consider master-data-ui master-data-ui "${DOCKER_IMAGE_MASTER_DATA_UI}"
  consider awe-ui awe-ui "${DOCKER_IMAGE_AWE_UI}"

  if [ -z "$missing_list" ]; then
    echo "[check-images] extension=${ext} — all registry images present"
    return 0
  fi
  local count
  count=$(printf '%s' "$missing_list" | grep -c '^' || true)
  echo "[check-images] still missing ${count} image(s) for extension '${ext}':" >&2
  printf '%s' "$missing_list" >&2
  echo >&2
  echo "Pull failed or image not on the registry — build locally and tag to match config/extension-docker.json." >&2
  return 1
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

print_stack_urls() {
  local kc_base="${KEYCLOAK_LOCAL_BASE:-http://localhost:8080}"
  local seed="${LOCALSTACK_ROOT}/config/keycloak-seed.json"
  local ext="${LOCALSTACK_EXTENSION:-?}"
  local user password

  printf '\n'
  printf '╭──────────────────────────────────────────────────────────────────────────╮\n'
  printf '│                         OpenG2P LOCAL STACK                             │\n'
  printf '│                   Extension: %-6s  |  READY ✓                         │\n' "$ext"
  printf '╰──────────────────────────────────────────────────────────────────────────╯\n'

  print_section "INFRASTRUCTURE"
  printf '  SERVICE       PORT       URL / ENDPOINT\n'
  printf '  postgres      %-10s localhost:%s\n' "${POSTGRES_HOST_PORT}" "${POSTGRES_HOST_PORT}"
  printf '  redis         %-10s localhost:%s\n' "${PORT_REDIS}" "${PORT_REDIS}"
  printf '  keycloak      %-10s %s/admin\n' "${KEYCLOAK_HOST_PORT}" "$kc_base"
  if [ "${MINIO_BUNDLED:-false}" = "true" ]; then
    printf '  minio         %-10s http://localhost:%s\n' "${PORT_MINIO_CONSOLE}" "${PORT_MINIO_CONSOLE}"
  else
    printf '  minio         %-10s %s\n' "-" "${MINIO_ENDPOINT:-see base-docker.json}"
  fi

  print_section "IAM & ACCESS MANAGEMENT"
  printf '  SERVICE                  PORT       URL / API DOCS\n'
  printf '  iam-staff-portal-api     %-10s http://localhost:%s/docs\n' "${PORT_IAM}" "${PORT_IAM}"
  if service_on iam-ui; then
    printf '  iam-ui                   %-10s http://localhost:%s\n' "${PORT_IAM_UI}" "${PORT_IAM_UI}"
  fi
  printf '  staff-edge               %-10s http://localhost:%s\n' "${PORT_EDGE}" "${PORT_EDGE}"

  if service_on master-data-api || service_on master-data-ui; then
    print_section "MASTER DATA MANAGEMENT"
    printf '  SERVICE                  PORT       URL / API DOCS\n'
    if service_on master-data-api; then
      printf '  master-data-api          %-10s %s/docs\n' "${PORT_MASTER_DATA}" "${MDS_API_URL_LOCAL}"
    fi
    if service_on master-data-ui; then
      printf '  master-data-ui           %-10s http://localhost:%s\n' "${PORT_MASTER_DATA_UI}" "${PORT_MASTER_DATA_UI}"
    fi
  fi

  if service_on awe || service_on awe-ui; then
    print_section "APPROVAL WORKFLOW ENGINE (AWE)"
    printf '  SERVICE                  PORT       URL / API DOCS\n'
    if service_on awe; then
      printf '  awe                      %-10s http://localhost:%s/v1/awe/docs\n' "${PORT_AWE}" "${PORT_AWE}"
    fi
    if service_on awe-ui; then
      printf '  awe-ui                   %-10s http://localhost:%s\n' "${PORT_AWE_UI}" "${PORT_AWE_UI}"
    fi
  fi

  if service_on staff-api || service_on staff-ui || service_on partner-api; then
    print_section "STAFF & PARTNER MANAGEMENT"
    printf '  SERVICE                  PORT       URL / API DOCS\n'
    if service_on staff-api; then
      printf '  staff-api                %-10s http://localhost:%s/docs\n' "${PORT_STAFF_API}" "${PORT_STAFF_API}"
    fi
    if service_on staff-ui; then
      printf '  staff-ui                 %-10s %s\n' "${PORT_STAFF_UI}" "${STAFF_UI_APP_URL}"
    fi
    if service_on partner-api; then
      printf '  partner-api              %-10s http://localhost:%s/docs\n' "${PORT_PARTNER_API}" "${PORT_PARTNER_API}"
    fi
  fi

  if service_on pm-staff-api || service_on pm-partner-api || service_on consent-manager-api || service_on consent-manager-partner-api || service_on id-generator; then
    print_section "PROGRAM MANAGEMENT & CONSENT"
    printf '  SERVICE                  PORT       URL / API DOCS\n'
    if service_on pm-staff-api; then
      printf '  pm-staff-api             %-10s http://localhost:%s/docs\n' "${PORT_PM_STAFF}" "${PORT_PM_STAFF}"
    fi
    if service_on pm-partner-api; then
      printf '  pm-partner-api           %-10s http://localhost:%s/docs\n' "${PORT_PM_PARTNER}" "${PORT_PM_PARTNER}"
    fi
    if service_on consent-manager-api; then
      printf '  consent-manager-api      %-10s http://localhost:%s/docs\n' "${PORT_CONSENT_STAFF}" "${PORT_CONSENT_STAFF}"
    fi
    if service_on consent-manager-partner-api; then
      printf '  consent-manager-partner  %-10s http://localhost:%s/docs\n' "${PORT_CONSENT_PARTNER}" "${PORT_CONSENT_PARTNER}"
    fi
    if service_on id-generator; then
      printf '  id-generator             %-10s http://localhost:%s/docs\n' "${PORT_ID_GENERATOR}" "${PORT_ID_GENERATOR}"
    fi
  fi

  print_section "BACKGROUND WORKERS & SEED SERVICES"
  printf '  SERVICE                  TYPE\n'
  if service_on iam-seed; then
    printf '  iam-seed                 SEED\n'
  fi
  if service_on master-data-seed; then
    printf '  master-data-seed         SEED\n'
  fi
  if service_on db-seed; then
    printf '  db-seed                  SEED\n'
  fi
  if service_on celery-worker; then
    printf '  celery-worker            WORKER\n'
  fi
  if service_on celery-beat; then
    printf '  celery-beat              SCHEDULER\n'
  fi

  print_section "DEFAULT CREDENTIALS"
  printf '  SERVICE                  USER                         PASSWORD\n'
  printf '  postgres                 %-28s %s\n' "postgres" "${POSTGRES_PASSWORD}"
  printf '  keycloak                 %-28s %s\n' "${KEYCLOAK_ADMIN}" "${KEYCLOAK_ADMIN_PASSWORD}"
  if [ "${MINIO_BUNDLED:-false}" = "true" ]; then
    printf '  minio                    %-28s %s\n' "${MINIO_ROOT_USER}" "${MINIO_ROOT_PASSWORD}"
  fi
  if service_on iam-ui; then
    while IFS=$'\t' read -r user password; do
      [ -n "$user" ] || continue
      printf '  iam-ui                   %-28s %s\n' "$user" "$password"
    done < <(jq -r '.users[] | select(.credentials and (.clientRoles["iam-staff-ui"] // [] | index("IAM_ADMIN"))) | [.username, .credentials[0].value] | @tsv' "$seed")
  fi
  if service_on master-data-ui; then
    while IFS=$'\t' read -r user password; do
      [ -n "$user" ] || continue
      printf '  master-data-ui           %-28s %s\n' "$user" "$password"
    done < <(jq -r '.users[] | select(.credentials) | [.username, .credentials[0].value] | @tsv' "$seed")
  fi
  if service_on awe-ui; then
    while IFS=$'\t' read -r user password; do
      [ -n "$user" ] || continue
      printf '  awe-ui                   %-28s %s\n' "$user" "$password"
    done < <(jq -r '.users[] | select(.credentials and (.clientRoles["awe-admin-portal"] // [] | index("AWE_ADMIN"))) | [.username, .credentials[0].value] | @tsv' "$seed")
  fi
  if service_on staff-ui; then
    while IFS=$'\t' read -r user password; do
      [ -n "$user" ] || continue
      printf '  staff-ui                 %-28s %s\n' "$user" "$password"
    done < <(jq -r '.users[] | select(.credentials) | [.username, .credentials[0].value] | @tsv' "$seed")
  fi

  print_section "HOSTS"
  printf '  127.0.0.1  keycloak\n'

  print_section "COMMANDS"
  printf '  ./run-stack.sh status       Check service status\n'
  printf '  ./run-stack.sh logs [svc]   View service logs\n'
  printf '  ./run-stack.sh urls         Display service URLs\n'
  printf '  ./run-stack.sh run <seed>   Run a seed service\n'
  printf '  ./run-stack.sh down         Stop local stack\n'

  printf '\n'
  printf '╰──────────────────────────────────────────────────────────────────────────╯\n'
  printf '\n'
}

cmd="${1:-help}"
shift || true

EXT=""
if [ $# -gt 0 ] && [[ "${1:-}" =~ ^(reference|farmer|nsr)$ ]]; then
  EXT="$1"
  shift || true
fi

case "$cmd" in
  up|down|reset|status|logs|seed|run|check-images) load_compose_env "$EXT" || exit 1 ;;
esac

run_local_seed() {
  local svc="$1" image="$2" mode envfile
  mode="$(service_mode "$svc")"
  envfile="${ROOT}/.local/${svc}.env"
  if [ "$mode" = "docker" ]; then
    echo "[run-stack] ${svc} is docker — ./run-stack.sh seed starts it in compose" >&2
    exit 1
  fi
  if [ "$mode" != "local" ]; then
    echo "[run-stack] ${svc} is off. Set services.optional.${svc} to \"local\" or \"docker\"." >&2
    exit 1
  fi
  if [ ! -f "$envfile" ]; then
    echo "[run-stack] missing ${envfile}" >&2
    exit 1
  fi
  if ! docker image inspect "$image" >/dev/null 2>&1; then
    echo "[run-stack] pulling ${image}" >&2
    docker pull "$image"
  fi
  case "$svc" in
    db-seed)
      docker run --rm --network host --env-file "$envfile" "$image"
      ;;
    master-data-seed)
      docker run --rm --network host --env-file "$envfile" "$image" sh -ec '
        i=0
        until [ "$(psql -tAc "SELECT coalesce((SELECT int_value FROM g2p_catalogue_state WHERE key = '"'"'schema_version'"'"'), 0) >= 5" 2>/dev/null)" = "t" ]; do
          i=$((i+1))
          [ "$i" -gt 100 ] && { echo "catalogue schema not ready"; exit 1; }
          echo "waiting for master-data catalogue migration..."
          sleep 3
        done
        exec python /seed/load_geo_pack.py --pack "${MDS_SEED_PACK_ROOT}/${MDS_SEED_COUNTRY_PACK}"
      '
      ;;
    *)
      echo "[run-stack] ${svc} is not a one-shot image. Start it with ${envfile}" >&2
      exit 1
      ;;
  esac
}

case "$cmd" in
  check-images)
    check_images
    ;;
  urls)
    load_compose_env "$EXT" || exit 1
    print_stack_urls
    ;;
  up)
    if ! check_images; then
      echo "[run-stack] pull or build missing images (see check-images output)" >&2
      exit 1
    fi
    pull_svcs=()
    while IFS= read -r s; do
      [ -n "$s" ] && pull_svcs+=("$s")
    done < <(docker_services staff-api partner-api celery-worker db-seed staff-ui)
    if [ "${#pull_svcs[@]}" -gt 0 ]; then
      compose pull "${pull_svcs[@]}" 2>/dev/null || true
    fi
    compose up -d "$@"
    wait_svcs=()
    while IFS= read -r s; do
      [ -n "$s" ] && wait_svcs+=("$s")
    done < <(docker_services iam-seed master-data-seed db-seed)
    if [ "${#wait_svcs[@]}" -gt 0 ]; then
      compose wait "${wait_svcs[@]}"
    fi
    print_stack_urls
    ;;
  # '*' = every profile, so services since switched off are stopped too.
  down)
    if [ -n "${LOCAL_SERVICES:-}" ]; then
      echo "[run-stack] compose is stopping. Host processes keep running: ${LOCAL_SERVICES}" >&2
    fi
    COMPOSE_PROFILES='*' compose down --remove-orphans "$@"
    ;;
  reset)
    if [ "${MINIO_BUNDLED:-false}" = "true" ]; then
      echo "[run-stack] reset removes Docker volumes (including bundled MinIO data)." >&2
    fi
    COMPOSE_PROFILES='*' compose down -v --remove-orphans "$@"
    ;;
  status) compose ps "$@" ;;
  logs)
    [ $# -eq 0 ] && compose logs -f --tail=100 || compose logs -f --tail=100 "$@"
    ;;
  seed)
    seed_svcs=()
    while IFS= read -r s; do
      [ -n "$s" ] && seed_svcs+=("$s")
    done < <(docker_services iam-seed master-data-seed db-seed)
    if [ "${#seed_svcs[@]}" -gt 0 ]; then
      compose up -d --force-recreate --no-deps "${seed_svcs[@]}"
      compose wait "${seed_svcs[@]}"
    fi
    for s in master-data-seed db-seed; do
      if [ "$(service_mode "$s")" = "local" ]; then
        echo "[run-stack] ${s} is local — ./run-stack.sh run ${s}" >&2
      fi
    done
    ;;
  run)
    svc="${1:-}"
    if [ -z "$svc" ]; then
      echo "usage: $(basename "$0") run <service>" >&2
      exit 1
    fi
    case "$svc" in
      db-seed) run_local_seed db-seed "$DOCKER_IMAGE_DB_SEED" ;;
      master-data-seed) run_local_seed master-data-seed "$DOCKER_IMAGE_MASTER_DATA_DB_SEED" ;;
      *)
        mode="$(service_mode "$svc")"
        if [ "$mode" = "local" ]; then
          echo "[run-stack] start ${svc} on the host with ${ROOT}/.local/${svc}.env" >&2
          echo "[run-stack] where a checkout exists, that env is also written to its .env" >&2
          exit 0
        fi
        echo "[run-stack] ${svc} is ${mode}. One-shot images: db-seed, master-data-seed." >&2
        exit 1
        ;;
    esac
    ;;
  help|-h|--help) usage ;;
  *) echo "unknown: $cmd" >&2; usage >&2; exit 1 ;;
esac