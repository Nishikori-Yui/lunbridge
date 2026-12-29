# LunBridge

LunBridge is a lightweight USB storage gateway for Linux devices that support USB Device Mode. It presents a local exFAT disk image through the standard Linux USB Gadget Mass Storage function, then exports completed batches to a storage server over SSH and rsync.

The default backend is a reserved GPT/exFAT image attached through a Linux loop device. The USB host writes to the local image during its task. After the host finishes, `lunbridge export` disconnects USB, mounts the image exclusively, copies the original directory tree to the configured storage server, verifies the destination with checksums, optionally removes verified source files, and reconnects USB. An iSCSI backend is available when a remote block device is preferred.

LunBridge keeps the original file names, file contents, and directory structure. It does not classify, rename, transcode, deduplicate, index, or manage media. It has no web interface, database, REST API, or custom storage protocol.

## Safety model

Only one system may own the exFAT filesystem at a time. While the USB gadget is bound, the gateway does not mount the filesystem. Before export it unbinds USB, verifies that ConfigFS released the backing file, and then mounts the source exclusively. It unmounts before reconnecting USB. The storage server receives ordinary files and never needs to mount the exported exFAT filesystem in local staging mode.

Export is explicit. The low-I/O gate only prevents an immediate disconnect during recent activity; it cannot prove that a USB host has flushed every internal cache. Finish the host task before requesting export. Transfer or checksum failure retains source files. Source deletion occurs only after the complete batch passes destination verification and filesystem synchronization.

## Quick start

```bash
sudo apt-get update
sudo apt-get install --yes exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
sudo ./scripts/install.sh
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
sudoedit /etc/lunbridge/lunbridge.conf
sudo systemctl enable --now lunbridge.service
sudo lunbridge status
```

Set `LUNBRIDGE_BACKEND=file` and `BACKING_FILE` to the image created for this deployment. Set `STORAGE_SSH_HOST`, `STORAGE_SSH_USER`, `STORAGE_SSH_PORT`, `STORAGE_SSH_IDENTITY`, and `STORAGE_DESTINATION` to a writable SSH/rsync destination. Set `EXPORT_DELETE_AFTER_SYNC=yes` only when verified source cleanup is desired.

`lunbridge-create-image` creates and formats only a new regular file and refuses to overwrite an existing path. Choose a capacity that fits the gateway while preserving free space for the operating system.

## Commands

```text
lunbridge attach
lunbridge start
lunbridge status
lunbridge monitor
lunbridge stop
lunbridge detach
lunbridge restore
lunbridge export
lunbridge wait-idle
lunbridge disconnect
lunbridge reconnect
```

`lunbridge monitor` updates one terminal line with the active block device rate and the write total observed since monitoring started. It does not disconnect USB or change files.

## Documentation

- [Architecture](docs/architecture.md)
- [Deployment](docs/deployment.md)
- [Storage server setup](docs/server-setup.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Environment discovery template](docs/environment-discovery.md)
- [Optional iSCSI modules](docs/optional-iscsi-modules.md)
- [References](docs/references.md)
- [Example configuration](config/lunbridge.conf.example)

The repository includes disposable behavior tests. Physical USB host compatibility, negotiated speed, sustained throughput, and filesystem behavior depend on the selected hardware, kernel, cable, host, and storage server and must be tested in each deployment.

## License

Original LunBridge code and documentation are licensed under the [MIT License](LICENSE). External Linux kernel source and derived modules retain their upstream licenses and are not included in this repository.
