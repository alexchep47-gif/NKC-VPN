#!/usr/bin/env bash
# Prépare le noyau pour les limites de débit par compte de l'API NKC.
#
#   nkc_tc_setup.sh [interface_sortante] [interface_ifb]
#
# Sans argument, les interfaces sont lues dans /etc/nkc-vpn/nkc-api.env
# (NKC_UPLINK_INTERFACE, NKC_IFB_INTERFACE). Lancé au démarrage par nkc-tc.service.
#
# Principe (voir server/traffic_shaper.py) :
#   - Xray marque les connexions sortantes de chaque compte (sockopt mark).
#   - Envoi du téléphone : les paquets sortent de l'interface avec cette marque et
#     passent dans la classe du compte (racine 1:).
#   - Réception : la marque est enregistrée sur la connexion (CONNMARK), remise sur
#     les paquets qui reviennent (action connmark à l'entrée), puis ces paquets passent
#     par l'interface IFB où ils trouvent la classe du compte (racine 2:).
#   - Tout le reste (SSH, panneau, connexions des téléphones au serveur) va dans la
#     classe par défaut, sans limite.
# Les classes de chaque compte sont créées par l'API ; ce script repart d'arbres vides,
# l'API les remet à son démarrage.
set -Eeuo pipefail

ENV_FILE="${NKC_ENV_FILE:-/etc/nkc-vpn/nkc-api.env}"
setting() { if [[ -r "$ENV_FILE" ]]; then sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1; fi; }
UPLINK="${1:-$(setting NKC_UPLINK_INTERFACE)}"
IFB="${2:-$(setting NKC_IFB_INTERFACE)}"
IFB="${IFB:-ifb-nkc}"
TOTAL_RATE="10gbit"

die() { echo "nkc-tc : $*" >&2; exit 1; }
[[ "$EUID" -eq 0 ]] || die "à lancer en root."
[[ "$UPLINK" =~ ^[A-Za-z0-9_.:-]{1,15}$ ]] || die "interface sortante absente ou invalide (NKC_UPLINK_INTERFACE)."
[[ "$IFB" =~ ^[A-Za-z0-9_.:-]{1,15}$ && "$IFB" != "$UPLINK" ]] || die "interface IFB invalide."
ip link show "$UPLINK" >/dev/null 2>&1 || die "l'interface $UPLINK n'existe pas."

# Si une étape échoue, l'entrée n'est plus redirigée : le serveur reste joignable,
# seulement sans limite de débit en réception.
undo_ingress() { tc qdisc del dev "$UPLINK" ingress 2>/dev/null || true; }
trap 'undo_ingress; die "échec ligne $LINENO : redirection d entrée retirée, le serveur reste joignable."' ERR

for module in ifb sch_htb sch_ingress cls_fw cls_u32 act_mirred nf_conntrack; do
  if [[ "$module" == ifb ]]; then modprobe ifb numifbs=0; else modprobe "$module"; fi
done

# Deux façons de remettre la marque de la connexion sur un paquet entrant :
# act_connmark, ou act_ctinfo (cpmark) quand le noyau refuse le premier.
# NKC_TC_RESTORE=connmark|ctinfo impose l'une des deux (tests).
restore=()
for choice in ${NKC_TC_RESTORE:-connmark ctinfo}; do
  case "$choice" in
    connmark) modprobe act_connmark 2>/dev/null && restore=(action connmark) ;;
    ctinfo) modprobe act_ctinfo 2>/dev/null && restore=(action ctinfo cpmark) ;;
  esac
  ((${#restore[@]})) && break
done
((${#restore[@]})) || die "ni act_connmark ni act_ctinfo ne se chargent : réception impossible à limiter."

ip link show "$IFB" >/dev/null 2>&1 || ip link add "$IFB" type ifb
ip link set dev "$IFB" up

tree() {
  local device="$1" root="$2"
  tc qdisc del dev "$device" root 2>/dev/null || true
  tc qdisc add dev "$device" root handle "$root:" htb default 2
  tc class add dev "$device" parent "$root:" classid "$root:1" htb rate "$TOTAL_RATE" ceil "$TOTAL_RATE" quantum 200000
  tc class add dev "$device" parent "$root:1" classid "$root:2" htb rate "$TOTAL_RATE" ceil "$TOTAL_RATE" quantum 200000
}
tree "$UPLINK" 1
tree "$IFB" 2

# La marque posée par Xray sur ses sockets est gardée sur la connexion.
for tool in iptables ip6tables; do
  command -v "$tool" >/dev/null || continue
  rule=(-t mangle OUTPUT -m mark ! --mark 0 -j CONNMARK --save-mark)
  "$tool" "${rule[0]}" "${rule[1]}" -C "${rule[@]:2}" 2>/dev/null || "$tool" "${rule[0]}" "${rule[1]}" -A "${rule[@]:2}"
done

# Entrée : remettre la marque de la connexion, puis passer par l'IFB.
undo_ingress
tc qdisc add dev "$UPLINK" handle ffff: ingress
tc filter add dev "$UPLINK" parent ffff: protocol all prio 1 u32 match u32 0 0 \
  "${restore[@]}" action mirred egress redirect dev "$IFB"

grep -qE 'connmark|ctinfo' <<<"$(tc filter show dev "$UPLINK" ingress)" || false
echo "nkc-tc : limites de débit prêtes sur $UPLINK (envoi) et $IFB (réception, ${restore[1]})."
