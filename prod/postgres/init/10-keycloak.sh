#!/usr/bin/env bash

set -euo pipefail

: "${KEYCLOAK_POSTGRES_PASSWORD:?KEYCLOAK_POSTGRES_PASSWORD is required}"
POSTGRES_USER="${POSTGRES_USER:-postgres}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -c "CREATE DATABASE keycloak OWNER postgres CONNECTION LIMIT 50;"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -c "CREATE ROLE keycloak LOGIN CONNECTION LIMIT 10 PASSWORD '${KEYCLOAK_POSTGRES_PASSWORD}';"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -c "GRANT CREATE ON DATABASE keycloak TO keycloak;"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname keycloak \
  -c "GRANT CREATE, USAGE ON SCHEMA public TO keycloak;"
