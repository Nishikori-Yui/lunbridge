# Storage server setup

LunBridge's default mode sends ordinary files to a writable directory over SSH and rsync. The storage server does not mount the gateway's exFAT image in this mode. Run the commands in this guide on the storage server as an administrator and replace the example values with deployment values.

## Local staging mode

Create or select an existing account for SSH export. The account needs a login shell, SSH access, write permission to the destination, and rsync on the server.

```bash
sudo apt-get update
sudo apt-get install --yes openssh-server rsync coreutils
sudo systemctl enable --now ssh
EXPORT_USER=user
EXPORT_DIRECTORY=/srv/lunbridge-export
sudo install -d -m 0755 -o "$EXPORT_USER" -g "$(id -gn "$EXPORT_USER")" "$EXPORT_DIRECTORY"
```

The gateway configuration uses the same account in `STORAGE_SSH_USER` and the directory in `STORAGE_DESTINATION`. Test access from the gateway before exporting:

```bash
ssh -o BatchMode=yes -p 22 -i /path/to/export-key user@storage.example \
    'rsync --version && test -d /srv/lunbridge-export && test -w /srv/lunbridge-export'
```

After export, the original directory tree is available below `EXPORT_DIRECTORY` as ordinary files. Destination-only files remain untouched. Do not edit the destination tree while an export is running.

## Optional direct iSCSI backend

This mode exports a dedicated block device through Linux LIO. The gateway logs in with open-iscsi and presents the LUN through USB. A ZFS zvol works on a mirror, RAIDZ, or another ZFS pool when the storage server exposes it as a block device.

The LUN is dedicated to LunBridge. The storage server must not mount, scan with a filesystem writer, or otherwise modify it while the gateway or USB host owns it. Use a separate ordinary directory for server-side access to exported files.

### 1. Install target software

```bash
sudo apt-get update
sudo apt-get install --yes targetcli-fb rsync openssh-server exfatprogs gdisk zfsutils-linux
sudo systemctl enable --now ssh
```

`zfsutils-linux` is needed only when the pool is managed from this host and is already installed on most ZFS systems. `targetcli-fb` provides the LIO configuration interface. Confirm that the kernel target modules are available before continuing.

### 2. Initialize the new LUN

Choose an unused pool and a new zvol name. The following commands are destructive to the new zvol only; verify the pool and zvol names before running them.

```bash
zpool list
POOL=pool-name
ZVOL=lunbridge
ZVOL_SIZE=2T
ZVOL_DEVICE="/dev/zvol/$POOL/$ZVOL"
sudo zfs create -V "$ZVOL_SIZE" -b 128K -o volmode=full "$POOL/$ZVOL"
sudo zfs get volsize,volblocksize,volmode "$POOL/$ZVOL"
sudo sgdisk --zap-all "$ZVOL_DEVICE"
sudo sgdisk --new=1:2048:0 --typecode=1:0700 --change-name=1:LunBridge "$ZVOL_DEVICE"
sudo partprobe "$ZVOL_DEVICE"
sudo udevadm settle
lsblk "$ZVOL_DEVICE"
```

Confirm that the new partition is the intended zvol partition device, usually `$ZVOL_DEVICE-part1`, then format it once:

```bash
ZVOL_PART="${ZVOL_DEVICE}-part1"
sudo mkfs.exfat -n LUNBRIDGE "$ZVOL_PART"
```

Do not run `mkfs.exfat` against an existing zvol or any production block device. If the partition device does not appear, stop and resolve the zvol `volmode` and udev state before proceeding.

### 3. Create the target and map the LUN

Obtain the gateway initiator name from its `/etc/iscsi/initiatorname.iscsi` file and use it as `GATEWAY_INITIATOR_IQN`. Use an IQN that is unique in the deployment for `TARGET_IQN`.

```bash
TARGET_IQN=iqn.2026-01.example:lunbridge
GATEWAY_INITIATOR_IQN=iqn.2026-01.example:gateway
sudo targetcli /backstores/block create lunbridge "$ZVOL_DEVICE"
sudo targetcli /iscsi create "$TARGET_IQN"
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/luns create /backstores/block/lunbridge
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/acls create "$GATEWAY_INITIATOR_IQN"
sudo targetcli saveconfig
sudo targetcli ls
```

Check `targetcli ls` for a portal on port 3260 and confirm it with `ss -ltnp`. If no portal exists, create one on the intended server address. If an all-address portal is unsuitable, remove it before creating the restricted portal:

```bash
TARGET_LISTEN_ADDRESS=198.51.100.10
# Run this create command when targetcli ls shows no portal.
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/portals create "$TARGET_LISTEN_ADDRESS" 3260
# If an all-address portal already exists, remove it first and rerun the create command.
# sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/portals delete 0.0.0.0 3260
sudo targetcli saveconfig
```

Restrict TCP port 3260 with the server's existing firewall policy. If CHAP is required, configure it in targetcli and set the matching `ISCSI_USERNAME` and `ISCSI_PASSWORD` on the gateway. Do not put those values in a public repository.

The LUN number created by the command above is normally `0`. Confirm it under `tpg1/luns` in `targetcli ls`; set the gateway's `ISCSI_LUN` to that numeric mapped LUN. A display name such as `LUN-1` is not the value used by `iscsiadm`.

### 4. Enable target persistence and verify

On Debian systems using the packaged rtslib service, enable configuration restore at boot:

```bash
sudo systemctl enable --now rtslib-fb-targetctl.service
sudo systemctl status rtslib-fb-targetctl.service --no-pager
sudo targetcli ls
sudo ss -ltnp | grep ':3260'
```

If the service name differs on the distribution, use the targetcli or rtslib package's documented restore unit. `targetcli saveconfig` writes the configuration that the restore service reads.

### 5. Configure the gateway

Set these values in `/etc/lunbridge/lunbridge.conf` on the gateway:

```bash
LUNBRIDGE_BACKEND="iscsi"
ISCSI_PORTAL="storage.example:3260"
ISCSI_TARGET_IQN="iqn.2026-01.example:lunbridge"
ISCSI_LUN="0"
ISCSI_USERNAME=""
ISCSI_PASSWORD=""
```

Stop the existing LunBridge gadget and release its current backend before switching to iSCSI. Then run `sudo lunbridge start` and verify `sudo lunbridge status` reports the expected block device. Check the exact device and partition before exposing it to the USB host.

### 6. Ownership and server-side access

Only one owner may mount the exFAT filesystem. While the gateway exposes the LUN through USB, the storage server must not mount or modify it. To inspect files on the server, stop the gateway gadget, log out of iSCSI, verify the correct dedicated device, mount the partition once, copy files to an ordinary directory, unmount it, and reconnect the gateway.

LunBridge's normal local-staging export does not require this server-side mount procedure: it sends files over SSH/rsync directly to `STORAGE_DESTINATION`.

## Safety checklist

- Use a new, dedicated zvol and verify the device path before formatting.
- Keep the server from mounting or modifying the LUN while the gateway or USB host can write to it.
- Restrict iSCSI access to the gateway initiator and the intended network.
- Keep CHAP secrets and private SSH keys out of the repository.
- Verify the target, portal, ACL, LUN number, and block device after every change.
