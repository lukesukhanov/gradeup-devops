#!/usr/bin/env bash

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

CERTBOT_EMAIL=lukesukhanov@gmail.com

log() { printf '\033[1;32m[nginx]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[nginx]\033[0m %s\n' "$*" >&2; exit 1; }

[[ ${EUID} -eq 0 ]] || die "запускать под root"

log "Устанавливаю nginx и certbot"
apt-get update
apt-get install -y nginx certbot

mkdir -p /var/www/certbot /var/www/gradeup1.ru

log "Включаю временный HTTP конфиг"
install -m 0644 sites-available/gradeup1.ru.http /etc/nginx/sites-available/gradeup1.ru
ln -sfn /etc/nginx/sites-available/gradeup1.ru /etc/nginx/sites-enabled/gradeup1.ru
rm -f /etc/nginx/sites-enabled/default

nginx -t
systemctl enable --now nginx
systemctl reload nginx

if [[ ! -f /etc/letsencrypt/live/gradeup1.ru/fullchain.pem ]]; then
  log "Выпускаю сертификат Let's Encrypt"
  certbot_args=(
    certonly
    --agree-tos
    -d gradeup1.ru
    --deploy-hook "systemctl reload nginx"
    --email "$CERTBOT_EMAIL"
    --non-interactive
    -w /var/www/certbot
    --webroot
  )
  certbot "${certbot_args[@]}"
else
  log "Сертификат Let's Encrypt уже существует — пропускаю выпуск"
fi

log "Включаю HTTPS конфиг"
install -m 0644 sites-available/gradeup1.ru /etc/nginx/sites-available/gradeup1.ru
ln -sfn /etc/nginx/sites-available/gradeup1.ru /etc/nginx/sites-enabled/gradeup1.ru

nginx -t
systemctl reload nginx
systemctl enable --now certbot.timer >/dev/null 2>&1 || true

log "Готово"
