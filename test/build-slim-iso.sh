#!/usr/bin/env bash
# build-slim-iso.sh -- build a slimmed Windows ISO entirely on Linux, then
# xxHash both source and result so you can prove the build actually changed.
#
# This is the *Linux-side* slimmer: it removes payload directories inside the
# image with wimlib (no Windows required). It does NOT rewrite the Appx
# provisioning registry, so use windows/02-slim.ps1 when the image must be
# serviced properly; this script exists for fast, hash-comparable builds in CI
# and for batch experiments.
#
# Usage:
#   ./test/build-slim-iso.sh <source.iso> [--outdir DIR] [--label NAME] [--keep-all]
#
# Output:
#   <outdir>/<label>.iso      slimmed ISO
#   <outdir>/<label>.xxh      xxHash file (xxh64 + xxh3-128, source + result)
#   <outdir>/<label>.report   human readable comparison
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$ROOT/lib/common.sh"
gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
require_cmd wimlib-imagex genisoimage isoinfo
refuse_root

SRC="${1:-}"; shift || true
[ -n "$SRC" ] || die "usage: $0 <source.iso> [--outdir DIR] [--label NAME]"
require_file "$SRC"

OUTDIR="$ROOT/out"
LABEL=""
KEEP_ALL=0
REUSE=0
GAMING=0
SKIP_DELETE=0
NO_OPTIMIZE=0
ISO_ONLY=0
NO_HASH=0
while (($#)); do
  case "$1" in
    --outdir) OUTDIR="$2"; shift 2 ;;
    --label)  LABEL="$2"; shift 2 ;;
    --keep-all) KEEP_ALL=1; shift ;;
    --reuse) REUSE=1; shift ;;
    --gaming) GAMING=1; shift ;;
    --tree)  TREE_ARG="$2"; REUSE=1; shift 2 ;;
    --skip-delete) SKIP_DELETE=1; shift ;;
    --no-hash) NO_HASH=1; shift ;;
    --iso-only) ISO_ONLY=1; SKIP_DELETE=1; NO_OPTIMIZE=1; shift ;;
    --no-optimize) NO_OPTIMIZE=1; shift ;;
    *) shift ;;
  esac
done
[ -n "$LABEL" ] || LABEL="$(basename "$SRC" .iso)-slim"
mkdir -p "$OUTDIR"
OUT_ISO="$OUTDIR/$LABEL.iso"

# xxHash is ~10x faster than SHA256 on cached data and is good enough to prove
# two builds differ (this is not a security boundary).
XXH=""
for c in xxhsum xxh64sum; do command -v "$c" >/dev/null 2>&1 && XXH="$c" && break; done
[ -n "$XXH" ] || die "xxhsum not found. ./bootstrap.sh core (or apt install xxhash)"

hash_of() {  # $1 file  -> "xxh64<TAB>xxh3"  (empty if missing tool half)
  local f="$1"
  local h64="" h3=""
  if [ "$XXH" = "xxhsum" ]; then
    h64="$(xxhsum -H0 "$f" 2>/dev/null | awk '{print $1}')"
    h3="$(xxhsum -H3 "$f" 2>/dev/null | awk '{print $1}')"
  else
    h64="$(xxh64sum "$f" 2>/dev/null | awk '{print $1}')"
  fi
  printf '%s\t%s' "$h64" "$h3"
}

WORK="$OUTDIR/work-$LABEL"
if [ -n "${TREE_ARG:-}" ]; then
  TREE="$TREE_ARG"
else
  TREE="$WORK/tree"
fi
if [ -n "${TREE_ARG:-}" ]; then
  mkdir -p "$WORK"          # 只放命令表和日志，不动外部 tree
elif [ "${REUSE:-0}" = "1" ] && [ -d "$WORK" ]; then
  :
else
  rm -rf "$WORK"
fi
mkdir -p "$TREE"

# ---------------------------------------------------------------- 1. unpack
if [ "$REUSE" = "1" ] && [ -d "$TREE/sources" ]; then
  log "1/6 reusing existing tree: $TREE"
