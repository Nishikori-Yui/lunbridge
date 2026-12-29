# LunBridge

English | [简体中文](README.zh-CN.md)

LunBridge turns a Linux device with USB Device Mode into a USB storage gateway. A USB host writes to a local virtual drive; after the task finishes, a user-requested batch export copies the files to a NAS or server over SSH and rsync.

## Documentation

- [Deployment and operation](docs/guide.md): requirements, server setup, installation, configuration, export, tests, troubleshooting, and maintenance.
- [Optional iSCSI and kernel modules](docs/iscsi.md): remote LUN setup, ownership, server access, and module builds.
- [Example configuration](config/lunbridge.conf.example).

## Contents

- [Use cases](#use-cases)
- [Architecture and data consistency](#architecture)
- [Quick start](#quick-start)
- [Commands](#commands)
- [Repository layout](#repository)
- [License](#license)

<a id="use-cases"></a>

## Use cases

I built LunBridge to move PS5 screenshots and video captures through a Jetson gateway to my own NAS. The PS5 writes to a local virtual USB drive, and a batch export sends the completed files to the NAS.

The same workflow can serve other devices that export files to USB storage. The gateway can use other Linux hardware with USB Device Mode, and the destination can be a NAS or Linux server providing SSH, rsync, and `sync -f`. Validate the host's support for the presented USB storage device and exFAT filesystem on the intended equipment.

LunBridge preserves file names, contents, and directory structure. It provides USB storage and verified file export without media organization or conversion.

<a id="architecture"></a>

## Architecture and data consistency

```text
USB host -> USB Mass Storage gadget -> loop device -> local GPT/exFAT image

User-requested export:
disconnect USB -> release backing device -> exclusive exFAT mount
    -> SSH/rsync copy -> destination checksum verification and sync
    -> optional source cleanup -> unmount -> reconnect if previously bound
```

The default `file` backend keeps host writes on local storage. The optional `iscsi` backend substitutes a remote LUN; its writes depend on the network and storage server. Both use standard Linux interfaces and the same exclusive export procedure.

Only one system may own the exFAT filesystem at a time. Before mounting it locally, LunBridge unbinds the USB Device Controller (UDC) and checks that the gadget released its backing device. It unmounts before reconnecting. The default mode delivers ordinary files to the server, which does not mount the gateway image.

A lifecycle lock prevents overlapping control operations. Export starts only on request. Its low-I/O gate reduces the chance of disconnecting during recent activity, but cannot prove task completion or a host-cache flush. Finish the host task first; use host safe eject when available.

Transfer, verification, or destination-sync failure retains source files. Optional deletion begins only after the entire batch passes those steps. A deletion error can leave part of the verified batch removed and part retained. An unmount failure keeps USB disconnected.

The CLI manages one gadget with one writable Mass Storage LUN. systemd invokes its start and stop commands; there is no persistent LunBridge daemon or background export worker.

<a id="quick-start"></a>

## Quick start

On an Ubuntu/Debian gateway with ConfigFS Mass Storage support, install LunBridge and create a new staging image. `80G` is an example; check capacity first.

```bash
sudo apt-get update
sudo apt-get install --yes git exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
git clone https://github.com/Nishikori-Yui/lunbridge.git
cd lunbridge
sudo ./scripts/install.sh
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
sudoedit /etc/lunbridge/lunbridge.conf
```

Keep `LUNBRIDGE_BACKEND=file` and set `BACKING_FILE` to the created image. Configure `STORAGE_SSH_HOST`, `STORAGE_SSH_USER`, `STORAGE_SSH_PORT`, `STORAGE_SSH_IDENTITY`, and `STORAGE_DESTINATION` for your server. Enable `EXPORT_DELETE_AFTER_SYNC=yes` only when verified source cleanup is desired. Prepare server write access and test SSH from root's context before exporting.

```bash
sudo systemctl start lunbridge.service
sudo lunbridge status
```

Connect the USB host and validate with disposable files. After the host copy finishes, export without unplugging the cable:

```bash
sudo lunbridge export
```

After validation, enable startup at boot with `sudo systemctl enable lunbridge.service`. Full prerequisites, configuration, server setup, and recovery instructions are in the deployment guide.

<a id="commands"></a>

## Commands

| Command | Purpose |
| --- | --- |
| `lunbridge start` | Attach the backend and start the USB gadget |
| `lunbridge stop` | Remove the gadget and restore the previously active configured service |
| `lunbridge status` | Show backend and USB state |
| `lunbridge monitor` | Display one-second read/write rates on one terminal line |
| `lunbridge export` | Disconnect, copy, verify, optionally delete sources, and reconnect if previously bound |
| `lunbridge wait-idle` | Check the low-I/O gate without disconnecting or exporting |
| `lunbridge disconnect` | Wait for low I/O, unbind USB, and release the gadget backing device |
| `lunbridge reconnect` | Rebind USB, or start the gadget if absent |
| `lunbridge attach` | Attach the local image or log in to iSCSI without creating a gadget |
| `lunbridge detach` | Release the backend after the gadget has been removed |
| `lunbridge restore` | Remove the gadget and explicitly start the configured original service |
| `lunbridge help` | Show command help |

All commands except `help` require root, for example `sudo lunbridge monitor`. With systemd, use `sudo systemctl start lunbridge.service` and `sudo systemctl stop lunbridge.service`; stopping the unit also detaches the backend. Source deletion is disabled by default.

<a id="repository"></a>

## Repository layout

```text
README.md / README.zh-CN.md       Project overview and quick start
docs/guide.md / guide.zh-CN.md    Deployment, operation, tests, and troubleshooting
docs/iscsi.md / iscsi.zh-CN.md    Optional iSCSI backend and kernel module builds
scripts/                         Runtime, image, installation, and build helpers
config/                          Example configuration
systemd/                         Service unit
tests/                           Smoke and disposable behavior checks
AGENTS.md                        Contributor guidance
```

Images, generated modules, kernel source bundles, credentials, and deployment backups are not part of the project source.

<a id="license"></a>

## License

LunBridge code and documentation are licensed under the [MIT License](LICENSE). Separately obtained Linux kernel sources and modules built from them retain their upstream licenses; the optional iSCSI guide explains the build helper's role.
