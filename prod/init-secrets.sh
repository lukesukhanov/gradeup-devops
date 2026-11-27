#!/usr/bin/env bash

# Переменные окружения:
#   SMTP_NO_REPLY_PASSWORD - пароль от почтового ящика no-reply.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

ENV_DIR="/etc/gradeup/env"
ENV_FILE="$ENV_DIR/.env"
KEYCLOAK_REALM_FILE="keycloak/import/gradeup-realm.json"
KEYCLOAK_REALM_TEMPLATE="keycloak/realm/gradeup-realm.template.json"
REDIS_ACL_FILE="redis/users.acl"
REDIS_ACL_TEMPLATE="redis/users.acl.template"

die() { printf '\033[1;31m[secrets]\033[0m %s\n' "$*" >&2; exit 1; }
gen() { openssl rand -hex 24; }
log() { printf '\033[1;32m[secrets]\033[0m %s\n' "$*"; }

render_redis_acl() {
  sed -e "s#__REDIS_ADMIN_PASSWORD__#${REDIS_ADMIN_PASSWORD}#g" \
    -e "s#__REDIS_GRADEUP_AUTH_PASSWORD__#${REDIS_GRADEUP_AUTH_PASSWORD}#g" \
    -e "s#__REDIS_GRADEUP_WEB_BFF_PASSWORD__#${REDIS_GRADEUP_WEB_BFF_PASSWORD}#g" \
    -e "s#__REDIS_HEALTHCHECKER_PASSWORD__#${REDIS_HEALTHCHECKER_PASSWORD}#g" \
    "$REDIS_ACL_TEMPLATE" >"$REDIS_ACL_FILE"
  chmod 644 "$REDIS_ACL_FILE"
}

[[ ${EUID} -eq 0 ]] || die "Нужно запускать под root"
[[ -f "$KEYCLOAK_REALM_TEMPLATE" ]] || die "Не найден $KEYCLOAK_REALM_TEMPLATE"

if [[ -f "$ENV_FILE" ]]; then
  die "$ENV_FILE уже существует; удали его вручную, если хочешь пересоздать секреты"
fi

: "${SMTP_NO_REPLY_PASSWORD:?Задай SMTP_NO_REPLY_PASSWORD — пароль ящика no-reply@gradeup1.ru}"

[[ "$SMTP_NO_REPLY_PASSWORD" =~ ^[A-Za-z0-9._~-]+$ ]] ||
  die "SMTP_NO_REPLY_PASSWORD: допустимы только A-Z, a-z, 0-9, . _ ~ -"

umask 077
mkdir -p "$ENV_DIR"

GRADEUP_LEARNING_POSTGRES_PASSWORD="$(gen)"
KEYCLOAK_ADMIN_PASSWORD="$(gen)"
KEYCLOAK_POSTGRES_PASSWORD="$(gen)"
MINIO_ROOT_PASSWORD="$(gen)"
OIDC_CLIENT_SECRET="$(gen)"
POSTGRES_PASSWORD="$(gen)"
REDIS_ADMIN_PASSWORD="$(gen)"
REDIS_GRADEUP_AUTH_PASSWORD="$(gen)"
REDIS_GRADEUP_WEB_BFF_PASSWORD="$(gen)"
REDIS_HEALTHCHECKER_PASSWORD="$(gen)"

