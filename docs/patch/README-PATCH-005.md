# RaviOS GRUB multiboot — Ubuntu detection fix (v2)

## Cause

On a running Ubuntu host the system ESP is almost always **already mounted**
at `/boot/efi`. The first multiboot probe tried `mount` again, failed, and
**skipped** that partition — so Ubuntu never appeared in the menu.

## Fix

- If an ESP is already mounted, scan it in place (no remount).
- Always also scan `/boot/efi` and `/efi` when present.
- Fall back to `blkid` for UUID if `lsblk` omits it.
- Log probe details when no foreign OS is found (visible during payload install).

## Apply

```bash
cp scripts/install-ravios-payload.sh <project>/scripts/
# optional (same as v1):
cp buildroot-external/board/ravios/x86_64/grub-uefi.cfg <project>/...
cp buildroot-external/rootfs-overlay/usr/bin/ravios <project>/...
```

## Regenerate menu on disk

```bash
sudo ./scripts/ravios-oneclick.sh --update --yes
```

In the install log you should see:

```text
+ Ubuntu: uuid=XXXX-XXXX path=/EFI/ubuntu/shimx64.efi
```

Then:

```bash
sudo mount /dev/disk/by-partlabel/RAVIOS-*-EFI /mnt
cat /mnt/EFI/BOOT/grub.cfg
sudo umount /mnt
```
