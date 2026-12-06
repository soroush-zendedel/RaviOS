# RaviOS Installer Artifact Contract

**Document type:** Phase 2 implementation baseline  
**Status:** Approved for implementation design (open items listed explicitly)  
**Date:** 2026-12-06  
**Parent architecture:** RaviOS-Ubuntu-Native-Development-and-Bare-Metal-Dual-Boot-Architecture  
**Phase:** 2 — Installer Artifact Contract

---

## 1. Purpose

This document defines the **installable artifact format** that a future USB-bootable RaviOS installer consumes.

It satisfies Phase 2 checklist items:

- Define the installable artifact format consumed by the USB installer.
- Define artifact versioning and compatibility checks.
- Separate build output generation from physical installation.
- Define how the installer verifies that all required artifacts are present before modifying a disk.

**Non-goals of this phase**

- Implementing the USB installer UI or partitioning logic (Phases 3–5).
- Finalizing partition sizes, firmware matrix, or Secure Boot (still open design decisions).
- Making the whole-disk `disk.img` the mandatory installation input.

---

## 2. Core separation rule

| Operation | Who | May touch physical disks? |
|-----------|-----|---------------------------|
| Build (`./build.sh`, Buildroot, genimage) | Development host / `ravios-dev` | **No** |
| Produce installer media (ISO) | Development host, explicit command | Only the USB/ISO image file the user selected |
| Install onto a machine | USB installer, after explicit disk selection + confirmation | Only partitions it creates and positively identifies as RaviOS-owned |

A normal `./build.sh` run must continue to produce artifacts only. It must never enumerate or write host block devices.

---

## 3. Relationship to current `disk.img`

The current Buildroot + post-image pipeline produces a **convenience whole-disk image**:

```text
disk.img (GPT)
  ├─ efi          (~256 MiB, FAT)
  ├─ rootfs       (ext4, single slot today)
  └─ docker-data  (ext4)
```

This image is useful for:

- Development smoke-tests
- VM import (optional, non-required)
- Verifying genimage layout

It is **not** the mandatory input of the bare-metal dual-boot installer.

The installer contract below is designed so that:

1. The build can emit **component artifacts** (and optionally still emit `disk.img`).
2. The installer creates the on-target layout (including future RootFS A/B + persistent-state) and generates installation-specific UUIDs/PARTUUIDs.
3. Fixed UUIDs embedded in a prebuilt `disk.img` are never relied on for a real multi-install or dual-boot deployment.

---

## 4. Installable artifact set (contract)

A **RaviOS install payload** is a directory (or packed archive) that contains at least the following:

### 4.1 Required files

| Relative path | Description |
|---------------|-------------|
| `manifest.json` | Machine-readable contract (see §5). Required. |
| `efi/` | Independent RaviOS EFI payload (GRUB or other bootloader files, kernel, etc.) ready to be copied into a new RaviOS EFI partition. Must not assume Ubuntu’s ESP path. |
| `rootfs.ext4` (or `rootfs.ext2` + documented conversion) | Immutable system root image for **one** RootFS slot. Installer will write this image into RootFS A and/or B as appropriate. |
| `SHA256SUMS` | SHA-256 digests of every required payload file listed in the manifest. |

### 4.2 Optional but recommended

| Relative path | Description |
|---------------|-------------|
| `docker-data-seed/` | Tree to seed into a new Docker Data partition (app metadata, optional offline image tarballs under `ravios-apps/.../image/`). Absence is allowed; installer creates an empty Docker Data filesystem. |
| `kernel` / `initrd` | If not already inside `efi/`; exact layout is an implementation detail of the EFI payload. |
| `sbom.json` or package list | Optional transparency; not required for install. |

### 4.3 Explicitly out of scope as required install inputs

- A pre-partitioned whole-disk `disk.img`
- Ubuntu EFI files or Ubuntu partition UUIDs
- Host-specific paths (`/dev/sd*`, Windows paths, etc.)

---

## 5. `manifest.json` schema (v1)

```json
{
  "contract_version": 1,
  "product": "RaviOS",
  "os_version": "2026.08.2-ravi.1",
  "build_id": "20261206-011500-12345",
  "architecture": "x86_64",
  "min_installer_version": "0.1.0",
  "artifacts": {
    "efi": {
      "path": "efi",
      "type": "directory",
      "sha256": null
    },
    "rootfs": {
      "path": "rootfs.ext4",
      "type": "ext4-image",
      "sha256": "<hex>",
      "size_bytes": 1396703232
    },
    "docker_data_seed": {
      "path": "docker-data-seed",
      "type": "directory",
      "sha256": null,
      "required": false
    }
  },
  "partition_roles": [
    "efi",
    "rootfs-a",
    "rootfs-b",
    "persistent-state",
    "docker-data"
  ],
  "notes": {
    "rootfs_slots": "Installer must support writing the single rootfs image into A and/or B. Dual-slot layout is required by architecture; first installer release must not assume a single rootfs partition on target.",
    "uuid_policy": "Installer generates all filesystem UUIDs and GPT PARTUUIDs at install time. Artifacts must not require fixed UUIDs to boot after install.",
    "disk_img": "Optional whole-disk disk.img may ship alongside this payload for developers; it is not part of the install contract."
  }
}
```

