# A/B update policy + GRUB Ubuntu chainload (host modules)

## 1) Update target policy (tags / always-B feeling)

### Desired behaviour

| State | What `--update` does |
|-------|----------------------|
| At least one slot **confirmed healthy** (`ravios confirm`) | That slot is **protected**. New image + tag go only to the **other** slot. |
| **No** confirmed-good slot | **Restage the same attempt slot** (replace previous unconfirmed image). Does **not** flip A↔B every time. |

So after you confirm B, updates write A (with a new tag) and leave B alone until you confirm a newer build.

If you never confirm, each update overwrites the same staging slot (typically the last `active_slot` / pending), so the old unconfirmed build is discarded and tags track that one slot.

### Why it felt "always B"

Two causes:

1. Classic A/B always picks **inactive**. With initial `active_slot=a` and no confirm, first update → **B**. If state parsing failed, active stayed **a** and every update targeted **B**.
2. Without confirm, alternating would also move tags between A and B in a confusing way; restage-same is clearer until the first confirm.

## 2) Ubuntu GRUB chainload

Even after rebuilding grub2, modules may still be missing on the small RaviOS ESP.

`install-ravios-payload.sh` now, on every payload write:

1. Prefer `payload/efi/EFI/BOOT/x86_64-efi/*.mod` if present  
2. Else copy from the **Ubuntu host**: `/usr/lib/grub/x86_64-efi/`  
   (`chain.mod`, `search_fs_uuid.mod`, …)

No full image rebuild required for this part — just re-run update after applying the script.

## Apply

```bash
cp scripts/ravios-oneclick.sh scripts/install-ravios-payload.sh <project>/scripts/
chmod +x <project>/scripts/*.sh

# Re-write EFI + restage with modules + new policy:
sudo ./scripts/ravios-oneclick.sh --update --yes --tag "chainfix2"
```

Check modules:

```bash
sudo mount /dev/disk/by-partlabel/RAVIOS-*-EFI /mnt
ls /mnt/EFI/BOOT/x86_64-efi/chain.mod /mnt/EFI/BOOT/x86_64-efi/search_fs_uuid.mod
cat /mnt/EFI/BOOT/grub.cfg
sudo umount /mnt
```

## Confirm workflow (natural)

```text
update → reboot into new slot → test → ravios confirm
next update → other slot only → reboot → confirm when good
```