else
log "1/6 unpacking $(basename "$SRC") -> $TREE"
SEVENZ=""
for cand in 7zz 7z 7za 7zr; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" i >/dev/null 2>&1; then
    SEVENZ="$cand"; break
  fi
done
if [ -n "$SEVENZ" ]; then
  "$SEVENZ" x -y -o"$TREE" "$SRC" >/dev/null
else
  warn "no working 7-Zip; falling back to xorriso"
  require_cmd xorriso
  xorriso -osirrox on -indev "$SRC" -extract / "$TREE" 2>&1 | tail -2
fi
if [ ! -d "$TREE/sources" ]; then
  inner="$(find "$TREE" -maxdepth 2 -type d -name sources | head -1)"
  [ -n "$inner" ] && { parent="$(dirname "$inner")"; log "flattening $(basename "$parent")/"; shopt -s dotglob nullglob; mv "$parent"/* "$TREE"/; shopt -u dotglob nullglob; }
fi
fi
check_windows_iso_tree "$TREE"
WIM="$TREE/sources/install.wim"
if [ "${ISO_ONLY:-0}" = "1" ]; then
  log "   --iso-only: using the tree as-is, no WIM work"
elif [ ! -f "$WIM" ]; then
  die "install.wim not found (already split? use --iso-only)"
fi
log "   install.wim: $(human "$(stat -c%s "$WIM")")"

# ---------------------------------------------------------------- 2/3. edit WIM
# wimlib's FUSE mount is READ-ONLY in every released version, so there is no
# "mount, delete, commit" path on Linux. Instead use wimlib-imagex update, which
# understands delete commands and rewrites the WIM in place. Verified syntax:
#     printf 'delete --recursive "/path/in/image"\n' | wimlib-imagex update WIM 1
log "2/6 scanning image for removal candidates"
REMOVED=0; REMOVED_LABELS=()
CMDFILE="$WORK/update.cmds"
: > "$CMDFILE"

list_children() {  # $1 = image path -> immediate child paths
  wimlib-imagex dir "$WIM" 1 --path="$1" 2>/dev/null \
    | awk -v p="$1" 'index($0, p "/") == 1 {
        rest = substr($0, length(p) + 2)
        if (index(rest, "/") == 0 && rest != "") print rest
      }'
}

# Payload directories that are safe to drop from the image itself.
# Matched as a *prefix* of the WindowsApps child directory name, so all split
# packages (language/scale/arch) of the same app are covered by one entry.
# Hard block list: never delete these, whatever the allow list says. Matched as
# a substring, because Appx names come as "Microsoft.XboxIdentityProvider_...",
# "MSTeams_...", etc. and prefix matching silently misses them.
NEVER_REMOVE=(
  'GamingServices' 'XboxIdentityProvider' 'Xbox.TCUI' 'XboxSpeechToTextOverlay'
  'VCLibs' 'WindowsAppRuntime' 'UI.Xaml' 'DesktopAppInstaller' 'SecHealthUI'
  'StartMenuExperienceHost' 'ShellExperienceHost' 'Windows.Search'
  'Microsoft.WindowsStore' 'StorePurchaseApp'
)

APPX_PATTERNS=(
  'Microsoft.MicrosoftOfficeHub' 'Clipchamp' 'SolitaireCollection' 'WindowsFeedbackHub'
  # NOTE: Xbox/GamingServices deliberately NOT here -- see NEVER_REMOVE and
  # docs/REDLINES.md. Kernel anti-cheat and Game Bar keep working only if the
  # Xbox runtime is intact.
  'ZuneMusic' 'ZuneVideo' 'GetHelp' 'MSTeams' 'Teams'
  'BingWeather' 'BingNews' 'BingSearch' 'YourPhone' 'CrossDevice'
  'Todos' 'StickyNotes' 'PowerAutomate' 'DevHome' 'OutlookForWindows' 'QuickAssist'
  'Alarms' 'SoundRecorder' 'People' 'SkypeApp' 'Copilot' 'WebExperience'
)

# --skip-delete is an alias for "do not touch the image content"
[ "${SKIP_DELETE:-0}" = "1" ] && KEEP_ALL=1

# --gaming additionally protects the Xbox app and Game Bar: Game Pass catalogs,
# Xbox app library management and Win+G recording keep working.
if [ "${GAMING:-0}" = "1" ]; then
  NEVER_REMOVE+=('GamingApp' 'XboxGamingOverlay')
  log "   --gaming: Xbox app + Game Bar are protected too"
fi

if [ "$KEEP_ALL" = "0" ]; then
  APPS_PATH="/Program Files/WindowsApps"
  while IFS= read -r child; do
    [ -n "$child" ] || continue
    for pat in "${APPX_PATTERNS[@]}"; do
      case "$child" in
        "$pat"*|*"$pat"*)
          blocked=0
          for banned in "${NEVER_REMOVE[@]}"; do
            case "$child" in
              *"$banned"*)
                warn "skip '$child': protected by hard block list entry '$banned'"
                blocked=1
                ;;
            esac
          done
          [ "$blocked" = "1" ] && break
          printf 'delete --recursive "%s/%s"\n' "$APPS_PATH" "$child" >> "$CMDFILE"
          REMOVED_LABELS+=("$child")
          REMOVED=$((REMOVED + 1))
          break ;;
      esac
    done
  done < <(list_children "$APPS_PATH")

  # static payload directories (wallpapers / setup logs)
  for rel in "Windows/Web/Wallpaper" "Windows/Web/Screen" "Windows/Panther"; do
    if wimlib-imagex dir "$WIM" 1 --path="$rel" >/dev/null 2>&1; then
      printf 'delete --recursive "/%s"\n' "$rel" >> "$CMDFILE"
      REMOVED_LABELS+=("$rel")
      REMOVED=$((REMOVED + 1))
    fi
  done
else
  log "   --keep-all: no removals"
fi

if [ "$REMOVED" -gt 0 ]; then
  log "3/6 deleting $REMOVED paths from install.wim"
  for l in "${REMOVED_LABELS[@]}"; do log "   - $l"; done
  # ONE update pass: wimlib rewrite the whole WIM per invocation, so feeding the
  # command list line-by-line would rewrite 7.5 GB once per deletion.
  if wimlib-imagex update "$WIM" 1 < "$CMDFILE" 2>&1 | tail -2; then
    ok "applied $(wc -l < "$CMDFILE") delete commands in one pass"
  else
    warn "wimlib update reported an error (see above)"
  fi
  log "   new install.wim: $(human "$(stat -c%s "$WIM")")"
else
  log "3/6 nothing matched; image unchanged"
fi

# wimlib update rewrites the WIM with its own LZX compressor, which can leave the
# image LARGER than before even after deleting payload (observed: +13 MB). A
# recompression pass recovers that and then some (observed: -170 MB net).
if [ "${NO_OPTIMIZE:-0}" = "1" ]; then
  log "4/6 --no-optimize: skipping recompression"
else
  wim_before=$(stat -c%s "$WIM")
  log "4/6 recompressing WIM (this is the step that actually shrinks it)"
  wimlib-imagex optimize "$WIM" --compress=LZX:100 --threads="$(nproc)" 2>&1 | tail -3
  wim_after=$(stat -c%s "$WIM")
  log "   WIM: $(human "$wim_before") -> $(human "$wim_after") (saved $(human $((wim_before - wim_after))))"
fi

# ---------------------------------------------------------------- 4.5 split
# genisoimage CANNOT describe a file > 4 GiB: with -udf -allow-limited-size it
# writes the size truncated to 32 bits (verified: a 7,388,629,479-byte install.wim
# came out recorded as 3,093,662,183 = size - 2^32). Windows Setup trusts that
# field, reads a truncated WIM and hangs at the disk page with no input response.
# The only reliable fix is Microsoft's own split-WIM format: install.swm parts.
MAX_WIM_BYTES=$(( 3900 * 1024 * 1024 ))
split_wim() {
  local wim="$1"
  local size
  size=$(stat -c%s "$wim")
  if [ "$size" -le "$MAX_WIM_BYTES" ]; then
    log "   install.wim is $(human "$size") (< 3.9 GiB) -> no split needed"
    return 0
  fi
  warn "install.wim is $(human "$size") which genisoimage cannot represent; splitting into .swm"
  local base="${wim%.wim}"
  rm -f "${base}"*.swm
  wimlib-imagex split "$wim" "${base}.swm" 3800 2>&1 | tail -2
  rm -f "$wim"
  local total=0 f
  for f in "${base}"*.swm; do
    total=$(( total + $(stat -c%s "$f") ))
    log "   part: $(basename "$f") $(human "$(stat -c%s "$f")")"
  done
  ok "split into $(ls "${base}"*.swm | wc -l) parts, $(human "$total") total"
}

if [ "${ISO_ONLY:-0}" = "1" ]; then
  log "4.5/6 --iso-only: skipping WIM size check"
else
  log "4.5/6 checking WIM size against the 4 GiB ISO limit"
  split_wim "$WIM"
fi

# ---------------------------------------------------------------- 5. iso
log "5/6 rebuilding ISO"
VOLID="$(isoinfo -d -i "$SRC" 2>/dev/null | sed -n 's/^Volume id: //p')"
VOLID="${VOLID:-WIN11_SLIM}"
BIOS="boot/etfsboot.com"
EFI="$( [ -f "$TREE/efi/microsoft/boot/efisys_noprompt.bin" ] && echo efi/microsoft/boot/efisys_noprompt.bin || echo efi/microsoft/boot/efisys.bin )"
[ -f "$TREE/$EFI" ] || die "UEFI El Torito image missing"
# 不再需要 -allow-limited-size：拆分后所有成员都 < 4 GiB
sed -i 's/ -allow-limited-size//' /dev/null 2>/dev/null || true
ARGS=(-udf -iso-level 3 -J -joliet-long
      -V "$VOLID" -A "winslim-toolkit" -o "$OUT_ISO")
[ -f "$TREE/$BIOS" ] && ARGS+=(-b "$BIOS" -no-emul-boot -boot-load-size 8 -boot-info-table)
ARGS+=(-eltorito-alt-boot -e "$EFI" -no-emul-boot "$TREE")
rm -f "$OUT_ISO"
genisoimage "${ARGS[@]}" 2>&1 | tail -3

# ---------------------------------------------------------------- 6. hash
if [ "${NO_HASH:-0}" = "1" ]; then
  log "6/6 --no-hash: skipping checksum (do it at release time)"
  ok "slim ISO: $OUT_ISO ($(human "$(stat -c%s "$OUT_ISO")"))"
  exit 0
fi
log "6/6 hashing (xxHash)"
read -r s64 s3 <<<"$(hash_of "$SRC")"
read -r o64 o3 <<<"$(hash_of "$OUT_ISO")"
ssize=$(stat -c%s "$SRC"); osize=$(stat -c%s "$OUT_ISO")

{
  echo "# xxHash report for $LABEL"
  echo "# generated $(date -Is)"
  echo
  printf '%-12s %14s  %-20s %-34s %s\n' target bytes xxh64 xxh3-128 path
  printf '%-12s %14s  %-20s %-34s %s\n' source "$ssize" "$s64" "${s3:--}" "$SRC"
  printf '%-12s %14s  %-20s %-34s %s\n' slim "$osize" "$o64" "${o3:--}" "$OUT_ISO"
  echo
  if [ "$s64" = "$o64" ]; then
    echo "RESULT: identical xxh64 -- the build did not change the image"
  else
    echo "RESULT: different xxh64 -- slim build differs from source (expected)"
  fi
    echo "removed_dirs=$REMOVED"
  printf 'removed_list: %s\n' "${REMOVED_LABELS[*]:-<none>}"
} | tee "$OUTDIR/$LABEL.report"

# machine readable, checked into CI artifacts
{
  echo "$s64  $SRC"
  echo "$o64  $OUT_ISO"
  [ -n "${s3:-}" ] && echo "$s3  $SRC"
  [ -n "${o3:-}" ] && echo "$o3  $OUT_ISO"
} > "$OUTDIR/$LABEL.xxh"

echo
ok "slim ISO: $OUT_ISO ($(human "$osize"))"
ok "report  : $OUTDIR/$LABEL.report"
