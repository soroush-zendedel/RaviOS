#!/usr/bin/env bash
# RaviOS: EFI-only kernel repair. Does not write RootFS, State, Docker Data,
# Ubuntu partitions, GRUB configuration, or UEFI NVRAM/BootOrder.
set -Eeuo pipefail

IDENTITY=""
PAYLOAD=""
DRY_RUN=0
CONFIRM_TOKEN=""
MNT=""
MOUNTED=0

info() { printf '%s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
usage() {
  cat <<'USAGE'
Usage:
  ./scripts/repair-ravios-efi.sh --identity PATH --payload PATH --dry-run
  ./scripts/repair-ravios-efi.sh --identity PATH --payload PATH \\
      --confirm-token YES-REPAIR-EFI

This repairs only efi/bzImage on the RaviOS EFI partition.
USAGE
}

while (($#)); do
  case "$1" in
    --identity) [[ $# -ge 2 ]] || die "missing value for --identity"; IDENTITY="$2"; shift 2 ;;
    --payload) [[ $# -ge 2 ]] || die "missing value for --payload"; PAYLOAD="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --confirm-token) [[ $# -ge 2 ]] || die "missing value for --confirm-token"; CONFIRM_TOKEN="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n "$IDENTITY" && -f "$IDENTITY" ]] || die "provide a valid --identity JSON file"
[[ -n "$PAYLOAD" && -d "$PAYLOAD" ]] || die "provide a valid --payload directory"
[[ "$DRY_RUN" -eq 1 || "$CONFIRM_TOKEN" == "YES-REPAIR-EFI" ]] || die "write refused; use --dry-run first, then --confirm-token YES-REPAIR-EFI"

for cmd in python3 lsblk sha256sum mount umount stat readlink awk sed tr cut; do
  command -v "$cmd" >/dev/null 2>&1 || die "missing required command: $cmd"
done
command -v sudo >/dev/null 2>&1 || die "sudo is required"

EFI_KERNEL="$PAYLOAD/efi/bzImage"
[[ -s "$EFI_KERNEL" ]] || die "payload kernel missing or empty: $EFI_KERNEL"

# Read identity values safely; never evaluate JSON as shell code.
mapfile -t ID_VALUES < <(python3 - "$IDENTITY" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as f:
    d = json.load(f)
p = d.get('partitions') or {}
for key in ('install_id',):
    print(d.get(key, '') or '')
e = p.get('efi') or {}
a = p.get('rootfs-a') or {}
for key in ('partuuid', 'partlabel'):
    print(e.get(key, '') or '')
for key in ('partuuid',):
    print(a.get(key, '') or '')
PY
)
[[ ${#ID_VALUES[@]} -eq 4 ]] || die "could not read required identity fields"
INSTALL_ID="${ID_VALUES[0]}"
EFI_PARTUUID="${ID_VALUES[1]}"
EFI_PARTLABEL="${ID_VALUES[2]}"
ROOTA_PARTUUID="${ID_VALUES[3]}"
[[ -n "$INSTALL_ID" && -n "$EFI_PARTUUID" && -n "$ROOTA_PARTUUID" ]] || die "identity is missing install_id or required PARTUUIDs"
ID8="$(printf '%s' "$INSTALL_ID" | tr -d '-' | cut -c1-8 | tr '[:lower:]' '[:upper:]')"

EFI_DEV="$(readlink -f "/dev/disk/by-partuuid/$EFI_PARTUUID" 2>/dev/null || true)"
[[ -n "$EFI_DEV" && -b "$EFI_DEV" ]] || die "cannot resolve RaviOS EFI PARTUUID=$EFI_PARTUUID"
ACTUAL_PU="$(lsblk -dn -o PARTUUID "$EFI_DEV" | tr -d '[:space:]')"
ACTUAL_PL="$(lsblk -dn -o PARTLABEL "$EFI_DEV" | sed 's/[[:space:]]*$//')"
ACTUAL_FS="$(lsblk -dn -o FSTYPE "$EFI_DEV" | tr -d '[:space:]')"
[[ "$ACTUAL_PU" == "$EFI_PARTUUID" ]] || die "EFI PARTUUID mismatch"
if [[ -n "$EFI_PARTLABEL" ]]; then
  [[ "$ACTUAL_PL" == "$EFI_PARTLABEL" ]] || die "EFI PARTLABEL mismatch: got '$ACTUAL_PL', expected '$EFI_PARTLABEL'"
elif [[ -n "$ACTUAL_PL" && "$ACTUAL_PL" != RAVIOS-${ID8}-* ]]; then
  die "EFI PARTLABEL does not match this RaviOS installation: $ACTUAL_PL"
fi
[[ "$ACTUAL_FS" == vfat || "$ACTUAL_FS" == fat || "$ACTUAL_FS" == msdos ]] || die "expected a FAT EFI partition; found '$ACTUAL_FS'"

SRC_SHA="$(sha256sum "$EFI_KERNEL" | awk '{print $1}')"
SRC_SIZE="$(stat -c %s "$EFI_KERNEL")"
MNT="$(mktemp -d)"
cleanup() {
  local rc=$?
  set +e
  if [[ "$MOUNTED" -eq 1 ]]; then sudo umount "$MNT"; fi
  [[ -z "$MNT" || ! -d "$MNT" ]] || rmdir "$MNT"
  exit "$rc"
}
trap cleanup EXIT

mount_efi() {
  local mode="$1"
  sudo mount -t vfat -o "${mode},uid=$(id -u),gid=$(id -g),fmask=0022,dmask=0022" "$EFI_DEV" "$MNT"
  MOUNTED=1
}
unmount_efi() {
  sudo umount "$MNT"
  MOUNTED=0
}

validate_mounted_efi() {
  local marker="$MNT/ravios/identity.json"
  local grub="$MNT/EFI/BOOT/grub.cfg"
  [[ -s "$marker" ]] || die "EFI identity marker is missing: /ravios/identity.json"
  python3 - "$marker" "$INSTALL_ID" <<'PY' || die "EFI identity marker does not match this installation"
import json, sys
with open(sys.argv[1], encoding='utf-8') as f:
    d = json.load(f)
if d.get('install_id') != sys.argv[2]:
    raise SystemExit(1)
PY
  [[ -s "$MNT/EFI/BOOT/bootx64.efi" ]] || die "EFI bootloader is missing"
  [[ -s "$grub" ]] || die "EFI GRUB configuration is missing"
  python3 - "$grub" "$ROOTA_PARTUUID" <<'PY' || die "GRUB does not point to this installation's RootFS-A PARTUUID"
import re, sys
text = open(sys.argv[1], encoding='utf-8', errors='replace').read()
lines = [line for line in text.splitlines() if re.search(r'^\s*linux(?:efi)?\s', line)]
found = re.findall(r'PARTUUID=([0-9a-fA-F-]+)', '\n'.join(lines))
if not found or any(x.lower() != sys.argv[2].lower() for x in found):
    raise SystemExit(1)
PY
}

info "RaviOS EFI-only repair preflight"
info "  Install ID:       $INSTALL_ID"
info "  EFI device:       $EFI_DEV"
info "  EFI PARTUUID:     $ACTUAL_PU"
info "  EFI PARTLABEL:    ${ACTUAL_PL:-<none>}"
info "  RootFS-A PARTUUID:$ROOTA_PARTUUID"
info "  Payload kernel:   $SRC_SIZE bytes"
info "  Payload SHA256:   $SRC_SHA"

mount_efi ro
validate_mounted_efi
DEST_KERNEL="$MNT/bzImage"
if [[ -e "$DEST_KERNEL" ]]; then
  DEST_SHA="$(sha256sum "$DEST_KERNEL" | awk '{print $1}')"
  [[ "$DEST_SHA" == "$SRC_SHA" ]] || die "EFI already has a different bzImage; refusing to overwrite it"
  info "EFI bzImage already matches the payload; no repair is needed."
  unmount_efi
  exit 0
fi
unmount_efi

if [[ "$DRY_RUN" -eq 1 ]]; then
  info "DRY-RUN PASS: would copy only efi/bzImage to $EFI_DEV:/bzImage"
  info "No disk contents were changed."
  exit 0
fi

info "Writing only /bzImage to RaviOS EFI partition..."
mount_efi rw
validate_mounted_efi
[[ ! -e "$MNT/bzImage" ]] || die "bzImage appeared after preflight; refusing to overwrite"
TMP_KERNEL="$MNT/.bzImage.repair.tmp"
sudo cp --no-preserve=ownership,mode,timestamps "$EFI_KERNEL" "$TMP_KERNEL"
WRITTEN_SHA="$(sha256sum "$TMP_KERNEL" | awk '{print $1}')"
[[ "$WRITTEN_SHA" == "$SRC_SHA" ]] || die "copied kernel SHA256 mismatch; temporary file left for inspection"
sudo mv "$TMP_KERNEL" "$MNT/bzImage"
sync
FINAL_SHA="$(sha256sum "$MNT/bzImage" | awk '{print $1}')"
[[ "$FINAL_SHA" == "$SRC_SHA" ]] || die "final EFI kernel SHA256 mismatch"
unmount_efi
info "PASS: EFI kernel repaired and SHA256 verified."
info "Unchanged: GRUB config, EFI identity marker, RootFS-A/B, Persistent State, Docker Data, Ubuntu partitions, UEFI NVRAM and BootOrder."
