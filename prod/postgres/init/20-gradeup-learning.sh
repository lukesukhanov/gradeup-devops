#!/usr/bin/env bash

set -euo pipefail

: "${GRADEUP_LEARNING_POSTGRES_PASSWORD:?GRADEUP_LEARNING_POSTGRES_PASSWORD is required}"
POSTGRES_USER="${POSTGRES_USER:-postgres}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -c "CREATE DATABASE gradeup_learning OWNER postgres CONNECTION LIMIT 50;"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -c "CREATE ROLE gradeup_learning LOGIN CONNECTION LIMIT 50 PASSWORD '${GRADEUP_LEARNING_POSTGRES_PASSWORD}';"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -c "GRANT CREATE ON DATABASE gradeup_learning TO gradeup_learning;"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname gradeup_learning \
  -c "GRANT CREATE, USAGE ON SCHEMA public TO gradeup_learning;"
