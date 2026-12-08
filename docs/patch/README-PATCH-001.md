# RaviOS patch set — priority 1 & 2

Apply these files on top of your `RaviOS-linux-host-development` tree (same relative paths).

## Changes

### 1. `scripts/install-ravios-payload.sh`
After `dd` of `rootfs.ext4` onto ROOTA/ROOTB, the script now runs:

```bash
e2fsck -f -y <device>
resize2fs <device>
```

This expands the filesystem to fill the partition and removes the ~715 MiB
"unallocated space within the partition" warning in GParted.

Safe: if `e2fsck`/`resize2fs` are missing, it only warns and continues.

**Takes effect on the next payload install / A/B update** (existing installed
slots are not resized until you re-write them).

### 2. `buildroot-external/package/ravios-nerd-font-jetbrains/ravios-nerd-font-jetbrains.mk`
Install only the four styles used by `foot.ini`:

- JetBrainsMonoNerdFont-Regular.ttf
- JetBrainsMonoNerdFont-Bold.ttf
- JetBrainsMonoNerdFont-Italic.ttf
- JetBrainsMonoNerdFont-BoldItalic.ttf

Instead of the full Nerd Fonts JetBrainsMono set (~250 MB).

**Takes effect on the next Buildroot rebuild** of the package / rootfs image.

## How to apply

From the project root:

```bash
# backup optional
cp scripts/install-ravios-payload.sh scripts/install-ravios-payload.sh.bak
cp buildroot-external/package/ravios-nerd-font-jetbrains/ravios-nerd-font-jetbrains.mk \
   buildroot-external/package/ravios-nerd-font-jetbrains/ravios-nerd-font-jetbrains.mk.bak

# copy patched files
cp -a path/to/this/zip/extracted/scripts/install-ravios-payload.sh scripts/
cp -a path/to/this/zip/extracted/buildroot-external/package/ravios-nerd-font-jetbrains/ravios-nerd-font-jetbrains.mk \
      buildroot-external/package/ravios-nerd-font-jetbrains/
```

Then:

1. Rebuild (so the slim font package is in the new rootfs image).
2. Run an A/B update (`sudo ./scripts/ravios-oneclick.sh --update`) so the
   inactive slot gets both the expanded filesystem and the smaller font set.
3. Reboot into the new slot and confirm with `ravios confirm`.

Optional one-shot resize of an *already installed* slot (from Ubuntu host,
with the slot unmounted):

```bash
sudo e2fsck -f -y /dev/disk/by-partlabel/RAVIOS-*-ROOTA   # or ROOTB
sudo resize2fs /dev/disk/by-partlabel/RAVIOS-*-ROOTA
```

(Use the real PARTLABEL for your install_id.)
