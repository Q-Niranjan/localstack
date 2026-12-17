# OpenG2P local stack

```
localstack/config/
  base-docker.json         # commons + infra image refs, ports, secrets, per-service run flags
  extension-docker.json    # registry profiles (reference | farmer)
  master-data-seed.json    # country pack + what the master-data seed loads
  iam-seed.json
  keycloak-seed.json
```

Edit the JSON files, then run **`./run-stack.sh`** — it reads JSON with `jq` and exports variables for `docker compose`.

```bash
./run-stack.sh check-images
./run-stack.sh up              # uses extension-docker.json "active"; prints all URLs when done
./run-stack.sh urls            # print URLs + docs without restarting
./run-stack.sh up reference    # override profile for this run
./run-stack.sh seed            # re-run iam-seed, master-data-seed and db-seed
./run-stack.sh down            # stop everything (including services since switched off)
./run-stack.sh reset           # down + remove volumes
```

Hosts: `echo '127.0.0.1 keycloak' | sudo tee -a /etc/hosts` (IAM redirects the browser to `http://keycloak:8080` for login).

## Per-service flags

`config/base-docker.json` → `services` has a `true` / `false` flag for every compose service (keys are the compose service names). `true` starts it, `false` skips it. Each service has a compose profile of the same name; the flags are turned into `COMPOSE_PROFILES` by `scripts/load-compose-env.sh`.

| Group | Services | Notes |
|-------|----------|-------|
| `required` | postgres, redis, keycloak, iam-staff-portal-api, iam-seed, master-data-api, master-data-seed, awe, staff-api, staff-ui, staff-edge, db-seed | Staff UI needs these — keep `true`. Setting one to `false` prints a warning. |
| `optional` | master-data-ui, awe-ui, partner-api, celery-worker, celery-beat, id-generator, pm-partner-api, pm-staff-api, consent-manager-api, consent-manager-partner-api | Safe to switch off; services that depend on them use `required: false`, but features that use them will not work. |

MinIO is controlled separately by `minioBundled` (see below).

## URLs

| What | URL |
|------|-----|
| Staff UI | `http://localhost:3000` (`ports.staffUi`) |
| Master Data UI | `http://localhost:3010` (`ports.masterDataUi`, flag `master-data-ui`) |
| AWE admin UI | `http://localhost:3011` (`ports.aweUi`, flag `awe-ui`) |
| Keycloak | `http://localhost:8080` |

Staff UI is published on port `3000` via **staff-edge** (nginx): the app and IAM OAuth callback (`/auth/callback`) share that origin so session cookies work. Use `http://localhost:3000` (not `127.0.0.1`) for the UI. After changing `iamOAuthCallback`, run `./run-stack.sh seed` and restart Keycloak with a fresh realm DB if redirect URIs changed.

- **Master Data UI** uses the same IAM login as Staff UI. Log in at `:3000` first; the session cookie is shared by host, so `:3010` picks it up.
- **AWE admin UI** logs in with keycloak-js (`docker/awe-ui-config.json`, realm `staff`) — the same setup as the AWE Helm chart:
  - `awe-admin-portal` is a **public** client with PKCE (`S256`) and redirect URI `http://localhost:3011/*`; its client roles are `AWE_ADMIN` / `AWE_VIEWER` (the seed `admin` and `func-ft-e2e` users have `AWE_ADMIN`).
  - The AWE **backend** uses the separate confidential client `awe-admin-resolver` (service account with `view-users`, `view-clients`, `query-groups`) to look up approvers in Keycloak. The secret is `secrets.aweAdminClientSecret`.
  - AWE reads `docker/awe-config.yaml` (`CONFIG_PATH`). It deliberately has no `keycloak:` section: values from the file override env vars, and the image's default file blanks them, which puts AWE in dev mode (no token verification). Keycloak settings come from the `AWE__KEYCLOAK__*` env vars in `compose.yaml`.
  - `keycloak-seed.json` is only imported when the realm is first created. To apply these client changes to an existing realm, either `./run-stack.sh reset` or make the same changes in the Keycloak admin console.

Service URLs (browser vs Docker network) are in `config/base-docker.json` → `urls.*Local` and `urls.*Internal`. Master Data on the host: `masterDataApiLocal` (port `ports.masterData`). Farmer sample DB load is off by default (`dbSeedLoadSampleData`) — same as functional gate; turn it on only after Master Data geography is available via the MDS API.

## AWE approval policies

`db-seed` loads the registry's sample approval policies into the AWE database when `dbSeedLoadAwePolicies` is `true` (per profile in `config/extension-docker.json`; independent of `dbSeedLoadSampleData`). For `farmer` that gives `registry.change_request.farmer`, `registry.change_request.household` and `registry.intake_form.farmer`, each with two stages: approver `alex.carter`, then `nina.patel` (both in `keycloak-seed.json`). Existing policies are never changed. The callback secret is always seeded. Apply with `./run-stack.sh seed`, or just `docker compose … up --no-deps --force-recreate db-seed`.

## Master Data seed

The `master-data-seed` service (image `images.masterDataDbSeed`) runs once after `master-data-api` is healthy. It waits for catalogue schema ≥ 5 (created by the API's startup migration), then loads a country pack from the `openg2p-data` repo baked into the image. It is configured by `config/master-data-seed.json`:

| Key | Meaning |
|-----|---------|
| `countryPack` | pack folder under `packRoot` (default `XKM`) |
| `packRoot` | pack location inside the image (`/openg2p-data/packs`) |
| `load` | what to load: `geo,codelists,samples` |
| `domains` | extra domain fixtures (e.g. `agriculture`) |
| `publishInitial` / `autoPublish` | publish the loaded versions instead of leaving drafts |

Published versions are immutable, so re-running with changed data creates drafts unless publishing is on. Boundary geometry goes to S3/MinIO only if an endpoint is set; otherwise only checksums are stored. Re-run with `./run-stack.sh seed`.

## IAM / `iam-core` compatibility

The IAM image (`iam-staff-portal-api`) and every API that validates its tokens must use compatible `iam-core` versions, otherwise login ends in a silent 401 and a redirect loop. `iamStaffApi` is `1.4.2` (iam-core 1.4.2), so the farmer `staffApi` is pinned to `1.2.1` (also iam-core 1.4.2) and master-data-api to `0.0.0-develop.139`. Images built on iam-core 1.5.0 (farmer staff-api `1.4.x` / `develop`, master-data-api `1.2.0`) need `login_provider.application_type` and will not work with this IAM image.

## MinIO

`base-docker.json` has `"minioBundled": false` and `"minioEndpoint": "host.docker.internal:9000"`, intended to use a MinIO already running on the host. Match `secrets.minioUser` / `minioPassword` to that server, and ensure buckets `documents`, `templates`, and `images` exist. Set `"minioBundled": true` to start the stack's own MinIO container (Bitnami needs passwords at least 8 characters).

> Known issue: `scripts/load-compose-env.sh` reads the flag with jq `// true`, which treats `false` as unset, so the bundled MinIO container currently starts regardless of this setting.

## Images

Image refs live in `config/base-docker.json` and `config/extension-docker.json`. `check-images` (and `./run-stack.sh up`) pulls missing **registry** images from Docker Hub automatically (UI images only when their flag is `true`); if pull fails, build locally and tag to match the JSON.
