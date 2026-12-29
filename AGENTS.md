# LunBridge contributor guidance

LunBridge is a small USB Mass Storage gateway. Keep the implementation hardware agnostic and based on standard Linux interfaces.

## Principles

- Prefer KISS and YAGNI.
- Prefer Linux ConfigFS, loop devices, SSH/rsync, systemd, and shell over new frameworks or daemons. Keep open-iscsi optional.
- Default to local staging followed by a user-requested verified batch export. Do not infer host-task completion from an idle gap or start background exports.
- Use per-loop block statistics and actual elapsed sampling time for local monitoring. Terminal monitoring must overwrite one line.
- Keep reusable module build recipes in the repository; exclude vendor source bundles, generated binaries, disk images and private deployment backups.
- Keep dependencies and runtime state small.
- Do not expose the gateway's system disk.
- Keep the USB host and the storage server from mounting the same filesystem at the same time.
- Treat the Debian storage server as user operated. The project provides commands and checks but never connects to that server.
- Keep public examples free of private IP addresses, usernames, serial numbers, MAC addresses, and credentials.
- Keep documentation aligned with the implementation. Maintain README.md as the project overview, docs/guide.md for deployment and operation, and docs/iscsi.md for the optional backend. Update their complete Chinese counterparts together.
- Before mounting a LUN locally, verify that the gadget UDC is unbound and its backing file is released. Never reconnect while a backend mount remains active.
- Treat block statistics as cumulative counters. Use bounded deltas for low-I/O gating; do not require the totals to become zero. Low I/O does not prove host-cache flush.
- Delete source files only after the entire batch passes destination checksum verification and filesystem sync. Preserve sources on transfer or verification failure and test these failure paths with disposable data.

## Development rules

- Code, comments, and command names are written in English. Maintain complete English and Chinese documentation together.
- Use the configured SSH client and deployment-specific host alias when managing a gateway. Do not generate, copy, export, or modify SSH credentials.
- Never format a real disk, delete user data, alter boot firmware or device trees, change SSH authentication, or change critical network settings without explicit user confirmation.
- Test writes only against a dedicated image or test volume.
- Make gadget changes reversible and preserve the existing gadget service's recovery path.

## Repository layout

- scripts/: runtime and installation scripts
- config/: example configuration
- systemd/: service units
- README.md / README.zh-CN.md: project overview and quick start
- docs/: paired English/Chinese guides for deployment and operation, and optional iSCSI/module builds
- tests/: smoke and disposable export behavior checks
