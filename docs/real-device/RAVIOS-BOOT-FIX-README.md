# RaviOS Boot Fix — Graphical Session + Docker Data

**Date:** 2026-12-07  
**Based on:** RaviOS-Graphical-Session-and-Docker-Data-Boot-Incident-Report.md + boot photo

## Problems confirmed from photo and source

### 1. Docker Data → `no_valid_candidate`
Installer (`create-ravios-partitions.sh`) creates:
- PARTLABEL = `RAVIOS-<id8>-DOCKER`
- LABEL     = `RAVIOS-DOCKER`
- UUID      = random at install time

Runtime (`ravios-docker-data`) was still looking for the **legacy** fixed values:
- PARTLABEL = `docker-data`
- LABEL     = `revayat`
- UUID      = `66666666-6666-6666-6666-666666666666`

Result: discovery found nothing → `UNAVAILABLE (not found: no_valid_candidate)` → Docker refused to start.

### 2. Graphical session / keyboard lockup
`S90ravios-session` started `/usr/bin/ravios-session` (Niri) as a **boot-time daemon** while getty still owned tty1.  
Niri + seatd took the seat/input devices → after login (or during session start) the keyboard became unusable until power button.

Photo shows: `Starting ravios-session: OK` then successful text login (`root@ravios`), consistent with this race.

## Fixes in this package

| File | Change |
|------|--------|
| `buildroot-external/rootfs-overlay/usr/sbin/ravios-docker-data` | Recognize installer PARTLABEL/LABEL (`RAVIOS-*-DOCKER` / `RAVIOS-DOCKER`); keep legacy support; harden `get_root_disk()` for OverlayFS / cmdline `root=` |
| `buildroot-external/rootfs-overlay/etc/init.d/S90ravios-session` | **No longer** starts Niri at boot; only prepares `/run/user/0` |
| `buildroot-external/rootfs-overlay/etc/profile.d/99-ravios-session.sh` | **New** — after interactive root login on tty1, exec `ravios-session` |
| `buildroot-external/rootfs-overlay/usr/bin/ravios-session` | Logging to `/var/log/ravios/session.log`; clearer failure if Niri dies early |
| `buildroot-external/package/ravios-session/ravios-session` | Kept in sync with overlay copy |

## How to use after rebuild

1. Rebuild RootFS / install payload with these overlay changes.
2. Deploy to the **inactive** A/B slot (do not overwrite the running slot blindly).
3. Boot the updated slot from the firmware Boot Menu.
4. Expected:
   - Text login remains responsive.
   - After `root` login on tty1 → Niri session starts automatically.
   - To stay on text console: log in with `RAVIOS_TEXT_CONSOLE=1` in the environment (or set it before the profile runs).
   - Docker Data should mount the `RAVIOS-*-DOCKER` partition and Docker Engine should start.

## Safety (from incident report — still applies)

- Do not repartition or format Docker Data as part of this fix.
- Do not touch Ubuntu partitions or UEFI BootOrder for this change.
- Prefer writing only the inactive RootFS slot and testing via one-time boot entry.

## Quick syntax check (already done)

```sh
sh -n buildroot-external/rootfs-overlay/usr/sbin/ravios-docker-data
sh -n buildroot-external/rootfs-overlay/etc/init.d/S90ravios-session
sh -n buildroot-external/rootfs-overlay/usr/bin/ravios-session
```
