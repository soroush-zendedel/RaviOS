# Phase 2 — Installer Artifact Contract

**Date:** 2026-12-06  
**Parent document:** RaviOS-Ubuntu-Native-Development-and-Bare-Metal-Dual-Boot-Architecture  
**Status:** Contract defined + packaging/validation tooling added

## Purpose

Phase 2 defines **what** the future USB installer consumes, and **how** it validates those inputs **before** any disk modification. It does not implement partitioning or dual-boot yet (Phases 3–5).

## Files added by this patch

| Path | Description |
|------|-------------|
| `docs/architecture/installer-artifact-contract.md` | Full contract: artifact set, `manifest.json` schema, versioning, pre-flight rules, mapping from current `disk.img` |
| `artifacts/install-payload.manifest.example.json` | Example manifest (v1) |
| `scripts/package-install-payload.sh` | Collect rootfs + EFI + optional docker-data seed from the running `ravios-dev` build into `artifacts/install-payload-<id>/` |
| `scripts/validate-install-payload.sh` | Run the same pre-flight checks the installer must run (no disk writes) |
| `PHASE2-installer-artifact-contract-README.md` | This guide |

## Key decisions (aligned with architecture)

1. **Whole-disk `disk.img` is not required for install.** It remains a developer convenience artifact.
2. **Install payload** = `manifest.json` + `efi/` + `rootfs.ext4` + `SHA256SUMS` (+ optional `docker-data-seed/`).
3. **Installer generates all UUIDs/PARTUUIDs** at install time; artifacts must not depend on fixed IDs.
4. **Partition roles on target** remain: EFI, RootFS A, RootFS B, persistent-state, Docker Data (even if today’s image only has one rootfs partition).
5. **Build never writes physical disks**; packaging only reads container outputs and writes under `artifacts/`.

## How to apply

```bash
cd ~/Desktop/RaviOS
# Copy files from the zip preserving paths:
#   docs/architecture/installer-artifact-contract.md
#   artifacts/install-payload.manifest.example.json
#   scripts/package-install-payload.sh
#   scripts/validate-install-payload.sh

chmod +x scripts/package-install-payload.sh scripts/validate-install-payload.sh
```

## How to produce and validate a payload (from your successful build)

```bash
# Container must be running and a full build already completed
./build.sh --status

./scripts/package-install-payload.sh
# → creates artifacts/install-payload-YYYYMMDD-HHMMSS-<pid>/

# Validate (must pass before any future installer is allowed to touch disks)
./scripts/validate-install-payload.sh artifacts/install-payload-*
```

If packaging reports that `efi-part/` is missing and only `efi-part.vfat` exists, that is acceptable for this phase; refining the EFI tree export can be a small follow-up without changing the contract.

## Phase 2 checklist

| Item | Status |
|------|--------|
| Define installable artifact format | Done (contract doc §4–§5) |
| Define versioning and compatibility checks | Done (contract doc §6) |
| Separate build output from physical installation | Done (contract doc §2; scripts never touch block devices) |
| Define installer pre-flight verification | Done (contract doc §6–§7 + `validate-install-payload.sh`) |
| Packaging script from current build outputs | Done (`package-install-payload.sh`) |
| Example / real payload validation on your machine | **You run the two commands above** |

## What is deliberately still open

Firmware matrix, final partition sizes, A/B boot integration, OverlayFS layout, Secure Boot, and identity-record format remain open design decisions (listed in the parent architecture and restated in the contract). They do not block packaging or Phase 3 disk-discovery design.

## Safety

- `package-install-payload.sh` and `validate-install-payload.sh` perform **no** writes to `/dev/sd*`, `/dev/nvme*`, or any partition.
- Do not use `dd` of `disk.img` onto a real disk as a substitute for the future installer.

## Next phase

After you have a validated install payload on disk, Phase 3 is **Disk Discovery and Planning** (enumerate disks, detect unallocated extents, require explicit target selection, reject any plan that would resize Ubuntu).
