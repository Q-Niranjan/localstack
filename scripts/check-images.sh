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

if [ -z "${DOCKER_IMAGE_STAFF_API:-}" ]; then
  load_compose_env "$ext_arg" || exit 1
fi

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

for pair in \
  "staff-api:${DOCKER_IMAGE_STAFF_API}" \
  "partner-api:${DOCKER_IMAGE_PARTNER_API}" \
  "celery:${DOCKER_IMAGE_CELERY}" \
  "db-seed:${DOCKER_IMAGE_DB_SEED}" \
  "master-data-seed:${DOCKER_IMAGE_MASTER_DATA_DB_SEED}" \
  "staff-ui:${DOCKER_IMAGE_STAFF_UI}"; do
  label=${pair%%:*}
  ref=${pair#*:}
  ensure_image "$label" "$ref" || true
done

# Optional UIs: only pulled when their flag in config/base-docker.json is true.
for pair in \
  "master-data-ui:${DOCKER_IMAGE_MASTER_DATA_UI}" \
  "awe-ui:${DOCKER_IMAGE_AWE_UI}"; do
  label=${pair%%:*}
  ref=${pair#*:}
  if [ "$(jq -r --arg s "$label" '.services.optional[$s] // false' "${root}/config/base-docker.json")" = true ]; then
    ensure_image "$label" "$ref" || true
  fi
done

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