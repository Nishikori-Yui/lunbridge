# Storage server setup

This guide describes the default local-staging mode. LunBridge sends ordinary files to a writable directory over SSH and rsync. The storage server does not mount the gateway's exFAT image. Run these commands manually on the storage server as an administrator and replace the placeholders with deployment values.

## Local staging mode

    sudo apt-get update
    sudo apt-get install --yes openssh-server rsync coreutils
    sudo systemctl enable --now ssh
    EXPORT_USER=storage-user
    EXPORT_DIRECTORY=/srv/lunbridge-export
    sudo install -d -m 0755 -o "$EXPORT_USER" -g "$(id -gn "$EXPORT_USER")" "$EXPORT_DIRECTORY"

Configure the gateway with STORAGE_SSH_HOST, STORAGE_SSH_USER, STORAGE_SSH_PORT, STORAGE_SSH_IDENTITY, and STORAGE_DESTINATION. The SSH account needs write permission to the destination and access to rsync on the server. Use a dedicated key according to the deployment's security policy; never commit private keys or credentials. Test non-interactive login and write access before running export.

After export, the original directory tree is available below EXPORT_DIRECTORY as ordinary files. Destination-only files remain untouched. Avoid editing the destination tree while an export is running.

## Optional direct iSCSI backend

The server administrator may instead export a dedicated block device through Linux LIO. LunBridge then uses open-iscsi to attach it and exposes it through USB. The block device must be dedicated to LunBridge and must not be mounted or modified by the server while the gateway or USB host owns it.

    sudo apt-get update
    sudo apt-get install --yes targetcli-fb open-iscsi exfatprogs
    zpool list
    POOL='<zfs_pool_name>'
    ZVOL='lunbridge'
    ZVOL_SIZE='2T'
    TARGET_IQN='iqn.2026-01.example:lunbridge'
    GATEWAY_INITIATOR_IQN='iqn.2026-01.example:gateway'
    ZVOL_DEVICE="/dev/zvol/$POOL/$ZVOL"

Confirm that the zvol is new and dedicated before creating it:

    zfs create -V "$ZVOL_SIZE" -b 128K "$POOL/$ZVOL"
    zfs get volsize,volblocksize "$POOL/$ZVOL"
    targetcli /backstores/block create lunbridge "$ZVOL_DEVICE"
    targetcli /iscsi create "$TARGET_IQN"
    targetcli /iscsi/"$TARGET_IQN"/tpg1/luns create /backstores/block/lunbridge
    targetcli /iscsi/"$TARGET_IQN"/tpg1/acls create "$GATEWAY_INITIATOR_IQN"
    targetcli /iscsi/"$TARGET_IQN"/tpg1/portals create 0.0.0.0 3260
    targetcli saveconfig

Restrict port 3260 using the server's existing firewall policy. Check the target, ACL, portal, and LUN mapping with targetcli ls, ss -ltnp, and the service status. Create an exFAT filesystem only once, against the new dedicated block device, after the gateway has logged out and the device is not exposed through USB.

Do not mount the same exFAT filesystem on the server while the USB host can write through the gadget. For server-side access, stop the gateway gadget, log out of iSCSI, verify the correct dedicated device, mount it once, copy files to an ordinary directory, unmount it, and reconnect the gateway.
