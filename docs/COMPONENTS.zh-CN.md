> English: [COMPONENTS.md](COMPONENTS.md) | 中文：本文件

# 组件：哪些值得删除，哪些是陷阱

以下数字来自一个 **Windows 11 Pro 中国专供版，build 26300.9457，zh-CN** 映像（单索引，LZX 压缩的 `install.wim` 为 7.86 GB，展开后约 25.6 GB，其中经硬链接去重后的真实数据为 15.9 GB）。

> 经验法则：**看导出后的 WIM 体积，而不是看目录大小。**
> Edge、WebView2 与 `System32\Microsoft-Edge-WebView` 通过硬链接共享 `msedge.dll`，
> 所以“Edge = 1.03 GB”大部分与你想要保留的 WebView2 运行时是重叠的。

## A. 安全、低风险

### A1. 预置的 Appx 包（可删除的候选）

按 `Get-AppxProvisionedPackage` 的显示名称匹配。删除预置包意味着新用户永远不会再得到它；`WindowsApps` 中已经预置的负载会在下一次服务处理时收缩，如果你连负载目录一起删掉则会立刻收缩。

| 包 | 标称大小 |
|---|---|
| MicrosoftOfficeHub | 147.5 MB |
| Clipchamp | 61.6 MB |
| SolitaireCollection | 74.6 MB |
| WindowsFeedbackHub | 78.1 MB |
| Xbox 套件（GamingApp / Overlay / IdentityProvider / TCUI / SpeechToText） | 153.2 MB |
| ZuneMusic (Media Player) | 35.8 MB |
| GetHelp / MSTeams / Bing 三件套 / YourPhone+CrossDevice / Todos+StickyNotes+PowerAutomate+DevHome+OutlookForWindows+QuickAssist / Alarms+SoundRecorder | ~49 MB |
| MicrosoftWindows.Client.WebExperience（小组件 + 推荐源） | 158.4 MB |
| **总计** | **~745 MB** |

**保留**：Store、StorePurchaseApp、DesktopAppInstaller (winget)、Paint、Notepad、
Calculator、Photos、Camera、ScreenSketch、Terminal、SecHealthUI、WindowsAppRuntime、
VCLibs、UI.Xaml，以及所有媒体编解码扩展（HEVC/AV1/VP9/HEIF/WebP/Raw/MPEG2）。

### A2. 壁纸

`Windows\Web\Wallpaper\*` 与 `Windows\Web\Screen\*`。能让展开后的映像减少约 100 MB，WIM 减少几 MB。纯粹是外观上的损失。

### A3. 安装残留

`Windows\Panther\*`、`Windows\System32\Sysprep\ActionFiles\*` —— 映像创建过程留下的日志和应答文件。体积小，零风险。

## B. 可选、收益很小

| 项目 | 说明 |
|---|---|
| `Windows\Web\4K\Wallpaper` | 4K 素材，约 50 MB |
| `Program Files\WindowsApps\*` 孤立目录 | 只在删除预置包之后再处理 |
| `Windows\Performance\WinSAT` | 基准测试素材，约 10 MB |
| `Windows\Help` | 旧版帮助，约 5 MB |
| 你从不使用的语言包 / 键盘布局 | 需要 `lpksetup`，可能破坏输入 |

## C. 陷阱（标称收益大，实际有风险）

| 项目 | 标称大小 | 为什么不删 |
|---|---|---|
| `Windows\WinSxS` | 11.04 GiB | 组件存储。删除条目会破坏服务处理，而且常常让 shell 也坏掉。想腾空间就用 `DISM /StartComponentCleanup /ResetBase`，并接受以后更新变慢。 |
| Edge 浏览器 | 1.03 GiB | 通过硬链接与 WebView2 共享 `msedge.dll`。**没有反作弊依赖 Edge**——保留它的理由是 WebView2：许多启动器、Store 页面和帮助页面都承载它。只有在为这些共享文件做好方案时才删除 Edge。 |
| `Windows\SystemApps` | 0.92 GiB | StartMenu / Shell / CBS 的宿主。删掉它们就是一条通往不可用桌面的单程路。 |
| `Windows\System32\DriverStore` | 0.46 GiB | 设备可能无法枚举。 |
| Defender 平台 + 特征库 | 0.38 GiB | 安全中心的健康检查以及某些反作弊探测会读取它。 |
| Xbox / GamingServices 服务 | ~150 MB | 即使不通过 Store，某些游戏也需要 GamingServices。 |

完整的不可触碰清单见 `REDLINES.md`。

## D. 测量你自己的映像

```powershell
# after mounting the WIM
.\windows\01-inspect.ps1 -ImagePath D:\mount
```

它会打印每个目录的大小、预置 Appx 列表和已启用的可选功能，并提醒你硬链接会让总和大于实际。

然后应用保守集合：

```powershell
.\windows\02-slim.ps1 -ImagePath D:\mount -Apply -OutWim D:\install-slim.wim
```

## E. 我们实际交付的内容（参考）

| 指标 | 原始 | 精简后 |
|---|---|---|
| `install.wim` | 7.86 GB | 7.55 GB (−300 MiB) |
| ISO | 8.82 GB | 8.51 GB |
| 展开后的映像 | 25.6 GB（去重后 15.9 GB） | 25.3 GB |

只应用了 A 级删除项。省下的约 300 MiB 与预期相符：每个被删除的 Appx 只有在映像重新导出后才会释放其负载，而 Edge/WebView2 是刻意保留原位的。
