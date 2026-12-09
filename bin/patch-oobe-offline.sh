#!/usr/bin/env bash
# patch-oobe-offline.sh -- stop Windows 11's first-logon OOBE loop, offline.
#
# Symptom this fixes:
#   After an install that completed fine, the machine shows
#   "Why did my PC restart?" / "为什么我的电脑重启了", offers a Next button that wants
#   to install updates, and loops back to the same page whether or not the network
#   works. The underlying error is OOBE's update task failing:
#     [msoobe.exe] TASK: End failed running task ZDP with hr=0x8000FFFF
#
# What it does (all offline, on the mounted Windows partition):
#   1. disables the OOBE chain: windeploy.exe / oobeldr.exe / msoobe.exe -> *.disabled
#   2. SYSTEM\Setup: CmdLine="", OOBEInProgress=0, SetupType=0,
#      SystemSetupInProgress=0, SetupPhase=0, ChildCompletion\* = 0
#   3. SOFTWARE\...\OOBE: BypassNRO=1
#   4. auto-logon for a local account (default Administrator, blank password)
#   5. enables/unlocks built-in Administrator with a blank password (chntpw)
#   6. deletes hive transaction logs so the edits are not replayed away
#
# Usage:
#   sudo ./bin/patch-oobe-offline.sh /dev/nvme0n1p3
#   ./bin/patch-oobe-offline.sh /dev/nvme0n1p3 --user don --dry-run
#
# The partition must NOT be mounted by a running Windows. Back up your data first.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$ROOT/lib/common.sh"
gpl_init "$@"

DEV=""; USERNAME="Administrator"; PASSWORD=""; DRY=0; KEEP_OOBE=0
while (($#)); do
  case "$1" in
    --user) USERNAME="$2"; shift 2 ;;
    --password) PASSWORD="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --keep-oobe-binaries) KEEP_OOBE=1; shift ;;
    *) DEV="$1"; shift ;;
  esac
done
[ -n "$DEV" ] || die "usage: $0 <partition-device> [--user NAME] [--password PW] [--dry-run]"
[ -b "$DEV" ] || die "not a block device: $DEV"
require_cmd python3 wimlib-imagex
python3 -c 'import hivex' 2>/dev/null || die "python3-hivex missing (./bootstrap.sh core)"

# ---------------------------------------------------------------- mount
MNT="$(mktemp -d /tmp/winslim-oobe.XXXXXX)"
CLEANUP_MOUNT=0
cleanup() { [ "$CLEANUP_MOUNT" = "1" ] && { sync; udisksctl unmount -b "$DEV" --force >/dev/null 2>&1 || umount "$MNT" 2>/dev/null; }; }
trap cleanup EXIT

if mountpoint -q "$MNT" 2>/dev/null; then :; fi
if [ "$(id -u)" -eq 0 ]; then
  mount -t ntfs3 -o rw "$DEV" "$MNT" 2>/dev/null || mount -t ntfs-3g -o rw "$DEV" "$MNT" 2>/dev/null || die "mount failed: $DEV"
  CLEANUP_MOUNT=1
else
  require_cmd udisksctl
  mnt="$(udisksctl mount -b "$DEV" 2>/dev/null | sed -n 's/.* at \(.*\)\.$/\1/p')"
  [ -n "${mnt:-}" ] || die "could not mount $DEV (already mounted? try: udisksctl unmount -b $DEV --force)"
  MNT="$mnt"; CLEANUP_MOUNT=1
fi
CFG="$MNT/Windows/System32/config"
[ -f "$CFG/SYSTEM" ] || die "no Windows registry at $CFG -- wrong partition?"
ok "mounted $DEV at $MNT"

# ---------------------------------------------------------------- 1. binaries
if [ "$KEEP_OOBE" = "0" ]; then
  log "1/5 disabling the OOBE launchers"
  for f in windeploy.exe oobeldr.exe msoobe.exe; do
    p="$MNT/Windows/System32/oobe/$f"
    if [ -f "$p" ]; then
      if [ "$DRY" = "1" ]; then ok "would rename oobe/$f -> $f.disabled"
      else mv -f "$p" "$p.disabled" && ok "oobe/$f -> $f.disabled"; fi
    fi
  done
else
  log "1/5 keeping OOBE binaries (--keep-oobe-binaries)"
fi

# ---------------------------------------------------------------- 2..4 registry
log "2/5 rewriting SYSTEM + SOFTWARE (Setup state, BypassNRO, auto-logon)"
[ "$DRY" = "1" ] && warn "dry run: registry not written" || \
python3 - "$CFG" "$USERNAME" "$PASSWORD" <<'PY'
import hivex, struct, os, sys
cfg, user, password = sys.argv[1], sys.argv[2], sys.argv[3]

def s(x): return x.decode() if isinstance(x, bytes) else str(x)
def kids(h, n): return {s(h.node_name(k)): k for k in h.node_children(n)}
def walk(h, path, create=False):
    n = h.root()
    for part in path.split('\\'):
        ks = kids(h, n)
        if part in ks:
            n = ks[part]
        elif create:
            n = h.node_add_child(n, part)
        else:
            return None
    return n
