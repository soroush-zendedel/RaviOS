# Fix: Missing identity JSON on --update

## Cause

`artifacts/install-identity-*.json` was missing (deleted, never copied, or wrong tree).
`--update` needs that file for PARTUUID mapping.

A copy is also stored on the RaviOS EFI partition as `/ravios/identity.json`.

## Fix

`latest_identity` now:

1. Matches host identity files to live PARTUUIDs
2. If none on host → **mount RAVIOS-*-EFI** and recover `/ravios/identity.json` into `artifacts/`
3. Supports `--identity /path/to/file.json`

## Apply

```bash
cp scripts/ravios-oneclick.sh <project>/scripts/
chmod +x <project>/scripts/ravios-oneclick.sh

# Optional manual check:
ls artifacts/install-identity-*.json
lsblk -o NAME,PARTLABEL,PARTUUID | grep RAVIOS

sudo ./scripts/ravios-oneclick.sh --update --yes --tag "grub-builtin-chain"
```

Manual recovery if needed:

```bash
sudo mkdir -p /mnt/ravios-efi
sudo mount /dev/disk/by-partlabel/RAVIOS-*-EFI /mnt/ravios-efi
sudo cp /mnt/ravios-efi/ravios/identity.json \
  artifacts/install-identity-$(python3 -c "import json;print(json.load(open('/mnt/ravios-efi/ravios/identity.json'))['install_id'])").json
sudo umount /mnt/ravios-efi
```
