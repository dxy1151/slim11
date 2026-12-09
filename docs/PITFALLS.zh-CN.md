> English: [PITFALLS.md](PITFALLS.md) | 中文：本文件

# 我们实际踩过的坑（以及如何避开）

下面每一条都实打实烧掉了好几个小时。它们按你大概会遇到的先后顺序排列。

## 工具链

**`wimlib-imagex mount --readonly` 并不存在。**
直接写 `wimlib-imagex mount WIM INDEX DIR` 就已经是只读挂载。只有 *不带* 这一意图的
`mount` 才允许写入，而且之后必须以 `unmount --commit` 收尾，否则改动就丢了。

**`wimlib-imagex update --command-file=file` 不受支持。**
改为通过 stdin 传入命令列表。

**在 Debian/Ubuntu 上只有 `genisoimage` 能写 UDF。**
`xorriso -as mkisofs -udf` 会失败并报 `Unsupported option '-udf'` —— Debian 的
xorriso 在编译时就没有带 UDF 支持。请用：

```
genisoimage -udf -allow-limited-size -iso-level 3 -J -joliet-long \
  -b boot/etfsboot.com -no-emul-boot -boot-load-size 8 -boot-info-table \
  -eltorito-alt-boot -e efi/microsoft/boot/efisys_noprompt.bin -no-emul-boot \
  -o out.iso tree/
```

**绝不要在应答文件里按 DiskID 擦盘。**
在 `DiskID 0` 上写 `<WillWipeDisk>true</WillWipeDisk>` 的 `<DiskConfiguration>`
块既脆弱又危险：在多盘机器上你可能擦错盘；而在我们的测试虚拟机里，Setup 直接失败并报
`CSetupPlatform::PerformDiskProvisioning: Failed to perform disk provisioning
(0x80004005)`，退回到交互式分区页面，随后 OOBE 以 *"Windows could not complete the
installation"* 挂掉，精简版和官方 ISO 都是如此。改用
`<InstallToAvailablePartition>true</InstallToAvailablePartition>`，让 Setup 自己去
创建 EFI/MSR/Primary 布局。安装期间请把数据盘 / 测量盘拔掉，或者确保它们的可用空间小到
Windows 不会选中。

**`-allow-limited-size` 会把文件大小截断到 32 位 —— 不要用它。**
我们发布过四个镜像，其中记录为 7,388,629,479 字节的 `install.wim` 显示出来是
3,093,662,183 字节（= size - 2^32）。`wimlib verify` 通过、ISO 能启动、Setup 也走到了
磁盘页面 —— 然后就卡住、对任何输入都没反应，因为它在读一个被截断的 WIM。ISO9660
描述符里的大小字段是 32 位；`-allow-limited-size` 让写入成功，但记录下来的却是垃圾。
**修法：拆分 WIM**（`wimlib-imagex split install.wim install.swm 3800`），然后交付
`install.swm` + `install2.swm`，每个都在 4 GiB 以下。Setup 原生支持读分卷 WIM。务必把
记录的大小与真实文件交叉核对：

```
xorriso -indev out.iso -find /sources -name 'install*.wim' -exec lsdl
stat -c %s tree/sources/install.wim
```

**`genisoimage -udf` 产出的是 UDF 1.02（`NSR02`）。**
对光盘和虚拟机来说没问题。**对 U 盘则不行**：Windows 的可移动介质 UDF 驱动只接受
UDF 2.01+（`NSR03`），所以 dd 出来的 ISO 会显示为 "unrecognized file system"。用 U 盘
的话，请改用 FAT32 + 拆分 WIM。

**用 dpkg 解包出来的工具需要 `LD_LIBRARY_PATH`。**
QEMU 依赖 `libpmem`、`libslirp`、`libaio`、`librdmacm`、`libfdt`；swtpm 则把
`libswtpm_libtpms.so` 放在它自己的子目录里。`env.sh` 把这两件事都处理了。

**用 `dpkg-deb -x` 解包出来的 QEMU 找不到自己的 ROM。**
它会报 `failed to find romfile "vgabios-stdvga.bin"` 而失败。把 `seabios/*.bin` 和
`vgabios/*.bin` 复制到 `share/qemu/`（bootstrap 就是这么做的），并传入 `-L`。

**选项 ROM 缺失时，`-device e1000e` 需要 `romfile=`。**
`-device e1000e,netdev=n0,romfile=` 可以避开 `efi-e1000e.rom` 查找失败，同时保留客户机
的网络。

## 虚拟机 / Windows 11 安装配置

**Windows 11 需要 TPM 2.0。** QEMU 需要 `swtpm` 外加三个参数：

```
-chardev socket,id=chrtpm,path=swtpm.sock
-tpmdev emulator,id=tpm0,chardev=chrtpm
-device tpm-crb,tpmdev=tpm0
```

**安全启动（Secure Boot）需要 `secboot` 版的 OVMF 加上一份可写的 VARS 副本。**
`OVMF_CODE_4M.secboot.fd`（只读）+ 为每台虚拟机把 `OVMF_VARS_4M.ms.fd` 复制到可写
路径。

**QEMU 打开裸盘期间，不要在宿主机上挂载客户机的磁盘分区。**
宿主机侧的 FAT/NTFS 缓存和客户机的写入会互相打架；我们就这样弄坏过一个 ESP，然后花了
一下午处理 `bcdboot` 报错。启动虚拟机前先在宿主机上卸载。

**绝不要在 Linux 下写过 NTFS 之后再交回 Windows 使用。**
`ntfsfix` / `ntfs3 -o force` 会留下 dirty 标志；此后 Windows 每次开机都会跑 chkdsk。
如果确实需要查看，请以 **只读** 方式挂载，之后干净地重启 Windows。

