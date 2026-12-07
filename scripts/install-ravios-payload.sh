#!/usr/bin/env bash
# RaviOS Phase 4b — install Phase 2 payload into already-created RaviOS partitions.
#
# Safety:
#   - Operates only on partitions listed in the identity JSON (PARTUUID + PARTLABEL checks).
#   - Requires --confirm-token YES-WRITE-PAYLOAD for real writes.
#   - Does not touch Ubuntu ESP or any partition not in the identity record.
#
# Usage:
#   ./scripts/install-ravios-payload.sh --identity artifacts/install-identity-<uuid>.json \
#       --payload artifacts/install-payload-<id> --dry-run
#   ./scripts/install-ravios-payload.sh --identity artifacts/install-identity-<uuid>.json \
#       --payload artifacts/install-payload-<id> --confirm-token YES-WRITE-PAYLOAD
#   ./scripts/install-ravios-payload.sh ... --slot both   # write rootfs to A and B (default: a)
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

IDENTITY=""
PAYLOAD=""
DRY_RUN=0
CONFIRM_TOKEN=""
SLOT="a"   # a | b | both

EFI_MNT=""
DMNT=""

die() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
info() { echo "$*"; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }

cleanup() {
  local rc=$?
  set +e
  if [[ -n "${EFI_MNT:-}" ]] && mountpoint -q "$EFI_MNT" 2>/dev/null; then
    sudo umount "$EFI_MNT" 2>/dev/null || true
  fi
  if [[ -n "${EFI_MNT:-}" && -d "$EFI_MNT" ]]; then
    rmdir "$EFI_MNT" 2>/dev/null || true
  fi
  if [[ -n "${DMNT:-}" ]] && mountpoint -q "$DMNT" 2>/dev/null; then
    sudo umount "$DMNT" 2>/dev/null || true
  fi
  if [[ -n "${DMNT:-}" && -d "$DMNT" ]]; then
    rmdir "$DMNT" 2>/dev/null || true
  fi
  exit "$rc"
}
trap cleanup EXIT

usage() {
  sed -n '1,18p' "$0" | tail -n +2
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity) IDENTITY="${2:-}"; shift 2 ;;
    --payload) PAYLOAD="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --confirm-token) CONFIRM_TOKEN="${2:-}"; shift 2 ;;
    --slot) SLOT="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) die "unknown option: $1" 2 ;;
  esac
done

[[ -n "$IDENTITY" && -f "$IDENTITY" ]] || die "need --identity path to install-identity-*.json" 2
[[ -n "$PAYLOAD" && -d "$PAYLOAD" ]] || die "need --payload path to install-payload directory" 2
case "$SLOT" in
  a|b|both) ;;
  *) die "--slot must be a, b, or both" 2 ;;
esac

need_cmd python3
need_cmd lsblk
need_cmd blkid
need_cmd dd
need_cmd mount
need_cmd umount

# Optional pre-flight via Phase 2 validator if present
if [[ -x "$PROJECT_ROOT/scripts/validate-install-payload.sh" ]]; then
  info "Running Phase 2 payload validation..."
  "$PROJECT_ROOT/scripts/validate-install-payload.sh" "$PAYLOAD" || die "payload failed validation" 4
  info ""
fi

# Parse identity with python (portable)
eval "$(python3 - "$IDENTITY" <<'PY'
import json, sys, shlex
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    idn = json.load(f)
def q(s):
    return shlex.quote(str(s) if s is not None else "")
print(f"INSTALL_ID={q(idn.get('install_id',''))}")
print(f"DISK_BY_ID={q(idn.get('disk_by_id',''))}")
print(f"DISK_KERNEL={q(idn.get('disk_kernel',''))}")
parts = idn.get("partitions") or {}
for role in ("efi", "rootfs-a", "rootfs-b", "persistent-state", "docker-data"):
    p = parts.get(role) or {}
    key = role.upper().replace("-", "_")
    print(f"{key}_DEVICE={q(p.get('device',''))}")
    print(f"{key}_PARTLABEL={q(p.get('partlabel',''))}")
    print(f"{key}_PARTUUID={q(p.get('partuuid',''))}")
    print(f"{key}_FSUUID={q(p.get('fsuuid',''))}")
    print(f"{key}_SIZE={q(p.get('size_bytes',0))}")
PY
)"

