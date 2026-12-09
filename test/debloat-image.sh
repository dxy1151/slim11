#!/usr/bin/env bash
# debloat-image.sh -- remove consumer payloads AND their provisioning records.
#
# The important part: deleting `Program Files\WindowsApps\<pkg>` alone does not
# remove an app. Windows decides what to provision from the registry:
#   HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Applications\<pkg>
# Leave those entries and the packages come back on first logon (verified: a
# "slim" image still had 48 Applications entries and re-provisioned Clipchamp,
# Teams, Bing, Solitaire...). This script edits the hives offline with hivex.
#
# It also removes the Edge *browser* while keeping the WebView2 runtime, which
# lives in `Program Files (x86)\Microsoft\EdgeWebView` and has its own
# msedge.dll / msedgewebview2.exe. No anti-cheat depends on Edge.
#
# Usage:
#   ./test/debloat-image.sh --tree ./out/base-tree [--keep-edge] [--keep-payloads]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
source "$ROOT/lib/common.sh"
gpl_init "$@"   # --show w|c，裸跑时打印 GNU 风格提示
require_cmd wimlib-imagex
python3 -c "import hivex" 2>/dev/null || die "python3-hivex missing (./bootstrap.sh core)"

TREE=""; KEEP_EDGE=0; KEEP_PAYLOADS=0
while (($#)); do
  case "$1" in
    --tree) TREE="$2"; shift 2 ;;
    --keep-edge) KEEP_EDGE=1; shift ;;
    --keep-payloads) KEEP_PAYLOADS=1; shift ;;
    *) shift ;;
  esac
done
[ -n "$TREE" ] || die "usage: $0 --tree <extracted-tree> [--keep-edge] [--keep-payloads]"
WIM="$TREE/sources/install.wim"
[ -f "$WIM" ] || die "install.wim not found in $TREE/sources (debloat before splitting)"
refuse_root

# Appx names that are safe to drop (payload + provisioning record).
APPX_PATTERNS=(
  'Microsoft.MicrosoftOfficeHub' 'Clipchamp' 'SolitaireCollection' 'WindowsFeedbackHub'
  'ZuneMusic' 'ZuneVideo' 'GetHelp' 'MSTeams' 'Teams'
  'BingWeather' 'BingNews' 'BingSearch' 'YourPhone' 'CrossDevice'
  'Todos' 'StickyNotes' 'PowerAutomate' 'DevHome' 'OutlookForWindows' 'QuickAssist'
  'Alarms' 'SoundRecorder' 'People' 'SkypeApp' 'Copilot' 'WebExperience'
  'Microsoft.MicrosoftFamily' 'Microsoft.Paint' 'Microsoft.WindowsCamera'
)

WORK="$TREE/../debloat-work"
rm -rf "$WORK"; mkdir -p "$WORK/hive"

log "1/4 extracting registry hives from the image"
wimlib-imagex extract "$WIM" 1 --nullglob --dest-dir="$WORK/hive" \
  '/Windows/System32/config/SOFTWARE' '/Windows/System32/config/SYSTEM' \
  '/Windows/System32/config/SOFTWARE.LOG1' '/Windows/System32/config/SOFTWARE.LOG2' \
  '/Windows/System32/config/SYSTEM.LOG1' '/Windows/System32/config/SYSTEM.LOG2' \
  >/dev/null 2>&1
for h in SOFTWARE SYSTEM; do
  [ -f "$WORK/hive/$h" ] || die "hive extraction failed: $WORK/hive/$h missing (wimlib error above)"
done

log "2/4 editing hives (Appx provisioning + Edge registration)"
PATTERNS="$(printf '%s\n' "${APPX_PATTERNS[@]}")" KEEP_EDGE="$KEEP_EDGE" python3 - "$WORK/hive" <<'PY'
import os, sys, hivex

hive_dir = sys.argv[1]
patterns = [p.strip() for p in os.environ['PATTERNS'].splitlines() if p.strip()]
keep_edge = os.environ.get('KEEP_EDGE') == '1'

def find(h, path):
    node = h.root()
    for part in path.split('\\'):
        if not part:
            continue
        nxt = h.node_get_child(node, part)
        if nxt is None:
            return None, None
        parent, node = node, nxt
    return parent, node

def delete_path(h, path):
    parent, node = find(h, path)
    if node is None:
        return False
    h.node_delete_child(node)
    return True

def child_names(h, path):
    _, node = find(h, path)
    if node is None:
        return []
    return [h.node_name(k) for k in h.node_children(node)]

report = {'appx_deleted': 0, 'edge_keys': 0}
soft = hivex.Hivex(os.path.join(hive_dir, 'SOFTWARE'), write=True)
CS = 'Microsoft\\Windows\\CurrentVersion\\Appx\\AppxAllUserStore'

for bucket in ('Applications', 'InboxApplications'):
    base = f'{CS}\\{bucket}'
    for name in child_names(soft, base):
        low = name.lower()
        if any(p.lower() in low for p in patterns):
            if delete_path(soft, f'{base}\\{name}'):
                report['appx_deleted'] += 1