### Field rules

- `contract_version` — integer; installer rejects unknown major contract versions.
- `os_version` — human- and machine-oriented product version string.
- `build_id` — unique per CI/local build (timestamp + pid or git describe).
- `architecture` — currently only `x86_64` is in scope.
- `min_installer_version` — semver; installer refuses payloads that demand a newer installer.
- Every **required** artifact listed under `artifacts` must exist on disk and match `sha256` when `sha256` is non-null.
- Directory artifacts may set `"sha256": null`; the installer still verifies path existence and, if present, entries in `SHA256SUMS` for individual files inside.

---

## 6. Versioning and compatibility checks

### 6.1 Compatibility matrix (installer side)

Before any partition table modification the installer must:

1. Parse `manifest.json`.
2. Reject if `contract_version` is unsupported.
3. Reject if `architecture` is not supported by this installer build.
4. Reject if installer semver &lt; `min_installer_version`.
5. Verify every required path exists.
6. Verify SHA-256 for every file that has a digest in the manifest or `SHA256SUMS`.
7. Display to the user: product name, `os_version`, `build_id`, architecture, and the planned partition roles.

Only after the user explicitly selects a target disk **and** confirms the plan may the installer write.

### 6.2 Build side versioning

The build system (future extension of `./build.sh` or a dedicated `./package-install-payload.sh`) must:

- Emit `manifest.json` with a fresh `build_id`.
- Populate digests in `SHA256SUMS` and in the manifest for file artifacts.
- Never embed host disk identifiers.

---

## 7. How the installer uses artifacts (contract behaviour)

High-level sequence (implementation belongs to later phases):

1. **Discover** — user boots installer USB; installer enumerates disks (Phase 3).
2. **Validate payload** — §6 checks; stop on failure (no disk writes).
3. **Plan** — user picks disk + size within unallocated space; installer proposes EFI + RootFS A + RootFS B + persistent-state + Docker Data (Phase 3–4).
4. **Create partitions** — only inside the selected unallocated extent; generate new UUIDs/PARTUUIDs (Phase 4).
5. **Write**
   - Format EFI partition; copy `efi/` contents.
   - Write `rootfs` image into RootFS A (and optionally prepare B empty or mirrored per update policy).
   - Format persistent-state and Docker Data; optionally copy `docker-data-seed/`.
6. **Identity** — persist installation identity record tying the new PARTUUIDs together (Phase 4).
7. **Boot entry** — create independent RaviOS EFI boot entry without overwriting Ubuntu’s (Phase 5).

If any required artifact is missing or digest mismatches, the installer **stops before step 4**.

---

## 8. Mapping from today’s build outputs

| Current build output | Role under this contract |
|----------------------|---------------------------|
| `/workspace/output/images/disk.img` | Developer convenience only; not required by installer |
| `/workspace/output/images/rootfs.ext2` (and symlink rootfs.ext4) | Candidate source for the `rootfs` artifact (may need explicit export/conversion step) |
| `/workspace/output/images/efi-part.vfat` or `efi-part/` tree | Candidate source for the `efi/` directory artifact |
| `/workspace/output/images/docker-data-root/` | Candidate source for `docker-data-seed/` |
| `artifacts/ravios-apps/**` | Optional content under docker-data-seed |

**Gap to close in a later micro-phase (still Phase 2 work, not Phase 3):**  
Add a packaging step (e.g. `./build.sh --package-install-payload` or `scripts/package-install-payload.sh`) that:

1. Collects rootfs + efi tree + optional seed into `artifacts/install-payload-<build_id>/`
2. Writes `manifest.json` + `SHA256SUMS`
3. Leaves `disk.img` untouched for developers

That packaging step still must not touch physical disks.

---

## 9. Verification checklist (Phase 2 acceptance)

- [x] Installable artifact format defined (this document §4–§5)
- [x] Versioning and compatibility checks defined (§6)
- [x] Build vs physical install separation restated and binding (§2)
- [x] Installer pre-flight verification rules defined (§6, §7)
- [ ] Packaging script that emits a payload directory from current Buildroot outputs (next concrete task)
- [ ] Example `manifest.json` generated from a real build (after packaging script exists)
- [ ] CI or local test that validates a payload with the same checks the installer will run (can be a small `scripts/validate-install-payload.sh`)

---

## 10. Open design decisions (unchanged from parent architecture)

These remain open and must not be silently assumed by the packaging script:

1. Firmware support matrix (UEFI-only vs + legacy BIOS)
2. Final minimum/recommended partition sizes
3. Exact EFI bootloader paths and A/B selection mechanism
4. Persistent-state OverlayFS layout details
5. Docker Data retention policy on reinstall
6. Installation identity record format and storage location
7. Secure Boot model

The artifact contract is intentionally independent of those decisions so packaging can proceed.

---

## 11. Summary

**Build** produces versioned, hashed component artifacts (+ optional `disk.img` for developers).  
**Installer** validates the contract, creates RaviOS-owned partitions in unallocated space, generates unique identifiers, and writes components.  
**Ubuntu** partitions and EFI files remain untouched by definition of this contract.
