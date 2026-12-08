#!/usr/bin/env python3
"""audit-slim.py -- 对比源 WIM 与精简 WIM，列出被删除的内容，并核对关键组件。

用法:
    python3 audit-slim.py <source.wim> <slim.wim>

输出:
    1. 删除项汇总（按顶层分类，含文件数）
    2. 四类关键组件是否被触碰（WinSxS/CBS/DISM/SFC、Defender/HVCI/CI、
       .NET/VC++/WebView2/Xbox/WMI/RPC/CryptSvc/EventLog、WinRE/VSS/WER）
    3. 逐条列出被删路径（截断显示）
"""
import subprocess
import sys
from collections import Counter, defaultdict

# 关键组件探针：任何一条匹配到被删列表 -> 判定为"触碰"
CRITICAL = {
    "组件存储/修复能力 (WinSxS/CBS/DISM/SFC)": [
        "/Windows/WinSxS/", "/Windows/servicing/", "/Windows/System32/Dism/",
        "/Windows/System32/dismapi.dll", "/Windows/System32/sfc.dll",
        "/Windows/System32/sfc.exe", "/Windows/System32/SmiEngine.dll",
        "/Windows/System32/config/COMPONENTS",
    ],
    "安全与完整性 (Defender/HVCI/CI/PPL/签名)": [
        "/Program Files/Windows Defender", "/ProgramData/Microsoft/Windows Defender",
        "/Windows/System32/ci.dll", "/Windows/System32/hvix64.exe",
        "/Windows/System32/hvax64.exe", "/Windows/System32/securekernel.exe",
        "/Windows/System32/CodeIntegrity/", "/Windows/System32/Cryptographic/",
        "/Windows/System32/winload.efi", "/Windows/System32/boot/",
        "/Windows/System32/SecurityHealth", "/Windows/System32/SecHealthUI",
    ],
    "底层框架/运行库/游戏服务": [
        "/Windows/Microsoft.NET/", "/Windows/assembly/",
        "/Windows/System32/vcruntime140", "/Windows/System32/msvcp140",
        "/Windows/System32/msvcr", "/Windows/System32/ucrtbase.dll",
        "/Windows/System32/Microsoft-Edge-WebView/",
        "/Program Files (x86)/Microsoft/EdgeWebView/",
        "/Program Files (x86)/Microsoft/Edge/",
        "/Program Files/WindowsApps/Microsoft.GamingServices",
        "/Program Files/WindowsApps/Microsoft.GamingApp",
        "/Program Files/WindowsApps/Microsoft.Xbox",
        "/Windows/System32/wbem/", "/Windows/System32/rpcrt4.dll",
        "/Windows/System32/crypt32.dll", "/Windows/System32/cryptsvc.dll",
        "/Windows/System32/wevtsvc.dll", "/Windows/System32/wevtutil.exe",
        "/Windows/System32/EventLog",
    ],
    "恢复与诊断 (WinRE/VSS/WER)": [
        "/Windows/System32/Recovery/", "/Windows/System32/vssapi.dll",
        "/Windows/System32/vssadmin.exe", "/Windows/System32/swprv.dll",
        "/Windows/System32/WerFault.exe", "/Windows/System32/wer.dll",
        "/Windows/System32/WER/", "/Windows/System32/werui.dll",
    ],
}


def list_wim(wim):
    out = subprocess.run(
        ["wimlib-imagex", "dir", wim, "1"],
        capture_output=True, text=True
    ).stdout
    return [l for l in out.split("\n") if l.startswith("/")]


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 1
    src_wim, slim_wim = sys.argv[1], sys.argv[2]

    print(f"源镜像 : {src_wim}")
    src = set(list_wim(src_wim))
    print(f"          条目 {len(src):,}")
    print(f"精简镜像: {slim_wim}")
    slim = set(list_wim(slim_wim))
    print(f"          条目 {len(slim):,}")

    removed = sorted(src - slim)
    added = sorted(slim - src)

    print()
    print("=" * 72)
    print(f"删除项合计: {len(removed):,} 条路径" + (f"   新增: {len(added):,}" if added else ""))
    print("=" * 72)

    # --- 按顶层 + 二级目录归组 ---
    groups = Counter()
    for p in removed:
        parts = p.strip("/").split("/")
        key = "/".join(parts[:2]) if len(parts) > 1 else parts[0]
        groups[key] += 1

    print(f"\n{'分类':<52}{'文件数':>10}")
    print("-" * 72)
    for k, v in groups.most_common():
        print(f"{k:<52}{v:>10,}")

    # --- 关键组件核对 ---
    print()
    print("=" * 72)
    print("关键组件核对（是否被删除）")
    print("=" * 72)
    touched_any = False
    for title, probes in CRITICAL.items():
        hits = []
        for probe in probes:
            hits.extend(p for p in removed if p.startswith(probe) or probe in p)
        hits = sorted(set(hits))
        status = "❌ 被删" if hits else "✅ 未触碰"
        if hits:
            touched_any = True
        print(f"\n{status}  {title}")
        if hits:
            for h in hits[:12]:
                print(f"       - {h}")
            if len(hits) > 12:
                print(f"       ... 其余 {len(hits)-12} 条")
    print()
    print("=" * 72)
    print("总体判定:", "❌ 触碰了关键组件" if touched_any else "✅ 未触碰任何关键组件")

    # --- 明细 ---
    if removed:
        print()
        print("删除明细（目录级，前 60 条）")
        print("-" * 72)
        # 只显示被整体删除的顶层目录，避免刷屏
        dirs = sorted({p for p in removed if not any(q.startswith(p + "/") for q in removed)})
        for d in dirs[:60]:
            print("   -", d)
        if len(dirs) > 60:
            print(f"   ... 其余 {len(dirs)-60} 条")

    return 0


if __name__ == "__main__":
    sys.exit(main())
