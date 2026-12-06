# Phase 11 — End-to-End Hardware Validation

**Date:** 2026-12-06  
**Status:** Verified end-to-end on target NVMe hardware (`Overall status: PASS`, zero warnings)  
**Depends on:** Phases 2–10 completed on target hardware

## Files in this phase

| Path | Description |
|------|-------------|
| `scripts/verify-ravios-end-to-end.sh` | Read-only end-to-end verification across identity-bound partitions, EFI files/identity, Phase 6–9 state metadata, `docker-data`, and UEFI boot entries |
| `docs/linux-host-docs/PHASE11-end-to-end-verification-README.md` | End-to-end test commands and final checklist |

## Phase 11 Checklist

- [x] End-to-end verification script passes (`Overall status: PASS`) with zero warnings.
- [x] Identity-bound partitions (`p5`–`p9`) verified via `PARTUUID` and `PARTLABEL` (`RAVIOS-02508018-*`).
- [x] EFI files, `/ravios/identity.json`, Phase 6 `state-meta.json`, Phase 7 `/docker`, Phase 8 `ab-state.json`, and Phase 9 `swap-safety.json` verified.
- [x] Both `Ubuntu` and `RaviOS (02508018)` UEFI boot entries present without altering Ubuntu partitions or EFI files.

## Verification Command

```bash
chmod +x scripts/verify-ravios-end-to-end.sh
./scripts/verify-ravios-end-to-end.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json
```
