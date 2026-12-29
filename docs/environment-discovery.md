# Environment discovery

Use this checklist before each deployment. Keep machine-specific results in a private operations note; do not commit private addresses, usernames, serial numbers, MAC addresses, credentials, vendor source archives, or storage layouts.

## Gateway

    cat /etc/os-release
    uname -a
    uname -m
    free -h
    lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
    df -h
    ip -br addr
    ip route

Record the operating system, architecture, kernel release, memory, storage, management interface, and route used for administration. Confirm that management access uses an independent path before changing USB Device Mode.

## USB Device Mode

    ls -l /sys/class/udc
    cat /sys/class/udc/*/maximum_speed
    cat /sys/class/udc/*/current_speed 2>/dev/null || true
    cat /sys/class/udc/*/state 2>/dev/null || true
    mountpoint /sys/kernel/config
    ls -la /sys/kernel/config/usb_gadget
    lsmod | grep -E 'libcomposite|usb_f_mass_storage' || true
    systemctl list-units --type=service --state=running | grep -Ei 'usb|gadget|device.mode' || true

Identify the UDC, maximum speed, existing ConfigFS gadgets, and service that owns them. Record how to restore that service. Do not remove an unknown gadget.

## Required tools

    command -v bash mount findmnt lsblk losetup rsync ssh flock
    command -v mkfs.exfat mount.exfat-fuse || true
    grep -qw exfat /proc/filesystems || true

Local mode needs an exFAT formatter and mount helper, loop-device support, SSH, rsync, and util-linux. iSCSI additionally needs open-iscsi and a matching iscsi_tcp transport.

## Optional iSCSI

    cat /etc/iscsi/initiatorname.iscsi 2>/dev/null || true
    iscsiadm -m session 2>/dev/null || true
    ls /sys/class/scsi_host 2>/dev/null || true

The storage administrator supplies the portal, target IQN, LUN number, access policy, and CHAP requirements. Verify the exact block device before exposing it through USB.

## Validation record

Record deployment-specific results separately from capability checks:

- UDC exists and supports the selected speed.
- ConfigFS Mass Storage can be created and removed without losing management access.
- A disposable local image can be created, exposed, written, disconnected, mounted exclusively, read back, and removed.
- The selected USB Host recognizes the device and reads and writes the expected filesystem.
- Export preserves names, contents, and directory structure.
- Checksum verification, source cleanup, failure retention, and reconnect behavior pass.
- Sustained throughput is measured independently for USB, local storage, network, and server destination.

Do not describe a capability check as proof of host compatibility or data integrity. Keep private test results outside public documentation unless intentionally generalized.
