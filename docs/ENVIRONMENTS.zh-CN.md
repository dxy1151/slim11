> English: [ENVIRONMENTS.md](ENVIRONMENTS.md) | 中文：本文件

# 什么跑在哪里（构建机 / 目标机 / 示例值）

这套工具链不是单平台程序：**在 Linux 上构建，在 Windows 上安装**。
这一页说明两边的环境要求，以及文档里哪些路径、设备名、端口只是示例、需要你替换。

## 1. 构建机（脚本运行的地方）

| 要求 | 说明 |
|---|---|
| 系统 | Linux x86_64。实测于 **Ubuntu 24.04 / 26.04**；任何带 `apt-get download` 和 `dpkg-deb` 的 Debian 系发行版都可以。 |
| 权限 | **不需要 root。** `bootstrap.sh` 把 `.deb` 下载下来解包进 `./tools`，不往系统里装东西。只有你选择 [TOOLS.md](TOOLS.zh-CN.md) 里的「系统包」方式时才需要 root。 |
| 构建期依赖 | `apt-get`、`dpkg-deb`、`bash`、`python3`（hivex 绑定会拉进 `./tools`）。 |
| 磁盘 | 每个源 ISO 约 250 MB，每个解包树约 1.5 GB，每个输出镜像约 7–8 GB。如果保留多个变体，建议 **≥100 GB**（本项目确实保留每个解包树和每个原始 ISO）。 |
| 内存 | 8 GB 可以构建；走 QEMU 安装/验证路径时**每个虚拟机 6 GB** —— 16 GB 机器不要同时开两个 6 GB 的 VM。 |
| 显卡 / 显示 | 不需要。QEMU 是 headless 的；安装指南用 VNC（`-display vnc=127.0.0.1:<n>`），任何客户端都行。 |

## 2. 目标机（镜像安装到的地方）

| 要求 | 说明 |
|---|---|
| 固件 | **UEFI**。安装路径使用 `diskpart`、`DISM /Apply-Image` 和 `bcdboot /f UEFI`；传统 BIOS 启动不在工作流内。 |
| TPM | Windows 11 要求 TPM 2.0 + 支持 Secure Boot 的固件。本工具链**不会**去掉这些检查 —— 见 [REDLINES.md](REDLINES.zh-CN.md)。 |
| 磁盘 | 一个足够大的 NTFS 分区（最低 40 GB，实际建议 100 GB 以上），外加一个已有的或新建的 EFI 系统分区。 |
| 安装环境 | **任意** Windows 11 ISO 的 Setup / WinPE —— 要么在挂载了真实磁盘的虚拟机里从 ISO 启动（[INSTALL.md](INSTALL.zh-CN.md) 方式一），要么用 FAT32 U 盘介质（方式二）。 |
| 恢复 | 一台**第二台电脑** + 一个装着**已知可用安装介质**的**第二个 U 盘**。首次登录可能死循环（见 INSTALL），恢复需要第二台机器。 |

## 3. 哪些示例值必须替换

文档为了让例子可读，用的是同一条机器的取值。下面这些全部要替换：

| 文档里写的 | 含义 | 怎么拿到你自己的 |
|---|---|---|
| `/dev/nvme0n1`、`/dev/nvme0n1p3` | 一块 NVMe 盘 / 它的第三个分区 | `lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT` |
| `AEACD79AACD75C01` | 某个卷标 | `lsblk -no LABEL` |
| `F6A2-0CBD` | 某个 FAT32 ESP 的 UUID | `lsblk -no UUID` |
| `5972`、`5974` | QEMU VNC 的**显示编号** | 实际端口 = `5900 + n`；挑一个空闲的 |
| `M:`、`S:`、`C:` | **WinPE 里**的盘符 | `diskpart` → `list volume` |
| `./out`、`./out/base-tree` | 输出目录 | 任意可写路径 |
| `win11.iso` | 你自己合法取得的 ISO | `sha256sum` 算一下，和 `SHA256SUMS-built.txt` 的源镜像段对比 |
| `enpro`、`CN-HOME`、`EN-PRO` | 示例构建标签 | 任意标签；它会成为 ISO 卷标 |

### 设备名不稳定

同一台机器上的两块 NVMe，这次开机是 `nvme0n1`/`nvme1n1`，下次开机可能互换。
**绝不要**因为「上次是这个」就往 `/dev/nvmeXn1` 写。先确认目标：

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTUUID,MOUNTPOINT
# 再用 LABEL / PARTUUID 确认你要覆盖的那个分区
```

WinPE 里同理：只有 `list disk` 显示出预期容量之后，`select disk 0` 才安全。
`select disk` 选错一次就会毁掉一块盘。

## 4. Windows 侧的步骤

有些命令必须**在 Windows 或 WinPE 里**跑，不能在 Linux 主机上跑：

* `diskpart`、`dism`、`bcdboot`、`bcdedit`、`chkdsk` —— 磁盘与引导操作；
* `windows/*.ps1` —— 对镜像做 DISM servicing，Appx 预配置以它为准；
* 离线注册表补丁（[INSTALL.md](INSTALL.zh-CN.md#when-first-logon-loops)）—— 可以在 Linux
  用 hivex 做，也可以在被卡住的机器上用 `reg add` 做。

镜像处理在 Linux 侧有对应实现（`bin/wim.sh` 封装 `wimlib-imagex`），
但 **Appx servicing 和引导修复本质上属于 Windows 侧**。

## 5. 故意保留的本机专属内容

`AGENTS.md` 里提到作者的构建目录（`/mnt/data4t/...`，后来移到 `win11pro_en` 分区），
因为那篇文档就是讲这个项目自己的流程。它们是示例而不是依赖：脚本里没有任何一处
依赖这些路径 —— 每个脚本都接受显式的输入/输出参数。如果你 fork 这个项目，
把 AGENTS.md 改成你自己的目录结构即可。
