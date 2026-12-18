#!/usr/bin/env bash
# Décrit le VPS sans rien modifier : ports, nginx, inbounds 3x-ui, API existante.
#
#   sudo bash deploy/inspect_server.sh
#
# Le dépôt est public et ses journaux GitHub Actions aussi : ce script n'affiche
# ni adresse IP, ni chemin du panneau, ni identifiant de compte, ni clé.
set -Euo pipefail

XUI_DB="${XUI_DB:-/etc/x-ui/x-ui.db}"
API_DOMAIN="${API_DOMAIN:-api.nkc-vpn.online}"
SITE_DOMAIN="${SITE_DOMAIN:-nkc-vpn.online}"
WS_DOMAIN="${WS_DOMAIN:-nkcvpn.nkc-vpn.online}"

hide_ips() { sed -E 's/([0-9]{1,3}\.){3}[0-9]{1,3}/<ip>/g; s/\[[0-9a-fA-F:]+\]/[<ipv6>]/g'; }
section() { printf '\n===== %s =====\n' "$1"; }

[[ "$EUID" -eq 0 ]] || { echo "Lance ce script en root." >&2; exit 1; }

section "Système"
. /etc/os-release && echo "$PRETTY_NAME"
echo "Python : $(python3 --version 2>&1)"
for tool in nginx certbot sqlite3 ufw openssl; do
  if command -v "$tool" >/dev/null; then echo "présent : $tool"; else echo "absent  : $tool"; fi
done

section "Ports TCP en écoute (programme)"
ss -ltnpH | awk '{split($6, p, "\""); print $4, p[2]}' | hide_ips | sort -u

section "Ce qui écoute sur le port 8000"
pid="$(ss -ltnpH 'sport = :8000' | grep -o 'pid=[0-9]*' | head -n 1 | cut -d= -f2)"
if [[ -n "$pid" ]]; then
  echo "programme : $(readlink -f "/proc/$pid/exe" 2>/dev/null)"
  echo "dossier   : $(readlink -f "/proc/$pid/cwd" 2>/dev/null)"
  unit="$(ps -o unit= -p "$pid" 2>/dev/null | xargs)"
  echo "service   : ${unit:-aucun (lancé à la main ?)}"
  # Seul le nom du module ASGI est affiché : les arguments peuvent contenir des secrets.
  tr '\0' ' ' < "/proc/$pid/cmdline" | grep -oE '[A-Za-z0-9_.]+:app' | head -n 1 | sed 's/^/application : /'
else
  echo "rien"
fi
for name in nkc-api nkc-vpn-api; do
  systemctl cat "$name.service" >/dev/null 2>&1 && echo "service systemd existant : $name ($(systemctl is-active "$name"))"
done

