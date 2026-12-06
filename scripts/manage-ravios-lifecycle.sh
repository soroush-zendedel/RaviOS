#!/usr/bin/env bash
# RaviOS Phase 10 — Inspect, prepare reinstall, or safely remove a single
# RaviOS installation identified by its installation identity record.
#
# Safety:
#   - Operates strictly on partitions matching install_id + PARTUUID + PARTLABEL
#     (RAVIOS-<id8>-*) on the resolved parent disk.
#   - Never touches Ubuntu ESP/partitions or unrelated disks/partitions.
#   - Requires --confirm-token YES-REMOVE-RAVIOS-INSTALL for partition/boot removal.
#
# Usage:
#   ./scripts/manage-ravios-lifecycle.sh --identity artifacts/install-identity-<uuid>.json --status
#   ./scripts/manage-ravios-lifecycle.sh --identity artifacts/install-identity-<uuid>.json --uninstall --dry-run
#   ./scripts/manage-ravios-lifecycle.sh --identity artifacts/install-identity-<uuid>.json \
#       --uninstall --confirm-token YES-REMOVE-RAVIOS-INSTALL
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

IDENTITY=""
DO_UNINSTALL=0
STATUS_ONLY=0
DRY_RUN=0
CONFIRM_TOKEN=""

die() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
info() { echo "$*"; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }

usage() {
  sed -n '1,18p' "$0" | tail -n +2
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity) IDENTITY="${2:-}"; shift 2 ;;
    --uninstall) DO_UNINSTALL=1; shift ;;
    --status) STATUS_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --confirm-token) CONFIRM_TOKEN="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) die "unknown option: $1" 2 ;;
  esac
done

[[ -n "$IDENTITY" && -f "$IDENTITY" ]] || die "need --identity path to install-identity-*.json" 2

need_cmd python3
need_cmd lsblk
need_cmd blkid

eval "$(python3 - "$IDENTITY" <<'PY'
import json, sys, shlex
with open(sys.argv[1], encoding="utf-8") as f:
    idn = json.load(f)
def q(s):
    return shlex.quote(str(s) if s is not None else "")
print(f"INSTALL_ID={q(idn.get('install_id',''))}")
parts = idn.get("partitions") or {}
for role in ("efi", "rootfs-a", "rootfs-b", "persistent-state", "docker-data"):
    p = parts.get(role) or {}
    key = role.upper().replace("-", "_")
    print(f"{key}_PARTUUID={q(p.get('partuuid',''))}")
    print(f"{key}_PARTLABEL={q(p.get('partlabel',''))}")
PY
)"

[[ -n "$INSTALL_ID" ]] || die "identity missing install_id"
ID8="$(echo "$INSTALL_ID" | tr -d '-' | cut -c1-8 | tr 'a-f' 'A-F')"

resolve_by_partuuid() {
  local want="$1"
  local path
  path="$(lsblk -n -o PATH,PARTUUID 2>/dev/null | awk -v u="$want" '$2==u {print $1; exit}')"
  if [[ -z "$path" || ! -b "$path" ]] && [[ -b "/dev/disk/by-partuuid/$want" ]]; then
    path="$(readlink -f "/dev/disk/by-partuuid/$want")"
  fi
  [[ -n "$path" && -b "$path" ]] || return 1
  readlink -f "$path"
}

TARGET_DISK=""
FOUND_SPECS=()

for spec in \
  "efi:${EFI_PARTUUID}:${EFI_PARTLABEL}" \
  "rootfs-a:${ROOTFS_A_PARTUUID}:${ROOTFS_A_PARTLABEL}" \
  "rootfs-b:${ROOTFS_B_PARTUUID}:${ROOTFS_B_PARTLABEL}" \
  "persistent-state:${PERSISTENT_STATE_PARTUUID}:${PERSISTENT_STATE_PARTLABEL}" \
  "docker-data:${DOCKER_DATA_PARTUUID}:${DOCKER_DATA_PARTLABEL}"
