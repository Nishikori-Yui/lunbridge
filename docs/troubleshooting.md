# Troubleshooting

## No USB Device Controller

```bash
ls -l /sys/class/udc
sudo dmesg | tail -n 100
```

An empty UDC directory means no controller is currently registered for Device Mode. Check the hardware's supported USB port, current role, and kernel configuration. A data-capable cable is required.

## ConfigFS is unavailable

```bash
mountpoint /sys/kernel/config
ls -la /sys/kernel/config/usb_gadget
```

See [deployment prerequisites](deployment.md#install-dependencies) for module loading and mounting ConfigFS. A mounted ConfigFS does not by itself establish that a UDC is available.

## Another gadget owns the controller

```bash
sudo lunbridge status
ls -la /sys/kernel/config/usb_gadget
```

Identify the application or service that owns the existing gadget. Set `ORIGINAL_GADGET_SERVICE` when LunBridge should manage that service's handover, then rerun the installer. Otherwise stop the owning application using its normal procedure.

## The original gadget did not return

```bash
sudo lunbridge restore
ORIGINAL_SERVICE='existing-gadget.service'
sudo systemctl status "$ORIGINAL_SERVICE" --no-pager
```

Replace the service name with the one configured in `ORIGINAL_GADGET_SERVICE`. Normal stop restores it only if it was active before LunBridge took over; `restore` explicitly starts it.

## The staging image is unavailable

```bash
sudo lunbridge status
findmnt --verify
sudo losetup -j /var/lib/lunbridge/storage.img
df -h /var/lib/lunbridge
```

Check `BACKING_FILE` and the filesystem containing it. The service does not create or format a missing image. Preserve an existing image that contains files; use [the image creation procedure](deployment.md#create-a-staging-image) only for a new path.

## Transfers appear paused

`sudo lunbridge monitor` reports completed block I/O on the active backend. Zero samples can occur between host write batches. The total starts when monitoring starts and does not measure the size of a host task.

If counters stop advancing while the host reports an active copy, inspect USB state and kernel logs. Export should wait until the host task has finished.

## Export cannot reach the server

Check `STORAGE_SSH_HOST`, `STORAGE_SSH_PORT`, `STORAGE_SSH_IDENTITY`, `STORAGE_SSH_USER`, and `STORAGE_DESTINATION`. SSH runs as root and requires non-interactive authentication. Test with the same account, port, and identity as the export configuration:

```bash
sudo ssh -o BatchMode=yes -p 22 -i /path/to/export-key user@storage.example \
    'rsync --version && test -d /srv/lunbridge-export && test -w /srv/lunbridge-export'
```

The destination needs rsync 3.2 or later and GNU coreutils with `sync -f`. See [server setup](server-setup.md#local-staging-mode).

## Export verification or cleanup failed

Transfer and checksum failures retain source files. Correct connectivity, permissions, destination conflicts, or storage errors, then retry export. Avoid changing destination files during the retry.

If source deletion fails after verification, some verified files may already have been removed. The remaining source files are available for another export. If unmounting fails, resolve the active mount before reconnecting USB.

## The host sees no disk or negotiates a lower speed

```bash
sudo lunbridge status
cat /sys/class/udc/*/state
cat /sys/class/udc/*/current_speed
sudo journalctl -u lunbridge.service -b --no-pager
sudo dmesg | tail -n 100
```

Check the Device Mode port, cable, bound UDC, and host compatibility. `USB_MAX_SPEED` sets a maximum; it does not guarantee that speed. A correctly configured gadget still needs a host-compatible partition table and filesystem.

## Optional iSCSI login fails

```bash
ip route
sudo modprobe iscsi_tcp
sudo iscsiadm -m discovery -t sendtargets -p 'storage.example:3260'
sudo iscsiadm -m session
```

Ask the server administrator to check the portal, target IQN, initiator ACL, LUN mapping, and authentication settings. `ISCSI_LUN` is the numeric mapped LUN, not the LUN's display name. Missing kernel transport modules are covered in the [module guide](optional-iscsi-modules.md).

## Filesystem errors

Stop LunBridge and confirm the UDC is unbound and its backing device released before inspecting the filesystem. Repair tools must run with the filesystem unmounted and exclusively owned by one system. Verify the dedicated image or LUN before using the distribution's exFAT repair tools.
