#!/usr/bin/env bash
# lib/common.sh -- shared helpers for the winslim scripts.
# shellcheck shell=bash

set -uo pipefail

_WINSLIM_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WINSLIM_ROOT="$(cd "$_WINSLIM_LIB/.." && pwd)"

if [ -z "${WINSLIM_PREFIX:-}" ]; then
  # shellcheck disable=SC1091
  source "$WINSLIM_ROOT/env.sh" >/dev/null 2>&1 || true
fi

C_RESET=$'\033[0m'; C_OK=$'\033[32m'; C_WARN=$'\033[33m'; C_ERR=$'\033[31m'; C_DIM=$'\033[2m'

log()  { printf '%s==>%s %s\n' "$C_DIM" "$C_RESET" "$*"; }
ok()   { printf '%s  ok%s %s\n' "$C_OK" "$C_RESET" "$*"; }
warn() { printf '%s  warn%s %s\n' "$C_WARN" "$C_RESET" "$*" >&2; }
die()  { printf '%s  error%s %s\n' "$C_ERR" "$C_RESET" "$*" >&2; exit 1; }

require_cmd() {
  local missing=()
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || missing+=("$c")
  done
  if ((${#missing[@]})); then
    die "missing tools: ${missing[*]}
       run:  ./bootstrap.sh all    &&    source ./env.sh"
  fi
}

require_file() { [ -f "$1" ] || die "file not found: $1"; }
require_dir()  { [ -d "$1" ] || die "directory not found: $1"; }

# ask a yes/no question unless -y/--yes was passed anywhere in "$@"
confirm() {
  local prompt="$1"; shift
  local assume_yes=0
  for a in "$@"; do [ "$a" = "-y" ] || [ "$a" = "--yes" ] && assume_yes=1; done
  if [ "$assume_yes" = "1" ]; then return 0; fi
  read -r -p "$prompt [y/N] " ans
  case "$ans" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

human() { numfmt --to=iec-i --suffix=B "$1" 2>/dev/null || echo "$1 bytes"; }

# sha256 of a file, portable across distros
sha256() { sha256sum "$1" | cut -d' ' -f1; }

# Make sure the caller is NOT root: wimlib mount only works as non-root and
# several tools dislike being run as root (they write user-owned temp files).
refuse_root() {
  if [ "$(id -u)" = "0" ]; then
    die "do not run this as root. wimlib mount/apply work as a normal user and
       a root-owned tool cache breaks later runs."
  fi
}

# Windows ISO layout sanity: these must exist before we bother mounting anything.
check_windows_iso_tree() {
  local tree="$1"
  local missing=()
  for rel in sources/boot.wim efi/boot/bootx64.efi; do
    [ -e "$tree/$rel" ] || missing+=("$rel")
  done
  # install.wim OR install.swm (split image)
  if ! ls "$tree"/sources/install.wim >/dev/null 2>&1 && \
     ! ls "$tree"/sources/install*.swm >/dev/null 2>&1; then
    missing+=("sources/install.wim|install*.swm")
  fi
  if ((${#missing[@]})); then
    die "not a Windows install tree ($tree): missing ${missing[*]}"
  fi
}

# Detect the El Torito boot images present in a Windows tree.
detect_boot_images() {
  local tree="$1"
  local bios="" efi=""
  # BIOS: boot/etfsboot.com (most Windows ISOs)
  [ -f "$tree/boot/etfsboot.com" ] && bios="boot/etfsboot.com"
  # UEFI: either efisys.bin or efisys_noprompt.bin (case may vary)
  for cand in \
    efi/microsoft/boot/efisys_noprompt.bin \
    efi/microsoft/boot/efisys.bin \
    EFI/Microsoft/Boot/efisys_noprompt.bin \
    EFI/Microsoft/Boot/efisys.bin
  do
    [ -f "$tree/$cand" ] && efi="$cand" && break
  done
  printf 'BIOS=%s\nEFI=%s\n' "$bios" "$efi"
}

# ---------------------------------------------------------------- GNU-style notice
# Short startup notice + `--show w` / `--show c` sections, per the GNU convention.
WINSLIM_YEAR="${WINSLIM_YEAR:-2026}"
WINSLIM_AUTHOR="${WINSLIM_AUTHOR:-don0ox1}"

gpl_banner() {
  cat <<BANNER
winslim-toolkit  版权所有 (C) ${WINSLIM_YEAR} ${WINSLIM_AUTHOR}
本程序不提供任何担保；详情请输入 "--show w"。
这是自由软件，欢迎您重新分发。
在特定条件下；输入 "--show c" 查看详情。
BANNER
}

# 从 LICENSE 中截取 GPLv3 的某一节（w=免责声明 §15，c=分发条件 §2-§6）
gpl_section() {
  local lic="${WINSLIM_ROOT:-.}/LICENSE"
  local from to label
  if [ "$1" = "w" ]; then label="免责声明 (GPLv3 §15)"; from='15. Disclaimer of Warranty.'; to='16. Limitation of Liability.'
  elif [ "$1" = "c" ]; then label="分发条件 (GPLv3 §2–§6)"; from='2. Basic Permissions.'; to='7. Additional Terms.'
  else return 1; fi
  if [ -f "$lic" ]; then
    printf '\n==== %s ====\n' "$label"
    awk -v a="$from" -v b="$to" '
      index($0, a) > 0 { on = 1 }
      on && index($0, b) > 0 { exit }
      on { print }
    ' "$lic"
  else
    printf 'LICENSE not found; see https://www.gnu.org/licenses/gpl-3.0.txt\n'
  fi
}

# 在脚本入口调用：gpl_init "$@"
#   --show w | --show c  -> 打印对应 GPL 章节后退出
#   无参数（交互式/裸跑）-> 打印简短提示，然后继续走脚本自己的用法提示
gpl_init() {
  if [ "${1:-}" = "--show" ]; then
    gpl_section "${2:-}" || die "用法: --show w|c"
    exit 0
  fi
  if [ "$#" -eq 0 ]; then
    gpl_banner
    echo
  fi
}
