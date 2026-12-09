#!/usr/bin/env bash
# matrix.sh -- build a slimmed ISO from every source ISO in a list, then emit a
# hash matrix (sources x builds) so you can see at a glance that:
#   * every build differs from its source (the slim step actually did something)
#   * no two builds collide (different editions produce different images)
#
# Hashes are xxHash (xxh64 for the matrix, xxh3-128 recorded per build), not
# SHA256: on 8 GB images xxHash is CPU-trivial and the wall time is dominated by
# disk I/O instead of hashing.
#
# Usage:
#   ./test/matrix.sh --sources ./sources.txt [--outdir DIR] [--keep-all]
#
# sources.txt format (one per line, `#` comments allowed):
#   name | /path/to/source.iso
#   CN-PRO-TEGONG | /mnt/data4t/Win11Build/iso/Windows11_ChinaOnly_professional_x64_zh-cn_26300_9457.iso
#   EN-MULTI      | /mnt/data4t/火狐下载/win11-en-us.iso
#
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$ROOT/lib/common.sh"

gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
SOURCES=""; OUTDIR="$ROOT/out"; EXTRA=""
while (($#)); do
  case "$1" in
    --sources) SOURCES="$2"; shift 2 ;;
    --outdir)  OUTDIR="$2"; shift 2 ;;
    --keep-all) EXTRA="--keep-all"; shift ;;
    *) shift ;;
  esac
done
[ -n "$SOURCES" ] || die "usage: $0 --sources <file> [--outdir DIR]"
require_file "$SOURCES"
mkdir -p "$OUTDIR"

XXH=""
for c in xxhsum xxh64sum; do command -v "$c" >/dev/null 2>&1 && XXH="$c" && break; done
[ -n "$XXH" ] || die "xxhsum not found (./bootstrap.sh core)"

h64() { if [ "$XXH" = "xxhsum" ]; then xxhsum -H0 "$1" | awk '{print $1}'; else xxh64sum "$1" | awk '{print $1}'; fi; }

declare -a NAMES=() PATHS=() SRC_H=() OUT_PATHS=() OUT_H=()
while IFS='|' read -r name path; do
  name="$(echo "$name" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  path="$(echo "$path" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  case "$name" in ''|'#'*) continue ;; esac
  if [ ! -f "$path" ]; then
    warn "skip $name (missing: $path)"
    continue
  fi
  NAMES+=("$name"); PATHS+=("$path")
done < "$SOURCES"

((${#NAMES[@]})) || die "no usable sources in $SOURCES"
log "sources: ${#NAMES[@]}"

# --- hash every source first (cheap, and lets us spot duplicates) ----------
echo
log "hashing sources"
for i in "${!NAMES[@]}"; do
  h="$(h64 "${PATHS[$i]}")"
  SRC_H+=("$h")
  printf '  %-18s %s  %s\n' "${NAMES[$i]}" "$h" "$(basename "${PATHS[$i]}")"
done

# --- build -----------------------------------------------------------------
for i in "${!NAMES[@]}"; do
  name="${NAMES[$i]}"
  log "building $name"
  if bash "$HERE/build-slim-iso.sh" "${PATHS[$i]}" --outdir "$OUTDIR" --label "$name" $EXTRA \
       > "$OUTDIR/build-$name.log" 2>&1; then
    out="$OUTDIR/$name.iso"
    if [ -f "$out" ]; then
      OUT_PATHS+=("$out"); OUT_H+=("$(h64 "$out")")
      ok "$name -> $(basename "$out") ($(human "$(stat -c%s "$out")"))"
    else
      warn "$name built but output missing"
    fi
  else
    warn "$name build FAILED (see $OUTDIR/build-$name.log)"
  fi
done

# --- matrix ----------------------------------------------------------------
REPORT="$OUTDIR/MATRIX.md"
{
  echo "# Slim build hash matrix"
  echo
  echo "Generated: $(date -Is)"
  echo "Hash: xxHash XXH64 (see each build's \`.xxh\` for XXH3-128 too)"
  echo
  echo "## Sources"
  echo
  echo "| # | edition | xxh64 | size | file |"
  echo "|---|---|---|---|---|"
  for i in "${!NAMES[@]}"; do
    echo "| $((i+1)) | ${NAMES[$i]} | \`${SRC_H[$i]}\` | $(human "$(stat -c%s "${PATHS[$i]}")") | $(basename "${PATHS[$i]}") |"
  done
  echo
  echo "## Builds"
  echo
  echo "| # | build | xxh64 | size | differs from its source |"
  echo "|---|---|---|---|---|"
  for j in "${!OUT_H[@]}"; do
    # match build name back to source index
    src_h="-"; src_name="-"
    for i in "${!NAMES[@]}"; do
      [ "${NAMES[$i]}" = "$(basename "${OUT_PATHS[$j]}" .iso)" ] && src_h="${SRC_H[$i]}" && src_name="${NAMES[$i]}"
    done
    if [ "$src_h" = "-" ]; then verdict="?"; elif [ "$src_h" = "${OUT_H[$j]}" ]; then verdict="**NO** (identical!)"; else verdict="yes"; fi
    echo "| $((j+1)) | $(basename "${OUT_PATHS[$j]}") | \`${OUT_H[$j]}\` | $(human "$(stat -c%s "${OUT_PATHS[$j]}")") | $verdict |"
  done
  echo
  echo "## Cross-check (sources x builds)"
  echo
  header="| build \\ source |"
  sep="|---|"
  for n in "${NAMES[@]}"; do header="$header $n |"; sep="$sep---|"; done
  echo "$header"; echo "$sep"
  for j in "${!OUT_H[@]}"; do
    row="| $(basename "${OUT_PATHS[$j]}" .iso) |"
    for i in "${!SRC_H[@]}"; do
      if [ "${SRC_H[$i]}" = "${OUT_H[$j]}" ]; then row="$row **SAME** |"; else row="$row . |"; fi
    done
    echo "$row"
  done
  echo
  echo "Legend: \`.\` = different hash (expected), **SAME** = the build equals a source (bug)."
} | tee "$REPORT"

echo
ok "matrix report: $REPORT"
