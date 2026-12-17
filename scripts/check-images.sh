#!/usr/bin/env bash
# Verify registry extension images exist locally; pull from registry when missing.
set -euo pipefail

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "${script_dir}/.." && pwd)
ext="${root}/config/extension-docker.json"

# shellcheck source=load-compose-env.sh
source "${script_dir}/load-compose-env.sh"

ext_arg=""
if [ $# -gt 0 ] && [[ "${1:-}" =~ ^(reference|farmer|nsr)$ ]]; then
  ext_arg=$1
fi

if [ -z "${LOCALSTACK_BASE_JSON:-}" ] || [ -z "${DOCKER_IMAGE_STAFF_API:-}" ]; then
  load_compose_env "$ext_arg" || exit 1
fi

consider() {
  local label=$1 svc=$2 ref=$3
  if [ "$(service_mode "$svc")" != "docker" ]; then
    return 0
  fi
  ensure_image "$label" "$ref" || true
}

image_exists() {
  docker image inspect "$1" >/dev/null 2>&1
}

missing_list=""
append_missing() {
  local label=$1 ref=$2
  missing_list="${missing_list}  - ${label}: ${ref}"$'\n'
}

ensure_image() {
  local label=$1 ref=$2
  if [ -z "$ref" ] || [ "$ref" = null ]; then
    append_missing "$label" '(not resolved)'
    return 1
  fi
  if image_exists "$ref"; then
    return 0
  fi
  echo "[check-images] pulling ${label}: ${ref}" >&2
  if ! docker pull "$ref" >&2; then
    append_missing "$label" "$ref"
    return 1
  fi
  if image_exists "$ref"; then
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
consider master-data-ui master-data-ui "${DOCKER_IMAGE_MASTER_DATA_UI}"
consider awe-ui awe-ui "${DOCKER_IMAGE_AWE_UI}"

active=${LOCALSTACK_EXTENSION:-$(jq -r '.active' "$ext")}

if [ -z "$missing_list" ]; then
  echo "[check-images] extension=${active} — all registry images present"
  exit 0
fi

count=$(printf '%s' "$missing_list" | grep -c '^' || true)
echo "[check-images] still missing ${count} image(s) for extension '${active}':" >&2
printf '%s' "$missing_list" >&2

{
  echo
  echo "Pull failed or image not on the registry — build locally and tag to match config/extension-docker.json."
} >&2

exit 1