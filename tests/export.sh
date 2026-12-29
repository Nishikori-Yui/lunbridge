#!/usr/bin/env bash
# Run on Linux with Bash, rsync >= 3.2, and coreutils. Uses only temporary files.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/runtime" "$TMP/gadgets" "$TMP/bin"
sed -e "s|readonly RUNTIME_DIR=.*|readonly RUNTIME_DIR=\"$TMP/runtime\"|" \
    -e "s|readonly GADGET_ROOT=.*|readonly GADGET_ROOT=\"$TMP/gadgets\"|" \
    "$ROOT/scripts/lunbridge" > "$TMP/library"
source "$TMP/library"
fail() { echo "FAIL: $*" >&2; exit 1; }

# Deterministic sampling with cumulative, nonzero counters and background I/O.
# /sys/block entries are symlinks; resolve them for find.
stat_path=$(find -L /sys/block -maxdepth 2 -name stat -print -quit)
test_device="/dev/$(basename "$(dirname "$stat_path")")"
EXPORT_IDLE_SECONDS=15; EXPORT_IDLE_TIMEOUT=30; EXPORT_IDLE_MAX_BYTES_PER_INTERVAL=1048576
sleep() { :; }
read_io_sample() {
    local sample=${samples[$sample_index]:-}
    [[ -n $sample ]] || die 'test exhausted I/O samples'
    read -r IO_READS IO_WRITES IO_PENDING <<< "$sample"
    sample_index=$((sample_index + 1))
}
samples=('1000 2000 0' '1100 2100 0' '1200 2200 0' '1300 2300 0'); sample_index=0
wait_for_idle "$test_device"
[[ $sample_index == 4 ]] || fail 'background I/O was not tolerated'
samples=('1000 2000 0' '5000 2000 0' '5000 2000 0' '5000 2000 0' '5000 2000 0'); sample_index=0
wait_for_idle "$test_device"
[[ $sample_index == 5 ]] || fail 'activity did not reset timer'
samples=('1000 2000 0' '1000 2000 1' '1000 2000 0' '1000 2000 0' '1000 2000 0' '1000 2000 0'); sample_index=0
wait_for_idle "$test_device"
[[ $sample_index == 6 ]] || fail 'pending I/O did not block gate'
if (samples=('1000 2000 0' '1 2000 0'); sample_index=0; wait_for_idle "$test_device"); then fail 'counter reset allowed'; fi
if (EXPORT_IDLE_TIMEOUT=5; samples=('0 0 0' '10000 0 0'); sample_index=0; wait_for_idle "$test_device"); then fail 'timeout allowed'; fi
unset -f sleep

