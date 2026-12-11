#!/usr/bin/env bash
# geoblock.sh - Blocage IPv4 par pays avec ipset + iptables.
#
# Usage : ./geoblock.sh [-o dossier] [-w whitelist.txt] [-a] CC [CC...]
#   -o  dossier de sortie (défaut : ./geoblock-out)
#   -w  fichier d'IP/CIDR à ne jamais bloquer (un par ligne, # = commentaire)
#   -a  applique immédiatement (root, iptables et ipset requis)
#
# Source : https://github.com/ipverse/country-ip-blocks
set -euo pipefail
export LC_ALL=C

BASE_URL="${BASE_URL:-https://raw.githubusercontent.com/ipverse/country-ip-blocks/master/country}"
OUT="./geoblock-out"
WHITELIST=""
APPLY=0
# Filtre strict : ces données finissent dans des fichiers exécutés en root.
RE4='^([0-9]{1,3}\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$'

die()   { echo "Erreur : $*" >&2; exit 1; }
usage() { sed -n '2,9s/^# \{0,1\}//p' "$0"; exit 1; }

while getopts "o:w:ah" opt; do
  case "$opt" in
    o) OUT="$OPTARG" ;;
    w) WHITELIST="$OPTARG" ;;
    a) APPLY=1 ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))
[ $# -ge 1 ] || usage
command -v curl >/dev/null || die "curl est requis"
[ -z "$WHITELIST" ] || [ -r "$WHITELIST" ] || die "whitelist illisible : $WHITELIST"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
: > "$TMP/all"

for arg in "$@"; do
  cc="${arg,,}"
  [[ "$cc" =~ ^[a-z]{2}$ ]] || die "code pays invalide : $arg"
  curl -fsSL --retry 3 --max-time 60 "$BASE_URL/$cc/ipv4-aggregated.txt" -o "$TMP/dl" ||
    die "téléchargement impossible pour ${cc^^}"
  tr -d '\r' < "$TMP/dl" | { grep -E "$RE4" || true; } > "$TMP/cc"
  [ -s "$TMP/cc" ] || die "aucune plage IPv4 pour ${cc^^}"
  cat "$TMP/cc" >> "$TMP/all"
  echo "${cc^^} : $(wc -l < "$TMP/cc") plages"
done

mkdir -p "$OUT"
sort -u "$TMP/all" > "$OUT/blocklist_ipv4.txt"

# Remplacement atomique du set via swap
{
  opts="hash:net family inet hashsize 4096 maxelem 1000000"
  echo "create geoblock4 $opts"
  echo "create geoblock4-tmp $opts"
  echo "flush geoblock4-tmp"
  sed 's/^/add geoblock4-tmp /' "$OUT/blocklist_ipv4.txt"
  echo "swap geoblock4-tmp geoblock4"
  echo "destroy geoblock4-tmp"
} > "$OUT/geoblock.ipset"

{
  cat <<'EOF'
#!/bin/sh
# Usage : ./apply.sh          applique le blocage
#         ./apply.sh remove   le retire
set -eu
DIR="$(cd "$(dirname "$0")" && pwd)"

if [ "${1:-}" = "remove" ]; then
  for parent in INPUT DOCKER-USER; do
    while iptables -D $parent -j GEOBLOCK 2>/dev/null; do :; done
  done
  iptables -F GEOBLOCK 2>/dev/null || true
  iptables -X GEOBLOCK 2>/dev/null || true
  ipset destroy geoblock4 2>/dev/null || true
  echo "Blocage retiré."
  exit 0
fi

# Place le saut vers GEOBLOCK en position 1
hook() {
  iptables -S "$1" >/dev/null 2>&1 || return 0   # chaîne absente (pas de Docker)
  iptables -I "$1" 1 -j GEOBLOCK
  for n in $(iptables -S "$1" | awk '/^-A/ {i++; if (i>1 && / -j GEOBLOCK$/) print i}' | sort -rn); do
    iptables -D "$1" "$n"
  done
  echo "GEOBLOCK en tête de $1"
}

ipset -exist restore < "$DIR/geoblock.ipset"
iptables -N GEOBLOCK 2>/dev/null || true
iptables -F GEOBLOCK
iptables -A GEOBLOCK -i lo -j RETURN
iptables -A GEOBLOCK -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
EOF
  if [ -n "$WHITELIST" ]; then
    sed 's/#.*//; s/[[:space:]]//g' "$WHITELIST" | { grep -E "$RE4" || true; } |
      sed 's/.*/iptables -A GEOBLOCK -s & -j RETURN/'
  fi
  cat <<'EOF'
iptables -A GEOBLOCK -m set --match-set geoblock4 src -j DROP
hook INPUT
hook DOCKER-USER
echo "Blocage appliqué."
EOF
} > "$OUT/apply.sh"
chmod +x "$OUT/apply.sh"

echo "$(wc -l < "$OUT/blocklist_ipv4.txt") plages dans $OUT"

if [ "$APPLY" = 1 ]; then
  [ "$(id -u)" = 0 ] || die "-a nécessite root"
  for c in iptables ipset; do
    command -v "$c" >/dev/null || die "$c est requis"
  done
  "$OUT/apply.sh"
fi
