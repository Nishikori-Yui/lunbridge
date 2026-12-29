# Optional iSCSI and kernel modules

[Project overview](../README.md) | English | [简体中文](iscsi.zh-CN.md)

This guide covers the optional remote block backend and its kernel transport. Install LunBridge and configure its USB lifecycle using the [deployment and operation guide](guide.md) first. Local staging does not require this setup.

## Contents

- [Optional iSCSI backend](#iscsi)
- [Optional iSCSI kernel modules](#kernel-modules)
- [iSCSI and module references](#iscsi-references)

<a id="iscsi"></a>

## Optional iSCSI backend

Use this mode when the USB host should write directly to a remote block device. It introduces a network dependency into every host write; local staging remains the default. A dedicated ZFS zvol can be exported through Linux LIO on a mirror, RAIDZ, or other pool layout.

Server steps are performed manually by its administrator. The examples assume an existing, healthy OpenZFS pool and available LIO kernel support on Debian. Install OpenZFS for that kernel through the distribution's supported procedure if it is not already configured. Replace pool names, capacity, IQNs, addresses, and paths. Provision a new dedicated volume; do not reuse a volume containing data.

<a id="iscsi-prepare"></a>

### Prepare the gateway and server

On the gateway, install the initiator and obtain its actual IQN for the server ACL:

```bash
sudo apt-get install --yes open-iscsi
sudo modprobe iscsi_tcp
sudo cat /etc/iscsi/initiatorname.iscsi
```

If `iscsi_tcp` is missing, see the kernel module section below. On the server:

```bash
sudo apt-get update
sudo apt-get install --yes targetcli-fb exfatprogs exfat-fuse fdisk util-linux udev rsync coreutils
sudo zpool list
```

<a id="iscsi-volume"></a>

### Create and format a new zvol

Run this block on the server in Bash. It stops on failure inside a subshell, so an unsuccessful zvol creation cannot fall through to formatting an existing device. `128G` is an example; leave adequate pool capacity for other data. Initialization happens before exporting the target.

```bash
POOL='pool-name'
ZVOL='lunbridge'
ZVOL_SIZE='128G'
ZVOL_DEVICE="/dev/zvol/$POOL/$ZVOL"
(
    set -euo pipefail
    sudo zfs create -V "$ZVOL_SIZE" -b 128K -o volmode=full "$POOL/$ZVOL"
    sudo udevadm settle
    test -b "$ZVOL_DEVICE"
    sudo sfdisk "$ZVOL_DEVICE" <<'PARTITION'
label: gpt
type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
PARTITION
    sudo blockdev --rereadpt "$ZVOL_DEVICE"
    sudo udevadm settle
    ZVOL_PARTITION="$(lsblk -nrpo NAME,TYPE "$ZVOL_DEVICE" | awk '$2 == "part" {print $1; exit}')"
    test -b "$ZVOL_PARTITION"
    sudo mkfs.exfat -n LUNBRIDGE "$ZVOL_PARTITION"
    sudo zfs get volsize,volblocksize,volmode "$POOL/$ZVOL"
    lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS "$ZVOL_DEVICE"
)
```

Continue only if the whole block succeeds. `volmode=full` exposes the zvol's partitions; use the partition reported by `lsblk` rather than guessing a device suffix. LunBridge export uses the first partition, so an unpartitioned whole-device exFAT format is unsuitable for that workflow.

<a id="iscsi-target"></a>

### Create the target, ACL, and LUN mapping

Use an unused Target IQN and backstore name. Set `GATEWAY_INITIATOR_IQN` to the value obtained on the gateway. This baseline allows only the named initiator and does not use CHAP; restrict TCP 3260 to the intended gateway through the server's existing network policy.

```bash
TARGET_IQN='iqn.2026-01.example:lunbridge'
GATEWAY_INITIATOR_IQN='iqn.2026-01.example:gateway'
(
    set -euo pipefail
    sudo targetcli /backstores/block create lunbridge "$ZVOL_DEVICE"
    sudo targetcli /iscsi create "$TARGET_IQN"
    sudo targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute generate_node_acls=0 authentication=0
    sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/luns create /backstores/block/lunbridge lun=0 add_mapped_luns=false
    sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/acls create "$GATEWAY_INITIATOR_IQN" add_mapped_luns=true
    sudo targetcli saveconfig
    sudo targetcli ls
)
```

This creates TPG LUN 0 and explicitly maps the existing LUN to the initiator. Inspect the ACL's mapped LUN before setting the gateway's `ISCSI_LUN=0`; a display name such as `LUN-1` is not its numeric address.

Check the target's portals:

```bash
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/portals ls
sudo ss -ltnp | grep ':3260'
```

targetcli may create a wildcard portal automatically. Keep it if it meets the deployment's access policy. Only if no suitable portal exists, create one on the server's actual address:

```bash
TARGET_LISTEN_ADDRESS='192.0.2.10'
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/portals create "$TARGET_LISTEN_ADDRESS" 3260
sudo targetcli saveconfig
```

When replacing a wildcard portal, delete it before running the create command above. Use the exact address shown by `portals ls`; it may be `0.0.0.0` or an IPv6 wildcard. For an existing IPv4 wildcard:

```bash
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/portals delete 0.0.0.0 3260
```

On Debian, enable the packaged restore service for boot. targetcli changes are already live; restarting or stopping the restore service can disrupt active targets.

```bash
sudo systemctl enable rtslib-fb-targetctl.service
sudo systemctl status rtslib-fb-targetctl.service --no-pager
sudo targetcli ls
```

`targetcli saveconfig` saves the configuration for restoration. The restore service may be inactive if it has not run this boot; that alone does not mean the live target is absent. Verify the distribution's service name, availability of zvol devices during boot, and target restoration before relying on unattended startup.

<a id="iscsi-connect"></a>

### Connect the gateway

Finish the host task, stop the service, and detach the old backend before changing configuration. For a directly started instance, use `lunbridge stop` and `lunbridge detach` instead. On the gateway:

```bash
sudo systemctl stop lunbridge.service
sudoedit /etc/lunbridge/lunbridge.conf
```

Set these values in the file. Use the target's numeric address: the CLI constructs its expected `/dev/disk/by-path/ip-...` entry from `ISCSI_PORTAL`, so a DNS name that resolves to a different path string is unsuitable.

```bash
LUNBRIDGE_BACKEND="iscsi"
ISCSI_PORTAL="192.0.2.10:3260"
ISCSI_TARGET_IQN="iqn.2026-01.example:lunbridge"
ISCSI_LUN="0"
ISCSI_USERNAME=""
ISCSI_PASSWORD=""
```

Keep `STORAGE_*` configured if `lunbridge export` will copy from this LUN to ordinary server files. If the target requires CHAP, the server administrator must configure it and supply matching values for both CHAP fields; keep secrets in the administrator-owned configuration.

```bash
sudo lunbridge attach
sudo lunbridge status
sudo lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS "$(sudo cat /run/lunbridge/backend.device)"
sudo systemctl start lunbridge.service
sudo lunbridge status
```

Inspect the attached device and its partition before starting USB. Leave the storage server's exFAT mount absent while the gateway is logged in. Use the same host validation and explicit export workflow as local staging.

<a id="iscsi-read"></a>

### Read files directly on the server

Prefer `lunbridge export` when ordinary file delivery is sufficient. To inspect a remote LUN directly, finish the host task and stop the gateway service so it removes the gadget and logs out of iSCSI. Confirm on the server that this target has no active initiator session before mounting.

```bash
sudo targetcli sessions
```

Reuse the server-side `ZVOL_DEVICE` from above and set `EXPORT_DIRECTORY` to the directory prepared in the deployment guide. Run the following on the server to select the actual partition, mount it read-only, and copy files without deleting LUN sources:

```bash
READ_MOUNT='/mnt/lunbridge-read'
EXPORT_DIRECTORY='/srv/lunbridge-export'
(
    set -euo pipefail
    ZVOL_PARTITION="$(lsblk -nrpo NAME,TYPE "$ZVOL_DEVICE" | awk '$2 == "part" {print $1; exit}')"
    test -b "$ZVOL_PARTITION"
    test -d "$EXPORT_DIRECTORY"
    if mountpoint -q "$READ_MOUNT"; then
        echo "mountpoint already in use: $READ_MOUNT" >&2
        exit 1
    fi
    sudo mkdir -p "$READ_MOUNT"
    sudo mount.exfat-fuse -o ro,nosuid,nodev,noexec "$ZVOL_PARTITION" "$READ_MOUNT"
    trap 'sudo umount "$READ_MOUNT"' EXIT
    sudo rsync -rltc --fsync -- "$READ_MOUNT/" "$EXPORT_DIRECTORY/"
    sudo sync -f "$EXPORT_DIRECTORY"
    sudo umount "$READ_MOUNT"
    trap - EXIT
)
```

Confirm unmount succeeded before starting the gateway service again. A normal Linux mount can be used instead when the server has a loaded kernel exFAT driver.

<a id="kernel-modules"></a>

## Optional iSCSI kernel modules

Local staging and SSH/rsync export do not require `iscsi_tcp`. When selecting iSCSI, try `sudo modprobe iscsi_tcp` first. If the module is absent, prefer a matching package from the running kernel's distributor. The [build helper](../scripts/build-iscsi-modules.sh) is intended for customized kernels without a suitable package.

<a id="module-build"></a>

### Build requirements and output

The source tree, prepared headers, configuration, generated headers, and `Module.symvers` must match the target kernel. A matching release string is insufficient for ABI compatibility. `modules_prepare` does not generate `Module.symvers`. Obtain these prerequisites from the kernel distributor and use a compatible compiler toolchain on the Linux gateway.

From the repository root:

```bash
sudo apt-get install --yes build-essential libelf-dev kmod
KERNEL_SOURCE='/path/to/extracted/matching-kernel-source'
OUTPUT='/tmp/lunbridge-iscsi-modules'
./scripts/build-iscsi-modules.sh "$KERNEL_SOURCE" "$OUTPUT"
```

The output directory must be new. By default the helper uses `/lib/modules/$(uname -r)/build`. Environment variables `KERNEL_BUILD`, `KERNEL_RELEASE`, and `JOBS` select a build directory, expected release, and parallel job count.

It links these source files into the output directory without modifying the supplied source:

```text
drivers/scsi/scsi_transport_iscsi.c
drivers/scsi/libiscsi.c
drivers/scsi/libiscsi_tcp.c
drivers/scsi/iscsi_tcp.c
drivers/scsi/iscsi_tcp.h
```

The build produces `scsi_transport_iscsi.ko`, `libiscsi.ko`, `libiscsi_tcp.ko`, `iscsi_tcp.ko`, and `SHA256SUMS`. The helper checks the release portion of each module's `vermagic`; the kernel still performs its own validation at load time. Building does not install or load modules.

<a id="module-install"></a>

### Install and maintain modules

Review the output before installation. For a build targeting the running kernel:

```bash
KERNEL_RELEASE="$(uname -r)"
modinfo "$OUTPUT/iscsi_tcp.ko"
sudo install -d -m 0755 "/lib/modules/$KERNEL_RELEASE/extra/lunbridge"
sudo install -m 0644 "$OUTPUT"/*.ko "/lib/modules/$KERNEL_RELEASE/extra/lunbridge/"
sudo depmod -a "$KERNEL_RELEASE"
sudo modprobe iscsi_tcp
```

Follow the kernel distributor's signing procedure when module signature enforcement is enabled. Rebuild against matching sources and headers after a kernel upgrade. Uninstalling LunBridge does not remove these separately installed modules.

The helper is original LunBridge code under the MIT license. Kernel sources are obtained separately; generated modules retain their upstream licensing terms. The repository distributes the helper and instructions, not kernel source archives or compiled modules.

<a id="iscsi-references"></a>

## iSCSI and module references

- [open-iscsi](https://github.com/open-iscsi/open-iscsi): Linux initiator configuration.
- [targetcli-fb](https://github.com/open-iscsi/targetcli-fb) and its [target implementation](https://github.com/open-iscsi/targetcli-fb/blob/master/src/targetcli/ui_target.py): target, ACL, LUN mapping, and portal commands.
- [Debian target restore service](https://sources.debian.org/src/python-rtslib-fb/2.1.76-3/debian/python3-rtslib-fb.rtslib-fb-targetctl.service/): the packaged service for restoring and clearing LIO targets.
- [OpenZFS zfs-create](https://openzfs.github.io/openzfs-docs/man/master/8/zfs-create.8.html) and [properties](https://openzfs.github.io/openzfs-docs/man/master/7/zfsprops.7.html): volume creation and `volmode`.
- [Linux external module guide](https://docs.kernel.org/kbuild/modules.html): prepared build trees and symbol versions.
- [Linux kernel licensing](https://docs.kernel.org/process/license-rules.html): upstream source licensing.
