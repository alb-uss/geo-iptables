#!/usr/bin/env bash
# Génère une whitelist IPv4 à partir d'ASN (et d'IP/CIDR ajoutées telles quelles).
# Usage : ./asn-whitelist.sh [-o whitelist.txt] AS3215 12322 [203.0.113.5 ...]
set -euo pipefail
export LC_ALL=C

BASE_URL="${BASE_URL:-https://raw.githubusercontent.com/ipverse/as-ip-blocks/master/as}"
OUT="whitelist.txt"
RE4='^([0-9]{1,3}\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$'
die() { echo "Erreur : $*" >&2; exit 1; }

while getopts "o:" opt; do
  case "$opt" in o) OUT="$OPTARG" ;; *) die "option inconnue" ;; esac
done
shift $((OPTIND - 1))
[ $# -ge 1 ] || die "usage : $0 [-o fichier] ASN|IP [...]"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
: > "$TMP/all"

for arg in "$@"; do
  if [[ "$arg" =~ $RE4 ]]; then
    echo "$arg" >> "$TMP/all"
  elif [[ "${arg^^}" =~ ^(AS)?([0-9]+)$ ]]; then
    asn="${BASH_REMATCH[2]}"
    curl -fsSL --retry 3 --max-time 60 "$BASE_URL/$asn/ipv4-aggregated.txt" -o "$TMP/dl" ||
      die "téléchargement impossible pour AS$asn"
    tr -d '\r' < "$TMP/dl" | { grep -E "$RE4" || true; } > "$TMP/as"
    [ -s "$TMP/as" ] || die "aucune plage IPv4 pour AS$asn"
    cat "$TMP/as" >> "$TMP/all"
    echo "AS$asn : $(wc -l < "$TMP/as") plages"
  else
    die "argument invalide : $arg"
  fi
done

sort -u "$TMP/all" > "$OUT"   # écrit seulement si tout a réussi
echo "$(wc -l < "$OUT") entrées dans $OUT"
