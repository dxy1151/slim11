#!/usr/bin/env bash
# vm-pair.sh -- boot TWO Windows installers side by side, constrained to
# efficiency cores only.
#
# Why a separate script: a single VM is easy, but running two at once on a hybrid
# CPU needs deliberate placement, otherwise the scheduler puts both VMs on the
# same P-core and the host stutters. This pins VM A to the first half of the
# E-core set and VM B to the second half, and caps RAM per VM.
#
# Usage:
#   ./test/vm-pair.sh --iso-a A.iso --iso-b B.iso
#
# Options:
#   --iso-a / --iso-b      installers to boot (required)
#   --cpus 4               vCPUs per VM (must be <= half the E-core count)
#   --mem 6144             RAM per VM in MiB
#   --disk-size 64G        qcow2 size
#   --workdir DIR          default /mnt/data4t/winslim-vm
#   --vnc-base 5901        VNC display base port (A=base, B=base+1)
#   --tpm 0|1              TPM 2.0 emulation (Windows 11 needs 1), default 1
#   --gpu-a ID / --gpu-b ID  optional VFIO passthrough, e.g. 0000:06:00.0
#
# Notes on GPUs: consumer GeForce cards cannot be sliced -- there is no SR-IOV
# and no vGPU for GeForce. "4 GB per VM" is not implementable; passthrough gives
# a VM the WHOLE card. See docs/PITFALLS.md.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
# env.sh puts swtpm's private lib dir on LD_LIBRARY_PATH; without it swtpm dies
# with "libswtpm_libtpms.so.0: cannot open shared object file".
if [ -z "${WINSLIM_PREFIX:-}" ] && [ -d "$ROOT/tools" ]; then
  # shellcheck disable=SC1091
  source "$ROOT/env.sh" >/dev/null 2>&1 || true
elif [ -n "${WINSLIM_PREFIX:-}" ]; then
  WINSLIM_PREFIX="$WINSLIM_PREFIX" source "$ROOT/env.sh" >/dev/null 2>&1 || true
fi
source "$ROOT/lib/common.sh"

gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
ISO_A=""; ISO_B=""; CPUS=4; MEM=6144; DISKSIZE="64G"
WORKDIR="/mnt/data4t/winslim-vm"; VNC_BASE=5901; USE_TPM=1
GPU_A=""; GPU_B=""; AGENT_A=""; AGENT_B=""; OFFLINE="${WINSLIM_OFFLINE:-0}"; MDISK_A="${WINSLIM_MDISK_A:-}"; MDISK_B="${WINSLIM_MDISK_B:-}"

while (($#)); do
  case "$1" in
    --iso-a) ISO_A="$2"; shift 2 ;;
    --iso-b) ISO_B="$2"; shift 2 ;;
    --cpus) CPUS="$2"; shift 2 ;;
    --mem) MEM="$2"; shift 2 ;;
    --disk-size) DISKSIZE="$2"; shift 2 ;;
    --workdir) WORKDIR="$2"; shift 2 ;;
    --vnc-base) VNC_BASE="$2"; shift 2 ;;
    --tpm) USE_TPM="$2"; shift 2 ;;
    --gpu-a) GPU_A="$2"; shift 2 ;;
    --agent-a) AGENT_A="$2"; shift 2 ;;
    --agent-b) AGENT_B="$2"; shift 2 ;;
    --gpu-b) GPU_B="$2"; shift 2 ;;
    *) shift ;;
  esac
done
[ -n "$ISO_A" ] && [ -n "$ISO_B" ] || die "usage: $0 --iso-a A.iso --iso-b B.iso"
require_file "$ISO_A"; require_file "$ISO_B"
require_cmd qemu-system-x86_64 qemu-img swtpm

# --- E-core discovery ------------------------------------------------------
if [ -r /sys/devices/cpu_atom/cpus ]; then
  ECORE_SPEC="$(cat /sys/devices/cpu_atom/cpus)"     # e.g. "12-19"
