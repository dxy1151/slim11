#!/usr/bin/env bash
# wim.sh -- mount / unmount / inspect / capture / split Windows images.
#
# Subcommands:
#   mount    <install.wim> <mountdir> [--index N]   read-only by default
#   mount-rw <install.wim> <mountdir> [--index N]   writable (needed to modify)
#   umount   <mountdir> [--commit|--discard]
#   info     <install.wim>
#   apply    <install.wim> <targetdir> [--index N]
#   capture  <targetdir> <out.wim> [--name T]
#   split    <install.wim> <out.swm> [--part-mib 3800]
#
# Why a wrapper: wimlib's flag names differ from DISM and a couple of them are
# footguns we hit for real:
#   * `wimlib-imagex mount --readonly` is not a thing -- plain `mount` is RO.
#   * modification requires `mount` WITHOUT --readonly, then `unmount --commit`.
#   * `update --command-file=...` is not supported; it wants stdin.
#   * FAT32 has a 4 GiB per-file limit -> use `split` with parts < 4096 MiB.
#
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
require_cmd wimlib-imagex
refuse_root

CMD="${1:-help}"; shift || true

index_flag() {  # echoes "--index N" when requested
  local n="${1:-1}"
  printf -- '--index %s' "$n"
}

case "$CMD" in
  mount|mount-rw)
    WIM="${1:-}"; DIR="${2:-}"; shift 2 || true
    [ -n "$WIM" ] && [ -n "$DIR" ] || die "usage: $0 $CMD <install.wim> <mountdir> [--index N]"
    IDX=1; [ "${1:-}" = "--index" ] && IDX="${2:-1}"
    require_file "$WIM"; mkdir -p "$DIR"
    if [ "$CMD" = "mount-rw" ]; then
      warn "writable mount: changes are only kept if you finish with: $0 umount $DIR --commit"
      log "mounting $WIM [$IDX] -> $DIR (rw)"
      # NOTE: no --readonly here; --commit on unmount writes back
      wimlib-imagex mount "$WIM" "$IDX" "$DIR"
    else
      log "mounting $WIM [$IDX] -> $DIR (read-only)"
      wimlib-imagex mount "$WIM" "$IDX" "$DIR" --readonly 2>/dev/null \
        || wimlib-imagex mount "$WIM" "$IDX" "$DIR"    # plain mount is already RO
    fi
    ok "mounted. unmount with: $0 umount $DIR --commit|--discard"
    ;;

  umount)
    DIR="${1:-}"; MODE="${2:---discard}"
    [ -n "$DIR" ] || die "usage: $0 umount <mountdir> [--commit|--discard]"
    case "$MODE" in
      --commit)  log "committing changes from $DIR"; wimlib-imagex unmount "$DIR" --commit ;;
      --discard) log "discarding changes from $DIR"; wimlib-imagex unmount "$DIR" --discard ;;
      *) die "unknown mode $MODE (use --commit or --discard)" ;;
    esac
    ok "unmounted"
    ;;

  info)
    WIM="${1:-}"; require_file "$WIM"
    wimlib-imagex info "$WIM"
    ;;

  apply)
    WIM="${1:-}"; DIR="${2:-}"; shift 2 || true
    IDX=1; [ "${1:-}" = "--index" ] && IDX="${2:-1}"
    [ -n "$WIM" ] && [ -n "$DIR" ] || die "usage: $0 apply <install.wim> <targetdir> [--index N]"
    require_file "$WIM"; mkdir -p "$DIR"
    log "applying $WIM [$IDX] -> $DIR"
    # --no-acls keeps the result usable on Linux filesystems (ext4/xfs);
    # drop it if you are extracting onto NTFS.
    wimlib-imagex apply "$WIM" "$IDX" "$DIR" --no-acls
    ok "applied ($(find "$DIR" -type f | wc -l) files, $(human "$(du -sb "$DIR" | cut -f1)"))"
    ;;

  capture)
    DIR="${1:-}"; OUT="${2:-}"; shift 2 || true
    NAME="slim"
    [ "${1:-}" = "--name" ] && NAME="${2:-slim}"
    [ -n "$DIR" ] && [ -n "$OUT" ] || die "usage: $0 capture <dir> <out.wim> [--name NAME]"
    require_dir "$DIR"
    log "capturing $DIR -> $OUT (LZX, name=$NAME)"
    # --no-acls on capture too: ACLs from a Linux fs are meaningless to Windows
    wimlib-imagex capture "$DIR" "$OUT" "$NAME" --compress=LZX --no-acls
    ok "captured: $(human "$(stat -c%s "$OUT")")"
    ;;

  split)
    WIM="${1:-}"; OUT="${2:-}"; shift 2 || true
    PART=3800
    [ "${1:-}" = "--part-mib" ] && PART="${2:-3800}"
    [ -n "$WIM" ] && [ -n "$OUT" ] || die "usage: $0 split <install.wim> <out.swm> [--part-mib 3800]"
    require_file "$WIM"
    if [ "$PART" -ge 4096 ]; then
      die "part size must stay below 4096 MiB for FAT32 (got $PART)"
    fi
    log "splitting $WIM -> $OUT (${PART} MiB parts)"
    wimlib-imagex split "$WIM" "$OUT" "$PART"
    for f in "${OUT}"*; do printf '  %-40s %s\n' "$(basename "$f")" "$(human "$(stat -c%s "$f")")"; done
    ok "split done"
    ;;

  *)
    sed -n '2,20p' "$0"
    ;;
esac
