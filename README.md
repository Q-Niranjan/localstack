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
./run-stack.sh seed            # re-run docker seeds; prints the run command for local ones
./run-stack.sh run db-seed     # one-shot seed image on the host network (local mode)
./run-stack.sh down            # stop everything (including services since switched off)
./run-stack.sh reset           # down + remove volumes
```

Hosts: `echo '127.0.0.1 keycloak' | sudo tee -a /etc/hosts` (IAM redirects the browser to `http://keycloak:8080` for login).

## Per-service flags

`config/base-docker.json` → `services`. Each key is a compose service name. `scripts/load-compose-env.sh` turns the docker-mode names into `COMPOSE_PROFILES`.

| Group | Values | Meaning |
|-------|--------|---------|
| `required` | `true` | Always a container: postgres, redis, keycloak, iam-staff-portal-api, iam-seed, staff-edge (nginx on `3080`). |
| `optional` | `"docker"` | Start the container. |
| `optional` | `"local"` | Do not start the container. You run the process on the host. Containers call it at `host.docker.internal:<port>`. The host process calls Docker services at `localhost:<published port>`. |
| `optional` | `false` | Off. Nothing is started and nothing is expected on the host. |

`true` is accepted as `"docker"`. Flip any optional service, including several at once. Checked-in default: **staff-api**, **db-seed**, and **staff-ui** are `local`; the other services you need are `docker`.

**Staff UI** runs on `ports.staffUi` (`3000`) — a plain `npm run dev` locally, or the container published on the same port.

**staff-edge** is the only nginx. It always runs in Docker on `ports.edge` (`3080`) and is where IAM's login callback lands (`urls.iamOAuthCallback`). It proxies `/auth` and `/user-access` to IAM and everything else to Staff UI. Browser cookies are per host, not per port, so the session cookie set on `localhost:3080` is sent to `localhost:3000` too. Browse `http://localhost:3000`.

A local **staff-api** must migrate once before it starts (the Docker image does this itself). Without it every call fails with `relation "..." does not exist`:

```bash
cd workspace/registry-platform/apis/openg2p-registry-staff-api
python3 -m openg2p_registry_staff_api.main migrate
uvicorn openg2p_registry_staff_api.main:app --host 0.0.0.0 --port 18082 --reload
# then, from localstack/:  ./run-stack.sh run db-seed
```

```json
"staff-api": "local",
"db-seed": "local",
"staff-ui": "local",
"celery-beat": "docker",
"id-generator": "local",
"partner-api": false
```

`./run-stack.sh up` writes `localstack/.local/<service>.env` for every `local` service and, when that checkout exists, copies it onto the project's `.env`:

| Service | Checkout `.env` |
|---------|-----------------|
| staff-api | `workspace/registry-platform/apis/openg2p-registry-staff-api/.env` |
| staff-ui | `workspace/registry-platform/ui/staff-ui/.env` |
| partner-api | `workspace/registry-platform/apis/openg2p-registry-partner-api/.env` |
| celery-worker | `workspace/registry-platform/celery/openg2p-registry-celery-worker/.env` |
| celery-beat | `workspace/registry-platform/celery/openg2p-registry-celery-beat/.env` |

Bind the port named in that file (`ports.*` in `base-docker.json`). AWE is published on `ports.awe` (`18095`) and the ID generator on `ports.idGenerator` (`18096`), so a host process and a container can reach each other either way.

`db-seed` and `master-data-seed` ship their SQL only inside the image. `local` keeps them out of `up`. Run them once on the host network (so they can see a staff-api or master-data-api you started yourself):

```bash
./run-stack.sh run db-seed
./run-stack.sh run master-data-seed
```

`./run-stack.sh down` stops containers only. Host processes keep running.

The AWE admin UI image proxies to the `awe` container name. Run `awe` and `awe-ui` both `docker` or both `local`.

MinIO is controlled separately by `minioBundled` (see below).

## URLs