**用 `mkntfs -F` 格式化超大分区可能写入几百 GB。**
它会预分配 `$MFT`，在一个 268 GB 的卷上我们眼看着它写了约 288 GB 并卡在不可中断睡眠
里。对全新安装的目标盘请用 `mkntfs -F -Q`（快速格式化）。

## 把镜像弄到 U 盘上

**把 7+ GB 的 `install.wim` 复制到 FAT32 上，可能整片变成填充数据。**
在某个便宜 U 盘上，文件大小是对的，但每一页读回来都是 `0xFF`，而 `mount` 却报告成功。
复制之后一定要校验：

```
sha256sum tree/sources/install.wim  usb/sources/install.wim
```

有不一致就重新复制。优先用不带 `-udf` 的 FAT32 + `install.swm` 分卷。

**NTFS 格式的 U 盘在很多 UEFI 固件上无法启动。**
固件只会读 FAT。FAT32 U 盘 + 拆分 WIM 才是通用方案；固件加载的是 ISO 里的
`EFI/Boot/bootx64.efi`。

**`EFI\Boot\bootx64.efi` 是回退路径，不是摆设。**
如果那里躺着一份陈旧残留的 GRUB/Grub2Win，那么即使刚干净装完 Windows，机器启动的仍是
旧的启动管理器。当启动行为怎么看都不合理时，把它的大小 / 哈希与
`EFI\Microsoft\Boot\bootmgfw.efi` 对比一下。

## BCD（仅当你用 wimlib 手工安装、而不是跑 setup.exe 时）

`wimlib-imagex apply` 只负责解包文件；它 **不会** 创建 BCD、恢复分区或 OOBE 状态。
如果你跳过 `setup.exe`，之后必须从 WinRE 里跑 `bcdboot` —— 而基于陈旧模板手工编辑出来
的 BCD 会永远报 `0xc0000024`（对象类型不匹配）或 `0xc000000f`（找不到设备）。

实际遇到过的症状与原因：

| 症状 | 原因 |
|---|---|
| 每次启动都在一个不存在的卷上跑 chkdsk | BCD 默认条目指向已删除的/另一个分区 |
| `0xc0000024` | BCD 对象引用了不匹配的类型（例如残留的 `{ntldr}`） |
| `0xc000000f` | `device`/`osdevice` 的 GUID 与现存分区不再匹配 |
| `bcdboot` -> `BcdOpenStore failed [c000014a]` | BCD 损坏 / 长度为 0，或 ESP 上的 FAT 已损坏 |

## 非英文版 Windows 上的 PowerShell

**让 `.ps1` 文件保持纯 ASCII。**
PowerShell 5.1 读取无 BOM 的文件时用的是 ANSI 代码页；一条 UTF-8 中文注释会变成乱码，
并可能破坏字符串解析（"terminator expected"）。如果需要中文输出，用 `[char]0x5BFC`
这类转义来构造，或者显式以 UTF-8 写入文件。

**`Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0` 在精简过的镜像上会
静默空转**（不报错，也没有 `sshd.exe`）。通过检查 `C:\Program Files\OpenSSH\sshd.exe`
是否存在来验证，并回退到官方的 PowerShell/Win32-OpenSSH zip + `install-sshd.ps1`。

**QMP 的按键会经过客户机的输入法。**
在中文 Windows 上，敲进去的拉丁字母会变成拼音候选。发送 `Ctrl+Space`（关掉输入法），
再用一个一次性的测试字符串反复试探，直到它真的出现 —— `vm/qmp.py` 正是这么做的。

**离线编辑注册表 hive：缺少 `.LOG1/.LOG2` 会让整个提取失败。**
`wimlib-imagex extract WIM 1 --dest-dir=... 'a' 'b' 'c'` 只要列出的路径中有 *任何* 一个
不存在，就会以 error 49 中止，而一份原始 `install.wim` 里没有 `config\SOFTWARE.LOG1`。
于是 debloat 步骤找不到 hive、什么都没改，却仍然报告成功 —— 产出的 ISO 看着精简过了，
行为却和原版 Windows 一样。请使用 `--nullglob`，事后确认 hive 确实存在，并对日志文件
使用 `delete --force`。

**genisoimage 的 `-udf` 写出的是一个不完整的 UDF 卷。**
在产出的镜像上实测：sector 20 带着 `BEA01`，但之后没有 `NSR0x` 描述符；而微软自己的
ISO 是 `BEA01` 在 19、`NSR02` 在 20。一个停在 BEA01 的 UDF 不是可用的卷；那些会回退到
ISO9660/Joliet 的读取器（xorriso、`extract`）仍然能看到所有文件，所以校验和会通过，
而 Windows Setup 却可能在读介质时卡住。这样检查：

    for off in 32768 34816; do dd if=x.iso bs=1 skip=$off count=6 2>/dev/null; done

或者不带 `-udf` 构建（纯 ISO9660 level 3），并让每个 WIM 成员都保持在 4 GiB 以下。

**`vm/qmp.py` 曾经发送 `;` 而不是 `:`。**
QEMU 的 qcode 里没有标点符号的条目。`type("D:\\sources")` 会静默地产生 `D;\sources`，
于是敲进客户机的每个路径都是错的，shell 里的诊断信息也误导人。`scancodes()` 现在会为
`: ; " ' @ # $ % ^ & * ( ) _ + = { } [ ] | \ / ? . , < > ~ ` backtick 组合出
Shift+<key>。
