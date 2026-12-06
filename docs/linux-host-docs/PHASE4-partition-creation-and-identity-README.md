# Phase 4 — Partition Creation and Installation Identity

**Date:** 2026-12-06  
**Status:** Design complete + **loop-test** prototype (safe default)  
**Real NVMe write:** intentionally **not** enabled until loop-test succeeds

## Files

| Path | Description |
|------|-------------|
| `docs/architecture/partition-creation-and-identity.md` | Sizes, GPT labels, identity JSON, algorithm, safety gates |
| `scripts/create-ravios-partitions.sh` | Creates 5 RaviOS partitions + identity (loop-test) |
| `PHASE4-partition-creation-and-identity-README.md` | This guide |

## Design summary

- Five roles: **efi**, **rootfs-a**, **rootfs-b**, **persistent-state**, **docker-data**
- Provisional sizes (same as Phase 3 plan): 256MiB / 2GiB / 2GiB / 512MiB / remainder
- Unique `install_id` (UUID); PARTLABEL `RAVIOS-<id8>-*`
- Identity JSON on host `artifacts/install-identity-<uuid>.json` and on EFI at `/ravios/identity.json`
- Ubuntu partitions never resized or deleted

## Apply

```bash
cd ~/Desktop/RaviOS
chmod +x scripts/create-ravios-partitions.sh
```

Dependencies: `sfdisk`, `mkfs.vfat`, `mkfs.ext4`, `losetup`, `blkid` (usually `util-linux`, `dosfstools`, `e2fsprogs`).

## 1) Safe path — loop test (do this first)

```bash
./scripts/create-ravios-partitions.sh --loop-test
# or larger:
./scripts/create-ravios-partitions.sh --loop-test --size 10G
```

This will:

1. Create a sparse image under `artifacts/ravios-phase4-loop-*.img`
2. Write a GPT with five RaviOS partitions
3. Format FAT32 + ext4
4. Write identity JSON (host + inside EFI)
5. Leave a loop device attached for inspection

Inspect:

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID /dev/loopN   # N from script output
cat artifacts/install-identity-*.json
sudo losetup -d /dev/loopN   # when finished
```

Dry-run (no file):

```bash
./scripts/create-ravios-partitions.sh --loop-test --dry-run
```

## 2) Real disk (not enabled yet)

```bash
./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --max --dry-run
```

Actual writes to physical free space require a **follow-up patch** after you confirm loop-test success. That path will demand:

```text
--confirm-token YES-WRITE-PARTITIONS
```

and will only create partitions inside Phase-3-eligible unallocated extents.

## Phase 4 checklist

| Item | Status |
|------|--------|
| Document provisional sizes | Done |
| Define EFI / A / B / state / docker creation | Done |
| UUID/PARTUUID + identity record | Done |
| Loop-test implementation | Done (you run) |
| Real-disk write | Deferred by design |

## What this phase does **not** do

- Does not install `rootfs.ext4` or EFI boot files from the Phase 2 payload
- Does not call `efibootmgr` or touch Ubuntu’s ESP contents
- Does not implement A/B updates

## Next after successful loop-test

1. Paste loop-test output (lsblk + identity snippet).  
2. Optionally add real-disk free-extent creation behind the confirm token.  
3. Then payload write (rootfs/EFI) as a Phase 4b or start Phase 5 boot integration.
