> 中文：[INSTALL.zh-CN.md](INSTALL.zh-CN.md) | English: this file

# Installing a build

Three supported ways to get a built image onto a machine, plus the offline fix for
the OOBE loop that Windows 11 sometimes throws at you on first logon.

Read the warning block in the [README](../README.md) first: no full validation, keep
a second computer and a second USB stick, unplug disks you do not need, back up
important data.

Host and target requirements, and the full list of example values you must replace
(device names, volume labels, VNC display numbers, drive letters), are in
[ENVIRONMENTS.md](ENVIRONMENTS.md). In short: build on Linux, install on UEFI
Windows hardware, and never trust a `/dev/nvmeXn1` name from a previous boot —
confirm the target by label or PARTUUID first.

---

## Method 1 — VM with the real disk attached (recommended)

Why: you get WinPE's native `diskpart`, `dism` and `bcdboot` without preparing a USB
stick, and the target disk is the same one the machine will boot from, so there is
nothing to re-flash afterwards.

Requires read/write access to the raw block device, i.e. root or a permissive device
node:

```bash
sudo chmod 666 /dev/nvme0n1        # until next reboot; or add yourself to the disk group
```

### 1. Prepare

* a Windows 11 ISO (any language/edition you want to install),
* the built image split for FAT32: `install.swm` + `install2.swm`, each under 4 GiB,
  packed into a small disk image:

```bash
truncate -s 7G media.img
printf 'label: dos\n2048,,c,*\n' | sfdisk -q media.img
mkfs.vfat -F 32 -n WINMEDIA --offset 2048 media.img
mcopy -i media.img@@1M install.swm ::
mcopy -i media.img@@1M install2.swm ::
```

### 2. Boot the VM with the target disk attached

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
  -vga std -display vnc=127.0.0.1:5972 \   # display number; real port = 5900+5972
  -qmp unix:qmp.sock,server=on,wait=off -boot order=d,menu=on
```

**Press a key when you see "Press any key to boot from CD"** — otherwise the firmware
falls through to the (possibly broken) disk and you get
`\Windows\system32\winload.efi 0xc000000f`.

### 3. Inside WinPE (`Shift+F10` opens a console)

```cmd
diskpart
list disk                      :: confirm the size of the target disk
select disk 0
list partition
select partition 3             :: the NTFS partition you want to replace
format quick fs=ntfs label=WIN11
select partition 1
assign letter=S                :: the EFI system partition
list volume                    :: find the WINMEDIA disk's letter, say M:
exit

dism /Apply-Image /ImageFile:M:\install.swm /SWMFile:"M:\install*.swm" /Index:1 /ApplyDir:C:\
```

> `format` deletes only that one partition. Do **not** `clean` the whole disk unless
> you intend to destroy every partition on it.

### 4. Write the boot files

```cmd
bcdboot C:\Windows /s S: /f UEFI /l en-us
bcdedit /store S:\EFI\Microsoft\Boot\BCD /enum     :: {default} must point to partition=C:
```

Shut the VM down (`-no-shutdown` keeps QEMU alive, close it afterwards) and boot the
machine from its internal disk.

---

## Method 2 — USB media (FAT32 + split WIM)

The tree is a normal extracted ISO tree, except `sources/install.wim` is replaced by
`install.swm` + `install2.swm`:

```bash
wimlib-imagex split sources/install.wim sources/install.swm 3800
rm sources/install.wim
```

Every file must stay below 4 GiB. Format the stick FAT32, copy the whole tree, boot
the machine from it, and continue with the `diskpart` / `DISM` / `bcdboot` steps from
Method 1 (drive letters differ).

> A cheap stick can corrupt a multi-GB file without any error at write time. Verify
> by reading it back (`sha256sum` on host vs. on the stick) before you rely on it.

---

## Method 3 — Plain ISO

Only for builds you verified yourself. The ISO container has been the most
troublesome part of this project — see [PITFALLS.md](PITFALLS.md).

---

## When first logon loops {#when-first-logon-loops}

Symptom: after a successful install the machine shows

* "The computer restarted unexpectedly or encountered an unexpected error.
  Windows installation cannot proceed." — usually the **installer media** still being
  plugged in and taking boot priority; unplug it and boot from the internal disk, or
* "Why did my PC restart?" / "为什么我的电脑重启了" with a **Next** button that loops
  back to the same page regardless of network state.

The second one is OOBE's online update check failing (`msoobe.exe` → `WU ZDP Search`
→ `hr=0x8000FFFF`). Fix it from another Linux machine with the target disk plugged in
(or from `Shift+F10` on the stuck machine).

### Offline patch (from Linux, target disk not mounted by Windows)

```bash
sudo ./bin/patch-oobe-offline.sh /dev/nvme0n1p3
```

It will:

1. rename `Windows\System32\oobe\{windeploy,oobeldr,msoobe}.exe` to `*.disabled`
   so the OOBE chain cannot start again,
2. set `SYSTEM\Setup`: `CmdLine=""`, `OOBEInProgress=0`, `SetupType=0`,
   `SystemSetupInProgress=0`, `SetupPhase=0`, `ChildCompletion\*` all zero,
3. set `SOFTWARE\...\OOBE\BypassNRO=1`,
4. configure auto-logon for a local account,
5. enable and unlock the built-in `Administrator` with a blank password (via
   `chntpw`), and delete the hive transaction logs so the edits are not replayed away.

Then reboot: the machine logs straight into the desktop. Create your own account and
change the password afterwards:

```cmd
net user <name> <password> /add
net localgroup administrators <name> /add
```

### Doing it by hand (from the stuck machine, `Shift+F10`)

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

### Undoing the patch

Rename the `.disabled` files back and set `SetupType=2`, `OOBEInProgress=1`,
`CmdLine=oobe\windeploy.exe` if you want OOBE to run again. A fresh reinstall is
usually simpler.

---

## After the install

* Create a normal account; do not keep using the blank-password Administrator.
* Install the GPU driver from the vendor (Windows Update's version is often old).
* Check that the build is actually slim:

```powershell
(Get-AppxPackage).Count
Test-Path 'C:\Program Files (x86)\Microsoft\Edge'          # should be False
Test-Path 'C:\Program Files (x86)\Microsoft\EdgeWebView'   # should be True
```

* If a bundled app you wanted is gone, reinstall it from the Store or `winget`.

---

## Boot menu (GRUB) on a dual-boot machine

Windows writes its own UEFI boot entry; if GRUB is your main menu, add a chainload
entry to `/boot/grub/custom.cfg` (UUID is the Windows EFI partition, from `lsblk -no UUID`):

```
menuentry "Windows 11" --class windows --class os {
    insmod part_gpt
    insmod fat
    insmod chain
    search --no-floppy --fs-uuid --set=root XXXX-XXXX
    chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}
```

then `sudo update-grub`.
