# Phase 6 — Immutable RootFS and Persistent State

**Date:** 2026-12-06  
**Status:** Verified on host (`persistent-state` initialized on `/dev/nvme0n1p8`)  
**Depends on:** Phase 4b verified partition layout and payload install on `/dev/nvme0n1p5`–`p9`

## Files in this phase

| Path | Description |
|------|-------------|
| `scripts/configure-ravios-immutable-state.sh` | Validates identity-bound `rootfs-a`, `rootfs-b`, and `persistent-state` partitions (`PARTUUID` + `PARTLABEL`), enforces fail-closed checks, and prepares OverlayFS upper/work directories and `/ravios/state-meta.json` on `persistent-state` |
| `docs/linux-host-docs/PHASE6-immutable-rootfs-and-state-README.md` | Design summary, commands, and verified checklist |

## Phase 6 Checklist

- [x] `rootfs-a` (`nvme0n1p6`), `rootfs-b` (`nvme0n1p7`), and `persistent-state` (`nvme0n1p8`) verified via `PARTUUID` and `PARTLABEL`.
- [x] `--status` and `--dry-run` run cleanly without modifying disk state.
- [x] `--confirm-token YES-CONFIGURE-IMMUTABLE-STATE` creates `/overlay/{a,b}/{upper,work}`, `/state`, and `/ravios/state-meta.json` on `persistent-state`.
- [x] `docker-data` (`nvme0n1p9`) and Ubuntu partitions (`nvme0n1p1`–`p4`) remain untouched.
- [x] Missing/invalid `persistent-state` fails closed without writing into RootFS.

## Test Commands

```bash
./scripts/configure-ravios-immutable-state.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/configure-ravios-immutable-state.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --slot a \
  --dry-run

./scripts/configure-ravios-immutable-state.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --slot a \
  --confirm-token YES-CONFIGURE-IMMUTABLE-STATE
```