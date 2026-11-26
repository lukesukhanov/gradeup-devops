map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 80;
    listen [::]:80;
    server_name gradeup1.ru;

    location /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }

    location / {
        return 301 https://$host$request_uri;
    }
}

server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name gradeup1.ru;

    ssl_certificate     /etc/letsencrypt/live/gradeup1.ru/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/gradeup1.ru/privkey.pem;
    ssl_prefer_server_ciphers off;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_session_cache shared:SSL:10m;
    ssl_session_timeout 1d;

    client_max_body_size 50m;
    server_tokens off;

    add_header Referrer-Policy strict-origin-when-cross-origin always;
    add_header Strict-Transport-Security "max-age=31536000" always;
    add_header X-Content-Type-Options nosniff always;

    proxy_http_version 1.1;
    proxy_read_timeout 300s;
    proxy_send_timeout 300s;
    proxy_set_header Host $host;
    proxy_set_header Connection $connection_upgrade;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header X-Forwarded-Port $server_port;
    proxy_set_header X-Forwarded-Proto $scheme;

    location = /healthz {
        access_log off;
        return 200 "ok\n";
    }

    location /realms/gradeup/ {
        proxy_pass http://127.0.0.1:8080;
    }

    location /realms/master/ {
        allow 95.25.40.225;
        deny all;
        proxy_pass http://127.0.0.1:8080;
    }

    location /realms/ {
        return 404;
    }

    location /admin/ {
        allow 95.25.40.225;
        deny all;
        proxy_pass http://127.0.0.1:8080;
    }

    # Ресурсы Keycloak нужны и админке, и обычной странице входа.
    location /resources/ {
        proxy_pass http://127.0.0.1:8080;
    }

    location ^~ /api/v1/oidc/ {
        proxy_pass http://127.0.0.1:30100;
    }

    location ~ ^/api/v[0-9]+/ {
        proxy_pass http://127.0.0.1:30101;
        proxy_request_buffering off;
    }

    location / {
        root /var/www/gradeup1.ru;
        try_files $uri $uri/ /index.html;
    }
}
