# Optional iSCSI kernel modules

The iSCSI backend requires the kernel's `iscsi_tcp` transport. Local staging and SSH/rsync export do not use it.

Check whether the transport is already available before building modules:

```bash
sudo modprobe iscsi_tcp
```

If the module is missing, install the matching module package from the gateway's kernel distributor first. The build helper is intended for customized kernels where a suitable package is unavailable.

## Build requirements

The source tree, prepared build headers, configuration, and `Module.symvers` must match the kernel that will load the modules. The release string alone does not establish ABI compatibility. Obtain these files from the kernel distributor; `modules_prepare` alone does not generate `Module.symvers`.

Run the helper on the Linux gateway with a compiler toolchain compatible with its kernel:

```bash
sudo apt-get install --yes build-essential libelf-dev kmod
KERNEL_SOURCE="/path/to/extracted/matching-kernel-source"
OUTPUT="/tmp/lunbridge-iscsi-modules"
./scripts/build-iscsi-modules.sh "$KERNEL_SOURCE" "$OUTPUT"
```

The output directory must be new. By default, the helper builds against `/lib/modules/$(uname -r)/build`. The environment variables `KERNEL_BUILD`, `KERNEL_RELEASE`, and `JOBS` select a different build directory, expected release, or parallel job count.

## Build output

The helper links the following files from the supplied source tree into the output directory:

```text
drivers/scsi/scsi_transport_iscsi.c
drivers/scsi/libiscsi.c
drivers/scsi/libiscsi_tcp.c
drivers/scsi/iscsi_tcp.c
drivers/scsi/iscsi_tcp.h
```

It builds `scsi_transport_iscsi.ko`, `libiscsi.ko`, `libiscsi_tcp.ko`, and `iscsi_tcp.ko`, checks the release portion of each module's `vermagic`, and writes `SHA256SUMS`. Successful compilation and a matching release are preliminary checks; the kernel still validates modules when loading them.

The helper does not install or load modules. The supplied kernel source remains unchanged.

## Installation

Review the build output before installation. For a build targeting the running kernel:

```bash
KERNEL_RELEASE="$(uname -r)"
modinfo "$OUTPUT/iscsi_tcp.ko"
sudo install -d -m 0755 "/lib/modules/$KERNEL_RELEASE/extra/lunbridge"
sudo install -m 0644 "$OUTPUT"/*.ko "/lib/modules/$KERNEL_RELEASE/extra/lunbridge/"
sudo depmod -a "$KERNEL_RELEASE"
sudo modprobe iscsi_tcp
```

Follow the kernel distributor's module-signing procedure if signature enforcement is enabled. Rebuild against matching source and headers after a kernel upgrade.

## Source and licensing

The [build helper](../scripts/build-iscsi-modules.sh) is part of LunBridge and is covered by the project's [MIT License](../LICENSE). Kernel source is obtained separately, and the generated modules retain the upstream kernel's licensing terms. Neither kernel source archives nor compiled modules are distributed with LunBridge.

See the upstream [external module build guide](https://docs.kernel.org/kbuild/modules.html) and [kernel licensing documentation](https://docs.kernel.org/process/license-rules.html).
