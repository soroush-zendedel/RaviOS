# Phase 9 — Swap and Hibernation Safety

**Date:** 2026-12-06  
**Status:** Verified on host (`swap-safety.json` recorded on `/dev/nvme0n1p8`, `allow_swap_reuse=false`)  
**Depends on:** Phase 4b partition layout and Phase 6 `persistent-state` (`nvme0n1p8`)

## Files in this phase

| Path | Description |
|------|-------------|
| `scripts/check-ravios-swap-safety.sh` | Inspects swap entries and partitions, reports best-effort hibernation uncertainty conservatively (`allow_swap_reuse=false`, `no_swap_supported=true`), and records `/ravios/swap-safety.json` on `persistent-state` without touching swap or other OS partitions |
| `docs/linux-host-docs/PHASE9-swap-and-hibernation-safety-README.md` | Design summary, commands, and verified checklist |

## Phase 9 Checklist

- [x] Swap devices/partitions inspected without modifying or mounting swap areas.
- [x] Hibernation uncertainty is explicitly reported (`hibernation_state: "uncertain"`, `allow_swap_reuse: false`).
- [x] No-swap operation is supported without creating new swap partitions or touching other OS partitions.
- [x] `--confirm-token YES-EVALUATE-SWAP-SAFETY` records `/ravios/swap-safety.json` on `persistent-state`.

## Test Commands

```bash
chmod +x scripts/check-ravios-swap-safety.sh

./scripts/check-ravios-swap-safety.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/check-ravios-swap-safety.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --confirm-token YES-EVALUATE-SWAP-SAFETY
```
