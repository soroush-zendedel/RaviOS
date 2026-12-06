# Phase 3 fix — safe free-space detection

**Date:** 2026-12-06  

## Problem

On the user’s machine `sfdisk -d` failed (no dump permission / non-root). The first `discover-disks.sh` treated a failed dump as an **empty partition table** and reported the **entire disk** as one free extent. That is unsafe: a later planner could propose installing over Ubuntu or NTFS.

## Fix

`scripts/discover-disks.sh` now:

1. Tries `sfdisk -d`.
2. Falls back to `lsblk -b -o START,SIZE` for partition regions.
3. If both fail → reports **UNKNOWN** and **refuses** to treat the disk as empty.
4. If partitions fill the disk → reports **no contiguous unallocated extent** (correct for this host).

## Apply

```bash
cd ~/Desktop/RaviOS
# Replace scripts/discover-disks.sh from this zip
chmod +x scripts/discover-disks.sh

./scripts/discover-disks.sh show /dev/nvme0n1
./scripts/discover-disks.sh show /dev/sda

# Expected on a full disk:
#   (no contiguous unallocated extent — disk appears fully allocated)

./scripts/discover-disks.sh plan /dev/nvme0n1 --size 32G
# Expected: ERROR exit 4 — cannot plan without resizing (forbidden)
```

Optional: `sudo ./scripts/discover-disks.sh show /dev/nvme0n1` if you want sfdisk dump as primary source; lsblk fallback should already be enough.

## Safety

Still read-only. No partition table writes.
