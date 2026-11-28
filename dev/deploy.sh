#!/usr/bin/env bash

# Переменные окружения: SITE_URL (по умолчанию https://dev.gradeup1.ru).

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

SITE_URL="${SITE_URL:-https://dev.gradeup1.ru}"
SITE_URL="${SITE_URL%/}"
site_hostport="${SITE_URL#*://}"
SITE_HOST="${site_hostport%%/*}"
SITE_HOST="${SITE_HOST%%:*}"
TLS_DIR="tls"
TLS_APPS_ENV="$TLS_DIR/apps.env"
TLS_CERT="$TLS_DIR/dev_gradeup1_ru.crt"
TLS_KEY="$TLS_DIR/dev_gradeup1_ru.key"
TLS_TRUSTSTORE="$TLS_DIR/dev_gradeup1_ru.p12"

die() {
  printf '\033[1;31m[rebuild]\033[0m %s\n' "$*" >&2
  exit 1
}

compose() { docker compose "$@"; }

ensure_configs() {
  if [[ ! -f redis/redis.conf ]]; then
    cp redis/redis.conf.sample redis/redis.conf
  fi

  if [[ ! -f redis/users.acl ]]; then
    cp redis/users.acl.sample redis/users.acl
  fi
}

ensure_volume() {
  if ! docker volume inspect gradeup-postgres-data >/dev/null 2>&1; then
    docker volume create gradeup-postgres-data >/dev/null
    return
  fi

  local version
  version="$(
    docker run --rm \
      -v gradeup-postgres-data:/var/lib/postgresql \
      --entrypoint sh \
      postgres:19.0 \
      -c 'cat /var/lib/postgresql/19/docker/PG_VERSION 2>/dev/null ||
          cat /var/lib/postgresql/18/docker/PG_VERSION 2>/dev/null ||
          true'
  )"

  if [[ -n "$version" && "$version" != "19" ]]; then
    die "volume gradeup-postgres-data создан Postgres $version; выполни ./purge.sh"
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
}

ensure_tls() {
  if [[ ! -s "$TLS_CERT" || ! -s "$TLS_KEY" ]]; then
    make_cert
    return
  fi

  if ! openssl x509 -in "$TLS_CERT" -noout -checkhost "$SITE_HOST" 2>/dev/null | grep -q "does match"; then
    make_cert
  fi
}

ensure_truststore() {
  command -v keytool >/dev/null 2>&1 || die "Не найден keytool; установи JDK"

  rm -f "$TLS_TRUSTSTORE"
  keytool -importcert -noprompt -alias gradeup-dev \
    -file "$TLS_CERT" \
    -keystore "$TLS_TRUSTSTORE" \
    -storetype PKCS12 \
    -storepass changeit >/dev/null 2>&1

  cat >"$TLS_APPS_ENV" <<EOF
JAVA_TOOL_OPTIONS=-Djavax.net.ssl.trustStore=$PWD/$TLS_TRUSTSTORE -Djavax.net.ssl.trustStorePassword=changeit
EOF

  chmod 644 "$TLS_TRUSTSTORE" "$TLS_APPS_ENV"
}

ensure_prereqs() {
  ensure_configs
  ensure_tls
  ensure_truststore
  ensure_volume
}

init_db() {
  local file
  for file in postgres/init/*.sql; do
    docker exec -i gradeup-postgres \
      psql -q -v ON_ERROR_STOP=1 -p 35432 -U postgres -d postgres <"$file"
  done
}

init_master_admin() {
  ./keycloak/init-master-admin.sh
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

main() {
  ensure_prereqs
  compose up -d --wait \
    gradeup-postgres gradeup-redis gradeup-keycloak gradeup-minio gradeup-nginx
  compose restart gradeup-nginx gradeup-redis
  compose run --rm gradeup-minio-init
  init_master_admin
  init_db
  ensure_realm
}

main
