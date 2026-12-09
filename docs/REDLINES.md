> 中文：[REDLINES.zh-CN.md](REDLINES.zh-CN.md) | English: this file

# Red lines: what this toolkit must never touch

These are not style preferences. Breaking any of them produces an image that
either cannot boot on a real machine, or boots but gets you banned by kernel
anti-cheat, or silently disables a security boundary.

## 1. Boot integrity

| Path | Why |
|---|---|
| `Windows\Boot\**` | bootmgr / winload / BCD templates. Touch these and the machine stops booting. |
| `EFI\Microsoft\Boot\**` (on the ESP) | The actual UEFI loader. Only ever rewritten by `bcdboot`, never by hand-deletion. |
| `Windows\System32\winload.efi` | Boot loader. |
| `Windows\System32\CodeIntegrity\**` | Code integrity policy + boot catalog. |
| Secure Boot databases (`EFI\Microsoft\Boot\SecureBootRecovery.efi`, `SBKeys`) | Required for Secure Boot to keep working. |

If you must repair boot, boot WinRE and run, in this order:

```
chkdsk S: /f                                  :: if the ESP FAT is corrupt
diskpart -> select volume <ESP> -> assign letter=S
bcdboot C:\Windows /s S: /f UEFI
```

`bcdboot` refusing with `BcdOpenStore failed ... [c000014a]` almost always means
the ESP filesystem is damaged (a 0-byte `BCD` that `del` cannot remove is the
classic symptom). Run `chkdsk S: /f` **before** re-running `bcdboot`.

## 2. Kernel anti-cheat / virtualization-based security

> **What anti-cheat does NOT depend on:** browsers, the Store, Xbox Appx
> packages, or Edge. Kernel anti-cheat does not load a browser engine. Edge is kept
> in this project for a different reason -- it shares `msedge.dll` with the WebView2
> runtime through hard links, and many apps (game launchers, Store pages, help
> pages) host WebView2. Deleting Edge without handling those links breaks WebView2.
> That is a risk/benefit call, not an anti-cheat requirement.

Games with kernel anti-cheat (Vanguard, EasyAntiCheat, BattlEye, ACE) depend on
these being intact and *enabled*:

| Component | Files / features |
|---|---|
| VBS / HVCI | `hvix64.exe`, `hvax64.exe`, `securekernel.exe`, `ci.dll`, `Windows\System32\CodeIntegrity` |
| Hyper-V hypervisor | `hvix64.exe`, `hvloader.dll` |
| Credential Guard | `LsaIso.exe`, `Windows\System32\drivers\*CredentialGuard*` |
| Kernel DMA protection | `Windows\System32\drivers\*dma*`, IOMMU policy |
| Driver blocklist | `Windows\System32\CodeIntegrity\driver.stl`, `Windows\System32\CI\*` |
| Memory integrity registry | `HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard` |

**Do not disable, do not delete, do not "optimize away".** An image that boots
fine can still get you flagged if HVCI/VBS state was tampered with.

## 3. Security / servicing surfaces

| Kept on purpose | Reason |
|---|---|
| `Windows\WinSxS` + CBS | Component store. Deleting entries breaks servicing and often the shell. Use `DISM /StartComponentCleanup` instead if you really need space. |
| Windows Defender (`Defender Advanced Threat Protection`, signatures) | Removing it trips security-center health checks and some anti-cheat probes. |
| `Windows\System32\DriverStore` | Driver repository; removing entries can make devices fail to enumerate. |
| Windows Update stack (`Windows\servicing`, `wuauserv`) | Needed for drivers/updates later. |
| TPM-related service | Windows 11 requires TPM 2.0. |

## 4. Shell dependencies

Removing any of these makes Explorer/Start unusable on some builds:

```
StartMenuExperienceHost   ShellExperienceHost   Windows.Search
WindowsAppRuntime.*       VCLibs.*              UI.Xaml.*
DesktopAppInstaller (winget)
```

The scripts in `windows/` carry a `NeverRemove` list that aborts the run if an
allow-list pattern ever overlaps it. Keep that list honest when you extend it.

## 5. Image-level rules

* **Never** capture an image while the source volume is dirty or hibernated.
* **Never** edit `install.wim` in place on a filesystem without free space for a
  full new WIM — wimlib export writes a new file.
* Keep the **original ISO SHA256**. If a later step produces a WIM that is larger
  than the original, something went wrong; do not ship it.
* For a FAT32 USB stick, `install.wim` must be split (`wimlib split`, parts
  < 4064 MiB) and every file must be hash-verified **after** the copy — FAT32
  writes on cheap sticks can silently leave zero-filled holes.
