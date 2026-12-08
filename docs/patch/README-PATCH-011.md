# Fix: `warn: command not found` in install-ravios-payload.sh

## Cause

`set -e` + undefined `warn` at line ~285 aborted the script **after** rootfs/EFI write
but during GRUB module/setup — so update looked half-done.

## Fix

Define:

```bash
warn() { echo "WARNING: $*" >&2; }
```

## Apply + re-run GRUB sync

```bash
cp scripts/install-ravios-payload.sh <project>/scripts/
sudo ./scripts/ravios-oneclick.sh --update --yes --tag "grub-builtin-chain"
```

The WARNING about missing `x86_64-efi` modules is expected until `./build.sh --rebuild grub2`
produces those files inside the payload `efi/` tree (or embeds chain/search in bootx64.efi).
