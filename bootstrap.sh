#!/usr/bin/env bash
# bootstrap.sh -- fetch the whole toolchain WITHOUT root.
#
# Why: slimming a Windows image needs wimlib / genisoimage / QEMU / OVMF / swtpm,
# and on a locked-down box you often have no sudo. Everything here is fetched as
# .deb files with `apt-get download` and unpacked with `dpkg-deb -x` into ./tools.
# Nothing is installed system-wide; remove ./tools to uninstall.
#
# Usage:
#   ./bootstrap.sh all        # everything (core + vm + ocr + installer)
#   ./bootstrap.sh core       # wimlib, genisoimage, xorriso, 7zip, mtools, hivex
#   ./bootstrap.sh vm         # QEMU + OVMF + swtpm (VM smoke tests)
#   ./bootstrap.sh ocr        # tesseract (read text off VM screenshots)
#   ./bootstrap.sh installer  # NSIS (build Windows installers on Linux)
#   ./bootstrap.sh check      # report what is present / runnable
#
# Tested on Ubuntu 24.04+/26.04 (Debian packaging). Needs `apt-get download`
# (any user can run it) and network access to your distro mirror.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${PREFIX:-$HERE/tools}"
DL="$HERE/.deb-cache"

# package groups ------------------------------------------------------------
CORE_PKGS=(
  wimtools              # wimlib-imagex: mount / apply / capture / split / info
  genisoimage           # the only one in Debian that can emit UDF (-udf)
  xorriso               # inspection + isoinfo replacement (no -udf here!)
  p7zip-full            # 7z for payload zips and SFX building
  7zip                  # newer name on some releases; harmless if missing
  mtools                # build/seed FAT images without root
  libhivex-bin          # hivexsh/hivexml: read+edit BCD and registry hives
  python3-hivex         # python bindings for the same
  python3-pil           # screenshots -> PNG
  xxhash                # xxhsum: fast hashes for build comparison (xxh64 / xxh3)
)

VM_PKGS=(
  qemu-system-x86
  qemu-system-common
  qemu-system-data
  qemu-utils
  ovmf-generic          # OVMF_CODE_4M.fd / _4M.secboot.fd / VARS
  swtpm
  swtpm-libs
  libtpms0
  vgabios               # vgabios-stdvga.bin (QEMU boot without it fails)
  seabios               # bios.bin for the same reason
)

# runtime libs QEMU/swtpm need but that are not pulled in by dpkg-deb -x
VM_LIB_PKGS=(
  libpmem1 libfdt1 librdmacm1t64 libslirp0 libaio1t64 libndctl6 libdaxctl1
)

OCR_PKGS=(
  tesseract-ocr tesseract-ocr-eng tesseract-ocr-chi-sim
  libtesseract5 libleptonica6
)

INSTALLER_PKGS=(nsis nsis-common)

# ---------------------------------------------------------------------------
# ---- GNU-style notice -----------------------------------------------------
WINSLIM_YEAR="${WINSLIM_YEAR:-2026}"
WINSLIM_AUTHOR="${WINSLIM_AUTHOR:-don0ox1}"
gpl_banner() {
  cat <<BANNER
bootstrap.sh (winslim-toolkit)  版权所有 (C) ${WINSLIM_YEAR} ${WINSLIM_AUTHOR}
本程序不提供任何担保；详情请输入 "--show w"。
这是自由软件，欢迎您重新分发。
在特定条件下；输入 "--show c" 查看详情。
BANNER
}
gpl_show() {
  local lic="$HERE/LICENSE" from to label
  if [ "$1" = "w" ]; then label="免责声明 (GPLv3 §15)"; from='15. Disclaimer of Warranty.'; to='16. Limitation of Liability.'
  elif [ "$1" = "c" ]; then label="分发条件 (GPLv3 §2–§6)"; from='2. Basic Permissions.'; to='7. Additional Terms.'
  else echo "用法: --show w|c"; exit 1; fi
  [ -f "$lic" ] || { echo "LICENSE not found"; exit 1; }
  printf '\n==== %s ====\n' "$label"
  awk -v a="$from" -v b="$to" 'index($0,a)>0{on=1} on&&index($0,b)>0{exit} on{print}' "$lic"
}

