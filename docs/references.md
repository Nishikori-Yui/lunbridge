# Implementation references

References are links to upstream documentation, not bundled copies.

- Linux USB Gadget ConfigFS documentation: https://www.kernel.org/doc/html/latest/usb/gadget_configfs.html — disabling a gadget requires writing an empty string (with a real write, such as `echo "" > UDC`). Writing zero bytes does not invoke the attribute store operation.
- Linux Mass Storage Gadget documentation: https://www.kernel.org/doc/html/latest/usb/mass-storage.html — backing storage must not be modified by another process while exported; close the LUN backing file before mounting it locally.
- rsync manual: https://download.samba.org/pub/rsync/rsync.html — `--checksum` selects updates by file content, `--fsync` flushes received files, and a separate `--checksum --dry-run` reports remaining content differences. The implementation requires rsync 3.2 or later on both ends and uses `--protect-args` for paths.
- Linux block statistics: https://www.kernel.org/doc/html/latest/block/stat.html — sector counters are cumulative and sectors are 512 bytes; in-flight requests are a current gauge. The low-I/O gate uses sector deltas and the in-flight field, not absolute counter values.

- util-linux losetup manual: https://man7.org/linux/man-pages/man8/losetup.8.html — loop devices expose regular images as block devices; --nooverlap prevents a second mapping of the same backing image.
- e2fsprogs resize2fs manual: https://man7.org/linux/man-pages/man8/resize2fs.8.html — ext4 may be grown online after its underlying partition is safely enlarged; partition starts must be preserved.

The low-I/O threshold is a deployment policy, not a USB or filesystem guarantee. The current default is 15 seconds of consecutive qualifying 5-second windows, at most 1 MiB combined traffic per window, no in-flight I/O at sampled endpoints, and a 120-second wait limit.
