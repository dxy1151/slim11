# winslim-toolkit

**Rootless toolchain + scripts to slim Windows 11 images and verify the result.**
Everything runs on Linux: no sudo, no Windows ADK, no closed-source tooling.

```
win11.iso ──► iso-extract ──► wim edit (delete payload) ──► optimize (LZX:100)
                                                                    │
     install / USB / VM  ◄── iso-make (BIOS+UEFI, UDF) ◄────────────┘
```

---

## Reference builds: checksums only (no images distributed)

This repository ships **the toolchain and the checksums**, not Windows images.
Microsoft's licence does not allow redistributing modified installation media, so
there is no download link here -- you build from your own legally obtained ISO and
compare the result against the hashes below. Reproducible inputs, reproducible
output (see `docs/PITFALLS.md` for the two settings that make it deterministic).

| Variant | Edition | Built size | vs source | SHA256 |
|---|---|---|---|---|
| `CN-HOME-TEGONG.iso` | 中文家庭特供 | 8,350,474,240 | −264,960,000 (−3.07%) | `458f9713306cd1906ebd6d5588e222d09543c1dd7749e914dd1bab73aea44663` |
| `CN-PRO-TEGONG.iso` | 中文专业特供 | 8,645,349,376 | −179,828,736 (−2.04%) | `6085817a48997aae254290e9048cd7cdba7c1b1f3a626607fb08faaf8556b3d1` |
| `EN-HOME.iso` | Windows 11 Home (en-US) | 8,177,444,864 | −869,885,952 (−9.62%) | `8bdf80caa1a150023cceb48b85e11c28f5a9034788db0694d3284056ee4c3626` |
| `EN-PRO.iso` | Windows 11 Pro (en-US) | 8,329,558,016 | −717,772,800 (−7.93%) | `c72bfa212ce2c03719300ad83b91581382fea45810831174f114276569260b67` |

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

MIT — see [`LICENSE`](LICENSE). Third-party tools keep their own licenses
([`docs/TOOLS.md`](docs/TOOLS.md)).

Chinese README: [`README.zh-CN.md`](README.zh-CN.md).
