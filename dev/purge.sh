#!/bin/bash

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

docker compose down --remove-orphans --rmi local || true
docker image rm -f gradeup-redis gradeup-keycloak gradeup-nginx >/dev/null 2>&1 || true
