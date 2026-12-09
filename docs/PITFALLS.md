> 中文：[PITFALLS.zh-CN.md](PITFALLS.zh-CN.md) | English: this file

# Pitfalls we actually hit (and how to avoid them)

Everything below cost real hours. They are listed in the order you are likely to
meet them.

## Toolchain

**`wimlib-imagex mount --readonly` does not exist.**
Plain `wimlib-imagex mount WIM INDEX DIR` already mounts read-only. Only
`mount` *without* that intent lets you write, and then you must finish with
`unmount --commit` or the changes are gone.

**`wimlib-imagex update --command-file=file` is not supported.**
Feed the command list on stdin instead.

**Only `genisoimage` writes UDF on Debian/Ubuntu.**
`xorriso -as mkisofs -udf` fails with `Unsupported option '-udf'` — Debian's
xorriso is built without UDF support. Use:

```
genisoimage -udf -allow-limited-size -iso-level 3 -J -joliet-long \
  -b boot/etfsboot.com -no-emul-boot -boot-load-size 8 -boot-info-table \
  -eltorito-alt-boot -e efi/microsoft/boot/efisys_noprompt.bin -no-emul-boot \
  -o out.iso tree/
```

**Never wipe a disk by DiskID in an answer file.**
A `<DiskConfiguration>` block with `<WillWipeDisk>true</WillWipeDisk>` on
`DiskID 0` is both fragile and dangerous: on a machine with several disks you can
wipe the wrong one, and in our test VMs Setup failed with
`CSetupPlatform::PerformDiskProvisioning: Failed to perform disk provisioning
(0x80004005)`, fell back to the interactive partition page, and then OOBE died
with *"Windows could not complete the installation"* on both the slim and the
official ISO. Use
`<InstallToAvailablePartition>true</InstallToAvailablePartition>` instead and let
Setup create the EFI/MSR/Primary layout. Keep data / measurement disks detached
during install, or make sure their free space is too small for Windows to pick.

**`-allow-limited-size` truncates file sizes to 32 bits -- do not use it.**
We shipped four images that were recorded with a 7,388,629,479-byte `install.wim`
shown as 3,093,662,183 bytes (= size - 2^32). `wimlib verify` passed, the ISO
booted, Setup reached the disk page -- and then hung with no input response,
because it was reading a truncated WIM. The size field in the ISO9660 descriptor
is 32-bit; `-allow-limited-size` lets the write succeed but records garbage.
**Fix: split the WIM** (`wimlib-imagex split install.wim install.swm 3800`) and
ship `install.swm` + `install2.swm`, each under 4 GiB. Setup reads split WIMs
natively. Always cross-check the recorded size against the real file:

```
xorriso -indev out.iso -find /sources -name 'install*.wim' -exec lsdl
stat -c %s tree/sources/install.wim
```

**`genisoimage -udf` produces UDF 1.02 (`NSR02`).**
Fine for optical media and for VMs. **Not fine for a USB stick**: Windows'
removable-media UDF driver only accepts UDF 2.01+ (`NSR03`), so a dd'ed ISO
shows up as "unrecognized file system". For USB, use FAT32 + split WIM instead.

**Unpacked-by-dpkg tools need `LD_LIBRARY_PATH`.**
QEMU pulls `libpmem`, `libslirp`, `libaio`, `librdmacm`, `libfdt`; swtpm puts
`libswtpm_libtpms.so` in its own subdirectory. `env.sh` handles both.

**QEMU from `dpkg-deb -x` cannot find its ROMs.**
It fails with `failed to find romfile "vgabios-stdvga.bin"`. Copy `seabios/*.bin`
and `vgabios/*.bin` into `share/qemu/` (bootstrap does this) and pass `-L`.

**`-device e1000e` needs `romfile=` when the option ROM is missing.**
`-device e1000e,netdev=n0,romfile=` avoids the `efi-e1000e.rom` lookup failure
while keeping networking for the guest.

## VM / Windows 11 setup

**Windows 11 requires TPM 2.0.** QEMU needs `swtpm` plus three arguments:

```
-chardev socket,id=chrtpm,path=swtpm.sock
-tpmdev emulator,id=tpm0,chardev=chrtpm
-device tpm-crb,tpmdev=tpm0
```

**Secure Boot needs the `secboot` OVMF build plus a writable VARS copy.**
`OVMF_CODE_4M.secboot.fd` (read-only) + `OVMF_VARS_4M.ms.fd` copied to a writable
path per VM.

**Do not mount the guest's disk partitions on the host while QEMU has the raw
disk open.** The host's FAT/NTFS cache and the guest's writes fight; we corrupted
an ESP this way and spent an afternoon on `bcdboot` errors. Unmount on the host
before starting the VM.

