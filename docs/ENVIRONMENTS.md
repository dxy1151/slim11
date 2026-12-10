> 中文：[ENVIRONMENTS.zh-CN.md](ENVIRONMENTS.zh-CN.md) | English: this file

# What runs where (host / target / examples)

The toolkit is not a single-platform program: it **builds on Linux** and **installs
on Windows**. This page states the requirements of each side and explains which
paths, device names and ports in the documentation are examples that you must
replace.

## 1. Build host (where the scripts run)

| Requirement | Detail |
|---|---|
| OS | Linux, x86_64. Tested on **Ubuntu 24.04 / 26.04**; any Debian-derived distro with `apt-get download` and `dpkg-deb` works. |
| Privileges | **None needed.** `bootstrap.sh` downloads `.deb` files and unpacks them into `./tools`, so nothing is installed system-wide. Root is only needed if you choose the "system packages" path in [TOOLS.md](TOOLS.md). |
| Packages used at build time | `apt-get`, `dpkg-deb`, `bash`, `python3` (hivex bindings fetched into `./tools`). |
| Disk | ~250 MB per source ISO, ~1.5 GB per unpacked tree, ~7–8 GB per output image. Budget **≥100 GB** if you keep several variants (the project does keep every tree and every original ISO). |
| RAM | 8 GB works for building; **6 GB per VM** if you use the QEMU install/validation path — do not run two 6 GB VMs on a 16 GB machine. |
| GPU / display | Not needed. QEMU runs headless; the install guide uses VNC (`-display vnc=127.0.0.1:<n>`), any viewer works. |

## 2. Target machine (where the image is installed)

| Requirement | Detail |
|---|---|
| Firmware | **UEFI**. The install path uses `diskpart`, `DISM /Apply-Image` and `bcdboot /f UEFI`; legacy BIOS boot is not part of the workflow. |
| TPM | Windows 11 requires TPM 2.0 + Secure Boot capable firmware. This toolkit does **not** strip those checks — see [REDLINES.md](REDLINES.md). |
| Disk | One NTFS partition large enough for Windows (40 GB minimum, 100 GB+ realistic), plus an EFI system partition that is already there or that you create. |
| Installer environment | Windows Setup / WinPE from **any** Windows 11 ISO — either booted from the ISO in a VM with the real disk attached ([INSTALL.md](INSTALL.md), Method 1) or from FAT32 USB media (Method 2). |
| Recovery | A **second computer** and a **second USB stick with a known-good installer**. First logon can loop (see INSTALL.md) and recovery needs the second machine. |

## 3. Which examples you must replace

Documentation uses one machine's values for readability. Replace all of these:

| In the docs | Meaning | How to get yours |
|---|---|---|
| `/dev/nvme0n1`, `/dev/nvme0n1p3` | an NVMe disk / its third partition | `lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT` |
| `AEACD79AACD75C01` | a volume label | `lsblk -no LABEL` |
| `F6A2-0CBD` | a FAT32 ESP UUID | `lsblk -no UUID` |
| `5972`, `5974` | QEMU VNC **display numbers** | real port = `5900 + n`; pick any free one |
| `M:`, `S:`, `C:` | drive letters **inside WinPE** | `diskpart` → `list volume` |
| `./out`, `./out/base-tree` | output directories | any writable path |
| `win11.iso` | your own legally obtained ISO | `sha256sum` it and compare with `SHA256SUMS-built.txt` provenance section |
| `enpro`, `CN-HOME`, `EN-PRO` | example build labels | any label you like; it becomes the ISO volume id |

### Device names are not stable

Linux may enumerate the same two NVMe drives as `nvme0n1`/`nvme1n1` on one boot and
swapped on the next. **Never** write to `/dev/nvmeXn1` because that is what it was
last time. Resolve the target first:

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTUUID,MOUNTPOINT
# then use the partition whose LABEL/PARTUUID you intend to overwrite
```

The same applies inside WinPE: `select disk 0` is only safe after `list disk` shows
the expected size. One wrong `select disk` destroys a disk.

## 4. Windows-side steps

Some commands must run **on Windows or in WinPE**, not on the Linux host:

* `diskpart`, `dism`, `bcdboot`, `bcdedit`, `chkdsk` — disk and boot work;
* `windows/*.ps1` — DISM servicing of an image, authoritative for Appx provisioning;
* the offline registry patch ([INSTALL.md](INSTALL.md#when-first-logon-loops)) — can be
  done from Linux with hivex, or from the stuck machine with `reg add`.

Linux-side equivalents exist for the image work (`bin/wim.sh` wraps `wimlib-imagex`),
but **Appx servicing and boot repair are Windows-side by nature**.

## 5. Deliberately machine-specific files

`AGENTS.md` mentions the author's build directories (`/mnt/data4t/...`, later moved to
a `win11pro_en` partition) because that file is about this project's own workflow.
They are examples, not requirements: nothing in the scripts depends on those paths —
every script takes an explicit input/output argument. If you fork the project, update
AGENTS.md to your own layout.