log "Создаю $ENV_FILE"
cat >"$ENV_FILE" <<EOF
GRADEUP_LEARNING_POSTGRES_PASSWORD=$GRADEUP_LEARNING_POSTGRES_PASSWORD
KEYCLOAK_ADMIN_PASSWORD=$KEYCLOAK_ADMIN_PASSWORD
KEYCLOAK_ADMIN_USERNAME=admin
KEYCLOAK_POSTGRES_PASSWORD=$KEYCLOAK_POSTGRES_PASSWORD
MINIO_ROOT_PASSWORD=$MINIO_ROOT_PASSWORD
MINIO_ROOT_USER=gradeup
OIDC_CLIENT_SECRET=$OIDC_CLIENT_SECRET
POSTGRES_USER=postgres
POSTGRES_PASSWORD=$POSTGRES_PASSWORD
REDIS_ADMIN_PASSWORD=$REDIS_ADMIN_PASSWORD
REDIS_GRADEUP_AUTH_PASSWORD=$REDIS_GRADEUP_AUTH_PASSWORD
REDIS_GRADEUP_WEB_BFF_PASSWORD=$REDIS_GRADEUP_WEB_BFF_PASSWORD
REDIS_HEALTHCHECKER_PASSWORD=$REDIS_HEALTHCHECKER_PASSWORD
SMTP_NO_REPLY_PASSWORD=$SMTP_NO_REPLY_PASSWORD
EOF

log "Создаю env-файлы приложений"
cat >"$ENV_DIR/auth.env" <<EOF
ALLOWED_BASE_URLS_FOR_USER_REDIRECT=https://gradeup1.ru:443
DEFAULT_USER_REDIRECT_URL=https://gradeup1.ru/login
OIDC_CLIENT_ID=gradeup_auth
OIDC_CLIENT_REDIRECT_URL=https://gradeup1.ru/api/v1/oidc/callback
OIDC_CLIENT_SECRET=$OIDC_CLIENT_SECRET
OIDC_PROVIDER_AUTHORIZATION_ENDPOINT=/realms/gradeup/protocol/openid-connect/auth
OIDC_PROVIDER_BASE_URL=https://gradeup1.ru
OIDC_PROVIDER_ISSUER=https://gradeup1.ru/realms/gradeup
OIDC_PROVIDER_JWKS_ENDPOINT=/realms/gradeup/protocol/openid-connect/certs
OIDC_PROVIDER_REVOKE_TOKEN_ENDPOINT=/realms/gradeup/protocol/openid-connect/revoke
OIDC_PROVIDER_TOKEN_ENDPOINT=/realms/gradeup/protocol/openid-connect/token
REDIS_DB_INDEX=0
REDIS_HOST=127.0.0.1
REDIS_LOGIN=gradeup_auth
REDIS_PASSWORD=$REDIS_GRADEUP_AUTH_PASSWORD
REDIS_PORT=6379
SERVER_PORT=30100
EOF

cat >"$ENV_DIR/gradeup-learning.env" <<EOF
HIKARI_MAX_POOL_SIZE=13
OAUTH_ISSUER_URI=https://gradeup1.ru/realms/gradeup
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_USERNAME=gradeup_learning
POSTGRES_PASSWORD=$GRADEUP_LEARNING_POSTGRES_PASSWORD
SERVER_PORT=30001
EOF

cat >"$ENV_DIR/web-bff.env" <<EOF
API_URL=http://127.0.0.1:30001
REDIS_DB_INDEX=0
REDIS_HOST=127.0.0.1
REDIS_LOGIN=gradeup_web_bff
REDIS_PASSWORD=$REDIS_GRADEUP_WEB_BFF_PASSWORD
REDIS_PORT=6379
SERVER_PORT=30101
TRUSTED_PROXIES='127\.0\.0\.1|0:0:0:0:0:0:0:1'
EOF

chmod 600 "$ENV_FILE" "$ENV_DIR/auth.env" "$ENV_DIR/gradeup-learning.env" "$ENV_DIR/web-bff.env"

log "Рендерю реалм для Keycloak"
mkdir -p keycloak/import
chmod 755 keycloak/import
sed -e "s#__OIDC_CLIENT_SECRET__#${OIDC_CLIENT_SECRET}#g" \
  -e "s#__SMTP_NO_REPLY_PASSWORD__#${SMTP_NO_REPLY_PASSWORD}#g" \
  "$KEYCLOAK_REALM_TEMPLATE" >"$KEYCLOAK_REALM_FILE"
chmod 644 "$KEYCLOAK_REALM_FILE"

log "Рендерю Redis ACL"
render_redis_acl

log "Готово"
