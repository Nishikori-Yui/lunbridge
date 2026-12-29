#!/usr/bin/env bash
# Compile optional modules from an exact matching Linux source tree. No install/load.
set -Eeuo pipefail
[[ $# -eq 2 ]] || { echo 'Usage: build-iscsi-modules.sh MATCHING_KERNEL_SOURCE NEW_OUTPUT_DIRECTORY' >&2; exit 1; }
SOURCE="$(readlink -f "$1")"
OUTPUT="$2"
KERNEL_RELEASE="${KERNEL_RELEASE:-$(uname -r)}"
KERNEL_BUILD="${KERNEL_BUILD:-/lib/modules/$KERNEL_RELEASE/build}"
[[ -r $KERNEL_BUILD/Module.symvers ]] || { echo 'matching prepared headers and Module.symvers are required' >&2; exit 1; }
[[ ! -e $OUTPUT ]] || { echo 'output directory must not exist' >&2; exit 1; }
mkdir -p "$OUTPUT"
OUTPUT="$(readlink -f "$OUTPUT")"
for file in scsi_transport_iscsi.c libiscsi.c libiscsi_tcp.c iscsi_tcp.c iscsi_tcp.h; do
    [[ -f $SOURCE/drivers/scsi/$file ]] || { echo "missing source file: $file" >&2; exit 1; }
    ln -s "$SOURCE/drivers/scsi/$file" "$OUTPUT/$file"
done
cat > "$OUTPUT/Kbuild" <<'KBUILD'
obj-m += scsi_transport_iscsi.o libiscsi.o libiscsi_tcp.o iscsi_tcp.o
KBUILD
make -C "$KERNEL_BUILD" M="$OUTPUT" -j"${JOBS:-2}" modules
for module in scsi_transport_iscsi libiscsi libiscsi_tcp iscsi_tcp; do
    release="$(modinfo -F vermagic "$OUTPUT/$module.ko")"
    [[ ${release%% *} == "$KERNEL_RELEASE" ]] || { echo "vermagic mismatch: $release" >&2; exit 1; }
done
sha256sum "$OUTPUT"/*.ko > "$OUTPUT/SHA256SUMS"
printf 'Modules compiled and release checked in %s; nothing installed or loaded.\n' "$OUTPUT"
