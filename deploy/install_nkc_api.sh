#!/usr/bin/env bash
# Déploie le backend FastAPI NKC VPN derrière Caddy.
# Architecture : Caddy public :8443 -> FastAPI privé 127.0.0.1:8000.
# x-ui reste sur :2053 et Xray reste sur :443.
set -Eeuo pipefail

APP_NAME="nkc-api"
APP_USER="nkc"
APP_ROOT="/opt/nkc-vpn"
VENV="$APP_ROOT/venv"
ENV_DIR="/etc/nkc-vpn"
ENV_FILE="$ENV_DIR/nkc-api.env"
PUBLIC_DOMAIN="${PUBLIC_DOMAIN:-nkcvpn.duckdns.org}"
PUBLIC_PORT="${PUBLIC_PORT:-8443}"
INTERNAL_HOST="127.0.0.1"
INTERNAL_PORT="8000"
REPO_URL="${REPO_URL:-https://github.com/alexchep47-gif/NKC-VPN.git}"
# Commit validé indiqué dans le contexte de déploiement ; surchargeable explicitement.
REPO_REF="${REPO_REF:-e376bf37363f55416aaff92cb2eabbb2b597797a}"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Lance ce script avec sudo ou en root." >&2
  exit 1
fi

for command in apt-get systemctl install git python3; do
  command -v "$command" >/dev/null || {
    echo "Commande requise absente : $command" >&2
    exit 1
  }
done

# Ces valeurs doivent venir de l'environnement d'exécution ou d'un fichier protégé.
required_vars=(
  NKC_REALITY_SERVER_NAME
  NKC_REALITY_PUBLIC_KEY
  NKC_REALITY_SHORT_ID
  NKC_ADMIN_USER
  NKC_ADMIN_PASSWORD_HASH
  NKC_JWT_SECRET
  NKC_JWT_HOURS
  NKC_XRAY_EXECUTABLE
  NKC_UPLINK_INTERFACE
)
for name in "${required_vars[@]}"; do
  if [[ -z "${!name:-}" || "${!name}" == \[* ]]; then
    echo "Variable obligatoire absente ou placeholder : $name" >&2
    exit 1
  fi
done

if [[ "${#NKC_JWT_SECRET}" -lt 32 ]]; then
  echo "NKC_JWT_SECRET doit contenir au moins 32 caractères." >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl git iproute2 python3 python3-venv python3-pip rsync ufw

if ss -ltnH | awk '{print $4}' | grep -Eq "(:|\\])${PUBLIC_PORT}$"; then
  echo "Le port public ${PUBLIC_PORT} est déjà occupé." >&2
  exit 1
fi

if ! command -v caddy >/dev/null 2>&1; then
  apt-get install -y debian-keyring debian-archive-keyring apt-transport-https gnupg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' \
    | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' \
    | tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
  apt-get update
  apt-get install -y caddy
fi

id -u "$APP_USER" >/dev/null 2>&1 || useradd --system --home-dir "$APP_ROOT" --shell /usr/sbin/nologin "$APP_USER"
install -d -o "$APP_USER" -g "$APP_USER" -m 0750 "$APP_ROOT" "$APP_ROOT/server"
install -d -o root -g "$APP_USER" -m 0750 "$ENV_DIR"

TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

git clone --no-single-branch "$REPO_URL" "$TMP_DIR/repo"
git -C "$TMP_DIR/repo" checkout --detach "$REPO_REF"
rsync -a --delete "$TMP_DIR/repo/server/" "$APP_ROOT/server/"
install -o "$APP_USER" -g "$APP_USER" -m 0640 "$TMP_DIR/repo/server/requirements.txt" "$APP_ROOT/server/requirements.txt"
touch "$APP_ROOT/server/__init__.py"
chown -R "$APP_USER:$APP_USER" "$APP_ROOT"

python3 -m venv "$VENV"
"$VENV/bin/pip" install --upgrade pip
"$VENV/bin/pip" install -r "$APP_ROOT/server/requirements.txt"

cat > "$ENV_FILE" <<EOF
NKC_DATA_DIR=/var/lib/nkc-vpn
NKC_DATABASE_PATH=/var/lib/nkc-vpn/nkc.sqlite3
NKC_SERVER_HOST=${PUBLIC_DOMAIN}
NKC_SERVER_PORT=443
NKC_REALITY_SERVER_NAME=${NKC_REALITY_SERVER_NAME}
NKC_REALITY_PUBLIC_KEY=${NKC_REALITY_PUBLIC_KEY}
NKC_REALITY_SHORT_ID=${NKC_REALITY_SHORT_ID}
NKC_XRAY_FLOW=${NKC_XRAY_FLOW:-xtls-rprx-vision}
NKC_XRAY_EXECUTABLE=${NKC_XRAY_EXECUTABLE}
NKC_XRAY_API_ADDRESS=${NKC_XRAY_API_ADDRESS:-127.0.0.1:10085}
NKC_XRAY_INBOUND_TAG=${NKC_XRAY_INBOUND_TAG:-nkc-vless-in}
NKC_ADMIN_USER=${NKC_ADMIN_USER}
NKC_ADMIN_PASSWORD_HASH=${NKC_ADMIN_PASSWORD_HASH}
NKC_ADMIN_USER_2=${NKC_ADMIN_USER_2:-}
NKC_ADMIN_PASSWORD_HASH_2=${NKC_ADMIN_PASSWORD_HASH_2:-}
NKC_JWT_SECRET=${NKC_JWT_SECRET}
NKC_JWT_HOURS=${NKC_JWT_HOURS}
NKC_QUOTA_SYNC_SECONDS=${NKC_QUOTA_SYNC_SECONDS:-60}
NKC_UPLINK_INTERFACE=${NKC_UPLINK_INTERFACE}
NKC_IFB_INTERFACE=${NKC_IFB_INTERFACE:-ifb-nkc}
EOF
chmod 0640 "$ENV_FILE"
chown root:"$APP_USER" "$ENV_FILE"
install -d -o "$APP_USER" -g "$APP_USER" -m 0700 /var/lib/nkc-vpn

cat > "/etc/systemd/system/${APP_NAME}.service" <<EOF
[Unit]
Description=NKC VPN FastAPI backend
After=network-online.target xray.service
Wants=network-online.target

[Service]
Type=simple
User=${APP_USER}
Group=${APP_USER}
WorkingDirectory=${APP_ROOT}
EnvironmentFile=${ENV_FILE}
ExecStart=${VENV}/bin/uvicorn server.api:app --host ${INTERNAL_HOST} --port ${INTERNAL_PORT} --proxy-headers
Restart=on-failure
RestartSec=5
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/nkc-vpn
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW

[Install]
WantedBy=multi-user.target
EOF

if [[ -n "${CADDY_EMAIL:-}" ]]; then
  CADDY_GLOBAL_OPTIONS=$(printf '{\n    email %s\n}\n\n' "$CADDY_EMAIL")
else
  CADDY_GLOBAL_OPTIONS=""
fi

cat > /etc/caddy/Caddyfile <<EOF
${CADDY_GLOBAL_OPTIONS}

https://${PUBLIC_DOMAIN}:${PUBLIC_PORT} {
    encode gzip
    reverse_proxy ${INTERNAL_HOST}:${INTERNAL_PORT}
}
EOF

