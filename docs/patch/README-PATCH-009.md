# Fix Ubuntu GRUB chainload + `ravios confirm` slot detection

## 1) Ubuntu still fails — yes, defconfig + grub2 rebuild is required

RaviOS `bootx64.efi` is a **minimal** GRUB image. Default builtin modules can
boot Linux (`linux`, `normal`, …) but **not** chainload Ubuntu.

You need this in `ravios_x86_64_defconfig` (included in this zip):

```text
BR2_TARGET_GRUB2_BUILTIN_MODULES_EFI="boot linux ext2 fat ... chain search search_fs_uuid search_label configfile reboot"
```

Then **rebuild grub2** and install the **new** `bootx64.efi` onto the RaviOS EFI
partition (payload update). Copying modules from Ubuntu host often fails:
**different GRUB version** → modules are ignored / “not found”.

### Correct light rebuild

```bash
# 1) Apply defconfig + post-image from this zip
# 2) Rebuild only grub2 + incremental image:
./build.sh --rebuild grub2

# 3) Package + write EFI on disk:
./scripts/package-install-payload.sh
sudo ./scripts/ravios-oneclick.sh --update --yes --tag "grub-builtin-chain"

# 4) Verify NEW bootloader + modules on ESP:
sudo mount /dev/disk/by-partlabel/RAVIOS-*-EFI /mnt
ls -l /mnt/EFI/BOOT/bootx64.efi
ls /mnt/EFI/BOOT/x86_64-efi/chain.mod /mnt/EFI/BOOT/x86_64-efi/search_fs_uuid.mod
# bootx64.efi mtime should be new
sudo umount /mnt
```

If `chain.mod` is still missing in the payload `efi/` tree after rebuild,
`post-image.sh` did not run or `TARGET_DIR/usr/lib/grub/x86_64-efi` is empty —
check build log for “Installing GRUB EFI modules”.

## 2) `ravios: cannot determine current slot`

`confirm` compared `root=PARTUUID=` from cmdline to lsblk PARTUUIDs. Failures
happen with case mismatch or when PARTLABEL lookup fails.

This zip’s `usr/bin/ravios`:

- case-insensitive PARTUUID compare  
- `/dev/disk/by-partlabel/RAVIOS-*-ROOTA|ROOTB`  
- fallback: match `findmnt /` device path  

### Apply on device without full rebuild (temporary)

From host, copy the fixed script into the **running** slot (or next payload):

```bash
# After this overlay is in a new payload and --update, confirm works after reboot.
# Immediate test on live rootfs (example for ROOTB):
sudo mount /dev/disk/by-partlabel/RAVIOS-*-ROOTB /mnt
sudo cp buildroot-external/rootfs-overlay/usr/bin/ravios /mnt/usr/bin/ravios
sudo chmod +x /mnt/usr/bin/ravios
sudo umount /mnt
# then boot that slot and: ravios confirm
```

On failure it now prints DEBUG lines (cmdline, PARTUUIDs, findmnt).

## Files

| Path | Purpose |
|------|---------|
| `configs/ravios_x86_64_defconfig` | Embed chain/search in bootx64.efi |
| `board/.../post-image.sh` | Copy matching `.mod` into efi-part |
| `scripts/install-ravios-payload.sh` | Do not use host GRUB modules |
| `rootfs-overlay/usr/bin/ravios` | Robust `confirm` slot detection |
