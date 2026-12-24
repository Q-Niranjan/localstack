# OpenG2P Bridge / SPAR / example bank local stack

Edit `config/*.json`, then run `./run-stack.sh`.

```
config/base-docker.json    # images, ports, secrets, docker | local | false
config/spar-seed.json      # SPAR farmer ID→FA links from the registry DB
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

Shared Postgres and Redis run from `../base`. Bridge uses Redis DB `2`; example bank uses Redis DB `3`.

After changing a mode, run `./run-stack.sh up` again.

## Start

```bash
./run-stack.sh check-images
./run-stack.sh up                 # start Docker services, seed, print URLs
./run-stack.sh urls               # print URLs again
./run-stack.sh down               # stop containers; leave them and the data
./run-stack.sh reset              # stop Bridge/SPAR and drop its databases
```

To stop and remove every localstack container and volume, run `../clean.sh`.

Default: every optional service runs in Docker. If an image is not present locally, `up` and `check-images` pull it. `up` starts shared Postgres and Redis from `../base` if needed, then creates this stack's databases. `reset` drops only Bridge/SPAR/example bank databases and Redis DBs `2` and `3`.

## Seed

API images migrate on start. When a SPAR, example bank, or Bridge API is `docker`, `./run-stack.sh up` waits for those services and completes seed before printing URLs. `./run-stack.sh seed` re-runs the same seed.

```bash
# Seed:
#   wait APIs            SPAR mapper/bene, example bank, Bridge partner API
#   spar-strategies      strategy ids 1, 2, and 5 from docker-compose/spar-strategies.sql
#   example bank         treasury account from config/base-docker.json
#   farmer ID→FA links   registry internal_record_id → example bank account
./run-stack.sh up
./run-stack.sh seed               # re-run seed only
```

SPAR seed (`config/spar-seed.json`):

| Key | Meaning |
|-----|---------|
| `farmerLinks.enabled` | Link registry farmers to example bank accounts |
| `farmerLinks.limit` | Max farmer rows to link |
| `farmerLinks.strategyId` | SPAR FA strategy stored on each mapping (5 = G2P Bridge bank) |
| `farmerLinks.registerTable` | Registry table with `internal_record_id` |
| `registry.*` | Registry stack Postgres used for farmer links |

Farmer-link seed skips when the registry database is down or the register table is missing. Start the registry stack, then run `./run-stack.sh seed`.

Strategy id 5 matches Bridge BANK_FA deconstruct. Example bank seeds the treasury account on first migrate (`EXAMPLE_BANK_SEED_TREASURY_ACCOUNT`).

To reinstall from scratch, `./run-stack.sh reset`, then `up` again.

## URLs

`./run-stack.sh urls` prints the grouped stack summary: infrastructure, API docs, seeds, connections, and default credentials.

| API | URL |
|-----|-----|
| Bridge partner API | http://localhost:18002/docs |
| Example bank | http://localhost:18003/docs |
| SPAR mapper API | http://localhost:18004/docs |
| SPAR bene API | http://localhost:18005/docs |

This stack has no first-party UI.

## Notes

- Shared Postgres is on `15432` and Redis on `16379` from `../base`.
- PBMS expects Bridge at `http://host.docker.internal:18002`.
- `./run-stack.sh up` refuses to start if a host port matches another localstack stack.
- Bridge Celery resolves financial addresses through SPAR mapper and pays through the example bank.
- First start migrates Bridge, SPAR, and example bank schemas. `up` waits until seed finishes, then prints the URLs.
