# Phase 4b — Real NVMe Free-Space Partition Write + Phase 2 Payload Install

**Date:** 2026-12-06  
**Status:** Verified on real NVMe free space (`--slot a`)  
**Depends on:** Phase 3 discovery/planning, Phase 4 loop-test identity, Phase 2 install payload

## Verified Test Summary

- Target disk: `/dev/nvme0n1` (`238.47 GiB`), using unallocated extent `[449716224, 500118192)` (`24.3 GiB`).
- Existing partitions (`p1`–`p4`) remained untouched.
- RaviOS partitions created and formatted:
  - `p5` (`RAVIOS-EFI`, `256M`, `vfat`)
  - `p6` (`RAVIOS-ROOTA`, `2G`, `ext4`)
  - `p7` (`RAVIOS-ROOTB`, `2G`, `ext4`)
  - `p8` (`RAVIOS-STATE`, `512M`, `ext4`)
  - `p9` (`RAVIOS-DOCKER`, `19.3G`, `ext4`)
- Installation identity `02508018-f8b5-4c52-a57d-96f92162da4f` written to host `artifacts/` and `/ravios/identity.json` on `/dev/nvme0n1p5`.
- Fixed FAT32 (`vfat`) copy in `scripts/install-ravios-payload.sh` (`--no-preserve=ownership,mode,timestamps` + safe mount/cleanup) and verified `--slot a --confirm-token YES-WRITE-PAYLOAD` end-to-end.

## Phase 4b Checklist

- [x] Free-extent recompute (same as Phase 3)
- [x] `sfdisk --append` only into free space
- [x] Identity on host + EFI (`/ravios/identity.json`)
- [x] PARTUUID + PARTLABEL verification before payload write
- [x] `efi/` copy onto `vfat` EFI partition without `Operation not permitted`
- [x] `rootfs.ext4` write to `--slot a` (`nvme0n1p6`)
- [x] Existing Ubuntu partitions and EFI files preserved untouched