# Phase 1b — Pre-Phase-2 improvements (build.sh v2 + artifact inspection)

**Date:** 2026-12-06  
**Status:** Completed successfully after first full native build  
**Depends on:** Phase 1 `build.sh` (container workflow + first successful `disk.img`)

## What this change set does

After the first successful native Ubuntu Buildroot build, these small, safe improvements were applied **before** starting Phase 2 (Installer Artifact Contract).

| Item | Purpose |
|------|---------|
| Updated `build.sh` | Silences Compose Bake/buildx warning, adds `--export-image` and `--status`, improves `--clean`, warns about non-executable board scripts |
| Artifact inspection guide | Safe, read-only commands to examine the generated `disk.img` partition layout on the host |
| Documentation | This README records the changes and the recommended verification steps |

No architecture decisions for the installer were changed. Physical-disk installation remains out of scope.

## Files in this patch

| Path | Action |
|------|--------|
| `build.sh` | **Replaced** with improved version (drop-in over the previous Phase 1 `build.sh`) |
| `PHASE1b-pre-phase2-improvements-README.md` | This file |

## New / improved `build.sh` options

```text
./build.sh --status          # volumes, container state, disk.img presence
./build.sh --export-image    # copy disk.img → ./artifacts/disk.img
./build.sh --clean           # remove disk.img, docker-data.ext4, genimage temps, etc.
./build.sh --clean-rootfs    # also remove rootfs.ext2 / rootfs.ext4
```

`COMPOSE_BAKE=false` is set so the “buildx isn’t installed” warning no longer appears.

The script still **never** touches physical disks or partition tables.

## Recommended verification (do this now)

### 1. Update the script on the host

```bash
cd ~/Desktop/RaviOS
# Replace build.sh with the version from this patch, then:
chmod +x build.sh
./build.sh --status
```

### 2. Export the image to the host bind mount

```bash
./build.sh --export-image
ls -lh artifacts/disk.img
```

### 3. Inspect partition table (read-only)

```bash
# Partition table overview
fdisk -l artifacts/disk.img

# Or with parted
parted artifacts/disk.img unit MiB print

# Optional: attach read-only loop device and list
sudo losetup -fP --show artifacts/disk.img
# note the loop device name, e.g. /dev/loop0
lsblk /dev/loop0
sudo fdisk -l /dev/loop0
# when finished:
sudo losetup -d /dev/loop0
```

Expected rough layout (from the successful build log):

- EFI partition (~256 MiB, vfat)
- RootFS partition (~1.3 GiB in the 16G example)
- Docker Data partition (remaining space, ext4, label `revayat` in current post-image)

Exact sizes depend on `RAVIOS_DISK_SIZE` / `RAVIOS_DOCKER_DATA` used at build time.

### 4. Optional: offline app seeds (not required for Phase 2 start)

Warnings about missing `image/image.tar` under `artifacts/ravios-apps/*` are non-fatal.  
When you want offline seeds:

```bash
./scripts/make-image-tar.sh portainer/portainer-ce:lts   artifacts/ravios-apps/portainer
./scripts/make-image-tar.sh getarcaneapp/manager:latest artifacts/ravios-apps/arcane
# … then re-run a build if you need them embedded in docker-data.ext4
```

## Checklist update (Phase 1)

| Item | Status |
|------|--------|
| Recreate `ravios-dev` container workflow | Done |
| Persistent Buildroot volumes + restored dl cache | Done |
| Clean Buildroot build producing `disk.img` | Done |
| Verify artifact location / basic layout | Do with steps above |
| Ordinary build never writes physical disks | Done (by design) |
| Remove Windows/WSL/VMware from required build path | Done for the primary path (`build.sh`) |

## Safety reminder

All commands in this README that examine `disk.img` are **read-only**.  
Do not use `dd`, `wipefs`, or any write operation against a real `/dev/sd*` or `/dev/nvme*` device.  
Physical installation belongs to the future USB installer (Phase 2+).

## Next

After you have run `--export-image` and `fdisk -l` (and optionally confirmed the three partitions), Phase 1 is solid enough to begin **Phase 2 — Installer Artifact Contract** when you are ready.
