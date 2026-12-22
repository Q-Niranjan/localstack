#!/usr/bin/env bash
# Wait until an HTTP URL returns 200.
set -euo pipefail

url="${1:-}"
attempts="${2:-60}"
delay="${3:-5}"

if [ -z "$url" ]; then
  echo "usage: wait-http.sh <url> [attempts] [delay-seconds]" >&2
  exit 1
fi

i=0
until curl -sf -o /dev/null --max-time 5 "$url"; do
  i=$((i + 1))
  if [ "$i" -ge "$attempts" ]; then
    echo "[pbms] timed out waiting for ${url}" >&2
    exit 1
  fi
  echo "[pbms] waiting for ${url} (${i}/${attempts})"
  sleep "$delay"
done
echo "[pbms] ${url} is up"
