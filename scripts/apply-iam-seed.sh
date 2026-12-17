#!/usr/bin/env sh
# Apply config/iam-seed.json to IAM Postgres (idempotent). Needs: psql, jq.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "${script_dir}/.." && pwd)
seed="${IAM_SEED_JSON:-${root}/config/iam-seed.json}"

if ! command -v jq >/dev/null 2>&1; then
  if command -v apk >/dev/null 2>&1; then
    apk add --no-cache jq >/dev/null
  else
    echo "[iam-seed] jq is required" >&2
    exit 1
  fi
fi

PGHOST=${PGHOST:-postgres}
PGPORT=${PGPORT:-5432}
PGDATABASE=${PGDATABASE:-${DB_NAME_IAM:-iam_service}}
PGUSER=${PGUSER:-${DB_USER_IAM:-iam_service_user}}
PGPASSWORD=${PGPASSWORD:-${POSTGRES_PASSWORD:?POSTGRES_PASSWORD required}}
export PGPASSWORD

kc_base=${KEYCLOAK_INTERNAL_BASE:-http://keycloak:8080}
kc_base=${kc_base%/}
kc_local=${KEYCLOAK_LOCAL_BASE:-http://localhost:8080}
kc_local=${kc_local%/}
realm=${KEYCLOAK_REALM:-staff}
# Token iss follows the browser hostname. Server calls stay on the Docker hostname.
issuer="${kc_local}/realms/${realm}"
internal="${kc_base}/realms/${realm}"
auth_endpoint="${kc_local}/realms/${realm}/protocol/openid-connect/auth"
oidc_secret=${OIDC_CLIENT_SECRET:?OIDC_CLIENT_SECRET required}
callback=${IAM_OAUTH_CALLBACK_URL:-http://localhost:18081/auth/callback}

sql_escape() {
  # Escape single quotes for SQL string literals
  printf "%s" "$1" | sed "s/'/''/g"
}

lp_name=$(jq -r '.loginProvider.providerName' "$seed")
lp_client=$(jq -r '.loginProvider.clientId' "$seed")
lp_auth=$(jq -r '.loginProvider.tokenEndpointAuthMethod' "$seed")
lp_scope=$(jq -r '.loginProvider.scope' "$seed")

app_id=$(jq -r '.application.id' "$seed")
app_mnemonic=$(jq -r '.application.mnemonic' "$seed")
app_desc=$(jq -r '.application.description' "$seed")
app_self=$(jq -r '.application.selfRegistered // true' "$seed")

lp_name_e=$(sql_escape "$lp_name")
lp_client_e=$(sql_escape "$lp_client")
oidc_secret_e=$(sql_escape "$oidc_secret")
lp_auth_e=$(sql_escape "$lp_auth")
issuer_e=$(sql_escape "$issuer")
internal_e=$(sql_escape "$internal")
callback_e=$(sql_escape "$callback")
auth_endpoint_e=$(sql_escape "$auth_endpoint")
lp_scope_e=$(sql_escape "$lp_scope")
app_desc_e=$(sql_escape "$app_desc")
app_mnemonic_e=$(sql_escape "$app_mnemonic")

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

{
  cat <<EOF
INSERT INTO login_providers (
  provider_name, client_id, client_secret,
  token_endpoint_auth_method, issuer,
  server_metadata_url, jwks_uri,
  authorization_endpoint, token_endpoint, userinfo_endpoint,
  oauth_callback_url, scope, active, created_at
) SELECT
  '${lp_name_e}', '${lp_client_e}', '${oidc_secret_e}',
  '${lp_auth_e}', '${issuer_e}',
  '${internal_e}/.well-known/openid-configuration',
  '${internal_e}/protocol/openid-connect/certs',
  '${auth_endpoint_e}',
  '${internal_e}/protocol/openid-connect/token',
  '${internal_e}/protocol/openid-connect/userinfo',
  '${callback_e}', '${lp_scope_e}', true, NOW()
WHERE NOT EXISTS (SELECT 1 FROM login_providers WHERE client_id = '${lp_client_e}');

UPDATE login_providers
SET issuer = '${issuer_e}',
    server_metadata_url = '${internal_e}/.well-known/openid-configuration',
    jwks_uri = '${internal_e}/protocol/openid-connect/certs',
    authorization_endpoint = '${auth_endpoint_e}',
    token_endpoint = '${internal_e}/protocol/openid-connect/token',
    userinfo_endpoint = '${internal_e}/protocol/openid-connect/userinfo',
    oauth_callback_url = '${callback_e}',
    active = true
WHERE client_id = '${lp_client_e}';

INSERT INTO staff_portal_applications
  (id, application_mnemonic, application_description, active, is_self_registered, created_at, updated_at)
SELECT ${app_id}, '${app_mnemonic_e}', '${app_desc_e}', true, ${app_self}, NOW(), NOW()
WHERE NOT EXISTS (
  SELECT 1 FROM staff_portal_applications WHERE application_mnemonic = '${app_mnemonic_e}'
);

EOF

  jq -r '.permissions[] | "\(.id)\t\(.mnemonic)"' "$seed" | while IFS="$(printf '\t')" read -r pid pmn; do
    pmn_e=$(sql_escape "$pmn")
    printf "INSERT INTO staff_application_permissions (id, application_id, permission_mnemonic, permission_description, active, created_at, updated_at) VALUES (%s, %s, '%s', '%s', true, NOW(), NOW()) ON CONFLICT (id) DO NOTHING;\n" "$pid" "$app_id" "$pmn_e" "$pmn_e"
  done

  jq -r '.roles[] | "\(.id)\t\(.mnemonic)"' "$seed" | while IFS="$(printf '\t')" read -r rid rmn; do
    rmn_e=$(sql_escape "$rmn")
    printf "INSERT INTO staff_roles (id, application_id, role_mnemonic, role_description, active, created_at, updated_at) VALUES (%s, %s, '%s', '%s', true, NOW(), NOW()) ON CONFLICT (id) DO NOTHING;\n" "$rid" "$app_id" "$rmn_e" "$rmn_e"
  done

  if [ "$(jq -r '.assignAllPermissionsToAllRoles // false' "$seed")" = "true" ]; then
    cat <<EOF
INSERT INTO staff_role_permissions (role_id, permission_id, active, created_at, updated_at)
SELECT r.id, p.id, true, NOW(), NOW()
FROM staff_roles r
CROSS JOIN staff_application_permissions p
WHERE r.application_id = ${app_id}
  AND p.application_id = ${app_id}
ON CONFLICT DO NOTHING;
EOF
  fi
} >"$tmp"

psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" -v ON_ERROR_STOP=1 -f "$tmp"
echo "[iam-seed] applied $(basename "$seed")"