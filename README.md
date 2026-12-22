# OpenG2P localstack

Run the OpenG2P stack locally to explore its features, or contribute to the project using this repo.

Local Docker stacks for OpenG2P. Each product can start on its own.

```
base/                         shared Postgres and Redis
registry/                     registry, IAM, Keycloak, Master Data
pbms/                         PBMS Odoo and staff API
bridge-spar-examplebank/      Bridge, SPAR, example bank
clean.sh                      stop and remove every localstack container and volume
```

`base` starts Postgres and Redis only. Each product `up` starts base if needed, creates that product's databases if missing, then starts its own services.

Any stack can start first:

```bash
cd base && ./run-stack.sh up
cd registry && ./run-stack.sh up
cd pbms && ./run-stack.sh up
cd bridge-spar-examplebank && ./run-stack.sh up
```

| Command | Meaning |
|---------|---------|
| `up` | start |
| `down` | stop containers; keep containers and data |
| `reset` | remove that stack's containers and data |
| `./clean.sh` | remove every localstack container and volume |

## Readmes

| Folder | Readme |
|--------|--------|
| base | [base/README.md](base/README.md) |
| registry | [registry/README.md](registry/README.md) |
| pbms | [pbms/README.md](pbms/README.md) |
| bridge-spar-examplebank | [bridge-spar-examplebank/README.md](bridge-spar-examplebank/README.md) |
