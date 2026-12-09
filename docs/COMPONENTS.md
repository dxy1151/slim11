> 中文：[COMPONENTS.zh-CN.md](COMPONENTS.zh-CN.md) | English: this file

# Components: what is worth removing, and what is a trap

Numbers below are from a **Windows 11 Pro China-Only, build 26300.9457, zh-CN**
image (single index, LZX `install.wim` 7.86 GB, ~25.6 GB expanded for 15.9 GB of
real data after hard-link dedup).

> Rule of thumb: **judge by the exported WIM size, not by directory sizes.**
> Edge, WebView2 and `System32\Microsoft-Edge-WebView` share `msedge.dll` through
> hard links, so "Edge = 1.03 GB" mostly overlaps the WebView2 runtime you want
> to keep.

## A. Safe, low risk

### A1. Provisioned Appx packages (removal candidates)

Matched by display name from `Get-AppxProvisionedPackage`. Removing the
provisioned package means new users never get it; already-provisioned payloads
in `WindowsApps` shrink on the next servicing pass, or immediately if you also
drop the payload directory.

| Package | Nominal |
|---|---|
| MicrosoftOfficeHub | 147.5 MB |
| Clipchamp | 61.6 MB |
| SolitaireCollection | 74.6 MB |
| WindowsFeedbackHub | 78.1 MB |
| Xbox suite (GamingApp / Overlay / IdentityProvider / TCUI / SpeechToText) | 153.2 MB |
| ZuneMusic (Media Player) | 35.8 MB |
| GetHelp / MSTeams / Bing trio / YourPhone+CrossDevice / Todos+StickyNotes+PowerAutomate+DevHome+OutlookForWindows+QuickAssist / Alarms+SoundRecorder | ~49 MB |
| MicrosoftWindows.Client.WebExperience (widgets + recommendation feed) | 158.4 MB |
| **total** | **~745 MB** |

**Keep**: Store, StorePurchaseApp, DesktopAppInstaller (winget), Paint, Notepad,
Calculator, Photos, Camera, ScreenSketch, Terminal, SecHealthUI, WindowsAppRuntime,
VCLibs, UI.Xaml, and all media codec extensions (HEVC/AV1/VP9/HEIF/WebP/Raw/MPEG2).

### A2. Wallpapers

`Windows\Web\Wallpaper\*` and `Windows\Web\Screen\*`. Takes ~100 MB off the
expanded image and a few MB from the WIM. Purely cosmetic loss.

### A3. Setup leftovers

`Windows\Panther\*`, `Windows\System32\Sysprep\ActionFiles\*` — logs and answer
files from image creation. Small, zero risk.

## B. Optional, small gain

| Item | Note |
|---|---|
| `Windows\Web\4K\Wallpaper` | 4K assets, ~50 MB |
| `Program Files\WindowsApps\*` orphan dirs | only after removing the provisioned packages |
| `Windows\Performance\WinSAT` | benchmark assets, ~10 MB |
| `Windows\Help` | legacy help, ~5 MB |
| Language pack / keyboard layouts you never use | needs `lpksetup`, can break input |

## C. Traps (high nominal gain, real risk)

| Item | Nominal | Why not |
|---|---|---|
| `Windows\WinSxS` | 11.04 GiB | Component store. Deleting entries breaks servicing and often the shell. Use `DISM /StartComponentCleanup /ResetBase` if you want space, and accept slower future updates. |
| Edge browser | 1.03 GiB | Shares `msedge.dll` with WebView2 through hard links. **No anti-cheat depends on Edge** — the reason to keep it is WebView2: many launchers, Store pages and help pages host it. Remove Edge only with a plan for those shared files. |
| `Windows\SystemApps` | 0.92 GiB | StartMenu / Shell / CBS hosts. Removing these is a one-way trip to an unusable desktop. |
| `Windows\System32\DriverStore` | 0.46 GiB | Devices may fail to enumerate. |
| Defender platform + signatures | 0.38 GiB | Security Center health checks and some anti-cheat probes read this. |
| Xbox / GamingServices services | ~150 MB | Some games require GamingServices even outside the Store. |

See `REDLINES.md` for the full do-not-touch list.

## D. Measuring your own image

```powershell
# after mounting the WIM
.\windows\01-inspect.ps1 -ImagePath D:\mount
```

It prints per-directory sizes, the provisioned Appx list and enabled optional
features, and reminds you that hard links make the sum larger than reality.

Then apply the conservative set:

```powershell
.\windows\02-slim.ps1 -ImagePath D:\mount -Apply -OutWim D:\install-slim.wim
```

## E. What we actually shipped (reference)

| Metric | Original | Slimmed |
|---|---|---|
| `install.wim` | 7.86 GB | 7.55 GB (−300 MiB) |
| ISO | 8.82 GB | 8.51 GB |
| Expanded image | 25.6 GB (15.9 GB deduped) | 25.3 GB |

Only A-tier removals were applied. The ~300 MiB saved matches expectation: each
removed Appx only frees its payload once the image is re-exported, and Edge/
WebView2 remained in place on purpose.
