# localstack base

Shared Postgres, Redis, and helper scripts for `registry`, `pbms`, and `bridge-spar-examplebank`.

```
config/config.json                 shared ports, images, Redis DB indexes
docker-compose/compose.yaml        shared Postgres and Redis
scripts/                           shared helpers
run-stack.sh                       start, stop, or reset shared infra
```

Base starts Postgres and Redis only. Each product creates its own databases if they are missing.

```bash
./run-stack.sh up
./run-stack.sh status
./run-stack.sh down
./run-stack.sh reset
```

Any product stack can start first:

```bash
cd localstack/registry && ./run-stack.sh up
cd localstack/pbms && ./run-stack.sh up
cd localstack/bridge-spar-examplebank && ./run-stack.sh up
```

Each product `up` starts this base if needed, creates that product's databases, then starts its own services.

| File | Role |
|------|------|
| `docker-compose/compose.yaml` | shared Postgres and Redis |
| `config/config.json` | shared ports, images, Redis DB indexes |
| `run-stack.sh` | start, stop, or reset shared infra (`down` stops containers; `reset` removes them and the volume) |
| `scripts/lib.sh` | service modes, image pull, Postgres/Redis helpers |
| `scripts/wait-http.sh` | wait until an HTTP URL returns 200 |
| `scripts/check-ports.sh` | fail if host ports overlap another stack |

| Product | Redis DB |
|---------|----------|
| registry | `0` |
| PBMS | `1` |
| Bridge | `2` |
| example bank | `3` |

`./run-stack.sh down` stops Postgres and Redis and leaves the containers and volume. `./run-stack.sh reset` removes those containers and deletes the shared Postgres volume. Product `reset` drops only that product's databases.

To stop and remove every localstack container and volume:

```bash
cd localstack && ./clean.sh
```
