#!/usr/bin/env bash
# iso-make.sh -- rebuild a bootable Windows ISO from a plain directory tree.
#
# The only Debian tool that can write UDF is genisoimage (xorriso in Debian is
# built without libisofs UDF support: `-as mkisofs -udf` fails with
# "Unsupported option '-udf'"). So this script uses genisoimage with the exact
# flags that produce a hybrid BIOS+UEFI bootable image:
#
#   -udf -allow-limited-size        Windows setup wants UDF; ISO9660 alone can't
#                                   describe members >4 GiB
#   -iso-level 3 -J -joliet-long    long/unicode names
#   -b boot/etfsboot.com ...        El Torito BIOS entry
#   -eltorito-alt-boot -e efisys    second El Torito entry for UEFI
#
# Usage:
#   ./bin/iso-make.sh <tree-dir> <out.iso> [--volid WIN11_SLIM] [--appid "..."]
#
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
require_cmd genisoimage

TREE="${1:-}"; OUT="${2:-}"; shift 2 || true
VOLID="WIN11_SLIM"; APPID="Windows 11 (slim)"
while (($#)); do
  case "$1" in
    --volid) VOLID="$2"; shift 2 ;;
    --appid) APPID="$2"; shift 2 ;;
    *) shift ;;
  esac
done
[ -n "$TREE" ] && [ -n "$OUT" ] || die "usage: $0 <tree-dir> <out.iso> [--volid V] [--appid A]"

require_dir "$TREE"
check_windows_iso_tree "$TREE"

BIOS="boot/etfsboot.com"
EFI=""
for cand in \
  efi/microsoft/boot/efisys_noprompt.bin \
  efi/microsoft/boot/efisys.bin \
  EFI/Microsoft/Boot/efisys_noprompt.bin \
  EFI/Microsoft/Boot/efisys.bin
do
  [ -f "$TREE/$cand" ] && EFI="$cand" && break
done
[ -n "$EFI" ] || die "UEFI El Torito image not found (efisys*.bin) -- is this a Windows tree?"
[ -f "$TREE/$BIOS" ] || warn "BIOS El Torito image missing ($BIOS); ISO will be UEFI-only"

# FAT32/UDF both dislike >4 GiB members inside ISO9660 descriptors; this flag
# lets UDF carry the real size while the ISO9660 view stays consistent.
ARGS=(
  -udf -allow-limited-size
  -iso-level 3 -J -joliet-long
  -V "$VOLID" -A "$APPID"
  -o "$OUT"
)
if [ -f "$TREE/$BIOS" ]; then
  ARGS+=(-b "$BIOS" -no-emul-boot -boot-load-size 8 -boot-info-table)
fi
ARGS+=(-eltorito-alt-boot -e "$EFI" -no-emul-boot)
ARGS+=("$TREE")

log "building $OUT"
log "  volid=$VOLID"
log "  bios=$BIOS  efi=$EFI"
rm -f "$OUT"
genisoimage "${ARGS[@]}" 2>&1 | tail -4

ok "built: $(human "$(stat -c%s "$OUT")")"
log "sha256: $(sha256 "$OUT")"
log "verify with: ./bin/iso-verify.sh $OUT"