do
  IFS=':' read -r role exp_pu exp_pl <<<"$spec"
  [[ -n "$exp_pu" ]] || continue
  dev="$(resolve_by_partuuid "$exp_pu")" || continue
  act_pu="$(lsblk -n -o PARTUUID "$dev" 2>/dev/null | head -n1)"
  act_pl="$(lsblk -n -o PARTLABEL "$dev" 2>/dev/null | head -n1)"
  [[ "$act_pu" == "$exp_pu" ]] || die "fail-closed: $role PARTUUID mismatch on $dev"
  if [[ -n "$exp_pl" && -n "$act_pl" && "$act_pl" != "$exp_pl" ]]; then
    die "fail-closed: $role PARTLABEL mismatch on $dev ('$act_pl' != '$exp_pl')"
  fi
  if [[ -n "$act_pl" && "$act_pl" != RAVIOS-${ID8}-* ]]; then
    die "fail-closed: partition $dev PARTLABEL '$act_pl' does not belong to install $ID8"
  fi
  read -r dsk pnum < <(python3 - "$dev" <<'PY'
import re, sys
dev = sys.argv[1]
m = re.match(r'^(/dev/(?:nvme\d+n\d+|mmcblk\d+))p(\d+)$', dev) or re.match(r'^(/dev/[a-zA-Z]+)(\d+)$', dev)
if not m:
    sys.exit(1)
print(m.group(1), m.group(2))
PY
)
  if [[ -n "$TARGET_DISK" && "$TARGET_DISK" != "$dsk" ]]; then
    die "fail-closed: identity partitions span multiple disks ($TARGET_DISK vs $dsk); ambiguous removal"
  fi
  TARGET_DISK="$dsk"
  FOUND_SPECS+=("${role}:${dev}:${pnum}:${act_pl}")
done

info "=== Phase 10 RaviOS Lifecycle Management ==="
info "  install_id:  $INSTALL_ID"
info "  target_disk: ${TARGET_DISK:-none-present}"
info "  owned partitions (${#FOUND_SPECS[@]}):"
for item in "${FOUND_SPECS[@]}"; do
  IFS=':' read -r role dev pnum pl <<<"$item"
  info "    - $role: $dev (part #$pnum, PARTLABEL=${pl:-none})"
done
info ""

if [[ "$STATUS_ONLY" -eq 1 || ( "$DO_UNINSTALL" -eq 0 && "$DRY_RUN" -eq 0 ) ]]; then
  exit 0
fi

if [[ "$DO_UNINSTALL" -eq 1 && "$DRY_RUN" -eq 1 ]]; then
  info "DRY-RUN uninstall would:"
  for item in "${FOUND_SPECS[@]}"; do
    IFS=':' read -r role dev pnum pl <<<"$item"
    info "  - delete partition #$pnum ($dev, $role) on $TARGET_DISK via sfdisk --delete"
  done
  info "  - remove UEFI boot entry labeled 'RaviOS (${ID8})' if present (keeping Ubuntu untouched)"
  info "  - leave released space as unallocated space (never merge into Ubuntu partitions)"
  exit 0
fi

if [[ "$DO_UNINSTALL" -eq 1 ]]; then
  [[ "$CONFIRM_TOKEN" == "YES-REMOVE-RAVIOS-INSTALL" ]] || die "refusing uninstall; pass --confirm-token YES-REMOVE-RAVIOS-INSTALL" 2
  need_cmd sfdisk

  [[ -n "$TARGET_DISK" && "${#FOUND_SPECS[@]}" -gt 0 ]] || die "no owned partitions found for install $INSTALL_ID"

  # Unmount any mounted RaviOS-owned partitions first
  for item in "${FOUND_SPECS[@]}"; do
    IFS=':' read -r role dev pnum pl <<<"$item"
    while IFS= read -r mpt; do
      [[ -n "$mpt" ]] || continue
      info "Unmounting $dev from $mpt ..."
      sudo umount "$mpt"
    done < <(lsblk -nr -o MOUNTPOINT "$dev" 2>/dev/null || true)
  done

  # Delete partition numbers in descending order so partition numbering stays predictable
  mapfile -t SORTED_SPECS < <(
    for item in "${FOUND_SPECS[@]}"; do
      IFS=':' read -r role dev pnum pl <<<"$item"
      printf '%04d:%s\n' "$pnum" "$item"
    done | sort -rn | cut -d: -f2-
  )

  for item in "${SORTED_SPECS[@]}"; do
    IFS=':' read -r role dev pnum pl <<<"$item"
    info "Deleting partition #$pnum ($dev, $role) on $TARGET_DISK ..."
    sudo sfdisk --delete "$TARGET_DISK" "$pnum"
  done

  sudo partprobe "$TARGET_DISK" 2>/dev/null || true
  sync

  if command -v efibootmgr >/dev/null 2>&1 && [[ -d /sys/firmware/efi/efivars ]]; then
    while IFS= read -r bootnum; do
      [[ -n "$bootnum" ]] || continue
      info "Removing UEFI boot entry Boot${bootnum} (RaviOS (${ID8})) ..."
      sudo efibootmgr -b "$bootnum" -B
    done < <(efibootmgr | awk -v lbl="RaviOS (${ID8})" '$0 ~ (" " lbl "$") {match($0, /^Boot([0-9A-Fa-f]{4})/, m); print m[1]}')
  fi

  info ""
  info "=== Remaining Partition Layout on $TARGET_DISK ==="
  lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID "$TARGET_DISK"
  info "Released space is now unallocated. Ubuntu partitions and EFI files remain untouched."
fi