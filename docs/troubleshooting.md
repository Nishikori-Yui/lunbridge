# Troubleshooting

## The UDC is missing

Run ls -l /sys/class/udc. A missing UDC means the kernel or hardware is not currently in USB Device Mode. Check the platform's documented device-mode configuration and kernel logs before changing it.

## A gadget already exists

Run sudo lunbridge status and inspect /sys/kernel/config/usb_gadget. Stop the existing LunBridge instance first. If another application owns a gadget, use that application's documented recovery procedure; do not remove an unknown ConfigFS gadget by hand.

## The original gadget did not return

    sudo lunbridge restore
    sudo systemctl status <original-device-mode-service> --no-pager

Set ORIGINAL_GADGET_SERVICE to the service used by the deployment before switching to LunBridge.

## The local staging image is unavailable

    sudo lunbridge status
    findmnt --verify
    losetup -j /path/to/storage.img
    df -h /path/to

The installer and service do not create or format a missing image. Create only a new pathname with sudo lunbridge-create-image /absolute/path/storage.img <capacity>, then set BACKING_FILE to it. Never run the creator against an existing image. If an image already contains files, preserve it and export it before any capacity migration.

## Local copy appears paused

The host and filesystem may batch writes. sudo lunbridge monitor samples the active loop device and updates one terminal line; it reports completed block writes, not the host application's percentage. If total bytes stop increasing for a sustained interval, inspect USB state, filesystem availability, and kernel logs. Do not start export until the host task is finished.

## Export cannot reach the storage server

Check STORAGE_SSH_HOST, STORAGE_SSH_PORT, STORAGE_SSH_IDENTITY, STORAGE_SSH_USER, STORAGE_DESTINATION, SSH authentication, write permissions, and remote rsync installation. Test with a harmless command before exporting:

    ssh -i /path/to/identity -p <port> <user>@<host> 'mkdir -p /path/to/destination && test -w /path/to/destination'

## Optional iSCSI discovery or login fails

    ip route
    iscsiadm -m discovery -t sendtargets -p '<server>:3260'
    sudo iscsiadm -m session

The storage administrator should check the target, ACL, portal, firewall, and LUN mapping. Verify the exact block device before exposing it through USB.

## The host sees no disk

    sudo lunbridge status
    sudo journalctl -u lunbridge.service -b --no-pager
    sudo dmesg | tail -100

Confirm a data-capable cable, a USB Device Mode capable port, a bound UDC, and the selected host's compatibility. Physical host behavior must be tested separately from kernel capability checks.

## The filesystem is corrupt

Disconnect the USB host, stop LunBridge, and mount the filesystem on exactly one system for repair. Never mount the same exFAT filesystem on the server while USB can still write through the gadget. Use the normal exFAT repair tools for the distribution after confirming the correct dedicated image or block device.
