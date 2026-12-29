# LunBridge

[English](README.md) | 简体中文

LunBridge 将支持 USB Device Mode 的 Linux 设备变成 USB 存储网关。USB Host 先写入本地虚拟磁盘；任务完成后，由用户执行批量导出，通过 SSH 和 rsync 将文件复制到 NAS 或服务器。

## 文档

- [部署与使用指南](docs/guide.zh-CN.md)：环境要求、服务器准备、安装、配置、导出、测试、故障排查与维护。
- [可选 iSCSI 与内核模块](docs/iscsi.zh-CN.md)：远程 LUN 配置、所有权、服务器访问及模块构建。
- [配置示例](config/lunbridge.conf.example)。

## 目录

- [使用场景](#use-cases)
- [架构与数据一致性](#architecture)
- [快速开始](#quick-start)
- [命令](#commands)
- [仓库结构](#repository)
- [许可证](#license)

<a id="use-cases"></a>

## 使用场景

我最初开发 LunBridge，是为了把 PS5 的截图和录像通过 Jetson 网关传到自己的 NAS。PS5 先写入本地虚拟 U 盘，再通过批量导出将已完成的文件传到 NAS。

同样的流程也适用于其他通过 USB 存储设备导出文件的设备。网关可以采用其他支持 USB Device Mode 的 Linux 硬件；目标可以是提供 SSH、rsync 和 `sync -f` 的 NAS 或 Linux 服务器。USB Host 对虚拟存储设备及 exFAT 文件系统的兼容性，需要在实际设备上验证。

LunBridge 保留文件名、文件内容和目录结构，提供 USB 存储与校验导出，不进行媒体整理或格式转换。

<a id="architecture"></a>

## 架构与数据一致性

```text
USB host -> USB Mass Storage gadget -> loop device -> local GPT/exFAT image

User-requested export:
disconnect USB -> release backing device -> exclusive exFAT mount
    -> SSH/rsync copy -> destination checksum verification and sync
    -> optional source cleanup -> unmount -> reconnect if previously bound
```

默认 `file` 后端将 Host 写入保存在本地。可选 `iscsi` 后端改用远程 LUN，写入依赖网络和存储服务器。两者都使用标准 Linux 接口及相同的独占导出流程。

同一个 exFAT 文件系统在同一时间只能由一个系统拥有。LunBridge 在本地挂载前解除 USB Device Controller（UDC）绑定，并确认 Gadget 已释放后端；卸载后才重新连接 USB。默认模式将普通文件交给服务器，服务器不挂载网关镜像。

生命周期锁防止控制命令互相重叠。导出只由用户主动执行。低流量门控可以降低最近仍有读写时断开的概率，但不能证明任务完成或 Host 缓存已刷新。请先结束 Host 任务；Host 支持安全弹出时可优先使用。

传输、校验或目标文件系统刷新失败时保留源文件。可选删除操作只有在整批通过这些步骤后才开始。删除中途失败可能导致部分已验证文件被删除、部分保留；卸载失败则保持 USB 断开。

CLI 管理一个 Gadget 和一个可写 Mass Storage LUN，systemd 调用其启动与停止命令。项目没有持续运行的 LunBridge 守护进程或后台导出任务。

<a id="quick-start"></a>

## 快速开始

在支持 ConfigFS Mass Storage 的 Ubuntu/Debian 网关安装 LunBridge，并创建新的暂存镜像。`80G` 为示例值，请先检查容量。

```bash
sudo apt-get update
sudo apt-get install --yes git exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
git clone https://github.com/Nishikori-Yui/lunbridge.git
cd lunbridge
sudo ./scripts/install.sh
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
sudoedit /etc/lunbridge/lunbridge.conf
```

保留 `LUNBRIDGE_BACKEND=file`，将 `BACKING_FILE` 指向已创建镜像，并设置服务器所需的 `STORAGE_SSH_HOST`、`STORAGE_SSH_USER`、`STORAGE_SSH_PORT`、`STORAGE_SSH_IDENTITY` 和 `STORAGE_DESTINATION`。只有需要验证后清理源文件时才启用 `EXPORT_DELETE_AFTER_SYNC=yes`。导出前准备服务器写入权限，并在 root 上下文测试 SSH。

```bash
sudo systemctl start lunbridge.service
sudo lunbridge status
```

连接 USB Host，使用可丢弃文件验证。Host 复制结束后，无需拔线即可导出：

```bash
sudo lunbridge export
```

验证正常后，可运行 `sudo systemctl enable lunbridge.service` 开启开机启动。完整环境要求、配置、服务器准备及恢复步骤见部署与使用指南。

<a id="commands"></a>

## 命令

| 命令 | 用途 |
| --- | --- |
| `lunbridge start` | 连接后端并启动 USB Gadget |
| `lunbridge stop` | 移除 Gadget，并恢复此前运行的已配置原有服务 |
| `lunbridge status` | 查看后端和 USB 状态 |
| `lunbridge monitor` | 在同一终端行显示每秒读写速度 |
| `lunbridge export` | 断开、复制、校验、按配置删除源文件，且仅在此前已绑定时重连 |
| `lunbridge wait-idle` | 仅检查低流量门控，不断开或导出 |
| `lunbridge disconnect` | 等待低流量、解绑 USB 并释放 Gadget 后端 |
| `lunbridge reconnect` | 重新绑定 USB；Gadget 不存在时启动它 |
| `lunbridge attach` | 连接本地镜像或登录 iSCSI，不创建 Gadget |
| `lunbridge detach` | Gadget 移除后释放后端 |
| `lunbridge restore` | 移除 Gadget 并明确启动已配置的原有服务 |
| `lunbridge help` | 显示命令帮助 |

除 `help` 外，所有命令均需 root，例如 `sudo lunbridge monitor`。使用 systemd 时，通过 `sudo systemctl start lunbridge.service` 和 `sudo systemctl stop lunbridge.service` 管理；停止单元也会释放后端。默认不删除源文件。

<a id="repository"></a>

## 仓库结构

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

磁盘镜像、生成模块、内核源码包、凭证和部署备份不属于项目源码。

<a id="license"></a>

## 许可证

LunBridge 代码和文档采用 [MIT 许可证](LICENSE)。单独获取的 Linux 内核源码及其构建模块仍遵循上游许可证；可选 iSCSI 指南说明了辅助构建脚本的作用。
