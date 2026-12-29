# LunBridge

[English](README.md) | 简体中文

LunBridge 是运行在支持 USB Device Mode 的 Linux 设备上的轻量 USB 存储网关。它通过标准 Linux USB Gadget Mass Storage 功能，把本地 exFAT 磁盘镜像呈现给 USB Host；任务完成后，再通过 SSH 和 rsync 将文件导出到存储服务器。

默认后端是通过 Linux loop 设备连接的 GPT/exFAT 本地镜像。USB Host 在任务期间只写入网关本地镜像，不依赖网络或存储服务器的实时响应。任务完成后执行 `lunbridge export`，命令会软断开 USB、独占挂载镜像、把原始目录树复制到配置的存储服务器、执行 checksum 校验、按配置删除已验证的源文件，最后重新连接 USB。需要直接使用远程块设备时可以选择 iSCSI 后端。

LunBridge 保留原始文件名、文件内容和目录结构。

## 使用场景

这个项目最初用于把 PS5 的截图和录像通过 Jetson 网关传到我自己的 NAS：先由 PS5 写入网关的本地虚拟 U 盘，复制完成后，再执行批量导出。

它也适用于其他需要通过 USB 存储设备导出文件的场景。网关可以采用其他支持 USB Device Mode 的 Linux 硬件，导出目标可以是 NAS 或提供 SSH/rsync 的服务器。USB Host 需要支持所提供的存储设备和 exFAT 文件系统，兼容性应在实际设备上验证。

## 一致性要求

同一个 exFAT 文件系统只能由一个系统拥有。USB Gadget 连接期间，网关不会挂载该文件系统。导出前会解除 USB 绑定并确认 Gadget 释放后端，再由网关独占挂载；卸载后才重新连接 USB。默认本地暂存模式下，存储服务器接收的是普通文件，不需要挂载这个 exFAT 文件系统。

导出必须由用户明确执行。低流量门控只能避免在最近仍有活动时立即断开，无法证明 USB Host 已刷新全部内部缓存。复制或 checksum 失败时保留源文件；只有整批通过目标校验和文件系统刷新后，才会删除已验证的源文件。

## 快速开始

在支持 ConfigFS Mass Storage 的 Ubuntu/Debian 网关上执行。`80G` 为示例容量，请根据可用空间调整；完整准备步骤见 [部署文档](docs/deployment.md)。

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

在配置中设置 `LUNBRIDGE_BACKEND=file`、`BACKING_FILE`，以及 `STORAGE_SSH_HOST`、`STORAGE_SSH_USER`、`STORAGE_SSH_PORT`、`STORAGE_SSH_IDENTITY` 和 `STORAGE_DESTINATION`。只有需要在校验成功后删除本地源文件时，才设置 `EXPORT_DELETE_AFTER_SYNC=yes`。

`lunbridge-create-image` 只创建并格式化全新的普通文件，拒绝覆盖已有路径。镜像容量应根据网关实际空间选择，并为操作系统保留足够余量。

## 命令

| 命令 | 用途 |
| --- | --- |
| `lunbridge start` | 连接后端并启动 USB Gadget |
| `lunbridge stop` | 移除 Gadget，并恢复此前运行的原有服务 |
| `lunbridge status` | 查看后端和 USB 状态 |
| `lunbridge monitor` | 每秒更新读写速度 |
| `lunbridge export` | 软断开、复制、校验、按配置清理源文件并重新连接 |
| `lunbridge disconnect` / `reconnect` | 软断开或重新连接 USB |
| `lunbridge wait-idle` | 只等待低流量门控通过 |
| `lunbridge attach` / `detach` | 单独连接或释放存储后端 |
| `lunbridge restore` | 移除 Gadget，并明确启动配置的原有服务 |
| `lunbridge help` | 查看命令帮助 |

除 `help` 外，以上命令均需 root 权限，例如 `sudo lunbridge export`。启用 systemd 后，使用 `systemctl start/stop lunbridge.service` 管理服务；停止服务也会释放存储后端。

`lunbridge monitor` 在同一终端行更新活动块设备的速度和本次监控开始以来的写入量，不会断开 USB，也不会修改文件。

## 文档

- [架构](docs/architecture.md)
- [部署](docs/deployment.md)
- [中文部署说明](docs/deployment.zh-CN.md)
- [存储服务器配置](docs/server-setup.md)
- [故障排查](docs/troubleshooting.md)
- [环境探测模板](docs/environment-discovery.md)
- [可选 iSCSI 模块](docs/optional-iscsi-modules.md)
- [参考资料](docs/references.md)
- [配置示例](config/lunbridge.conf.example)

部署文档包含测试步骤和故障排查方法。

## 许可证

LunBridge 采用 [MIT 许可证](LICENSE)。可选内核模块的源码和许可说明见 [iSCSI 模块构建文档](docs/optional-iscsi-modules.md#source-and-licensing)。
