#!/usr/bin/env bash
# Stop and remove every localstack container, then delete every localstack volume.
# usage: ./clean.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECTS=(openg2p-local openg2p-pbms openg2p-bridge-spar-examplebank openg2p-base)

project_has_resources() {
  local project=$1
  if docker ps -aq --filter "label=com.docker.compose.project=${project}" | grep -q .; then
    return 0
  fi
  if docker volume ls -q | grep -q "^${project}_"; then
    return 0
  fi
  return 1
}

leftover_volumes() {
  docker volume ls -q | grep -E '^(openg2p-base|openg2p-local|openg2p-pbms|openg2p-bridge-spar-examplebank)_' || true
}

any_resources() {
  local project
  for project in "${PROJECTS[@]}"; do
    if project_has_resources "$project"; then
      return 0
    fi
  done
  leftover_volumes | grep -q .
}

clean_product() {
  local stack=$1
  local stack_root="${ROOT}/${stack}"
  local project
  project="$(jq -r '.projectName' "${stack_root}/config/base-docker.json")"
  if ! project_has_resources "$project"; then
    echo "[clean] ${stack}: nothing to remove"
    return 0
  fi
  (
    cd "$stack_root"
    # shellcheck source=/dev/null
    source "${stack_root}/scripts/load-compose-env.sh"
    load_compose_env >/dev/null
    COMPOSE_PROFILES='*' docker compose -p "$project" -f "${stack_root}/docker-compose/compose.yaml" stop >/dev/null || true
    COMPOSE_PROFILES='*' docker compose -p "$project" -f "${stack_root}/docker-compose/compose.yaml" down -v --remove-orphans >/dev/null
  )
  echo "[clean] ${stack} containers and volumes removed"
}

clean_base() {
  # shellcheck source=base/scripts/lib.sh
  source "${ROOT}/base/scripts/lib.sh"
  load_base_env
  if ! project_has_resources "${BASE_PROJECT_NAME}"; then
    echo "[clean] base: nothing to remove"
    return 0
  fi
  docker compose -p "${BASE_PROJECT_NAME}" -f "${ROOT}/base/docker-compose/compose.yaml" stop >/dev/null || true
  docker compose -p "${BASE_PROJECT_NAME}" -f "${ROOT}/base/docker-compose/compose.yaml" down -v --remove-orphans >/dev/null
  echo "[clean] base containers and volumes removed"
}

if ! command -v jq >/dev/null 2>&1; then
  echo "[clean] jq is required" >&2
  exit 1
fi

if ! any_resources; then
  echo "nothing to remove"
  exit 0
fi

echo "[clean] stopping and removing registry, PBMS, Bridge/SPAR, and base containers"
echo "[clean] deleting localstack volumes"

clean_product registry
clean_product pbms
clean_product bridge-spar-examplebank
clean_base

while IFS= read -r vol; do
  [ -n "$vol" ] || continue
  docker volume rm "$vol" >/dev/null 2>&1 || true
  echo "[clean] removed leftover volume ${vol}"
done < <(leftover_volumes)

echo "[clean] done"
