#!/usr/bin/env bash
# Met à jour l'API NKC déjà installée sur le VPS.
#
#   sudo bash update_nkc_api.sh             met à jour
#   sudo bash update_nkc_api.sh --check     diagnostic seul, ne change rien
#
# Sauvegarde le code, la configuration et la base, teste le nouveau code contre
# Xray avant de redémarrer, et revient à l'ancienne version si l'API ne répond
# plus. Ne touche ni à x-ui, ni à la configuration Xray, ni au pare-feu.
set -Eeuo pipefail

REPO_URL="${REPO_URL:-https://github.com/alexchep47-gif/NKC-VPN.git}"
REPO_REF="${REPO_REF:-main}"
BACKUP_ROOT="${BACKUP_ROOT:-/var/backups/nkc-vpn}"
MODE="${1:-update}"

die() { echo "ARRET : $*" >&2; exit 1; }
[[ "$MODE" == "update" || "$MODE" == "--check" ]] || die "option inconnue : $MODE"
[[ "$EUID" -eq 0 ]] || die "lance ce script avec sudo."
for tool in systemctl systemd-run git curl install; do
  command -v "$tool" >/dev/null || die "commande absente : $tool"
done

SERVICE=""
for name in nkc-api nkc-vpn-api; do
  if systemctl cat "$name.service" >/dev/null 2>&1; then SERVICE="$name"; break; fi
done
[[ -n "$SERVICE" ]] || die "service nkc-api introuvable. Lance d'abord deploy/install_nkc_api.sh."

property() { systemctl show "$SERVICE" --property="$1" --value; }
APP_ROOT="$(property WorkingDirectory)"
SERVICE_USER="$(property User)"; SERVICE_USER="${SERVICE_USER:-root}"
ENV_FILE="$(property EnvironmentFiles | awk '{print $1; exit}')"
PYTHON="$(property ExecStart | sed -n 's/.*path=\([^ ;]*\)\/[^ ;]*.*/\1/p' | head -n 1)/python"
# Le port vient du service lui-même : 8000 peut appartenir à un autre programme.
API_PORT="$(property ExecStart | grep -oE -- '--port [0-9]+' | awk '{print $2}' | head -n 1 || true)"
HEALTH_URL="${HEALTH_URL:-http://127.0.0.1:${API_PORT:-8000}/health}"
[[ -d "$APP_ROOT/server" ]] || die "dossier $APP_ROOT/server introuvable."
[[ -f "$ENV_FILE" ]] || die "fichier de configuration du service introuvable."
[[ -x "$PYTHON" ]] || die "environnement Python introuvable ($PYTHON)."

# Même utilisateur, mêmes droits et même configuration que le service réel.
selftest() {
  systemd-run --quiet --wait --pipe --collect \
    --property="User=$SERVICE_USER" \
    --property="EnvironmentFile=$ENV_FILE" \
    --property="WorkingDirectory=$1" \
    --property="AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW" \
    "$PYTHON" -m server.selftest
}
healthy() {
  for _ in $(seq 1 15); do
    curl --fail --silent --max-time 3 "$HEALTH_URL" >/dev/null && return 0
    sleep 1
  done
  return 1
}

echo "Service : $SERVICE (utilisateur $SERVICE_USER)"
WORK="$(mktemp -d /var/tmp/nkc-update.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
git clone --quiet "$REPO_URL" "$WORK/repo"
git -C "$WORK/repo" checkout --quiet --detach "$REPO_REF" 2>/dev/null \
  || git -C "$WORK/repo" checkout --quiet --detach "origin/$REPO_REF" \
  || die "version $REPO_REF introuvable dans le dépôt."
[[ -f "$WORK/repo/server/selftest.py" ]] || die "la version $REPO_REF est trop ancienne pour ce script."
install -d -m 0755 "$WORK/new/server"
install -m 0644 "$WORK"/repo/server/*.py "$WORK/repo/server/requirements.txt" "$WORK/new/server/"
rm -f "$WORK"/new/server/test_*.py "$WORK"/new/server/fake_xray.py "$WORK"/new/server/integration_*.py
touch "$WORK/new/server/__init__.py"
chmod 0755 "$WORK"
echo "Nouvelle version : $(git -C "$WORK/repo" log -1 --format='%h %s')"

if ! selftest "$WORK/new"; then
  echo
  echo "L'API ne peut pas gérer les comptes Xray avec la configuration actuelle."
  echo "Vérifie dans $ENV_FILE : NKC_XRAY_EXECUTABLE, NKC_XRAY_API_ADDRESS, NKC_XRAY_INBOUND_TAG."
  die "rien n'a été modifié."
fi
if [[ "$MODE" == "--check" ]]; then echo "Diagnostic réussi, rien n'a été modifié."; exit 0; fi

BACKUP="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"
install -d -m 0700 "$BACKUP_ROOT" "$BACKUP"
cp -a "$APP_ROOT/server" "$BACKUP/server"
cp -a "$ENV_FILE" "$BACKUP/"
DATABASE="$(sed -n 's/^NKC_DATABASE_PATH=//p' "$ENV_FILE" | tail -n 1 | tr -d "\"'")"
if [[ -n "$DATABASE" && -f "$DATABASE" ]]; then
  "$PYTHON" - "$DATABASE" "$BACKUP/nkc.sqlite3" <<'PY'
import sqlite3
import sys

source, target = sqlite3.connect(sys.argv[1]), sqlite3.connect(sys.argv[2])
with target:
    source.backup(target)
if target.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
    raise SystemExit("Sauvegarde de la base invalide")
PY
fi
echo "Sauvegarde : $BACKUP"

rollback() {
  trap - ERR
  echo "La nouvelle version ne démarre pas : retour à l'ancienne." >&2
  rm -rf "$APP_ROOT/server"
  cp -a "$BACKUP/server" "$APP_ROOT/server"
  systemctl restart "$SERVICE" || true
  healthy && echo "Ancienne version rétablie." >&2
  die "mise à jour annulée. Détails : journalctl -u $SERVICE -n 50"
}
trap rollback ERR

"$PYTHON" -m pip install --quiet --disable-pip-version-check -r "$WORK/new/server/requirements.txt"
OWNER="$(stat -c '%u:%g' "$APP_ROOT/server")"
rm -rf "$APP_ROOT/server"
cp -a "$WORK/new/server" "$APP_ROOT/server"
chown -R "$OWNER" "$APP_ROOT/server"
systemctl restart "$SERVICE"
healthy || rollback
trap - ERR

echo "Mise à jour réussie. Les comptes actifs sont remis dans Xray sous une minute."
