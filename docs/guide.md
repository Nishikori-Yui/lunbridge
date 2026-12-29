# Deployment and operation

[Project overview](../README.md) | English | [简体中文](guide.zh-CN.md)

This guide covers the default local-staging workflow from installation through export and recovery. For remote block storage, see [optional iSCSI and kernel modules](iscsi.md).

## Contents

- [Requirements and environment checks](#requirements)
- [Install local staging](#installation)
- [Configuration](#configuration)
- [Daily use and service management](#daily-use)
- [Tests and performance checks](#validation)
- [Troubleshooting](#troubleshooting)
- [Update, capacity changes, and uninstall](#maintenance)
- [References](#references)

<a id="requirements"></a>

## Requirements and environment checks

Commands below use Bash and Ubuntu/Debian package names. Adapt package management for other Linux distributions. The gateway needs:

- Bash 4 or later, systemd, standard GNU utilities, and util-linux.
- A USB port and controller supporting Device Mode, ConfigFS, and Mass Storage.
- A kernel exFAT driver or `mount.exfat-fuse`, plus `mkfs.exfat` for image creation.
- Local storage that can reserve the image's capacity and retain operating-system free space.
- rsync 3.2 or later on both gateway and server, SSH access, and GNU coreutils `sync -f` on the server.
- A management network connection that remains available when USB gadgets change.

Use a data-capable cable; SuperSpeed also requires a compatible host port, cable, and controller. Provide the gateway's required power according to its hardware documentation. No particular board, NAS distribution, or USB host is required.

```bash
cat /etc/os-release
uname -a
uname -m
free -h
lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
df -h
ip -br addr
ip route
ls -l /sys/class/udc
cat /sys/class/udc/*/maximum_speed
cat /sys/class/udc/*/current_speed 2>/dev/null || true
cat /sys/class/udc/*/state 2>/dev/null || true
mountpoint /sys/kernel/config
ls -la /sys/kernel/config/usb_gadget
lsmod | grep -E 'libcomposite|usb_f_mass_storage' || true
systemctl list-units --type=service --state=running | grep -Ei 'usb|gadget|device.mode' || true
bash --version
rsync --version
command -v mount findmnt lsblk losetup flock fallocate sfdisk udevadm
command -v mkfs.exfat
command -v mount.exfat-fuse || true
grep -w exfat /proc/filesystems || true
```

Identify existing gadgets and their controlling services before taking over the UDC. Built-in kernel support may not appear in `lsmod`; an exFAT module may not appear in `/proc/filesystems` until loaded. Maximum USB speed is a capability; current speed is meaningful with a host connected. Redact private addresses and identifiers when sharing these results.

<a id="installation"></a>

## Install local staging

<a id="server-directory"></a>

### Prepare the storage server

Run this section manually on the storage server. Choose an existing SSH account and a new or administrator-approved destination directory; replace `user` and the path with your values. The account needs a login shell, rsync, and write access.

```bash
sudo apt-get update
sudo apt-get install --yes openssh-server rsync coreutils
sudo systemctl enable --now ssh
EXPORT_USER='user'
EXPORT_DIRECTORY='/srv/lunbridge-export'
id "$EXPORT_USER"
sudo install -d -m 0755 -o "$EXPORT_USER" -g "$(id -gn "$EXPORT_USER")" "$EXPORT_DIRECTORY"
```

Provision non-interactive SSH authentication through the administrator's normal procedure. The project does not create or distribute SSH credentials. Exported files appear under `EXPORT_DIRECTORY` with their original relative paths. Avoid changing that tree during an export.

<a id="gateway-install"></a>

### Install on the gateway

```bash
sudo apt-get update
sudo apt-get install --yes git exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
git clone https://github.com/Nishikori-Yui/lunbridge.git
cd lunbridge
sudo ./scripts/install.sh
```

The installer places `lunbridge` and `lunbridge-create-image` in `/usr/local/sbin`, installs `lunbridge.service`, and creates `/etc/lunbridge/lunbridge.conf` on first use. It preserves an existing configuration and does not enable or start the service. The [example configuration](../config/lunbridge.conf.example) is also installed as `/etc/lunbridge/lunbridge.conf.example`.

If the kernel supplies gadget support as modules, load it and ensure ConfigFS is mounted:

```bash
sudo modprobe libcomposite
sudo modprobe usb_f_mass_storage
mountpoint -q /sys/kernel/config || sudo mount -t configfs none /sys/kernel/config
ls -l /sys/class/udc
ls -la /sys/kernel/config/usb_gadget
```

Arrange any required module loading and ConfigFS mounting at boot using the distribution's normal configuration. LunBridge expects ConfigFS to be available before startup.

<a id="staging-image"></a>

### Create the staging image

Choose an image capacity that fits the backing filesystem while leaving operating-system headroom. `80G` below is an example of 80 GiB, not a hardware requirement.

```bash
df -h /var/lib/lunbridge
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
```

The helper reserves a new regular file, creates a GPT partition table, and formats one exFAT partition. It refuses to overwrite an existing path and does not select or format a system disk. The compatibility helper `scripts/create-local-poc.sh` creates the same layout with a default 2 GiB image.

Do not mount the active image or create another loop mapping while USB owns it. For a missing production image, investigate the path or mount first; the service does not silently recreate it.

<a id="configuration"></a>

## Configuration

Edit the root-owned configuration file on the gateway. It is sourced as a shell fragment, so use quoted assignments and keep it writable only by administrators.

```bash
sudoedit /etc/lunbridge/lunbridge.conf
```

A typical local-staging configuration is:

```bash
LUNBRIDGE_BACKEND="file"
BACKING_FILE="/var/lib/lunbridge/storage.img"
STORAGE_SSH_HOST="storage.example"
STORAGE_SSH_USER="user"
STORAGE_SSH_PORT="22"
STORAGE_SSH_IDENTITY="/path/to/export-key"
STORAGE_DESTINATION="/srv/lunbridge-export"
EXPORT_DELETE_AFTER_SYNC="no"
```

Set `EXPORT_DELETE_AFTER_SYNC=yes` if the verified batch should be removed from the source. The default is `no`.

SSH runs as root under both `sudo lunbridge` and systemd. A host alias must therefore be available in root's SSH client configuration, and the selected identity must be accessible in that context. Leave `STORAGE_SSH_USER` or `STORAGE_SSH_IDENTITY` empty to use SSH's configured account or identities. The CLI explicitly passes `STORAGE_SSH_PORT`, whose default is 22.

Test from the gateway using the same identity, account, port, and directory as the configuration:

```bash
sudo ssh -o BatchMode=yes -p 22 -i /path/to/export-key -l user storage.example \
    'rsync --version && test -d /srv/lunbridge-export && test -w /srv/lunbridge-export'
```

<a id="configuration-reference"></a>

### Configuration reference

| Setting | Default | Meaning |
| --- | --- | --- |
| `LUNBRIDGE_BACKEND` | `file` | `file` for a local image; `iscsi` for a dedicated remote LUN |
| `BACKING_FILE` | `/var/lib/lunbridge/storage.img` | Absolute local image path |
| `STORAGE_SSH_HOST` | Empty | Export server address or root-accessible SSH alias |
| `STORAGE_SSH_USER` | Empty | SSH account; empty uses SSH defaults |
| `STORAGE_SSH_PORT` | `22` | Export SSH port |
| `STORAGE_SSH_IDENTITY` | Empty | Identity file path; empty uses SSH defaults |
| `STORAGE_DESTINATION` | `/srv/lunbridge-export` | Absolute destination directory |
| `EXPORT_MOUNTPOINT` | `/mnt/lunbridge-export` | Dedicated local mountpoint during export |
| `EXPORT_DELETE_AFTER_SYNC` | `no` | `yes` deletes verified regular source files after the whole batch passes |
| `EXPORT_IDLE_SECONDS` | `15` | Consecutive qualifying low-I/O time, a positive multiple of 5 |
| `EXPORT_IDLE_TIMEOUT` | `120` | Gate wait limit; a multiple of 5 at least as large as `EXPORT_IDLE_SECONDS` |
| `EXPORT_IDLE_MAX_BYTES_PER_INTERVAL` | `1048576` | Maximum combined read/write bytes per 5-second sampling interval |
| `USB_GADGET_NAME` | `lunbridge` | ConfigFS instance name |
| `USB_UDC` | Empty | Controller name; auto-selected only when exactly one exists |
| `USB_MAX_SPEED` | `super-speed` | Requested maximum USB speed |
| `USB_ID_VENDOR` / `USB_ID_PRODUCT` | `0x1d6b` / `0x0104` | Gadget descriptor IDs; configure identifiers appropriate for the deployment |
| `USB_MANUFACTURER` | `LunBridge` | USB manufacturer string |
| `USB_PRODUCT` | `LunBridge USB Storage` | USB product string |
| `USB_SERIAL` | `lunbridge` | USB serial string; select a stable distinct value when using several gateways |
| `ORIGINAL_GADGET_SERVICE` | Empty | Existing `.service` unit to stop and restore around UDC handover |
| `ISCSI_PORTAL` | Empty; example file uses `192.0.2.10:3260` | Numeric target address and port; iSCSI only |
| `ISCSI_TARGET_IQN` | Empty; example file uses `iqn.2026-01.example:lunbridge` | Target IQN; iSCSI only |
| `ISCSI_LUN` | `0` | Numeric LUN mapped to the gateway initiator |
| `ISCSI_USERNAME` / `ISCSI_PASSWORD` | Empty | Optional CHAP account and secret; leave both empty for ACL-only access |

The `LUNBRIDGE_CONFIG` environment variable selects an alternate configuration for CLI invocations; systemd uses the default path unless its environment is overridden. Existing configurations may retain the five legacy `FNOS_*` export aliases; use `STORAGE_*` for new deployments. Nonempty `STORAGE_*` values take precedence.

If another service owns the UDC, set `ORIGINAL_GADGET_SERVICE` and rerun the installer to generate its ordering drop-in. Other applications' gadgets must be stopped through their own documented procedure.

<a id="daily-use"></a>

## Daily use and service management

<a id="start-and-boot"></a>

### Start and validate USB

After image creation and configuration, start the service on the gateway:

```bash
sudo systemctl start lunbridge.service
sudo lunbridge status
cat /sys/class/udc/*/current_speed
```

Connect the USB host and test with disposable files. `gadget=ready` means the UDC is bound; `gadget=active` indicates an observed addressed or configured USB state. Check recognition, read/write, negotiated speed, export, and reconnection on the actual host. Capability checks alone do not establish compatibility.

Enable boot startup after validation:

```bash
sudo systemctl enable lunbridge.service
sudo systemctl status lunbridge.service --no-pager
sudo journalctl -u lunbridge.service -b --no-pager
```

The unit is `Type=oneshot` with `RemainAfterExit=yes`; an `active (exited)` status is expected. CLI commands write their own progress to the invoking terminal. Service startup and shutdown output is available in the journal.

For a backing image on another filesystem, add its mount dependency with `sudo systemctl edit lunbridge.service`. For example, for an image under `/srv/lunbridge`:

```ini
[Unit]
RequiresMountsFor=/srv/lunbridge
```

```bash
sudo systemctl daemon-reload
```

<a id="monitor"></a>

### Monitor host writes

```bash
sudo lunbridge monitor
```

The terminal updates one line every second. Rates use the selected block device's sector-counter deltas and actual elapsed sample time. `written` starts when monitoring begins, includes filesystem I/O, and is not the size of a complete host task or the sum of source files. `pending` is the sampled in-flight I/O count. Ctrl+C exits without changing USB or files.

The interval is currently fixed at one second and the monitor has no timestamp or interval argument. Redirecting its output produces separate lines rather than terminal-overwrite control sequences. A zero-rate sample can occur between host write batches.

<a id="export"></a>

### Export a completed batch

Finish the host's copy task, then run:

```bash
sudo lunbridge export
```

The cable may remain connected. Export holds the lifecycle lock while it:

1. Checks the configured backend and waits for the low-I/O gate if USB is bound.
2. Unbinds USB and confirms the gadget released the backing device.
3. Mounts the backend's first partition exclusively, read-only unless source deletion is enabled.
4. Uses checksum-based rsync copying. Same-path equal contents are skipped; different contents are replaced by the source. Destination-only files are retained.
5. Runs a separate checksum verification and syncs the destination filesystem.
6. If enabled, deletes the regular source files recorded for the batch and syncs the source. Empty directories remain.
7. Unmounts the source and reconnects USB only if it was bound before export.

Content comparison reads both sides and can take time even when no files need transferring. Type conflicts or filesystem errors may abort the export. Keep the destination tree unchanged during copying and verification.

Transfer or verification failure preserves sources. If verified-source cleanup fails, some files may already have been removed; retrying exports the remaining files and skips equal destination content. An unmount failure leaves USB disconnected until the active mount is resolved.

<a id="low-io"></a>

### Low-I/O gate

The gate samples every five seconds. A qualifying interval has no more than `EXPORT_IDLE_MAX_BYTES_PER_INTERVAL` combined read/write bytes and zero pending I/O at both sampled endpoints. Activity resets the low-I/O timer. The default requires three qualifying intervals (15 seconds), with a 120-second gate timeout; the timeout does not limit export duration.

Counters are cumulative; their totals do not need to become zero. Invalid samples or counter resets abort the gate. A successful gate does not prove host-cache flush. `wait-idle` only checks the gate, while `disconnect` checks it and releases USB. Neither starts export automatically.

<a id="stop-restore"></a>

### Stop and restore the original gadget

```bash
sudo systemctl stop lunbridge.service
```

The service removes the gadget and detaches the backend. If `ORIGINAL_GADGET_SERVICE` was active before the handover, it is restored. For an instance started directly with `lunbridge start`, use:

```bash
sudo lunbridge stop
sudo lunbridge detach
```

`sudo lunbridge restore` removes the LunBridge gadget and explicitly starts the configured original service, even if it was not active before handover. It does not detach the backend; run `detach` separately when needed. Avoid mixing direct CLI lifecycle commands and systemd control for the same instance; CLI operations do not update systemd's recorded active state.

<a id="validation"></a>

## Tests and performance checks

Run the repository checks from its root directory:

```bash
bash tests/smoke.sh
bash tests/install.sh
bash tests/export.sh
sudo bash tests/local-image.sh
```

`smoke.sh` checks syntax and key files. `install.sh` uses disposable paths and mock systemctl to check installation and configuration retention. `export.sh` requires Linux and exercises checksum selection, failure retention, deletion, low-I/O gating, and lifecycle behavior with mock SSH and USB attributes. `local-image.sh` is a root-only Linux test using a new 128 MiB image with real loop, partition, exFAT mount, and sync operations; USB and SSH are simulated.

Physical validation should cover host recognition, writing screenshots or video, read-back integrity, negotiated USB speed, reconnect behavior, and verified export with optional cleanup. These tests do not establish compatibility for every USB host.

Measure stages separately:

| Stage | Measurement |
| --- | --- |
| USB ingestion | Known-size host copy, elapsed wall time, `lunbridge monitor`, and UDC `current_speed` |
| Local or remote storage | `fio` only on a separate disposable test image or test volume, never the active backend or system disk |
| Ethernet | `ethtool` for link speed; iperf3 in both directions |
| File export | rsync transfer statistics and full command duration, including checksum and sync |

For an optional network check, install iperf3 on both systems and ethtool on the gateway. The server administrator starts a one-shot test server:

```bash
iperf3 -s -1
```

On the gateway, select the actual network interface and server address:

```bash
NETWORK_INTERFACE='eth0'
ethtool "$NETWORK_INTERFACE"
iperf3 -c storage.example -t 20
```

Restart `iperf3 -s -1` on the server before testing the reverse direction with `iperf3 -c storage.example -R -t 20`. Keep test traffic within the administrator's network policy.

A 5 Gbps USB link and 1 Gbps Ethernet link are capabilities, not measured file rates. Around 80–110 MB/s is an end-to-end sequential target for a suitable gigabit setup, not a project guarantee. Report measured hardware, cable, workload, and conditions. MB/GB are decimal units; MiB/GiB are binary units, and block-write totals include metadata.

<a id="troubleshooting"></a>

## Troubleshooting

<a id="usb-problems"></a>

### No disk, missing UDC, or a lower USB speed

```bash
sudo lunbridge status
ls -l /sys/class/udc
cat /sys/class/udc/*/state
cat /sys/class/udc/*/current_speed
mountpoint /sys/kernel/config
ls -la /sys/kernel/config/usb_gadget
sudo journalctl -u lunbridge.service -b --no-pager
sudo dmesg | tail -n 100
```

An empty UDC directory means no Device Mode controller is currently registered. Check port role, kernel configuration, hardware support, and cable. ConfigFS being mounted does not establish UDC availability. `USB_MAX_SPEED` sets a limit rather than forcing negotiation. A working gadget still requires a host-compatible partition table and filesystem.

For an occupied controller, identify its owning service or application. Configure `ORIGINAL_GADGET_SERVICE` and rerun the installer when service handover is appropriate; otherwise use the application's stop procedure. Avoid deleting an unknown ConfigFS gadget.

To explicitly restore the original service:

```bash
sudo lunbridge restore
ORIGINAL_SERVICE='existing-gadget.service'
sudo systemctl status "$ORIGINAL_SERVICE" --no-pager
```

<a id="image-problems"></a>

### Missing image or capacity mismatch

```bash
sudo lunbridge status
findmnt --verify
sudo losetup -j /var/lib/lunbridge/storage.img
df -h /var/lib/lunbridge
```

Check `BACKING_FILE` and its containing mount. Preserve an existing image with files. The service never creates a missing image. Image capacity, filesystem capacity, host display units, monitor block writes, and actual file sizes measure different things; account for partition metadata and decimal versus binary units.

<a id="export-problems"></a>

### Paused writes or failed export

Host and filesystem batching can produce zero-rate monitor intervals. If counters remain unchanged while the host still reports an active transfer, inspect USB state and kernel logs. Do not treat an idle interval as task completion.

For SSH failures, test as root with the same host, account, port, and identity configured for export. Confirm the destination is writable, rsync is at least 3.2 on both ends, and the server provides GNU `sync -f`.

Transfer, verification, or destination-sync failures preserve sources. Resolve connectivity, permissions, type conflicts, space exhaustion, or filesystem errors before retrying. A cleanup error can leave a partially removed verified batch. If unmounting fails, resolve the mount before reconnecting; a busy mount can be inspected with:

```bash
findmnt /mnt/lunbridge-export
```

<a id="iscsi-problems"></a>

### iSCSI discovery or login fails

```bash
ip route
sudo modprobe iscsi_tcp
sudo iscsiadm -m discovery -t sendtargets -p '192.0.2.10:3260'
sudo iscsiadm -m session
```

Ask the server administrator to check the portal, Target IQN, initiator ACL, mapped numeric LUN, firewall, and authentication. Confirm `ISCSI_PORTAL` matches the numeric by-path entry and the LUN has an exFAT partition. Use the optional module guide if the transport is missing.

<a id="filesystem-problems"></a>

### Filesystem errors

Stop LunBridge and confirm the UDC is unbound and its backing device released before inspecting the filesystem. Repair tools require an unmounted filesystem with exclusive ownership. Verify the dedicated image or LUN before using the distribution's exFAT repair utilities; do not repair while USB or another system can access it.

<a id="maintenance"></a>

## Update, capacity changes, and uninstall

Finish host tasks and active exports before maintenance. To update from the repository on the gateway:

```bash
sudo systemctl stop lunbridge.service
git pull --ff-only
sudo ./scripts/install.sh
sudo systemctl start lunbridge.service
```

The installer preserves the administrator's configuration. Review changes to the example file and update settings deliberately. If `ORIGINAL_GADGET_SERVICE` changes, rerun the installer to refresh its ordering drop-in.

Deleting exported sources frees space inside the image; the reserved image file remains the same size on the gateway. Filesystem capacity is slightly smaller than image capacity. To change capacity, export and verify existing data, stop and detach the old backend, create a new image at another path, update `BACKING_FILE`, and restart. Extending the file alone does not resize its partition or filesystem. Keep the old image until the migration is verified.

Uninstall from the repository root:

```bash
sudo systemctl stop lunbridge.service
sudo ./scripts/uninstall.sh
```

The uninstaller attempts to stop and detach, disables the unit, and removes the executables, unit, and generated ordering drop-in. It retains configuration, local images, exported files, SSH credentials, and separately installed kernel modules. Inspect remaining mounts and loop mappings before manually deleting any image or data. Confirm the original gadget service has returned when configured.

<a id="references"></a>

## References

Upstream documentation for the interfaces used here:

- [Linux USB Gadget ConfigFS](https://docs.kernel.org/usb/gadget_configfs.html): gadget creation, UDC binding, and unbinding.
- [Linux Mass Storage Gadget](https://docs.kernel.org/usb/mass-storage.html): backing storage and ownership requirements.
- [Linux block statistics](https://docs.kernel.org/block/stat.html): cumulative sector counters, 512-byte sectors, and in-flight I/O.
- [rsync manual](https://download.samba.org/pub/rsync/rsync.html): checksum selection, dry-run comparison, protected arguments, and `--fsync`.
- [util-linux losetup](https://man7.org/linux/man-pages/man8/losetup.8.html): loop mappings and `--nooverlap`.
- [systemd service units](https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html) and [unit dependencies](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html): service lifecycle and mount ordering.
- [exfatprogs](https://github.com/exfatprogs/exfatprogs): exFAT formatting and repair tools.
- [iperf3 documentation](https://software.es.net/iperf/invoking.html): network throughput measurement.

Low-I/O thresholds are deployment settings, not guarantees supplied by USB or exFAT.
