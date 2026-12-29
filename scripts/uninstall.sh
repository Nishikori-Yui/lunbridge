#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'run as root' >&2; exit 1; }

if [[ -x /usr/local/sbin/lunbridge && -r /etc/lunbridge/lunbridge.conf ]]; then
    /usr/local/sbin/lunbridge stop || true
    /usr/local/sbin/lunbridge detach || true
fi
systemctl disable --now lunbridge.service 2>/dev/null || true
rm -f /etc/systemd/system/lunbridge.service /usr/local/sbin/lunbridge /usr/local/sbin/lunbridge-create-image
rm -f /etc/systemd/system/lunbridge.service.d/original-gadget.conf
rmdir /etc/systemd/system/lunbridge.service.d 2>/dev/null || true
systemctl daemon-reload
echo 'Removed the LunBridge executable and systemd unit. Configuration and local disk images were retained.'
