#!/usr/bin/env bash

set -euo pipefail

ALLOWED_IP="95.25.40.225"
CHAIN="GRADEUP-INFRA"
PORTS=(5432 6379 8080 9000 9001)

die() { printf '\033[1;31m[firewall]\033[0m %s\n' "$*" >&2; exit 1; }
log() { printf '\033[1;32m[firewall]\033[0m %s\n' "$*"; }

[[ ${EUID} -eq 0 ]] || die "Нужно запускать под root"
command -v iptables >/dev/null 2>&1 || die "Не найден iptables"
iptables -w -N DOCKER-USER 2>/dev/null || true

for port in "${PORTS[@]}"; do
  while iptables -w -D DOCKER-USER -s "$ALLOWED_IP" -p tcp --dport "$port" -j ACCEPT 2>/dev/null; do :; done
  while iptables -w -D DOCKER-USER -p tcp --dport "$port" -j DROP 2>/dev/null; do :; done
done

iptables -w -N "$CHAIN" 2>/dev/null || true
iptables -w -F "$CHAIN"
iptables -w -A "$CHAIN" -s 127.0.0.1 -j ACCEPT
iptables -w -A "$CHAIN" -s 172.16.0.0/12 -j ACCEPT
iptables -w -A "$CHAIN" -s "$ALLOWED_IP" -j ACCEPT

for port in "${PORTS[@]}"; do
  iptables -w -A "$CHAIN" -p tcp --dport "$port" -j DROP
done

iptables -w -A "$CHAIN" -j RETURN

if ! iptables -w -C DOCKER-USER -j "$CHAIN" 2>/dev/null; then
  iptables -w -I DOCKER-USER 1 -j "$CHAIN"
fi

log "Доступ к портам 5432, 6379, 8080, 9000, 9001 разрешён только для $ALLOWED_IP"
