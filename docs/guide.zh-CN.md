# 部署与使用指南

[项目介绍](../README.zh-CN.md) | [English](guide.md) | 简体中文

本指南完整说明默认本地暂存模式的安装、导出及恢复流程。远程块存储方案见[可选 iSCSI 与内核模块](iscsi.zh-CN.md)。

## 目录

- [环境要求与检查](#requirements)
- [安装本地暂存模式](#installation)
- [配置](#configuration)
- [日常使用与服务管理](#daily-use)
- [测试与性能检查](#validation)
- [故障排查](#troubleshooting)
- [更新、容量调整与卸载](#maintenance)
- [参考资料](#references)

<a id="requirements"></a>

## 环境要求与检查

以下命令使用 Bash 和 Ubuntu/Debian 软件包名称；其他 Linux 发行版请调整包管理命令。网关需要：

- Bash 4 或更新版本、systemd、标准 GNU 工具和 util-linux。
- 支持 Device Mode 的 USB 端口及控制器，以及 ConfigFS 和 Mass Storage 支持。
- 内核 exFAT 驱动或 `mount.exfat-fuse`；创建镜像还需要 `mkfs.exfat`。
- 足够的本地空间，用于预留镜像容量并为操作系统保留余量。
- 网关和服务器均安装 rsync 3.2 或更新版本；服务器提供 SSH 和 GNU coreutils 的 `sync -f`。
- 切换 USB Gadget 时仍能保持连接的管理网络。

使用支持数据传输的 USB 线；SuperSpeed 还要求 Host 端口、线材和控制器均支持。网关供电应符合其硬件要求。项目不限定开发板、NAS 发行版或 USB Host。

```bash
cat /etc/os-release
uname -a
uname -m
free -h
lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
df -h
ip -br addr
ip route
ls -l /sys/class/udc
cat /sys/class/udc/*/maximum_speed
cat /sys/class/udc/*/current_speed 2>/dev/null || true
cat /sys/class/udc/*/state 2>/dev/null || true
mountpoint /sys/kernel/config
ls -la /sys/kernel/config/usb_gadget
lsmod | grep -E 'libcomposite|usb_f_mass_storage' || true
systemctl list-units --type=service --state=running | grep -Ei 'usb|gadget|device.mode' || true
bash --version
rsync --version
command -v mount findmnt lsblk losetup flock fallocate sfdisk udevadm
command -v mkfs.exfat
command -v mount.exfat-fuse || true
grep -w exfat /proc/filesystems || true
```

接管 UDC 前，先确认已有 Gadget 及其所属服务。编入内核的功能不一定显示在 `lsmod` 中；exFAT 模块加载前也不一定出现在 `/proc/filesystems`。最高 USB 速率是能力信息，当前速率应在 Host 已连接时查看。分享检查结果时请隐去私有地址和设备标识。

<a id="installation"></a>

## 安装本地暂存模式

<a id="server-directory"></a>

### 准备存储服务器

本节由存储服务器管理员在服务器上手动执行。选择已有 SSH 账号和一个新建或经管理员确认的目标目录；将 `user` 和路径替换为实际值。账号需有登录 Shell、rsync 和目录写入权限。

```bash
sudo apt-get update
sudo apt-get install --yes openssh-server rsync coreutils
sudo systemctl enable --now ssh
EXPORT_USER='user'
EXPORT_DIRECTORY='/srv/lunbridge-export'
id "$EXPORT_USER"
sudo install -d -m 0755 -o "$EXPORT_USER" -g "$(id -gn "$EXPORT_USER")" "$EXPORT_DIRECTORY"
```

通过管理员现有流程配置免交互 SSH 认证。项目不创建或分发 SSH 凭证。导出文件按原始相对路径保存在 `EXPORT_DIRECTORY` 下，导出期间请勿修改该目录树。

<a id="gateway-install"></a>

### 在网关安装

```bash
sudo apt-get update
sudo apt-get install --yes git exfatprogs exfat-fuse rsync openssh-client util-linux fdisk udev kmod
git clone https://github.com/Nishikori-Yui/lunbridge.git
cd lunbridge
sudo ./scripts/install.sh
```

安装脚本将 `lunbridge` 和 `lunbridge-create-image` 放入 `/usr/local/sbin`，安装 `lunbridge.service`，并在首次安装时创建 `/etc/lunbridge/lunbridge.conf`。已有配置会保留，服务不会自动启用或启动。[配置示例](../config/lunbridge.conf.example) 也会安装为 `/etc/lunbridge/lunbridge.conf.example`。

内核以模块提供 Gadget 功能时，加载模块并确认 ConfigFS 已挂载：

```bash
sudo modprobe libcomposite
sudo modprobe usb_f_mass_storage
mountpoint -q /sys/kernel/config || sudo mount -t configfs none /sys/kernel/config
ls -l /sys/class/udc
ls -la /sys/kernel/config/usb_gadget
```

如需开机加载模块或挂载 ConfigFS，请使用发行版的常规配置方式。LunBridge 启动前要求 ConfigFS 已可用。

<a id="staging-image"></a>

### 创建暂存镜像

根据镜像所在文件系统的可用空间选择容量，并为操作系统保留余量。下面的 `80G` 表示示例容量 80 GiB，不是硬件要求。

```bash
df -h /var/lib/lunbridge
sudo lunbridge-create-image /var/lib/lunbridge/storage.img 80G
```

辅助程序预留一个全新的普通文件，建立 GPT 分区表并格式化一个 exFAT 分区。它拒绝覆盖已有路径，不会选择或格式化系统磁盘。兼容辅助脚本 `scripts/create-local-poc.sh` 使用相同布局，默认创建 2 GiB 镜像。

USB 拥有文件系统期间，请勿挂载活动镜像或创建另一个 loop 映射。生产镜像缺失时应先检查路径和挂载状态；服务不会自动重建镜像。

<a id="configuration"></a>

## 配置

在网关编辑由 root 管理的配置文件。程序会将其作为 Shell 片段加载，应使用带引号的变量赋值，并仅允许管理员修改。

```bash
sudoedit /etc/lunbridge/lunbridge.conf
```

常用的本地暂存配置如下：

```bash
LUNBRIDGE_BACKEND="file"
BACKING_FILE="/var/lib/lunbridge/storage.img"
STORAGE_SSH_HOST="storage.example"
STORAGE_SSH_USER="user"
STORAGE_SSH_PORT="22"
STORAGE_SSH_IDENTITY="/path/to/export-key"
STORAGE_DESTINATION="/srv/lunbridge-export"
EXPORT_DELETE_AFTER_SYNC="no"
```

需要在验证成功后删除整批源文件时，设置 `EXPORT_DELETE_AFTER_SYNC=yes`；默认值为 `no`。

通过 `sudo lunbridge` 或 systemd 运行时，SSH 都以 root 身份执行。Host Alias 需要存在于 root 的 SSH 客户端配置中，所选身份文件也需在此上下文中可用。`STORAGE_SSH_USER` 或 `STORAGE_SSH_IDENTITY` 留空时，使用 SSH 配置中的账号或身份。CLI 会明确传入 `STORAGE_SSH_PORT`，默认端口为 22。

在网关使用与配置相同的身份、账号、端口和目录进行测试：

```bash
sudo ssh -o BatchMode=yes -p 22 -i /path/to/export-key -l user storage.example \
    'rsync --version && test -d /srv/lunbridge-export && test -w /srv/lunbridge-export'
```

<a id="configuration-reference"></a>

### 配置项说明

| 配置项 | 默认值 | 含义 |
| --- | --- | --- |
| `LUNBRIDGE_BACKEND` | `file` | `file` 使用本地镜像，`iscsi` 使用专用远程 LUN |
| `BACKING_FILE` | `/var/lib/lunbridge/storage.img` | 本地镜像的绝对路径 |
| `STORAGE_SSH_HOST` | 空 | 导出服务器地址或 root 可用的 SSH Alias |
| `STORAGE_SSH_USER` | 空 | SSH 账号；为空时使用 SSH 默认设置 |
| `STORAGE_SSH_PORT` | `22` | 导出使用的 SSH 端口 |
| `STORAGE_SSH_IDENTITY` | 空 | 身份文件路径；为空时使用 SSH 默认设置 |
| `STORAGE_DESTINATION` | `/srv/lunbridge-export` | 目标目录的绝对路径 |
| `EXPORT_MOUNTPOINT` | `/mnt/lunbridge-export` | 导出期间专用的本地挂载点 |
| `EXPORT_DELETE_AFTER_SYNC` | `no` | `yes` 表示整批验证成功后删除已验证的普通源文件 |
| `EXPORT_IDLE_SECONDS` | `15` | 连续满足条件的低流量时间，必须为正的 5 的倍数 |
| `EXPORT_IDLE_TIMEOUT` | `120` | 门控等待上限，须为 5 的倍数且不小于 `EXPORT_IDLE_SECONDS` |
| `EXPORT_IDLE_MAX_BYTES_PER_INTERVAL` | `1048576` | 每个 5 秒采样区间允许的最大读写合计字节数 |
| `USB_GADGET_NAME` | `lunbridge` | ConfigFS 实例名称 |
| `USB_UDC` | 空 | 控制器名称；仅有一个 UDC 时才自动选择 |
| `USB_MAX_SPEED` | `super-speed` | 请求的 USB 最高速率 |
| `USB_ID_VENDOR` / `USB_ID_PRODUCT` | `0x1d6b` / `0x0104` | Gadget 描述符 ID，应根据部署情况选择合适标识 |
| `USB_MANUFACTURER` | `LunBridge` | USB 制造商字符串 |
| `USB_PRODUCT` | `LunBridge USB Storage` | USB 产品字符串 |
| `USB_SERIAL` | `lunbridge` | USB 序列号字符串；多网关部署时选择稳定且不同的值 |
| `ORIGINAL_GADGET_SERVICE` | 空 | 接管 UDC 前停止、之后恢复的已有 `.service` 单元 |
| `ISCSI_PORTAL` | 空；示例文件为 `192.0.2.10:3260` | Target 的数字地址和端口，仅用于 iSCSI |
| `ISCSI_TARGET_IQN` | 空；示例文件为 `iqn.2026-01.example:lunbridge` | Target IQN，仅用于 iSCSI |
| `ISCSI_LUN` | `0` | 映射给网关 Initiator 的数字 LUN 编号 |
| `ISCSI_USERNAME` / `ISCSI_PASSWORD` | 空 | 可选 CHAP 账号和密码；仅使用 ACL 时两者留空 |

CLI 可通过环境变量 `LUNBRIDGE_CONFIG` 选择其他配置文件；systemd 在未覆盖环境变量时使用默认路径。已有配置仍可沿用五个旧的 `FNOS_*` 导出变量；新部署请使用 `STORAGE_*`，非空的 `STORAGE_*` 值优先。

已有服务占用 UDC 时，设置 `ORIGINAL_GADGET_SERVICE` 并重新运行安装脚本，以生成服务启动顺序的 drop-in。其他应用的 Gadget 应通过该应用的正常流程停止。

<a id="daily-use"></a>

## 日常使用与服务管理

<a id="start-and-boot"></a>

### 启动并验证 USB

创建镜像并完成配置后，在网关启动服务：

```bash
sudo systemctl start lunbridge.service
sudo lunbridge status
cat /sys/class/udc/*/current_speed
```

连接 USB Host，先使用可丢弃的文件测试。`gadget=ready` 表示 UDC 已绑定，`gadget=active` 表示观察到 USB 的 addressed 或 configured 状态。请在实际 Host 上验证识别、读写、协商速率、导出和重连；仅检查内核能力不能证明兼容性。

验证通过后启用开机启动：

```bash
sudo systemctl enable lunbridge.service
sudo systemctl status lunbridge.service --no-pager
sudo journalctl -u lunbridge.service -b --no-pager
```

服务单元使用 `Type=oneshot` 和 `RemainAfterExit=yes`，因此 `active (exited)` 是正常状态。CLI 命令将进度写到调用终端，服务启动与停止的输出可在 journal 中查看。

镜像位于其他文件系统时，通过 `sudo systemctl edit lunbridge.service` 添加挂载依赖。例如镜像放在 `/srv/lunbridge` 下：

```ini
[Unit]
RequiresMountsFor=/srv/lunbridge
```

```bash
sudo systemctl daemon-reload
```

<a id="monitor"></a>

### 监控 Host 写入

```bash
sudo lunbridge monitor
```

终端每秒覆盖同一行。速度按所选块设备的扇区计数差和实际采样间隔计算。`written` 从监控启动时开始累计，包含文件系统写入，不代表整个 Host 任务的大小或源文件总大小。`pending` 是采样时尚未完成的 I/O 数量。Ctrl+C 退出不会修改 USB 或文件。

目前更新间隔固定为一秒，命令没有时间戳或更新间隔参数。重定向输出时按行记录，不使用终端覆盖控制符。Host 批次写入之间出现零速率采样是可能的。

<a id="export"></a>

### 导出已完成的批次

先结束 Host 上的复制任务，然后执行：

```bash
sudo lunbridge export
```

无需拔线。导出期间会持有生命周期锁，依次执行：

1. 检查配置后端；USB 已绑定时，先等待低流量门控通过。
2. 软断开 USB，并确认 Gadget 已释放后端。
3. 独占挂载后端的第一个分区；未启用源文件删除时以只读方式挂载。
4. 通过 rsync 按内容校验和复制。同路径内容一致则跳过，不同则以源文件覆盖；目标端独有文件保留。
5. 单独执行 checksum 校验并刷新目标文件系统。
6. 如已启用清理，删除本批次清单中的普通源文件，并刷新源文件系统；空目录保留。
7. 卸载源文件系统；仅在导出前 USB 处于绑定状态时恢复连接。

内容比较需读取两端文件，因此即使无需传输也可能耗时。类型冲突或文件系统错误可能中止导出。复制和校验期间请勿修改目标目录树。

传输或校验失败时保留源文件。已验证源文件的清理失败时，部分文件可能已经删除；重试会导出剩余文件并跳过目标端内容相同的文件。卸载失败时保持 USB 断开，需先处理仍然活动的挂载。

<a id="low-io"></a>

### 低流量门控

门控每五秒采样。满足条件的区间要求读写合计不超过 `EXPORT_IDLE_MAX_BYTES_PER_INTERVAL`，且区间两端采样的 pending I/O 都为零。检测到活动会重置低流量计时。默认要求连续三个区间满足条件，即 15 秒，门控超时为 120 秒；该超时不限制实际导出时长。

计数器是累计值，总数无需归零。采样无效或计数器重置会中止门控。门控通过不能证明 Host 缓存已刷新。`wait-idle` 只检查门控，`disconnect` 则检查门控并释放 USB；两者都不会自动触发导出。

<a id="stop-restore"></a>

### 停止并恢复原有 Gadget

```bash
sudo systemctl stop lunbridge.service
```

停止服务会移除 Gadget 并释放后端。接管前 `ORIGINAL_GADGET_SERVICE` 处于运行状态时，会恢复该服务。直接通过 `lunbridge start` 启动的实例使用以下命令停止：

```bash
sudo lunbridge stop
sudo lunbridge detach
```

`sudo lunbridge restore` 移除 LunBridge Gadget 并明确启动配置中的原有服务，即使该服务在接管前没有运行。它不会释放后端，需要时再单独执行 `detach`。同一实例应尽量统一通过 systemd 管理或直接用 CLI 管理；CLI 操作不会更新 systemd 记录的活动状态。

<a id="validation"></a>

## 测试与性能检查

在仓库根目录执行检查：

```bash
bash tests/smoke.sh
bash tests/install.sh
bash tests/export.sh
sudo bash tests/local-image.sh
```

`smoke.sh` 检查语法和关键文件。`install.sh` 使用临时目录及模拟 systemctl 检查安装和保留配置。`export.sh` 需在 Linux 上运行，通过模拟 SSH 和 USB 属性验证内容校验选择、失败保留、删除、低流量门控及生命周期行为。`local-image.sh` 是需 root 的 Linux 测试，使用新的 128 MiB 镜像执行真实 loop、分区、exFAT 挂载和刷新操作，USB 与 SSH 为模拟。

实机测试应包括 Host 识别、截图或录像写入、读回完整性、协商速率、重新连接，以及带可选清理的校验导出。这些测试不能证明所有 USB Host 都兼容。

各阶段应分开测量：

| 阶段 | 测量方式 |
| --- | --- |
| USB 写入 | Host 复制已知大小文件，记录实际耗时，并结合 `lunbridge monitor` 和 UDC `current_speed` |
| 本地或远程存储 | `fio` 仅用于独立的可丢弃测试镜像或测试卷，禁止对活动后端或系统磁盘执行写入测试 |
| 以太网 | 用 `ethtool` 查看协商速率，iperf3 测试两个方向 |
| 文件导出 | rsync 传输统计，以及包括校验和刷新在内的命令总时长 |

可选网络检查需在两端安装 iperf3，网关安装 ethtool。由服务器管理员启动一次性测试服务：

```bash
iperf3 -s -1
```

在网关选择实际网卡和服务器地址：

```bash
NETWORK_INTERFACE='eth0'
ethtool "$NETWORK_INTERFACE"
iperf3 -c storage.example -t 20
```

反向测试前，在服务器重新运行 `iperf3 -s -1`，网关执行 `iperf3 -c storage.example -R -t 20`。测试流量需符合管理员的网络策略。

5 Gbps USB 和 1 Gbps 以太网是链路能力，不等于实测文件速率。适当的千兆网络环境下，80–110 MB/s 可作为端到端顺序吞吐目标，但不是项目性能保证。报告结果时应记录硬件、线材、负载和测试条件。MB/GB 使用十进制，MiB/GiB 使用二进制，块设备写入累计值还包含元数据。

<a id="troubleshooting"></a>

## 故障排查

<a id="usb-problems"></a>

### 未识别磁盘、缺少 UDC 或 USB 速率偏低

```bash
sudo lunbridge status
ls -l /sys/class/udc
cat /sys/class/udc/*/state
cat /sys/class/udc/*/current_speed
mountpoint /sys/kernel/config
ls -la /sys/kernel/config/usb_gadget
sudo journalctl -u lunbridge.service -b --no-pager
sudo dmesg | tail -n 100
```

UDC 目录为空表示当前没有已注册的 Device Mode 控制器。检查端口角色、内核配置、硬件支持及线材。ConfigFS 已挂载不代表 UDC 已可用。`USB_MAX_SPEED` 设置的是上限，不能强制协商到指定速率。即使 Gadget 正常，也需要 Host 兼容的分区表和文件系统。

控制器被占用时，先确认所属服务或应用。适合服务接管的场景可配置 `ORIGINAL_GADGET_SERVICE` 后重新安装，否则按应用的正常流程停止。避免直接删除未知 ConfigFS Gadget。

明确恢复原有服务可执行：

```bash
sudo lunbridge restore
ORIGINAL_SERVICE='existing-gadget.service'
sudo systemctl status "$ORIGINAL_SERVICE" --no-pager
```

<a id="image-problems"></a>

### 镜像缺失或容量不符

```bash
sudo lunbridge status
findmnt --verify
sudo losetup -j /var/lib/lunbridge/storage.img
df -h /var/lib/lunbridge
```

检查 `BACKING_FILE` 及其所在挂载点，保留含文件的已有镜像。服务不会创建缺失镜像。镜像容量、文件系统容量、Host 显示单位、监控中的块写入和文件实际大小是不同指标，需要考虑分区元数据及十进制、二进制单位差异。

<a id="export-problems"></a>

### 写入停顿或导出失败

Host 和文件系统的批次写入可能导致监控出现连续零速率。Host 仍报告传输时，计数器若长时间不变，应检查 USB 状态和内核日志，不能将空闲区间当作任务完成。

SSH 失败时，以 root 身份使用配置中相同的 Host、账号、端口及身份文件测试。确认目标可写、两端 rsync 不低于 3.2，服务器提供 GNU `sync -f`。

传输、校验或目标刷新失败时会保留源文件。解决连接、权限、类型冲突、空间不足或文件系统错误后再重试。清理失败可能留下部分已删除的已验证批次。卸载失败时，重连前先处理仍活动的挂载；可用以下命令查看：

```bash
findmnt /mnt/lunbridge-export
```

<a id="iscsi-problems"></a>

### iSCSI 发现或登录失败

```bash
ip route
sudo modprobe iscsi_tcp
sudo iscsiadm -m discovery -t sendtargets -p '192.0.2.10:3260'
sudo iscsiadm -m session
```

由服务器管理员检查 Portal、Target IQN、Initiator ACL、数字 LUN 映射、防火墙及认证。确认 `ISCSI_PORTAL` 与数字地址的 by-path 条目匹配，LUN 具有 exFAT 分区。缺少传输模块时参见可选模块指南。

<a id="filesystem-problems"></a>

### 文件系统错误

检查文件系统前先停止 LunBridge，确认 UDC 已解绑且后端已释放。修复工具要求文件系统处于卸载状态，并由单一系统独占。使用发行版 exFAT 修复工具前，核实专用镜像或 LUN；USB 或其他系统仍可访问时不能修复。

<a id="maintenance"></a>

## 更新、容量调整与卸载

维护前先结束 Host 任务及正在执行的导出。在网关仓库中更新：

```bash
sudo systemctl stop lunbridge.service
git pull --ff-only
sudo ./scripts/install.sh
sudo systemctl start lunbridge.service
```

安装脚本保留管理员配置。请检查示例文件的变更，并按需更新参数。`ORIGINAL_GADGET_SERVICE` 变化后，应重新安装以刷新启动顺序 drop-in。

删除已导出源文件释放的是镜像内部空间；网关上预留镜像文件的大小不变。文件系统可用容量略小于镜像容量。调整容量时，应先导出并验证已有数据，停止并释放旧后端，在其他路径创建新镜像，更新 `BACKING_FILE` 后再启动。单纯扩展文件不能扩展分区和文件系统；迁移确认前保留旧镜像。

在仓库根目录卸载：

```bash
sudo systemctl stop lunbridge.service
sudo ./scripts/uninstall.sh
```

卸载脚本尝试停止并释放后端、禁用服务，移除可执行文件、服务单元及生成的顺序 drop-in。它保留配置、本地镜像、已导出文件、SSH 凭证及单独安装的内核模块。手动删除镜像或数据前，检查是否还有挂载或 loop 映射。已配置原有 Gadget 服务时，还应确认其已恢复。

<a id="references"></a>

## 参考资料

本文所用接口的上游资料：

- [Linux USB Gadget ConfigFS](https://docs.kernel.org/usb/gadget_configfs.html)：Gadget 创建、UDC 绑定与解绑。
- [Linux Mass Storage Gadget](https://docs.kernel.org/usb/mass-storage.html)：后端存储及其所有权要求。
- [Linux 块设备统计](https://docs.kernel.org/block/stat.html)：累计扇区计数、512 字节扇区和在途 I/O。
- [rsync 手册](https://download.samba.org/pub/rsync/rsync.html)：按校验和选择、dry-run 比较、参数保护和 `--fsync`。
- [util-linux losetup](https://man7.org/linux/man-pages/man8/losetup.8.html)：loop 映射及 `--nooverlap`。
- [systemd 服务单元](https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html)与[单元依赖](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html)：服务生命周期及挂载顺序。
- [exfatprogs](https://github.com/exfatprogs/exfatprogs)：exFAT 格式化及修复工具。
- [iperf3 文档](https://software.es.net/iperf/invoking.html)：网络吞吐量测量。

低流量阈值属于部署设置，不是 USB 或 exFAT 提供的保证。
