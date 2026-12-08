# env.sh -- source this to use the rootless toolchain in ./tools
#
#   source ./env.sh
#
# It prepends ./tools/usr/bin to PATH and appends the unpacked library dirs to
# LD_LIBRARY_PATH. That is all the "no root install" amounts to: the binaries are
# ordinary Debian binaries, they just need their libs found.

if [ -n "${BASH_SOURCE[0]:-}" ]; then
  _WINSLIM_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
  _WINSLIM_HERE="$(pwd)"
fi

WINSLIM_PREFIX="${WINSLIM_PREFIX:-$_WINSLIM_HERE/tools}"
WINSLIM_OVMF="${WINSLIM_OVMF:-$WINSLIM_PREFIX/usr/share/OVMF}"

# --- binaries ---------------------------------------------------------------
case ":$PATH:" in
  *":$WINSLIM_PREFIX/usr/bin:"*) ;;
  *) PATH="$WINSLIM_PREFIX/usr/bin:$WINSLIM_PREFIX/usr/sbin:$PATH" ;;
esac

# --- shared libraries (qemu, swtpm, tesseract, hivex live in different dirs)
_libdirs=""
for _d in \
  "$WINSLIM_PREFIX/usr/lib/x86_64-linux-gnu" \
  "$WINSLIM_PREFIX/usr/lib/x86_64-linux-gnu/swtpm" \
  "$WINSLIM_PREFIX/usr/lib/x86_64-linux-gnu/qemu" \
  "$WINSLIM_PREFIX/usr/lib"
do
  [ -d "$_d" ] && _libdirs="${_libdirs:+$_libdirs:}$_d"
done
if [ -n "$_libdirs" ]; then
  LD_LIBRARY_PATH="${_libdirs}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi

# --- data dirs --------------------------------------------------------------
# tesseract needs TESSDATA_PREFIX; QEMU needs -L pointing at its ROM dir
for _d in "$WINSLIM_PREFIX"/usr/share/tesseract-ocr/*/tessdata; do
  [ -d "$_d" ] && TESSDATA_PREFIX="$_d" && break
done
QEMU_ROMDIR="${QEMU_ROMDIR:-$WINSLIM_PREFIX/usr/share/qemu}"

export PATH LD_LIBRARY_PATH
[ -n "${TESSDATA_PREFIX:-}" ] && export TESSDATA_PREFIX
[ -n "${QEMU_ROMDIR:-}" ] && export QEMU_ROMDIR
export WINSLIM_PREFIX WINSLIM_OVMF

# --- helper: is the toolchain usable? --------------------------------------
winslim_env_report() {
  echo "WINSLIM_PREFIX = $WINSLIM_PREFIX"
  echo "QEMU_ROMDIR    = ${QEMU_ROMDIR:-<unset>}"
  echo "OVMF           = ${WINSLIM_OVMF:-<unset>}"
  echo "TESSDATA       = ${TESSDATA_PREFIX:-<unset>}"
  for t in wimlib-imagex genisoimage xorriso 7z mcopy hivexsh qemu-system-x86_64 swtpm tesseract makensis; do
    printf '  %-22s %s\n' "$t" "$(command -v "$t" 2>/dev/null || echo '-')"
  done
}

unset _libdirs _d _WINSLIM_HERE
