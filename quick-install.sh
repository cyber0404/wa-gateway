#!/usr/bin/env bash
# WA Gateway by Cyber004 - instalasi mudah untuk server STB (Debian/Ubuntu).
# Cara pakai:
#   git clone https://github.com/cyber0404/wa-gateway.git
#   cd wa-gateway
#   sudo bash quick-install.sh
# Jalankan lagi perintah yang sama sesudah "git pull" untuk update.
# Data, sesi WhatsApp, dan .env lama tidak disentuh saat update.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
INSTALL_DIR="${WA_GATEWAY_HOME:-/opt/wa-gateway}"
SERVICE_NAME="wa-gateway"
DEFAULT_PORT="${WA_GATEWAY_PORT:-3200}"
SKIP_SYSTEMD="${WA_SKIP_SYSTEMD:-0}"
SKIP_APT="${WA_SKIP_APT:-0}"
BACKUP_FILE=""
NEW_ADMIN_PASSWORD=""
PORT=""

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

[ -f "$SRC_DIR/server.js" ] && [ -f "$SRC_DIR/package.json" ] \
  || die "Jalankan script ini dari folder hasil clone wa-gateway."

# Butuh root untuk pasang ke /opt dan systemd, kecuali target uji khusus.
if [ "$(id -u)" -ne 0 ] && [ -z "${WA_GATEWAY_HOME:-}" ]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo -E bash "$0" "$@"
  fi
  die "Jalankan dengan sudo: sudo bash quick-install.sh"
fi

# ---------- Paket sistem ----------
if [ "$SKIP_APT" != "1" ]; then
  MISSING=0
  for cmd in curl tar xz python3 make g++ sqlite3; do
    command -v "$cmd" >/dev/null 2>&1 || MISSING=1
  done
  if [ "$MISSING" = "1" ]; then
    command -v apt-get >/dev/null 2>&1 \
      || die "apt-get tidak ditemukan. Script ini untuk Debian/Ubuntu (STB)."
    log "Memasang paket sistem yang dibutuhkan..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y --no-install-recommends \
      ca-certificates curl tar xz-utils git python3 build-essential sqlite3
  fi
fi
for cmd in curl tar; do
  command -v "$cmd" >/dev/null 2>&1 || die "Perintah '$cmd' tidak ditemukan."
done

# ---------- Node.js >= 20 (syarat Baileys) ----------
node_major() {
  command -v node >/dev/null 2>&1 || { echo 0; return; }
  node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0
}
if [ "$(node_major)" -lt 20 ]; then
  [ "$SKIP_APT" = "1" ] && die "Node.js >= 20 tidak ditemukan."
  case "$(uname -m)" in
    aarch64|arm64) NODE_ARCH="arm64" ;;
    x86_64|amd64)  NODE_ARCH="x64" ;;
    armv7l)        NODE_ARCH="armv7l" ;;
    *) die "Arsitektur $(uname -m) tidak didukung installer Node.js otomatis." ;;
  esac
  log "Memasang Node.js 22 LTS resmi untuk $NODE_ARCH..."
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  BASE_URL="https://nodejs.org/dist/latest-v22.x"
  curl -fsSL "$BASE_URL/SHASUMS256.txt" -o "$TMP_DIR/SHASUMS256.txt"
  NODE_FILE="$(awk -v a="linux-$NODE_ARCH.tar.xz" '$2 ~ a"$" {print $2; exit}' "$TMP_DIR/SHASUMS256.txt")"
  [ -n "$NODE_FILE" ] || die "Paket Node.js untuk $NODE_ARCH tidak ditemukan."
  curl -fsSL "$BASE_URL/$NODE_FILE" -o "$TMP_DIR/$NODE_FILE"
  (cd "$TMP_DIR" && grep " $NODE_FILE\$" SHASUMS256.txt | sha256sum -c -)
  NODE_DIR="/usr/local/lib/${NODE_FILE%.tar.xz}"
  mkdir -p /usr/local/lib
  tar -xJf "$TMP_DIR/$NODE_FILE" -C /usr/local/lib
  for bin in node npm npx corepack; do
    ln -sf "$NODE_DIR/bin/$bin" "/usr/local/bin/$bin"
  done
  hash -r
  trap - EXIT
  rm -rf "$TMP_DIR"
fi
[ "$(node_major)" -ge 20 ] || die "Node.js >= 20 gagal dipasang."
NODE_BIN="$(command -v node)"
log "Node.js $(node --version) siap."

