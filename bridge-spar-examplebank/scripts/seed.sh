#!/usr/bin/env bash
# First-boot Bridge / SPAR / example bank seed:
#   1. wait for SPAR APIs (images migrate on start)
#   2. insert SPAR strategies
#   3. wait for example bank and Bridge APIs
#   4. link farmer registry IDs to example bank accounts when registry is up
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$(cd "${ROOT}/../base" && pwd)"
export LOCALSTACK_STACK_NAME=bridge-spar
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

if [ "$(service_mode spar-mapper-api)" = "docker" ]; then
  bash "${BASE}/scripts/wait-http.sh" "http://localhost:${PORT_SPAR_MAPPER}/ping" 60 5
elif [ "$(service_mode spar-bene-api)" = "docker" ]; then
  bash "${BASE}/scripts/wait-http.sh" "http://localhost:${PORT_SPAR_BENE}/ping" 60 5
else
  echo "[bridge-spar-seed] SPAR APIs are not docker; waiting for SPAR schema on shared Postgres"
fi

if [ "$(service_mode spar-bene-api)" = "docker" ] && [ "$(service_mode spar-mapper-api)" = "docker" ]; then
  bash "${BASE}/scripts/wait-http.sh" "http://localhost:${PORT_SPAR_BENE}/ping" 60 5
fi

if [ "$(service_mode spar-mapper-api)" = "docker" ] || [ "$(service_mode spar-bene-api)" = "docker" ]; then
  bash "${ROOT}/scripts/seed-spar-strategies.sh"
  bash "${ROOT}/scripts/seed-spar-farmer-links.sh"
else
  echo "[bridge-spar-seed] SPAR APIs are $(service_mode spar-mapper-api)/$(service_mode spar-bene-api); skip SPAR seed"
fi

if [ "$(service_mode example-bank)" = "docker" ]; then
  bash "${BASE}/scripts/wait-http.sh" "http://localhost:${PORT_EXAMPLE_BANK}/ping" 60 5
else
  echo "[bridge-spar-seed] example-bank is $(service_mode example-bank); skip example bank wait"
fi

if [ "$(service_mode bridge-partner-api)" = "docker" ]; then
  bash "${BASE}/scripts/wait-http.sh" "http://localhost:${PORT_BRIDGE_API}/ping" 60 5
else
  echo "[bridge-spar-seed] bridge-partner-api is $(service_mode bridge-partner-api); skip Bridge wait"
fi

echo "[bridge-spar-seed] done"
