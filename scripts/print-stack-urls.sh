#!/usr/bin/env bash
# Print local URLs after a successful stack start (expects load_compose_env exports).
set -euo pipefail

minio_note="host MinIO (${MINIO_ENDPOINT:-see base-docker.json})"
if [ "${MINIO_BUNDLED:-false}" = "true" ]; then
  minio_note="bundled MinIO (docker service minio:9000)"
fi

cat <<EOF

════════════════════════════════════════════════════════════════════════
 OpenG2P local stack ready  ·  extension: ${LOCALSTACK_EXTENSION:-?}
════════════════════════════════════════════════════════════════════════

 UI & admin
   Staff UI              ${STAFF_UI_APP_URL}
   nginx (IAM callback)  http://localhost:${PORT_EDGE}
   Master Data UI        http://localhost:${PORT_MASTER_DATA_UI}
   AWE admin UI          http://localhost:${PORT_AWE_UI}
   Keycloak admin        ${KEYCLOAK_LOCAL_BASE:-http://localhost:8080}/admin
                         realm: ${KEYCLOAK_REALM}  ·  login: ${KEYCLOAK_ADMIN} / ${KEYCLOAK_ADMIN_PASSWORD}

 API docs (Swagger / OpenAPI)
   Registry staff API    http://localhost:${PORT_STAFF_API}/docs
   Registry partner API  http://localhost:${PORT_PARTNER_API}/docs
   IAM staff API         http://localhost:${PORT_IAM}/docs
   Master Data API       ${MDS_API_URL_LOCAL}/docs
   PM partner API        http://localhost:${PORT_PM_PARTNER}/docs
   PM staff API          http://localhost:${PORT_PM_STAFF}/docs
   Consent manager API   http://localhost:${PORT_CONSENT_STAFF}/docs
   Consent partner API   http://localhost:${PORT_CONSENT_PARTNER}/docs

 Health / ping
   Registry staff        http://localhost:${PORT_STAFF_API}/ping
   Registry partner      http://localhost:${PORT_PARTNER_API}/ping
   IAM                   http://localhost:${PORT_IAM}/ping
   Master Data           ${MDS_API_URL_LOCAL}/ping

   AWE                   http://localhost:${PORT_AWE:-18095}/v1/awe/health
   ID generator          http://localhost:${PORT_ID_GENERATOR:-18096}/v1/idgenerator/health

 Data & object store
   Postgres              localhost:${POSTGRES_HOST_PORT}  (postgres / ${POSTGRES_PASSWORD})
   MinIO                 ${minio_note}

 Staff login (Keycloak seed, password admin)
   admin, func-ft-e2e, alex.carter, nina.patel

 Hosts: 127.0.0.1 keycloak

 Commands: ./run-stack.sh status | logs [svc] | down | urls | run <seed>

EOF

if [ -n "${LOCALSTACK_BASE_JSON:-}" ] && [ -f "$LOCALSTACK_BASE_JSON" ]; then
  echo " Service mode    docker = container, local = process on the host, off = not used"
  jq -r '
    (.services.required + .services.optional) | to_entries[]
    | (if .value == true or .value == "docker" then "docker"
       elif .value == "local" then "local"
       else "off" end) as $m
    | [.key, $m] | @tsv
  ' "$LOCALSTACK_BASE_JSON" | while IFS=$'\t' read -r name mode; do
    printf '   %-32s %s\n' "$name" "$mode"
  done
  echo
fi

if [ -z "${LOCAL_SERVICES:-}" ]; then
  echo " Host processes  (none)"
else
  echo " Host processes  env is localstack/.local/<service>.env (checkout .env updated when present)"
  for s in $LOCAL_SERVICES; do
    case "$s" in
      db-seed|master-data-seed)
        printf '   %-32s ./run-stack.sh run %s\n' "$s" "$s"
        ;;
      staff-api) printf '   %-32s python3 -m openg2p_registry_staff_api.main migrate   then listen :%s\n' "$s" "${PORT_STAFF_API}" ;;
      staff-ui) printf '   %-32s npm run dev   browse %s\n' "$s" "${STAFF_UI_APP_URL}" ;;      partner-api) printf '   %-32s listen :%s\n' "$s" "${PORT_PARTNER_API}" ;;
      master-data-api) printf '   %-32s listen :%s\n' "$s" "${PORT_MASTER_DATA}" ;;
      master-data-ui) printf '   %-32s listen :%s\n' "$s" "${PORT_MASTER_DATA_UI}" ;;
      awe) printf '   %-32s listen :%s\n' "$s" "${PORT_AWE}" ;;
      awe-ui) printf '   %-32s listen :%s\n' "$s" "${PORT_AWE_UI}" ;;
      id-generator) printf '   %-32s listen :%s\n' "$s" "${PORT_ID_GENERATOR}" ;;
      pm-partner-api) printf '   %-32s listen :%s\n' "$s" "${PORT_PM_PARTNER}" ;;
      pm-staff-api) printf '   %-32s listen :%s\n' "$s" "${PORT_PM_STAFF}" ;;
      consent-manager-api) printf '   %-32s listen :%s\n' "$s" "${PORT_CONSENT_STAFF}" ;;
      consent-manager-partner-api) printf '   %-32s listen :%s\n' "$s" "${PORT_CONSENT_PARTNER}" ;;
      *) printf '   %-32s env .local/%s.env\n' "$s" "$s" ;;
    esac
  done
fi

cat <<EOF

════════════════════════════════════════════════════════════════════════
EOF