#!/usr/bin/env bash
# Root-only Linux integration test. Uses a new 128 MiB image and fake USB/SSH.
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'run as root on a Linux test gateway' >&2; exit 1; }
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
cleanup() {
    local rc=$?
    trap - EXIT
    if mountpoint -q "$TMP/mount"; then umount "$TMP/mount" || exit 1; fi
    if [[ -f $TMP/runtime/backend.device ]]; then
        losetup -d "$(cat "$TMP/runtime/backend.device")" || exit 1
        udevadm settle
    fi
    rm -rf "$TMP"
    exit "$rc"
}
trap cleanup EXIT
mkdir -p "$TMP/runtime" "$TMP/gadgets/test/functions/mass_storage.0/lun.0" "$TMP/bin" "$TMP/mount" "$TMP/destination"
cat > "$TMP/config" <<CONFIG
LUNBRIDGE_BACKEND="file"
BACKING_FILE="$TMP/storage.img"
USB_GADGET_NAME="test"
STORAGE_SSH_HOST="test"
STORAGE_DESTINATION="$TMP/destination"
EXPORT_MOUNTPOINT="$TMP/mount"
EXPORT_DELETE_AFTER_SYNC="yes"
CONFIG
sed -e "s|readonly RUNTIME_DIR=.*|readonly RUNTIME_DIR=\"$TMP/runtime\"|" \
    -e "s|readonly GADGET_ROOT=.*|readonly GADGET_ROOT=\"$TMP/gadgets\"|" \
    "$ROOT/scripts/lunbridge" > "$TMP/library"
export LUNBRIDGE_CONFIG="$TMP/config"
source "$TMP/library"
# Stub only external USB controller selection and SSH transport. All loop,
# partition, mount, checksum, deletion, ownership checks and fsync are real.
select_udc() { printf 'test-udc\n'; }
cat > "$TMP/bin/ssh" <<'SSH'
#!/usr/bin/env bash
set -e
[[ ${1:-} != -n ]] || shift
while [[ $1 == -o || $1 == -p || $1 == -i ]]; do shift 2; done
shift
if [[ $# == 1 ]]; then exec bash -c "$1"; else exec "$@"; fi
SSH
chmod +x "$TMP/bin/ssh"
export PATH="$TMP/bin:$PATH"
bash "$ROOT/scripts/create-local-image.sh" "$TMP/storage.img" 128M >/dev/null
# Refusing an existing image is part of the creator's contract.
if bash "$ROOT/scripts/create-local-image.sh" "$TMP/storage.img" 128M; then
    echo 'existing image was overwritten' >&2; exit 1
fi
attach
device=$(cat "$RUNTIME_DIR/backend.device")
validate_backend "$device"
first_device=$device
attach
[[ $(cat "$RUNTIME_DIR/backend.device") == "$first_device" ]]
partition=$(backend_partition "$device")
[[ -b $partition ]]
printf '\n' > "$GADGET_ROOT/test/UDC"
printf '\n' > "$GADGET_ROOT/test/functions/mass_storage.0/lun.0/file"
mount_exfat rw,nosuid,nodev,noexec "$partition" "$EXPORT_MOUNTPOINT"
mkdir -p "$EXPORT_MOUNTPOINT/原始目录"
printf 'hello world\n' > "$EXPORT_MOUNTPOINT/原始目录/test file.txt"
dd if=/dev/urandom of="$EXPORT_MOUNTPOINT/video.bin" bs=1M count=12 status=none
expected=$(sha256sum "$EXPORT_MOUNTPOINT/video.bin" | cut -d ' ' -f1)
# Refuse to reconnect even though ConfigFS appears unbound, while mounted.
if (bind_gadget); then echo 'USB bound while source was mounted' >&2; exit 1; fi
[[ -z $(cat "$GADGET_ROOT/test/UDC") ]]
umount "$EXPORT_MOUNTPOINT"
bind_gadget
# A forged source loop must not match an unrelated configured image.
if (BACKING_FILE="$TMP/other.img"; validate_backend "$device"); then
    echo 'wrong loop accepted' >&2; exit 1
fi
do_export
[[ $(sha256sum "$STORAGE_DESTINATION/video.bin" | cut -d ' ' -f1) == "$expected" ]]
[[ -f $STORAGE_DESTINATION/原始目录/test\ file.txt ]]
[[ $(cat "$GADGET_ROOT/test/UDC") == test-udc ]]
! mountpoint -q "$EXPORT_MOUNTPOINT"
unbind_gadget
mount_exfat ro,nosuid,nodev,noexec "$partition" "$EXPORT_MOUNTPOINT"
[[ -z $(find "$EXPORT_MOUNTPOINT" -type f -print -quit) ]]
umount "$EXPORT_MOUNTPOINT"
# No source files remain after unmount/reopen. Detach must release only this loop.
rm -rf "$GADGET_ROOT/test"
detach
[[ ! -f $RUNTIME_DIR/backend.device ]]
if losetup --noheadings --output BACK-FILE "$device" 2>/dev/null | grep -q "$TMP/storage.img"; then
    echo 'loop mapping still attached' >&2; exit 1
fi
echo 'LunBridge local-image export integration checks passed.'
