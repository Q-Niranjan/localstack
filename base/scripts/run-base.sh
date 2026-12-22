#!/usr/bin/env bash
# Kept so ./base/scripts/run-base.sh still works. Prefer ./run-stack.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "${ROOT}/run-stack.sh" "$@"
