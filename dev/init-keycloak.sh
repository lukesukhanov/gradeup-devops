#!/bin/bash

set -euo pipefail

SITE_URL="${SITE_URL:-https://gradeup1.ru}"
SITE_URL="${SITE_URL%/}"
KC_SERVER="http://127.0.0.1:38080"

log() { printf '\033[1;34m[keycloak]\033[0m %s\n' "$*"; }

for _ in $(seq 1 60); do
  curl --noproxy '*' -fsS "$KC_SERVER/realms/master" >/dev/null 2>&1 && break
  sleep 1
done

if ! curl --noproxy '*' -fsS "$KC_SERVER/realms/master" >/dev/null 2>&1; then
  echo "Keycloak не отвечает на $KC_SERVER" >&2
  exit 1
fi

if curl --noproxy '*' -fsS "$KC_SERVER/realms/gradeup" >/dev/null 2>&1; then
  log "realm gradeup уже существует: обновляю URL клиента gradeup_auth"
  docker exec -i -e SITE_URL="$SITE_URL" gradeup-keycloak sh <<'EOF'
set -e
K=/opt/keycloak/bin/kcadm.sh
$K config credentials \
  --server http://127.0.0.1:38080 \
  --realm master \
  --user master_admin \
  --password 12345678
CLIENT_ID=$($K get clients \
  -r gradeup \
  --format csv \
  --noquotes \
  --fields id,clientId \
  | grep "gradeup_auth" \
  | cut -d',' -f1)
$K update clients/$CLIENT_ID \
  -r gradeup \
  -s "webOrigins=[\"$SITE_URL\"]" \
  -s "redirectUris=[\"$SITE_URL/api/v1/oidc/callback\"]"
EOF
  log "URL клиента gradeup_auth обновлены: $SITE_URL"
  exit 0
fi

# Создание админа на master реалме.
docker exec -i gradeup-keycloak sh <<'EOF'
/opt/keycloak/bin/kcadm.sh config credentials \
  --server http://127.0.0.1:38080 \
  --realm master \
  --user temp_admin \
  --password 12345678 \
&& /opt/keycloak/bin/kcadm.sh create groups \
  -r master \
  -s name=admins \
&& ADMINS_GROUP_ID=$( \
  /opt/keycloak/bin/kcadm.sh get groups \
    -r master \
    -q search=admins \
    -q exact=true \
    --format csv \
    --noquotes \
    --fields id \
) \
&& /opt/keycloak/bin/kcadm.sh add-roles \
  -r master \
  --gid $ADMINS_GROUP_ID \
  --rolename admin \
&& /opt/keycloak/bin/kcadm.sh create users \
  -r master \
  -s username=master_admin \
  -s enabled=true \
  -s firstName=Admin \
  -s lastName=Master \
  -s email=masteradmin@test.com \
  -s emailVerified=true \
&& /opt/keycloak/bin/kcadm.sh set-password \
  -r master \
  --username master_admin \
  --new-password 12345678 \
&& MASTER_ADMIN_USER_ID=$( \
  /opt/keycloak/bin/kcadm.sh get users \
    -r master \
    -q username=master_admin \
    -q exact=true \
    --format csv \
    --noquotes \
    --fields id \
) \
&& /opt/keycloak/bin/kcadm.sh update users/$MASTER_ADMIN_USER_ID/groups/$ADMINS_GROUP_ID \
  -r master \
  --no-merge \
&& /opt/keycloak/bin/kcadm.sh config credentials \
  --server http://127.0.0.1:38080 \
  --realm master \
  --user master_admin \
  --password 12345678 \
&& TEMP_ADMIN_USER_ID=$( \
  /opt/keycloak/bin/kcadm.sh get users \
    -r master \
    -q username=temp_admin \
    -q exact=true \
    --format csv \
    --noquotes \
    --fields id \
) \
&& /opt/keycloak/bin/kcadm.sh delete users/$TEMP_ADMIN_USER_ID -r master
EOF

# Создание реалма gradeup и админа на этом реалме.
docker exec -i gradeup-keycloak sh <<'EOF'
/opt/keycloak/bin/kcadm.sh config credentials \
  --server http://127.0.0.1:38080 \
  --realm master \
  --user master_admin \
  --password 12345678 \
&& /opt/keycloak/bin/kcadm.sh create realms \
  -r master \
  -s realm=gradeup \
  -s enabled=true \
  -s offlineSessionMaxLifespanEnabled=true \
  -s offlineSessionMaxLifespan=2678400 \
&& /opt/keycloak/bin/kcadm.sh create groups \
  -r gradeup \
  -s name=admins \
&& GRADEUP_ADMINS_GROUP_ID=$( \
  /opt/keycloak/bin/kcadm.sh get groups \
    -r gradeup \
    -q search=admins \
    -q exact=true \
    --format csv \
    --noquotes \
    --fields id \
) \
&& /opt/keycloak/bin/kcadm.sh add-roles \
  -r gradeup \
  --gid $GRADEUP_ADMINS_GROUP_ID \
  --cclientid realm-management \
  --rolename realm-admin \
