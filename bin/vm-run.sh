#!/usr/bin/env bash
# vm-run.sh -- boot the (slimmed) ISO in QEMU with UEFI + Secure Boot + TPM 2.0.
#
# Windows 11 setup refuses to install without TPM 2.0. QEMU has no TPM by itself;
# you need swtpm + `-chardev socket` + `-tpmdev emulator` + `-device tpm-crb`.
# Secure Boot comes from OVMF's secboot build plus a writable VARS copy.
#
# Usage:
#   ./bin/vm-run.sh --iso out.iso [options]
#
# Options:
#   --iso PATH          installer ISO (required)
#   --disk PATH.qcow2   target disk (created if missing)
#   --disk-size 64G     size when creating
#   --mem 8192          guest RAM in MiB
#   --cpus 4
#   --secureboot 0|1    default 1
#   --vnc 127.0.0.1:5959
#   --qmp PATH          default ./vm/qmp.sock
#   --workdir DIR       default ./vm
#   --name NAME         default winslim
#   --no-tpm            disable TPM (only for non-Win11 guests)
#
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
require_cmd qemu-system-x86_64 qemu-img swtpm

ISO=""; DISK=""; DISKSIZE="64G"; MEM=8192; CPUS=4; SECURE=1
VNC="127.0.0.1:5959"; WORKDIR="$WINSLIM_ROOT/vm"; NAME="winslim"; USE_TPM=1; QMP=""

while (($#)); do
  case "$1" in
    --iso)       ISO="$2"; shift 2 ;;
    --disk)      DISK="$2"; shift 2 ;;
    --disk-size) DISKSIZE="$2"; shift 2 ;;
    --mem)       MEM="$2"; shift 2 ;;
    --cpus)      CPUS="$2"; shift 2 ;;
    --secureboot) SECURE="$2"; shift 2 ;;
    --vnc)       VNC="$2"; shift 2 ;;
    --qmp)       QMP="$2"; shift 2 ;;
    --workdir)   WORKDIR="$2"; shift 2 ;;
    --name)      NAME="$2"; shift 2 ;;
    --no-tpm)    USE_TPM=0; shift ;;
    *) warn "ignoring unknown option: $1"; shift ;;
  esac
done

[ -n "$ISO" ] || die "usage: $0 --iso <installer.iso> [--disk d.qcow2]"
require_file "$ISO"
mkdir -p "$WORKDIR"
[ -n "$DISK" ] || DISK="$WORKDIR/disk-$NAME.qcow2"
[ -n "$QMP" ]  || QMP="$WORKDIR/qmp.sock"

# --- firmware ---------------------------------------------------------------
if [ "$SECURE" = "1" ]; then
  CODE="$WINSLIM_OVMF/OVMF_CODE_4M.secboot.fd"
  VARS_SRC="$WINSLIM_OVMF/OVMF_VARS_4M.ms.fd"
else
  CODE="$WINSLIM_OVMF/OVMF_CODE_4M.fd"
  VARS_SRC="$WINSLIM_OVMF/OVMF_VARS_4M.fd"
fi
[ -f "$CODE" ] || die "OVMF not found: $CODE  (run ./bootstrap.sh vm)"
[ -f "$VARS_SRC" ] || die "OVMF vars not found: $VARS_SRC"
VARS="$WORKDIR/vars-$NAME.fd"
[ -f "$VARS" ] || cp "$VARS_SRC" "$VARS"

# --- disk -------------------------------------------------------------------
[ -f "$DISK" ] || { log "creating disk $DISK ($DISKSIZE)"; qemu-img create -f qcow2 "$DISK" "$DISKSIZE" >/dev/null; }

# --- TPM --------------------------------------------------------------------
TPM_ARGS=()
if [ "$USE_TPM" = "1" ]; then
  TPMDIR="$WORKDIR/tpm-$NAME"; SOCK="$WORKDIR/swtpm-$NAME.sock"
  mkdir -p "$TPMDIR"; rm -f "$SOCK"
  swtpm socket --tpm2 --tpmstate dir="$TPMDIR" \
    --ctrl type=unixio,path="$SOCK" \
    --log "file=$WORKDIR/swtpm-$NAME.log" --daemon --pid "file=$WORKDIR/swtpm-$NAME.pid"
  sleep 1
  TPM_ARGS=(-chardev socket,id=chrtpm,path="$SOCK"
            -tpmdev emulator,id=tpm0,chardev=chrtpm
            -device tpm-crb,tpmdev=tpm0)
fi

rm -f "$QMP"
# let the caller drive QMP without root games
( for _ in $(seq 1 120); do [ -S "$QMP" ] && chmod 666 "$QMP" && break; sleep 0.5; done ) &

log "boot: $ISO"
log "disk: $DISK   mem: ${MEM}M  cpus: $CPUS  secureboot: $SECURE  tpm: $USE_TPM"
log "vnc : $VNC    qmp: $QMP"

exec qemu-system-x86_64 \
  -name "$NAME" -accel kvm -machine q35 -cpu host -smp "$CPUS" -m "$MEM" \
  -drive if=pflash,format=raw,readonly=on,file="$CODE" \
  -drive if=pflash,format=raw,file="$VARS" \
  "${TPM_ARGS[@]}" \
  -device qemu-xhci,id=xhci \
  -device usb-tablet,bus=xhci.0 \
  -drive file="$DISK",if=none,id=d0,format=qcow2,cache=writeback \
  -device ide-hd,bus=ide.0,drive=d0 \
  -drive file="$ISO",media=cdrom,if=none,id=cd0,readonly=on \
  -device ide-cd,bus=ide.2,drive=cd0 \
  -netdev user,id=n0 -device e1000e,netdev=n0,romfile= \
  -vga std -display "vnc=$VNC" \
  -qmp unix:"$QMP",server=on,wait=off \
  -boot order=d,menu=on \
  -L "${QEMU_ROMDIR:-}"
