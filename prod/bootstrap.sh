#!/usr/bin/env bash
#
# Базовая настройка чистого Ubuntu 24.04 под GradeUp.
#
# Запускать под root. Для варианта с отдельным пользователем — после создания gradeup
# и добавления SSH-ключа. Скрипт не отключает вход root и по паролю: это делается вручную
# по README после проверки, что вход под gradeup по ключу и sudo работают.
#
# Использование:
#   sudo bash bootstrap.sh              # пользователь gradeup
#   USER_NAME=root bash bootstrap.sh    # всё под root, без отдельного пользователя
#
# Переменные:
#   USER_NAME        пользователь-администратор (по умолчанию gradeup)
#   TIMEZONE         часовой пояс (по умолчанию Europe/Moscow)
#   SERVER_HOSTNAME  hostname сервера (по умолчанию gradeup-prod)
#   SWAP_SIZE        размер swap-файла (по умолчанию 2G)

set -euo pipefail

USER_NAME="${USER_NAME:-gradeup}"
TIMEZONE="${TIMEZONE:-Europe/Moscow}"
SERVER_HOSTNAME="${SERVER_HOSTNAME:-gradeup-prod}"
SWAP_SIZE="${SWAP_SIZE:-2G}"

log() { printf '\033[1;32m[bootstrap]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[bootstrap]\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m[bootstrap]\033[0m %s\n' "$*" >&2; exit 1; }

[[ ${EUID} -eq 0 ]] || die "запускать под root: sudo bash bootstrap.sh"
[[ -f /etc/os-release ]] || die "не найден /etc/os-release"

# shellcheck disable=SC1091
. /etc/os-release

[[ ${ID:-} == ubuntu ]] || die "скрипт рассчитан на Ubuntu"
[[ ${VERSION_ID:-} == 24.04 ]] || warn "скрипт проверен на Ubuntu 24.04, у тебя ${VERSION_ID:-?}"

id "$USER_NAME" >/dev/null 2>&1 || die "пользователь $USER_NAME не найден; создай его по README"

if [[ "$USER_NAME" == root ]]; then
  log "Режим root: отдельный пользователь и группа docker не используются"
fi

export DEBIAN_FRONTEND=noninteractive

log "Обновление пакетов"
apt-get update
apt-get -y upgrade

log "Установка базовых пакетов"
apt-get install -y \
  curl wget ca-certificates gnupg lsb-release \
  ufw fail2ban unattended-upgrades git jq rsync

log "Часовой пояс и hostname"
timedatectl set-timezone "$TIMEZONE"
timedatectl set-ntp true
hostnamectl set-hostname "$SERVER_HOSTNAME"

log "Swap ${SWAP_SIZE}"
if swapon --show=NAME --noheadings | grep -qx '/swapfile'; then
  log "swap уже включён"
else
  if [[ ! -f /swapfile ]]; then
    fallocate -l "$SWAP_SIZE" /swapfile
    chmod 600 /swapfile
    mkswap /swapfile >/dev/null
  fi
  swapon /swapfile
fi

grep -qE '^[[:space:]]*/swapfile[[:space:]]' /etc/fstab ||
  echo '/swapfile none swap sw 0 0' >>/etc/fstab

printf 'vm.swappiness=10\n' >/etc/sysctl.d/99-gradeup.conf
sysctl --system >/dev/null

log "Firewall"
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw allow 22/tcp >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw --force enable >/dev/null
ufw status verbose

log "Docker"
if ! command -v docker >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  rm -f /etc/apt/keyrings/docker.gpg
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg |
    gpg --dearmor -o /etc/apt/keyrings/docker.gpg
  chmod a+r /etc/apt/keyrings/docker.gpg

  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
    >/etc/apt/sources.list.d/docker.list

  apt-get update
  apt-get install -y \
    docker-ce docker-ce-cli containerd.io \
    docker-buildx-plugin docker-compose-plugin
fi

mkdir -p /etc/docker
if [[ -f /etc/docker/daemon.json ]]; then
  cp /etc/docker/daemon.json "/etc/docker/daemon.json.bak.$(date +%Y%m%d%H%M%S)"
  warn "старый /etc/docker/daemon.json сохранён в бэкап"
fi

cat >/etc/docker/daemon.json <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
EOF

systemctl enable --now docker >/dev/null
systemctl restart docker

if [[ "$USER_NAME" != root ]]; then
  usermod -aG docker "$USER_NAME"
fi

log "Java 25"
if ! java -version 2>&1 | grep -q 'version "25'; then
  install -m 0755 -d /etc/apt/keyrings
  rm -f /etc/apt/keyrings/adoptium.gpg
  wget -qO- https://packages.adoptium.net/artifactory/api/gpg/key/public |
    gpg --dearmor -o /etc/apt/keyrings/adoptium.gpg

  echo "deb [signed-by=/etc/apt/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb ${VERSION_CODENAME} main" \
    >/etc/apt/sources.list.d/adoptium.list

  apt-get update
  apt-get install -y temurin-25-jdk ||
    die "не удалось установить temurin-25-jdk; проверь: apt-cache search temurin"
fi

java -version

log "fail2ban и unattended-upgrades"
cat >/etc/fail2ban/jail.d/gradeup-sshd.local <<'EOF'
[sshd]
enabled = true
backend = systemd
maxretry = 5
findtime = 10m
bantime = 1h
EOF

systemctl enable --now fail2ban >/dev/null 2>&1 || warn "fail2ban не запустился"
systemctl restart fail2ban >/dev/null 2>&1 || warn "fail2ban не перезапустился"
systemctl enable --now unattended-upgrades >/dev/null 2>&1 ||
  warn "unattended-upgrades не запустился"

log "Готово"
if [[ "$USER_NAME" == root ]]; then
  log "Проверь: docker run --rm hello-world && java -version"
else
  log "Перезайди в SSH, чтобы применилась группа docker."
  log "Проверь: docker run --rm hello-world && java -version"
fi
log "SSH-пароль и root-вход НЕ отключены — это отдельный шаг README."

if [[ -f /var/run/reboot-required ]]; then
  warn "Требуется перезагрузка: sudo reboot"
fi
