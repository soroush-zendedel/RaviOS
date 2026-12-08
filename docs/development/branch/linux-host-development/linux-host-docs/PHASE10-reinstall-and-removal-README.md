# Phase 10 — Reinstall and Removal

**Date:** 2026-12-06  
**Status:** Verified via `--status` and `--uninstall --dry-run` on host  
**Depends on:** Phase 4b installation identity (`install-identity-*.json`) and Phase 5 UEFI boot entry

## Files in this phase

| Path | Description |
|------|-------------|
| `scripts/manage-ravios-lifecycle.sh` | Inspects identity-bound RaviOS partitions (`RAVIOS-<id8>-*`), previews removal (`--uninstall --dry-run`), and removes only owned partitions and the matching RaviOS UEFI boot entry behind `YES-REMOVE-RAVIOS-INSTALL`, returning space to unallocated while leaving Ubuntu untouched |
| `docs/linux-host-docs/PHASE10-reinstall-and-removal-README.md` | Design summary, commands, and verified checklist |

## Phase 10 Checklist

- [x] Owned partitions for `install_id` verified via `PARTUUID` and `PARTLABEL` (`RAVIOS-02508018-*`).
- [x] `--status` and `--uninstall --dry-run` report exact affected partitions and UEFI boot entry without changes.
- [ ] Confirmed uninstall (`--uninstall --confirm-token YES-REMOVE-RAVIOS-INSTALL`) tested when removing this installation.
- [x] Ubuntu partitions (`p1`–`p4`), Ubuntu EFI files, and unrelated partitions remain untouched.

## Test Commands

```bash
chmod +x scripts/manage-ravios-lifecycle.sh

./scripts/manage-ravios-lifecycle.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --status

./scripts/manage-ravios-lifecycle.sh \
  --identity artifacts/install-identity-02508018-f8b5-4c52-a57d-96f92162da4f.json \
  --uninstall \
  --dry-run
```