[[ -n "$INSTALL_ID" ]] || die "identity missing install_id"
ID8="$(echo "$INSTALL_ID" | tr -d '-' | cut -c1-8 | tr 'a-f' 'A-F')"

# Resolve current block devices by PARTUUID (identity device paths may be stale after reboot)
resolve_by_partuuid() {
  local want="$1"
  local path
  path="$(lsblk -n -o PATH,PARTUUID 2>/dev/null | awk -v u="$want" '$2==u {print $1; exit}')"
  if [[ -z "$path" || ! -b "$path" ]]; then
    if [[ -b "/dev/disk/by-partuuid/$want" ]]; then
      path="$(readlink -f "/dev/disk/by-partuuid/$want")"
    fi
  fi
  [[ -n "$path" && -b "$path" ]] || return 1
  echo "$path"
}

verify_role() {
  local role="$1" expected_pu="$2" expected_pl="$3"
  local dev actual_pu actual_pl
  dev="$(resolve_by_partuuid "$expected_pu")" || die "cannot find block device for $role PARTUUID=$expected_pu"
  actual_pu="$(lsblk -n -o PARTUUID "$dev" 2>/dev/null | head -n1)"
  actual_pl="$(lsblk -n -o PARTLABEL "$dev" 2>/dev/null | head -n1)"
  [[ "$actual_pu" == "$expected_pu" ]] || die "$role PARTUUID mismatch on $dev"
  if [[ -n "$expected_pl" && -n "$actual_pl" ]]; then
    [[ "$actual_pl" == "$expected_pl" ]] || die "$role PARTLABEL mismatch: got '$actual_pl' expected '$expected_pl'"
  fi
  # Fail closed: refuse if PARTLABEL does not look like RaviOS for this install
  if [[ -n "$actual_pl" && "$actual_pl" != RAVIOS-${ID8}-* ]]; then
    die "$role PARTLABEL '$actual_pl' does not match install prefix RAVIOS-${ID8}-*"
  fi
  echo "$dev"
}

