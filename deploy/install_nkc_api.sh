#!/usr/bin/env bash
# Installe ou met à jour l'API NKC VPN sur un VPS qui fait déjà tourner 3x-ui et nginx.
#
#   sudo NKC_SOURCE_DIR=/chemin/du/depot bash deploy/install_nkc_api.sh
#
# Ce que le script fait, dans cet ordre, en s'arrêtant à la première erreur :
#   1. Vérifie ce qu'il ne doit pas casser : nginx valide, 3x-ui présent, DNS de l'API.
#   2. Crée dans 3x-ui un inbound VLESS/Reality dédié (« nkc-reality ») s'il n'existe pas,
#      sans modifier les autres inbounds. La base x-ui est sauvegardée avant.
#   3. API dans /opt/nkc-vpn, service systemd nkc-api.
#      - Si le service existe déjà, il est mis à jour sur place : même port, même unité
#        systemd, mêmes comptes ; seuls le code et les réglages Xray/Reality changent.
#      - Sinon il est installé sur 127.0.0.1:8010.
#   4. nginx : si api.nkc-vpn.online est déjà servi en HTTPS vers le port de l'API, rien
#      n'est touché. Sinon un site séparé est ajouté (certificat Let's Encrypt).
#      Les autres sites, dont nkc-vpn.online, ne sont jamais modifiés.
#   5. Vérifie : l'API gère de vrais comptes Xray et répond en HTTPS.
#
# Secrets lus dans l'environnement, jamais affichés :
#   NKC_ADMIN_USER, NKC_ADMIN_PASSWORD  compte administrateur, utilisé seulement à la première
#                                       installation (une mise à jour garde le compte existant)
# Réglages facultatifs :
#   NKC_SERVER_HOST    adresse que les téléphones utilisent pour le VPN (défaut : valeur
#                      existante, sinon IPv4 publique)
#   REALITY_PORT       port de l'inbound Reality (défaut 8444)
#   REALITY_SNI        nom TLS imité par Reality (défaut nkc-vpn.online, servi par nginx)
#   CERTBOT_EMAIL      adresse pour Let's Encrypt (facultatif)
set -Eeuo pipefail

APP_NAME="nkc-api"
APP_USER="nkc"
APP_ROOT="/opt/nkc-vpn"
VENV="$APP_ROOT/venv"
ENV_DIR="/etc/nkc-vpn"
ENV_FILE="$ENV_DIR/nkc-api.env"
DATA_DIR="/var/lib/nkc-vpn"
BACKUP_ROOT="/var/backups/nkc-vpn"
API_DOMAIN="${API_DOMAIN:-api.nkc-vpn.online}"
API_PORT="${API_PORT:-8010}"
XUI_DB="${XUI_DB:-/etc/x-ui/x-ui.db}"
XRAY_API="127.0.0.1:62789"
INBOUND_TAG="nkc-reality"
REALITY_PORT="${REALITY_PORT:-8444}"
REALITY_SNI="${REALITY_SNI:-nkc-vpn.online}"
ACME_ROOT="/var/www/nkc-acme"
NGINX_SITE="/etc/nginx/sites-available/${API_DOMAIN}"
NGINX_LINK="/etc/nginx/sites-enabled/${API_DOMAIN}"
SOURCE="${NKC_SOURCE_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"

die() { echo "ARRET : $*" >&2; exit 1; }
step() { printf '\n--- %s\n' "$*"; }
port_busy() { [[ -n "$(ss -ltnH "sport = :$1")" ]]; }
hide_ips() { sed -E 's/([0-9]{1,3}\.){3}[0-9]{1,3}/<ip>/g'; }

[[ "$EUID" -eq 0 ]] || die "lance ce script en root."
[[ -f "$SOURCE/server/api.py" ]] || die "code de l'API introuvable dans $SOURCE."
BACKUP="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"

