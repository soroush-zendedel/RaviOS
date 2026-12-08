# RaviOS Phase 3 — Disk Discovery and Planning

**Document type:** Implementation baseline (read-only tooling + planning rules)  
**Status:** Phase 3 design + host-side discovery prototype  
**Date:** 2026-12-06  
**Parent architecture:** RaviOS-Ubuntu-Native-Development-and-Bare-Metal-Dual-Boot-Architecture  
**Depends on:** Phase 2 Installer Artifact Contract

---

## 1. Purpose

Phase 3 defines how the installer (and host-side diagnostic tools) must:

1. Enumerate physical disks and partition tables **without modifying them**.
2. Identify existing OS and EFI partitions (informational only).
3. Detect **contiguous unallocated** extents.
4. Require **explicit** target-disk selection (never auto-pick).
5. Accept a user-selected total RaviOS size only within an eligible extent.
6. Reject any plan that would resize, move, or shrink existing partitions.
7. Present a complete partition plan before any confirmation that could lead to writes.

**This phase does not write to disks.** Partition creation is Phase 4.

---

## 2. Hard rules (from parent architecture)

| Rule | Behaviour |
|------|-----------|
| Only already-unallocated contiguous space is eligible | Never create free space by resizing |
| User must explicitly select the target disk | No default disk; ambiguous identity → stop |
| Insufficient eligible space | Stop and explain; do not pick another disk |
| Ubuntu partitions | Never format, delete, resize, or move |
| Ubuntu ESP / EFI files | Never replace or overwrite |
| Before destructive work | Show disk, eligible region, planned layout, operations |

---

## 3. Disk identity

A disk is identified by **all** of the following when available:

- Kernel name (`/dev/nvme0n1`, `/dev/sda`, …)
- Stable ID: `/dev/disk/by-id/...` (preferred for user confirmation)
- Size (bytes and human-readable)
- Partition table type: `gpt` | `dos` | `none` | `unknown`
- Transport / model / serial (from sysfs or `lsblk`) when present

**Ambiguity policy:** If two candidate disks cannot be distinguished by by-id or serial, the tool must list both and refuse to treat a selection as confirmed until the user names a unique by-id or exact path.

Removable media and the device the installer itself was booted from should be **flagged** (not silently excluded in discovery; exclusion is a later installer policy).

---

## 4. Partition classification (read-only heuristics)

Classification is **best-effort and informational**. It must never be used as sole justification to delete or format a partition.

| Class | Typical signals |
|-------|-----------------|
| `efi` | GPT type EF00 / PARTTYPE c12a7328-…, or vfat + mount path `/boot/efi`, or flag `esp` |
| `linux-root` | ext4/btrfs/xfs, often mounted at `/` or labeled |
| `linux-other` | Other Linux filesystems |
| `swap` | type swap / PARTTYPE 0657fd6d-… |
| `windows` | NTFS, Hibernation-related names (informational only) |
| `ravios` | Future: PARTLABEL / identity record match (Phase 4+) |
| `unknown` | Everything else |
| `free` | Unallocated gap (not a partition node) |

Mount points from the **running host** help labeling but the installer environment may differ; the USB installer must re-probe.

---

## 5. Contiguous unallocated extents

Algorithm (logical):

1. Read partition table start/end in sectors (or bytes).
2. Sort allocated regions.
3. Compute gaps between:
   - start of disk (after GPT header / alignment reserved region) and first partition
   - consecutive partitions
   - last partition and end of disk (before GPT backup if applicable)
4. Each gap with length ≥ `min_install_bytes` is an **eligible extent** candidate.
5. Extents are reported with: start sector, end sector, size, and a stable index (`extent-0`, …).

**Alignment:** Planning must respect 1 MiB (or 2048-sector) alignment typical for modern GPT. Exact alignment constants are an implementation detail; the prototype uses 1 MiB.

**Multiple extents:** All are listed. The user (or installer UI) selects **one** extent; the tool never merges extents by moving partitions.

---

## 6. Installation size selection

- User chooses `total_size` such that:  
  `min_install_bytes ≤ total_size ≤ selected_extent.size`
- Within `total_size`, a **plan** allocates roles (placeholders until Phase 4 final sizes):

| Role | Planning note |
|------|----------------|
| `efi` | Fixed small size (architecture example ~256 MiB; **not binding** until sizing decision) |
| `rootfs-a` | Share of remaining |
| `rootfs-b` | Share of remaining (A/B required by architecture) |
| `persistent-state` | Modest fixed or proportional slice |
| `docker-data` | Remainder of selected total |

Until parent architecture finalizes minimums, the prototype plan uses **explicit provisional ratios** documented in the tool output as `PROVISIONAL` and refuses to claim they are final product sizes.

---

## 7. Proposed plan object (before confirmation)

A plan shown to the user must include:

- Target disk by-id and kernel name
- Selected extent (start, size)
- Requested total size
- Ordered list of new partitions: role, start, size, filesystem intent
- Explicit statement: **no existing partition will be resized, moved, or deleted**
- List of existing partitions left untouched
- Operations that **would** run only after future confirmation (create partition nodes, format new nodes, write EFI files, …) — still not executed in Phase 3

If the plan cannot fit `total_size` into the extent with alignment, the tool exits non-zero with a clear reason.

---

## 8. Host prototype tool

`scripts/discover-disks.sh` (this phase):

- Runs on the development Ubuntu host (and later can be reused conceptually in the installer).
- **Read-only:** uses `lsblk`, `cat /sys/block/...`, and optionally `sfdisk -d` / `parted -m -s print`.
- Never invokes `sfdisk --delete`, `parted resize`, `mkfs`, `dd` to a block device, etc.
- Subcommands:
  - `list` — all disks + partitions + free extents
  - `show DEV` — detail for one disk
  - `plan DEV --size SIZE` — provisional layout inside the largest eligible extent (or `--extent N`)

Exit codes:

| Code | Meaning |
|------|---------|
| 0 | Success |
| 2 | Usage error |
| 3 | Disk not found / ambiguous |
| 4 | No eligible extent / size does not fit |
| 5 | Missing tools |

---

## 9. Phase 3 acceptance checklist

- [x] Rules for enumeration and eligibility documented
- [x] Explicit selection and rejection of resize-based plans documented
- [x] Plan presentation requirements documented
- [x] Read-only discovery/planning prototype script provided
- [ ] Run on real hardware with multiple disks / tight free space (user validation)
- [ ] USB installer integration (later phases; same rules)

---

## 10. Out of scope (later phases)

- Creating or formatting partitions (Phase 4)
- Writing EFI boot entries (Phase 5)
- Hibernation/swap safety deep scan (Phase 9)
- Actual install of Phase 2 payload

---

## 11. Summary

Discovery reports facts. Planning proposes a layout **only inside existing free space**. Confirmation is mandatory and is not implemented as a write path in this phase. Ubuntu’s partitions remain structurally untouched by definition of every accepted plan.
