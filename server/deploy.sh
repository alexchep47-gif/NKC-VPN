#!/usr/bin/env bash
# NKC VPN API deploy on Ubuntu VPS
# Run as root on 77.216.224.147
set -euo pipefail

DOMAIN="${NKC_DOMAIN:-nkcvpn.duckdns.org}"
if [[ ! "$DOMAIN" =~ ^[A-Za-z0-9.-]+$ || "$DOMAIN" == .* || "$DOMAIN" == *. || "$DOMAIN" == *..* ]]; then
  echo "NKC_DOMAIN must be a valid hostname."
  exit 1
fi
API_DIR="/root/nkc_api"
REPO_API="/root/NKC-VPN/server/api.py"

echo "==> Packages"
apt-get update -y
apt-get install -y python3 python3-pip python3-venv nginx certbot python3-certbot-nginx ufw openssl

echo "==> App dir"
mkdir -p "$API_DIR"
if [[ -f "$REPO_API" ]]; then
  cp "$REPO_API" "$API_DIR/api.py"
elif [[ -f ./api.py ]]; then
  cp ./api.py "$API_DIR/api.py"
else
  echo "Place api.py in $API_DIR first"
  exit 1
fi

cd "$API_DIR"
python3 -m venv venv
# shellcheck disable=SC1091
source venv/bin/activate
pip install --upgrade pip
pip install "fastapi>=0.115" "uvicorn[standard]>=0.30" "pydantic>=2"

SECRETS_DIR="/etc/nkc-api"
API_KEY_FILE="$SECRETS_DIR/admin-api-key"
JWT_SECRET_FILE="$SECRETS_DIR/jwt-secret"
SECRETS_ENV_FILE="$SECRETS_DIR/nkc-api.env"
umask 077
install -d -o root -g root -m 700 "$SECRETS_DIR"

if [[ -n "${NKC_ADMIN_API_KEY:-}" ]]; then
  printf '%s\n' "$NKC_ADMIN_API_KEY" >"$API_KEY_FILE"
elif [[ -s "$API_KEY_FILE" ]]; then
  NKC_ADMIN_API_KEY="$(<"$API_KEY_FILE")"
else
  NKC_ADMIN_API_KEY="$(openssl rand -hex 32)"
  printf '%s\n' "$NKC_ADMIN_API_KEY" >"$API_KEY_FILE"
  echo "Generated NKC_ADMIN_API_KEY=$NKC_ADMIN_API_KEY"
  echo "Save this key securely; it authorizes admin plan activation."
fi

if [[ ! "$NKC_ADMIN_API_KEY" =~ ^[A-Za-z0-9_-]{32,}$ ]]; then
  echo "NKC_ADMIN_API_KEY must contain at least 32 URL-safe characters."
  exit 1
fi

if [[ -n "${NKC_JWT_SECRET:-}" ]]; then
  printf '%s\n' "$NKC_JWT_SECRET" >"$JWT_SECRET_FILE"
elif [[ -s "$JWT_SECRET_FILE" ]]; then
  NKC_JWT_SECRET="$(<"$JWT_SECRET_FILE")"
else
  NKC_JWT_SECRET="$(openssl rand -hex 32)"
  printf '%s\n' "$NKC_JWT_SECRET" >"$JWT_SECRET_FILE"
fi

if [[ ! "$NKC_JWT_SECRET" =~ ^[A-Za-z0-9_-]{32,}$ ]]; then
  echo "NKC_JWT_SECRET must contain at least 32 URL-safe characters."
  exit 1
fi

chmod 600 "$API_KEY_FILE" "$JWT_SECRET_FILE"
printf 'NKC_ADMIN_API_KEY=%s\nNKC_JWT_SECRET=%s\n' \
  "$NKC_ADMIN_API_KEY" "$NKC_JWT_SECRET" >"$SECRETS_ENV_FILE"
chmod 600 "$SECRETS_ENV_FILE"

cat >/etc/systemd/system/nkc-api.service <<EOF
[Unit]
Description=NKC VPN API
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$API_DIR
EnvironmentFile=$SECRETS_ENV_FILE
Environment=NKC_DATA_DIR=$API_DIR
ExecStart=$API_DIR/venv/bin/uvicorn api:app --host 127.0.0.1 --port 8000 --workers 2
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now nkc-api

echo "==> Nginx"
cat >/etc/nginx/sites-available/nkcvpn <<EOF
server {
    listen 80;
    server_name $DOMAIN;

    location / {
        proxy_pass http://127.0.0.1:8000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 30s;
    }
}
EOF

ln -sf /etc/nginx/sites-available/nkcvpn /etc/nginx/sites-enabled/nkcvpn
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl reload nginx

echo "==> Firewall"
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw allow 51820/udp
ufw --force enable

echo "==> TLS (DuckDNS must already point to this VPS)"
certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos -m "admin@$DOMAIN"

echo "==> Health"
curl -fsS --connect-timeout 5 --max-time 15 "https://$DOMAIN/health"
echo
echo "Done. Admin API key is stored at $API_KEY_FILE (root-only). Test:"
echo "  curl -s https://$DOMAIN/health"
