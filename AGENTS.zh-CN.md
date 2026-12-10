> English: [AGENTS.md](AGENTS.md) | 中文：本文件

# AGENTS.md —— 给在本仓库工作的 AI / 协作者的说明

动任何东西之前先读这个文件。它记录了这个项目是什么、哪些规则不能破、以及我们
已经踩过的坑。

## 这个仓库是什么

一套**免 root 的 Linux 工具链**，用来精简 Windows 11 安装镜像，另外附上参考构建的
校验值。它**不发布任何 Windows 镜像**：微软的许可不允许再分发修改过的安装介质，
所以发布会只包含脚本、文档和 `SHA256SUMS-built.txt`。

流水线：源 ISO → 解包 → 改 `install.wim`（删载荷，可选改注册表 hive）→
`wimlib-imagex optimize` → 分卷成 `install.swm`（每卷 <4 GiB）→
重建可启动介质（或者直接把目录树当 U 盘介质用）。

## 硬性规则

1. **不要加遥测/AI 精简。** 项目所有者已经决定：只做载荷删除 + 预配置记录删除。
   不要新增 `--debloat-telemetry` 之类的功能。
2. **不要碰反作弊相关的基础设施。** Secure Boot、TPM、HVCI/VBS、内核完整性、
   驱动签名必须保持开启且完好。细节见 `docs/REDLINES.zh-CN.md`。
   （Edge **不是**反作弊依赖 —— 见下文 —— 但 UEFI/TPM 那部分是。）
3. **不要分发镜像。** 只发布哈希。
4. **保留解包目录树和源 ISO。** 所有者要求每个版本的解包树和原始 ISO 都留着；
   不要为了省空间删除产物。
5. **许可证是 GPLv3**（`LICENSE`）。每个命令行脚本都要打印 GNU 风格的启动声明，
   并支持 `--show w` / `--show c`。
6. **警告块必须留在各 README 顶部。** 它写明了恢复要求（第二台电脑、第二个 U 盘、
   拔掉无关磁盘、先备份）。

## 目录结构

```
bootstrap.sh          免 root 拉取工具链（apt-get download + dpkg-deb -x）
bin/                  iso-extract、wim、iso-make、iso-verify、vm-run、patch-oobe-offline
lib/common.sh         日志、require_cmd、refuse_root、gpl_init
test/                 build-slim-iso.sh、debloat-image.sh、build-variant.sh、vm-pair.sh、
                      answerfile/、make-answer-iso.sh
windows/              01-inspect.ps1、02-slim.ps1、03-debloat-postinstall.ps1
docs/                 INSTALL.md、COMPONENTS.md、PITFALLS.md、REDLINES.md、TOOLS.md
vm/qmp.py             QMP 辅助：截图、OCR、键盘输入、组合键
```

产物放在仓库外面。作者的机器上放在数据分区（最早是 `/mnt/data4t/`，后来整体移到
`win11pro_en` 这个 NTFS 卷）；在你的机器上任意可写路径都可以 —— 脚本都接受显式参数。
常见布局：`iso-out/` 构建产物、`winslim-artifacts/trees/<变体>/` 解包树、
`mediadisk.img` FAT 介质、`build/<标签>/` 分卷 WIM。

## 常用命令

```bash
./bootstrap.sh core vm ocr            # 工具链装到 ./tools
./test/build-slim-iso.sh source.iso --outdir out --label NAME --tree tree/
./test/debloat-image.sh --tree tree/ [--keep-edge] [--keep-payloads]
./test/make-answer-iso.sh --out agent.iso --name WS --label L --extra metrics.ps1
sudo ./bin/patch-oobe-offline.sh /dev/nvme0n1p3      # 首次登录死循环修复
```

迭代时可以加 `--no-hash` 跳过校验，发布时再算。

## 已经付过代价的坑（细节见 docs/PITFALLS.zh-CN.md）

* **`genisoimage -udf` 写出的 UDF 卷不完整** —— 有 `BEA01` 但没有 `NSR0x`。
  会回退到 ISO9660 的读取器（xorriso）能看到全部文件，所以校验值全过，
  但 Windows Setup 可能卡在介质上。用 `dd` 看第 32768/34816 扇区，或者直接不加 `-udf`。
* **`wimlib-imagex extract` 只要有一个路径不存在就会中断整个解包**
  （干净镜像里没有 `SOFTWARE.LOG1`）。用 `--nullglob`，然后显式检查 hive 存在，
  否则「精简」什么都没删却会报告成功。
* **离线改注册表会被事务日志回放覆盖。** 提交之后要删 `*.LOG1/*.LOG2`，
  并校验 `seq1==seq2` 和基础块校验和。
* **只删载荷不算精简。** Windows 会按
  `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Applications`
  重新预配。那些记录也要删，然后在镜像里再验证一次。
* **应答文件里绝对不要在 DiskID 0 上用 `WillWipeDisk`。** 用
  `InstallToAvailablePartition`；多盘机器上盲擦会打错盘。
* **Win11 OOBE 会死循环**（"为什么我的电脑重启了"）—— 它的更新检查失败
  （`msoobe.exe` → WU ZDP → `0x8000FFFF`）。用 `bin/patch-oobe-offline.sh` 离线修
  （禁用 OOBE 启动器、清空 Setup 状态、启用 Administrator）。
* **ISO 这条路是最弱的一环。** 真正端到端跑通的是：QEMU 挂真实磁盘 → WinPE 里
  `diskpart` + `DISM /Apply-Image` + `bcdboot` → 离线 OOBE 补丁。优先走这条
  （docs/INSTALL.zh-CN.md 方式一）。
* **磁盘设备名会随重启互换**（`nvme0n1` ↔ `nvme1n1`）。写块设备之前一定要先用
  卷标 / UUID / 分区 UUID 确认目标。
* **`pgrep -f <模式>` 会匹配到自己的命令行** —— 不要对出现在当前命令里的模式用
  `pkill`；先用 `ps` 确认 PID。
* **`vm/qmp.py` 的键盘输入需要标点映射表**：QEMU 的 qcode 里没有 `:`，
  以前 `type("D:\\x")` 会发出 `D;\x`。已用 `COMPOSE` 表修好；组合键用
  `combo('shift','f10')`（单次 `send-key` 带 hold-time）。

## 代码风格

* Shell 脚本：`set -uo pipefail`，source `lib/common.sh`，调用 `gpl_init "$@"`；
  PowerShell 文件保持纯 ASCII，中文只放在中文文档里。
* 逻辑有分支、bash 处理起来别扭的，优先用 Python（本机 bash 5.3.9 的
  `case`/`||` 有已知控制流异常）。
* 提交信息：祈使句标题，正文说明修的是哪种失败模式。
