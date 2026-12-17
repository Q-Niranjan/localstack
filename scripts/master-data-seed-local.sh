#!/bin/sh
# Run inside the master-data-seed image with --network host.
# Env comes from localstack/.local/master-data-seed.env (localhost Postgres).
set -eu

i=0
until [ "$(psql -tAc "SELECT coalesce((SELECT int_value FROM g2p_catalogue_state WHERE key = 'schema_version'), 0) >= 5" 2>/dev/null)" = "t" ]; do
  i=$((i + 1))
  if [ "$i" -gt 100 ]; then
    echo "catalogue schema not ready, giving up"
    exit 1
  fi
  echo "waiting for master-data catalogue migration..."
  sleep 3
done

exec python /seed/load_geo_pack.py --pack "${MDS_SEED_PACK_ROOT}/${MDS_SEED_COUNTRY_PACK}"
