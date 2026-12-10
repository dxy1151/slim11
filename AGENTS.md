> 中文：[AGENTS.zh-CN.md](AGENTS.zh-CN.md) | English: this file

# AGENTS.md — notes for AI agents working on this repository

Read this before changing anything. It records what this project is, the rules that
must not be broken, and the traps we already fell into.

## What this repository is

A **rootless Linux toolchain** that slims Windows 11 installation images, plus the
checksums of the reference builds. It distributes **no Windows images**: Microsoft's
licence forbids redistributing modified installation media, so only scripts, docs and
`SHA256SUMS-built.txt` are published.

Pipeline: source ISO → extract → edit `install.wim` (delete payloads, optionally patch
registry hives) → `wimlib-imagex optimize` → split into `install.swm` parts (<4 GiB) →
rebuild a bootable medium (or use the tree directly as USB media).

## Hard rules

1. **Never add telemetry/AI debloat.** The owner decided: payload + provisioning
   removal only. Do not add `--debloat-telemetry`-style features.
2. **Do not touch anti-cheat infrastructure.** Secure Boot, TPM, HVCI/VBS, kernel
   integrity, driver signing stay enabled and intact. Details: `docs/REDLINES.md`.
   (Edge is *not* an anti-cheat dependency — see below — but the UEFI/TPM parts are.)
3. **Do not distribute images.** Hashes only.
4. **Keep extracted trees and source ISOs.** The owner asked for every version's
   extracted tree and original ISO to be kept; do not delete artifacts to save space.
5. **Licence is GPLv3** (`LICENSE`). Every CLI script prints the GNU-style notice and
   answers `--show w` / `--show c`.
6. **Warnings stay at the top of the READMEs.** They describe the recovery
   requirements (second computer, second USB stick, unplug unrelated disks, back up).

## Layout

```
bootstrap.sh          rootless toolchain fetch (apt-get download + dpkg-deb -x)
bin/                  iso-extract, wim, iso-make, iso-verify, vm-run, patch-oobe-offline
lib/common.sh         logging, require_cmd, refuse_root, gpl_init
test/                 build-slim-iso.sh, debloat-image.sh, build-variant.sh, vm-pair.sh,
                      answerfile/, make-answer-iso.sh
windows/              01-inspect.ps1, 02-slim.ps1, 03-debloat-postinstall.ps1
docs/                 INSTALL.md, COMPONENTS.md, PITFALLS.md, REDLINES.md, TOOLS.md
vm/qmp.py             QMP helper: screenshot, OCR, keyboard typing, key combos
```

Artifacts live outside the repo. On the author's machine they sit on a data
partition (originally `/mnt/data4t/`, later moved onto the `win11pro_en` NTFS
volume); on yours, any writable path works — the scripts take explicit arguments.
Typical layout: `iso-out/` builds, `winslim-artifacts/trees/<variant>/` extracted
trees, `mediadisk.img` FAT media, `build/<label>/` split WIM parts.

## Commands that matter

```bash
./bootstrap.sh core vm ocr            # toolchain into ./tools
./test/build-slim-iso.sh source.iso --outdir out --label NAME --tree tree/
./test/debloat-image.sh --tree tree/ [--keep-edge] [--keep-payloads]
./test/make-answer-iso.sh --out agent.iso --name WS --label L --extra metrics.ps1
sudo ./bin/patch-oobe-offline.sh /dev/nvme0n1p3      # first-logon loop fix
```

`--no-hash` skips checksums during iteration; compute them at release time.

## Traps already paid for (see docs/PITFALLS.md for detail)

* **`genisoimage -udf` writes an incomplete UDF volume** — `BEA01` present but no
  `NSR0x`. Readers that fall back to ISO9660 (xorriso) see every file, so checksums
  pass while Windows Setup can hang on the medium. Verify with `dd` at sectors
  32768/34816, or build without `-udf`.
* **`wimlib-imagex extract` aborts the whole extraction** if any listed path is
  missing (a pristine image has no `SOFTWARE.LOG1`). Use `--nullglob`, then check the
  hives exist, or a "debloat" silently edits nothing.
* **Offline hive edits are reverted by transaction logs.** Delete `*.LOG1/*.LOG2`
  after committing, and verify `seq1==seq2` + the base-block checksum.
* **Payload-only deletion is not debloat.** Windows re-provisions packages listed in
  `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Applications`.
  Delete those entries too, then re-verify inside the image.
* **Never `WillWipeDisk` on DiskID 0** in an answer file. Use
  `InstallToAvailablePartition`; on multi-disk machines a blind wipe hits the wrong disk.
* **Win11 OOBE loops** ("Why did my PC restart?") when its update check fails
  (`msoobe.exe` → WU ZDP → `0x8000FFFF`). Fix offline with
  `bin/patch-oobe-offline.sh` (disables OOBE launchers, clears Setup state, enables
  Administrator).
* **The ISO path is the weakest link.** What actually worked end-to-end: QEMU with the
  real disk attached → WinPE `diskpart` + `DISM /Apply-Image` + `bcdboot` → offline
  OOBE patch. Prefer that (docs/INSTALL.md, Method 1).
* **Disk device names swap between reboots** (`nvme0n1` ↔ `nvme1n1`). Always resolve
  by label/UUID/UUID-of-partition before writing to a block device.
* **`pgrep -f <pattern>` matches its own command line** — never `pkill` on a pattern
  that appears in the command you are running; verify PIDs with `ps` first.
* **`vm/qmp.py` typing needed a punctuation map**: QEMU qcodes have no `:`, so
  `type("D:\\x")` used to send `D;\x`. Fixed via the `COMPOSE` table; use
  `combo('shift','f10')` (a single `send-key` with hold-time) for chords.

## Style

* Shell scripts: `set -uo pipefail`, source `lib/common.sh`, call `gpl_init "$@"`,
  ASCII-only in PowerShell files, Chinese in Chinese docs.
* Prefer Python for anything with branching that `bash` on this machine gets wrong
  (bash 5.3.9 here has control-flow quirks with `case`/`||`).
* Commit messages: imperative subject, body explains the failure mode being fixed.
