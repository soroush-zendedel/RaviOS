# RaviOS one-click — live identity selection

## Problem fixed

`latest_identity` used to pick `install-identity-*.json` by **alphabetical
filename sort**. After multiple installs (or failed attempts), a *stale*
identity could be selected whose PARTUUIDs no longer exist on disk:

```text
ERROR: cannot find block device for efi PARTUUID=...
```

## New behaviour

`latest_identity` now prefers the identity that matches **live partitions**:

1. Match `partitions.*.partuuid` against `lsblk` PARTUUIDs
2. Else match `install_id` / partlabel prefix against live `RAVIOS-<id8>-*`
3. Else newest file by mtime

After partition creation, install also **refuses** to continue if the chosen
identity’s EFI PARTUUID is not present on the machine.

`ravios_seems_installed` only requires live `RAVIOS-*` PARTLABELs (not a
matching identity file).

## Apply

```bash
cp scripts/ravios-oneclick.sh <project>/scripts/ravios-oneclick.sh
chmod +x <project>/scripts/ravios-oneclick.sh
```

## Recover current disk (if needed)

Your live labels were `RAVIOS-1AED99C2-*`. Use the matching identity:

```bash
sudo ./scripts/install-ravios-payload.sh \
  --identity artifacts/install-identity-1aed99c2-....json \
  --payload artifacts/install-payload-... \
  --slot both \
  --confirm-token YES-WRITE-PAYLOAD
```

Or move unrelated identity files aside, then re-run oneclick update/install.
