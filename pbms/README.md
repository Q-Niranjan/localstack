# OpenG2P PBMS local stack

Edit `config/*.json`, then run `./run-stack.sh`.

```
config/base-docker.json    # images, ports, secrets, docker | local | false
config/odoo-seed.json      # Odoo bootstrap modules, admin login, PBMS groups
```

## Service modes (`config/base-docker.json`)

Set each name under `services.optional` to one of these values:

| Value | Meaning |
|-------|---------|
| **`docker`** | `./run-stack.sh up` starts the container. |
| **`local`** | No container. You start the process on the host. |
| **`false`** | Service is off. |

Current defaults:

| Service | Mode |
|---------|------|
| all `services.optional` entries | **`docker`** |

`services.required` (`postgres`, `redis`) always run in Docker.

After changing a mode, run `./run-stack.sh up` again.

## Start

```bash
./run-stack.sh check-images
./run-stack.sh up                 # start Docker services, seed, print URLs
./run-stack.sh urls               # print URLs again
./run-stack.sh down               # stop containers; host processes keep running
./run-stack.sh reset              # down + delete volumes
```

Default: every optional service runs in Docker. If an image is not present locally, `up` and `check-images` pull it.

## Seed

When `odoo` or `staff-api` is `docker`, `./run-stack.sh up` waits for those services and completes seed before printing URLs. First start initializes the PBMS apps and can take a few minutes. `./run-stack.sh seed` re-runs the same seed.

```bash
# Seed:
#   odoo bootstrap     modules from odoo-seed.json
#   grant-admin-groups PBMS menus for admin
#   migrate-bgtask     staff API / Celery schema
#   set-odoo-urls      staff API and Bridge URLs
./run-stack.sh up
./run-stack.sh seed               # re-run seed only
```

Odoo seed (`config/odoo-seed.json`):

| Key | Meaning |
|-----|---------|
| `adminLogin` | Odoo user that receives PBMS groups |
| `bootstrapModules` | apps installed on first Odoo start |
| `staffApiUrlFromOdoo` | staff API URL used inside the PBMS network |
| `adminGroups` | PBMS and Documents groups granted to admin |

To reinstall Odoo from scratch, `./run-stack.sh reset`, then `up` again.

## URLs

`./run-stack.sh urls` prints the grouped PBMS stack summary: infrastructure, UIs, API docs, seeds, connections, and default credentials.

| UI | URL |
|----|-----|
| Odoo | http://localhost:18051 |
| Staff API | http://localhost:18050/docs |

Odoo login: `admin` / `admin`. Master password: `admin`.

## Notes

- PBMS has its own Postgres (`15433`) and Redis (`16380`). Registry uses `15432` and `16379`.
- PBMS reads the registry database on `host.docker.internal:15432` when that stack is up.
- `./run-stack.sh up` refuses to start if a PBMS host port matches a registry port.
- Bridge API is expected at `http://host.docker.internal:18002`.
- First Odoo start installs the PBMS apps. `up` waits until seed finishes, then prints the URLs.
