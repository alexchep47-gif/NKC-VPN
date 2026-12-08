#!/usr/bin/env bash
# NKC VPN API deploy on Ubuntu VPS
# Run as root on 77.216.224.147
set -euo pipefail

DOMAIN="${NKC_DOMAIN:-nkcvpn.duckdns.org}"
API_DIR="/root/nkc_api"
REPO_API="/root/NKC-VPN/server/api.py"

echo "==> Packages"
apt-get update -y
apt-get install -y python3 python3-pip python3-venv nginx certbot python3-certbot-nginx ufw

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

if [[ -z "${NKC_ADMIN_API_KEY:-}" ]]; then
  NKC_ADMIN_API_KEY="$(openssl rand -hex 32)"
  echo "Generated NKC_ADMIN_API_KEY=$NKC_ADMIN_API_KEY"
  echo "Save this key — put it in /etc/systemd/system/nkc-api.service"
fi

cat >/etc/systemd/system/nkc-api.service <<EOF
[Unit]
Description=NKC VPN API
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$API_DIR
Environment=NKC_ADMIN_API_KEY=$NKC_ADMIN_API_KEY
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
ufw --force enable || true

echo "==> TLS (DuckDNS must already point to this VPS)"
certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos -m admin@$DOMAIN || \
  echo "Certbot failed — check DuckDNS A record then rerun: certbot --nginx -d $DOMAIN"

echo "==> Health"
curl -sS http://127.0.0.1:8000/health || true
echo
echo "Done. API key is in the systemd unit. Test:"
echo "  curl -s https://$DOMAIN/health"
