#!/usr/bin/env bash

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

ENV_FILE="/etc/gradeup/env/.env"

die() { printf '\033[1;31m[deploy]\033[0m %s\n' "$*" >&2; exit 1; }
log() { printf '\033[1;32m[deploy]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[deploy]\033[0m %s\n' "$*" >&2; }

[[ ${EUID} -eq 0 ]] || die "Нужно запускать под root"
[[ -f "$ENV_FILE" ]] || die "Не найден $ENV_FILE. Сначала запустите ./init-secrets.sh"
[[ -f /opt/gradeup/app/auth.jar ]] || die "Не найден /opt/gradeup/app/auth.jar"
[[ -f /opt/gradeup/app/web-bff.jar ]] || die "Не найден /opt/gradeup/app/web-bff.jar"
[[ -f /opt/gradeup/app/gradeup-learning.jar ]] || die "Не найден /opt/gradeup/app/gradeup-learning.jar"
[[ -f /var/www/gradeup1.ru/index.html ]] || die "Не найден /var/www/gradeup1.ru/index.html"

. "$ENV_FILE"

[[ -n "${SMTP_NO_REPLY_PASSWORD:-}" ]] || die "Добавь SMTP_NO_REPLY_PASSWORD в $ENV_FILE"

for name in REDIS_ADMIN_PASSWORD REDIS_GRADEUP_AUTH_PASSWORD REDIS_GRADEUP_WEB_BFF_PASSWORD REDIS_HEALTHCHECKER_PASSWORD; do
  [[ -n "${!name:-}" ]] || die "Добавь $name в $ENV_FILE"
done

log "Рендерю реалм Keycloak"
sed -e "s#__OIDC_CLIENT_SECRET__#${OIDC_CLIENT_SECRET}#g" \
  -e "s#__SMTP_NO_REPLY_PASSWORD__#${SMTP_NO_REPLY_PASSWORD}#g" \
  keycloak/realm/gradeup-realm.template.json \
  >keycloak/import/gradeup-realm.json
rm -f keycloak/import/gradeup-realm.template.json
chmod 644 keycloak/import/gradeup-realm.json

if grep -qE '__OIDC_CLIENT_SECRET__|__SMTP_NO_REPLY_PASSWORD__' \
  keycloak/import/gradeup-realm.json; then
  die "В отрендеренном realm остались неподставленные плейсхолдеры"
fi

log "Рендерю Redis ACL"
sed -e "s#__REDIS_ADMIN_PASSWORD__#${REDIS_ADMIN_PASSWORD}#g" \
  -e "s#__REDIS_GRADEUP_AUTH_PASSWORD__#${REDIS_GRADEUP_AUTH_PASSWORD}#g" \
  -e "s#__REDIS_GRADEUP_WEB_BFF_PASSWORD__#${REDIS_GRADEUP_WEB_BFF_PASSWORD}#g" \
  -e "s#__REDIS_HEALTHCHECKER_PASSWORD__#${REDIS_HEALTHCHECKER_PASSWORD}#g" \
  redis/users.acl.template \
  >redis/users.acl
chmod 644 redis/users.acl

log "Устанавливаю systemd юниты"
install -m 0644 systemd/*.service /etc/systemd/system/
systemctl daemon-reload

log "Применяю firewall для опубликованных портов"
systemctl enable --now gradeup-firewall
systemctl restart gradeup-firewall

log "Поднимаю инфраструктуру"
docker compose --env-file "$ENV_FILE" up -d --wait \
  gradeup-keycloak gradeup-minio gradeup-postgres gradeup-redis

log "Создаю бакет MinIO"
docker compose --env-file "$ENV_FILE" run --rm gradeup-minio-init

log "Жду импорт реалма gradeup"
for _ in $(seq 1 60); do
  if curl --noproxy '*' -fsS -H 'Host: gradeup1.ru' \
    http://127.0.0.1:8080/realms/gradeup >/dev/null 2>&1; then
    break
  fi

  sleep 2
done

curl --noproxy '*' -fsS -H 'Host: gradeup1.ru' \
  http://127.0.0.1:8080/realms/gradeup >/dev/null ||
  die "Реалм gradeup не импортировался; смотри: docker logs gradeup-keycloak --tail 100"

log "Запускаю приложения"
systemctl enable gradeup-auth gradeup-learning gradeup-web-bff
systemctl restart gradeup-auth gradeup-learning gradeup-web-bff

log "Проверяю nginx"
if command -v nginx >/dev/null 2>&1; then
  nginx -t
  systemctl reload nginx
else
  warn "nginx не установлен; запусти nginx/setup.sh"
fi

log "Готово"
