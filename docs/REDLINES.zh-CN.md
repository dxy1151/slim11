> English: [REDLINES.md](REDLINES.md) | 中文：本文件

# 红线：本工具箱绝不能触碰的内容

这些不是风格偏好。触碰其中任何一条，产出的镜像轻则在真机上无法启动，或能启动但被内核反作弊判定封禁，或静默地关闭某一安全边界。

## 1. 启动完整性

| 路径 | 原因 |
|---|---|
| `Windows\Boot\**` | bootmgr / winload / BCD 模板。改动这些，机器将无法启动。 |
| `EFI\Microsoft\Boot\**`（位于 ESP 上） | 实际的 UEFI 加载器。只应由 `bcdboot` 重写，绝不可手工删除。 |
| `Windows\System32\winload.efi` | 启动加载器。 |
| `Windows\System32\CodeIntegrity\**` | 代码完整性策略 + 启动目录。 |
| 安全启动数据库（`EFI\Microsoft\Boot\SecureBootRecovery.efi`、`SBKeys`） | 安全启动继续工作所必需。 |

如果必须修复启动，请进入 WinRE 并按以下顺序执行：

```
chkdsk S: /f                                  :: if the ESP FAT is corrupt
diskpart -> select volume <ESP> -> assign letter=S
bcdboot C:\Windows /s S: /f UEFI
```

`bcdboot` 报 `BcdOpenStore failed ... [c000014a]` 而拒绝执行，几乎总意味着 ESP 文件系统已损坏（`del` 无法删除的 0 字节 `BCD` 是典型症状）。在重新运行 `bcdboot` **之前**先运行 `chkdsk S: /f`。

## 2. 内核反作弊 / 基于虚拟化的安全

> **反作弊并不依赖的东西：** 浏览器、应用商店（Store）、Xbox Appx 包，或 Edge。内核反作弊不会加载浏览器引擎。Edge 之所以留在此项目中是另一个原因 —— 它通过硬链接与 WebView2 运行时共享 `msedge.dll`，而许多应用（游戏启动器、商店页面、帮助页面）都宿主 WebView2。不处理这些链接就删除 Edge 会破坏 WebView2。这是风险/收益权衡决定，不是反作弊的要求。

带内核反作弊的游戏（Vanguard、EasyAntiCheat、BattlEye、ACE）依赖以下组件保持完整且处于*启用*状态：

| 组件 | 文件 / 功能 |
|---|---|
| VBS / HVCI | `hvix64.exe`, `hvax64.exe`, `securekernel.exe`, `ci.dll`, `Windows\System32\CodeIntegrity` |
| Hyper-V 虚拟机监控程序 | `hvix64.exe`, `hvloader.dll` |
| Credential Guard | `LsaIso.exe`, `Windows\System32\drivers\*CredentialGuard*` |
| Kernel DMA protection | `Windows\System32\drivers\*dma*`, IOMMU policy |
| Driver blocklist | `Windows\System32\CodeIntegrity\driver.stl`, `Windows\System32\CI\*` |
| Memory integrity registry | `HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard` |

**不要禁用、不要删除、不要"优化掉"。** 一个能正常启动的镜像，如果 HVCI/VBS 状态被篡改过，仍然可能让你被标记。

## 3. 安全 / 服务接口

| 有意保留 | 原因 |
|---|---|
| `Windows\WinSxS` + CBS | 组件存储。删除条目会破坏服务，且常常破坏 shell。如果确实需要空间，改用 `DISM /StartComponentCleanup`。 |
| Windows Defender（`Defender Advanced Threat Protection`、签名） | 移除它会触发安全中心健康检查失败以及某些反作弊探测。 |
| `Windows\System32\DriverStore` | 驱动程序仓库；删除条目可能导致设备无法枚举。 |
| Windows Update 更新栈（`Windows\servicing`、`wuauserv`） | 后续安装驱动/更新所需。 |
| TPM 相关服务 | Windows 11 要求 TPM 2.0。 |

## 4. Shell 依赖

移除以下任一项，都会在某些版本上使 Explorer/开始菜单无法使用：

```
StartMenuExperienceHost   ShellExperienceHost   Windows.Search
WindowsAppRuntime.*       VCLibs.*              UI.Xaml.*
DesktopAppInstaller (winget)
```

`windows/` 下的脚本带有一份 `NeverRemove` 列表：一旦允许列表的模式与它发生重叠，运行就会中止。扩展该列表时请保持它真实可靠。

## 5. 镜像级规则

* **切勿**在源卷处于脏状态或已休眠时捕获镜像。
* **切勿**在没有足够空间容纳一个完整新 WIM 的文件系统上就地编辑 `install.wim` —— wimlib 导出会写入一个新文件。
* 保留**原始 ISO 的 SHA256**。如果后续某一步产出的 WIM 比原始文件更大，说明出了问题；不要发布它。
* 对于 FAT32 U 盘，`install.wim` 必须拆分（`wimlib split`，各部分 < 4064 MiB），并且必须在复制**之后**对每个文件做哈希校验 —— 廉价 U 盘上的 FAT32 写入可能会静默留下填零空洞。