C_RESET=$'\033[0m'; C_OK=$'\033[32m'; C_WARN=$'\033[33m'; C_ERR=$'\033[31m'; C_DIM=$'\033[2m'
log()  { printf '%s[bootstrap]%s %s\n' "$C_DIM" "$C_RESET" "$*"; }
ok()   { printf '%s  ok%s   %s\n' "$C_OK" "$C_RESET" "$*"; }
warn() { printf '%s  warn%s %s\n' "$C_WARN" "$C_RESET" "$*"; }
die()  { printf '%s  FAIL%s %s\n' "$C_ERR" "$C_RESET" "$*" >&2; exit 1; }

need_cmd() { command -v "$1" >/dev/null 2>&1; }

fetch_group() {
  local label="$1"; shift
  local pkgs=("$@")
  mkdir -p "$DL" "$PREFIX"
  log "group: $label (${#pkgs[@]} packages)"
  local failed=()
  for pkg in "${pkgs[@]}"; do
    ( cd "$DL" && apt-get download "$pkg" >/dev/null 2>&1 )
    if compgen -G "$DL/${pkg}_*.deb" >/dev/null; then
      for d in "$DL/${pkg}_"*.deb; do dpkg-deb -x "$d" "$PREFIX" 2>/dev/null || true; done
      ok "$pkg"
    else
      warn "$pkg not available in this release (skipped)"
      failed+=("$pkg")
    fi
  done
  if ((${#failed[@]})); then
    warn "skipped: ${failed[*]}"
  fi
}

# Debian ships /usr/bin/7z as a wrapper that hardcodes /usr/lib/7zip/<bin>.
# Unpacked into a prefix that path does not exist, so the wrapper dies with
# "exec: /usr/lib/7zip/7z: not found". Create 7zz that calls the real binary.
fix_7zip() {
  local real="$PREFIX/usr/lib/7zip/7z"
  [ -x "$real" ] || return 0
  cat > "$PREFIX/usr/bin/7zz" <<EOF
#!/bin/sh
exec "$real" "\$@"
EOF
  chmod +x "$PREFIX/usr/bin/7zz"
  ok "7zz wrapper -> $real"
}

# QEMU looks for BIOS/VGA ROMs in a couple of dirs; merge them so -L works.
merge_roms() {
  local share="$PREFIX/usr/share"
  mkdir -p "$share/qemu"
  for d in "$share/seabios" "$share/vgabios" "$share/ipxe" "$share/ovmf"; do
    [ -d "$d" ] || continue
    find "$d" -maxdepth 1 -name '*.bin' -exec cp -n {} "$share/qemu/" \; 2>/dev/null || true
  done
}

verify() {
  local rc=0
  echo
  echo "=== tool check (PREFIX=$PREFIX) ==="
  # tell env.sh which prefix we populated (it defaults to ./tools)
  # shellcheck disable=SC1091
  if [ -f "$HERE/env.sh" ]; then
    WINSLIM_PREFIX="$PREFIX" source "$HERE/env.sh" >/dev/null 2>&1
  fi
  local tools=(wimlib-imagex genisoimage isoinfo xorriso 7z 7zz mcopy hivexsh qemu-system-x86_64 qemu-img swtpm tesseract makensis)
  for t in "${tools[@]}"; do
    if command -v "$t" >/dev/null 2>&1; then
      printf '  %syes%s %-22s %s\n' "$C_OK" "$C_RESET" "$t" "$(command -v "$t")"
    else
      printf '  %s no%s %-22s\n' "$C_WARN" "$C_RESET" "$t"
      rc=1
    fi
  done
  echo
  echo "=== runtime smoke test ==="
  command -v wimlib-imagex >/dev/null 2>&1 && wimlib-imagex --version 2>/dev/null | head -1
  command -v genisoimage  >/dev/null 2>&1 && genisoimage --version 2>/dev/null | head -1
  command -v qemu-system-x86_64 >/dev/null 2>&1 && qemu-system-x86_64 --version 2>/dev/null | head -1
  command -v swtpm >/dev/null 2>&1 && swtpm --version 2>/dev/null | head -1
  test -f "$PREFIX/usr/share/OVMF/OVMF_CODE_4M.ms.fd" \
    && ok "OVMF firmware present" \
    || warn "OVMF firmware missing (VM tests that need UEFI will fail)"
  return $rc
}


# Copy the Debian copyright file of every unpacked package into ./tools/LICENSES
# so the license texts travel with the toolchain if you copy ./tools elsewhere.
# Required when redistributing the unpacked binaries: GPL/LGPL packages must ship
# their license text, and GPL also requires you to offer the corresponding source
# (the Ubuntu archive below is that offer as long as you point at the exact version).
collect_licenses() {
  local dest="$PREFIX/LICENSES"
  local n=0
  mkdir -p "$dest"
  for cop in "$PREFIX"/usr/share/doc/*/copyright; do
    [ -f "$cop" ] || continue
    local pkg; pkg="$(basename "$(dirname "$cop")")"
    cp -f "$cop" "$dest/${pkg}.copyright" && n=$((n + 1))
  done
  {
    echo "Third-party license texts for the unpacked toolchain"
    echo "===================================================="
    echo
    echo "These files are verbatim /usr/share/doc/<package>/copyright files from the"
    echo "Ubuntu/Debian packages that bootstrap.sh unpacked into ./tools."
    echo "Collected: $(date -u '+%Y-%m-%d %H:%M UTC')"
    echo
    echo "Each package keeps its upstream license; slim11 does not re-license them."
    echo "Packages and their licenses:"
    local cop2 pkg2 lic2
    for cop2 in "$dest"/*.copyright; do
      [ -f "$cop2" ] || continue
      pkg2="$(basename "$cop2" .copyright)"
      lic2="$(awk '/^License:/{print $2; exit}' "$cop2" 2>/dev/null)"
      printf '  %-24s %s\n' "$pkg2" "${lic2:-see file}"
    done
    echo
    echo "GPL/LGPL source code:"
    echo "  The binaries come from the Ubuntu archive; for the exact source of each"
    echo "  package use 'apt-get source <package>' on a matching Ubuntu release, or"
    echo "  the upstream URL recorded in each copyright file."
    echo
    echo "If you redistribute a bundle that contains ./tools, keep this LICENSES"
    echo "directory next to it."
  } > "$dest/README.txt"
  ok "license texts collected: $n file(s) -> tools/LICENSES"
}

main() {
  if [ "${1:-}" = "--show" ]; then gpl_show "${2:-}"; exit 0; fi
  if [ "$#" -eq 0 ]; then
    gpl_banner
    echo
    sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
  fi
  local what="${1:-all}"
  case "$what" in
    core)      fetch_group core "${CORE_PKGS[@]}"; fix_7zip ;;
    vm)        fetch_group vm "${VM_PKGS[@]}"; fetch_group "vm-libs" "${VM_LIB_PKGS[@]}"; merge_roms ;;
    ocr)       fetch_group ocr "${OCR_PKGS[@]}" ;;
    installer) fetch_group installer "${INSTALLER_PKGS[@]}" ;;
    all)
      fetch_group core "${CORE_PKGS[@]}"
      fetch_group vm "${VM_PKGS[@]}"
      fetch_group "vm-libs" "${VM_LIB_PKGS[@]}"
      merge_roms
      fix_7zip
      fetch_group ocr "${OCR_PKGS[@]}"
      fetch_group installer "${INSTALLER_PKGS[@]}"
      ;;
    check) verify; exit $? ;;
    *) die "unknown target '$what' (try: all|core|vm|ocr|installer|check)" ;;
  esac
  collect_licenses || true
  verify || true
  echo
  log "done. next:  source ./env.sh   then use ./bin/*.sh"
}

main "$@"
