#!/usr/bin/env bash
# make-answer-iso.sh -- build a small CD/USB image carrying autounattend.xml
# (and optionally extra files such as a metrics script) for a test VM.
#
# The answer file deliberately contains NO DiskConfiguration: Setup picks the
# disk with unallocated space and creates EFI/MSR/Primary itself. Wiping by
# DiskID is unsafe on multi-disk machines and was the cause of
# PerformDiskProvisioning 0x80004005 in our own runs -- see docs/PITFALLS.md.
#
# Usage:
#   ./test/make-answer-iso.sh --out agent-a.iso --name WS-SLIM --label SLIM \
#        [--index 1] [--extra metrics.ps1]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$ROOT/lib/common.sh"

gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
TPL="$HERE/answerfile/autounattend.xml"
OUT=""; NAME="WS-SLIM"; LABEL="SLIM"; INDEX=1; EXTRAS=()
while (($#)); do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --label) LABEL="$2"; shift 2 ;;
    --index) INDEX="$2"; shift 2 ;;
    --extra) EXTRAS+=("$2"); shift 2 ;;
    *) shift ;;
  esac
done
[ -n "$OUT" ] || die "usage: $0 --out <iso> [--name N] [--label L] [--index 1] [--extra file]"
[ -f "$TPL" ] || die "template missing: $TPL"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
sed -e "s/@@COMPUTERNAME@@/$NAME/g" -e "s/@@LABEL@@/$LABEL/g" -e "s/@@INDEX@@/$INDEX/g" \
    "$TPL" > "$STAGE/autounattend.xml"
for f in "${EXTRAS[@]:-}"; do [ -n "$f" ] && [ -f "$f" ] && cp "$f" "$STAGE/"; done

mkdir -p "$(dirname "$OUT")"
# xorriso is used because genisoimage cannot be trusted with large members and
# this image is tiny anyway; Joliet keeps the filenames readable.
xorriso -as mkisofs -quiet -J -R -V "ANSWER" -o "$OUT" "$STAGE" 2>/dev/null \
  || xorriso -as mkisofs -J -R -V "ANSWER" -o "$OUT" "$STAGE"

ok "answer image: $OUT"
xorriso -indev "$OUT" -find / -maxdepth 1 2>/dev/null | sed 's/^/  /'