&& /opt/keycloak/bin/kcadm.sh create users \
  -r gradeup \
  -s username=gradeup_admin \
  -s enabled=true \
  -s firstName=Admin \
  -s lastName=Gradeup \
  -s email=gradeupadmin@test.com \
  -s emailVerified=true \
&& /opt/keycloak/bin/kcadm.sh set-password \
  -r gradeup \
  --username gradeup_admin \
  --new-password 12345678 \
&& GRADEUP_ADMIN_USER_ID=$( \
  /opt/keycloak/bin/kcadm.sh get users \
    -r gradeup \
    -q username=gradeup_admin \
    -q exact=true \
    --format csv \
    --noquotes \
    --fields id \
) \
&& /opt/keycloak/bin/kcadm.sh update users/$GRADEUP_ADMIN_USER_ID/groups/$GRADEUP_ADMINS_GROUP_ID \
  -r gradeup \
  --no-merge
EOF

# Создание клиента gradeup_auth на реалме gradeup.
docker exec -i -e SITE_URL="$SITE_URL" gradeup-keycloak sh <<'EOF'
/opt/keycloak/bin/kcadm.sh config credentials \
  --server http://127.0.0.1:38080 \
  --realm gradeup \
  --user gradeup_admin \
  --password 12345678 \
&& /opt/keycloak/bin/kcadm.sh create client-scopes \
  -r gradeup \
  -s name=gradeup_audience \
  -s protocol=openid-connect \
  -s 'attributes."display.on.consent.screen"=false' \
  -s 'attributes."include.in.token.scope"=false' \
  -s 'attributes."is.included.in.oidc.discovery.metadata"=false' \
&& GRADEUP_AUDIENCE_CLIENT_SCOPE_ID=$( \
  /opt/keycloak/bin/kcadm.sh get client-scopes \
    -r gradeup \
    --format csv \
    --noquotes \
    --fields id,name \
  | grep "gradeup_audience" \
  | cut -d',' -f1 \
) \
&& /opt/keycloak/bin/kcadm.sh create client-scopes/$GRADEUP_AUDIENCE_CLIENT_SCOPE_ID/protocol-mappers/models \
  -r gradeup \
  -s name=gradeup-audience-mapper \
  -s protocol=openid-connect \
  -s protocolMapper=oidc-audience-mapper \
  -s 'config."included.custom.audience"=gradeup' \
  -s 'config."id.token.claim"=false' \
  -s 'config."access.token.claim"=true' \
  -s 'config."lightweight.claim"=false' \
  -s 'config."introspection.token.claim"=false' \
&& /opt/keycloak/bin/kcadm.sh create clients \
  -r gradeup \
  -s clientId=gradeup_auth \
  -s name=gradeup_auth \
  -s publicClient=false \
  -s secret=12345678 \
  -s authorizationServicesEnabled=false \
  -s standardFlowEnabled=true \
  -s implicitFlowEnabled=false \
  -s directAccessGrantsEnabled=false \
  -s serviceAccountsEnabled=false \
  -s consentRequired=false \
  -s frontchannelLogout=false \
  -s "webOrigins=[\"$SITE_URL\"]" \
  -s "redirectUris=[\"$SITE_URL/api/v1/oidc/callback\"]" \
  -s 'attributes."pkce.code.challenge.method"=S256' \
  -s 'attributes."dpop.bound.access.tokens"=false' \
  -s 'attributes."backchannel.logout.url"=http://127.0.0.1:30100/api/v1/oidc/backchannel-logout' \
  -s 'attributes."backchannel.logout.session.required"=true' \
  -s 'attributes."backchannel.logout.revoke.offline.tokens"=true' \
&& GRADEUP_AUTH_CLIENT_ID=$( \
  /opt/keycloak/bin/kcadm.sh get clients \
    -r gradeup \
    --format csv \
    --noquotes \
    --fields id,clientId \
  | grep "gradeup_auth" \
  | cut -d',' -f1 \
) \
&& OFFLINE_ACCESS_CLIENT_SCOPE_ID=$( \
  /opt/keycloak/bin/kcadm.sh get client-scopes \
    -r gradeup \
    --format csv \
    --noquotes \
    --fields id,name \
  | grep "offline_access" \
  | cut -d',' -f1 \
) \
&& /opt/keycloak/bin/kcadm.sh update clients/$GRADEUP_AUTH_CLIENT_ID/default-client-scopes/$OFFLINE_ACCESS_CLIENT_SCOPE_ID \
  -r gradeup \
&& /opt/keycloak/bin/kcadm.sh update clients/$GRADEUP_AUTH_CLIENT_ID/default-client-scopes/$GRADEUP_AUDIENCE_CLIENT_SCOPE_ID \
  -r gradeup

EOF
