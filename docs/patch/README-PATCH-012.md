# Fix: NameError gpt_hint during GRUB sync

## Cause

A leftover `gpt_hint` reference in the other-OS probe broke
`install-ravios-payload.sh` after rootfs write.

## Apply

```bash
cp scripts/install-ravios-payload.sh <project>/scripts/
sudo ./scripts/ravios-oneclick.sh --update --yes --tag "grub-builtin-chain2"
```

NOTE: WARNING about missing `x86_64-efi` modules remains until grub2 is rebuilt
with builtin chain/search and the new efi-part is packaged.
