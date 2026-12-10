> English: [INSTALL.md](INSTALL.md) | 中文：本文件

# 安装产物

把构建好的镜像装到机器上有三种方式，另外还有首次登录 OOBE 死循环的离线修复方法。

先读 [README](../README.zh-CN.md) 顶部的警告：本工具栈没有按 Windows 的标准做过测试，
请备好第二台电脑和第二个 U 盘，拔掉不必要的磁盘，先备份重要数据。

构建机与目标机的环境要求，以及所有需要替换的示例值（设备名、卷标、VNC 显示编号、
盘符）都在 [ENVIRONMENTS.zh-CN.md](ENVIRONMENTS.zh-CN.md)。一句话：在 Linux 上构建，
装到 UEFI 的 Windows 机器上；**绝不要**沿用上次开机的 `/dev/nvmeXn1` 名字 ——
先用卷标或 PARTUUID 确认目标。

---

## 方式一 —— 虚拟机挂载真实磁盘（推荐）

好处：直接用 WinPE 自带的 `diskpart`、`dism`、`bcdboot`，不用做 U 盘；目标磁盘就是机器
将来启动的那块盘，装完不需要再刷任何东西。

需要能读写裸块设备，也就是 root，或者把设备节点权限放开：

```bash
sudo chmod 666 /dev/nvme0n1        # 重启后失效；或把自己加进 disk 组
```

### 1. 准备

* 一个 Windows 11 ISO（语言/版本按需要），
* 按 FAT32 分卷好的镜像：`install.swm` + `install2.swm`，每个都小于 4 GiB，
  打包进一个小磁盘镜像：

```bash
truncate -s 7G media.img
printf 'label: dos\n2048,,c,*\n' | sfdisk -q media.img
mkfs.vfat -F 32 -n WINMEDIA --offset 2048 media.img
mcopy -i media.img@@1M install.swm ::
mcopy -i media.img@@1M install2.swm ::
```

### 2. 挂上目标磁盘启动虚拟机

```bash
qemu-system-x86_64 -name install -accel kvm -machine q35 -cpu host -smp 4 -m 6144 \
  -drive if=pflash,format=raw,readonly=on,file=OVMF_CODE_4M.secboot.fd \
  -drive if=pflash,format=raw,file=vars.fd \
  -chardev socket,id=tpm,path=swtpm.sock \
  -tpmdev emulator,id=tpm0,chardev=tpm -device tpm-crb,tpmdev=tpm0 \
  -drive file=/dev/nvme0n1,format=raw,if=none,id=d0,cache=none -device ide-hd,bus=ide.0,drive=d0 \
  -drive file=media.img,format=raw,if=none,id=d1,cache=none   -device ide-hd,bus=ide.1,drive=d1 \
  -drive file=win11.iso,media=cdrom,if=none,id=cd0,readonly=on -device ide-cd,bus=ide.2,drive=cd0 \
  -netdev user,id=n0 -device e1000e,netdev=n0,romfile= \
  -vga std -display vnc=127.0.0.1:5972 \   # 这是显示编号；实际端口 = 5900+5972
  -qmp unix:qmp.sock,server=on,wait=off -boot order=d,menu=on
```

**看到 "Press any key to boot from CD" 要按键** —— 否则固件会落到那块（可能已经坏掉的）
磁盘上，报 `\Windows\system32\winload.efi 0xc000000f`。

### 3. 进入 WinPE 后（`Shift+F10` 打开命令行）

```cmd
diskpart
list disk                      :: 先确认目标磁盘的容量
select disk 0
list partition
select partition 3             :: 要替换掉的那个 NTFS 分区
format quick fs=ntfs label=WIN11
select partition 1
assign letter=S                :: EFI 系统分区
list volume                    :: 找到 WINMEDIA 那个盘的盘符，假设是 M:
exit

dism /Apply-Image /ImageFile:M:\install.swm /SWMFile:"M:\install*.swm" /Index:1 /ApplyDir:C:\
```

> `format` 只删掉那一个分区。除非你确实要毁掉整块盘上的所有分区，否则**不要** `clean` 整盘。

### 4. 写引导

```cmd
bcdboot C:\Windows /s S: /f UEFI /l en-us
bcdedit /store S:\EFI\Microsoft\Boot\BCD /enum     :: {default} 必须指向 partition=C:
```

关掉虚拟机（用了 `-no-shutdown` 的话 QEMU 还活着，之后再关），然后让机器从内置磁盘启动。

---

## 方式二 —— U 盘介质（FAT32 + 分卷 WIM）

目录树就是普通的解包 ISO 目录树，只是 `sources/install.wim` 换成了
`install.swm` + `install2.swm`：

