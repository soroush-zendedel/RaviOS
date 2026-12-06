# Phase 4b — Real NVMe Free-Space Partition Write + Phase 2 Payload Install

**Date:** 2026-12-06  
**Status:** Implementation delivered (gated by explicit confirm tokens)  
**Depends on:** Phase 3 discovery/planning, Phase 4 loop-test identity, Phase 2 install payload

## Files in this patch

| Path | Description |
|------|-------------|
| `scripts/create-ravios-partitions.sh` | **Updated** — real-disk free-extent creation behind `--confirm-token YES-WRITE-PARTITIONS` |
| `scripts/install-ravios-payload.sh` | **New** — write `rootfs.ext4` + `efi/` into identity-bound partitions behind `--confirm-token YES-WRITE-PAYLOAD` |
| `docs/linux-host-docs/PHASE4b-real-disk-and-payload-README.md` | This guide |

## Design summary

1. **Partition creation (real disk)**  
   - Recomputes free extents with the same algorithm as Phase 3.  
   - Creates five GPT partitions **only** inside the selected unallocated extent via `sfdisk --append`.  
   - Never resizes, moves, or deletes existing partitions.  
   - Formats FAT32 (EFI) + ext4 (root A/B, state, docker).  
   - Writes identity JSON to host `artifacts/` and to `/ravios/identity.json` on the new EFI volume.

2. **Payload install**  
   - Resolves partitions by **PARTUUID** from the identity record (paths may change after reboot).  
   - Verifies PARTLABEL matches `RAVIOS-<id8>-*`.  
   - Copies Phase 2 `efi/` tree into the RaviOS EFI partition (preserves identity).  
   - `dd`s `rootfs.ext4` into slot A and/or B.  
   - Optionally seeds `docker-data-seed/`.  
   - Does **not** call `efibootmgr` (Phase 5).

## Prerequisites

```bash
cd ~/Desktop/RaviOS   # or your project root
chmod +x scripts/create-ravios-partitions.sh scripts/install-ravios-payload.sh
```

Dependencies: same as Phase 4 (`sfdisk`, `mkfs.vfat`, `mkfs.ext4`, `lsblk`, `blkid`) plus `dd`, `python3`.

You need a validated Phase 2 payload:

```bash
./scripts/package-install-payload.sh
./scripts/validate-install-payload.sh artifacts/install-payload-<id>
```

## Recommended sequence

### 1) Plan (read-only)

```bash
./scripts/discover-disks.sh plan /dev/nvme0n1 --max
# or: ./scripts/discover-disks.sh plan /dev/nvme0n1 --size 24G --extent 0
```

### 2) Dry-run partition creation

```bash
./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --max --dry-run
# or with explicit size/extent:
./scripts/create-ravios-partitions.sh --device /dev/nvme0n1 --size 24G --extent 0 --dry-run
```

### 3) Create partitions on real free space

```bash
./scripts/create-ravios-partitions.sh \
  --device /dev/nvme0n1 \
  --max \
  --confirm-token YES-WRITE-PARTITIONS
```

Inspect:

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID /dev/nvme0n1
cat artifacts/install-identity-*.json
```

### 4) Dry-run payload install

```bash
./scripts/install-ravios-payload.sh \
  --identity artifacts/install-identity-<uuid>.json \
  --payload artifacts/install-payload-<id> \
  --dry-run
```

### 5) Install payload

```bash
./scripts/install-ravios-payload.sh \
  --identity artifacts/install-identity-<uuid>.json \
  --payload artifacts/install-payload-<id> \
  --slot a \
  --confirm-token YES-WRITE-PAYLOAD
```

Use `--slot both` to write the same rootfs image into A and B (useful for first dual-boot tests before A/B update logic).

## Confirm tokens (fail-closed)

| Operation | Required token |
|-----------|----------------|
| Real partition write | `YES-WRITE-PARTITIONS` |
| Payload write | `YES-WRITE-PAYLOAD` |

Wrong or missing token → script exits without writing.

## Phase 4b checklist

| Item | Status |
|------|--------|
| Free-extent recompute (same as Phase 3) | Done |
| `sfdisk --append` only into free space | Done |
| Identity on host + EFI | Done |
| PARTUUID + PARTLABEL verification before payload write | Done |
| `efi/` copy + `rootfs.ext4` dd | Done |
| Optional docker-data seed | Done |
| No Ubuntu partition/EFI modification | By construction |
| Real hardware test by user | **You run** |

## What this phase does **not** do

- Does not create UEFI boot entries (`efibootmgr`) — Phase 5  
- Does not implement A/B selection or updates — Phase 8  
- Does not shrink or touch Ubuntu partitions  
- Does not write outside the identity-bound RaviOS partitions  

## Next after successful 4b

1. Paste `lsblk` + identity snippet + payload install log.  
2. Phase 5: independent RaviOS EFI boot files + dual-boot entry while preserving Ubuntu EFI.

