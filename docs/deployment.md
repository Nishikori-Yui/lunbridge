# Deployment

These instructions target a generic Linux gateway with USB Device Mode. Commands use Ubuntu/Debian package names; adapt package management for other distributions. Review kernel, UDC, filesystem, systemd, and SSH support before installation.

## 1. Install dependencies

    sudo apt-get update
    sudo apt-get install --yes exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod

Local staging uses an exFAT formatter, an exFAT mount driver, loop devices, SSH, rsync, and flock. Install open-iscsi only if selecting the optional iSCSI block backend. The destination server needs SSH, rsync, and coreutils sync.

## 2. Install LunBridge

    sudo ./scripts/install.sh
    sudoedit /etc/lunbridge/lunbridge.conf

Set LUNBRIDGE_BACKEND=file and BACKING_FILE to the path of a new local image. Configure STORAGE_SSH_HOST, STORAGE_SSH_USER, STORAGE_SSH_PORT, STORAGE_SSH_IDENTITY, and STORAGE_DESTINATION for a writable server directory. Set ORIGINAL_GADGET_SERVICE when an existing device-mode service must be restored after LunBridge stops.

Inspect the available UDC:

    ls -l /sys/class/udc
    cat /sys/class/udc/*/maximum_speed

Leave USB_UDC empty if exactly one UDC exists. Select it explicitly when multiple UDCs are available. Identify any existing gadget and its controlling service before starting LunBridge.

## 3. Create a local staging image

Choose a size that fits the gateway and leaves free space for the operating system and other workloads. The helper reserves the image space on the host filesystem, creates a GPT partition table, and formats the new partition as exFAT.

    sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G

The helper refuses to overwrite an existing pathname. It formats only the newly created image file. Set:

    LUNBRIDGE_BACKEND=file
    BACKING_FILE=/var/lib/lunbridge/storage.img

LunBridge attaches the image through a single loop device with partition scanning. Do not create a second loop mapping or mount the image while USB owns it. Changing image capacity requires a verified migration or recreation; extending the file with truncate alone is insufficient.

## 4. Start and validate USB

    sudo lunbridge start
    sudo lunbridge status

Connect the USB Host after status reports gadget=ready or gadget=active. Test device recognition, filesystem read/write, reconnect behavior, and negotiated speed with disposable files. Host application compatibility and throughput require physical testing on the selected equipment.

To stop and restore the original service:

    sudo lunbridge stop
    sudo lunbridge detach
    sudo lunbridge restore

## 5. Boot service and monitoring

After validating the configuration:

    sudo systemctl enable --now lunbridge.service
    sudo systemctl status lunbridge.service --no-pager

The installer preserves an existing administrator configuration unchanged and does not enable or start the service automatically. It uses ORIGINAL_GADGET_SERVICE to create an ordering drop-in. Rerun the installer if that setting changes. If BACKING_FILE resides on a separate filesystem, add an appropriate RequiresMountsFor entry in a systemd drop-in.

Monitor the active device in a terminal:

    sudo lunbridge monitor

It updates one terminal line and reports completed block I/O, not the USB Host application's progress percentage. Its cumulative write total starts when the monitor starts. Ctrl+C exits without changing USB or files.

## 6. Export a completed batch

Export is explicit; LunBridge does not infer task completion or export automatically. Finish the host task before running:

    sudo lunbridge export

The cable can remain connected. The command takes a lifecycle lock, validates the configured backend, and then:

1. Samples cumulative block-sector counters every 5 seconds. Each interval must remain at or below 1 MiB combined read/write delta with no pending I/O at either sampled endpoint, for 15 consecutive seconds. Activity resets the timer. Absolute counters need not be zero. A 120-second timeout or invalid/reset counters abort before disconnecting or deleting files. This timeout applies only to the gate.
2. Unbinds USB, confirms the UDC is empty, and releases the backing device before mounting the source filesystem exclusively on the gateway. The mount is read/write only when source cleanup is enabled.
3. Copies by content checksum. A same-path file with identical content is skipped; different content is replaced by the source file. Destination-only files are retained. Type conflicts fail without recursively removing destination directories.
4. Runs a separate whole-tree checksum verification and flushes the destination filesystem. Any transfer error, verification error, or difference prevents source deletion.
5. If EXPORT_DELETE_AFTER_SYNC=yes, deletes only regular files in the recorded batch manifest and flushes the source. Empty directories remain. Partial cleanup failures leave remaining files available for a later export.
6. Unmounts the source, then reconnects LunBridge if it was bound before export. An unmount failure leaves USB disconnected.

Checksum comparison reads full contents from both sides and can take time even when transfers are skipped. Avoid editing the destination tree during export. A checksum confirms the compared data at that time; it does not protect against later independent changes or storage failure.

The inactivity gate is not proof that the USB Host flushed internal caches. Safe eject on the host remains the strongest option. Use these controls when appropriate:

    sudo lunbridge wait-idle
    sudo lunbridge disconnect
    sudo lunbridge reconnect

## 7. Optional iSCSI backend

Install open-iscsi and configure LUNBRIDGE_BACKEND=iscsi, ISCSI_PORTAL, ISCSI_TARGET_IQN, and ISCSI_LUN. Configure CHAP only if the target requires it. Stop LunBridge and detach the old backend before switching. A dedicated block device must never be mounted or modified by the server while exposed to USB. See docs/server-setup.md for a manually configured LIO target.

## 8. Tests

On Linux with Bash and rsync 3.2 or later:

    bash tests/smoke.sh
    bash tests/install.sh
    bash tests/export.sh
    sudo bash tests/local-image.sh

The behavior suites use disposable temporary paths and a mock SSH transport. The root-only integration suite creates a reserved temporary image, attaches a loop, mounts exFAT, performs a checksum-verified export, checks source deletion and mount guards, and detaches the loop. It simulates ConfigFS UDC attributes and does not test a physical USB Host.

## 9. Capacity and maintenance

The image cannot exceed free space on the filesystem that contains it. Source deletion releases space inside the image, not host filesystem capacity. Keep adequate free space outside the image for system operation. Never silently create or format a missing production image.

Partition resizing is deployment-specific maintenance. Verify adjacency and emptiness, preserve partition starts and identifiers, back up partition metadata and mount configuration, and follow filesystem-specific online/offline resize requirements. No project installer automatically repartitions a disk.

Keep generated images, source archives, compiled modules, credentials, and machine-specific backups outside Git. Preserve unrelated user files and container data during cleanup.

## 10. Uninstall

    sudo ./scripts/uninstall.sh

The uninstaller stops LunBridge and removes its executable and systemd unit. Configuration, local images, and exported files are retained. Confirm the original gadget service has returned before removing any deployment data manually.
