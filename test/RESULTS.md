# Build results — 4 variants (2026-12-08)

> **No image is distributed.** This table records the SHA256 of builds produced
> locally by the scripts in this repo; Microsoft's licence forbids redistributing
> modified installation media. Reproduce with your own source ISO and compare.

Sources are the untouched Microsoft ISOs. Builds are produced by
`test/build-slim-iso.sh` (payload delete → `wimlib-imagex optimize --compress=LZX:100`
→ `genisoimage -udf` rebuild). The English ISO is a multi-edition image, so the
Home and Pro variants were split out with `wimlib-imagex export <index>` first.

## Sources

| # | edition | ISO | size | SHA256 | xxh64 |
|---|---|---|---|---|---|
| 1 | 中文专业特供 (ChinaOnly Pro) | Windows11_ChinaOnly_professional_x64_zh-cn_26300_9457 | 8,825,178,112 | `95fe575e6e8069bd6a151f0aac784589c0d752794d20f51c4138f5796428934e` | `522850a0` |
| 2 | 中文家庭特供 (ChinaOnly Home) | Windows11_ChinaOnly_x64_zh-cn_26300_9457 | 8,615,434,240 | `2cae58b58bba4fbfabae98407dde812fe2059b90fce51eba2d43b92e82f1d822` | — |
| 3 | English multi-edition (Home+Pro) | Windows11_Client_x64_en-us_26300_9457 | 9,047,330,816 | `bd4307df32bc8af33b39ccecb1174aeb345386630f89a2b86c7a4e36b55ea650` | `51d55a39` |
| 4 | Ubuntu 26.04.1 desktop | ubuntu-26.04.1-desktop-amd64 | 6,482,409,472 | `601e30fbf5d97759367c632e2c33630665039b7e2158fd068403da3ccf1bda1f` | — |

## Builds

| # | variant | source | ISO size | Δ vs source | SHA256 | xxh64 | xxh3-128 |
|---|---|---|---|---|---|---|---|
| 1 | CN-PRO-TEGONG | #1 | 8,645,349,376 | −179,828,736 (−2.04%) | `6085817a48997aae254290e9048cd7cdba7c1b1f3a626607fb08faaf8556b3d1` | `2e1ba1d2` | `ca920a9e486e3a04` |
| 2 | CN-HOME-TEGONG | #2 | 8,350,474,240 | −264,960,000 (−3.07%) | `458f9713306cd1906ebd6d5588e222d09543c1dd7749e914dd1bab73aea44663` | `02664f8e` | `bd2f8f655370b159` |
| 3 | EN-HOME | #3 (index 1) | 8,177,444,864 | −869,886,   −9.62% | `8bdf80caa1a150023cceb48b85e11c28f5a9034788db0694d3284056ee4c3626` | `db7aa02b` | `9da0b8bb249447ed` |
| 4 | EN-PRO | #3 (index 6) | 8,329,558,016 | −717,772,800 (−7.93%) | `c72bfa212ce2c03719300ad83b91581382fea45810831174f114276569260b67` | `5636a8bd` | `94372376c12f3dd6` |

Exact deltas: EN-HOME −869,886,   (9,047,330,816 − 8,177,444,864 = 869,885,952);
EN-PRO −717,772,800.

## Cross-check

All 4 build SHA256 values are distinct, and none equals any source SHA256 —
every build is a real, distinct artifact.

## What was removed

| variant | payload dirs deleted | WIM shrink from recompression |
|---|---|---|
| CN-PRO-TEGONG | 14 (Clipchamp ×5, OfficeHub ×6, MSTeams, Wallpaper, Screen) | 7,875,865,591 → 7,683,216,714 (−183.7 MiB) |
| CN-HOME-TEGONG | 94 (Bing ×3, Copilot, GetHelp, Solitaire, StickyNotes, Todo, DevHome, Alarms, SoundRecorder, YourPhone, CrossDevice, FeedbackHub, ZuneMusic, QuickAssist, WebExperience, MSTeams, OfficeHub, Clipchamp, wallpapers…) | 7.2 GiB → 6.9 GiB (−265 MiB) |
| EN-HOME / EN-PRO | 12 each | −164 ~ −184 MiB |

## Notes

* `wimlib-imagex update` alone does **not** shrink an image — it rewrites the WIM
  with its own LZX compressor and can even grow it (+13.8 MB observed). The
  `optimize --compress=LZX:100` pass is what actually reclaims space.
* The English ISO carries 11 editions; exporting a single index drops the other
  editions' payload, which is why the EN variants shrink ~9% instead of ~3%.
* Xbox / GamingServices packages are protected by `NEVER_REMOVE` and were **not**
  removed — kernel anti-cheat and Game Bar keep working.