else
  ECORE_SPEC=""
  warn "no hybrid PMU info; falling back to all cores"
fi

expand_cpus() {  # "12-19,22" -> newline separated list
  local spec="$1" part lo hi i
  IFS=',' read -ra parts <<<"$spec"
  for part in "${parts[@]}"; do
    if [[ "$part" == *-* ]]; then
      lo="${part%-*}"; hi="${part#*-}"
      for ((i=lo; i<=hi; i++)); do echo "$i"; done
    else
      echo "$part"
    fi
  done
}

mapfile -t ECPUS < <(expand_cpus "${ECORE_SPEC:-0-$(($(nproc)-1))}")
if ((${#ECPUS[@]} < CPUS * 2)); then
  die "need at least $((CPUS*2)) E-cores for two VMs, found ${#ECPUS[@]} (${ECORE_SPEC:-all})"
fi
A_CPUS="$(IFS=,; echo "${ECPUS[*]:0:CPUS}")"
B_CPUS="$(IFS=,; echo "${ECPUS[*]:CPUS:CPUS}")"

mkdir -p "$WORKDIR"
log "E-cores available : ${ECORE_SPEC:-all}"
log "VM A pinned to    : $A_CPUS   (${CPUS} vCPU, ${MEM} MiB)"
log "VM B pinned to    : $B_CPUS   (${CPUS} vCPU, ${MEM} MiB)"
log "workdir           : $WORKDIR"

OVMF_CODE="${WINSLIM_OVMF:-$ROOT/tools/usr/share/OVMF}/OVMF_CODE_4M.secboot.fd"
OVMF_VARS_SRC="${WINSLIM_OVMF:-$ROOT/tools/usr/share/OVMF}/OVMF_VARS_4M.ms.fd"
[ -f "$OVMF_CODE" ] || die "OVMF not found at $OVMF_CODE (run ./bootstrap.sh vm)"
[ -f "$OVMF_VARS_SRC" ] || die "OVMF vars not found at $OVMF_VARS_SRC"

start_one() {  # name iso cpulist vncport gpu agent mdisk
  local name="$1" iso="$2" cpus="$3" vnc="$4" gpu="$5" agent="${6:-}" mdisk="${7:-}"
  local qcow="$WORKDIR/disk-$name.qcow2"
  local vars="$WORKDIR/vars-$name.fd"
  local qmp="$WORKDIR/qmp-$name.sock"
  local logf="$WORKDIR/console-$name.log"

  [ -f "$qcow" ] || { log "creating $qcow ($DISKSIZE)"; qemu-img create -f qcow2 "$qcow" "$DISKSIZE" >/dev/null; }
  [ -f "$vars" ] || cp "$OVMF_VARS_SRC" "$vars"

  local tpm_args=()
  if [ "$USE_TPM" = "1" ]; then
    local tpmdir="$WORKDIR/tpm-$name" sock="$WORKDIR/swtpm-$name.sock"
    mkdir -p "$tpmdir"; rm -f "$sock"
    swtpm socket --tpm2 --tpmstate dir="$tpmdir" \
      --ctrl type=unixio,path="$sock" \
      --log "file=$WORKDIR/swtpm-$name.log" --daemon --pid "file=$WORKDIR/swtpm-$name.pid"
    sleep 1
    tpm_args=(-chardev socket,id=chrtpm,path="$sock"
              -tpmdev emulator,id=tpm0,chardev=chrtpm
              -device tpm-crb,tpmdev=tpm0)
  fi

  rm -f "$qmp"
  local net_args=()
  if [ "$OFFLINE" = "1" ]; then
    # 必须显式 -nic none：不给网络参数时 QEMU 会自动补一张默认 e1000e
    net_args=(-nic none)
  else
    net_args=(-netdev user,id=n0 -device e1000e,netdev=n0,romfile=)
  fi

  local mdisk_args=()
  if [ -n "$mdisk" ]; then
    mdisk_args=(-drive file="$mdisk",if=none,id=md0,format=raw
                -device ide-hd,bus=ide.1,drive=md0)
  fi

  local agent_args=()
  if [ -n "$agent" ]; then
    agent_args=(-drive file="$agent",media=cdrom,if=none,id=cd1,readonly=on
                -device ide-cd,bus=ide.3,drive=cd1)
  fi

  local gpu_args=()
  if [ -n "$gpu" ]; then
    gpu_args=(-device vfio-pci,host="$gpu",multifunction=on)
    warn "$name: passing through $gpu (the whole card, not a 4 GB slice)"
  else
    gpu_args=(-vga std)
  fi

  log "starting $name  iso=$(basename "$iso")  vnc=127.0.0.1:$vnc"
  setsid nohup taskset -c "$cpus" qemu-system-x86_64 \
    -name "winslim-$name" -accel kvm -machine q35 -cpu host \
    -smp "$CPUS",sockets=1,cores="$CPUS",threads=1 -m "$MEM" \
    -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
    -drive if=pflash,format=raw,file="$vars" \
    "${tpm_args[@]}" \
    -device qemu-xhci,id=xhci -device usb-tablet,bus=xhci.0 \
    -drive file="$qcow",if=none,id=d0,format=qcow2,cache=writeback \
    -device ide-hd,bus=ide.0,drive=d0 \
    -drive file="$iso",media=cdrom,if=none,id=cd0,readonly=on \
    -device ide-cd,bus=ide.2,drive=cd0 \
    "${agent_args[@]}" \
    "${mdisk_args[@]}" \
    "${net_args[@]}" \
    "${gpu_args[@]}" \
    -display "vnc=127.0.0.1:$vnc" \
    -qmp unix:"$qmp",server=on,wait=off \
    -boot order=d \
    -L "${QEMU_ROMDIR:-$ROOT/tools/usr/share/qemu}" \
    > "$logf" 2>&1 < /dev/null &
  echo $! > "$WORKDIR/qemu-$name.pid"

  # "Press any key to boot from CD or DVD..." times out after ~5 s and then the
  # firmware falls through to "No bootable option". Hammer a key for 20 s.
  (
    for _ in $(seq 1 20); do
      sleep 1
      [ -S "$qmp" ] || continue
      python3 - "$qmp" <<'PYQMP' 2>/dev/null || true
import json, socket, sys
try:
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.settimeout(3); s.connect(sys.argv[1])
    f = s.makefile('rwb'); f.readline()
    f.write(b'{"execute":"qmp_capabilities"}\n'); f.flush(); f.readline()
    f.write(b'{"execute":"send-key","arguments":{"keys":[{"type":"qcode","data":"spc"}]}}\n'); f.flush()
except Exception:
    pass
PYQMP
    done
  ) >/dev/null 2>&1 &
}

start_one A "$ISO_A" "$A_CPUS" "$VNC_BASE" "$GPU_A" "$AGENT_A" "$MDISK_A"
sleep 2
start_one B "$ISO_B" "$B_CPUS" "$((VNC_BASE+1))" "$GPU_B" "$AGENT_B" "$MDISK_B"

sleep 3
echo
log "VMs up. connect with any VNC client:"
echo "   VM A: 127.0.0.1:$VNC_BASE   (vnc://127.0.0.1:$VNC_BASE)"
echo "   VM B: 127.0.0.1:$((VNC_BASE+1))   (vnc://127.0.0.1:$((VNC_BASE+1)))"
echo
echo "   screenshots / OCR over QMP:"
echo "     WINSLIM_QMP=$WORKDIR/qmp-A.sock python3 vm/qmp.py shot"
echo "     WINSLIM_QMP=$WORKDIR/qmp-B.sock python3 vm/qmp.py shot"
echo
echo "   stop:  kill \$(cat $WORKDIR/qemu-A.pid) \$(cat $WORKDIR/qemu-B.pid)"
