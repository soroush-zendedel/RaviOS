# Phase 7 — Docker Data Integration

**Date:** 2026-12-06  
**Status:** Verified on host (`docker-data` initialized on `/dev/nvme0n1p9`)  
**Depends on:** Phase 4b verified partition layout on `/dev/nvme0n1p5`–`p9` and Phase 6 `persistent-state` setup

## Files in this phase

| Path | Description |
|------|-------------|
| `scripts/configure-ravios-docker-data.sh` | Discovers and validates identity-bound `docker-data` partition (`PARTUUID` + `PARTLABEL`), enforces fail-closed checks without RootFS fallback, and prepares `/docker` and `/ravios/docker-meta.json` on `docker-data` |
| `docs/linux-host-docs/PHASE7-docker-data-README.md` | Design notes, commands, and verified checklist |

## Phase 7 Checklist

- [x] `docker-data` (`nvme0n1p9`) verified by `PARTUUID` and `PARTLABEL` (`RAVIOS-02508018-DOCKER`).
- [x] `--status` and `--dry-run` run cleanly without modifying disk state.
- [x] `--confirm-token YES-CONFIGURE-DOCKER-DATA` prepares `/docker` and `/ravios/docker-meta.json` on `docker-data`.
- [x] `docker-data` remains separate from both RootFS slots and `persistent-state` (`nvme0n1p8`).
- [x] Missing/invalid `docker-data` fails closed without falling back to RootFS or Ubuntu's Docker storage.

## Test Commands

```bash
chmod +x scripts/configure-ravios-docker-data.sh

./scripts/configure-ravios-docker-data.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/configure-ravios-docker-data.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --confirm-token YES-CONFIGURE-DOCKER-DATA
```