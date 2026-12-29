# 可选 iSCSI 与内核模块

[项目介绍](../README.zh-CN.md) | [English](iscsi.md) | 简体中文

本指南说明可选远程块后端及其内核传输模块。请先按[部署与使用指南](guide.zh-CN.md)安装 LunBridge 并配置 USB 生命周期。本地暂存无需进行本指南中的配置。

## 目录

- [可选 iSCSI 后端](#iscsi)
- [可选 iSCSI 内核模块](#kernel-modules)
- [iSCSI 与模块参考资料](#iscsi-references)

<a id="iscsi"></a>

## 可选 iSCSI 后端

当 USB Host 需要直接写入远程块设备时，可以选择本模式。此时每次 Host 写入都依赖网络，本地暂存仍为默认方案。Linux LIO 可导出位于镜像、RAIDZ 或其他存储池布局中的专用 ZFS zvol。

服务器步骤由管理员手动执行。示例假设 Debian 已配置健康的 OpenZFS 存储池，并有可用的 LIO 内核支持。尚未配置 OpenZFS 时，请通过发行版支持的流程安装适合该内核的版本。请替换池名称、容量、IQN、地址及路径，只创建新的专用卷，不复用含数据的卷。

<a id="iscsi-prepare"></a>

### 准备网关与服务器

在网关安装 Initiator，并读取实际 IQN，供服务器配置 ACL：

```bash
sudo apt-get install --yes open-iscsi
sudo modprobe iscsi_tcp
sudo cat /etc/iscsi/initiatorname.iscsi
```

缺少 `iscsi_tcp` 时，参见下文内核模块章节。在服务器执行：

```bash
sudo apt-get update
sudo apt-get install --yes targetcli-fb exfatprogs exfat-fuse fdisk util-linux udev rsync coreutils
sudo zpool list
```

<a id="iscsi-volume"></a>

### 创建并格式化新的 zvol

在服务器的 Bash 中运行以下代码。初始化在子 Shell 中遇到错误即停止，避免 zvol 创建失败后继续格式化已有设备。`128G` 为示例容量，需为存储池其他数据保留空间。初始化应在导出 Target 前完成。

```bash
POOL='pool-name'
ZVOL='lunbridge'
ZVOL_SIZE='128G'
ZVOL_DEVICE="/dev/zvol/$POOL/$ZVOL"
(
    set -euo pipefail
    sudo zfs create -V "$ZVOL_SIZE" -b 128K -o volmode=full "$POOL/$ZVOL"
    sudo udevadm settle
    test -b "$ZVOL_DEVICE"
    sudo sfdisk "$ZVOL_DEVICE" <<'PARTITION'
label: gpt
type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
PARTITION
    sudo blockdev --rereadpt "$ZVOL_DEVICE"
    sudo udevadm settle
    ZVOL_PARTITION="$(lsblk -nrpo NAME,TYPE "$ZVOL_DEVICE" | awk '$2 == "part" {print $1; exit}')"
    test -b "$ZVOL_PARTITION"
    sudo mkfs.exfat -n LUNBRIDGE "$ZVOL_PARTITION"
    sudo zfs get volsize,volblocksize,volmode "$POOL/$ZVOL"
    lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS "$ZVOL_DEVICE"
)
```

只有整段执行成功才能继续。`volmode=full` 用于暴露 zvol 分区，应使用 `lsblk` 报告的分区路径，不猜测设备名后缀。LunBridge 导出使用第一个分区，因此直接将整个设备格式化为无分区 exFAT 不适合此导出流程。

<a id="iscsi-target"></a>

### 创建 Target、ACL 和 LUN 映射

使用未占用的 Target IQN 和后端名称。`GATEWAY_INITIATOR_IQN` 必须替换为网关读取到的实际值。以下基础配置仅允许该 Initiator，不使用 CHAP；还应按服务器现有网络策略将 TCP 3260 限制到指定网关。

```bash
TARGET_IQN='iqn.2026-01.example:lunbridge'
GATEWAY_INITIATOR_IQN='iqn.2026-01.example:gateway'
(
    set -euo pipefail
    sudo targetcli /backstores/block create lunbridge "$ZVOL_DEVICE"
    sudo targetcli /iscsi create "$TARGET_IQN"
    sudo targetcli /iscsi/"$TARGET_IQN"/tpg1 set attribute generate_node_acls=0 authentication=0
    sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/luns create /backstores/block/lunbridge lun=0 add_mapped_luns=false
    sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/acls create "$GATEWAY_INITIATOR_IQN" add_mapped_luns=true
    sudo targetcli saveconfig
    sudo targetcli ls
)
```

这会创建 TPG LUN 0，并明确将已有 LUN 映射给 Initiator。设置网关 `ISCSI_LUN=0` 前，检查 ACL 下的映射编号；`LUN-1` 这样的显示名称不等于数字地址。

检查 Target 的 Portal：

```bash
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/portals ls
sudo ss -ltnp | grep ':3260'
```

targetcli 可能自动创建全地址监听的 Portal。符合部署访问策略时可以保留。仅在没有合适 Portal 时，才在服务器实际地址上创建：

```bash
TARGET_LISTEN_ADDRESS='192.0.2.10'
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/portals create "$TARGET_LISTEN_ADDRESS" 3260
sudo targetcli saveconfig
```

替换全地址监听的 Portal 时，应先删除再执行上面的创建命令。使用 `portals ls` 显示的实际地址，可能是 `0.0.0.0`，也可能是 IPv6 通配地址。已有 IPv4 全地址监听时：

```bash
sudo targetcli /iscsi/"$TARGET_IQN"/tpg1/portals delete 0.0.0.0 3260
```

在 Debian 上启用软件包提供的开机恢复服务。targetcli 的更改已经实时生效，重启或停止恢复服务可能影响正在使用的 Target。

```bash
sudo systemctl enable rtslib-fb-targetctl.service
sudo systemctl status rtslib-fb-targetctl.service --no-pager
sudo targetcli ls
```

`targetcli saveconfig` 保存供恢复使用的配置。恢复服务若本次开机尚未运行，可能显示 inactive；这本身不代表实时 Target 不存在。依赖无人值守启动前，需确认发行版的服务名称、开机时 zvol 设备的就绪顺序以及 Target 恢复情况。

<a id="iscsi-connect"></a>

### 连接网关

先结束 Host 任务，停止服务并释放旧后端，再修改配置。直接用 CLI 启动的实例改用 `lunbridge stop` 和 `lunbridge detach`。在网关执行：

```bash
sudo systemctl stop lunbridge.service
sudoedit /etc/lunbridge/lunbridge.conf
```

在配置文件设置以下值。请使用 Target 的数字地址：CLI 根据 `ISCSI_PORTAL` 构造预期的 `/dev/disk/by-path/ip-...` 路径，DNS 名称解析后若得到不同的路径字符串便无法匹配。

```bash
LUNBRIDGE_BACKEND="iscsi"
ISCSI_PORTAL="192.0.2.10:3260"
ISCSI_TARGET_IQN="iqn.2026-01.example:lunbridge"
ISCSI_LUN="0"
ISCSI_USERNAME=""
ISCSI_PASSWORD=""
```

需要通过 `lunbridge export` 将此 LUN 中的文件复制到服务器普通目录时，仍需配置 `STORAGE_*`。Target 要求 CHAP 时，由服务器管理员配置，并为两个 CHAP 字段提供匹配值；密码仅保存在管理员管理的配置文件中。

```bash
sudo lunbridge attach
sudo lunbridge status
sudo lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS "$(sudo cat /run/lunbridge/backend.device)"
sudo systemctl start lunbridge.service
sudo lunbridge status
```

启动 USB 前先检查已连接设备及其分区。网关登录期间，服务器不得挂载该 exFAT 文件系统。Host 验证和手动导出流程与本地暂存相同。

<a id="iscsi-read"></a>

### 在服务器直接读取文件

只需普通文件交付时，优先执行 `lunbridge export`。要直接读取远程 LUN，先结束 Host 任务并停止网关服务，移除 Gadget、退出 iSCSI。服务器挂载前，确认该 Target 已没有活动 Initiator 会话。

```bash
sudo targetcli sessions
```

沿用上文服务器端的 `ZVOL_DEVICE`，并将 `EXPORT_DIRECTORY` 设置为按部署指南准备好的实际目标目录。以下命令在服务器选择实际分区、只读挂载后复制，不会删除 LUN 中的源文件：

```bash
READ_MOUNT='/mnt/lunbridge-read'
EXPORT_DIRECTORY='/srv/lunbridge-export'
(
    set -euo pipefail
    ZVOL_PARTITION="$(lsblk -nrpo NAME,TYPE "$ZVOL_DEVICE" | awk '$2 == "part" {print $1; exit}')"
    test -b "$ZVOL_PARTITION"
    test -d "$EXPORT_DIRECTORY"
    if mountpoint -q "$READ_MOUNT"; then
        echo "mountpoint already in use: $READ_MOUNT" >&2
        exit 1
    fi
    sudo mkdir -p "$READ_MOUNT"
    sudo mount.exfat-fuse -o ro,nosuid,nodev,noexec "$ZVOL_PARTITION" "$READ_MOUNT"
    trap 'sudo umount "$READ_MOUNT"' EXIT
    sudo rsync -rltc --fsync -- "$READ_MOUNT/" "$EXPORT_DIRECTORY/"
    sudo sync -f "$EXPORT_DIRECTORY"
    sudo umount "$READ_MOUNT"
    trap - EXIT
)
```

确认卸载成功后，才可重新启动网关服务。服务器已加载内核 exFAT 驱动时，也可使用 Linux 常规 mount 命令。

<a id="kernel-modules"></a>

## 可选 iSCSI 内核模块

本地暂存和 SSH/rsync 导出无需 `iscsi_tcp`。选择 iSCSI 时，先尝试 `sudo modprobe iscsi_tcp`；缺少模块时，优先安装运行内核的发行方提供的匹配软件包。[构建辅助脚本](../scripts/build-iscsi-modules.sh) 用于没有合适软件包的定制内核。

<a id="module-build"></a>

### 构建要求与产物

源码树、已准备的头文件、配置、生成头文件及 `Module.symvers` 必须与目标内核匹配，仅发行版本字符串相同不足以保证 ABI 兼容。`modules_prepare` 不会生成 `Module.symvers`。从内核发行方取得所需文件，并在 Linux 网关使用兼容的编译工具链。

在仓库根目录执行：

```bash
sudo apt-get install --yes build-essential libelf-dev kmod
KERNEL_SOURCE='/path/to/extracted/matching-kernel-source'
OUTPUT='/tmp/lunbridge-iscsi-modules'
./scripts/build-iscsi-modules.sh "$KERNEL_SOURCE" "$OUTPUT"
```

输出目录必须尚不存在。辅助脚本默认使用 `/lib/modules/$(uname -r)/build`；环境变量 `KERNEL_BUILD`、`KERNEL_RELEASE` 和 `JOBS` 分别选择构建目录、预期内核版本和并行任务数。

脚本将以下源文件链接到输出目录，不修改提供的源码：

```text
drivers/scsi/scsi_transport_iscsi.c
drivers/scsi/libiscsi.c
drivers/scsi/libiscsi_tcp.c
drivers/scsi/iscsi_tcp.c
drivers/scsi/iscsi_tcp.h
```

构建生成 `scsi_transport_iscsi.ko`、`libiscsi.ko`、`libiscsi_tcp.ko`、`iscsi_tcp.ko` 及 `SHA256SUMS`。脚本检查每个模块 `vermagic` 的内核版本部分，加载时内核仍会自行验证。构建过程不会安装或加载模块。

<a id="module-install"></a>

### 安装与维护模块

安装前检查产物。以下命令适用于针对当前运行内核的构建：

```bash
KERNEL_RELEASE="$(uname -r)"
modinfo "$OUTPUT/iscsi_tcp.ko"
sudo install -d -m 0755 "/lib/modules/$KERNEL_RELEASE/extra/lunbridge"
sudo install -m 0644 "$OUTPUT"/*.ko "/lib/modules/$KERNEL_RELEASE/extra/lunbridge/"
sudo depmod -a "$KERNEL_RELEASE"
sudo modprobe iscsi_tcp
```

启用模块签名强制验证时，按内核发行方的签名流程处理。内核升级后，应使用匹配源码和头文件重新构建。卸载 LunBridge 不会移除这些单独安装的模块。

辅助脚本是采用 MIT 许可证的 LunBridge 原创代码。内核源码需单独获取，生成模块遵循上游许可证。仓库分发辅助脚本及说明，不分发内核源码包或编译模块。

<a id="iscsi-references"></a>

## iSCSI 与模块参考资料

- [open-iscsi](https://github.com/open-iscsi/open-iscsi)：Linux Initiator 配置。
- [targetcli-fb](https://github.com/open-iscsi/targetcli-fb) 及其 [Target 实现](https://github.com/open-iscsi/targetcli-fb/blob/master/src/targetcli/ui_target.py)：Target、ACL、LUN 映射和 Portal 命令。
- [Debian Target 恢复服务](https://sources.debian.org/src/python-rtslib-fb/2.1.76-3/debian/python3-rtslib-fb.rtslib-fb-targetctl.service/)：软件包提供的恢复和清除 LIO Target 服务。
- [OpenZFS zfs-create](https://openzfs.github.io/openzfs-docs/man/master/8/zfs-create.8.html) 和[属性说明](https://openzfs.github.io/openzfs-docs/man/master/7/zfsprops.7.html)：卷创建及 `volmode`。
- [Linux 外部模块指南](https://docs.kernel.org/kbuild/modules.html)：准备好的构建树及符号版本。
- [Linux 内核许可证说明](https://docs.kernel.org/process/license-rules.html)：上游源码许可。