# 80 is needed by ACME HTTP-01; 8443 is the public API. 443 remains Xray.
ufw allow 80/tcp >/dev/null || true
ufw allow "${PUBLIC_PORT}/tcp" >/dev/null || true
systemctl daemon-reload
systemctl enable --now "$APP_NAME"
systemctl enable caddy
systemctl restart caddy

sleep 2
systemctl --no-pager --full status "$APP_NAME" | sed -n '1,35p'
systemctl --no-pager --full status caddy | sed -n '1,25p'

API_URL="https://${PUBLIC_DOMAIN}:${PUBLIC_PORT}"
echo "Test health : curl -fsS ${API_URL}/health"
curl --fail --silent --show-error --max-time 15 "${API_URL}/health"
printf '\n'
cat <<EOF
Backend déployé.

API publique : ${API_URL}
FastAPI interne : ${INTERNAL_HOST}:${INTERNAL_PORT}
x-ui inchangé : https://${PUBLIC_DOMAIN}:2053/panel/
Xray inchangé : ${PUBLIC_DOMAIN}:443

Test session (remplace le token et l'identifiant appareil) :
curl --fail-with-body -X POST "${API_URL}/v1/session" \\
  -H 'Content-Type: application/json' \\
  -d '{"token":"NKC-AAAA-BBBB-CCCC-DDDD-EEEE-FFFF","deviceId":"device-id-00000001"}'

Test admin (ne mets pas le mot de passe dans l'historique shell) :
curl --fail-with-body -X POST "${API_URL}/admin/login" \\
  -H 'Content-Type: application/json' \\
  -d '{"username":"${NKC_ADMIN_USER}","password":"<MOT_DE_PASSE_ADMIN>"}'
EOF