# ---------------------------------------------------------------- 1. état du serveur
step "Vérifications avant toute modification"
command -v nginx >/dev/null || die "nginx est absent."
nginx -t >/dev/null 2>&1 || die "la configuration nginx actuelle est déjà invalide (nginx -t) : rien n'a été modifié."
[[ -r "$XUI_DB" ]] || die "base 3x-ui introuvable ($XUI_DB)."
XRAY_BIN="$(find /usr/local/x-ui/bin -maxdepth 1 -name 'xray-linux-*' -type f 2>/dev/null | head -n 1)"
[[ -n "$XRAY_BIN" && -x "$XRAY_BIN" ]] || die "binaire Xray de 3x-ui introuvable."
grep -qF 127.0.0.1 <<<"$(ss -ltnH "sport = :62789")" || die "l'API Xray n'écoute pas sur $XRAY_API."
grep -qE '^\s*include\s+/etc/nginx/sites-enabled/' /etc/nginx/nginx.conf \
  || die "nginx.conf n'inclut pas sites-enabled : ajoute le site de l'API à la main."

UPDATE=""
if systemctl cat "$APP_NAME.service" >/dev/null 2>&1; then
  # Service existant : il est mis à jour sur place, son unité systemd n'est pas réécrite.
  UPDATE=1
  exec_start="$(systemctl show "$APP_NAME" --property=ExecStart --value)"
  API_PORT="$(grep -oE -- '--port [0-9]+' <<<"$exec_start" | awk '{print $2}' | head -n 1 || true)"
  [[ -n "$API_PORT" ]] || die "port du service $APP_NAME introuvable dans son ExecStart."
  grep -qF -- "$VENV/bin/uvicorn server.api:app" <<<"$exec_start" \
    || die "le service $APP_NAME ne lance pas $VENV/bin/uvicorn server.api:app : rien n'a été modifié."
  [[ "$(systemctl show "$APP_NAME" --property=WorkingDirectory --value)" == "$APP_ROOT" ]] \
    || die "le service $APP_NAME ne tourne pas dans $APP_ROOT : rien n'a été modifié."
  grep -qF "$ENV_FILE" <<<"$(systemctl show "$APP_NAME" --property=EnvironmentFiles --value)" \
    || die "le service $APP_NAME ne lit pas $ENV_FILE : rien n'a été modifié."
  [[ "$(systemctl show "$APP_NAME" --property=User --value)" == "$APP_USER" ]] \
    || die "le service $APP_NAME ne tourne pas sous l'utilisateur $APP_USER : rien n'a été modifié."
  echo "Service $APP_NAME existant (port $API_PORT) : mise à jour sur place."
else
  port_busy "$API_PORT" && die "le port $API_PORT est déjà utilisé par un autre programme."
fi

PUBLIC_IPS="$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1)"
API_IP="$(getent ahostsv4 "$API_DOMAIN" | awk '{print $1; exit}' || true)"
[[ -n "$API_IP" ]] || die "${API_DOMAIN} n'a pas d'enregistrement DNS A : crée-le vers l'IP du serveur."
grep -qxF "$API_IP" <<<"$PUBLIC_IPS" \
  || die "${API_DOMAIN} ne pointe pas vers ce serveur (proxy Cloudflare ? mets-le en « DNS only »)."
