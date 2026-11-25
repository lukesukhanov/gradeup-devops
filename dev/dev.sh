#!/usr/bin/env bash
#
# Управление локальной инфраструктурой GradeUp.
#
#   ./dev.sh up [service...]      поднять/обновить стек (по умолчанию — весь)
#   ./dev.sh down                 остановить контейнеры, данные сохранить
#   ./dev.sh reset [--hard]       снести образы и контейнеры, затем поднять заново
#   ./dev.sh init                 применить init-скрипты БД и проверить realm
#   ./dev.sh init-db              применить init-скрипты БД
#   ./dev.sh cert                 перевыпустить самоподписанный сертификат
#   ./dev.sh restart [service...] перезапустить контейнеры
#   ./dev.sh logs [service...]    смотреть логи
#   ./dev.sh ps                   статус контейнеров
#
# Переменные окружения: SITE_URL (по умолчанию https://gradeup1.ru).

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

SITE_URL="${SITE_URL:-https://gradeup1.ru}"
SITE_URL="${SITE_URL%/}"

# Хост без схемы и порта — для CN/SAN сертификата.
site_hostport="${SITE_URL#*://}"
SITE_HOST="${site_hostport%%/*}"
SITE_HOST="${SITE_HOST%%:*}"

TLS_DIR="tls"
TLS_CERT="$TLS_DIR/gradeup1_ru.crt"
TLS_KEY="$TLS_DIR/gradeup1_ru.key"

log() { printf '\033[1;34m[dev]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[dev]\033[0m %s\n' "$*" >&2; }
die() {
  printf '\033[1;31m[dev]\033[0m %s\n' "$*" >&2
  exit 1
}

compose() { docker compose "$@"; }

ensure_configs() {
  if [[ ! -f keycloak/keycloak.conf ]]; then
    sed 's/<index>/3/g' keycloak/keycloak.conf.sample >keycloak/keycloak.conf
    log "создан keycloak/keycloak.conf из sample (index=3)"
  fi

  if [[ ! -f redis/redis.conf ]]; then
    cp redis/redis.conf.sample redis/redis.conf
    log "создан redis/redis.conf из sample"
  fi

  if [[ ! -f redis/users.acl ]]; then
    cp redis/users.acl.sample redis/users.acl
    log "создан redis/users.acl из sample"
  fi
}

ensure_volume() {
  if ! docker volume inspect gradeup-postgres-data >/dev/null 2>&1; then
    docker volume create gradeup-postgres-data >/dev/null
    log "создан volume gradeup-postgres-data"
  fi
}

make_cert() {
  mkdir -p "$TLS_DIR"
  openssl req \
    -x509 \
    -newkey rsa:4096 \
    -sha256 \
    -days 99999 \
    -nodes \
    -keyout "$TLS_KEY" \
    -out "$TLS_CERT" \
    -subj "/CN=$SITE_HOST" \
    -addext "subjectAltName = DNS:$SITE_HOST"
  log "сертификат перевыпущен: $TLS_CERT (CN=$SITE_HOST)"
}

ensure_tls() {
  if [[ ! -s "$TLS_CERT" || ! -s "$TLS_KEY" ]]; then
    make_cert
    return
  fi

  # Сертификат мог остаться от прежнего домена — сверяем SAN с SITE_HOST.
  if ! openssl x509 -in "$TLS_CERT" -noout -checkhost "$SITE_HOST" 2>/dev/null | grep -q "does match"; then
    warn "сертификат не покрывает $SITE_HOST, перевыпускаю"
    make_cert
  fi
}

ensure_prereqs() {
  ensure_configs
  ensure_tls
  ensure_volume

  if ! grep -q "server_name $SITE_HOST;" nginx/nginx.conf; then
    warn "nginx.conf: server_name не совпадает с SITE_HOST=$SITE_HOST"
  fi

  if [[ -f keycloak/import/gradeup-realm.json ]] &&
    ! grep -q "$SITE_URL/api/v1/oidc/callback" keycloak/import/gradeup-realm.json; then
    warn "realm JSON не содержит redirect $SITE_URL/api/v1/oidc/callback: поправьте файл и пересоздайте Keycloak"
  fi
}

init_db() {
  local file
  for file in postgres/init/*.sql; do
    docker exec -i gradeup-postgres \
      psql -q -v ON_ERROR_STOP=1 -p 35432 -U postgres -d postgres <"$file"
  done
  log "базы и роли Postgres применены"
}

ensure_realm() {
  local i
  for i in $(seq 1 30); do
    if curl --noproxy '*' -fsS http://127.0.0.1:38080/realms/gradeup >/dev/null 2>&1; then
      return
    fi
    sleep 1
  done
  die "realm gradeup не импортирован: проверьте keycloak/import/gradeup-realm.json и логи gradeup-keycloak"
}

up_all() {
  local -a services
  mapfile -t services < <(compose config --services | grep -vx gradeup-minio-init)

  compose up -d --build --wait "${services[@]}"
  # Одноразовый job: --wait считает его упавшим, поэтому запускаем отдельно.
  compose up -d gradeup-minio-init

  ensure_realm
  init_db
}

cmd_up() {
  ensure_prereqs
  if (($#)); then
    compose up -d --build "$@"
  else
    up_all
  fi
}

cmd_init() {
  ensure_prereqs
  compose up -d --wait gradeup-postgres gradeup-keycloak
  init_db
  ensure_realm
}

cmd_init_db() {
  ensure_prereqs
  compose up -d --wait gradeup-postgres
  init_db
}

cmd_down() {
  compose down
}

cmd_reset() {
  local hard=false
  if [[ "${1:-}" == "--hard" ]]; then
    hard=true
  fi

  ./purge.sh

  if [[ "$hard" == true ]]; then
    docker volume rm gradeup-postgres-data >/dev/null 2>&1 || true
    rm -rf minio-data || warn "не удалось удалить minio-data (возможно, нужен sudo)"
    log "удалены данные Postgres и MinIO"
  fi

  cmd_up
}

cmd_cert() {
  make_cert
  if compose ps --status running gradeup-nginx 2>/dev/null | grep -q gradeup-nginx; then
    compose restart gradeup-nginx >/dev/null
    log "nginx перезапущен"
  fi
}

cmd_restart() {
  compose restart "$@"
}

cmd_logs() {
  compose logs -f --tail=200 "$@"
}

cmd_ps() {
  compose ps
}

usage() {
  sed -n '3,15p' "$0" | sed 's/^# \{0,1\}//'
}

case "${1:-}" in
  up)
    shift
    cmd_up "$@"
    ;;
  down)
    cmd_down
    ;;
  reset)
    shift
    cmd_reset "$@"
    ;;
  init)
    cmd_init
    ;;
  init-db)
    cmd_init_db
    ;;
  cert)
    cmd_cert
    ;;
  restart)
    shift
    cmd_restart "$@"
    ;;
  logs)
    shift
    cmd_logs "$@"
    ;;
  ps)
    cmd_ps
    ;;
  help | -h | --help)
    usage
    ;;
  *)
    usage
    die "неизвестная команда: ${1:-}"
    ;;
esac
