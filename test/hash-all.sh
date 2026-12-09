#!/usr/bin/env bash
# hash-all.sh -- xxHash every ISO in a directory list and emit one comparison
# table. Use it for the "all sources vs all builds" cross-check: xxh64 columns
# are compared in a matrix so you can see at a glance that no build is a
# byte-identical copy of a source.
#
# Usage:
#   ./test/hash-all.sh [--out FILE] <dir-or-iso>...
#
#   ./test/hash-all.sh /mnt/data4t/火狐下载 /mnt/data4t/winslim-out
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$ROOT/lib/common.sh"

gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
OUT="$ROOT/out/HASHES.md"
FILES=()
while (($#)); do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    *) FILES+=("$1"); shift ;;
  esac
done
((${#FILES[@]})) || die "usage: $0 [--out FILE] <dir-or-iso>..."

XXH=""
for c in xxhsum xxh64sum; do command -v "$c" >/dev/null 2>&1 && XXH="$c" && break; done
[ -n "$XXH" ] || die "xxhsum not found (./bootstrap.sh core)"

collect() {
  local p="$1"
  if [ -d "$p" ]; then
    find "$p" -maxdepth 2 -type f -iname '*.iso' -size +100M 2>/dev/null | sort
  elif [ -f "$p" ]; then
    printf '%s\n' "$p"
  fi
}

declare -a ISO=()
while IFS= read -r f; do ISO+=("$f"); done < <(for p in "${FILES[@]}"; do collect "$p"; done)
((${#ISO[@]})) || die "no .iso files found"

mkdir -p "$(dirname "$OUT")"
{
  echo "# xxHash inventory"
  echo
  echo "Generated: $(date -Is)"
  echo "Algorithm: XXH64 (fast, non-cryptographic) and XXH3-128"
  echo
  echo "| # | file | size | xxh64 | xxh3-128 |"
  echo "|---|---|---|---|---|"
  i=0
  for f in "${ISO[@]}"; do
    i=$((i+1))
    if [ "$XXH" = "xxhsum" ]; then
      read -r h64 h3 <<<"$(xxhsum -H0 -H3 "$f" 2>/dev/null | awk '{print $1, $2}' | tr '\n' ' ')"
      h64="$(xxhsum -H0 "$f" | awk '{print $1}')"
      h3="$(xxhsum -H3 "$f" | awk '{print $1}')"
    else
      h64="$(xxh64sum "$f" | awk '{print $1}')"; h3="-"
    fi
    printf '| %d | %s | %s | `%s` | `%s` |\n' "$i" "$(basename "$f")" "$(human "$(stat -c%s "$f")")" "$h64" "$h3"
  done
  echo
  echo "## Duplicate check"
  echo
  dups="$(for f in "${ISO[@]}"; do xxhsum -H0 "$f" | awk '{print $1}'; done | sort | uniq -d)"
  if [ -z "$dups" ]; then
    echo "No two files share an xxh64 -- every build is distinct."
  else
    echo "WARNING: duplicate xxh64 values found:"
    echo '```'
    echo "$dups"
    echo '```'
  fi
} | tee "$OUT"

ok "written: $OUT"
