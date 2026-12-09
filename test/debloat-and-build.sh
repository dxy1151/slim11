#!/bin/bash
# debloat-and-build.sh -- end-to-end: extract a source ISO once, remove consumer
# payloads AND their Appx provisioning records, drop the Edge browser (keeping
# WebView2), then rebuild a bootable ISO.
#
#   ./test/debloat-and-build.sh
#
# Paths are intentionally absolute so the extracted tree survives between runs
# (the artifact is kept -- only the first run pays for the extraction).
# 防止并发实例：用锁目录（上次就是因为重复启动导致多个构建互相破坏）
LOCK=/mnt/data4t/.debloat.lock
if ! mkdir "$LOCK" 2>/dev/null; then
  echo "另一个构建正在运行（$LOCK 存在），退出"; exit 1
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
export WINSLIM_PREFIX="${WINSLIM_PREFIX:-/mnt/data4t/toolchain/root}"
source /mnt/data4t/repos/winslim-toolkit/env.sh >/dev/null 2>&1
cd "$(dirname "$0")/.."
SRC=/mnt/data4t/火狐下载/Windows11_ChinaOnly_x64_zh-cn_26300_9457.iso
# 解包树保留，不删除；便于后续对比与复用
TREE=/mnt/data4t/winslim-artifacts/trees/cn-home-debloat
echo "=== 1/3 extract (reuse if present)"
if [ -f "$TREE/sources/install.wim" ]; then echo "   tree exists, reusing"; else
  mkdir -p "$(dirname "$TREE")"; ./bin/iso-extract.sh "$SRC" "$TREE" 2>&1 | tail -3; fi
echo "=== 2/3 debloat (Appx 预配 + Edge 本体, 保留 WebView2)"
./test/debloat-image.sh --tree "$TREE" 2>&1 | tail -12
echo "=== 3/3 optimize + split + ISO + hash"
./test/build-slim-iso.sh "$SRC" --outdir /mnt/data4t/winslim-out --label CN-HOME-DEBLOAT \
  --tree "$TREE" --skip-delete --no-hash 2>&1 | tail -12
echo "=== DONE"
