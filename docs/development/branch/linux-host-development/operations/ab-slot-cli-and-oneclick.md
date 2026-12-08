# RaviOS A/B slots, on-device CLI, and one-click host flow

**Audience:** operators and developers  
**Scope:** choosing RootFS slots, confirming boots, host-side install/update without long tokenized commands

---

## 1. Concepts

RaviOS installs two RootFS partitions:

| Slot | PARTLABEL pattern | Role |
|------|-------------------|------|
| **A** | `RAVIOS-<id8>-ROOTA` | First system image |
| **B** | `RAVIOS-<id8>-ROOTB` | Second system image |

Only one slot is used per boot. GRUB points at a single `root=PARTUUID=...`.  
Docker Data and Persistent State are **shared** and are not rewritten on a normal A/B update.

A small JSON file on the Persistent State partition tracks health:

- path (typical): `<state>/ravios/ab-state.json`
- fields: `active_slot`, `previous_good_slot`, `boot_confirmed`, `slot_health`, …

---

## 2. On-device command: `ravios`

After you boot into RaviOS (and the image includes this tool), run as **root**:

```text
ravios              # interactive menu
ravios status       # partitions + current slot + A/B state
ravios switch       # menu: pick A or B, confirm, reboot
ravios switch b     # switch to slot B and reboot
ravios confirm      # mark the running slot as healthy
ravios rollback     # return to previous_good_slot and reboot
ravios help
```

### What `ravios switch` does

1. Resolves `RAVIOS-*-ROOTA` / `ROOTB` via PARTLABEL  
2. Asks for confirmation  
3. Mounts the RaviOS EFI partition if needed  
4. Rewrites `grub.cfg` so `root=PARTUUID=` matches the chosen slot  
5. Updates `ab-state.json`  
6. Reboots  

No host identity path and no long `--confirm-token` strings are required on the device.

### Recommended operator flow after an update

```text
# boot into the new slot (from host update or ravios switch)
ravios status
# smoke-test desktop / docker / network
ravios confirm
```

If the new slot is bad:

```text
ravios rollback
# or: ravios switch a
```

---

## 3. Host one-click script

On the Ubuntu development host (project root):

```bash
sudo ./scripts/ravios-oneclick.sh
```

### Menu when RaviOS is already installed

1. **Update system (A/B)** — write the new image only to the **inactive** slot and point GRUB at it  
2. Full reinstall on free space  
3. Build + package payload only  
4. **Manage payloads** — list/select or delete old `artifacts/install-payload-*` dirs  
5. Uninstall RaviOS  
6. Quit  

### Direct flags

```bash
sudo ./scripts/ravios-oneclick.sh --status
sudo ./scripts/ravios-oneclick.sh --build-only
sudo ./scripts/ravios-oneclick.sh --update
sudo ./scripts/ravios-oneclick.sh --install-only
sudo ./scripts/ravios-oneclick.sh --uninstall
```

All destructive steps still ask for interactive `yes` (and underlying scripts keep their safety tokens).

### Payload selection

When more than one `artifacts/install-payload-*` directory exists, one-click **lists them** and asks which to use.  
Menu item **Manage payloads** can delete older payloads so the tree stays small.

---

## 4. Mapping old long commands → simple ones

| Goal | Old (host) | Preferred |
|------|------------|-----------|
| See slot state on device | — | `ravios status` |
| Boot the other slot | edit GRUB / long ab-slot flags | `ravios switch a\|b` |
| Confirm good boot | `manage-ravios-ab-slot.sh ... --confirm-boot --confirm-token YES-UPDATE-AB-BOOT-STATE` | `ravios confirm` |
| Roll back | `manage-ravios-ab-slot.sh ... --rollback --confirm-token ...` | `ravios rollback` |
| Apply new build to inactive slot | multi-step install + tokens | `sudo ./scripts/ravios-oneclick.sh --update` |

Low-level scripts under `scripts/` remain available for automation and recovery.

---

## 5. Safety notes

- `ravios switch` changes **boot configuration**, not the contents of the other slot.  
- Host **A/B update** rewrites only the inactive RootFS (plus EFI/GRUB as needed); it does not format Docker Data.  
- Full reinstall / uninstall still require explicit confirmation.  
- Prefer confirming a slot with `ravios confirm` only after real hardware validation.

---

## 6. Files in this change set

| Path | Purpose |
|------|---------|
| `buildroot-external/rootfs-overlay/usr/bin/ravios` | On-device CLI |
| `buildroot-external/rootfs-overlay/usr/sbin/ravios` | Same tool (PATH convenience) |
| `scripts/ravios-oneclick.sh` | Host interactive install / A/B update / payload management |
| `docs/operations/ab-slot-cli-and-oneclick.md` | This document |

Boot fixes for Docker Data discovery and graphical session remain under the same overlay package (see `RAVIOS-BOOT-FIX-README.md`).
