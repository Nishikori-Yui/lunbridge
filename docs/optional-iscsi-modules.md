# Optional iSCSI kernel modules and publication

The default local-staging backend does not use open-iscsi or the iSCSI TCP transport. Optional transport modules can remain installed without an active session. This helper is for kernels that omit the transport and is not part of normal local deployment.

## Reproducible compilation

Provide the exact matching Linux source release and the installed, prepared headers for the running kernel. Their configuration, generated headers and Module.symvers must match the running kernel ABI. A matching release string alone is not sufficient. Do not substitute generic distribution headers for a customized kernel.

```bash
sudo apt-get install --yes build-essential libelf-dev kmod
# Obtain matching source and headers from the kernel distributor.
KERNEL_SOURCE="/path/to/extracted/matching-kernel-source"
OUTPUT="/tmp/lunbridge-iscsi-modules"
./scripts/build-iscsi-modules.sh "$KERNEL_SOURCE" "$OUTPUT"
```

The output directory must not exist. The helper creates a module target list, symlinks the four upstream C files and their local header into a new build directory, and compiles against `/lib/modules/$(uname -r)/build`. It checks each module's vermagic release and records hashes. It does not install or load anything, change kernel source, disable signature enforcement, change boot configuration, or rebuild the whole kernel. KERNEL_BUILD, KERNEL_RELEASE and JOBS may be set explicitly when needed.

The four modules are scsi_transport_iscsi, libiscsi, libiscsi_tcp and iscsi_tcp. The helper is designed to compile them against a deployment's matching installed headers. Run it and verify the output before installing anything.

If selecting iSCSI later, inspect the resulting modules and install them deliberately:

```bash
KERNEL_RELEASE="$(uname -r)"
sudo install -d -m 0755 "/lib/modules/$KERNEL_RELEASE/extra/lunbridge"
sudo install -m 0644 "$OUTPUT"/*.ko "/lib/modules/$KERNEL_RELEASE/extra/lunbridge/"
sudo depmod -a "$KERNEL_RELEASE"
sudo modprobe iscsi_tcp
```

Use the platform's normal module signing procedure when signature enforcement requires it. Rebuild against matching headers after a kernel upgrade. Loading is unnecessary while LUNBRIDGE_BACKEND=file.

## What belongs in Git

Keep the original LunBridge shell helper, build instructions, dependency/version notes and narrowly scoped patches, if any. The tested helper reuses upstream source without modifying it. Keep downloaded source bundles, object files, .ko binaries, disk images, private kernel/configuration backups and SSH identities outside Git; .gitignore excludes common artifacts.

Original LunBridge code and documentation are licensed under the [MIT License](../LICENSE). Linux source and derived kernel modules retain their upstream license obligations; the project license does not relicense upstream kernel code. This repository includes the build helper and instructions only, without kernel source archives or compiled modules.

Upstream guidance: https://www.kernel.org/doc/html/latest/process/license-rules.html
