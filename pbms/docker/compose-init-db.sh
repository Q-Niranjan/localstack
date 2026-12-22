#!/bin/bash
set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    CREATE USER pbmsuser WITH PASSWORD '${PBMS_DB_PASSWORD}' CREATEDB;
    CREATE DATABASE pbmsdb OWNER pbmsuser;

    CREATE DATABASE bgtaskdb OWNER postgres;
EOSQL
