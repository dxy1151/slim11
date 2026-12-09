#!/usr/bin/env bash
# iso-extract.sh -- unpack a Windows ISO into a plain directory tree.
#
# Windows ISOs are UDF; 7z reads UDF and handles >4 GB members (install.wim),
# which the old `mount -o loop` route cannot do without root. xorriso is the
# fallback and gives you the ISO 9660 view (symlinks/names may differ slightly).
#
# Usage:
#   ./bin/iso-extract.sh win11.iso ./iso-tree          # 7z (default)
#   ./bin/iso-extract.sh win11.iso ./iso-tree --xorriso
#
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"

gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
ISO="${1:-}"; DEST="${2:-}"; MODE="${3:-}"
[ -n "$ISO" ] && [ -n "$DEST" ] || die "usage: $0 <windows.iso> <dest-dir> [--xorriso]"
require_file "$ISO"
mkdir -p "$DEST"   # NOTE: do not use `require_dir || mkdir` here -- die() calls exit

log "source : $ISO ($(human "$(stat -c%s "$ISO")"))"
log "dest   : $DEST"

if [ "$MODE" = "--xorriso" ]; then
  require_cmd xorriso
  log "extracting with xorriso (ISO9660 view)"
  xorriso -osirrox on -indev "$ISO" -extract / "$DEST" 2>&1 | tail -3
else
  # Debian's /usr/bin/7z is a shell wrapper that execs /usr/lib/7zip/7z, which
  # does not exist when the package was unpacked into a prefix. Probe until one
  # binary actually runs.
  SEVENZ=""
  for cand in 7zz 7z 7za 7zr; do
    if command -v "$cand" >/dev/null 2>&1 && "$cand" i >/dev/null 2>&1; then
      SEVENZ="$cand"; break
    fi
  done
  [ -n "$SEVENZ" ] || die "no working 7-Zip found. run ./bootstrap.sh core"
  log "extracting with $SEVENZ (UDF view, large files ok)"
  "$SEVENZ" x -y -o"$DEST" "$ISO" >/dev/null
fi

# 7z preserves the leading directory of some ISOs; flatten if needed.
if [ ! -d "$DEST/sources" ]; then
  inner="$(find "$DEST" -maxdepth 2 -type d -name sources 2>/dev/null | head -1)"
  if [ -n "$inner" ]; then
    warn "flattening $inner/../ into $DEST"
    parent="$(dirname "$inner")"
    shopt -s dotglob nullglob
    mv "$parent"/* "$DEST"/ 2>/dev/null || true
    shopt -u dotglob nullglob
  fi
fi

log "verifying tree"
check_windows_iso_tree "$DEST"
ok "windows tree looks sane"
detect_boot_images "$DEST" | while IFS= read -r l; do log "  $l"; done
log "files: $(find "$DEST" -type f | wc -l)   size: $(human "$(du -sb "$DEST" | cut -f1)")"
