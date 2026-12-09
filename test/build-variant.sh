#!/usr/bin/env bash
# build-variant.sh -- from ONE multi-edition Windows ISO, build several
# single-edition slimmed ISOs (e.g. Home and Pro), each as its own ISO file with
# its own xxHash.
#
# A multi-edition install.wim carries every SKU in one file, so "Home variant"
# and "Pro variant" only differ once you export the wanted index and drop the
# others. That also removes the payload of the editions you do not ship, which is
# where the real size win comes from.
#
# Base tree is extracted once and then hard-linked per variant (cp -al), so each
# variant costs no extra 8 GB copy until its install.wim is replaced.
#
# Usage:
#   ./test/build-variant.sh <source.iso> <outdir> [--edition NAME=INDEX]...
#
#   ./test/build-variant.sh win11-en.iso /mnt/data4t/winslim-out \
#       --edition EN-HOME=1 --edition EN-PRO=6
#
#   # without --edition it lists the indexes and exits
#   ./test/build-variant.sh win11-en.iso /mnt/data4t/winslim-out
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$ROOT/lib/common.sh"
gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
require_cmd wimlib-imagex
refuse_root

SRC="${1:-}"; OUTDIR="${2:-}"; shift 2 || true
[ -n "$SRC" ] || die "usage: $0 <source.iso> <outdir> [--edition NAME=INDEX]..."
require_file "$SRC"
mkdir -p "$OUTDIR"

declare -a ED_NAMES=() ED_INDEXES=()
while (($#)); do
  case "$1" in
    --edition)
      spec="$2"; shift 2
      ED_NAMES+=("${spec%%=*}")
      ED_INDEXES+=("${spec##*=}")
      ;;
    *) shift ;;
  esac
done

BASE="$OUTDIR/base-tree"
if [ ! -d "$BASE/sources" ]; then
  log "extracting base tree once -> $BASE"
  bash "$ROOT/bin/iso-extract.sh" "$SRC" "$BASE" || die "extract failed"
else
  log "reusing base tree: $BASE"
fi

BASE_WIM="$BASE/sources/install.wim"
[ -f "$BASE_WIM" ] || die "install.wim missing in base tree (split .swm not supported here)"
BASE_H64="$(xxhsum -H0 "$BASE_WIM" 2>/dev/null | awk '{print $1}')"

log "editions in $BASE_WIM:"
wimlib-imagex info "$BASE_WIM" 2>/dev/null \
  | awk '/^Index:/{idx=$0} /^Name:/{print "  "idx"  "$0}'

if ((${#ED_NAMES[@]} == 0)); then
  echo
  log "no --edition given; nothing built. Re-run with --edition NAME=INDEX"
  exit 0
fi

declare -a RESULTS=()
for i in "${!ED_NAMES[@]}"; do
  name="${ED_NAMES[$i]}"; idx="${ED_INDEXES[$i]}"
  log "=== variant $name (index $idx)"
  WORKTREE="$OUTDIR/work-$name/tree"
  rm -rf "$OUTDIR/work-$name"
  mkdir -p "$WORKTREE"
  # hard-link copy: instant until a file is replaced
  cp -al "$BASE/." "$WORKTREE/" 2>/dev/null || cp -a "$BASE/." "$WORKTREE/"

  out_wim="$WORKTREE/sources/install.wim"
  rm -f "$out_wim"
  log "exporting index $idx -> single-edition WIM"
  if ! wimlib-imagex export "$BASE_WIM" "$idx" "$out_wim" --compress=LZX 2>&1 | tail -2; then
    warn "$name: export failed"; continue
  fi
  log "   $(human "$(stat -c%s "$out_wim")")"

  if bash "$HERE/build-slim-iso.sh" "$SRC" --outdir "$OUTDIR" --label "$name" --tree "$WORKTREE" \
       > "$OUTDIR/build-$name.log" 2>&1; then
    iso="$OUTDIR/$name.iso"
    h="$(xxhsum -H0 "$iso" 2>/dev/null | awk '{print $1}')"
    h3="$(xxhsum -H3 "$iso" 2>/dev/null | awk '{print $1}')"
    RESULTS+=("$name|$idx|$h|$h3|$(stat -c%s "$iso")")
    ok "$name -> $(human "$(stat -c%s "$iso")")  xxh64=$h"
  else
    warn "$name build failed (see $OUTDIR/build-$name.log)"
  fi
done

REPORT="$OUTDIR/VARIANTS.md"
{
  echo "# Edition variants from $(basename "$SRC")"
  echo
  echo "Generated: $(date -Is)"
  echo "Base install.wim xxh64: \`$BASE_H64\`"
  echo
  echo "| variant | source index | ISO size | xxh64 | xxh3-128 |"
  echo "|---|---|---|---|---|"
  for r in "${RESULTS[@]}"; do
    IFS='|' read -r n ix h h3 sz <<<"$r"
    echo "| $n | $ix | $(human "$sz") | \`$h\` | \`$h3\` |"
  done
  echo
  echo "Source ISO xxh64: \`$(xxhsum -H0 "$SRC" | awk '{print $1}')\`"
} | tee "$REPORT"

ok "variants report: $REPORT"