def setdw(h, path, name, val):
    h.node_set_value(walk(h, path, True), {'key': name.encode(), 't': 4,
                                           'value': struct.pack('<I', val)})
def setsz(h, path, name, text):
    h.node_set_value(walk(h, path, True), {'key': name.encode(), 't': 1,
                                           'value': (text + '\x00').encode('utf-16-le')})

def replace(path, mutator):
    tmp = path + '.new'
    h = hivex.Hivex(path, write=True)
    mutator(h)
    h.commit(tmp)
    h = None
    os.replace(tmp, path)

def sysedit(h):
    setsz(h, 'Setup', 'CmdLine', '')
    for name in ('OOBEInProgress', 'SetupType', 'SystemSetupInProgress', 'SetupPhase'):
        setdw(h, 'Setup', name, 0)
    for name in ('setup.exe', 'oobeldr.exe', 'SetupFinalTasks'):
        setdw(h, 'Setup\\Status\\ChildCompletion', name, 0)

def softedit(h):
    setdw(h, 'Microsoft\\Windows\\CurrentVersion\\OOBE', 'BypassNRO', 1)
    wl = 'Microsoft\\Windows NT\\CurrentVersion\\Winlogon'
    setsz(h, wl, 'AutoAdminLogon', '1')
    setsz(h, wl, 'DefaultUserName', user)
    setsz(h, wl, 'DefaultPassword', password)

replace(os.path.join(cfg, 'SYSTEM'), sysedit)
replace(os.path.join(cfg, 'SOFTWARE'), softedit)
print('   SYSTEM + SOFTWARE rewritten')
PY

# ---------------------------------------------------------------- 5. account
log "3/5 enabling $USERNAME with the given password (blank by default)"
if [ "$DRY" = "1" ]; then
  warn "dry run: SAM untouched"
elif [ -x "$HERE/../tools/usr/sbin/chntpw" ]; then
  printf '1\n2\nq\ny\n' | "$HERE/../tools/usr/sbin/chntpw" -u "$USERNAME" "$CFG/SAM" >/dev/null 2>&1 \
    && ok "SAM updated for $USERNAME" || warn "chntpw failed (account may already be usable)"
else
  warn "chntpw not found in tools/ -- skipping SAM edit; enable the account manually"
  warn "  (run: printf '1\\n2\\nq\\ny\\n' | chntpw -u $USERNAME $CFG/SAM)"
fi

# ---------------------------------------------------------------- logs
log "4/5 removing hive transaction logs (they would undo the edits)"
if [ "$DRY" = "1" ]; then
  warn "dry run: logs kept"
else
  for f in SYSTEM.LOG1 SYSTEM.LOG2 SOFTWARE.LOG1 SOFTWARE.LOG2 SAM.LOG1 SAM.LOG2; do
    [ -f "$CFG/$f" ] && rm -f "$CFG/$f" && ok "deleted $f"
  done
fi

# ---------------------------------------------------------------- verify
log "5/5 verifying hives"
[ "$DRY" = "1" ] && { ok "dry run complete"; exit 0; }
python3 - "$CFG" <<'PY'
import hivex, struct, os, sys
cfg = sys.argv[1]
bad = 0
for name in ('SYSTEM', 'SOFTWARE', 'SAM'):
    p = os.path.join(cfg, name)
    if not os.path.exists(p):
        print(f'   {name}: missing'); bad += 1; continue
    with open(p, 'rb') as f:
        head = f.read(512)
    if head[:4] != b'regf':
        print(f'   {name}: not a registry hive'); bad += 1; continue
    seq1, seq2 = struct.unpack('<II', head[4:12])
    chk = 0
    for i in range(0, 508, 4):
        chk ^= struct.unpack('<I', head[i:i+4])[0]
    stored = struct.unpack('<I', head[508:512])[0]
    print(f'   {name}: seq={"clean" if seq1 == seq2 else "DIRTY"} checksum={"ok" if chk == stored else "BAD"}')
    bad += (seq1 != seq2) + (chk != stored)

h = hivex.Hivex(os.path.join(cfg, 'SYSTEM'), write=False)
def s(x): return x.decode() if isinstance(x, bytes) else str(x)
def kids(n): return {s(h.node_name(k)): k for k in h.node_children(n)}
n = h.root()
for part in ('Setup',):
    n = kids(n)[part]
for v in h.node_values(n):
    key = s(h.value_key(v))
    if key in ('CmdLine', 'OOBEInProgress', 'SetupType'):
        t, d = h.value_value(v)
        val = struct.unpack('<I', bytes(d))[0] if t == 4 else bytes(d).decode('utf-16-le', 'ignore').strip('\x00')
        print(f'   Setup\\{key} = {val!r}')
        if key == 'CmdLine' and val:
            bad += 1
        if key in ('OOBEInProgress', 'SetupType') and val != 0:
            bad += 1
sys.exit(1 if bad else 0)
PY
rc=$?
[ "$rc" -eq 0 ] && ok "patch applied -- reboot into the desktop" || die "verification failed, see output above"
