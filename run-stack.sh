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
      docker run --rm --network host --env-file "$envfile" \
        -v "${ROOT}/scripts/master-data-seed-local.sh:/run-seed.sh:ro" \
        "$image" sh /run-seed.sh
      ;;
    *)
      echo "[run-stack] ${svc} is not a one-shot image. Start it with ${envfile}" >&2
      exit 1
      ;;
  esac
}

case "$cmd" in
  check-images)
    "${ROOT}/scripts/check-images.sh"
    ;;
  urls)
    load_compose_env "$EXT" || exit 1
    "${ROOT}/scripts/print-stack-urls.sh"
    ;;
  up)
    if ! "${ROOT}/scripts/check-images.sh"; then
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
    "${ROOT}/scripts/print-stack-urls.sh"
    ;;
  # '*' = every profile, so services since switched off are stopped too.
  down)
    if [ -n "${LOCAL_SERVICES:-}" ]; then
      echo "[run-stack] compose is stopping. Host processes keep running: ${LOCAL_SERVICES}" >&2
    fi
    COMPOSE_PROFILES='*' compose down --remove-orphans "$@"
    ;;
  reset) COMPOSE_PROFILES='*' compose down -v --remove-orphans "$@" ;;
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