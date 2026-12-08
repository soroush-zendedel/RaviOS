# Phase 5 — Boot and Dual-Boot Integration (UEFI)

**Date:** 2026-12-06  
**Status:** UEFI boot entry registered on host (`Boot0001* RaviOS (02508018)`)  
**Depends on:** Phase 4b verified partition layout and payload install on `/dev/nvme0n1p5`–`p9`

## Files in this phase

| Path | Description |
|------|-------------|
| `scripts/configure-ravios-efi-boot.sh` | **New** — validates identity-bound RaviOS EFI partition, handles existing mount points safely, verifies `\EFI\BOOT\bootx64.efi` and `/ravios/identity.json`, and registers an independent UEFI boot entry via `efibootmgr` while preserving Ubuntu |
| `docs/linux-host-docs/PHASE5-boot-and-dual-boot-README.md` | Guide, recorded execution output, and test checklist |

## Design & Execution Summary

1. **Firmware & partition layout:** UEFI on GPT (`/dev/nvme0n1p5` `RAVIOS-02508018-EFI`, `PARTUUID=abc55e85-3280-4934-b909-e278d7fa2d7d`).
2. **Independent boot entry:** Created `Boot0001* RaviOS (02508018)` pointing to `\EFI\BOOT\bootx64.efi` on partition 5 while leaving `Boot0000* Ubuntu` (`\EFI\ubuntu\shimx64.efi` on partition 1) untouched.
3. **Fail-closed safety:** Requires `--confirm-token YES-WRITE-BOOT-ENTRY` to modify NVRAM and reuses an existing mount point cleanly if the partition is already mounted.

## Phase 5 Checklist

- [x] UEFI mode confirmed (`efibootmgr -v` shows existing `Boot0000* Ubuntu`).
- [x] RaviOS EFI partition (`/dev/nvme0n1p5`) verified by `PARTUUID` and `PARTLABEL` (`RAVIOS-02508018-EFI`).
- [x] `\EFI\BOOT\bootx64.efi` and `/ravios/identity.json` confirmed on RaviOS EFI partition.
- [x] Independent `RaviOS (02508018)` UEFI boot entry (`Boot0001*`) registered via `--confirm-token YES-WRITE-BOOT-ENTRY`.
- [x] `Boot0000* Ubuntu` entry and `\EFI\ubuntu\*` files remain intact.
- [ ] Reboot / firmware boot-menu check of both `Ubuntu` and `RaviOS (02508018)` (verify during hardware/boot test).

## Test Commands

### 1) Inspect current EFI status (read-only)

```bash
./scripts/configure-ravios-efi-boot.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status
```