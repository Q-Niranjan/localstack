#!/bin/bash
set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    CREATE USER bridgeuser WITH PASSWORD '${BRIDGE_DB_PASSWORD}' CREATEDB;
    CREATE DATABASE g2pbridgedb OWNER bridgeuser;
    CREATE DATABASE examplebankdb OWNER bridgeuser;

    CREATE USER sparuser WITH PASSWORD '${SPAR_DB_PASSWORD}' CREATEDB;
    CREATE DATABASE spardb OWNER sparuser;
EOSQL
