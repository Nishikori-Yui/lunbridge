# Deployment

These instructions use Ubuntu/Debian package names on a Linux gateway. The gateway needs Bash 4 or later, systemd, a USB Device Controller (UDC), ConfigFS Mass Storage support, and enough local storage for the staging image. Connect the USB host to a port that supports Device Mode and keep administration on a separate network connection.

For a shorter Chinese guide, see [中文部署说明](deployment.zh-CN.md).

## Install dependencies

```bash
sudo apt-get update
sudo apt-get install --yes git exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
```

Use rsync 3.2 or later on both gateway and server. The server also needs SSH and GNU coreutils with `sync -f`; see [storage server setup](server-setup.md). open-iscsi is needed only for the optional iSCSI backend.

Check USB support using the [environment discovery guide](environment-discovery.md). If ConfigFS is unavailable, check the kernel configuration. On kernels providing the gadget modules:

```bash
sudo modprobe libcomposite
sudo modprobe usb_f_mass_storage
mountpoint -q /sys/kernel/config || sudo mount -t configfs none /sys/kernel/config
ls -l /sys/class/udc
ls -la /sys/kernel/config/usb_gadget
```

LunBridge expects ConfigFS to be available when it starts. Arrange any required module loading or ConfigFS mounting at boot using the distribution's normal configuration.

## Install and configure

From the repository root:

```bash
sudo ./scripts/install.sh
sudoedit /etc/lunbridge/lunbridge.conf
```

The installer creates the configuration on first installation and preserves it on later runs. It does not enable or start the service. The configuration is a root-owned shell fragment; use assignments as shown in the [example](../config/lunbridge.conf.example).

Set the local backend and export destination:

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

Replace the SSH account, host, identity path, port, and destination with your settings. `STORAGE_SSH_HOST` may be an SSH host alias. Commands run as root, so SSH uses root's client configuration and accessible identities. Set the port explicitly if it differs from 22.

Test non-interactive access from that same root context:

```bash
sudo ssh -o BatchMode=yes -p 22 -i /path/to/export-key user@storage.example \
    'rsync --version && test -d /srv/lunbridge-export && test -w /srv/lunbridge-export'
```

Set `EXPORT_DELETE_AFTER_SYNC=yes` to remove source files after a successful verified export.

Leave `USB_UDC` empty if exactly one UDC exists; otherwise select the controller by name. If an existing service owns the UDC, set `ORIGINAL_GADGET_SERVICE` to its unit name and rerun the installer. LunBridge can stop and restore that service. Other gadgets require their application's own stop procedure.

## Create a staging image

Choose a capacity that fits the gateway and leaves space for the operating system. This example creates an 80 GiB image:

```bash
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
```

The helper reserves space in a new regular file, writes a GPT partition table, and formats one exFAT partition. It refuses to overwrite an existing path. `BACKING_FILE` must refer to the resulting image.

LunBridge uses one loop mapping with partition scanning. Mounting the image or creating another mapping while USB owns it can corrupt the filesystem.

## Start and validate USB

```bash
sudo systemctl start lunbridge.service
sudo lunbridge status
```

Connect the host with a data-capable USB cable. `gadget=ready` means the UDC is bound; `gadget=active` means LunBridge has observed an addressed or configured USB state. Check the controller's actual negotiated speed:

```bash
cat /sys/class/udc/*/current_speed
```

Use disposable files to test recognition, read/write, export, and reconnect behavior before using the gateway for important files. `USB_MAX_SPEED` is a requested limit; the host, cable, port, and controller determine the actual speed.

After validation, enable startup at boot:

```bash
sudo systemctl enable lunbridge.service
```

For an image on a separate filesystem, add a mount dependency with `sudo systemctl edit lunbridge.service`. For example, if the image is under `/srv/lunbridge`:

```ini
[Unit]
RequiresMountsFor=/srv/lunbridge
```

Apply the change with `sudo systemctl daemon-reload`.

## Monitor transfers

```bash
sudo lunbridge monitor
```

The terminal display updates one line every second. Rates use the active block device's cumulative sector counters and the actual elapsed sampling time. The write total starts when monitoring starts and includes filesystem I/O; it is not the total size of exported files. Ctrl+C stops monitoring without changing the gadget. Redirected output uses separate lines.

