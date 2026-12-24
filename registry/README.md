# OpenG2P local stack

Edit `config/*.json`, then run `./run-stack.sh`.

```
config/base-docker.json         # images, ports, secrets, docker | local | false
config/extension-docker.json    # registry profile: farmer | reference
config/master-data-seed.json    # country pack for Master Data
config/iam-seed.json            # IAM roles and permissions
config/keycloak-seed.json       # Keycloak realm, clients, users
config/awe-ui-config.json       # AWE admin UI Keycloak client
```

## Service modes (`config/base-docker.json`)

Set each name under `services.optional` to one of these values:

| Value | Meaning |
|-------|---------|
| **`docker`** | `./run-stack.sh up` starts the container. |
| **`local`** | No container. `up` writes `.local/<name>.env`. You start the process on the host. |
| **`false`** | Service is off. |

Current defaults:

| Service | Mode |
|---------|------|
| all `services.optional` entries | **`docker`** |

`services.required` (`keycloak`, `iam-staff-portal-api`, `iam-seed`, `staff-edge`) always run in Docker. Shared Postgres and Redis run from `../base`.

After changing a mode, run `./run-stack.sh up` again.

## Start

```bash
echo '127.0.0.1 keycloak' | sudo tee -a /etc/hosts

./run-stack.sh check-images
./run-stack.sh up                 # start Docker services; print URLs
./run-stack.sh urls               # print URLs again
./run-stack.sh down               # stop containers; leave them and the data
./run-stack.sh reset              # stop registry and drop its databases
```

To stop and remove every localstack container and volume, run `../clean.sh`.

Default: every optional service runs in Docker. `up` starts shared Postgres and Redis from `../base` if needed, then creates this stack's databases. `reset` drops only registry databases and Redis DB `0`. `up` refuses to start if a host port matches another localstack stack.

## Local staff-api and staff-ui

Migrate once after `up` or `reset`. Without migrate, APIs fail with `relation "..." does not exist`.

```bash
cd workspace/registry-platform/apis/openg2p-registry-staff-api
source ../.venv/bin/activate
export REGISTRY_EXTENSION_MODULE=openg2p_registry_farmer_extension
python3 -m openg2p_registry_staff_api.main migrate
uvicorn openg2p_registry_staff_api.main:app --host 0.0.0.0 --port 18082 --reload
```

```bash
cd workspace/registry-platform/ui/staff-ui
npm run dev                       # http://localhost:3000
```

## Seed

Run seed **after** staff-api migrate. `./run-stack.sh seed` re-runs Docker seeds (`iam-seed`, `master-data-seed`). Local `db-seed` is started separately.

```bash
# Docker seeds:
#   iam-seed          IAM applications, roles, permissions
#   master-data-seed  country pack from master-data-seed.json
#                     geo + code lists + sample people
./run-stack.sh seed

# Registry seed (local db-seed image):
#   register / intake metadata, languages, themes, templates
#   sample farmers from Master Data sample people
#     ETH pack: 21 individuals, 6 households, lands, livestock
#     XKM pack: no sample people; farmer sample load will fail
#   profile images and templates into MinIO
#   AWE approval policies + callback secret
./run-stack.sh run db-seed
```

Master Data pack (`config/master-data-seed.json`):

| Key | Meaning |
|-----|---------|
| `countryPack` | `ETH` for sample farmers; `XKM` is geography only |
| `load` | `geo,codelists,samples` |
| `domains` | extra lists, e.g. `agriculture` |

Published Master Data versions are immutable. To change country pack, `./run-stack.sh reset`, then `up`, migrate, and seed again.

## URLs

`./run-stack.sh urls` prints the grouped local stack summary: infrastructure, UIs, API docs, seeds, and default credentials.

| UI | URL |
|----|-----|
| Staff UI | http://localhost:3000 |
| Login callback (nginx) | http://localhost:3080 |
| IAM UI | http://localhost:3012 |
| Master Data UI | http://localhost:3010 |
| AWE admin UI | http://localhost:3011 |
| Keycloak | http://localhost:8080 |

Use `localhost`, not `127.0.0.1`, so the login cookie is shared.

## Notes

- IAM image `1.4.2` needs matching `iam-core` `1.4.2` in local staff-api.
- Keycloak seed creates staff users `admin`, `elon.musk`, `sam.altman`, `alex.carter`, and `nina.patel`. After a Keycloak seed change, `./run-stack.sh reset` then `up` so the realm re-imports.
- MinIO API is on `ports.minio` (`19000`).
- `awe` and `awe-ui` must both be `docker` or both `local`.
