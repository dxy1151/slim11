> English: [TOOLS.md](TOOLS.md) | 中文：本文件

# 工具清单

所有工具都由 `bootstrap.sh` **无需 root** 拉取到 `./tools`，使用
`apt-get download` + `dpkg-deb -x`。删除 `./tools` 即可卸载。每个工具
各自保留其许可证；本仓库不再对其重新授权。

## 核心镜像操作

| 工具 | Debian 软件包 | 许可证 | 用途 |
|---|---|---|---|
| `wimlib-imagex` | `wimtools` | GPL-3.0+（库部分可按 LGPL-3.0+ 使用） | mount, apply, capture, split, info, export |
| `genisoimage` | `genisoimage` | GPL-2.0 | 构建**带 UDF** 的可启动 ISO（在 Debian 上唯一能做到的工具） |
| `xorriso` | `xorriso` | GPL-3.0 | 检查 ISO、提取目录树、校验 |
| `isoinfo` | `genisoimage` | GPL-2.0 | volume id / El Torito / Joliet 检查 |
| `7z` | `p7zip-full`, `7zip` | LGPL-2.1 / unRAR restriction | 解包 ISO（UDF、>4 GiB）、构建 payload zip |
| `mcopy` / `mdir` | `mtools` | GPL-3.0 | 无需 root 向 FAT 镜像写入种子（USB payload） |
| `hivexsh` / `hivexml` | `libhivex-bin` | LGPL-2.1 | 读取/编辑 BCD 与注册表 hive |
| `python3-hivex` | `python3-hivex` | LGPL-2.1 | 同上，可用脚本调用 |

## 虚拟机测试环境

| 工具 | Debian 软件包 | 许可证 | 用途 |
|---|---|---|---|
| `qemu-system-x86_64` | `qemu-system-x86` | GPL-2.0 | 运行安装程序、校验 ISO |
| `qemu-img` | `qemu-utils` | GPL-2.0 | 创建/转换磁盘 |
| OVMF | `ovmf-generic` | BSD-2-Clause (EDK II) | UEFI + Secure Boot 固件 |
| `swtpm` | `swtpm`, `swtpm-libs`, `libtpms0` | BSD-3-Clause | TPM 2.0 模拟（Win11 要求） |
| `seabios` / `vgabios` | `seabios`, `vgabios` | LGPL-3.0 | 由 dpkg-deb 解包的 QEMU ROM |

## 验证 / 自动化

| 工具 | Debian 软件包 | 许可证 | 用途 |
|---|---|---|---|
| `tesseract` | `tesseract-ocr`, `-eng`, `-chi-sim` | Apache-2.0 | 从 VM 截图中读取文本（无需 GUI） |
| Python 3 + Pillow | `python3`, `python3-pil` | PSF / HPND | QMP 驱动、PPM->PNG |
| `makensis` | `nsis`, `nsis-common` | zlib/libpng | 在 Linux 上构建 Windows 安装程序 |

## Windows 侧（无需安装）

| 工具 | 来源 | 用途 |
|---|---|---|
| `DISM` cmdlets (`Mount-WindowsImage`, `Get-AppxProvisionedPackage`, `Remove-AppxProvisionedPackage`, `Export-WindowsImage`) | 内置于 Windows | 在 Windows 上检查和修改镜像 |
| `bcdboot`, `bcdedit`, `chkdsk`, `diskpart` | 内置于 Windows / WinRE | 引导修复 |

## 如果你*确实*有 root 的替代方案

在带 sudo 的普通 Debian/Ubuntu 机器上，可以跳过整套解包流程：

```bash
sudo apt install wimtools genisoimage xorriso p7zip-full mtools libhivex-bin \
                 qemu-system-x86 qemu-utils ovmf swtpm swtpm-tools \
                 tesseract-ocr nsis
```

之后 `./bootstrap.sh check` 仍可用于生成版本报告（它会同时查找
`./tools` 和 `$PATH`）。

## 许可证副本 / 第三方声明

每个包都是以 `.deb` 形式拉取、用 `dpkg-deb -x` 解包的，所以它的
`/usr/share/doc/<包名>/copyright` 会自动落到 `./tools/usr/share/doc/` 下 ——
许可证原文本来就在。

`bootstrap.sh` 还会把它们扁平复制到 **`./tools/LICENSES/`**：

```
tools/LICENSES/
├── README.txt              包名 -> 许可证对照表 + GPL 源码获取说明
├── wimtools.copyright
├── genisoimage.copyright
├── xorriso.copyright
├── mtools.copyright
├── libhivex-bin.copyright
├── python3-hivex.copyright
├── p7zip-full.copyright
└── ...
```

实际含义：

* **本机使用工具链** —— 不用做任何事。跑的是 Ubuntu 未修改的二进制，发行版已经带了声明。
* **把 `./tools` 拷到别的机器** —— 连同 `./tools/LICENSES/` 一起拷。
* **发布包含 `./tools` 的压缩包** —— 包里要保留 `./tools/LICENSES/`。
  GPL-2.0/3.0 的包（genisoimage、xorriso、mtools、QEMU、chntpw）还要求提供源码获取途径：
  指向对应 Ubuntu 归档或 `apt-get source <包名>`；该目录的 README.txt 记了措辞和涉及的包。
* **本仓库本身** —— 不发布任何二进制，所以除了上面的工具清单表之外不携带第三方许可证原文。
  本仓库自己的代码是 GPLv3（`LICENSE`）。

## 刻意避免

| 工具 | 不采用的原因 |
|---|---|
| `oscdimg` (Windows ADK) | 仅限 Windows、体积数百 MB，而 genisoimage 已满足我们的需求 |
| `ms-sys` | 会写引导扇区；当 El Torito 镜像直接来自 ISO 本身时并无必要 |
| `NTLite` / `MSMG Toolkit` | 闭源 / 再分发许可不明确——本仓库只使用开放工具 |
| `xorriso -udf` | Debian 构建版不支持 UDF（见 PITFALLS.md） |
