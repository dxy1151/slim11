#!/usr/bin/env bash
# debloat-and-build.sh -- end-to-end: extract a source ISO once, remove consumer
# payloads AND their Appx provisioning records, drop the Edge browser (keeping
# WebView2), then rebuild a bootable ISO.
#
#   ./test/debloat-and-build.sh <source.iso> [workdir] [--label NAME]
#
#   source.iso   your own legally obtained Windows 11 ISO (required, no default)
#   workdir      where the unpacked tree and the output ISO go (default ./out)
#   --label      build label / ISO volume id (default DEBLOAT)
#
# The unpacked tree is kept between runs on purpose: only the first run pays for
# the extraction. Re-running with the same workdir reuses the tree.
#
# Everything is relative to the paths you pass, so this works on any machine --
# set WINSLIM_PREFIX if your toolchain lives somewhere other than ./tools.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$ROOT/lib/common.sh"
gpl_init "$@"

SRC=""; WORK=""; LABEL="DEBLOAT"
# 用 if 链而不是 case：本机 bash 5.3.9 的 case 有控制流异常（见 AGENTS.md）
while [ "$#" -gt 0 ]; do
  if [ "$1" = "--label" ]; then
    shift
    if [ -n "${1:-}" ]; then LABEL="$1"; fi
  elif [ "${1#--label=}" != "$1" ]; then
    LABEL="${1#--label=}"
  elif [ "${1#-}" != "$1" ]; then
    die "未知选项: $1（用法: $0 <source.iso> [workdir] [--label NAME]）"
  elif [ -z "$SRC" ]; then
    SRC="$1"
  elif [ -z "$WORK" ]; then
    WORK="$1"
  else
    die "多余参数: $1"
  fi
  shift
done
[ -n "$SRC" ] || die "用法: $0 <source.iso> [workdir] [--label NAME]"
[ -f "$SRC" ] || die "源 ISO 不存在: $SRC"
WORK="${WORK:-$ROOT/out}"
mkdir -p "$WORK"

# 防止并发实例互相破坏（曾经因为重复启动导致多个构建写同一棵 WIM）
LOCK="$WORK/.debloat.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  die "另一个构建正在运行（$LOCK 存在）。确认没有残留进程后 rmdir \"$LOCK\""
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

export WINSLIM_PREFIX="${WINSLIM_PREFIX:-$ROOT/tools}"
[ -f "$ROOT/env.sh" ] && source "$ROOT/env.sh" >/dev/null 2>&1

TREE="$WORK/trees/$(printf '%s' "$LABEL" | tr '[:upper:]' '[:lower:]')"
OUT="$WORK/iso-out"

log "1/3 extract (reuse if present)"
if [ -f "$TREE/sources/install.wim" ]; then
  ok "tree exists, reusing: $TREE"
else
  mkdir -p "$(dirname "$TREE")"
  "$ROOT/bin/iso-extract.sh" "$SRC" "$TREE" 2>&1 | tail -3
  [ -f "$TREE/sources/install.wim" ] || die "解包失败：$TREE/sources/install.wim 不存在"
fi

log "2/3 debloat (Appx provisioning + Edge itself, WebView2 kept)"
"$ROOT/test/debloat-image.sh" --tree "$TREE" 2>&1 | tail -12
[ -f "$TREE/sources/install.wim" ] || die "精简失败：install.wim 被破坏或丢失"

log "3/3 optimize + split + ISO"
"$ROOT/test/build-slim-iso.sh" "$SRC" --outdir "$OUT" --label "$LABEL" \
  --tree "$TREE" --skip-delete --no-hash 2>&1 | tail -12

ls "$OUT"/*.iso >/dev/null 2>&1 || die "构建失败：$OUT 里没有 ISO"
ok "DONE -- output in $OUT"
