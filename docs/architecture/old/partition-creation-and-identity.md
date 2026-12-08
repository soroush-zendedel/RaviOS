# RaviOS Phase 4 — Partition Creation and Installation Identity

**Document type:** Implementation baseline  
**Status:** Phase 4 design + safe loop-device prototype  
**Date:** 2026-12-06  
**Parent architecture:** RaviOS-Ubuntu-Native-Development-and-Bare-Metal-Dual-Boot-Architecture  
**Depends on:** Phase 2 artifact contract, Phase 3 discovery/planning

---

## 1. Purpose

Phase 4 defines how RaviOS-owned partitions are **created** inside an already-selected contiguous unallocated extent, and how an **installation identity** binds those partitions together.

It does **not** yet:

- Copy rootfs/EFI payload into the partitions (still Phase 4 follow-up or Phase 5)
- Create UEFI boot entries (Phase 5)
- Implement OverlayFS (Phase 6)

---

## 2. Hard safety rules

| Rule | Behaviour |
|------|-----------|
| Only free space | Never resize, move, or delete existing partitions |
| Explicit target | Device path + by-id shown; user must confirm |
| Explicit write gate | Real block devices require a typed confirmation token |
| Prefer loop test | Default development path is a sparse file + loop device |
| Identity before trust | After creation, partitions are recognized only via identity + PARTLABEL/PARTUUID |
| Fail closed | If free space math is unknown, refuse to write |

---

## 3. Working size baseline (provisional product minimums)

Parent architecture left final sizes open. For **implementation and testing**, Phase 4 adopts the same provisional values already used by `discover-disks.sh plan`:

| Role | Provisional size | Notes |
|------|------------------|-------|
| `efi` | 256 MiB | FAT32, independent of Ubuntu ESP |
| `rootfs-a` | ≥ 2 GiB | ext4 image target / filesystem |
| `rootfs-b` | ≥ 2 GiB | second A/B slot |
| `persistent-state` | 512 MiB | writable system state |
| `docker-data` | remainder of selected total | ≥ 1 GiB provisional floor |

**Minimum total** ≈ 256 + 2048 + 2048 + 512 + 1024 = **5888 MiB**.

These values remain labeled **provisional** until product sizing is formally closed; changing them is a documented config change, not a silent default drift.

Within a user-selected total size `T` (from Phase 3):

1. Allocate fixed slices for efi, rootfs-a, rootfs-b, persistent-state.
2. Assign remaining aligned space to docker-data.
3. If docker-data &lt; 1 GiB → refuse.

---

## 4. GPT layout and labels

All new partitions are GPT.

| Role | PARTLABEL pattern | GPT type GUID |
|------|-------------------|---------------|
| efi | `RAVIOS-<id8>-EFI` | EFI System (`C12A7328-F81F-11D2-BA4B-00A0C93EC93B`) |
| rootfs-a | `RAVIOS-<id8>-ROOTA` | Linux filesystem |
| rootfs-b | `RAVIOS-<id8>-ROOTB` | Linux filesystem |
| persistent-state | `RAVIOS-<id8>-STATE` | Linux filesystem |
| docker-data | `RAVIOS-<id8>-DOCKER` | Linux filesystem |

`<id8>` is the first 8 hex characters of the installation UUID (uppercase), used only for human-readable correlation. Authoritative binding is the identity record + full PARTUUIDs.

Filesystem choices for the prototype:

| Role | Filesystem |
|------|------------|
| efi | vfat (FAT32) |
| rootfs-a/b | ext4 |
| persistent-state | ext4 |
| docker-data | ext4 |

Rootfs slots may later be written as images rather than empty mkfs; Phase 4 prototype still mkfs so partitions are inspectable.

---

## 5. Installation identity record

### 5.1 Content

```json
{
  "identity_version": 1,
  "install_id": "<uuid4>",
  "created_at": "<ISO-8601 UTC>",
  "architecture": "x86_64",
  "disk_by_id": "/dev/disk/by-id/...",
  "disk_kernel": "/dev/nvme0n1",
  "partition_roles": ["efi", "rootfs-a", "rootfs-b", "persistent-state", "docker-data"],
  "partitions": {
    "efi": {
      "partlabel": "RAVIOS-A1B2C3D4-EFI",
      "partuuid": "...",
      "fsuuid": "...",
      "size_bytes": 268435456
    },
    "rootfs-a": { "...": "..." },
    "rootfs-b": { "...": "..." },
    "persistent-state": { "...": "..." },
    "docker-data": { "...": "..." }
  },
  "notes": {
    "uuid_policy": "All PARTUUID and filesystem UUIDs generated at install time.",
    "ubuntu": "Ubuntu partitions were not modified by this installation."
  }
}
```

### 5.2 Storage locations (Phase 4)

1. **Primary (on RaviOS EFI volume):** `/ravios/identity.json` after the EFI filesystem is mounted.  
2. **Host-side copy (development):** `artifacts/install-identity-<install_id>.json` when running the prototype from the Ubuntu host.  
3. Future: mirror on persistent-state for recovery (Phase 8/10) — not required for this prototype.

### 5.3 Recognition rules

A partition is RaviOS-owned for a given install only if:

- Its PARTUUID appears in that install’s identity record, **and**
- PARTLABEL matches the expected `RAVIOS-<id8>-*` pattern for that install_id.

If either check fails → do not format or delete (architecture fail-safe).

---

## 6. Creation algorithm

1. Resolve target (loop file or real disk).
2. Recompute free extents (same rules as Phase 3). Refuse if unknown or insufficient.
3. Select extent + total size (or `--max`).
4. Generate `install_id` (uuid4).
5. Show full plan + by-id + WARNING if system disk.
6. **Write gate:** for real disks, require `--confirm-token YES-WRITE-PARTITIONS`. Loop test skips this token but still prints the plan.
7. Create GPT nodes **only** inside the extent (sfdisk/sgdisk append or explicit start/size).
8. `mkfs` each new partition.
9. Read back PARTUUID/UUID via `lsblk`/`blkid`.
10. Write identity JSON (host artifacts + EFI mount if possible).
11. Print verification table; exit non-zero if any role missing.

---

## 7. Prototype tool

`scripts/create-ravios-partitions.sh`

| Mode | Command sketch | Writes? |
|------|----------------|---------|
| Loop test (default safe path) | `--loop-test --size 8G` | Only a file under `artifacts/` + loop |
| Dry-run real disk | `--device /dev/nvme0n1 --max --dry-run` | No |
| Real disk write | `--device /dev/nvme0n1 --max --confirm-token YES-WRITE-PARTITIONS` | Yes, partitions only in free space |

Default for developers: **loop test**. Real NVMe write is optional and gated.

---

## 8. Phase 4 acceptance checklist

- [x] Provisional minimum/recommended sizes documented
- [x] Roles: EFI, RootFS A/B, persistent-state, Docker Data defined for creation
- [x] UUID/PARTUUID generation policy defined
- [x] Identity record format and storage defined
- [x] Loop-device prototype script provided
- [ ] Successful loop-test on developer machine (user runs)
- [ ] Optional dry-run against real free extent (user runs)
- [ ] Real-disk write deferred until explicitly requested after loop success

---

## 9. Out of scope

- Writing `rootfs.ext4` / EFI payload from Phase 2 package (next micro-step)
- `efibootmgr` dual-boot entry (Phase 5)
- A/B update state machine (Phase 8)

---

## 10. Summary

Phase 4 creates five RaviOS-owned GPT partitions in **existing free space**, generates unique identifiers, and persists an identity record so later tools can operate only on that installation. Ubuntu remains untouched by construction of the algorithm and the write gate.
