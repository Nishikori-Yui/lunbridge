#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
bash -n "$ROOT/scripts/lunbridge" "$ROOT/scripts/install.sh" "$ROOT/scripts/uninstall.sh" "$ROOT/scripts/create-local-poc.sh" "$ROOT/scripts/create-local-image.sh" "$ROOT/scripts/build-iscsi-modules.sh" "$ROOT/tests/local-image.sh" "$ROOT/tests/export.sh"
grep -q '^ExecStart=/usr/local/sbin/lunbridge start$' "$ROOT/systemd/lunbridge.service"
grep -q 'LUNBRIDGE_BACKEND="file"' "$ROOT/config/lunbridge.conf.example"
echo 'LunBridge smoke checks passed.'