| What | URL |
|------|-----|
| Staff UI | `http://localhost:3000` (`ports.staffUi`) |
| Master Data UI | `http://localhost:3010` (`ports.masterDataUi`, flag `master-data-ui`) |
| AWE admin UI | `http://localhost:3011` (`ports.aweUi`, flag `awe-ui`) |
| Keycloak | `http://localhost:8080` |

**staff-edge** publishes port `3080` and receives the IAM OAuth callback (`/auth/callback`). Use `http://localhost:3000` (not `127.0.0.1`) for the UI so the `localhost` cookie applies. After changing `iamOAuthCallback`, run `./run-stack.sh seed` and restart Keycloak with a fresh realm DB if redirect URIs changed.

- **Master Data UI** uses the same IAM login as Staff UI. Log in at `:3000` first; the session cookie is shared by host, so `:3010` picks it up.
- **AWE admin UI** logs in with keycloak-js (`docker/awe-ui-config.json`, realm `staff`) — the same setup as the AWE Helm chart:
  - `awe-admin-portal` is a **public** client with PKCE (`S256`) and redirect URI `http://localhost:3011/*`; its client roles are `AWE_ADMIN` / `AWE_VIEWER` (the seed `admin` and `func-ft-e2e` users have `AWE_ADMIN`).
  - The AWE **backend** uses the separate confidential client `awe-admin-resolver` (service account with `view-users`, `view-clients`, `query-groups`) to look up approvers in Keycloak. The secret is `secrets.aweAdminClientSecret`.
  - AWE reads `docker/awe-config.yaml` (`CONFIG_PATH`). It deliberately has no `keycloak:` section: values from the file override env vars, and the image's default file blanks them, which puts AWE in dev mode (no token verification). Keycloak settings come from the `AWE__KEYCLOAK__*` env vars in `compose.yaml`.
  - `keycloak-seed.json` is only imported when the realm is first created. To apply these client changes to an existing realm, either `./run-stack.sh reset` or make the same changes in the Keycloak admin console.

Service URLs (browser vs Docker network) are in `config/base-docker.json` → `urls.*Local` and `urls.*Internal`. Master Data on the host: `masterDataApiLocal` (port `ports.masterData`). Farmer sample DB load is off by default (`dbSeedLoadSampleData`) — same as functional gate; turn it on only after Master Data geography is available via the MDS API.

## AWE approval policies

`db-seed` loads the registry's sample approval policies into the AWE database when `dbSeedLoadAwePolicies` is `true` (per profile in `config/extension-docker.json`; independent of `dbSeedLoadSampleData`). For `farmer` that gives `registry.change_request.farmer`, `registry.change_request.household` and `registry.intake_form.farmer`, each with two stages: approver `alex.carter`, then `nina.patel` (both in `keycloak-seed.json`). Existing policies are never changed. The callback secret is always seeded. Apply with `./run-stack.sh seed` (docker mode) or `./run-stack.sh run db-seed` (local mode).

## Master Data seed

The `master-data-seed` service (image `images.masterDataDbSeed`) runs once after `master-data-api` has migrated. It waits for catalogue schema ≥ 5, then loads a country pack from the `openg2p-data` repo baked into the image. Docker mode starts it with the stack; `local` mode runs it with `./run-stack.sh run master-data-seed` (host network, so a master-data-api on the host is visible). It is configured by `config/master-data-seed.json`:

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

Default: `"minioBundled": true` — the stack runs its own MinIO container (buckets `documents`, `templates`, `images` created at start). API is published on `ports.minio` (`9000`); host-local services use `localhost:9000`. `./run-stack.sh reset` removes the `minio-data` volume with everything else.

To use a MinIO already on your machine instead, set `"minioBundled": false`, `"minioEndpoint": "host.docker.internal:9000"`, and match `secrets.minioUser` / `minioPassword` to that server. If a system MinIO holds port `9000`, stop it (`sudo systemctl stop minio`) or raise `ports.minio` in `base-docker.json` (e.g. `19000`).

## Images

Image refs live in `config/base-docker.json` and `config/extension-docker.json`. `check-images` (and `./run-stack.sh up`) pulls missing **registry** images from Docker Hub automatically (UI images only when their flag is `true`); if pull fails, build locally and tag to match the JSON.
