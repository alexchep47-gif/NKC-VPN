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

section "Pare-feu"
if command -v ufw >/dev/null; then ufw status | head -n 1; else echo "ufw absent"; fi

echo
echo "Inspection terminée : rien n'a été modifié."