**Never write NTFS from Linux and then hand it back to Windows.**
`ntfsfix` / `ntfs3 -o force` leaves the dirty flag set; Windows then runs chkdsk
on every boot. If you must inspect, mount **read-only** and reboot Windows
cleanly afterwards.

**Formatting a huge partition with `mkntfs -F` can write hundreds of GB.**
It preallocates `$MFT` and on a 268 GB volume we watched it write ~288 GB and
stall in uninterruptible sleep. Use `mkntfs -F -Q` (quick) for a fresh install
target.

## Getting an image onto a USB stick

**A FAT32 copy of a 7+ GB `install.wim` can end up zero-filled.**
On one cheap stick the file had the right size but every page read back as
`0xFF`, and `mount` reported success. Always verify after copying:

```
sha256sum tree/sources/install.wim  usb/sources/install.wim
```
and re-copy any mismatch. Prefer `-udf`-free FAT32 + `install.swm` parts.

**NTFS USB sticks do not boot on many UEFI firmwares.**
The firmware can only read FAT. A FAT32 stick + split WIM is the portable answer;
`EFI/Boot/bootx64.efi` from the ISO is what the firmware loads.

**`EFI\Boot\bootx64.efi` is the fallback path, not decoration.**
If a stale GRUB/Grub2Win copy sits there, the machine boots the old boot manager
even after a clean Windows install. Compare sizes/hashes against
`EFI\Microsoft\Boot\bootmgfw.efi` when boot behaviour makes no sense.

## BCD (only if you hand-install with wimlib instead of running setup.exe)

`wimlib-imagex apply` unpacks files; it does **not** create BCD, recovery
partitions or OOBE state. If you skip `setup.exe` you must run `bcdboot` from
WinRE afterwards — and a hand-edited BCD built from a stale template yields
`0xc0000024` (object type mismatch) or `0xc000000f` (device not found) forever.

Symptoms and causes seen in the wild:

| Symptom | Cause |
|---|---|
| chkdsk on a non-existent volume every boot | BCD default entry points at a deleted/other partition |
| `0xc0000024` | BCD object references a type that does not match (e.g. stale `{ntldr}`) |
| `0xc000000f` | `device`/`osdevice` GUID no longer matches a present partition |
| `bcdboot` -> `BcdOpenStore failed [c000014a]` | corrupt/zero-length BCD or damaged FAT on the ESP |

## PowerShell on non-English Windows

**Keep `.ps1` files pure ASCII.**
PowerShell 5.1 reads a BOM-less file using the ANSI code page; a UTF-8 Chinese
comment turns into mojibake and can break string parsing ("terminator expected").
If you need Chinese output, build it with `[char]0x5BFC` style escapes or write
to a file as UTF-8 explicitly.

**`Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0` can silently
no-op** on trimmed images (no error, no `sshd.exe`). Verify by checking for
`C:\Program Files\OpenSSH\sshd.exe`, and fall back to the official
PowerShell/Win32-OpenSSH zip + `install-sshd.ps1`.

**QMP keystrokes go through the guest IME.**
On a Chinese Windows, typed Latin text becomes pinyin candidates. Send
`Ctrl+Space` (IME off) and probe with a throwaway token until it really appears —
`vm/qmp.py` does exactly that.

**Offline hive editing: missing `.LOG1/.LOG2` makes the whole extraction fail.**
`wimlib-imagex extract WIM 1 --dest-dir=... 'a' 'b' 'c'` aborts with error 49 if
*any* listed path is absent, and a pristine `install.wim` has no `config\SOFTWARE.LOG1`.
The debloat step then found no hive, edited nothing, and still reported success -- the
resulting ISO looked slimmed but behaved like stock Windows. Use `--nullglob`, verify
the hives exist afterwards, and use `delete --force` for the log files.

**genisoimage's `-udf` writes an incomplete UDF volume.**
Measured on the produced image: sector 20 carries `BEA01` but there is no `NSR0x`
descriptor, while Microsoft's own ISO has `BEA01` at 19 and `NSR02` at 20. A UDF that
stops at BEA01 is not a usable volume; readers that fall back to ISO9660/Joliet (xorriso,
`extract`) still see every file, so checksum verification passes while Windows Setup can
stall reading the medium. Check with:

    for off in 32768 34816; do dd if=x.iso bs=1 skip=$off count=6 2>/dev/null; done

or build without `-udf` (plain ISO9660 level 3) and keep every WIM member under 4 GiB.

**`vm/qmp.py` used to send `;` instead of `:`.**
QEMU qcodes have no entry for punctuation. `type("D:\\sources")` silently produced
`D;\sources`, so every path typed into the guest was wrong and shell diagnostics were
misleading. `scancodes()` now composes Shift+<key> for `: ; " ' @ # $ % ^ & * ( ) _ + =
{ } [ ] | \ / ? . , < > ~ ` backtick.
