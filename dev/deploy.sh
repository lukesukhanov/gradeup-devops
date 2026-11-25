#!/bin/bash

./purge.sh

# Redis.
cd redis
docker build -t gradeup-redis .
cd ..

mkdir tls

# Nginx.
openssl req \
  -x509 \
  -newkey rsa:4096 \
  -sha256 \
  -days 99999 \
  -nodes \
  -keyout ./tls/gradeup1_ru.key \
  -out ./tls/gradeup1_ru.crt \
  -subj "/CN=gradeup1.ru" \
  -addext "subjectAltName = DNS:gradeup1.ru"
cp  ./tls/gradeup1_ru.key ./nginx/gradeup1_ru.key
cp  ./tls/gradeup1_ru.crt ./nginx/gradeup1_ru.crt
cd nginx
docker build -t gradeup-nginx .
rm gradeup1_ru.key
rm gradeup1_ru.crt
cd ..

# Keycloak.
cd keycloak
docker build -t gradeup-keycloak .
cd ..

docker volume create gradeup-postgres-data
docker compose up -d --wait gradeup-postgres

# Настройка postgres для keycloak.
docker exec -i gradeup-postgres sh <<'EOF'
psql --port=35432 -U postgres -d postgres -c "CREATE DATABASE keycloak OWNER postgres CONNECTION LIMIT 50;"
psql --port=35432 -U postgres -d keycloak -c "CREATE ROLE keycloak LOGIN CONNECTION LIMIT 10 PASSWORD '12345678';"
psql --port=35432 -U postgres -d keycloak -c "GRANT CREATE ON DATABASE keycloak TO keycloak;"
psql --port=35432 -U postgres -d keycloak -c "GRANT CREATE, USAGE ON SCHEMA public TO keycloak;"
EOF

# Настройка postgres для сервиса gradeup-learning.
docker exec -i gradeup-postgres sh <<'EOF'
psql --port=35432 -U postgres -d postgres -c "CREATE DATABASE gradeup_learning OWNER postgres CONNECTION LIMIT 50;"
psql --port=35432 -U postgres -d gradeup_learning -c "CREATE ROLE gradeup_learning LOGIN CONNECTION LIMIT 50 PASSWORD '12345678';"
psql --port=35432 -U postgres -d gradeup_learning -c "GRANT CREATE ON DATABASE gradeup_learning TO gradeup_learning;"
psql --port=35432 -U postgres -d gradeup_learning -c "GRANT CREATE, USAGE ON SCHEMA public TO gradeup_learning;"
EOF

docker compose up -d