## Export a completed batch

Wait for the USB host's copy task to finish, then run:

```bash
sudo lunbridge export
```

The cable can remain connected. Export holds a lifecycle lock while it:

1. Waits for the low-I/O gate if USB is bound.
2. Unbinds the UDC, releases the gadget's backing device, and mounts the first partition exclusively.
3. Copies the directory tree over SSH/rsync. Matching file contents are skipped; different contents at the same path are replaced. Destination-only files are retained.
4. Performs a separate checksum verification and syncs the destination filesystem. Transfer or verification failure retains source files.
5. Deletes the regular files recorded for the batch if `EXPORT_DELETE_AFTER_SYNC=yes`, then syncs the source filesystem. Empty source directories remain.
6. Unmounts the source and reconnects USB if it was bound before export. An unmount failure leaves USB disconnected.

Checksum comparison reads file contents on both sides and may take time even when no file needs transferring. Avoid editing the destination tree during export. A source cleanup failure can leave some verified files deleted and others retained; a later export can retry the remaining files.

### Low-I/O settings

| Setting | Default | Meaning |
| --- | --- | --- |
| `EXPORT_IDLE_SECONDS` | `15` | Required consecutive low-I/O time, in 5-second intervals |
| `EXPORT_IDLE_TIMEOUT` | `120` | Maximum wait for the gate; does not limit copy time |
| `EXPORT_IDLE_MAX_BYTES_PER_INTERVAL` | `1048576` | Maximum combined read/write bytes per sampled interval |

Both ends of a qualifying sample must have zero pending I/O. Activity resets the low-I/O timer; cumulative byte counters do not need to be zero. Counter resets or invalid samples abort the operation.

Low I/O cannot prove that the host has flushed its caches. Finish the host task before export; use safe eject when available. The separate `wait-idle` command only checks the gate. `disconnect` checks the gate and releases USB; `reconnect` binds it again without mounting or exporting files.

## Stop and restore

```bash
sudo systemctl stop lunbridge.service
```

The service removes the gadget and releases the backend. If the configured original gadget service was active before LunBridge took over, it is restored.

For an instance started directly with `lunbridge start`, run `sudo lunbridge stop` followed by `sudo lunbridge detach`. `sudo lunbridge restore` explicitly starts the configured original service even if it was not active before the switch.

## Optional iSCSI backend

Follow [storage server setup](server-setup.md#optional-direct-iscsi-backend) to provision a dedicated LUN. Stop LunBridge and detach the current backend before changing the configuration:

```bash
sudo apt-get install --yes open-iscsi
sudo modprobe iscsi_tcp
```

Set `LUNBRIDGE_BACKEND=iscsi`, `ISCSI_PORTAL`, `ISCSI_TARGET_IQN`, and the numeric `ISCSI_LUN` from the server. Configure `ISCSI_USERNAME` and `ISCSI_PASSWORD` only if the target requires CHAP. See [optional kernel modules](optional-iscsi-modules.md) if `iscsi_tcp` is unavailable.

The LUN must already contain a partition table and an exFAT partition before USB use. The [server guide](server-setup.md#initialize-the-new-lun) includes initialization commands for a new zvol.

## Tests

From the repository root on Linux:

```bash
bash tests/smoke.sh
bash tests/install.sh
bash tests/export.sh
sudo bash tests/local-image.sh
```

The installer test uses temporary paths and a mock systemctl. Export tests use disposable files and mock SSH. The root-only image test creates a temporary 128 MiB image and exercises real loop, exFAT mount, checksum, and cleanup operations with simulated ConfigFS attributes. Physical USB compatibility requires a separate host test.

## Capacity and maintenance

Deleting source files frees space inside the image. The image remains allocated on the gateway's host filesystem. Its filesystem capacity is slightly smaller than the configured image size because of partition and filesystem metadata.

To change capacity, export and verify any existing files first, then create a new image at a different path and switch `BACKING_FILE` while the old backend is stopped and detached. Extending the image file alone does not resize its partition or filesystem.

## Uninstall

```bash
sudo ./scripts/uninstall.sh
```

The uninstaller attempts to stop LunBridge and detach its backend, then removes its executables and systemd unit. Configuration, images, and exported files are retained. Check for remaining mounts or loop mappings before manually removing an image.
