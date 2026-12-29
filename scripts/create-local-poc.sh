#!/usr/bin/env bash
# Compatibility helper for the original 2 GiB local prototype.
set -Eeuo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec "$HERE/create-local-image.sh" "${POC_IMAGE:-${POC_DIR:-/var/lib/lunbridge}/local-poc.img}" "${POC_SIZE:-2G}"