if not keep_edge:
    edge_keys = [
        'Microsoft\\Edge', 'Microsoft\\EdgeUpdate',
        'WOW6432Node\\Microsoft\\Edge', 'WOW6432Node\\Microsoft\\EdgeUpdate',
        'Microsoft\\Windows\\CurrentVersion\\Uninstall\\Microsoft Edge',
        'Microsoft\\Windows\\CurrentVersion\\Uninstall\\Microsoft Edge Update',
        'WOW6432Node\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Microsoft Edge',
        'WOW6432Node\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Microsoft Edge Update',
        'Microsoft\\Windows\\CurrentVersion\\App Paths\\msedge.exe',
        'Clients\\StartMenuInternet\\Microsoft Edge',
        'Clients\\StartMenuInternet\\MSEdge',
    ]
    for k in edge_keys:
        if delete_path(soft, k):
            report['edge_keys'] += 1

    # Classes 下所有 MicrosoftEdge* 子键（协议处理器等）
    for name in child_names(soft, 'Classes'):
        if name.lower().startswith('microsoftedge'):
            if delete_path(soft, f'Classes\\{name}'):
                report['edge_keys'] += 1

    # RegisteredApplications 里只移除 Edge 的值，保留其他应用
    ok, node = find(soft, 'RegisteredApplications')
    if node is not None:
        vals = soft.node_values(node)
        keep = [v for v in vals if not soft.value_key(v).lower().startswith('microsoft edge')]
        if len(keep) != len(vals):
            soft.node_set_values(node, keep)
            report['edge_keys'] += 1
soft_out = os.path.join(hive_dir, 'SOFTWARE.new')
soft.commit(soft_out)
os.replace(soft_out, os.path.join(hive_dir, 'SOFTWARE'))

sysh = hivex.Hivex(os.path.join(hive_dir, 'SYSTEM'), write=True)
if not keep_edge:
    for svc in ('edgeupdate', 'edgeupdatem', 'MicrosoftEdgeElevationService'):
        for cs in ('ControlSet001', 'ControlSet002'):
            if delete_path(sysh, f'{cs}\\Services\\{svc}'):
                report['edge_keys'] += 1
sys_out = os.path.join(hive_dir, 'SYSTEM.new')
sysh.commit(sys_out)
os.replace(sys_out, os.path.join(hive_dir, 'SYSTEM'))

print(f"   AppxAllUserStore entries deleted : {report['appx_deleted']}")
print(f"   Edge registry keys deleted       : {report['edge_keys']}")
PY

log "3/4 writing hives back and removing logs (transaction logs would undo the edit)"
CMDS="$WORK/update.cmds"; : > "$CMDS"
for f in SOFTWARE SYSTEM; do
  printf 'add "%s" "/Windows/System32/config/%s"\n' "$WORK/hive/$f" "$f" >> "$CMDS"
done
for f in SOFTWARE.LOG1 SOFTWARE.LOG2 SYSTEM.LOG1 SYSTEM.LOG2; do
  printf 'delete --force "/Windows/System32/config/%s"\n' "$f" >> "$CMDS"
done
if [ "$KEEP_PAYLOADS" = "0" ]; then
  for pat in "${APPX_PATTERNS[@]}"; do
    # delete every WindowsApps child whose name contains the pattern
    wimlib-imagex dir "$WIM" 1 --path='/Program Files/WindowsApps' 2>/dev/null \
      | awk -F/ -v p="$pat" 'NF==4 && index(tolower($0), tolower(p)) { print "/Program Files/WindowsApps/" $4 }' \
      | while IFS= read -r path; do printf 'delete --force --recursive "%s"\n' "$path" >> "$CMDS"; done
  done
  for rel in 'Windows/Web/Wallpaper' 'Windows/Web/Screen' 'Windows/Web/4K' \
             'Windows/Panther' 'Windows/Help' 'Windows/System32/Recovery' \
             'Windows/System32/OneDriveSetup.exe' 'Windows/System32/OneDrive.ico'; do
    printf 'delete --force --recursive "/%s"\n' "$rel" >> "$CMDS"
  done
fi
if [ "$KEEP_EDGE" = "0" ]; then
  wimlib-imagex dir "$WIM" 1 --path='/Windows/System32/Tasks' 2>/dev/null \
    | awk -F/ 'NF==5 && tolower($0) ~ /edge/ { print $0 }' \
    | while IFS= read -r path; do printf 'delete --force "%s"\n' "$path" >> "$CMDS"; done
  for rel in 'Program Files (x86)/Microsoft/Edge' 'Program Files (x86)/Microsoft/EdgeCore' \
             'Program Files (x86)/Microsoft/EdgeUpdate' \
             'ProgramData/Microsoft/EdgeUpdate' 'ProgramData/Microsoft/Edge' \
             'Windows/SystemApps/Microsoft.MicrosoftEdgeDevToolsClient_8wekyb3d8bbwe' \
             'Windows/System32/MicrosoftEdgeCP.exe' 'Windows/System32/MicrosoftEdgeSH.exe' \
             'Windows/System32/MicrosoftEdgeBCHost.exe' 'Windows/System32/MicrosoftEdgeDevTools.exe' \
             'Windows/System32/EdgeManager.dll' 'Windows/System32/EdgeResetPlugin.dll' \
             'Windows/System32/EdgeContent.dll' 'Windows/System32/edgeIso.dll' \
             'ProgramData/Microsoft/Windows/Start Menu/Programs/Microsoft Edge.lnk'; do
    printf 'delete --force --recursive "/%s"\n' "$rel" >> "$CMDS"
  done
fi
log "   $(wc -l < "$CMDS") update commands"
wimlib-imagex update "$WIM" 1 < "$CMDS" 2>&1 | tail -3

log "4/4 verifying"
python3 - "$WORK/hive" <<'PY'
import os, sys, hivex
hive_dir = sys.argv[1]
try:
    soft = hivex.Hivex(os.path.join(hive_dir, 'SOFTWARE'), write=False)
    base = 'Microsoft\\Windows\\CurrentVersion\\Appx\\AppxAllUserStore\\Applications'
    node = soft.root()
    for part in base.split('\\'):
        node = soft.node_get_child(node, part)
    n = len(soft.node_children(node)) if node else 0
    print(f'   surviving AppxAllUserStore entries: {n}')
except Exception as e:
    print('   verify failed:', e)
PY
ok "debloat done"
