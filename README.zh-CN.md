# LunBridge

LunBridge 是运行在支持 USB Device Mode 的 Linux 设备上的轻量 USB 存储网关。它通过标准 Linux USB Gadget Mass Storage 功能，把本地 exFAT 磁盘镜像呈现给 USB Host；任务完成后，再通过 SSH 和 rsync 将文件导出到存储服务器。

默认后端是通过 Linux loop 设备连接的 GPT/exFAT 本地镜像。USB Host 在任务期间只写入网关本地镜像，不依赖网络或存储服务器的实时响应。任务完成后执行 `lunbridge export`，命令会软断开 USB、独占挂载镜像、把原始目录树复制到配置的存储服务器、执行 checksum 校验、按配置删除已验证的源文件，最后重新连接 USB。需要直接使用远程块设备时可以选择 iSCSI 后端。

LunBridge 保留原始文件名、文件内容和目录结构，不进行分类、重命名、转码、去重、索引或媒体管理。项目不包含 WebUI、数据库、REST API 或自定义存储协议。

## 一致性要求

同一个 exFAT 文件系统只能由一个系统拥有。USB Gadget 连接期间，网关不会挂载该文件系统。导出前会解除 USB 绑定并确认 Gadget 释放后端，再由网关独占挂载；卸载后才重新连接 USB。默认本地暂存模式下，存储服务器接收的是普通文件，不需要挂载这个 exFAT 文件系统。

导出必须由用户明确执行。低流量门控只能避免在最近仍有活动时立即断开，无法证明 USB Host 已刷新全部内部缓存。复制或 checksum 失败时保留源文件；只有整批通过目标校验和文件系统刷新后，才会删除已验证的源文件。

## 快速开始

```bash
sudo apt-get update
sudo apt-get install --yes exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
sudo ./scripts/install.sh
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
sudoedit /etc/lunbridge/lunbridge.conf
sudo systemctl enable --now lunbridge.service
sudo lunbridge status
```

在配置中设置 `LUNBRIDGE_BACKEND=file`、`BACKING_FILE`，以及 `STORAGE_SSH_HOST`、`STORAGE_SSH_USER`、`STORAGE_SSH_PORT`、`STORAGE_SSH_IDENTITY` 和 `STORAGE_DESTINATION`。只有需要在校验成功后删除本地源文件时，才设置 `EXPORT_DELETE_AFTER_SYNC=yes`。

`lunbridge-create-image` 只创建并格式化全新的普通文件，拒绝覆盖已有路径。镜像容量应根据网关实际空间选择，并为操作系统保留足够余量。

## 命令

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

`lunbridge monitor` 在同一终端行更新活动块设备的速度和本次监控开始以来的写入量，不会断开 USB，也不会修改文件。

## 文档

- [架构](docs/architecture.md)
- [部署](docs/deployment.md)
- [存储服务器配置](docs/server-setup.md)
- [故障排查](docs/troubleshooting.md)
- [环境探测模板](docs/environment-discovery.md)
- [可选 iSCSI 模块](docs/optional-iscsi-modules.md)
- [参考资料](docs/references.md)
- [配置示例](config/lunbridge.conf.example)

仓库包含可丢弃的行为测试。USB Host 兼容性、协商速度、持续吞吐量和文件系统行为取决于具体硬件、内核、线材、Host 及存储服务器，每个部署都需要单独实测。

## 许可证

LunBridge 原创代码和文档采用 [MIT 许可证](LICENSE)。外部 Linux 内核源码及其衍生模块遵循上游许可证，不包含在本仓库中。
