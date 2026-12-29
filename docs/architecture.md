# Architecture

The default data path separates USB ingestion from network export:

    USB Host -> USB Mass Storage ConfigFS -> local loop device -> GPT/exFAT image

After the user requests export:

    unbind USB and release backing -> exclusive exFAT mount -> SSH/rsync -> server directory
                                  -> checksum and sync -> source cleanup
                                  -> unmount -> reconnect USB

Local mode needs no network block session. The optional iSCSI backend substitutes a remote block device for the local loop device. Both backends use the same USB lifecycle and verified file export.

## Ownership and consistency

The USB Host owns the exFAT filesystem while the gadget is active. The gateway verifies that the UDC is unbound and the ConfigFS backing file is released before mounting the source. Only the gateway mounts the source during export. It unmounts before reopening the backing file and reconnecting USB. The storage server receives ordinary files and does not mount the exFAT source in local staging mode.

A lifecycle lock prevents overlapping control operations. Export is requested explicitly; low I/O is a gate, not a task-completion detector or proof of host-cache flush. A complete destination checksum pass and destination sync precede optional source cleanup.

## Components

The CLI creates one ConfigFS gadget with one Mass Storage LUN. Local mode attaches a regular image using a loop device with partition scanning. iSCSI mode attaches the configured remote LUN before binding the gadget to the UDC. On stop, LunBridge unbinds and removes its gadget, then starts the configured original device-mode service if that service was active before the switch.

The project uses Linux ConfigFS, loop devices, open-iscsi when selected, SSH, rsync, and systemd. It avoids a custom daemon, database, web interface, file manager, custom protocol, and background synchronization service.

## Local staging and optional iSCSI

Local staging removes the network block path from host writes, but does not guarantee a particular throughput or eliminate host/filesystem write batching. Measure USB, local storage, network, and destination performance independently on the selected equipment. iSCSI remains available for deployments that explicitly prefer remote block storage.
