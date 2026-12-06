# Phase 8 — A/B Update, Rollback, and Recovery

**Date:** 2026-12-06  
**Status:** Verified on host (`ab-state.json` initialized and `--recovery-check` passed)  
**Depends on:** Phase 4b partition layout (`nvme0n1p6`–`p7`) and Phase 6 `persistent-state` (`nvme0n1p8`)

## Files in this phase

| Path | Description |
|------|-------------|
| `scripts/manage-ravios-ab-slot.sh` | Inspects and updates A/B RootFS slot metadata (`/ravios/ab-state.json` on `persistent-state`), stages payloads into a target slot without destroying the active slot, supports rollback and boot confirmation, and checks recovery readiness |
| `docs/linux-host-docs/PHASE8-ab-update-and-recovery-README.md` | Design summary, test commands, and verified checklist |

## Phase 8 Checklist

- [x] A/B state metadata (`/ravios/ab-state.json`) initialized/inspected on `persistent-state` (`nvme0n1p8`).
- [x] Staging into a slot (`--stage-slot`) leaves the currently active slot intact and requires `YES-STAGE-AB-SLOT`.
- [x] Rollback (`--rollback` with `YES-UPDATE-AB-BOOT-STATE`) restores `previous_good_slot` and marks failed slot clearly.
- [x] `--recovery-check` verifies slot health and identifies recovery path without touching Ubuntu partitions.
## Test Commands

```bash
chmod +x scripts/manage-ravios-ab-slot.sh

./scripts/manage-ravios-ab-slot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/manage-ravios-ab-slot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --recovery-check
‍```
