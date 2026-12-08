# Emergency: restore RaviOS GRUB boot (safe mode)

## What went wrong

Multiboot/chainload left GRUB unable to find `/bzImage`, and Ubuntu chainload
failed (`unsupported` / `failed to find fs`). Minimal Buildroot GRUB is not a
reliable chainloader without a verified rebuilt `bootx64.efi`.

## Safe policy now

`install-ravios-payload.sh` writes **only**:

- RaviOS A (tag)
- RaviOS B (tag)

ASCII titles, numeric default, `linux /bzImage root=PARTUUID=...`.
**No Ubuntu/Windows entries** (use the firmware boot menu for those).

Also verifies `bzImage` exists on the ESP after copy.

## Apply from Ubuntu (host)

```bash
cp scripts/install-ravios-payload.sh ~/Desktop/RaviOS/scripts/
cd ~/Desktop/RaviOS
sudo ./scripts/ravios-oneclick.sh --update --yes --tag "grub-safe"
```

## Manual emergency repair

```bash
sudo mkdir -p /mnt/re
sudo mount /dev/disk/by-partlabel/RAVIOS-*-EFI /mnt/re
ls -l /mnt/re/bzImage /mnt/re/EFI/BOOT/bootx64.efi

# If bzImage is missing:
# sudo cp artifacts/install-payload-*/efi/bzImage /mnt/re/bzImage

lsblk -o NAME,PARTLABEL,PARTUUID | grep RAVIOS

# Write grub.cfg with real ROOTA/ROOTB PARTUUIDs:
# set default=0
# set timeout=8
# menuentry "RaviOS A" { linux /bzImage root=PARTUUID=<ROOTA> rootwait console=tty1 }
# menuentry "RaviOS B" { linux /bzImage root=PARTUUID=<ROOTB> rootwait console=tty1 }

sudo umount /mnt/re
```

Ubuntu: use the firmware/UEFI boot menu until grub2 with builtin chain is proven.
