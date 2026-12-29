# Environment discovery

Run these checks on the Linux gateway before installation. They establish kernel and hardware capabilities; file transfer and USB host compatibility are checked separately.

## System and management connection

```bash
cat /etc/os-release
uname -a
uname -m
free -h
lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
df -h
ip -br addr
ip route
```

Identify the operating system, kernel, available storage, and interface used for administration. The management connection must remain available when LunBridge changes the USB gadget.

## USB Device Mode

```bash
ls -l /sys/class/udc
cat /sys/class/udc/*/maximum_speed
cat /sys/class/udc/*/current_speed 2>/dev/null || true
cat /sys/class/udc/*/state 2>/dev/null || true
mountpoint /sys/kernel/config
ls -la /sys/kernel/config/usb_gadget
lsmod | grep -E 'libcomposite|usb_f_mass_storage' || true
systemctl list-units --type=service --state=running | grep -Ei 'usb|gadget|device.mode' || true
```

Identify the controller, its maximum speed, existing gadgets, and any service that manages them. Module listings alone are inconclusive when support is built into the kernel. The negotiated speed is meaningful only with a host connected.

## Filesystem and userspace tools

```bash
bash --version
rsync --version
command -v mount findmnt lsblk losetup flock fallocate sfdisk udevadm
command -v mkfs.exfat
command -v mount.exfat-fuse || true
grep -w exfat /proc/filesystems || true
```

LunBridge needs Bash 4 or later and rsync 3.2 or later. Image creation needs an exFAT formatter, loop support, and the tools listed above. Export needs an exFAT mount driver; a kernel module may need loading before it appears in `/proc/filesystems`, or the installed FUSE helper can provide mounting.

## Optional iSCSI

```bash
cat /etc/iscsi/initiatorname.iscsi 2>/dev/null || true
command -v iscsiadm || true
sudo iscsiadm -m session 2>/dev/null || true
```

The server administrator supplies the portal, target IQN, numeric LUN mapping, and authentication requirements. Kernel transport requirements are described in the [module guide](optional-iscsi-modules.md).

## Deployment validation

Validate with a dedicated test image and disposable files:

1. Start and stop the gadget while retaining management access.
2. Check recognition, negotiated USB speed, and host read/write behavior.
3. Export files and compare the resulting names, contents, and directory structure.
4. Test optional source cleanup and reconnect behavior.
5. Measure USB writes and network export separately for the intended workload.

Include kernel version, controller capabilities, and test conditions when reporting a problem. Redact addresses, account names, device identifiers, and credentials from shared logs.
