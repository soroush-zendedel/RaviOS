# Phase 1 — Native Ubuntu build driver (`build.sh`)

**Date:** 2026-12-05  
**Status:** First concrete step of Workstream A (Ubuntu Native Development Migration)  
**Related architecture checklist items:**

- [ ] Recreate the `ravios-dev` container workflow.
- [ ] Establish persistent Buildroot source/output/download/cache storage.
- [ ] Verify repository and Buildroot external-tree access.
- [ ] (later) Complete a clean Buildroot build.
- [ ] Remove required-workflow dependencies on Windows, WSL2, Docker Desktop, and VMware (for the build path).

## Purpose

`build.ps1` was the Windows/PowerShell orchestrator that:

1. Ensured the four named Docker volumes exist.
2. Built / started the `ravios-dev` container via Compose.
3. Initialized the persistent Buildroot source.
4. Applied `ravios_x86_64_defconfig`.
5. Ran the full Buildroot build.
6. Converted the resulting disk image into VMware / VirtualBox VMs.

According to the approved architecture document, steps 1–5 must become the primary native Ubuntu workflow. Step 6 (VM creation) is no longer part of the required development path and is deliberately omitted from `build.sh`.

## What this patch adds

| Path | Action |
|------|--------|
| `build.sh` | **New** — native Linux driver for container lifecycle + Buildroot build |

No existing files are modified by this patch. You can drop `build.sh` into the project root alongside the existing `build.ps1` and `docker-compose.yml`.

## Behaviour of `build.sh`

```text
./build.sh                     # volumes → image → container → init → defconfig (if needed) → make
./build.sh --up                # only ensure container + Buildroot source are ready
./build.sh --refresh-config    # force re-apply ravios_x86_64_defconfig, then stop
./build.sh --clean             # remove per-build products (disk.img etc.), keep caches
./build.sh --clean-rootfs      # also remove rootfs.ext2 / rootfs.ext4
./build.sh --disk-size 16G     # passed as RAVIOS_DISK_SIZE when Docker Data is created
./build.sh --help
```

### Guarantees (aligned with architecture)

- Uses only Docker Engine named volumes (`ravios_buildroot-src|output|dl|ccache`).
- Never deletes or recreates those volumes.
- Never enumerates, partitions, formats, or writes to physical disks.
- Never invokes VMware, VirtualBox, or any hypervisor tooling.
- Reuses a running `ravios-dev` container when the image and mounts are already correct.
- Keeps the same Compose mounts and initializer as the previous Windows flow.

### What is intentionally still missing (next micro-steps)

- Native equivalents of the Chromium / WebUI `prepare-image.ps1` helpers (the pure Buildroot `make` already runs without them; offline seeds can be added later with the existing `scripts/make-image-tar.sh`).
- Explicit safety test that proves no `/dev/sd*` or partition tools are reachable from ordinary build commands.
- Removal of Windows-only assumptions from documentation and remaining scripts.

## How to apply

1. Copy `build.sh` to the root of your RaviOS source tree (same directory as `docker-compose.yml` and `build.ps1`).
2. Make it executable:
   ```bash
   chmod +x build.sh
   ```
3. First run (recommended):
   ```bash
   ./build.sh --up
   ```
   This creates the four volumes (if missing), builds the development image if needed, starts `ravios-dev`, and initializes Buildroot source.
4. Then apply config (only needed once or after external-tree changes):
   ```bash
   ./build.sh --refresh-config
   ```
5. Full build:
   ```bash
   ./build.sh
   ```

## Verification checklist for this step

After `./build.sh --up` succeeds you should see:

- `docker volume ls` lists the four `ravios_buildroot-*` volumes.
- `docker ps` shows container `ravios-dev` running.
- `docker exec ravios-dev test -f /workspace/buildroot-external/external.desc` succeeds.
- `docker exec ravios-dev test -f /workspace/buildroot/Makefile` succeeds (after initialize).

When the full `./build.sh` finishes, `/workspace/output/images/disk.img` (inside the container / volume) should exist or the build log should clearly indicate why genimage did not produce it.

## Safety note

This script does **not** perform installation onto a physical disk. Any future command that writes to real storage must be a separate, explicitly confirmed installer operation, as required by the architecture document.
