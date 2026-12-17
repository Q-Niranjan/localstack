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
   Master Data UI        http://localhost:${PORT_MASTER_DATA_UI}   (flag: services.optional.master-data-ui)
   AWE admin UI          http://localhost:${PORT_AWE_UI}   (flag: services.optional.awe-ui)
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

 Internal only (no host port)
   AWE                   http://awe:8000/v1/awe/health
   ID generator          http://id-generator:8000/v1/idgenerator/health

 Data & object store
   Postgres              localhost:${POSTGRES_HOST_PORT}  (postgres / ${POSTGRES_PASSWORD})
   MinIO                 ${minio_note}

 Staff login (Keycloak seed, password admin)
   admin, func-ft-e2e, alex.carter, nina.patel

 Hosts: 127.0.0.1 keycloak

 Commands: ./run-stack.sh status | logs [svc] | down | urls

════════════════════════════════════════════════════════════════════════
EOF