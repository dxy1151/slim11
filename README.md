# slim11

> [!WARNING]
> **These scripts are not Windows, and they are not tested the way Windows is tested.**
>
> * **No full validation.** The images produced here have not been through anything
>   resembling Microsoft's release testing: no full regression suites, no hardware
>   matrix (laptops, 2-in-1s, docking stations, vendor drivers, RAID, fingerprint
>   readers, TPM variants), no soak or stress testing. Treat every output as a
>   home-made build.
> * **Derivative work, no affiliation.** Anything you produce with these scripts is
>   a derivative of Microsoft's installation media. It is not produced, endorsed,
>   supported by, or connected to Microsoft in any way. Windows remains Microsoft's
>   property; this repository distributes no Windows code.
> * **Two computers: one to install, one to repair.** First logon can fail even when
>   the install itself succeeded: Windows 11 OOBE insists on an online update check
>   that loops forever on some machines ("The computer restarted unexpectedly" /
>   "Why did my PC restart?"). With a second computer you can mount the target disk
>   and fix it offline by editing the registry and disabling the OOBE launchers —
>   see [`docs/INSTALL.md`](docs/INSTALL.md#when-first-logon-loops).
> * **A second USB stick with a known-good Windows installer.** If the machine will
>   not boot at all, that stick is the way back. Do not start without a recovery path.
> * **Unplug disks you do not need, and back up important data first.** One wrong
>   `select disk` in `diskpart`, one wrong `DISM /ApplyDir`, or one wrong boot entry
>   can destroy a disk. Disconnect unrelated drives and take a backup before you
>   start.
> * **You must know your BIOS / boot menu.** If you do not know how to enter the
>   firmware setup and change the boot order, stop and ask a qualified person.
>   Getting this wrong can leave the machine unbootable.
> * **Report crashes and errors.** If a system built with these scripts crashes,
>   blue-screens, fails to boot, or a component misbehaves, open an issue with the
>   script version, source ISO checksum, output image checksum and the exact step.


**Rootless toolchain + scripts to slim Windows 11 images and verify the result.**
Everything runs on Linux: no sudo, no Windows ADK, no closed-source tooling.

```bash
git clone git@github.com:dxy1151/slim11.git
cd slim11 && ./bootstrap.sh core vm ocr
```


```
win11.iso ──► iso-extract ──► wim edit (delete payload) ──► optimize (LZX:100)
                                                                    │
     install / USB / VM  ◄── iso-make (BIOS+UEFI, UDF) ◄────────────┘
```

---

## Recommended install methods

Full step-by-step detail is in [`docs/INSTALL.md`](docs/INSTALL.md). In short:

1. **VM with the real disk attached (recommended for a fresh machine).** Boot a
   Windows 11 ISO in QEMU/WinPE, pass the target disk through as a raw block device
   (`-drive file=/dev/nvme0n1,format=raw` — that is an example: substitute your own
   disk and confirm it by label/UUID, device names can swap between boots), then
   `diskpart` → `DISM /Apply-Image` → `bcdboot`. You get the native WinPE tools (`diskpart`, `dism`, `bcdboot`) without
   touching a USB stick, and the whole thing is testable before you commit.
2. **USB media (FAT32, split WIM).** Build a folder tree whose `sources/` holds
   `install.swm` + `install2.swm` (each under 4 GiB so FAT32 accepts them) and copy
   it to a stick. Windows Setup reads split WIMs natively.
3. **Plain ISO.** Only if you rebuild it yourself and verify the result boots; the
   ISO path is the one that gave us the most trouble — see
   [`docs/PITFALLS.md`](docs/PITFALLS.md).

Whatever you pick: **first logon may need the offline registry fix**
([`docs/INSTALL.md`](docs/INSTALL.md#when-first-logon-loops)), so have a second
computer ready.

---

## Reference builds: checksums only (no images distributed)

> **End-to-end verified.** The EN-Pro slim image (`install.swm` + `install2.swm`) was
> deployed with `DISM` onto a real NVMe partition, boot files written with `bcdboot`,
> and the machine reached a working desktop after the offline OOBE fix. Exact
> commands: [`docs/INSTALL.md`](docs/INSTALL.md).

This repository ships **the toolchain and the checksums**, not Windows images.
Microsoft's licence does not allow redistributing modified installation media, so
there is no download link here -- you build from your own legally obtained ISO and
compare the result against the hashes below. Reproducible inputs, reproducible
output (see `docs/PITFALLS.md` for the two settings that make it deterministic).

| Variant | Edition | Built size | vs source | SHA256 |
|---|---|---|---|---|
| `CN-HOME-TEGONG.iso` | 中文家庭特供 | 8,350,480,384 | -264,953,856 (-3.08%) | `753de680084f41b124525dc5a20a8d0ea54138e0a247944bb57dde40586e4b57` |
| `CN-PRO-TEGONG.iso` | 中文专业特供 | 8,645,355,520 | -179,822,592 (-2.04%) | `adeff2b011ba470200b5b7eedea0403176759e63a2154afaa93707b17c03d68b` |
| `EN-HOME.iso` | Windows 11 Home (en-US) | 8,177,451,008 | -869,879,808 (-9.61%) | `929781f858c242547a6cf4d73294ea9bf7ddc619f7bd37899a863e11cbb847fc` |
| `EN-PRO.iso` | Windows 11 Pro (en-US) | 8,329,564,160 | -717,766,656 (-7.93%) | `8daaebac0d15dda274aa195eed8c69725f6d33e34b3c600494cb035288a2269d` |

Compare your own build:

```bash
./test/build-slim-iso.sh your-win11.iso --outdir ./out --label CN-HOME-TEGONG
sha256sum -c SHA256SUMS-built.txt      # only the 4 built variants
```

Exact reproduction also depends on the `wimlib-imagex` and `genisoimage` versions
used (recorded in `bootstrap.sh`); a different LZX version changes the hash even
with identical content. Treat these as "this is the build I verified", not as a
signed release.

### Source images (provenance, NOT distributed)

| Source | Size | SHA256 |
|---|---|---|
| Windows11_ChinaOnly_professional_x64_zh-cn_26300_9457 | 8,825,178,112 | `95fe575e6e8069bd6a151f0aac784589c0d752794d20f51c4138f5796428934e` |
| Windows11_ChinaOnly_x64_zh-cn_26300_9457 (Home) | 8,615,434,240 | `2cae58b58bba4fbfabae98407dde812fe2059b90fce51eba2d43b92e82f1d822` |
| Windows11_Client_x64_en-us_26300_9457 (multi-edition) | 9,047,330,816 | `bd4307df32bc8af33b39ccecb1174aeb345386630f89a2b86c7a4e36b55ea650` |

### What is different in the slim builds

| Variant | Payload directories removed | WIM shrink |
|---|---|---|
| CN-HOME | 94 (Bing ×3, Copilot, GetHelp, Solitaire, StickyNotes, Todos, DevHome, Alarms, SoundRecorder, YourPhone, CrossDevice, FeedbackHub, ZuneMusic, QuickAssist, WebExperience, MSTeams, OfficeHub, Clipchamp, wallpapers) | 7.2 → 6.9 GiB (−265 MiB) |
| CN-PRO | 14 (Clipchamp ×5, OfficeHub ×6, MSTeams, wallpapers) | 7.88 → 7.68 GB (−184 MiB) |
| EN-HOME / EN-PRO | 12 each; the other 10 editions' payload is dropped by exporting a single index | −164 ~ −184 MiB |

Kept on purpose: **WinSxS, Defender, Edge/WebView2, DriverStore, .NET/VC++/DirectX,
Xbox + GamingServices, Secure Boot / TPM / VBS / HVCI**. See `docs/REDLINES.md`.

### Why `update` alone does not shrink an image

`wimlib-imagex update` rewrites the WIM with its own LZX compressor. Deleting
233 MB of payload that way made the image **13.8 MB larger**. The step that
actually reclaims space is a recompression pass:

```bash
wimlib-imagex optimize install.wim --compress=LZX:100 --threads=$(nproc)
```

Measured on CN-PRO: 7,875,865,591 → 7,683,216,714 (−183.7 MiB). Only after that
does the ISO shrink. If you skip it you will ship a *bigger* "slim" image.

---

## Build it yourself

```bash
./bootstrap.sh all          # rootless: wimlib, genisoimage, 7z, QEMU, OVMF, swtpm, tesseract
source ./env.sh
./bootstrap.sh check

# 1. unpack a source ISO once
./bin/iso-extract.sh win11.iso ./out/base-tree

# 2. slim it (delete payload -> optimize -> rebuild ISO -> xxHash)
./test/build-slim-iso.sh win11.iso --outdir ./out --label MY-SLIM --tree ./out/base-tree

# 3. multi-edition source: split an edition out first
./test/build-variant.sh win11-en.iso ./out --edition EN-HOME=1 --edition EN-PRO=6

# 4. cross-check all hashes
./test/hash-all.sh ./out
```

| Script | Purpose |
|---|---|
| `bootstrap.sh` | fetch the toolchain without root (`core/vm/ocr/installer/check`) |
| `bin/iso-extract.sh` | unpack a UDF ISO (working 7-Zip probe, xorriso fallback) |
| `bin/wim.sh` | `mount / umount / info / apply / capture / split` |
| `bin/iso-make.sh` | build a BIOS+UEFI bootable ISO with `genisoimage -udf` |
| `bin/iso-verify.sh` | volume id, El Torito, Joliet/UDF, key payload files |
| `bin/vm-run.sh` | QEMU + OVMF (Secure Boot) + swtpm (TPM 2.0) test VM |
| `test/build-slim-iso.sh` | single-image slim pipeline + xxHash report |
| `test/build-variant.sh` | multi-edition ISO → per-edition slim ISOs |
| `test/hash-all.sh` | xxHash inventory + duplicate check |
| `vm/qmp.py` | screenshot + OCR + type into the guest over QMP |
| `windows/*.ps1` | Windows-side inspect / slim (DISM path, authoritative for servicing) |

## Docs

> 中文文档：[README.zh-CN.md](README.zh-CN.md)、[AGENTS.zh-CN.md](AGENTS.zh-CN.md)、[docs/INSTALL.zh-CN.md](docs/INSTALL.zh-CN.md)、[docs/ENVIRONMENTS.zh-CN.md](docs/ENVIRONMENTS.zh-CN.md)、[docs/COMPONENTS.zh-CN.md](docs/COMPONENTS.zh-CN.md)、[docs/PITFALLS.zh-CN.md](docs/PITFALLS.zh-CN.md)、[docs/REDLINES.zh-CN.md](docs/REDLINES.zh-CN.md)、[docs/TOOLS.zh-CN.md](docs/TOOLS.zh-CN.md) —— 每份文档都有中文版。


* [`docs/ENVIRONMENTS.md`](docs/ENVIRONMENTS.md) — host/target requirements and which example values to replace
* [`docs/COMPONENTS.md`](docs/COMPONENTS.md) — what is worth removing, real numbers
* [`docs/REDLINES.md`](docs/REDLINES.md) — never-touch list (Secure Boot, VBS/HVCI, Defender, WinSxS)
* [`docs/PITFALLS.md`](docs/PITFALLS.md) — every failure mode hit while building this, and the fix
* [`docs/TOOLS.md`](docs/TOOLS.md) — tool inventory, licenses, alternatives
* [`test/RESULTS.md`](test/RESULTS.md) — the measured release table

## Honest expectations

Safe removal is worth **2–10%** of ISO size:

* single-edition Chinese ISOs: ~2–3% (they ship few Appx packages)
* multi-edition English ISO split into one edition: ~8–10% (the other editions' payload is the win)
* recompression adds another ~2%

Anyone promising 3 GB has deleted WinSxS or shell components, which
`REDLINES.md` forbids.

## License

**GNU GPL v3.0** — see [`LICENSE`](LICENSE):

* **Copyleft** — derivative works must also be GPLv3 and must ship source.
* **Commercial use allowed** (unlike the earlier CC BY-NC draft).
* **No warranty** — the scripts come as-is; you keep your own recovery media.

Third-party tools keep their own licenses ([`docs/TOOLS.md`](docs/TOOLS.md)).
No Windows code is licensed or distributed here.

Chinese README: [`README.zh-CN.md`](README.zh-CN.md).

---

## Sponsorship

If this toolchain saved you time, you can buy the author a coffee. Anything helps
keep the test hardware and blank USB sticks coming.

| Alipay | WeChat Pay |
|---|---|
| ![Alipay](docs/sponsor/alipay.jpg) | ![WeChat Pay](docs/sponsor/wechat.jpg) |

Sponsorship is a thank-you, not a licence: it does not buy support, priority, or any
rights beyond the [GPLv3](LICENSE), and it does not change the warning at the top of
this file — you still need a recovery path.
