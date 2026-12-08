# Phase 3 improvements (post hardware validation)

**Date:** 2026-12-06  
**Base:** discover-disks safety + size-parse fixes  

## What changed

| # | Improvement | Behaviour |
|---|-------------|-----------|
| 1 | Suggest size on plan failure | If `--size` does not fit, error text includes largest free size and example `--size …` / `--max` |
| 2 | `plan --max` | Uses largest eligible extent (or `--extent N`), aligned down to 1 MiB |
| 3 | System-disk warning | If the disk mounts `/` or `/boot/efi`, `list` / `show` / `plan` print a clear WARNING |
| 4 | Richer `list` | Each disk shows `free extents: N, largest: …` without requiring `show` |

Still **read-only**. No partition table or filesystem writes.

## Apply

```bash
cd ~/Desktop/RaviOS
chmod +x scripts/discover-disks.sh
```

## Try on your machine

```bash
./scripts/discover-disks.sh list

./scripts/discover-disks.sh show /dev/nvme0n1
# expect system-disk WARNING + free extent + HINT with suggested --size

./scripts/discover-disks.sh plan /dev/nvme0n1 --size 32G
# expect failure with suggestion (e.g. 24GiB / --max)

./scripts/discover-disks.sh plan /dev/nvme0n1 --max
# expect full provisional plan using aligned max free space
```

## Notes

- Provisional partition sizes inside the plan are unchanged (not final product specs).
- Free-space math still uses `sfdisk -d` when possible, else `lsblk START/SIZE`.
- If layout cannot be read, the tool still refuses to treat the disk as empty.