USE_SYSTEMD=0
if [ "$SKIP_SYSTEMD" != "1" ] && [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
  USE_SYSTEMD=1
fi

# ---------- User sistem ----------
if [ "$USE_SYSTEMD" = "1" ] && [ "$(id -u)" -eq 0 ] && ! id wa-gateway >/dev/null 2>&1; then
  useradd --system --home-dir "$INSTALL_DIR" --shell /usr/sbin/nologin wa-gateway \
    || useradd --system --home-dir "$INSTALL_DIR" --shell /bin/false wa-gateway
fi

# ---------- Salin aplikasi (backup kode lama dulu) ----------
mkdir -p "$INSTALL_DIR/data/sessions" "$INSTALL_DIR/data/uploads"
if [ -f "$INSTALL_DIR/server.js" ] && [ "$SRC_DIR" != "$INSTALL_DIR" ]; then
  BACKUP_DIR="$(dirname "$INSTALL_DIR")/wa-gateway-backups"
  mkdir -p "$BACKUP_DIR"
  BACKUP_FILE="$BACKUP_DIR/code-$(date +%Y%m%d-%H%M%S).tar.gz"
  tar -czf "$BACKUP_FILE" -C "$INSTALL_DIR" \
    --exclude='./node_modules' --exclude='./data' --exclude='./.env' --exclude='./.git' . \
    || BACKUP_FILE=""
  [ -n "$BACKUP_FILE" ] && log "Backup kode lama: $BACKUP_FILE"
fi
if [ "$SRC_DIR" != "$INSTALL_DIR" ]; then
  log "Menyalin aplikasi ke $INSTALL_DIR ..."
  tar -cf - -C "$SRC_DIR" \
    --exclude='./.git' --exclude='./node_modules' --exclude='./data' \
    --exclude='./.env' --exclude='*.log' . | tar -xf - -C "$INSTALL_DIR"
fi
mkdir -p "$INSTALL_DIR/data/sessions" "$INSTALL_DIR/data/uploads"

# ---------- Port & .env (tidak menimpa yang lama) ----------
port_busy() {
  (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null
}
random_text() {
  local out=""
  while [ "${#out}" -lt "$1" ]; do
    out="$out$(head -c 256 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9')"
  done
  printf '%s' "${out:0:$1}"
}
ENV_FILE="$INSTALL_DIR/.env"
LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
[ -n "$LAN_IP" ] || LAN_IP="localhost"

if [ -f "$ENV_FILE" ]; then
  PORT="$(sed -n 's/^PORT=//p' "$ENV_FILE" | tail -n 1 | tr -dc '0-9')"
  [ -n "$PORT" ] || PORT="$DEFAULT_PORT"
  grep -q '^SESSION_SECRET=.\+' "$ENV_FILE" \
    || printf 'SESSION_SECRET=%s\n' "$(random_text 48)" >> "$ENV_FILE"
  if ! grep -q '^ADMIN_PASSWORD=.\+' "$ENV_FILE"; then
    NEW_ADMIN_PASSWORD="$(random_text 16)"
    printf 'ADMIN_EMAIL=admin@admin.com\nADMIN_PASSWORD=%s\n' "$NEW_ADMIN_PASSWORD" >> "$ENV_FILE"
  fi
  grep -q '^APP_NAME=' "$ENV_FILE" || printf 'APP_NAME="WA Gateway"\n' >> "$ENV_FILE"
  grep -q '^APP_URL=' "$ENV_FILE" || printf 'APP_URL=http://%s:%s\n' "$LAN_IP" "$PORT" >> "$ENV_FILE"
  grep -q '^DB_PATH=' "$ENV_FILE" || printf 'DB_PATH=./data/app.sqlite\n' >> "$ENV_FILE"
  grep -q '^SESSIONS_DIR=' "$ENV_FILE" || printf 'SESSIONS_DIR=./data/sessions\n' >> "$ENV_FILE"
  grep -q '^UPLOADS_DIR=' "$ENV_FILE" || printf 'UPLOADS_DIR=./data/uploads\n' >> "$ENV_FILE"
  log "Memakai .env lama (port $PORT), data dan sesi tidak disentuh."
else
  PORT="$DEFAULT_PORT"
  while port_busy "$PORT"; do
    PORT=$((PORT + 1))
    [ "$PORT" -le $((DEFAULT_PORT + 100)) ] || die "Tidak ada port kosong di sekitar $DEFAULT_PORT."
  done
  NEW_ADMIN_PASSWORD="$(random_text 16)"
  cat > "$ENV_FILE" <<EOF
PORT=$PORT
NODE_ENV=production
APP_NAME="WA Gateway"
APP_URL=http://$LAN_IP:$PORT
SESSION_SECRET=$(random_text 48)
DB_PATH=./data/app.sqlite
SESSIONS_DIR=./data/sessions
UPLOADS_DIR=./data/uploads
ADMIN_EMAIL=admin@admin.com
ADMIN_PASSWORD=$NEW_ADMIN_PASSWORD
EOF
  log "Membuat .env baru di port $PORT."
fi
chmod 600 "$ENV_FILE" 2>/dev/null || true

# ---------- Dependensi ----------
log "Memasang dependensi (npm ci)..."
cd "$INSTALL_DIR"
export npm_config_audit=false npm_config_fund=false
NPM_LOG="$(mktemp)"
trap 'rm -f "$NPM_LOG"' EXIT
npm_ok() {
  # Unduhan binary better-sqlite3 kadang gagal sesaat, jadi dicoba ulang
  # sekali sebelum jatuh ke build dari source.
  if [ -f package-lock.json ]; then
    npm ci --omit=dev --loglevel=error >"$NPM_LOG" 2>&1 && return 0
    log "npm ci gagal, mencoba sekali lagi..."
    npm ci --omit=dev --loglevel=error >"$NPM_LOG" 2>&1 && return 0
  else
    npm install --omit=dev --loglevel=error >"$NPM_LOG" 2>&1 && return 0
  fi
  log "Masih gagal, mencoba build better-sqlite3 dari source..."
  npm install --omit=dev --loglevel=error >"$NPM_LOG" 2>&1 \
    && npm rebuild better-sqlite3 --build-from-source >>"$NPM_LOG" 2>&1
}
if npm_ok; then
  grep -E '^added ' "$NPM_LOG" || true
else
  printf '\nLog npm terakhir:\n' >&2
  grep -v 'fchown' "$NPM_LOG" | tail -n 40 >&2 || true
  die "Memasang dependensi gagal. Periksa koneksi internet STB, lalu jalankan lagi: sudo bash quick-install.sh"
fi
trap - EXIT
rm -f "$NPM_LOG"

if [ "$(id -u)" -eq 0 ] && id wa-gateway >/dev/null 2>&1; then
  chown -R wa-gateway:wa-gateway "$INSTALL_DIR"
fi

# ---------- Jalankan ----------
restart_app() {
  if [ "$USE_SYSTEMD" = "1" ]; then
    cat > "/etc/systemd/system/$SERVICE_NAME.service" <<EOF
[Unit]
Description=WA Gateway by Cyber004 (Node.js + SQLite)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=wa-gateway
WorkingDirectory=$INSTALL_DIR
ExecStart=$NODE_BIN server.js
Restart=always
RestartSec=5
Environment=NODE_ENV=production
MemoryMax=512M
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ReadWritePaths=$INSTALL_DIR

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable "$SERVICE_NAME" >/dev/null 2>&1 || true
    systemctl restart "$SERVICE_NAME"
  else
    PID_FILE="$INSTALL_DIR/data/server.pid"
    if [ -f "$PID_FILE" ]; then
      OLD_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
      [ -n "$OLD_PID" ] && kill "$OLD_PID" 2>/dev/null || true
      sleep 2
    fi
    (cd "$INSTALL_DIR" && NODE_ENV=production nohup "$NODE_BIN" server.js \
      >> "$INSTALL_DIR/data/server.log" 2>&1 & echo $! > "$PID_FILE")
  fi
}

health_ok() {
  local i
  for i in $(seq 1 60); do
    if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/login" 2>/dev/null; then
      return 0
    fi
    sleep 1
  done
  return 1
}

log "Menjalankan WA Gateway..."
restart_app
if ! health_ok; then
  printf '\nAplikasi belum menjawab di port %s. Log terakhir:\n' "$PORT" >&2
  if [ "$USE_SYSTEMD" = "1" ]; then
    journalctl -u "$SERVICE_NAME" -n 50 --no-pager >&2 || true
  else
    tail -n 50 "$INSTALL_DIR/data/server.log" >&2 || true
  fi
  if [ -n "$BACKUP_FILE" ] && [ -f "$BACKUP_FILE" ]; then
    log "Mengembalikan kode lama dari backup..."
    tar -xzf "$BACKUP_FILE" -C "$INSTALL_DIR"
    restart_app
    if health_ok; then
      die "Update gagal, kode lama sudah dikembalikan dan jalan lagi. Kirim log di atas untuk diperiksa."
    fi
  fi
  die "Instalasi belum berhasil. Kirim log di atas untuk diperiksa."
fi

log "BERHASIL. WA Gateway jalan."
printf '\n  Buka di browser : http://%s:%s\n' "$LAN_IP" "$PORT"
printf '  Login admin     : admin@admin.com\n'
if [ -n "$NEW_ADMIN_PASSWORD" ]; then
  printf '  Password admin  : %s\n' "$NEW_ADMIN_PASSWORD"
  printf '  Simpan password itu sekarang, hanya ditampilkan sekali di sini\n'
  printf '  (tersimpan juga di %s).\n' "$ENV_FILE"
else
  printf '  Password admin  : tetap yang lama (tersimpan di %s)\n' "$ENV_FILE"
fi
if [ "$USE_SYSTEMD" = "1" ]; then
  printf '\n  Status : systemctl status %s\n' "$SERVICE_NAME"
  printf '  Log    : journalctl -u %s -f\n' "$SERVICE_NAME"
  printf '  Restart: systemctl restart %s\n' "$SERVICE_NAME"
fi
printf '\n  Update nanti: git pull && sudo bash quick-install.sh\n'
printf '  (data, sesi WhatsApp, dan .env tidak disentuh)\n\n'
