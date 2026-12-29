#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
[[ $EUID -eq 0 ]] || { echo 'run as root' >&2; exit 1; }

install -d -m 0755 /usr/local/sbin /etc/lunbridge /var/lib/lunbridge /run/lunbridge
install -m 0755 "$PROJECT_DIR/scripts/lunbridge" /usr/local/sbin/lunbridge
install -m 0755 "$PROJECT_DIR/scripts/create-local-image.sh" /usr/local/sbin/lunbridge-create-image
install -m 0644 "$PROJECT_DIR/config/lunbridge.conf.example" /etc/lunbridge/lunbridge.conf.example
if [[ ! -e /etc/lunbridge/lunbridge.conf ]]; then
    install -m 0600 "$PROJECT_DIR/config/lunbridge.conf.example" /etc/lunbridge/lunbridge.conf
    echo 'Created /etc/lunbridge/lunbridge.conf; edit it before starting LunBridge.'
fi
# Preserve existing administrator settings; runtime defaults cover absent keys.

install -m 0644 "$PROJECT_DIR/systemd/lunbridge.service" /etc/systemd/system/lunbridge.service
# Order after the administrator-selected existing gadget service, without a
# platform-specific service name in the portable unit.
ORIGINAL_GADGET_SERVICE=""
# shellcheck disable=SC1091
source /etc/lunbridge/lunbridge.conf
DROPIN_DIR=/etc/systemd/system/lunbridge.service.d
if [[ -n $ORIGINAL_GADGET_SERVICE ]]; then
    [[ $ORIGINAL_GADGET_SERVICE =~ ^[A-Za-z0-9@._-]+\.service$ ]] || { echo 'invalid original gadget service name' >&2; exit 1; }
    install -d -m 0755 "$DROPIN_DIR"
    printf '[Unit]\nAfter=%s\n' "$ORIGINAL_GADGET_SERVICE" > "$DROPIN_DIR/original-gadget.conf"
else
    rm -f "$DROPIN_DIR/original-gadget.conf"
fi
systemctl daemon-reload
echo 'Installed lunbridge. The service is not enabled or started automatically.'
