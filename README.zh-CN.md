# slim11

> [!WARNING]
> **这不是 Windows，也没有按 Windows 的标准做过测试。**
>
> * **没有完整测试。** 本仓库产出的镜像没有经过任何接近微软发布流程的验证：没有完整回归、
>   没有多硬件组合（笔记本、二合一、扩展坞、厂商驱动、RAID、指纹、各种 TPM 形态）、
>   没有长时间压力测试。请把每个产物都当成自制镜像。
> * **衍生关系，无直接关联。** 用这些脚本产出的任何东西都是微软安装介质的衍生作品，
>   与微软没有隶属、背书或支持关系。Windows 仍属微软财产，本仓库不分发任何 Windows 代码。
> * **请准备两台电脑：一台用来装，一台用来救。** 安装本身成功、首次登录仍可能失败：
>   Windows 11 的 OOBE 会强制联网检查更新，在某些机器上会无限循环
>   （“计算机意外地重新启动”/“为什么我的电脑重启了”）。有第二台电脑，你就可以挂载
>   目标磁盘、离线改注册表并禁用 OOBE 启动器来绕过它 —— 见
>   [`docs/INSTALL.md`](docs/INSTALL.md#when-first-logon-loops)。
> * **请准备第二个 U 盘，里面放一份已知可用的 Windows 安装介质。** 如果机器彻底无法启动，
>   那个 U 盘就是唯一的退路。没有恢复路径就不要开始。
> * **为避免误操作造成损失：先拔掉不需要的磁盘，并备份重要数据。** `diskpart` 里选错一次
>   `select disk`、`DISM /ApplyDir` 指错一次、启动项挑错一次，都可能毁掉一块盘。
>   开始前请断开无关硬盘并做好备份。
> * **你必须会用 BIOS / 启动列表。** 如果你不知道如何进入固件设置、如何调整启动顺序，
>   请停下来寻求专业人员帮助。弄错可能让机器彻底无法启动。
> * **崩溃与报错请提交 issue。** 用这些脚本装出来的系统如果崩蓝、无法启动、组件异常，
>   请附上脚本版本、源 ISO 校验值、产物校验值和出错步骤，提一个 issue。


**免 root 的 Windows 11 镜像精简工具栈** + 完整的验证流程。全程 Linux 侧操作，
不需要 sudo、不需要 Windows ADK、不用闭源工具。

```bash
git clone git@github.com:dxy1151/slim11.git
cd slim11 && ./bootstrap.sh core vm ocr
```


```
win11.iso ──► 解包 ──► 改 WIM（删载荷）──► 重压缩（LZX:100）
                                            │
     装机 / U 盘 / 虚拟机  ◄── 重建 ISO（BIOS+UEFI、UDF）◄┘
```

---

## 推荐的安装方式

完整步骤见 [`docs/INSTALL.md`](docs/INSTALL.md)。简要说：

1. **虚拟机挂载真实磁盘（新机器推荐）。** 用 QEMU 启动 Windows 11 ISO 进 WinPE，
   把目标磁盘以 raw 块设备方式挂进去（`-drive file=/dev/nvme0n1,format=raw` 只是示例：
   替换成你自己的磁盘，并用卷标/UUID 确认 —— 设备名会在重启后互换），
   然后 `diskpart` → `DISM /Apply-Image` → `bcdboot`。好处是直接用 WinPE 原生的
   `diskpart` / `dism` / `bcdboot`，不用做 U 盘，且在真正提交前可以先验证。
2. **U 盘介质（FAT32 + 分卷 WIM）。** 把解包目录树的 `sources/` 做成
   `install.swm` + `install2.swm`（每个都小于 4 GiB，FAT32 才收得下），整份拷到 U 盘。
   Windows Setup 原生支持分卷 WIM。
3. **纯 ISO。** 只有在你自己重建并验证过能启动时才用；ISO 这条路是我们踩坑最多的一条，
   见 [`docs/PITFALLS.md`](docs/PITFALLS.md)。

无论选哪种：**首次登录可能需要离线改注册表**
（[`docs/INSTALL.md`](docs/INSTALL.md#when-first-logon-loops)），所以请备好第二台电脑。

---

## 参考构建：只发布校验值（不发布镜像）

> **已端到端验证。** EN-Pro 精简镜像（`install.swm` + `install2.swm`）用 `DISM`
> 部署到真实 NVMe 分区，用 `bcdboot` 写入引导，配合离线 OOBE 修复后成功进入桌面。
> 完整命令见 [`docs/INSTALL.md`](docs/INSTALL.md)。

本仓库发布的是**工具栈 + 校验值**，不是 Windows 镜像。微软许可不允许再分发修改过的
安装介质，所以这里没有下载链接——请用你自己合法获得的 ISO 构建，再和下面的哈希对比。
输入可复现，输出就可复现（两处影响确定性的设置在 `docs/PITFALLS.md` 里）。

| 变体 | 版本 | 构建后大小 | 相对源 | SHA256 |
|---|---|---|---|---|
| `CN-HOME-TEGONG.iso` | 中文家庭特供 | 8,350,480,384 | -264,953,856 (-3.08%) | `753de680084f41b124525dc5a20a8d0ea54138e0a247944bb57dde40586e4b57` |
| `CN-PRO-TEGONG.iso` | 中文专业特供 | 8,645,355,520 | -179,822,592 (-2.04%) | `adeff2b011ba470200b5b7eedea0403176759e63a2154afaa93707b17c03d68b` |
| `EN-HOME.iso` | Windows 11 家庭版（英文） | 8,177,451,008 | -869,879,808 (-9.61%) | `929781f858c242547a6cf4d73294ea9bf7ddc619f7bd37899a863e11cbb847fc` |
| `EN-PRO.iso` | Windows 11 专业版（英文） | 8,329,564,160 | -717,766,656 (-7.93%) | `8daaebac0d15dda274aa195eed8c69725f6d33e34b3c600494cb035288a2269d` |

对比你自己的构建：

```bash
./test/build-slim-iso.sh 你的win11.iso --outdir ./out --label CN-HOME-TEGONG
sha256sum -c SHA256SUMS-built.txt      # 只校验 4 个构建产物
```

注意：完全复现还取决于 `wimlib-imagex` 与 `genisoimage` 的版本（记录在 `bootstrap.sh`），
LZX 实现不同即使内容一致哈希也会变。这些值代表"我验证过的那次构建"，不是签名发布。

### 源镜像（溯源用，不随仓库分发）

| 源 | 大小 | SHA256 |
|---|---|---|
| Windows11_ChinaOnly_professional_x64_zh-cn_26300_9457 | 8,825,178,112 | `95fe575e6e8069bd6a151f0aac784589c0d752794d20f51c4138f5796428934e` |
| Windows11_ChinaOnly_x64_zh-cn_26300_9457（家庭） | 8,615,434,240 | `2cae58b58bba4fbfabae98407dde812fe2059b90fce51eba2d43b92e82f1d822` |
| Windows11_Client_x64_en-us_26300_9457（多版本） | 9,047,330,816 | `bd4307df32bc8af33b39ccecb1174aeb345386630f89a2b86c7a4e36b55ea650` |

### 精简了什么

| 变体 | 删除的载荷目录 | WIM 缩减 |
|---|---|---|
| CN-HOME | 94 个（必应三件套、Copilot、GetHelp、纸牌、便签、待办、DevHome、闹钟、录音机、手机连接、跨设备、反馈中心、媒体播放器、快速助手、小组件、Teams、OfficeHub、Clipchamp、壁纸） | 7.2 → 6.9 GiB（−265 MiB） |
| CN-PRO | 14 个（Clipchamp×5、OfficeHub×6、MSTeams、壁纸） | 7.88 → 7.68 GB（−184 MiB） |
| EN-HOME / EN-PRO | 各 12 个；另外 10 个版本的载荷通过"只导出单个索引"丢弃 | −164 ~ −184 MiB |

**刻意保留**：WinSxS、Defender、Edge/WebView2、DriverStore、.NET/VC++/DirectX、
Xbox + GamingServices、Secure Boot / TPM / VBS / HVCI。理由见 `docs/REDLINES.md`。

### 为什么只做 `update` 不会变小

`wimlib-imagex update` 用自己的 LZX 压缩器重写 WIM。删掉 233 MB 载荷后，
镜像反而**大了 13.8 MB**。真正省空间的是重压缩：

```bash
wimlib-imagex optimize install.wim --compress=LZX:100 --threads=$(nproc)
```

CN-PRO 实测：7,875,865,591 → 7,683,216,714（−183.7 MiB）。不做这一步，
你发布的"精简版"会比原版更大。

---

## 自己构建

```bash
./bootstrap.sh all          # 免 root 拉取 wimlib、genisoimage、7z、QEMU、OVMF、swtpm、tesseract
source ./env.sh
./bootstrap.sh check

# 1. 解包一次源 ISO
./bin/iso-extract.sh win11.iso ./out/base-tree

# 2. 精简（删载荷 → 重压缩 → 重建 ISO → xxHash）
./test/build-slim-iso.sh win11.iso --outdir ./out --label MY-SLIM --tree ./out/base-tree

# 3. 多版本源 ISO：先拆出单版本
./test/build-variant.sh win11-en.iso ./out --edition EN-HOME=1 --edition EN-PRO=6

# 4. 交叉校验哈希
./test/hash-all.sh ./out
```

| 脚本 | 作用 |
|---|---|
| `bootstrap.sh` | 免 root 拉取工具链（`core/vm/ocr/installer/check`）|
| `bin/iso-extract.sh` | 解包 UDF ISO（7-Zip 可用性探测 + xorriso 兜底）|
| `bin/wim.sh` | `mount / umount / info / apply / capture / split` |
| `bin/iso-make.sh` | `genisoimage -udf` 生成 BIOS+UEFI 双引导 ISO |
| `bin/iso-verify.sh` | 校验卷标、El Torito、Joliet/UDF、关键载荷 |
| `bin/vm-run.sh` | QEMU + OVMF（Secure Boot）+ swtpm（TPM 2.0）测试机 |
| `test/build-slim-iso.sh` | 单镜像精简流水线 + xxHash 报告 |
| `test/build-variant.sh` | 多版本 ISO → 每个版本一个精简 ISO |
| `test/hash-all.sh` | xxHash 清单 + 重复检测 |
| `vm/qmp.py` | 通过 QMP 截图 / OCR / 打字 |
| `windows/*.ps1` | Windows 侧检查 / 精简（DISM 路径，改注册表时以它为准）|

## 文档

> English: [README.md](README.md)、[AGENTS.md](AGENTS.md)、[docs/INSTALL.md](docs/INSTALL.md)、[docs/ENVIRONMENTS.md](docs/ENVIRONMENTS.md)、[docs/COMPONENTS.md](docs/COMPONENTS.md)、[docs/PITFALLS.md](docs/PITFALLS.md)、[docs/REDLINES.md](docs/REDLINES.md)、[docs/TOOLS.md](docs/TOOLS.md)。


* [`docs/ENVIRONMENTS.zh-CN.md`](docs/ENVIRONMENTS.zh-CN.md) — 构建机/目标机要求，以及哪些示例值要替换
* [`docs/COMPONENTS.md`](docs/COMPONENTS.md) — 什么能删、什么是坑、真实数字
* [`docs/REDLINES.md`](docs/REDLINES.md) — 绝对不能动的清单（Secure Boot / VBS / HVCI / Defender / WinSxS）
* [`docs/PITFALLS.md`](docs/PITFALLS.md) — 我们踩过的每个坑和修法
* [`docs/TOOLS.md`](docs/TOOLS.md) — 工具清单、许可证、替代方案
* [`test/RESULTS.md`](test/RESULTS.md) — 实测结果表

## 预期收益（说实话）

安全精简能省 **2%–10%**：

* 中文特供单版本：约 2%–3%（本身预装 App 就少）
* 英文多版本拆单版本：约 8%–10%（赢在丢掉其他版本的载荷）
* 重压缩再省约 2%

宣称能省 3 GB 的方案，基本都在动 WinSxS 或外壳组件 —— 正是 `REDLINES.md` 禁止的。

## 许可证

**GNU GPL v3.0**，见 [`LICENSE`](LICENSE)：

* **传染性（copyleft）** —— 衍生作品也必须用 GPLv3，并且必须提供源码
* **允许商用**（与之前 CC BY-NC 的设想相反）
* **无担保** —— 脚本按现状提供，恢复介质请自备

第三方工具各自保留原许可证，见 [`docs/TOOLS.md`](docs/TOOLS.md)。
本仓库不授权也不分发任何 Windows 代码。

---

## 赞助

如果这套工具栈帮你省了时间，可以请作者喝杯咖啡。这笔钱会用在测试硬件和 U 盘上。

| 支付宝 | 微信支付 |
|---|---|
| ![支付宝](docs/sponsor/alipay.jpg) | ![微信支付](docs/sponsor/wechat.jpg) |

赞助只是感谢，**不是购买服务**：它不带来支持承诺、不带来优先级、不改变
[GPLv3](LICENSE) 之外任何权利，也不改变本文件顶部的警告 —— 恢复路径还是要自备。
