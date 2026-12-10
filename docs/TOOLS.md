> 中文：[TOOLS.zh-CN.md](TOOLS.zh-CN.md) | English: this file

# Tool inventory

Everything is fetched **without root** by `bootstrap.sh` into `./tools` using
`apt-get download` + `dpkg-deb -x`. Delete `./tools` to uninstall. Each tool
keeps its own license; this repo does not re-license them.

## Core image work

| Tool | Debian package | License | Used for |
|---|---|---|---|
| `wimlib-imagex` | `wimtools` | GPL-3.0+ (library portion may be used as LGPL-3.0+) | mount, apply, capture, split, info, export |
| `genisoimage` | `genisoimage` | GPL-2.0 | build bootable ISO **with UDF** (only tool that can, on Debian) |
| `xorriso` | `xorriso` | GPL-3.0 | inspect ISOs, extract trees, verify |
| `isoinfo` | `genisoimage` | GPL-2.0 | volume id / El Torito / Joliet checks |
| `7z` | `p7zip-full`, `7zip` | LGPL-2.1 / unRAR restriction | extract ISOs (UDF, >4 GiB), build payload zips |
| `mcopy` / `mdir` | `mtools` | GPL-3.0 | seed FAT images (USB payload) without root |
| `hivexsh` / `hivexml` | `libhivex-bin` | LGPL-2.1 | read/edit BCD and registry hives |
| `python3-hivex` | `python3-hivex` | LGPL-2.1 | same, scripted |

## VM test bed

| Tool | Debian package | License | Used for |
|---|---|---|---|
| `qemu-system-x86_64` | `qemu-system-x86` | GPL-2.0 | run the installer, validate the ISO |
| `qemu-img` | `qemu-utils` | GPL-2.0 | create/convert disks |
| OVMF | `ovmf-generic` | BSD-2-Clause (EDK II) | UEFI + Secure Boot firmware |
| `swtpm` | `swtpm`, `swtpm-libs`, `libtpms0` | BSD-3-Clause | TPM 2.0 emulation (Win11 requirement) |
| `seabios` / `vgabios` | `seabios`, `vgabios` | LGPL-3.0 | QEMU ROMs unpacked by dpkg-deb |

## Verification / automation

| Tool | Debian package | License | Used for |
|---|---|---|---|
| `tesseract` | `tesseract-ocr`, `-eng`, `-chi-sim` | Apache-2.0 | read text off VM screenshots (no GUI needed) |
| Python 3 + Pillow | `python3`, `python3-pil` | PSF / HPND | QMP driving, PPM->PNG |
| `makensis` | `nsis`, `nsis-common` | zlib/libpng | build Windows installers from Linux |

## Windows-side (no install needed)

| Tool | Source | Used for |
|---|---|---|
| `DISM` cmdlets (`Mount-WindowsImage`, `Get-AppxProvisionedPackage`, `Remove-AppxProvisionedPackage`, `Export-WindowsImage`) | built into Windows | image inspection and modification on Windows |
| `bcdboot`, `bcdedit`, `chkdsk`, `diskpart` | built into Windows / WinRE | boot repair |

## Alternative if you *do* have root

On a normal Debian/Ubuntu box with sudo you can skip the whole unpack dance:

```bash
sudo apt install wimtools genisoimage xorriso p7zip-full mtools libhivex-bin \
                 qemu-system-x86 qemu-utils ovmf swtpm swtpm-tools \
                 tesseract-ocr nsis
```

Then `./bootstrap.sh check` still works for a version report (it looks in both
`./tools` and `$PATH`).

## License copies / third-party notices

Every package is fetched as a `.deb` and unpacked with `dpkg-deb -x`, so its
`/usr/share/doc/<package>/copyright` file lands in `./tools/usr/share/doc/`
automatically — the license texts are already there.

`bootstrap.sh` additionally flattens them into **`./tools/LICENSES/`**:

```
tools/LICENSES/
├── README.txt              package -> license table + GPL source offer
├── wimtools.copyright
├── genisoimage.copyright
├── xorriso.copyright
├── mtools.copyright
├── libhivex-bin.copyright
├── python3-hivex.copyright
├── p7zip-full.copyright
└── ...
```

What this means in practice:

* **Using the toolchain locally** — nothing to do. You are running unmodified
  Ubuntu binaries; the distro already ships the notices.
* **Copying `./tools` to another machine** — copy `./tools/LICENSES/` with it.
* **Publishing a bundle that contains `./tools`** — keep `./tools/LICENSES/`
  in the bundle. GPL-2.0/3.0 packages (genisoimage, xorriso, mtools, QEMU,
  chntpw) additionally require a source offer: point readers at the matching
  Ubuntu archive or `apt-get source <package>`; the README.txt in that folder
  records the wording and the packages involved.
* **This repository** — ships no binaries, so it carries no third-party license
  text beyond the tool table above. Its own code is GPLv3 (`LICENSE`).

## Deliberately avoided

| Tool | Why not |
|---|---|
| `oscdimg` (Windows ADK) | Windows-only, hundreds of MB, and genisoimage covers our needs |
| `ms-sys` | writes boot sectors; not needed when El Torito images come from the ISO itself |
| `NTLite` / `MSMG Toolkit` | closed source / redistribution unclear - this repo stays on open tooling |
| `xorriso -udf` | Debian build has no UDF support (see PITFALLS.md) |
