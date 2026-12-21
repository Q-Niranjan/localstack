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

print_field() {
  [ -n "${2:-}" ] || return 0
  printf '    %-12s %s\n' "$1" "$2"
}

print_service_block() {
  local name="$1" mode="$2"
  echo
  echo " ${name}"
  print_field "mode" "$mode"
}

print_stack_urls() {
  local kc_base="${KEYCLOAK_LOCAL_BASE:-http://localhost:8080}"
  local mode

  cat <<EOF

════════════════════════════════════════════════════════════════════════
 OpenG2P local stack ready  ·  extension: ${LOCALSTACK_EXTENSION:-?}
════════════════════════════════════════════════════════════════════════
EOF

  print_service_block postgres "$(service_mode postgres)"
  print_field "url" "localhost:${POSTGRES_HOST_PORT}"

  print_service_block redis "$(service_mode redis)"
  print_field "url" "localhost:${PORT_REDIS}"

  print_service_block keycloak "$(service_mode keycloak)"
  print_field "ui" "${kc_base}/admin"

  if [ "${MINIO_BUNDLED:-false}" = "true" ]; then
    print_service_block minio docker
    print_field "ui" "http://localhost:${PORT_MINIO_CONSOLE}"
    print_field "url" "http://localhost:${PORT_MINIO}"
  else
    print_service_block minio host
    print_field "url" "${MINIO_ENDPOINT:-see base-docker.json}"
  fi

  mode="$(service_mode iam-staff-portal-api)"
  print_service_block iam-staff-portal-api "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_IAM}"
    print_field "docs" "http://localhost:${PORT_IAM}/docs"
  fi

  mode="$(service_mode iam-ui)"
  print_service_block iam-ui "$mode"
  if [ "$mode" != "off" ]; then
    print_field "ui" "http://localhost:${PORT_IAM_UI}"
  fi

  print_service_block iam-seed "$(service_mode iam-seed)"

  mode="$(service_mode staff-edge)"
  print_service_block staff-edge "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_EDGE}"
  fi

  mode="$(service_mode master-data-api)"
  print_service_block master-data-api "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "${MDS_API_URL_LOCAL}"
    print_field "docs" "${MDS_API_URL_LOCAL}/docs"
  fi

  mode="$(service_mode master-data-ui)"
  print_service_block master-data-ui "$mode"
  if [ "$mode" != "off" ]; then
    print_field "ui" "http://localhost:${PORT_MASTER_DATA_UI}"
  fi

  print_service_block master-data-seed "$(service_mode master-data-seed)"

  mode="$(service_mode awe)"
  print_service_block awe "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_AWE}"
    print_field "docs" "http://localhost:${PORT_AWE}/v1/awe/docs"
  fi

  mode="$(service_mode awe-ui)"
  print_service_block awe-ui "$mode"
  if [ "$mode" != "off" ]; then
    print_field "ui" "http://localhost:${PORT_AWE_UI}"
  fi

  mode="$(service_mode staff-api)"
  print_service_block staff-api "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_STAFF_API}"
    print_field "docs" "http://localhost:${PORT_STAFF_API}/docs"
  fi

  mode="$(service_mode staff-ui)"
  print_service_block staff-ui "$mode"
  if [ "$mode" != "off" ]; then
    print_field "ui" "${STAFF_UI_APP_URL}"
  fi

  mode="$(service_mode partner-api)"
  print_service_block partner-api "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_PARTNER_API}"
    print_field "docs" "http://localhost:${PORT_PARTNER_API}/docs"
  fi

  print_service_block db-seed "$(service_mode db-seed)"
  print_service_block celery-worker "$(service_mode celery-worker)"
  print_service_block celery-beat "$(service_mode celery-beat)"

  mode="$(service_mode id-generator)"
  print_service_block id-generator "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_ID_GENERATOR}"
    print_field "docs" "http://localhost:${PORT_ID_GENERATOR}/docs"
  fi

  mode="$(service_mode pm-staff-api)"
  print_service_block pm-staff-api "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_PM_STAFF}"
    print_field "docs" "http://localhost:${PORT_PM_STAFF}/docs"
  fi

  mode="$(service_mode pm-partner-api)"
  print_service_block pm-partner-api "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_PM_PARTNER}"
    print_field "docs" "http://localhost:${PORT_PM_PARTNER}/docs"
  fi

  mode="$(service_mode consent-manager-api)"
  print_service_block consent-manager-api "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_CONSENT_STAFF}"
    print_field "docs" "http://localhost:${PORT_CONSENT_STAFF}/docs"
  fi

  mode="$(service_mode consent-manager-partner-api)"
  print_service_block consent-manager-partner-api "$mode"
  if [ "$mode" != "off" ]; then
    print_field "url" "http://localhost:${PORT_CONSENT_PARTNER}"
    print_field "docs" "http://localhost:${PORT_CONSENT_PARTNER}/docs"
  fi

  echo
  if [ -z "${LOCAL_SERVICES:-}" ]; then
    echo " Host processes               (none)"
  else
    echo " Host processes               env: localstack/.local/<service>.env"
    for s in $LOCAL_SERVICES; do
      case "$s" in
        db-seed|master-data-seed) printf '    %-28s ./run-stack.sh run %s\n' "$s" "$s" ;;
        staff-api) printf '    %-28s migrate then listen :%s\n' "$s" "${PORT_STAFF_API}" ;;
        staff-ui) printf '    %-28s npm run dev → %s\n' "$s" "${STAFF_UI_APP_URL}" ;;
        iam-ui) printf '    %-28s npm run dev → %s\n' "$s" "${IAM_UI_APP_URL}" ;;
        *) printf '    %-28s .local/%s.env\n' "$s" "$s" ;;
      esac
    done
  fi
  cat <<EOF

 Hosts: 127.0.0.1 keycloak
 Commands: ./run-stack.sh status | logs [svc] | down | urls | run <seed>

════════════════════════════════════════════════════════════════════════
EOF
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