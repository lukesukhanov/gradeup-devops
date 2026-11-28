# gradeup-devops

Инфраструктура GradeUp на Docker Compose: два независимых контура — `dev/` и `prod/`.
Приложения (`gradeup-ui`, `auth`, `web-bff`, `gradeup-learning`) запускаются на хосте и в
compose не входят.

## Контуры

| | `dev/` | `prod/` |
|---|---|---|
| Назначение | Локальная разработка | Боевой сервер |
| Сеть | `network_mode: host` | bridge + опубликованные порты |
| Приложения | На хосте | systemd |
| nginx | Контейнер | Пакет на хосте |
| TLS | Самоподписанный сертификат | Let's Encrypt |
| Секреты | Dev-значения в compose/конфигах | `/etc/gradeup/env`, в git нет |

В обоих контурах используется project name `gradeup` и одинаковые имена контейнеров/volume.
Поэтому **`dev/deploy.sh` нельзя запускать на боевом сервере**: он может заменить боевые
контейнеры. Данные он сам не удаляет, для очистки есть `dev/purge.sh`.

## Dev: быстрый старт

```bash
echo '127.0.0.1 dev.gradeup1.ru' | sudo tee -a /etc/hosts
cd dev
./deploy.sh
```

`deploy.sh`:

- создаёт недостающие конфиги из `.sample`, TLS-сертификат, truststore и volume Postgres;
- поднимает Postgres, Redis, Keycloak, MinIO и nginx;
- запускает инициализацию MinIO и Keycloak;
- применяет `postgres/init/*.sql` и проверяет импорт realm.

Данные БД, MinIO и `tls/` при обычном запуске сохраняются. Полная очистка:

```bash
./purge.sh
./deploy.sh
```

`purge.sh` удаляет контейнеры, volume Postgres, `minio-data` и `tls/`; образы остаются.

## Dev: сервисы и порты

Все сервисы слушают `127.0.0.1`; наружу открывать нужно только `https://dev.gradeup1.ru`.

| Сервис | Порт | Примечание |
|---|---|---|
| nginx | `443` | `/` → UI `34200`, `/api/v1/oidc/` → auth `30100`, остальные `/api/vN/` → BFF `30101`, `/realms/` → Keycloak `38080`. |
| Postgres | `35432` | БД `keycloak` и `gradeup_learning`. |
| Redis | `36379` | ACL-пользователи, персистентность отключена. |
| Keycloak | `38080` | Realm `gradeup`, снаружи через nginx. |
| MinIO | `39000` API, `39001` консоль | Бакет `gradeup` приватный. |
| UI | `34200` | Dev-сервер Angular. |
| auth | `30100` | OIDC и сессии. |
| web-bff | `30101` | API-шлюз. |
| gradeup-learning | `30001` | Бизнес-API, наружу не проксируется. |

Dev-реквизиты и пароли лежат в `dev/compose.yaml`, `dev/redis/*.sample` и
`dev/keycloak/import/gradeup-realm.json`; в README они не дублируются.

## Dev: запуск приложений

```bash
(cd shared && ./gradlew publishToMavenLocal)
(cd auth && ./gradlew :shared:publishToMavenLocal)

source gradeup-devops/dev/tls/.env

cd auth && SPRING_PROFILES_ACTIVE=dev ./gradlew --no-daemon :app:bootRun
cd web-bff && SPRING_PROFILES_ACTIVE=dev ./gradlew --no-daemon :app:bootRun
cd gradeup-learning && SPRING_PROFILES_ACTIVE=dev ./gradlew --no-daemon :app:bootRun
cd gradeup-ui && npm start
```

`--no-daemon` нужен, чтобы запущенный Gradle daemon не проигнорировал `JAVA_TOOL_OPTIONS` с
доверием dev-сертификату.

## Dev: конфиги и realm

- `nginx/nginx.conf`, `redis/redis.conf`, `redis/users.acl` монтируются в контейнеры.
  После правки достаточно `./deploy.sh`: он перезапускает nginx и Redis.
- `redis/redis.conf`, `redis/users.acl`, `tls/` и `minio-data/` gitignored; `deploy.sh`
  создаёт их из sample, существующие файлы не перезаписывает.
- Realm — декларативный `keycloak/import/gradeup-realm.json`, импортируется только на чистой
  БД. После правки JSON на существующей БД нужен `purge.sh` (данные удалятся) или ручная
  правка через админку.
- Новый сервис БД — отдельный идемпотентный `postgres/init/NN-<service>.sql`.

## Prod: релиз

Порядок релиза — только `prod/deploy-info`. Кратко:

1. Опубликовать `shared` и `auth/shared` в `mavenLocal`.
2. Собрать `:app:bootJar` для auth, web-bff и gradeup-learning (не `build`).
3. Собрать UI: `npm ci && npm run build`.
4. Скопировать скрипты в `/opt/gradeup/scripts`, jar-файлы в `/opt/gradeup/app`,
   статику в `/var/www/gradeup1.ru`.
5. На сервере запустить `prod/deploy.sh`.

Первичная установка: `bootstrap.sh` (Ubuntu 24.04) → `init-secrets.sh` →
`nginx/setup.sh` → `deploy.sh`. `init-secrets.sh` создаёт `/etc/gradeup/env/*.env` и
рендерит realm; повторно запускать его нельзя без ручного удаления `.env`.

`prod/deploy.sh` требует root, наличия jar-файлов и статики, рендерит realm и Redis ACL,
устанавливает systemd-юниты, применяет firewall, поднимает инфраструктуру, ждёт импорт realm,
перезапускает приложения и перезагружает nginx.

## Prod: особенности

- `prod/compose.yaml` публикует порты на `0.0.0.0`; доступ ограничивает `firewall.sh` через
  `DOCKER-USER`. Порты: Postgres `5432`, Redis `6379`, Keycloak `8080`, MinIO `9000/9001`.
- `ALLOWED_IP` захардкожен в `firewall.sh` и в allow-правилах nginx для `/admin/` и
  `/realms/master/`; менять нужно оба места.
- `prod/postgres/init/*.sh` выполняются только при пустом volume; на существующей БД новый
  скрипт нужно запускать вручную.
- `prod/deploy.sh` не применяет изменения realm к существующей БД: нужен purge или ручная
  правка через админку.
- Приложения в systemd работают от `root`; секреты — в `/etc/gradeup/env` с правами `600`.

## Проверка

```bash
bash -n dev/*.sh dev/keycloak/init-master-admin.sh prod/*.sh prod/nginx/setup.sh prod/postgres/init/*.sh
(cd dev && docker compose config -q)
curl -k https://dev.gradeup1.ru/healthz   # ожидается ok
```

В `prod/` команда `docker compose config` без `--env-file /etc/gradeup/env/.env` падает на
обязательных переменных — это нормально вне сервера. CI, тестов и линтеров в репозитории нет.

## Связанные репозитории

- [`shared`](../shared/README.md)
- [`auth`](../auth/README.md)
- [`web-bff`](../web-bff/README.md)
- [`gradeup-learning`](../gradeup-learning/README.md)
- [`gradeup-ui`](../gradeup-ui/README.md)
