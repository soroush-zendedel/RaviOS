# Phase 3 — Disk Discovery and Planning

**Date:** 2026-12-06  
**Status:** Design + read-only host prototype  
**Safety:** No writes to partition tables, filesystems, or block devices

## Files in this patch

| Path | Description |
|------|-------------|
| `docs/architecture/disk-discovery-and-planning.md` | Phase 3 rules: identity, extents, size selection, plan presentation |
| `scripts/discover-disks.sh` | Read-only discovery and provisional planner |
| `PHASE3-disk-discovery-and-planning-README.md` | This guide |

## Architecture alignment

- Only **already-unallocated contiguous** space is eligible.
- **Explicit** disk selection required; no silent disk choice.
- Plans that need resize/move of Ubuntu (or any existing) partitions are **rejected**.
- Tool only **displays** a provisional plan; Phase 4 will create partitions.

Provisional sizes inside `plan` (256 MiB EFI, 2×2 GiB rootfs, 512 MiB state, rest docker-data) are **placeholders** until the parent architecture finalizes minimums. They are labeled provisional in output.

## Apply

```bash
cd ~/Desktop/RaviOS
# Copy from zip preserving paths, then:
chmod +x scripts/discover-disks.sh
```

Optional (recommended for accurate free extents):

```bash
sudo apt-get install -y util-linux   # provides sfdisk; usually already installed
# bc is used for human-readable sizes in plan mode
sudo apt-get install -y bc
```

## Commands (all read-only)

```bash
# Overview of all disks
./scripts/discover-disks.sh list

# Detail + unallocated extents for one disk
./scripts/discover-disks.sh show /dev/nvme0n1

# Provisional plan inside eligible free space (NOT written)
./scripts/discover-disks.sh plan /dev/nvme0n1 --size 32G

# Choose a specific free extent index from "show"
./scripts/discover-disks.sh plan /dev/nvme0n1 --size 16G --extent 0
```

Use **your** device names from `list` (nvme0n1, sda, …). Prefer confirming identity via the printed `by-id` path.

## Expected outcomes

| Situation | Behaviour |
|-----------|-----------|
| Enough free contiguous space | Plan printed; exit 0; disk unchanged |
| Size larger than any free extent | Error exit 4; disk unchanged |
| Not a whole-disk path | Error; disk unchanged |
| sfdisk missing | `list`/`show` still work; extent math limited until sfdisk is available |

## Phase 3 checklist

| Item | Status |
|------|--------|
| Enumerate disks and tables | Prototype: `list` / `show` |
| Identify OS/EFI partitions (info) | Via lsblk columns |
| Detect contiguous unallocated extents | Via sfdisk -d gaps |
| Explicit target selection | User passes device path |
| User-selectable size | `--size` |
| Reject resize-based layouts | Only free extents accepted |
| Present full plan before confirm | `plan` output |
| Real-machine exercise | **You run the commands above** |

## What this will never do

- `sfdisk` write, `parted resize`, `mkfs`, `wipefs`, `dd` to a disk
- Delete or modify Ubuntu partitions
- Treat `disk.img` as a physical install target

## Next

After you run `list`, `show`, and (if free space allows) `plan` on your machine and paste the output, Phase 3 is validated on hardware and we can design Phase 4 (partition creation + installation identity) still behind an explicit confirm gate.
