#!/bin/bash

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
docker compose down --remove-orphans || true

if docker volume inspect gradeup-postgres-data >/dev/null 2>&1; then
  docker volume rm gradeup-postgres-data >/dev/null
fi

if [[ -d minio-data ]]; then
  docker run --rm --user 0:0 \
    -v "$PWD/minio-data:/data" \
    --entrypoint sh \
    postgres:19.0 \
    -c 'rm -rf /data/* /data/.[!.]* /data/..?*'
fi

rm -rf tls