# Blocs server{} des autres sites (pas celui de ce script) qui déclarent le domaine de l'API.
other_blocks="$(nginx -T 2>/dev/null | awk -v site="$NGINX_SITE:" -v d="$API_DOMAIN" '
  /^# configuration file / { skip = ($4 == site) }
  skip { next }
  /^[[:space:]]*server[[:space:]]*\{/ { inblock = 1; depth = 0; buf = "" }
  inblock { buf = buf "\n" $0; depth += gsub(/\{/, "{"); depth -= gsub(/\}/, "}");
            if (depth == 0) { if (buf ~ ("server_name[^;]*[ \t]" d "[ \t;]")) print buf; inblock = 0 } }')"
NGINX_READY=""
if [[ -n "$other_blocks" ]]; then
  # Déjà servi par un autre site : accepté seulement si tout y mène à cette API.
  targets="$(grep -oE 'proxy_pass[[:space:]]+[^;]+' <<<"$other_blocks" | awk '{print $2}' | sort -u)"
  if [[ -z "$targets" ]] || grep -qvxE "http://(127\.0\.0\.1|0\.0\.0\.0|localhost):${API_PORT}/?" <<<"$targets"; then
    die "${API_DOMAIN} est déjà déclaré dans un autre site nginx qui ne mène pas à 127.0.0.1:${API_PORT} : rien n'a été modifié."
  fi
  grep -qE 'listen[[:space:]]+443[[:space:]]+ssl' <<<"$other_blocks" \
    || die "${API_DOMAIN} est déjà déclaré dans nginx, mais pas en HTTPS sur 443 : rien n'a été modifié."
  NGINX_READY=1
  echo "nginx sert déjà ${API_DOMAIN} en HTTPS vers le port ${API_PORT} : sa configuration ne sera pas touchée."
fi
existing_host="$(if [[ -f "$ENV_FILE" ]]; then sed -n 's/^NKC_SERVER_HOST=//p' "$ENV_FILE" | tail -n 1; fi)"
NKC_SERVER_HOST="${NKC_SERVER_HOST:-${existing_host:-$(head -n 1 <<<"$PUBLIC_IPS")}}"
echo "OK : nginx valide, 3x-ui présent, API Xray en écoute, DNS de ${API_DOMAIN} correct."

install -d -m 0700 "$BACKUP_ROOT" "$BACKUP"
echo "Sauvegardes dans $BACKUP"

# ---------------------------------------------------------------- paquets
step "Paquets"
export DEBIAN_FRONTEND=noninteractive
missing=()
for package in python3-venv certbot sqlite3 openssl curl; do
  dpkg -s "$package" >/dev/null 2>&1 || missing+=("$package")
done
if ((${#missing[@]})); then
  apt-get update -q
  apt-get install -y -q "${missing[@]}"
fi
echo "OK"

# ---------------------------------------------------------------- configuration conservée
setting() { if [[ -f "$ENV_FILE" ]]; then sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1; fi; }
JWT_SECRET="$(setting NKC_JWT_SECRET)"
JWT_HOURS="$(setting NKC_JWT_HOURS)"
ADMIN_USER="$(setting NKC_ADMIN_USER)"
ADMIN_HASH="$(setting NKC_ADMIN_PASSWORD_HASH)"
if [[ -n "$ADMIN_USER" && -n "$ADMIN_HASH" ]]; then
  # Le compte administrateur existant est gardé : les secrets ne le remplacent pas.
  unset NKC_ADMIN_PASSWORD
  echo "Compte administrateur existant conservé."
else
  ADMIN_USER="${NKC_ADMIN_USER:-}"
  [[ -n "$ADMIN_USER" ]] || die "NKC_ADMIN_USER manque (secret GitHub)."
  [[ -n "${NKC_ADMIN_PASSWORD:-}" ]] || die "NKC_ADMIN_PASSWORD manque (secret GitHub)."
  [[ "${#NKC_ADMIN_PASSWORD}" -ge 12 ]] || die "NKC_ADMIN_PASSWORD doit faire au moins 12 caractères."
fi

# ---------------------------------------------------------------- 2. inbound Reality
step "Inbound VLESS/Reality « $INBOUND_TAG »"
xui_query() { sqlite3 -readonly "$XUI_DB" "$1"; }
if [[ "$(xui_query "SELECT count(*) FROM inbounds WHERE tag='$INBOUND_TAG';")" != "0" ]]; then
  echo "Déjà présent dans 3x-ui : inchangé."
  # Le profil donné aux téléphones est relu dans 3x-ui, qui fait foi.
  profile="$(xui_query "SELECT port, stream_settings FROM inbounds WHERE tag='$INBOUND_TAG';" \
    | python3 -c '
import json, sys
port, _, stream = sys.stdin.read().partition("|")
reality = json.loads(stream)["realitySettings"]
print(port.strip(), reality["settings"]["publicKey"], reality["shortIds"][0], reality["serverNames"][0])
')" || die "réglages Reality de l'inbound $INBOUND_TAG illisibles dans 3x-ui."
  read -r REALITY_PORT REALITY_PUBLIC_KEY REALITY_SHORT_ID REALITY_SNI <<<"$profile"
  [[ -n "$REALITY_SNI" ]] || die "réglages Reality de l'inbound $INBOUND_TAG incomplets."
else
  [[ "$REALITY_PORT" =~ ^[0-9]+$ ]] || die "REALITY_PORT invalide."
  port_busy "$REALITY_PORT" && die "le port $REALITY_PORT est déjà utilisé : choisis-en un autre."
  [[ "$(xui_query "SELECT count(*) FROM inbounds WHERE port=$REALITY_PORT;")" == "0" ]] \
    || die "un inbound 3x-ui (même désactivé) utilise déjà le port $REALITY_PORT."
  # Reality imite le site servi par nginx sur ce même serveur : rien d'externe à imiter.
  echo | timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$REALITY_SNI" -tls1_3 >/dev/null 2>&1 \
    || die "nginx ne répond pas en TLS 1.3 pour ${REALITY_SNI} : Reality ne peut pas l'imiter."
  REALITY_DEST="127.0.0.1:443"
  keys="$("$XRAY_BIN" x25519)"
  # Formats selon la version de Xray : « Private key: / Public key: » (anciennes),
  # « PrivateKey: / Password: » puis « PrivateKey: / Password (PublicKey): » (récentes).
  private_key="$(sed -nE 's/^Private ?[Kk]ey: *//p' <<<"$keys" | tr -d '\r' | head -n 1)"
  REALITY_PUBLIC_KEY="$(sed -nE 's/^(Public ?[Kk]ey|Password( \(PublicKey\))?): *//p' <<<"$keys" | tr -d '\r' | head -n 1)"
  [[ -n "$private_key" && -n "$REALITY_PUBLIC_KEY" ]] || die "génération des clés Reality impossible."
  derived="$("$XRAY_BIN" x25519 -i "$private_key" | sed -nE 's/^(Public ?[Kk]ey|Password( \(PublicKey\))?): *//p' | tr -d '\r' | head -n 1)"
  [[ "$derived" == "$REALITY_PUBLIC_KEY" ]] || die "clés Reality incohérentes : rien n'a été modifié."
  REALITY_SHORT_ID="$(openssl rand -hex 8)"

  cp -a "$XUI_DB" "$BACKUP/x-ui.db"
  XUI_DB="$XUI_DB" PORT="$REALITY_PORT" TAG="$INBOUND_TAG" DEST="$REALITY_DEST" SNI="$REALITY_SNI" \
  PRIVATE_KEY="$private_key" PUBLIC_KEY="$REALITY_PUBLIC_KEY" SHORT_ID="$REALITY_SHORT_ID" \
  python3 - <<'PY'
import json, os, sqlite3
env = os.environ
row = {
    "user_id": 1, "up": 0, "down": 0, "total": 0, "remark": "NKC-REALITY (API NKC)",
    "enable": 1, "expiry_time": 0, "listen": "", "port": int(env["PORT"]), "protocol": "vless",
    "settings": json.dumps({"clients": [], "decryption": "none", "fallbacks": []}),
    "stream_settings": json.dumps({
        "network": "tcp", "security": "reality", "externalProxy": [],
        "realitySettings": {
            "show": False, "xver": 0, "dest": env["DEST"], "serverNames": [env["SNI"]],
            "privateKey": env["PRIVATE_KEY"], "minClient": "", "maxClient": "", "maxTimediff": 0,
            "shortIds": [env["SHORT_ID"]],
            "settings": {"publicKey": env["PUBLIC_KEY"], "fingerprint": "chrome", "serverName": "", "spiderX": "/"},
        },
        "tcpSettings": {"acceptProxyProtocol": False, "header": {"type": "none"}},
    }),
    "tag": env["TAG"],
    "sniffing": json.dumps({"enabled": False, "destOverride": ["http", "tls"]}),
    "allocate": json.dumps({"strategy": "always", "refresh": 5, "concurrency": 3}),
}
db = sqlite3.connect(env["XUI_DB"])
columns = {info[1] for info in db.execute("PRAGMA table_info(inbounds)")}
missing = {"port", "protocol", "settings", "stream_settings", "tag", "enable"} - columns
if missing:
    raise SystemExit(f"schéma 3x-ui inattendu, colonnes absentes : {sorted(missing)}")
row = {key: value for key, value in row.items() if key in columns}
with db:
    db.execute(
        f"INSERT INTO inbounds ({', '.join(row)}) VALUES ({', '.join('?' * len(row))})",
        list(row.values()),
    )
PY
  echo "Inbound ajouté sur le port $REALITY_PORT ; redémarrage de 3x-ui (quelques secondes de coupure)."
  systemctl restart x-ui
  ok=""
  for _ in $(seq 1 30); do
    if port_busy "$REALITY_PORT" && "$XRAY_BIN" api inbounduser --server "$XRAY_API" --tag "$INBOUND_TAG" >/dev/null 2>&1; then
      ok=1; break
    fi
    sleep 1
  done
  if [[ -z "$ok" ]]; then
    echo "3x-ui n'a pas démarré l'inbound : retour à l'ancienne base." >&2
    cp -a "$BACKUP/x-ui.db" "$XUI_DB"
    systemctl restart x-ui
    die "inbound Reality non créé ; 3x-ui est revenu à son état précédent."
  fi
  if command -v ufw >/dev/null && grep -q '^Status: active' <<<"$(ufw status)"; then
    ufw allow "${REALITY_PORT}/tcp" >/dev/null
  fi
  echo "OK : Xray écoute sur le port $REALITY_PORT."
fi

# ---------------------------------------------------------------- 2b. limites de débit
UPLINK="$(setting NKC_UPLINK_INTERFACE)"
step "Limites de débit (tc)"
if [[ -z "$UPLINK" ]]; then
  echo "NKC_UPLINK_INTERFACE n'est pas réglé : forfaits servis sans plafond de débit."
else
  TC_SCRIPT=/usr/local/sbin/nkc-tc-setup.sh
  if [[ -f "$TC_SCRIPT" ]]; then cp -a "$TC_SCRIPT" "$BACKUP/nkc-tc-setup.sh"; fi
  install -m 0755 "$SOURCE/deploy/nkc_tc_setup.sh" "$TC_SCRIPT"
  if ! systemctl cat nkc-tc.service >/dev/null 2>&1; then
    cat > /etc/systemd/system/nkc-tc.service <<EOF
[Unit]
Description=NKC VPN Traffic Control (IFB + HTB)
After=network-online.target
Wants=network-online.target
Before=${APP_NAME}.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=${TC_SCRIPT}

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable nkc-tc >/dev/null 2>&1
  fi
  # Lancé directement : un redémarrage du service arrêterait aussi l'API qui en dépend.
  if ! NKC_ENV_FILE="$ENV_FILE" bash "$TC_SCRIPT"; then
    if [[ -f "$BACKUP/nkc-tc-setup.sh" ]]; then
      cp -a "$BACKUP/nkc-tc-setup.sh" "$TC_SCRIPT"
      bash "$TC_SCRIPT" || true
    fi
    die "préparation des limites de débit impossible : ancien réglage remis, l'API n'a pas été modifiée."
  fi
  systemctl start nkc-tc >/dev/null 2>&1 || true
fi

# ---------------------------------------------------------------- 3. API
step "API NKC (127.0.0.1:$API_PORT)"
id -u "$APP_USER" >/dev/null 2>&1 || useradd --system --home-dir "$APP_ROOT" --shell /usr/sbin/nologin "$APP_USER"
install -d -o root -g "$APP_USER" -m 0750 "$APP_ROOT" "$ENV_DIR"
install -d -o "$APP_USER" -g "$APP_USER" -m 0700 "$DATA_DIR"
if [[ -d "$APP_ROOT/server" ]]; then cp -a "$APP_ROOT/server" "$BACKUP/server"; fi
if [[ -d "$VENV" ]]; then cp -a "$VENV" "$BACKUP/venv"; fi
if [[ -f "$ENV_FILE" ]]; then cp -a "$ENV_FILE" "$BACKUP/"; fi
if [[ -f "$DATA_DIR/nkc.sqlite3" ]]; then
  python3 - "$DATA_DIR/nkc.sqlite3" "$BACKUP/nkc.sqlite3" <<'PY'
import sqlite3, sys
source, target = sqlite3.connect(sys.argv[1]), sqlite3.connect(sys.argv[2])
with target:
    source.backup(target)
if target.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
    raise SystemExit("sauvegarde de la base invalide")
PY
fi

NEW="$(mktemp -d /var/tmp/nkc-api.XXXXXX)"
trap 'rm -rf "$NEW"' EXIT
install -d -m 0755 "$NEW/server"
install -m 0644 "$SOURCE"/server/*.py "$SOURCE/server/requirements.txt" "$NEW/server/"
rm -f "$NEW"/server/test_*.py "$NEW"/server/fake_xray.py "$NEW"/server/integration_*.py
# Web app (PWA, served on /app/) and the price grid it shows.
cp -a "$SOURCE/server/pwa" "$NEW/server/pwa"
install -m 0644 "$SOURCE/assets/prices.json" "$NEW/server/prices.json"
chmod 0755 "$NEW"

[[ -x "$VENV/bin/python" ]] || python3 -m venv "$VENV"
"$VENV/bin/pip" install --quiet --disable-pip-version-check --upgrade pip
"$VENV/bin/pip" install --quiet --disable-pip-version-check -r "$NEW/server/requirements.txt"

[[ -n "$JWT_SECRET" ]] || JWT_SECRET="$(openssl rand -hex 32)"
if [[ -n "${NKC_ADMIN_PASSWORD:-}" ]]; then
  ADMIN_HASH="$(cd "$NEW" && "$VENV/bin/python" -c \
    'import os; from server.api import hash_password; print(hash_password(os.environ["NKC_ADMIN_PASSWORD"]))')"
fi

umask 027
# Les réglages Xray/Reality sont réécrits ; toute autre ligne existante (forfaits, limite
# de débit, second administrateur, clés…) est gardée telle quelle.
cat > "$ENV_FILE.update" <<EOF
NKC_SERVER_HOST=$NKC_SERVER_HOST
NKC_SERVER_PORT=$REALITY_PORT
NKC_REALITY_SERVER_NAME=$REALITY_SNI
NKC_REALITY_PUBLIC_KEY=$REALITY_PUBLIC_KEY
NKC_REALITY_SHORT_ID=$REALITY_SHORT_ID
NKC_XRAY_FLOW=xtls-rprx-vision
NKC_XRAY_EXECUTABLE=$XRAY_BIN
NKC_XRAY_API_ADDRESS=$XRAY_API
NKC_XRAY_INBOUND_TAG=$INBOUND_TAG
EOF
cat > "$ENV_FILE.defaults" <<EOF
NKC_DATA_DIR=$DATA_DIR
NKC_DATABASE_PATH=$DATA_DIR/nkc.sqlite3
NKC_SERVER_HOST=$NKC_SERVER_HOST
NKC_SERVER_PORT=$REALITY_PORT
NKC_REALITY_SERVER_NAME=$REALITY_SNI
NKC_REALITY_PUBLIC_KEY=$REALITY_PUBLIC_KEY
NKC_REALITY_SHORT_ID=$REALITY_SHORT_ID
NKC_XRAY_FLOW=xtls-rprx-vision
NKC_XRAY_EXECUTABLE=$XRAY_BIN
NKC_XRAY_API_ADDRESS=$XRAY_API
NKC_XRAY_INBOUND_TAG=$INBOUND_TAG
NKC_ADMIN_USER=$ADMIN_USER
NKC_ADMIN_PASSWORD_HASH=$ADMIN_HASH
NKC_JWT_SECRET=$JWT_SECRET
NKC_JWT_HOURS=${JWT_HOURS:-12}
NKC_QUOTA_SYNC_SECONDS=60
NKC_PUBLIC_SITE_URL=https://nkc-vpn.online
EOF
python3 - "$ENV_FILE" "$ENV_FILE.defaults" "$ENV_FILE.update" "$ENV_FILE.new" <<'PY'
import os, sys
current, defaults, update, target = sys.argv[1:]
def read(path):
    pairs = {}
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            key, sep, value = line.rstrip("\n").partition("=")
            if sep and key.strip() and not key.lstrip().startswith("#"):
                pairs[key.strip()] = value
    return pairs
merged = read(defaults)       # valeurs d'une première installation
merged.update(read(current))  # ce qui existe déjà l'emporte
merged.update(read(update))   # sauf les réglages Xray/Reality
with open(target, "w", encoding="utf-8") as out:
    out.writelines(f"{key}={value}\n" for key, value in merged.items())
PY
rm -f "$ENV_FILE.defaults" "$ENV_FILE.update"
chown root:"$APP_USER" "$ENV_FILE.new"
chmod 0640 "$ENV_FILE.new"
umask 022

# Le nouveau code doit gérer un vrai compte Xray avant de remplacer quoi que ce soit.
systemd-run --quiet --wait --pipe --collect \
  --property="User=$APP_USER" --property="EnvironmentFile=$ENV_FILE.new" \
  --property="WorkingDirectory=$NEW" \
  --property="AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW" \
  "$VENV/bin/python" -m server.selftest \
  || { rm -f "$ENV_FILE.new"; die "le test de l'API contre Xray a échoué : l'API n'a pas été modifiée."; }

mv "$ENV_FILE.new" "$ENV_FILE"
rm -rf "$APP_ROOT/server"
cp -a "$NEW/server" "$APP_ROOT/server"
chown -R root:"$APP_USER" "$APP_ROOT/server"
chmod -R u=rwX,g=rX,o= "$APP_ROOT/server"

if [[ -z "$UPDATE" ]]; then
cat > "/etc/systemd/system/${APP_NAME}.service" <<EOF
[Unit]
Description=NKC VPN API
After=network-online.target x-ui.service
Wants=network-online.target

[Service]
Type=simple
User=${APP_USER}
Group=${APP_USER}
WorkingDirectory=${APP_ROOT}
EnvironmentFile=${ENV_FILE}
ExecStart=${VENV}/bin/uvicorn server.api:app --host 127.0.0.1 --port ${API_PORT} --proxy-headers
Restart=on-failure
RestartSec=5
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=${DATA_DIR}
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable "$APP_NAME" >/dev/null 2>&1
fi
systemctl restart "$APP_NAME"
api_healthy() {
  for _ in $(seq 1 20); do
    grep -q '"vless-reality"' <<<"$(curl --fail --silent --max-time 3 "$@" || true)" && return 0
    sleep 1
  done
  return 1
}
if ! api_healthy "http://127.0.0.1:${API_PORT}/health"; then
  journalctl -u "$APP_NAME" -n 30 --no-pager | hide_ips >&2
  if [[ -d "$BACKUP/server" ]]; then
    rm -rf "$APP_ROOT/server"; cp -a "$BACKUP/server" "$APP_ROOT/server"
    if [[ -d "$BACKUP/venv" ]]; then rm -rf "$VENV"; cp -a "$BACKUP/venv" "$VENV"; fi
    if [[ -f "$BACKUP/nkc-api.env" ]]; then cp -a "$BACKUP/nkc-api.env" "$ENV_FILE"; fi
    systemctl restart "$APP_NAME" || true
  fi
  die "l'API ne démarre pas (version précédente remise si elle existait)."
fi
echo "OK : API en service sur le port $API_PORT."

# ---------------------------------------------------------------- 4. nginx et HTTPS
step "nginx : site ${API_DOMAIN}"
if [[ -n "$NGINX_READY" ]]; then
  echo "Déjà servi en HTTPS par un site existant : inchangé."
else
install -d -m 0755 "$ACME_ROOT"
if [[ -f "$NGINX_SITE" ]]; then cp -a "$NGINX_SITE" "$BACKUP/nginx-site"; fi
restore_nginx() {
  if [[ -f "$BACKUP/nginx-site" ]]; then cp -a "$BACKUP/nginx-site" "$NGINX_SITE"; else rm -f "$NGINX_SITE" "$NGINX_LINK"; fi
  nginx -t >/dev/null 2>&1 && systemctl reload nginx
}
http_block() {
  cat <<EOF
server {
    listen 80;
    server_name ${API_DOMAIN};
    location ^~ /.well-known/acme-challenge/ { root ${ACME_ROOT}; }
    location / { return 301 https://\$host\$request_uri; }
}
EOF
}
CERT_DIR="/etc/letsencrypt/live/${API_DOMAIN}"
if [[ ! -f "$CERT_DIR/fullchain.pem" ]]; then
  http_block > "$NGINX_SITE"
  ln -sf "$NGINX_SITE" "$NGINX_LINK"
  nginx -t >/dev/null 2>&1 || { restore_nginx; die "site HTTP refusé par nginx -t : nginx remis à l'état précédent."; }
  systemctl reload nginx
  email_args=(--register-unsafely-without-email)
  if [[ -n "${CERTBOT_EMAIL:-}" ]]; then email_args=(--email "$CERTBOT_EMAIL"); fi
  certbot certonly --webroot -w "$ACME_ROOT" -d "$API_DOMAIN" --non-interactive --agree-tos \
    "${email_args[@]}" --deploy-hook "systemctl reload nginx" \
    || { restore_nginx; die "certificat Let's Encrypt refusé : nginx remis à l'état précédent."; }
fi
{
  http_block
  cat <<EOF

server {
    listen 443 ssl http2;
    server_name ${API_DOMAIN};
    ssl_certificate ${CERT_DIR}/fullchain.pem;
    ssl_certificate_key ${CERT_DIR}/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    client_max_body_size 64k;

    location / {
        proxy_pass http://127.0.0.1:${API_PORT};
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
        proxy_read_timeout 30s;
    }
}
EOF
} > "$NGINX_SITE"
ln -sf "$NGINX_SITE" "$NGINX_LINK"
nginx -t >/dev/null 2>&1 || { restore_nginx; die "site HTTPS refusé par nginx -t : nginx remis à l'état précédent."; }
systemctl reload nginx
fi

# ---------------------------------------------------------------- 5. vérification
step "Vérification"
api_healthy --resolve "${API_DOMAIN}:443:127.0.0.1" "https://${API_DOMAIN}/health" \
  || die "https://${API_DOMAIN}/health ne répond pas comme attendu."
echo "OK : https://${API_DOMAIN}/health répond."
site_code="$(curl --silent --output /dev/null --write-out '%{http_code}' --max-time 10 \
  --resolve "nkc-vpn.online:443:127.0.0.1" https://nkc-vpn.online/ || true)"
echo "Site nkc-vpn.online : HTTP $site_code"
if port_busy 8000; then echo "Port 8000 : toujours en écoute"; else echo "Port 8000 : rien n'écoute"; fi
if port_busy 8443; then
  # Ancienne adresse de l'API, encore utilisée par les versions déjà publiées de l'application.
  if api_healthy --resolve "${API_DOMAIN}:8443:127.0.0.1" "https://${API_DOMAIN}:8443/health"; then
    echo "Ancienne adresse ${API_DOMAIN}:8443 : répond aussi"
  else
    echo "Ancienne adresse ${API_DOMAIN}:8443 : ne répond pas comme attendu" >&2
  fi
fi
echo "Inbounds 3x-ui actifs : $(xui_query "SELECT count(*) FROM inbounds WHERE enable=1;")"
if [[ -n "$UPLINK" ]]; then
  sleep 3
  limited="$(tc class show dev "$UPLINK" | grep -c 'parent 1:1 ' || true)"
  echo "Limites de débit en place : $((limited > 0 ? limited - 1 : 0)) compte(s) (envoi et réception)"
  grep -qE 'connmark|ctinfo' <<<"$(tc filter show dev "$UPLINK" ingress)" \
    || die "la redirection de réception sans marque de connexion : limites de réception inactives."
fi
cat <<EOF

Déploiement réussi.
  API publique : https://${API_DOMAIN}
  VPN          : VLESS/Reality, port ${REALITY_PORT}, inbound ${INBOUND_TAG}
EOF