section "API existante (service nkc-api)"
if systemctl cat nkc-api.service >/dev/null 2>&1; then
  echo "actif : $(systemctl is-active nkc-api) ; démarrage auto : $(systemctl is-enabled nkc-api 2>/dev/null)"
  # Fichier d'unité : les valeurs des lignes Environment= sont masquées.
  systemctl cat nkc-api.service \
    | sed -E 's/^(Environment=[A-Za-z_]+)=.*/\1=<masqué>/; s/^(Environment="?[A-Za-z_]+)=[^"]*"?/\1=<masqué>/' | hide_ips
  root="$(systemctl show nkc-api --property=WorkingDirectory --value)"
  for env_file in $(systemctl show nkc-api --property=EnvironmentFiles --value | grep -oE '/[^ ]+'); do
    [[ -r "$env_file" ]] || { echo "fichier d'environnement absent : $env_file"; continue; }
    echo "--- $env_file (valeurs non secrètes seulement)"
    while IFS='=' read -r key value; do
      [[ "$key" =~ ^[A-Z_][A-Z0-9_]*$ ]] || continue
      case "$key" in
        NKC_XRAY_INBOUND_TAG|NKC_SERVER_PORT|NKC_DATA_DIR|NKC_DATABASE_PATH|NKC_XRAY_API_ADDRESS|\
        NKC_XRAY_EXECUTABLE|NKC_REALITY_SERVER_NAME|NKC_XRAY_FLOW|NKC_JWT_HOURS|NKC_QUOTA_SYNC_SECONDS|NKC_PUBLIC_SITE_URL)
          echo "$key=$value" | hide_ips ;;
        *) echo "$key=<${#value} caractères>" ;;
      esac
    done < "$env_file"
  done
  if [[ -n "$root" && -d "$root" ]]; then
    echo "--- contenu de $root"
    find "$root" -mindepth 1 -maxdepth 1 -printf '%M %f\n' | sort -k2
    if [[ -d "$root/server" ]]; then
      echo "--- empreintes du code (à comparer avec le dépôt)"
      (cd "$root/server" && sha256sum ./*.py 2>/dev/null | awk '{print substr($1,1,16), $2}')
    fi
    if [[ -d "$root/.git" ]]; then
      echo "dépôt git : $(git -C "$root" log -1 --format='%h %cs %s' 2>/dev/null)"
    fi
  fi
  echo "--- bases SQLite de l'API"
  while IFS= read -r db; do
    tables="$(sqlite3 -readonly "$db" "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name;" 2>/dev/null | tr '\n' ' ')"
    users="$(sqlite3 -readonly "$db" "SELECT count(*) FROM users;" 2>/dev/null || echo '-')"
    echo "$db : $(stat -c %s "$db") octets ; tables : ${tables:-?}; comptes : $users"
  done < <(find /opt/nkc-vpn /var/lib/nkc-vpn /etc/nkc-vpn -maxdepth 3 \( -name '*.sqlite3' -o -name '*.db' \) 2>/dev/null)
  echo "--- /health local"
  curl --silent --max-time 5 http://127.0.0.1:8000/health | hide_ips | sed -E 's/"(public_key|publicKey|short_id|shortId)":"[^"]*"/"\1":"<masqué>"/g'
  echo
  echo "--- derniers journaux"
  journalctl -u nkc-api -n 15 --no-pager 2>/dev/null | cut -c 1-220 | hide_ips \
    | sed -E 's/\?[^ "]*//; s/NKC(-[0-9A-Fa-f]{4})+/<jeton>/g'
else
  echo "aucun service nkc-api"
fi

section "Sites nginx de ${API_DOMAIN} (blocs complets, sans chemins de certificats)"
nginx -T 2>/dev/null | awk -v d="$API_DOMAIN" '
  /^# configuration file / { file = $4 }
  /^[[:space:]]*server[[:space:]]*\{/ { inblock = 1; depth = 0; buf = "" }
  inblock { buf = buf "\n" $0; depth += gsub(/\{/, "{"); depth -= gsub(/\}/, "}");
            if (depth == 0) { if (buf ~ ("server_name[^;]*" d)) print "# " file buf; inblock = 0 } }
' | grep -vE 'ssl_certificate|ssl_dhparam' | hide_ips

section "nginx"
if command -v nginx >/dev/null; then
  nginx -t 2>&1 | tail -n 1
  nginx -T 2>/dev/null \
    | grep -E '^# configuration file|^\s*(listen|server_name|ssl_protocols|proxy_pass|include\s+/etc/nginx/(sites|conf))' \
    | sed -E 's/^\s+/  /' | hide_ips
  if grep -qE "server_name[^;]*\b${API_DOMAIN//./\\.}\b" <<<"$(nginx -T 2>/dev/null)"; then
    echo "ATTENTION : ${API_DOMAIN} est déjà déclaré dans nginx."
  fi
else
  echo "nginx absent"
fi

section "Port 80 et accès WebSocket (${WS_DOMAIN})"
# Les chemins des locations ne sont jamais affichés : seulement leur empreinte.
nginx -T 2>/dev/null | awk '
  /^# configuration file / { file = $4 }
  /^[[:space:]]*(stream|http)[[:space:]]*\{/ { print "bloc " $1 " dans " file }
  /^[[:space:]]*listen[[:space:]]/ && /(^|[^0-9])80([^0-9]|$)/ { gsub(/^[[:space:]]+/, ""); print file ": " $0 }
'
echo "--- locations du site ${WS_DOMAIN} (chemins masqués)"
nginx -T 2>/dev/null | awk -v d="$WS_DOMAIN" '
  /^[[:space:]]*server[[:space:]]*\{/ { inblock = 1; depth = 0; buf = "" }
  inblock { buf = buf "\n" $0; depth += gsub(/\{/, "{"); depth -= gsub(/\}/, "}");
            if (depth == 0) { if (buf ~ ("server_name[^;]*" d)) print buf; inblock = 0 } }
' | python3 -c '
import hashlib, re, sys
for line in sys.stdin:
    s = line.strip()
    m = re.match(r"location\s+(\S+\s+)?(\S+)\s*\{", s)
    if m:
        print("  location", (m.group(1) or "").strip(), "#" + hashlib.sha256(m.group(2).encode()).hexdigest()[:8], "(longueur %d)" % len(m.group(2)))
    elif re.match(r"(listen|proxy_pass|proxy_http_version|proxy_set_header\s+(Upgrade|Connection)|return|http2)\b", s):
        print("   ", re.sub(r"([0-9]{1,3}\.){3}[0-9]{1,3}", "<ip>", s))
'
echo "--- écoute IPv6 sur 80 : $(ss -ltnH 'sport = :80' | grep -c '\[' || true) ; IPv4 : $(ss -ltnH 'sport = :80' | grep -vc '\[' || true)"
echo "--- 3x-ui : inbounds sur 127.0.0.1:10081/10082"
sqlite3 -readonly "$XUI_DB" "SELECT id, tag, protocol, port, listen, enable FROM inbounds WHERE port IN (10081, 10082);" 2>/dev/null | hide_ips || true
echo "--- certificats Let's Encrypt (méthode de renouvellement)"
for conf in /etc/letsencrypt/renewal/*.conf; do
  [[ -f "$conf" ]] || continue
  printf '%s : %s %s\n' "$(basename "$conf" .conf)" \
    "$(sed -n 's/^authenticator *= *//p' "$conf")" "$(sed -n 's/^http01_port *= *//p' "$conf")"
  domain="$(basename "$conf" .conf)"
  [[ -f "/etc/letsencrypt/live/$domain/cert.pem" ]] && \
    echo "  expire : $(openssl x509 -enddate -noout -in "/etc/letsencrypt/live/$domain/cert.pem" | cut -d= -f2)"
done
systemctl list-timers 2>/dev/null | grep -i certbot | awk '{print "  minuterie :", $NF}' || true
echo "--- TLS de ${WS_DOMAIN} sur 127.0.0.1:443"
echo | timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$WS_DOMAIN" 2>/dev/null \
  | openssl x509 -noout -subject -ext subjectAltName -enddate 2>/dev/null | hide_ips || echo "aucun certificat"
echo "--- version nginx : $(nginx -v 2>&1 | cut -d/ -f2)"
nginx -V 2>&1 | grep -oE -- '--with-stream_ssl_preread_module|--with-stream=dynamic|--with-stream\b' | sort -u | tr '\n' ' '; echo

section "TLS 1.3 de ${SITE_DOMAIN} sur ce serveur (cible Reality possible)"
if echo | timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$SITE_DOMAIN" -tls1_3 >/dev/null 2>&1; then
  echo "oui : 127.0.0.1:443 répond en TLS 1.3 pour ${SITE_DOMAIN}"
else
  echo "non : nginx ne répond pas en TLS 1.3 pour ${SITE_DOMAIN}"
fi

section "DNS de ${API_DOMAIN}"
resolved="$(getent ahostsv4 "$API_DOMAIN" | awk '{print $1}' | sort -u)"
if [[ -z "$resolved" ]]; then
  echo "aucun enregistrement A : à créer vers ce serveur"
elif grep -qxF "$(head -n 1 <<<"$resolved")" <<<"$(ip -4 -o addr show | awk '{print $4}' | cut -d/ -f1)"; then
  echo "pointe vers ce serveur"
else
  echo "pointe ailleurs (proxy Cloudflare ? il faut « DNS only »)"
fi

section "Inbounds 3x-ui"
if [[ -r "$XUI_DB" ]]; then
  python3 - "$XUI_DB" <<'PY'
import json, sqlite3, sys
db = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
db.row_factory = sqlite3.Row
for row in db.execute("SELECT * FROM inbounds ORDER BY id"):
    def load(name):
        try:
            return json.loads(row[name] or "{}")
        except (ValueError, IndexError, KeyError):
            return {}
    stream, settings = load("stream_settings"), load("settings")
    network = stream.get("network", "?")
    security = stream.get("security", "?")
    extra = ""
    transport = stream.get(f"{network}Settings") or {}
    if isinstance(transport, dict) and transport.get("path"):
        extra += f" chemin={transport['path']}"
    if security == "reality":
        reality = stream.get("realitySettings", {})
        extra += f" cible={reality.get('dest') or reality.get('target')} sni={','.join(reality.get('serverNames', []))}"
    if security == "tls":
        names = stream.get("tlsSettings", {}).get("serverName", "")
        extra += f" sni={names}"
    listen = row["listen"] or "*"
    if listen not in ("*", "127.0.0.1", "0.0.0.0", "::"):
        listen = "<ip publique>"
    clients = settings.get("clients")
    flows = sorted({c.get("flow", "") for c in clients or [] if isinstance(c, dict)} - {""})
    print(
        f"id={row['id']} on={row['enable']} tag={row['tag']} {row['protocol']} "
        f"port={row['port']} écoute={listen} réseau={network} sécurité={security}"
        f" comptes={len(clients) if isinstance(clients, list) else '-'}"
        f"{' flow=' + ','.join(flows) if flows else ''}{extra}"
    )
PY
else
  echo "base 3x-ui illisible : $XUI_DB"
fi

section "Xray de 3x-ui"
xray_bins=(/usr/local/x-ui/bin/xray-*)
if [[ -e "${xray_bins[0]}" ]]; then printf '%s\n' "${xray_bins[@]##*/}"; else echo "binaire xray introuvable dans /usr/local/x-ui/bin"; fi
if grep -qF 127.0.0.1 <<<"$(ss -ltnH 'sport = :62789')"; then echo "API Xray : 127.0.0.1:62789 en écoute"; else echo "API Xray : 62789 pas en écoute"; fi

section "Comptes clients actifs dans Xray (inbound géré par l'API)"
api_env=/etc/nkc-vpn/nkc-api.env
if [[ -r "$api_env" ]]; then
  tag="$(sed -n 's/^NKC_XRAY_INBOUND_TAG=//p' "$api_env" | tail -n 1)"
  bin="$(sed -n 's/^NKC_XRAY_EXECUTABLE=//p' "$api_env" | tail -n 1)"
  db="$(sed -n 's/^NKC_DATABASE_PATH=//p' "$api_env" | tail -n 1)"
  in_xray="$("$bin" api inbounduser --server 127.0.0.1:62789 --tag "$tag" 2>/dev/null | grep -c '"email"' || true)"
  echo "inbound $tag : $in_xray compte(s) dans Xray"
  if [[ -r "$db" ]]; then
    echo "base de l'API : $(sqlite3 -readonly "$db" "SELECT count(*) FROM tokens;" 2>/dev/null) jeton(s), dont $(sqlite3 -readonly "$db" "SELECT count(*) FROM tokens WHERE xray_uuid IS NOT NULL AND xray_uuid != '';" 2>/dev/null) avec un compte Xray, dont $(sqlite3 -readonly "$db" "SELECT count(*) FROM tokens WHERE xray_email IS NOT NULL AND xray_active=1;" 2>/dev/null) actif(s)"
  fi
else
  echo "pas de fichier $api_env"
fi

section "Limite de débit (nkc-tc, tc, marques)"
if systemctl cat nkc-tc.service >/dev/null 2>&1; then
  echo "nkc-tc : $(systemctl is-active nkc-tc) ; démarrage auto : $(systemctl is-enabled nkc-tc 2>/dev/null)"
  systemctl cat nkc-tc.service | hide_ips
  # Scripts lancés par le service (fichiers locaux seulement).
  for script in $(systemctl show nkc-tc --property=ExecStart --property=ExecStartPre --property=ExecStop --value \
      | grep -oE 'path=[^ ;]+|argv\[\]=[^;]*' | grep -oE '/[^ ;]+\.(sh|py)' | sort -u); do
    [[ -r "$script" ]] && { echo "--- $script"; hide_ips < "$script"; }
  done
else
  echo "aucun service nkc-tc"
fi
if [[ -r "$api_env" ]]; then
  for dev in "$(sed -n 's/^NKC_UPLINK_INTERFACE=//p' "$api_env" | tail -n 1)" "$(sed -n 's/^NKC_IFB_INTERFACE=//p' "$api_env" | tail -n 1)"; do
    [[ -n "$dev" ]] || continue
    echo "--- tc sur $dev"
    tc qdisc show dev "$dev" 2>&1 | hide_ips
    echo "classes : $(tc class show dev "$dev" 2>/dev/null | wc -l) ; filtres : $(tc filter show dev "$dev" 2>/dev/null | grep -c 'handle' || true)"
    tc class show dev "$dev" 2>/dev/null | head -n 6
  done
  echo "--- tc ingress"
  for dev in $(ip -o link show | awk -F': ' '{print $2}' | cut -d@ -f1); do
    if [[ -n "$(tc filter show dev "$dev" ingress 2>/dev/null)" ]]; then
      echo "$dev :"; tc filter show dev "$dev" ingress 2>/dev/null | hide_ips | head -n 12
    fi
  done
fi
echo "--- iptables mangle (règles de marque)"
iptables -t mangle -S 2>/dev/null | grep -iE 'mark|connmark' | hide_ips | head -n 20
echo "--- nftables (marques)"
nft list ruleset 2>/dev/null | grep -iE 'mark' | hide_ips | head -n 20

section "Noyau et modules de limite de débit"
echo "noyau en marche : $(uname -r)"
echo "dossiers de modules : $(find /lib/modules -mindepth 1 -maxdepth 1 -printf '%f ' 2>/dev/null)"
for module in ifb sch_htb cls_fw act_mirred act_connmark act_ct act_ctinfo nf_conntrack; do
  if grep -qw "^$module" /proc/modules; then state="chargé"
  elif modinfo "$module" >/dev/null 2>&1; then state="disponible ($(modinfo -F vermagic "$module" 2>/dev/null | awk '{print $1}'))"
  else state="absent"; fi
  echo "$module : $state"
done
echo "--- chargement prévu (simulation, rien n'est chargé)"
for module in act_connmark act_ctinfo act_ct; do modprobe -n -v "$module" 2>&1 | sed "s|^|$module : |"; done
grep -rhs -E 'connmark|act_ct|blacklist|install' /etc/modprobe.d /lib/modprobe.d 2>/dev/null | grep -vE '^\s*#' | head -n 10
echo "verrouillage du noyau : $(cat /sys/kernel/security/lockdown 2>/dev/null || echo inconnu)"
echo "chargement de modules : $(cat /proc/sys/kernel/modules_disabled 2>/dev/null)"
echo "--- espace disque"
df -h / /var /boot 2>/dev/null | awk 'NR==1 || !seen[$1]++'
echo "--- intégrité des fichiers du noyau en marche (dpkg --verify)"
ko="/lib/modules/$(uname -r)/kernel/net/sched/act_connmark.ko"
echo "act_connmark.ko : $(stat -c %s "$ko" 2>/dev/null) octets, $(file -b "$ko" 2>/dev/null | cut -c1-60)"
package="$(dpkg -S "$ko" 2>/dev/null | cut -d: -f1)"
if [[ -n "$package" ]]; then
  broken="$(dpkg --verify "$package" 2>/dev/null)"
  echo "paquet $package : $(grep -c . <<<"$broken" || true) fichier(s) différent(s) de l'original"
  head -n 10 <<<"$broken"
fi
echo "--- derniers messages du noyau"
dmesg 2>/dev/null | tail -n 15 | hide_ips

section "Compteurs de trafic Xray par compte"
if [[ -r "$api_env" ]]; then
  stats="$("$bin" api statsquery --server 127.0.0.1:62789 -pattern 'user>>>' 2>/dev/null || true)"
  echo "compteurs par compte : $(grep -c '"name"' <<<"$stats" || true)"
  grep -oE '"name": *"user>>>[^"]*' <<<"$stats" | sed -E 's/user>>>[^>]*>>>/user>>><compte>>>/' | sort | uniq -c | head
fi
python3 - "$XUI_DB" <<'PY'
import json, sqlite3, sys
db = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
row = db.execute("SELECT value FROM settings WHERE key='xrayTemplateConfig'").fetchone()
if not row:
    print("modèle Xray de 3x-ui : valeur par défaut (non modifiée)")
else:
    config = json.loads(row[0])
    print("policy :", json.dumps(config.get("policy", {}), sort_keys=True))
    print("stats :", "présent" if "stats" in config else "absent")
    print("routing : %d règle(s) ; outbounds : %s" % (
        len(config.get("routing", {}).get("rules", [])),
        [o.get("tag") for o in config.get("outbounds", [])]))
PY

section "Pare-feu"
if command -v ufw >/dev/null; then ufw status | head -n 1; else echo "ufw absent"; fi

echo
echo "Inspection terminée : rien n'a été modifié."
