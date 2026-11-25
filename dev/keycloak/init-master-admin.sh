#!/bin/bash

#
# Создаёт постоянного master_admin в master realm и удаляет временного
# bootstrap-пользователя temp_admin.
#
# Переменные окружения:
#   KC_CONTAINER           имя контейнера (по умолчанию gradeup-keycloak)
#   KC_SERVER              URL Keycloak (по умолчанию http://127.0.0.1:38080)
#   KC_BOOTSTRAP_USER      временный админ (temp_admin)
#   KC_BOOTSTRAP_PASSWORD  его пароль (12345678)
#   MASTER_ADMIN           постоянный админ (master_admin)
#   MASTER_ADMIN_PASSWORD  его пароль (12345678)

set -euo pipefail
KC_CONTAINER="${KC_CONTAINER:-gradeup-keycloak}"
KC_SERVER="${KC_SERVER:-http://127.0.0.1:38080}"
KC_BOOTSTRAP_USER="${KC_BOOTSTRAP_USER:-temp_admin}"
KC_BOOTSTRAP_PASSWORD="${KC_BOOTSTRAP_PASSWORD:-12345678}"
MASTER_ADMIN="${MASTER_ADMIN:-master_admin}"
MASTER_ADMIN_PASSWORD="${MASTER_ADMIN_PASSWORD:-12345678}"

die() {
  exit 1
}

for _ in $(seq 1 60); do
  curl --noproxy '*' -fsS "$KC_SERVER/realms/master" >/dev/null 2>&1 && break
  sleep 1
done

curl --noproxy '*' -fsS "$KC_SERVER/realms/master" >/dev/null 2>&1 ||
  die "Keycloak не отвечает на $KC_SERVER"

docker exec -i \
  -e KC_SERVER="$KC_SERVER" \
  -e KC_BOOTSTRAP_USER="$KC_BOOTSTRAP_USER" \
  -e KC_BOOTSTRAP_PASSWORD="$KC_BOOTSTRAP_PASSWORD" \
  -e MASTER_ADMIN="$MASTER_ADMIN" \
  -e MASTER_ADMIN_PASSWORD="$MASTER_ADMIN_PASSWORD" \
  "$KC_CONTAINER" sh <<'EOF'
set -e
K=/opt/keycloak/bin/kcadm.sh

find_user_id() {
  "$K" get users \
    -r master \
    -q "username=$1" \
    -q exact=true \
    --format csv \
    --noquotes \
    --fields id |
    tail -n 1
}

if "$K" config credentials \
  --server "$KC_SERVER" \
  --realm master \
  --user "$MASTER_ADMIN" \
  --password "$MASTER_ADMIN_PASSWORD" >/dev/null 2>&1; then
  TEMP_ID=$(find_user_id "$KC_BOOTSTRAP_USER")
  if [ -n "$TEMP_ID" ]; then
    "$K" delete "users/$TEMP_ID" -r master
  fi
  echo "master_admin уже существует"
  exit 0
fi

"$K" config credentials \
  --server "$KC_SERVER" \
  --realm master \
  --user "$KC_BOOTSTRAP_USER" \
  --password "$KC_BOOTSTRAP_PASSWORD"

# Группа admins с ролью admin.
ADMINS_GROUP_ID=$("$K" get groups \
  -r master \
  -q search=admins \
  -q exact=true \
  --format csv \
  --noquotes \
  --fields id |
  tail -n 1)
if [ -z "$ADMINS_GROUP_ID" ]; then
  "$K" create groups -r master -s name=admins
  ADMINS_GROUP_ID=$("$K" get groups \
    -r master \
    -q search=admins \
    -q exact=true \
    --format csv \
    --noquotes \
    --fields id |
    tail -n 1)
fi
"$K" add-roles -r master --gid "$ADMINS_GROUP_ID" --rolename admin || true

# Пользователь master_admin.
MASTER_ID=$(find_user_id "$MASTER_ADMIN")
if [ -z "$MASTER_ID" ]; then
  "$K" create users \
    -r master \
    -s "username=$MASTER_ADMIN" \
    -s enabled=true \
    -s firstName=Admin \
    -s lastName=Master \
    -s email=masteradmin@test.com \
    -s emailVerified=true
  MASTER_ID=$(find_user_id "$MASTER_ADMIN")
fi
"$K" update "users/$MASTER_ID" -r master -s enabled=true
"$K" set-password \
  -r master \
  --username "$MASTER_ADMIN" \
  --new-password "$MASTER_ADMIN_PASSWORD"
"$K" update "users/$MASTER_ID/groups/$ADMINS_GROUP_ID" -r master --no-merge || true

# Проверяем вход master_admin и удаляем temp_admin.
"$K" config credentials \
  --server "$KC_SERVER" \
  --realm master \
  --user "$MASTER_ADMIN" \
  --password "$MASTER_ADMIN_PASSWORD"
TEMP_ID=$(find_user_id "$KC_BOOTSTRAP_USER")
if [ -n "$TEMP_ID" ]; then
  "$K" delete "users/$TEMP_ID" -r master
fi
EOF
