# LunBridge

English | [简体中文](README.zh-CN.md)

LunBridge is a lightweight USB storage gateway for Linux devices that support USB Device Mode. It presents a local exFAT disk image through the standard Linux USB Gadget Mass Storage function, then exports completed batches to a storage server over SSH and rsync.

The default backend is a reserved GPT/exFAT image attached through a Linux loop device. The USB host writes to the local image during its task. After the host finishes, `lunbridge export` disconnects USB, mounts the image exclusively, copies the original directory tree to the configured storage server, verifies the destination with checksums, optionally removes verified source files, and reconnects USB. An iSCSI backend is available when a remote block device is preferred.

LunBridge preserves the original file names, contents, and directory structure.

## Use cases

I built LunBridge to move PS5 screenshots and video captures through a Jetson gateway to my own NAS. The PS5 writes to a local virtual USB drive, then a batch export sends the completed files to the NAS.

The same workflow can serve other devices that export files to USB storage. The gateway can use other Linux hardware with USB Device Mode, and the destination can be any NAS or server providing SSH and rsync. Each USB host must support the presented storage device and exFAT filesystem; validate compatibility on the intended equipment.

## Safety model

Only one system may own the exFAT filesystem at a time. While the USB gadget is bound, the gateway does not mount the filesystem. Before export it unbinds USB, verifies that ConfigFS released the backing file, and then mounts the source exclusively. It unmounts before reconnecting USB. The storage server receives ordinary files and never needs to mount the exported exFAT filesystem in local staging mode.

Export is explicit. The low-I/O gate only prevents an immediate disconnect during recent activity; it cannot prove that a USB host has flushed every internal cache. Finish the host task before requesting export. Transfer or checksum failure retains source files. Source deletion occurs only after the complete batch passes destination verification and filesystem synchronization.

## Quick start

Run on an Ubuntu/Debian gateway with ConfigFS Mass Storage support. The example uses an `80G` image; adjust it to available space. See [deployment](docs/deployment.md) for prerequisites and configuration.

```bash
sudo apt-get update
sudo apt-get install --yes git exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
git clone https://github.com/Nishikori-Yui/lunbridge.git
cd lunbridge
sudo ./scripts/install.sh
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
sudoedit /etc/lunbridge/lunbridge.conf
sudo systemctl enable --now lunbridge.service
sudo lunbridge status
```

Set `LUNBRIDGE_BACKEND=file` and `BACKING_FILE` to the image created for this deployment. Set `STORAGE_SSH_HOST`, `STORAGE_SSH_USER`, `STORAGE_SSH_PORT`, `STORAGE_SSH_IDENTITY`, and `STORAGE_DESTINATION` to a writable SSH/rsync destination. Set `EXPORT_DELETE_AFTER_SYNC=yes` only when verified source cleanup is desired.

`lunbridge-create-image` creates and formats only a new regular file and refuses to overwrite an existing path. Choose a capacity that fits the gateway while preserving free space for the operating system.

## Commands

| Command | Purpose |
| --- | --- |
| `lunbridge start` | Attach the backend and start the USB gadget |
| `lunbridge stop` | Remove the gadget and restore the previously active service |
| `lunbridge status` | Show backend and USB state |
| `lunbridge monitor` | Update read/write rates every second |
| `lunbridge export` | Disconnect, copy, verify, optionally clean up sources, and reconnect |
| `lunbridge disconnect` / `reconnect` | Softly disconnect or reconnect USB |
| `lunbridge wait-idle` | Wait for the low-I/O gate without disconnecting |
| `lunbridge attach` / `detach` | Attach or release the backend separately |
| `lunbridge restore` | Remove the gadget and explicitly start the configured original service |
| `lunbridge help` | Show command help |

All commands except `help` require root, for example `sudo lunbridge export`. With systemd enabled, use `systemctl start/stop lunbridge.service` to manage the service; stopping it also releases the backend.

`lunbridge monitor` updates one terminal line with the active block device rate and the write total observed since monitoring started. It does not disconnect USB or change files.

## Documentation

- [Architecture](docs/architecture.md)
- [Deployment](docs/deployment.md)
- [中文部署说明](docs/deployment.zh-CN.md)
- [Storage server setup](docs/server-setup.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Environment discovery template](docs/environment-discovery.md)
- [Optional iSCSI modules](docs/optional-iscsi-modules.md)
- [References](docs/references.md)
- [Example configuration](config/lunbridge.conf.example)

The deployment guide includes test procedures and troubleshooting information.

## License

LunBridge is licensed under the [MIT License](LICENSE). Source and licensing details for optional kernel modules are covered in the [iSCSI module guide](docs/optional-iscsi-modules.md#source-and-licensing).
