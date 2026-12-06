#!/usr/bin/env bash
# RaviOS Phase 11 — End-to-end read-only verification report across identity,
# partitions, EFI boot entry, persistent-state metadata, docker-data, and A/B state.
#
# Safety:
#   - Read-only verification only; never mutates partition tables, filesystems, or NVRAM.
#
# Usage:
#   ./scripts/verify-ravios-end-to-end.sh --identity artifacts/install-identity-<uuid>.json
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

IDENTITY=""
EFI_MNT=""
EFI_OWN_MOUNT=0
STATE_MNT=""
STATE_OWN_MOUNT=0
DOCKER_MNT=""
DOCKER_OWN_MOUNT=0

die() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
info() { echo "$*"; }

cleanup() {
  local rc=$?
  set +e
  if [[ "${EFI_OWN_MOUNT:-0}" -eq 1 && -n "${EFI_MNT:-}" ]] && mountpoint -q "$EFI_MNT" 2>/dev/null; then
    sudo umount "$EFI_MNT" 2>/dev/null || true
    rmdir "$EFI_MNT" 2>/dev/null || true
  fi
  if [[ "${STATE_OWN_MOUNT:-0}" -eq 1 && -n "${STATE_MNT:-}" ]] && mountpoint -q "$STATE_MNT" 2>/dev/null; then
    sudo umount "$STATE_MNT" 2>/dev/null || true
    rmdir "$STATE_MNT" 2>/dev/null || true
  fi
  if [[ "${DOCKER_OWN_MOUNT:-0}" -eq 1 && -n "${DOCKER_MNT:-}" ]] && mountpoint -q "$DOCKER_MNT" 2>/dev/null; then
    sudo umount "$DOCKER_MNT" 2>/dev/null || true
    rmdir "$DOCKER_MNT" 2>/dev/null || true
  fi
  exit "$rc"
}
trap cleanup EXIT

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity) IDENTITY="${2:-}"; shift 2 ;;
    -h|--help) echo "Usage: $0 --identity artifacts/install-identity-<uuid>.json"; exit 2 ;;
    *) die "unknown option: $1" 2 ;;
  esac
done

[[ -n "$IDENTITY" && -f "$IDENTITY" ]] || die "need --identity path to install-identity-*.json" 2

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

find_existing_mount() {
  local dev_real="$1"
  lsblk -nr -o PATH,MOUNTPOINT 2>/dev/null | awk -v d="$dev_real" '$1==d && $2!="" {print $2; exit}'
}

mount_ro_if_needed() {
  local dev="$1" out_mnt_var="$2" out_own_var="$3"
  local existing
  existing="$(find_existing_mount "$dev")"
  if [[ -n "$existing" ]]; then
    printf -v "$out_mnt_var" '%s' "$existing"
    printf -v "$out_own_var" '0'
  else
    local tmp
    tmp="$(mktemp -d)"
    sudo mount -o ro "$dev" "$tmp"
    printf -v "$out_mnt_var" '%s' "$tmp"
    printf -v "$out_own_var" '1'
  fi
}

info "=== Phase 11 End-to-End Hardware & Installation Verification ==="
info "  install_id: $INSTALL_ID"

PASS=1
for spec in \
  "efi:${EFI_PARTUUID}:${EFI_PARTLABEL}" \
  "rootfs-a:${ROOTFS_A_PARTUUID}:${ROOTFS_A_PARTLABEL}" \
  "rootfs-b:${ROOTFS_B_PARTUUID}:${ROOTFS_B_PARTLABEL}" \
  "persistent-state:${PERSISTENT_STATE_PARTUUID}:${PERSISTENT_STATE_PARTLABEL}" \
  "docker-data:${DOCKER_DATA_PARTUUID}:${DOCKER_DATA_PARTLABEL}"
do
  IFS=':' read -r role pu pl <<<"$spec"
  if dev="$(resolve_by_partuuid "$pu" 2>/dev/null)"; then
    act_pl="$(lsblk -n -o PARTLABEL "$dev" 2>/dev/null | head -n1 || true)"
    info "  [OK] $role -> $dev (PARTUUID=$pu, PARTLABEL=${act_pl:-none})"
  else
    info "  [FAIL] $role missing (PARTUUID=$pu)"
    PASS=0
  fi
done

EFI_DEV="$(resolve_by_partuuid "$EFI_PARTUUID")"
STATE_DEV="$(resolve_by_partuuid "$PERSISTENT_STATE_PARTUUID")"
DOCKER_DEV="$(resolve_by_partuuid "$DOCKER_DATA_PARTUUID")"

mount_ro_if_needed "$EFI_DEV" EFI_MNT EFI_OWN_MOUNT
[[ -f "$EFI_MNT/ravios/identity.json" ]] && info "  [OK] EFI identity marker present" || { info "  [FAIL] EFI identity marker missing"; PASS=0; }
[[ -f "$EFI_MNT/EFI/BOOT/bootx64.efi" ]] && info "  [OK] EFI bootx64.efi present" || { info "  [WARN] EFI bootx64.efi not found"; }

mount_ro_if_needed "$STATE_DEV" STATE_MNT STATE_OWN_MOUNT
[[ -f "$STATE_MNT/ravios/state-meta.json" ]] && info "  [OK] Phase 6 state-meta.json present" || { info "  [WARN] Phase 6 state-meta.json missing"; }
[[ -f "$STATE_MNT/ravios/ab-state.json" ]] && info "  [OK] Phase 8 ab-state.json present" || { info "  [WARN] Phase 8 ab-state.json missing"; }
[[ -f "$STATE_MNT/ravios/swap-safety.json" ]] && info "  [OK] Phase 9 swap-safety.json present" || { info "  [WARN] Phase 9 swap-safety.json missing"; }

mount_ro_if_needed "$DOCKER_DEV" DOCKER_MNT DOCKER_OWN_MOUNT
[[ -d "$DOCKER_MNT/docker" ]] && info "  [OK] Phase 7 /docker directory present on docker-data" || { info "  [WARN] Phase 7 /docker directory missing"; }

if command -v efibootmgr >/dev/null 2>&1 && [[ -d /sys/firmware/efi/efivars ]]; then
  efibootmgr | grep -q "Ubuntu" && info "  [OK] Ubuntu UEFI boot entry present" || { info "  [WARN] Ubuntu UEFI boot entry not detected"; }
  efibootmgr | grep -q "RaviOS (${ID8})" && info "  [OK] RaviOS (${ID8}) UEFI boot entry present" || { info "  [WARN] RaviOS (${ID8}) UEFI boot entry not detected"; }
fi

if [[ "$PASS" -eq 1 ]]; then
  info "Overall status: PASS (all identity-bound partitions and core markers verified)."
  exit 0
else
  info "Overall status: FAIL (one or more identity-bound partitions missing)."
  exit 1
fi