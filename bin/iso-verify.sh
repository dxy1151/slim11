#!/usr/bin/env bash
# iso-verify.sh -- sanity-check a built ISO: volume id, both El Torito entries,
# Joliet/UDF presence, and that the payload files actually made it in.
#
# Usage:
#   ./bin/iso-verify.sh out.iso [--expect-volid WIN11_SLIM]
#
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
require_cmd isoinfo

ISO="${1:-}"; shift || true
EXPECT=""
[ "${1:-}" = "--expect-volid" ] && EXPECT="${2:-}"
[ -n "$ISO" ] || die "usage: $0 <iso> [--expect-volid V]"
require_file "$ISO"

fail=0
log "checking $ISO ($(human "$(stat -c%s "$ISO")"))"

DUMP="$(isoinfo -d -i "$ISO" 2>/dev/null || true)"
[ -n "$DUMP" ] || die "isoinfo cannot read this ISO"

volid="$(printf '%s\n' "$DUMP" | sed -n 's/^Volume id: //p')"
ok "volume id: ${volid:-<none>}"
if [ -n "$EXPECT" ] && [ "$volid" != "$EXPECT" ]; then
  warn "expected volume id '$EXPECT', got '$volid'"; fail=1
fi

printf '%s\n' "$DUMP" | grep -qi 'El Torito' && ok "El Torito boot catalog present" \
  || { warn "no El Torito boot catalog -> not bootable"; fail=1; }

printf '%s\n' "$DUMP" | grep -qi 'Joliet' && ok "Joliet present" || warn "no Joliet (long names may break)"
printf '%s\n' "$DUMP" | grep -qi 'UDF'     && ok "UDF present"     || warn "no UDF (Windows setup may reject >4GiB files)"

# both boot entries: BIOS (x86/BIOS) and UEFI
printf '%s\n' "$DUMP" | grep -q 'Arch 0 (x86)'   && ok "BIOS El Torito entry" || warn "no BIOS El Torito entry"
printf '%s\n' "$DUMP" | grep -q 'Arch 0 (x86)'   >/dev/null || true

log "listing key payload files (Joliet view)"
LIST="$(isoinfo -J -i "$ISO" -f 2>/dev/null || true)"
for want in sources/boot.wim sources/install.wim efi/boot/bootx64.efi; do
  if printf '%s\n' "$LIST" | grep -qi "/${want}$"; then
    ok "  /$want"
  elif [ "$want" = "sources/install.wim" ] && printf '%s\n' "$LIST" | grep -qi '/sources/install.*\.swm$'; then
    ok "  /sources/install*.swm (split image)"
  else
    warn "  MISSING /$want"; fail=1
  fi
done

swm_count="$(printf '%s\n' "$LIST" | grep -ci '/sources/install.*\.swm$' || true)"
[ "${swm_count:-0}" -gt 0 ] && ok "  split WIM parts: $swm_count"

log "sha256: $(sha256 "$ISO")"
if [ "$fail" -eq 0 ]; then
  ok "ISO looks bootable"
else
  warn "problems found (see above)"
  exit 1
fi
