# 本地暂存模式部署

在支持 USB Device Mode、ConfigFS Mass Storage 和 systemd 的 Linux 网关上使用。以下命令适用于 Ubuntu/Debian，需 Bash 4 或更新版本。完整参数和可选 iSCSI 后端见 [英文部署文档](deployment.md)。

## 安装与准备

确认管理网络不依赖即将切换的 USB Gadget，并按 [环境探测文档](environment-discovery.md) 检查 UDC、内核支持和已有 Gadget 服务。

```bash
sudo apt-get update
sudo apt-get install --yes git exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
```

在仓库根目录安装并编辑配置：

```bash
sudo ./scripts/install.sh
sudoedit /etc/lunbridge/lunbridge.conf
```

配置本地镜像及导出目标，替换下面的示例值：

```bash
LUNBRIDGE_BACKEND="file"
BACKING_FILE="/var/lib/lunbridge/storage.img"
STORAGE_SSH_HOST="storage.example"
STORAGE_SSH_USER="user"
STORAGE_SSH_PORT="22"
STORAGE_SSH_IDENTITY="/path/to/export-key"
STORAGE_DESTINATION="/srv/lunbridge-export"
EXPORT_DELETE_AFTER_SYNC="yes"
```

`EXPORT_DELETE_AFTER_SYNC=yes` 表示整批复制、校验和目标文件系统刷新成功后，删除本地源文件；设为 `no` 则保留。安装脚本不会覆盖已有配置，也不会自动启动服务。

存储服务器需要 SSH、rsync 3.2 或更新版本，以及支持 `sync -f` 的 GNU coreutils。网关也需 rsync 3.2 或更新版本。配置步骤由服务器管理员按 [服务器文档](server-setup.md) 执行。

LunBridge 以 root 身份调用 SSH，因此需在同一身份下验证免交互连接：

```bash
sudo ssh -o BatchMode=yes -p 22 -i /path/to/export-key user@storage.example \
    'rsync --version && test -d /srv/lunbridge-export && test -w /srv/lunbridge-export'
```

如果使用 SSH Host Alias，需确保 root 的 SSH 配置包含它；端口不是 22 时也需设置 `STORAGE_SSH_PORT`。已有服务占用 UDC 时，设置 `ORIGINAL_GADGET_SERVICE` 并重新执行安装脚本。

## 创建镜像并启动

下面创建新的 80 GiB 镜像。先检查可用空间并为操作系统保留余量；命令会拒绝覆盖已有路径。

```bash
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
sudo systemctl start lunbridge.service
sudo lunbridge status
```

用数据线连接 USB Host，先用少量测试文件确认识别、读写和导出均正常。实际 USB 协商速度可通过以下命令查看：

```bash
cat /sys/class/udc/*/current_speed
```

确认正常后开启开机启动：

```bash
sudo systemctl enable lunbridge.service
```

镜像位于独立挂载点时，还需按英文部署文档添加 `RequiresMountsFor` 依赖。

## 日常使用

Host 复制期间可以监控读写速度，终端每秒覆盖同一行：

```bash
sudo lunbridge monitor
```

监控中的累计写入量从监控启动时计算，包含文件系统写入，不代表文件总大小。

Host 的复制任务完成后执行：

```bash
sudo lunbridge export
```

无需拔线。命令会等待低流量门控通过，软断开 USB、释放后端、独占挂载源文件系统，再执行复制、checksum 校验和目标刷新。配置为删除源文件时，只有整批验证成功才开始清理。最后卸载源文件系统，并在导出前处于连接状态时恢复 USB 连接。

低流量门控默认等待 15 秒符合条件的采样，最长等待 120 秒；后者只限制门控，不限制导出。低流量不能证明 Host 已刷新缓存，需先确认 Host 任务结束。传输或校验失败会保留源文件，卸载失败则保持 USB 断开。

相同路径且内容一致的文件跳过传输，内容不同则以源文件覆盖。目标端独有文件保留；本地删除后空目录保留。删除释放的是镜像内部空间，镜像在网关上占用的大小不变。

## 停止与卸载

```bash
sudo systemctl stop lunbridge.service
sudo ./scripts/uninstall.sh
```

停止服务会移除 Gadget 并释放后端。卸载保留配置、磁盘镜像和已导出的文件。
