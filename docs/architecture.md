# Architecture

LunBridge presents a standard USB Mass Storage device to a USB host. The gateway runs Linux and needs a USB Device Controller (UDC), ConfigFS Mass Storage support, and local storage large enough for a batch.

## Local staging

```text
USB host -> USB Mass Storage gadget -> loop device -> local GPT/exFAT image
```

Host writes stay on the gateway during capture or export. Once the host task finishes, the user runs `lunbridge export`:

```text
Disconnect USB and release backing device
    -> Mount the exFAT partition on the gateway
    -> Copy files over SSH/rsync
    -> Verify destination checksums and sync
    -> Delete verified source files, if enabled
    -> Unmount and reconnect USB, if previously connected
```

The storage server receives ordinary files with the original names and directory structure. It needs SSH, rsync, and a writable destination directory.

## Filesystem ownership

The USB host and gateway take turns accessing the exFAT filesystem. Before mounting it locally, LunBridge unbinds the UDC and confirms that the gadget has released its backing device. USB is reconnected only after the local mount has been removed.

A lifecycle lock prevents overlapping control commands. If transfer or verification fails, source files are retained. If unmounting fails, USB remains disconnected.

Export starts only on request. A low-I/O check delays disconnection during recent block activity, but cannot establish that a host task is complete or its caches have been flushed. See [deployment](deployment.md#export-a-completed-batch) for the gate settings and export sequence.

## Optional iSCSI backend

The iSCSI backend replaces the loop device with a remote LUN attached through open-iscsi. USB writes then depend on the network and storage server. The LUN must have a partition table and an exFAT partition; the export command selects its first partition.

The storage server must not mount or modify the LUN while the gateway or USB host owns it. File export uses the same exclusive mounting and checksum process as local staging. See [storage server setup](server-setup.md#optional-direct-iscsi-backend).

## Runtime components

The CLI manages one ConfigFS gadget with one writable Mass Storage LUN. systemd runs the start and stop commands; there is no persistent LunBridge daemon or background export worker.

An existing device-mode service can be selected with `ORIGINAL_GADGET_SERVICE`. LunBridge stops that service before taking over the UDC and restores it on stop if it was active before the switch. The separate `restore` command explicitly starts the selected service.

Local staging keeps network delays out of host writes. Actual throughput still depends on the USB host, cable, controller, local filesystem, storage device, and export destination.