```bash
wimlib-imagex split sources/install.wim sources/install.swm 3800
rm sources/install.wim
```

每个文件都必须小于 4 GiB。U 盘格式化成 FAT32，把整个目录树拷进去，从 U 盘启动，
然后继续方式一的 `diskpart` / `DISM` / `bcdboot` 步骤（盘符会不同）。

> 便宜的 U 盘可能在写入时悄悄损坏几 GB 的文件而不报错。用之前先读回来验一遍
> （主机上和在 U 盘上各算一次 `sha256sum`）。

---

## 方式三 —— 纯 ISO

只用于你自己验证过的构建。ISO 容器是这个项目里最容易出问题的一环 —— 见
[PITFALLS.zh-CN.md](PITFALLS.zh-CN.md)。

---

## 首次登录死循环时 {#when-first-logon-loops}

症状：安装本身成功了，但机器上出现

* "The computer restarted unexpectedly or encountered an unexpected error.
  Windows installation cannot proceed." —— 通常是**安装介质还插着**、抢了启动优先级；
  拔掉它、从内置磁盘启动即可，或者
* "为什么我的电脑重启了" / "Why did my PC restart?"，点「下一页」不管有没有网都回到同一页。

后者是 OOBE 的联网更新检查失败（`msoobe.exe` → `WU ZDP Search` → `hr=0x8000FFFF`）。
从另一台 Linux 机器挂在目标磁盘上修（或者在被卡住的机器上按 `Shift+F10`）。

### 离线补丁（在 Linux 上，目标磁盘没有被运行中的 Windows 占用）

```bash
sudo ./bin/patch-oobe-offline.sh /dev/nvme0n1p3
```

它会：

1. 把 `Windows\System32\oobe\{windeploy,oobeldr,msoobe}.exe` 改名成 `*.disabled`，
   让 OOBE 链条无法再次启动，
2. 设置 `SYSTEM\Setup`：`CmdLine=""`、`OOBEInProgress=0`、`SetupType=0`、
   `SystemSetupInProgress=0`、`SetupPhase=0`、`ChildCompletion\*` 全部归零，
3. 设置 `SOFTWARE\...\OOBE\BypassNRO=1`，
4. 配置本地账户自动登录，
5. 用 `chntpw` 启用并解锁内置 `Administrator`（空密码），
   并删除注册表事务日志，避免修改被回放覆盖。

然后重启：机器直接进桌面。之后建自己的账户并设密码：

```cmd
net user <名字> <密码> /add
net localgroup administrators <名字> /add
```

### 手工做（在被卡住的机器上按 `Shift+F10`）

```cmd
reg add "HKLM\SYSTEM\Setup" /v CmdLine /t REG_SZ /d "" /f
reg add "HKLM\SYSTEM\Setup" /v OOBEInProgress /t REG_DWORD /d 0 /f
reg add "HKLM\SYSTEM\Setup" /v SetupType /t REG_DWORD /d 0 /f
reg add "HKLM\SYSTEM\Setup" /v SystemSetupInProgress /t REG_DWORD /d 0 /f
reg add "HKLM\SYSTEM\Setup\Status\ChildCompletion" /v setup.exe /t REG_DWORD /d 0 /f
reg add "HKLM\SYSTEM\Setup\Status\ChildCompletion" /v oobeldr.exe /t REG_DWORD /d 0 /f
reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f
net user tester Test1234! /add
net localgroup administrators tester /add
shutdown /r /t 0
```

### 撤销补丁

把 `.disabled` 的文件名改回去，并设置 `SetupType=2`、`OOBEInProgress=1`、
`CmdLine=oobe\windeploy.exe`，OOBE 就会重新跑。通常直接重装更省事。

---

## 装完之后

* 建一个普通账户，不要长期用空密码的 Administrator。
* 装显卡驱动用厂商官方包（Windows Update 推的版本往往偏旧）。
* 确认精简真的生效了：

```powershell
(Get-AppxPackage).Count
Test-Path 'C:\Program Files (x86)\Microsoft\Edge'          # 应该是 False
Test-Path 'C:\Program Files (x86)\Microsoft\EdgeWebView'   # 应该是 True
```

* 如果删掉了你想要的组件，从应用商店或 `winget` 重新装回来。

---

## 双系统机器的启动菜单（GRUB）

Windows 会写自己的 UEFI 启动项；如果主菜单是 GRUB，给 `/boot/grub/custom.cfg` 加一个
chainload 条目（UUID 是 Windows EFI 分区，用 `lsblk -no UUID` 取）：

```
menuentry "Windows 11" --class windows --class os {
    insmod part_gpt
    insmod fat
    insmod chain
    search --no-floppy --fs-uuid --set=root XXXX-XXXX
    chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}
```

然后 `sudo update-grub`。