# Real rsync checksums over a local mock SSH transport; no actual network access.
cat > "$TMP/bin/ssh" <<'SSH'
#!/usr/bin/env bash
set -e
[[ ${1:-} != -n ]] || shift
while [[ $1 == -o || $1 == -p || $1 == -i ]]; do shift 2; done
shift # test host
if [[ $# == 1 ]]; then exec bash -c "$1"; else exec "$@"; fi
SSH
chmod +x "$TMP/bin/ssh"
export PATH="$TMP/bin:$PATH"
STORAGE_SSH_HOST=test; STORAGE_SSH_USER=''; STORAGE_SSH_PORT=22; STORAGE_SSH_IDENTITY=''
mkdir -p "$TMP/source/目录" "$TMP/destination/目录"
printf 'same' > "$TMP/source/目录/same file"
cp "$TMP/source/目录/same file" "$TMP/destination/目录/same file"
printf 'NEW1' > "$TMP/source/different"
printf 'OLD1' > "$TMP/destination/different"
touch -r "$TMP/source/different" "$TMP/destination/different"
printf 'new file' > "$TMP/source/new"
printf 'keep destination only' > "$TMP/destination/keep"
old_inode=$(stat -c %i "$TMP/destination/目录/same file")
sync_to_storage "$TMP/source" "$TMP/destination"
[[ $(stat -c %i "$TMP/destination/目录/same file") == "$old_inode" ]] || fail 'identical content was transferred again'
cmp "$TMP/source/different" "$TMP/destination/different"
[[ -f $TMP/destination/new && -f $TMP/destination/keep ]] || fail 'destination behavior incorrect'
printf './different\0./new\0./目录/same file\0' > "$TMP/manifest"
printf 'unverified' > "$TMP/source/unverified"
delete_exported_files "$TMP/source" "$TMP/manifest"
[[ -f $TMP/source/unverified && ! -f $TMP/source/new ]] || fail 'deletion ignored verified manifest'

# A failed transfer or verification must preserve source files.
rsync() { return 23; }
if sync_to_storage "$TMP/source" "$TMP/destination"; then fail 'transfer error ignored'; fi
[[ -f $TMP/source/unverified ]] || fail 'transfer failure deleted source'
rsync() {
    local arg
    for arg in "$@"; do
        if [[ $arg == -rnc ]]; then printf '>fcs....... mismatch\n'; return 0; fi
    done
    command rsync "$@"
}
if sync_to_storage "$TMP/source" "$TMP/destination"; then fail 'verification mismatch ignored'; fi
[[ -f $TMP/source/unverified ]] || fail 'verification mismatch deleted source'
unset -f rsync

# Verification process failures and destination sync failures also retain source.
rsync() {
    local arg
    for arg in "$@"; do [[ $arg != -rnc ]] || return 12; done
    command rsync "$@"
}
if sync_to_storage "$TMP/source" "$TMP/destination"; then fail 'verification exit code ignored'; fi
unset -f rsync
ssh() {
    if [[ $* == *"sync -f --"* ]]; then return 1; fi
    command ssh "$@"
}
if sync_to_storage "$TMP/source" "$TMP/destination"; then fail 'destination sync failure ignored'; fi
[[ -f $TMP/source/unverified ]] || fail 'sync failure deleted source'
unset -f ssh

# Real writes to fake ConfigFS attributes must release both USB and backing file.
USB_GADGET_NAME=test
mkdir -p "$GADGET_ROOT/test/functions/mass_storage.0/lun.0"
printf 'test-udc\n' > "$GADGET_ROOT/test/UDC"
printf '/dev/test\n' > "$GADGET_ROOT/test/functions/mass_storage.0/lun.0/file"
unbind_gadget
[[ -z $(cat "$GADGET_ROOT/test/UDC") && -z $(cat "$GADGET_ROOT/test/functions/mass_storage.0/lun.0/file") ]] || fail 'unbind did not write empty values'

# Exercise the entire export orchestration with temporary directories as mounts.
need_root() { :; }; load_config() { :; }; require_configfs() { :; }
assert_backend_unmounted() { :; }; validate_backend() { :; }
backend_partition() { echo /dev/test1; }; wait_for_idle() { :; }
ensure_usb_host_disconnected() { :; }
EXPORT_MOUNTPOINT="$TMP/export-mount"; STORAGE_DESTINATION="$TMP/export-destination"
LUNBRIDGE_BACKEND=iscsi; EXPORT_DELETE_AFTER_SYNC=yes
printf '/dev/test\n' > "$RUNTIME_DIR/backend.device"
mount_exfat() { mkdir -p "$3"; printf payload > "$3/video"; }
umount() { [[ ! -f $TMP/fail-unmount ]]; }
bind_gadget() { touch "$TMP/reconnected"; }
printf 'test-udc\n' > "$GADGET_ROOT/test/UDC"
do_export
[[ ! -f $EXPORT_MOUNTPOINT/video && -f $STORAGE_DESTINATION/video && -f $TMP/reconnected ]] || fail 'successful batch did not delete/reconnect'
rm "$TMP/reconnected"
printf 'test-udc\n' > "$GADGET_ROOT/test/UDC"
sync_to_storage() { return 1; }
if (do_export); then fail 'export ignored copy failure'; fi
[[ -f $EXPORT_MOUNTPOINT/video && -f $TMP/reconnected ]] || fail 'failure did not retain source/reconnect'
rm "$TMP/reconnected"
printf 'test-udc\n' > "$GADGET_ROOT/test/UDC"
touch "$TMP/fail-unmount"
if (do_export); then fail 'export ignored unmount failure'; fi
[[ ! -f $TMP/reconnected ]] || fail 'reconnected a mounted filesystem'
# Lock contention is tested against temporary paths and a harmless mock command.
reconnect() { touch "$TMP/lock-bypassed"; }
(
    flock -x 8
    if (main reconnect); then fail 'operation lock allowed overlap'; fi
) 8>"$RUNTIME_DIR/operation.lock"
[[ ! -e $TMP/lock-bypassed ]] || fail 'locked command executed'
main reconnect
[[ -e $TMP/lock-bypassed ]] || fail 'unlocked command did not execute'

# Invalid gate settings fail while loading configuration, before any action.
for setting in 'EXPORT_IDLE_SECONDS="abc"' 'EXPORT_IDLE_SECONDS="1"' 'EXPORT_IDLE_TIMEOUT="10"' 'EXPORT_IDLE_MAX_BYTES_PER_INTERVAL="-1"' 'EXPORT_DELETE_AFTER_SYNC="maybe"'; do
    printf '%s\n' "$setting" > "$TMP/invalid-config"
    if LUNBRIDGE_CONFIG="$TMP/invalid-config" bash -c 'source "$1"; load_config' _ "$TMP/library"; then
        fail "invalid setting accepted: $setting"
    fi
done
echo 'LunBridge export behavior checks passed.'
