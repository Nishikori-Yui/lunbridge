#!/usr/bin/env bash
# Create a new, fully reserved GPT/exFAT image; never format an existing disk.
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'run as root' >&2; exit 1; }
IMAGE="${1:-/var/lib/lunbridge/storage.img}"
SIZE="${2:-64G}"
for command in fallocate sfdisk losetup mkfs.exfat; do
    command -v "$command" >/dev/null || { echo "missing command: $command" >&2; exit 1; }
done
[[ $IMAGE == /* ]] || { echo 'image path must be absolute' >&2; exit 1; }
install -d -m 0750 "$(dirname "$IMAGE")"
# noclobber makes the create exclusive, including dangling symbolic links.
(set -o noclobber; umask 077; : > "$IMAGE") || { echo "refusing to overwrite: $IMAGE" >&2; exit 1; }
LOOP=""
cleanup() {
    local rc=$?
    trap - EXIT
    if [[ -n $LOOP ]]; then
        if ! losetup -d "$LOOP"; then exit 1; fi
        udevadm settle
    fi
    # Only this invocation's newly created image can be removed on failure.
    if [[ $rc -ne 0 ]]; then rm -f -- "$IMAGE"; fi
    exit "$rc"
}
trap cleanup EXIT
fallocate -l "$SIZE" "$IMAGE"
sfdisk "$IMAGE" <<'PARTITION'
label: gpt
type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
PARTITION
LOOP="$(losetup --find --show --partscan --nooverlap "$IMAGE")"
PART="${LOOP}p1"
for _ in {1..10}; do [[ -b $PART ]] && break; sleep 1; done
[[ -b $PART ]] || { echo "partition device did not appear: $PART" >&2; exit 1; }
mkfs.exfat -n LUNBRIDGE "$PART"
sync -f "$IMAGE"
printf 'Created reserved GPT/exFAT image: %s (%s)\n' "$IMAGE" "$SIZE"
printf 'Configure LUNBRIDGE_BACKEND=file and BACKING_FILE=%s\n' "$IMAGE"
