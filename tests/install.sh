#!/usr/bin/env bash
# Exercise installation in a disposable tree without root or systemd changes.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/project/scripts" "$TMP/project/config" "$TMP/project/systemd" "$TMP/bin" "$TMP/root/etc/systemd/system"
cp "$ROOT/scripts/lunbridge" "$ROOT/scripts/create-local-image.sh" "$TMP/project/scripts/"
cp "$ROOT/config/lunbridge.conf.example" "$TMP/project/config/"
cp "$ROOT/systemd/lunbridge.service" "$TMP/project/systemd/"
# Only the disposable installer has its privilege check and install paths changed.
sed -e 's/\[\[ $EUID -eq 0 \]\]/[[ 0 -eq 0 ]]/' \
    -e "s|/usr/local/sbin|$TMP/root/usr/local/sbin|g" \
    -e "s|/etc/lunbridge|$TMP/root/etc/lunbridge|g" \
    -e "s|/etc/systemd|$TMP/root/etc/systemd|g" \
    -e "s|/var/lib/lunbridge|$TMP/root/var/lib/lunbridge|g" \
    -e "s|/run/lunbridge|$TMP/root/run/lunbridge|g" \
    "$ROOT/scripts/install.sh" > "$TMP/project/scripts/install.sh"
cat > "$TMP/bin/systemctl" <<'SH'
#!/usr/bin/env bash
[[ $# -eq 1 && $1 == daemon-reload ]]
SH
chmod +x "$TMP/bin/systemctl"
export PATH="$TMP/bin:$PATH"
config="$TMP/root/etc/lunbridge/lunbridge.conf"
bash "$TMP/project/scripts/install.sh"
cmp "$ROOT/config/lunbridge.conf.example" "$config"
test -x "$TMP/root/usr/local/sbin/lunbridge"

# Upgrading must preserve the legacy destination and cleanup preference exactly.
cat > "$config" <<'CONFIG'
FNOS_SSH_HOST="storage.example"
FNOS_SSH_USER="export-user"
FNOS_SSH_PORT="2222"
FNOS_SSH_IDENTITY="/path/to/key"
FNOS_DESTINATION="/srv/original-destination"
EXPORT_DELETE_AFTER_SYNC="yes"
ORIGINAL_GADGET_SERVICE="existing-gadget.service"
CONFIG
cp "$config" "$TMP/expected-config"
bash "$TMP/project/scripts/install.sh"
cmp "$TMP/expected-config" "$config"
grep -q '^After=existing-gadget.service$' "$TMP/root/etc/systemd/system/lunbridge.service.d/original-gadget.conf"
LUNBRIDGE_CONFIG="$config" bash -c '
    source "$1"
    load_config
    [[ $STORAGE_SSH_HOST == storage.example && $STORAGE_SSH_USER == export-user ]]
    [[ $STORAGE_SSH_PORT == 2222 && $STORAGE_SSH_IDENTITY == /path/to/key ]]
    [[ $STORAGE_DESTINATION == /srv/original-destination && $EXPORT_DELETE_AFTER_SYNC == yes ]]
' _ "$ROOT/scripts/lunbridge"

# Explicit generic settings take precedence over legacy settings and stay intact.
cat >> "$config" <<'CONFIG'
STORAGE_SSH_HOST="new-storage.example"
STORAGE_DESTINATION="/srv/new-destination"
EXPORT_DELETE_AFTER_SYNC="no"
ORIGINAL_GADGET_SERVICE=""
CONFIG
cp "$config" "$TMP/expected-config"
bash "$TMP/project/scripts/install.sh"
cmp "$TMP/expected-config" "$config"
test ! -e "$TMP/root/etc/systemd/system/lunbridge.service.d/original-gadget.conf"
LUNBRIDGE_CONFIG="$config" bash -c '
    source "$1"
    load_config
    [[ $STORAGE_SSH_HOST == new-storage.example && $STORAGE_DESTINATION == /srv/new-destination ]]
    [[ $EXPORT_DELETE_AFTER_SYNC == no ]]
' _ "$ROOT/scripts/lunbridge"
echo 'LunBridge installer checks passed.'