copy_fat_safe() {
  local src="$1" dst="$2"
  # FAT/vfat does not support POSIX ownership/permission preservation; avoid cp -a / cp -p.
  if [[ -d "$src" ]]; then
    local item
    for item in "$src"/. "$src"/*; do
      [[ -e "$item" ]] || continue
      local base
      base="$(basename "$item")"
      [[ "$base" == "." || "$base" == ".." ]] && continue
      sudo cp -r --no-preserve=ownership,mode,timestamps "$item" "$dst/"
    done
  elif [[ -f "$src" ]]; then
    sudo cp --no-preserve=ownership,mode,timestamps "$src" "$dst/"
  else
    die "unsupported source path for FAT copy: $src"
  fi
}

resolve_target_boot_slot() {
  case "$SLOT" in
    a|both) echo "a" ;;
    b) echo "b" ;;
  esac
}

get_slot_partuuid() {
  local target_slot="$1"
  if [[ "$target_slot" == "b" ]]; then
    echo "$ROOTFS_B_PARTUUID"
  else
    echo "$ROOTFS_A_PARTUUID"
  fi
}

get_slot_dev() {
  local target_slot="$1"
  if [[ "$target_slot" == "b" ]]; then
    echo "${ROOTB_DEV:-}"
  else
    echo "${ROOTA_DEV:-}"
  fi
}

get_slot_fsuuid() {
  local target_slot="$1"
  local dev="$2"
  local fsuuid=""
  if [[ "$target_slot" == "b" ]]; then
    fsuuid="${ROOTFS_B_FSUUID:-}"
  else
    fsuuid="${ROOTFS_A_FSUUID:-}"
  fi
  if [[ -z "$fsuuid" && -n "$dev" ]]; then
    fsuuid="$(blkid -s UUID -o value "$dev" 2>/dev/null || lsblk -no UUID "$dev" 2>/dev/null | head -n1 || true)"
  fi
  echo "$fsuuid"
}

sync_grub_target_slot() {
  local grub_cfg="$1"
  local target_slot
  local target_partuuid
  local target_dev
  local target_fsuuid

  [[ -f "$grub_cfg" ]] || {
    info "  No EFI/BOOT/grub.cfg found; skipping automatic GRUB UUID sync."
    return 0
  }

  target_slot="$(resolve_target_boot_slot)"
  target_partuuid="$(get_slot_partuuid "$target_slot")"
  target_dev="$(get_slot_dev "$target_slot")"
  target_fsuuid="$(get_slot_fsuuid "$target_slot" "$target_dev")"

  [[ -n "$target_partuuid" ]] || die "missing target PARTUUID for slot ${target_slot}"

  if (( DRY_RUN == 1 )); then
    info "  - sync $grub_cfg -> slot=${target_slot} PARTUUID=${target_partuuid} FSUUID=${target_fsuuid:-<none>}"
    return 0
  fi

  sudo cp --no-preserve=ownership,mode,timestamps "$grub_cfg" "${grub_cfg}.bak.$(date +%Y%m%d-%H%M%S)"
  sudo python3 - "$grub_cfg" "$target_partuuid" "$target_fsuuid" <<'PY'
import re, sys

path, partuuid, fsuuid = sys.argv[1:4]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    text = f.read()

text = re.sub(r"PARTUUID=[0-9a-fA-F-]+", f"PARTUUID={partuuid}", text)
if fsuuid:
    text = re.sub(r"(--fs-uuid\s+)(?:\$\([^)]+\)|[^\s]+)", rf"\g<1>{fsuuid}", text)

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PY
  info "  Synced GRUB config for slot '${target_slot}' (PARTUUID=${target_partuuid}${target_fsuuid:+, FSUUID=${target_fsuuid}})."
}

info "=== Phase 4b payload install ==="
info "  install_id: $INSTALL_ID"
info "  identity:   $IDENTITY"
info "  payload:    $PAYLOAD"
info "  slot:       $SLOT"
info ""

EFI_DEV="$(verify_role efi "$EFI_PARTUUID" "$EFI_PARTLABEL")"
ROOTA_DEV="$(verify_role rootfs-a "$ROOTFS_A_PARTUUID" "$ROOTFS_A_PARTLABEL")"
ROOTB_DEV="$(verify_role rootfs-b "$ROOTFS_B_PARTUUID" "$ROOTFS_B_PARTLABEL")"
STATE_DEV="$(verify_role persistent-state "$PERSISTENT_STATE_PARTUUID" "$PERSISTENT_STATE_PARTLABEL")"
DOCKER_DEV="$(verify_role docker-data "$DOCKER_DATA_PARTUUID" "$DOCKER_DATA_PARTLABEL")"

info "Resolved devices (identity-bound):"
info "  efi:             $EFI_DEV"
info "  rootfs-a:        $ROOTA_DEV"
info "  rootfs-b:        $ROOTB_DEV"
info "  persistent-state:$STATE_DEV"
info "  docker-data:     $DOCKER_DEV"
info ""

# Manifest paths
ROOTFS_REL="$(python3 -c "import json;print(json.load(open('$PAYLOAD/manifest.json'))['artifacts']['rootfs']['path'])" 2>/dev/null || echo "rootfs.ext4")"
EFI_REL="$(python3 -c "import json;print(json.load(open('$PAYLOAD/manifest.json'))['artifacts']['efi']['path'])" 2>/dev/null || echo "efi")"
ROOTFS_FILE="$PAYLOAD/$ROOTFS_REL"
EFI_SRC="$PAYLOAD/$EFI_REL"

[[ -f "$ROOTFS_FILE" ]] || die "rootfs image missing: $ROOTFS_FILE"
[[ -e "$EFI_SRC" ]] || die "efi payload missing: $EFI_SRC"

ROOTFS_BYTES="$(stat -c %s "$ROOTFS_FILE")"
human_bytes() {
  local b="$1"
  if (( b >= 1073741824 )); then echo "$((b/1073741824)) GiB"
  elif (( b >= 1048576 )); then echo "$((b/1048576)) MiB"
  else echo "$b B"
  fi
}
info "Payload:"
info "  rootfs: $ROOTFS_FILE ($(human_bytes "$ROOTFS_BYTES"))"
info "  efi:    $EFI_SRC"
info ""

# Size checks for rootfs slots
check_slot_size() {
  local dev="$1" role="$2"
  local part_bytes
  part_bytes="$(lsblk -bnd -o SIZE "$dev")"
  if (( ROOTFS_BYTES > part_bytes )); then
    die "rootfs image ($ROOTFS_BYTES bytes) larger than $role partition ($part_bytes bytes)"
  fi
}
check_slot_size "$ROOTA_DEV" rootfs-a
check_slot_size "$ROOTB_DEV" rootfs-b

if [[ "$DRY_RUN" -eq 1 ]]; then
  info "DRY-RUN: would write:"
  info "  - copy $EFI_SRC -> $EFI_DEV (FAT-safe copy without POSIX ownership/mode preserve, preserve /ravios/identity.json)"
  sync_grub_target_slot "$EFI_SRC/EFI/BOOT/grub.cfg"
  case "$SLOT" in
    a) info "  - dd $ROOTFS_FILE -> $ROOTA_DEV" ;;
    b) info "  - dd $ROOTFS_FILE -> $ROOTB_DEV" ;;
    both) info "  - dd $ROOTFS_FILE -> $ROOTA_DEV and $ROOTB_DEV" ;;
  esac
  info "  - optional docker-data-seed if present"
  info "Nothing written."
  exit 0
fi

if [[ "$CONFIRM_TOKEN" != "YES-WRITE-PAYLOAD" ]]; then
  die "refusing to write. Re-run with --dry-run, or --confirm-token YES-WRITE-PAYLOAD after reviewing devices." 2
fi

# --- Write EFI payload ---
info "Installing EFI payload onto $EFI_DEV ..."
EFI_MNT="$(mktemp -d)"
EFI_FSTYPE="$(lsblk -no FSTYPE "$EFI_DEV" 2>/dev/null | head -n1 || true)"
if [[ "$EFI_FSTYPE" == "vfat" || "$EFI_FSTYPE" == "fat" || "$EFI_FSTYPE" == "msdos" ]]; then
  sudo mount -t vfat -o uid="$(id -u)",gid="$(id -g)",fmask=0022,dmask=0022 "$EFI_DEV" "$EFI_MNT"
else
  sudo mount "$EFI_DEV" "$EFI_MNT"
fi

# Keep identity if already present
if [[ -f "$EFI_MNT/ravios/identity.json" ]]; then
  info "  preserving existing /ravios/identity.json"
else
  sudo mkdir -p "$EFI_MNT/ravios"
  sudo cp --no-preserve=ownership,mode,timestamps "$IDENTITY" "$EFI_MNT/ravios/identity.json"
fi

if [[ -d "$EFI_SRC" ]]; then
  copy_fat_safe "$EFI_SRC" "$EFI_MNT"
  # Re-ensure identity not overwritten
  if [[ ! -f "$EFI_MNT/ravios/identity.json" ]]; then
    sudo mkdir -p "$EFI_MNT/ravios"
    sudo cp --no-preserve=ownership,mode,timestamps "$IDENTITY" "$EFI_MNT/ravios/identity.json"
  fi
elif [[ -f "$EFI_SRC" ]]; then
  info "  WARNING: efi is a single file ($EFI_SRC); copying into EFI root as-is"
  copy_fat_safe "$EFI_SRC" "$EFI_MNT"
else
  die "efi path is neither directory nor file: $EFI_SRC"
fi

sync
sudo umount "$EFI_MNT"
rmdir "$EFI_MNT"
EFI_MNT=""
info "  EFI payload installed."

# --- Write rootfs image(s) ---
write_rootfs() {
  local dev="$1" label="$2"
  info "Writing rootfs image to $label ($dev) ..."
  if sudo dd if="$ROOTFS_FILE" of="$dev" bs=4M status=progress conv=fsync oflag=direct 2>/dev/null; then
    :
  else
    sudo dd if="$ROOTFS_FILE" of="$dev" bs=4M status=progress conv=fsync
  fi
  if command -v e2label >/dev/null 2>&1; then
    case "$label" in
      rootfs-a) sudo e2label "$dev" "RAVIOS-ROOTA" 2>/dev/null || true ;;
      rootfs-b) sudo e2label "$dev" "RAVIOS-ROOTB" 2>/dev/null || true ;;
    esac
  fi
  info "  $label write complete."
}

case "$SLOT" in
  a) write_rootfs "$ROOTA_DEV" rootfs-a ;;
  b) write_rootfs "$ROOTB_DEV" rootfs-b ;;
  both)
    write_rootfs "$ROOTA_DEV" rootfs-a
    write_rootfs "$ROOTB_DEV" rootfs-b
    ;;
esac

# --- Sync GRUB config on EFI partition to match target slot UUIDs ---
info "Syncing GRUB configuration on $EFI_DEV ..."
EFI_MNT="$(mktemp -d)"
EFI_FSTYPE="$(lsblk -no FSTYPE "$EFI_DEV" 2>/dev/null | head -n1 || true)"
if [[ "$EFI_FSTYPE" == "vfat" || "$EFI_FSTYPE" == "fat" || "$EFI_FSTYPE" == "msdos" ]]; then
  sudo mount -t vfat -o uid="$(id -u)",gid="$(id -g)",fmask=0022,dmask=0022 "$EFI_DEV" "$EFI_MNT"
else
  sudo mount "$EFI_DEV" "$EFI_MNT"
fi
sync_grub_target_slot "$EFI_MNT/EFI/BOOT/grub.cfg"
sync
sudo umount "$EFI_MNT"
rmdir "$EFI_MNT"
EFI_MNT=""

# --- Optional docker-data seed ---
SEED="$PAYLOAD/docker-data-seed"
if [[ -d "$SEED" ]] && [[ -n "$(ls -A "$SEED" 2>/dev/null || true)" ]]; then
  info "Seeding docker-data from $SEED ..."
  DMNT="$(mktemp -d)"
  sudo mount "$DOCKER_DEV" "$DMNT"
  sudo cp -a "$SEED"/. "$DMNT"/
  sync
  sudo umount "$DMNT"
  rmdir "$DMNT"
  DMNT=""
  info "  docker-data seed applied."
else
  info "No docker-data-seed content; leaving docker-data filesystem empty (already formatted)."
fi

# --- Write docker-data.conf into RootFS slots (explicit selection for runtime) ---
# Bare-metal discovery prefers PARTLABEL RAVIOS-*-DOCKER; this conf makes selection
# deterministic without any fixed filesystem UUID (legacy 6666... is obsolete).
write_docker_data_conf_into_rootfs() {
  local dev="$1" role="$2"
  local mnt disk_id partuuid
  partuuid="$DOCKER_DATA_PARTUUID"
  disk_id=""
  if [[ -n "${DISK_BY_ID:-}" ]]; then
    disk_id="$(basename "$DISK_BY_ID")"
  elif [[ -n "${DISK_KERNEL:-}" && -b "$DISK_KERNEL" ]]; then
    disk_id="$(lsblk -ndo ID-LINK "$DISK_KERNEL" 2>/dev/null || true)"
  fi
  if [[ -z "$disk_id" && -b "$DOCKER_DEV" ]]; then
    local parent
    parent="$(lsblk -ndo PKNAME "$DOCKER_DEV" 2>/dev/null || true)"
    [[ -n "$parent" && "$parent" != /* ]] && parent="/dev/$parent"
    [[ -n "$parent" ]] && disk_id="$(lsblk -ndo ID-LINK "$parent" 2>/dev/null || true)"
  fi
  [[ -n "$partuuid" ]] || { info "  skip docker-data.conf on $role (no PARTUUID)"; return 0; }

  mnt="$(mktemp -d)"
  if ! sudo mount -o rw "$dev" "$mnt" 2>/dev/null; then
    info "  warn: could not mount $role to write docker-data.conf"
    rmdir "$mnt" 2>/dev/null || true
    return 0
  fi
  sudo mkdir -p "$mnt/etc/ravios"
  {
    echo "# Generated by install-ravios-payload.sh — do not use fixed FS UUID discovery"
    echo "DISK_ID=$disk_id"
    echo "PARTUUID=$partuuid"
  } | sudo tee "$mnt/etc/ravios/docker-data.conf" >/dev/null
  sync
  sudo umount "$mnt"
  rmdir "$mnt" 2>/dev/null || true
  info "  wrote /etc/ravios/docker-data.conf on $role (PARTUUID=$partuuid)"
}

info "Installing docker-data.conf into RootFS slot(s)..."
case "$SLOT" in
  a) write_docker_data_conf_into_rootfs "$ROOTA_DEV" rootfs-a ;;
  b) write_docker_data_conf_into_rootfs "$ROOTB_DEV" rootfs-b ;;
  both)
    write_docker_data_conf_into_rootfs "$ROOTA_DEV" rootfs-a
    write_docker_data_conf_into_rootfs "$ROOTB_DEV" rootfs-b
    ;;
esac

info ""
info "=== Payload install verification ==="
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID "$EFI_DEV" "$ROOTA_DEV" "$ROOTB_DEV" "$STATE_DEV" "$DOCKER_DEV" 2>/dev/null || true
info ""
info "Phase 4b payload install completed successfully."
info "Next (Phase 5): create independent UEFI boot entry with efibootmgr without touching Ubuntu EFI files."