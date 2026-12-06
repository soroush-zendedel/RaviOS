#!/usr/bin/env bash
# RaviOS Phase 5 — Inspect and register an independent UEFI boot entry for RaviOS
# without modifying Ubuntu's EFI files or Ubuntu boot entry.
#
# Safety:
#   - Validates RaviOS EFI partition via identity JSON (PARTUUID + PARTLABEL).
#   - Verifies /EFI/BOOT/bootx64.efi and /ravios/identity.json on RaviOS EFI partition.
#   - Never touches Ubuntu ESP or \EFI\ubuntu\* files.
#   - Requires --confirm-token YES-WRITE-BOOT-ENTRY to modify UEFI NVRAM via efibootmgr.
#
# Usage:
#   ./scripts/configure-ravios-efi-boot.sh --identity artifacts/install-identity-<uuid>.json --status
#   ./scripts/configure-ravios-efi-boot.sh --identity artifacts/install-identity-<uuid>.json --dry-run
#   ./scripts/configure-ravios-efi-boot.sh --identity artifacts/install-identity-<uuid>.json \
#       --confirm-token YES-WRITE-BOOT-ENTRY
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

IDENTITY=""
DRY_RUN=0
STATUS_ONLY=0
CONFIRM_TOKEN=""
ENTRY_LABEL=""
LOADER_PATH='\EFI\BOOT\bootx64.efi'
KEEP_UBUNTU_FIRST=1
EFI_MNT=""
EFI_OWN_MOUNT=0

die() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
info() { echo "$*"; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }

cleanup() {
  local rc=$?
  set +e
  if [[ "${EFI_OWN_MOUNT:-0}" -eq 1 && -n "${EFI_MNT:-}" ]]; then
    if mountpoint -q "$EFI_MNT" 2>/dev/null; then
      sudo umount "$EFI_MNT" 2>/dev/null || true
    fi
    if [[ -d "$EFI_MNT" ]]; then
      rmdir "$EFI_MNT" 2>/dev/null || true
    fi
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
    --dry-run) DRY_RUN=1; shift ;;
    --status) STATUS_ONLY=1; shift ;;
    --confirm-token) CONFIRM_TOKEN="${2:-}"; shift 2 ;;
    --label) ENTRY_LABEL="${2:-}"; shift 2 ;;
    --loader) LOADER_PATH="${2:-}"; shift 2 ;;
    --allow-ravios-first) KEEP_UBUNTU_FIRST=0; shift ;;
    -h|--help) usage ;;
    *) die "unknown option: $1" 2 ;;
  esac
done

[[ -n "$IDENTITY" && -f "$IDENTITY" ]] || die "need --identity path to install-identity-*.json" 2

need_cmd python3
need_cmd lsblk
need_cmd blkid
need_cmd efibootmgr

[[ -d /sys/firmware/efi/efivars ]] || die "UEFI efivars not detected; Phase 5 requires UEFI boot mode"

eval "$(python3 - "$IDENTITY" <<'PY'
import json, sys, shlex
with open(sys.argv[1], encoding="utf-8") as f:
    idn = json.load(f)
def q(s):
    return shlex.quote(str(s) if s is not None else "")
efi = ((idn.get("partitions") or {}).get("efi") or {})
print(f"INSTALL_ID={q(idn.get('install_id',''))}")
print(f"EFI_PARTUUID={q(efi.get('partuuid',''))}")
print(f"EFI_PARTLABEL={q(efi.get('partlabel',''))}")
print(f"EFI_FSUUID={q(efi.get('fsuuid',''))}")
PY
)"

[[ -n "$INSTALL_ID" && -n "$EFI_PARTUUID" ]] || die "identity missing install_id or efi partuuid"
ID8="$(echo "$INSTALL_ID" | tr -d '-' | cut -c1-8 | tr 'a-f' 'A-F')"
[[ -n "$ENTRY_LABEL" ]] || ENTRY_LABEL="RaviOS (${ID8})"

resolve_by_partuuid() {
  local want="$1"
  local path
  path="$(lsblk -n -o PATH,PARTUUID 2>/dev/null | awk -v u="$want" '$2==u {print $1; exit}')"
  if [[ -z "$path" || ! -b "$path" ]] && [[ -b "/dev/disk/by-partuuid/$want" ]]; then
    path="$(readlink -f "/dev/disk/by-partuuid/$want")"
  fi
  [[ -n "$path" && -b "$path" ]] || return 1
  echo "$path"
}

find_existing_mount() {
  local dev_real="$1"
  lsblk -nr -o PATH,MOUNTPOINT 2>/dev/null | awk -v d="$dev_real" '$1==d && $2!="" {print $2; exit}'
}

EFI_DEV="$(resolve_by_partuuid "$EFI_PARTUUID")" || die "cannot locate EFI partition for PARTUUID=$EFI_PARTUUID"
EFI_DEV_REAL="$(readlink -f "$EFI_DEV")"
ACTUAL_PU="$(lsblk -n -o PARTUUID "$EFI_DEV_REAL" 2>/dev/null | head -n1)"
ACTUAL_PL="$(lsblk -n -o PARTLABEL "$EFI_DEV_REAL" 2>/dev/null | head -n1)"

[[ "$ACTUAL_PU" == "$EFI_PARTUUID" ]] || die "EFI PARTUUID mismatch on $EFI_DEV_REAL"
if [[ -n "$EFI_PARTLABEL" && -n "$ACTUAL_PL" ]]; then
  [[ "$ACTUAL_PL" == "$EFI_PARTLABEL" ]] || die "EFI PARTLABEL mismatch: got '$ACTUAL_PL', expected '$EFI_PARTLABEL'"
fi
if [[ -n "$ACTUAL_PL" && "$ACTUAL_PL" != "RAVIOS-${ID8}-EFI" ]]; then
  die "EFI PARTLABEL '$ACTUAL_PL' does not match expected 'RAVIOS-${ID8}-EFI'"
fi

read -r PARENT_DISK PART_NUM < <(python3 - "$EFI_DEV_REAL" <<'PY'
import os, re, sys
dev = os.path.realpath(sys.argv[1])
m = re.match(r'^(/dev/(?:nvme\d+n\d+|mmcblk\d+))p(\d+)$', dev)
if not m:
    m = re.match(r'^(/dev/[a-zA-Z]+)(\d+)$', dev)
if not m:
    sys.exit(1)
print(m.group(1), m.group(2))
PY
)
[[ -n "${PARENT_DISK:-}" && -n "${PART_NUM:-}" ]] || die "could not determine parent disk and partition number for $EFI_DEV_REAL"

EXISTING_MNT="$(find_existing_mount "$EFI_DEV_REAL")"
if [[ -n "$EXISTING_MNT" ]]; then
  EFI_MNT="$EXISTING_MNT"
  EFI_OWN_MOUNT=0
else
  EFI_MNT="$(mktemp -d)"
  EFI_OWN_MOUNT=1
  sudo mount -o ro "$EFI_DEV_REAL" "$EFI_MNT"
fi

LOADER_UNIX="${LOADER_PATH//\\//}"
LOADER_UNIX="/${LOADER_UNIX#/}"
[[ -f "${EFI_MNT}${LOADER_UNIX}" ]] || die "EFI loader not found on $EFI_DEV_REAL at ${LOADER_UNIX}"
[[ -f "${EFI_MNT}/ravios/identity.json" ]] || die "identity marker missing on $EFI_DEV_REAL at /ravios/identity.json"

if [[ "$EFI_OWN_MOUNT" -eq 1 ]]; then
  sudo umount "$EFI_MNT"
  rmdir "$EFI_MNT"
  EFI_MNT=""
  EFI_OWN_MOUNT=0
fi

info "=== Phase 5 UEFI Boot Inspection ==="
info "  install_id:    $INSTALL_ID"
info "  ravios efi:    $EFI_DEV_REAL (disk=$PARENT_DISK, part=$PART_NUM, PARTUUID=$EFI_PARTUUID)"
info "  loader path:   $LOADER_PATH"
info "  entry label:   $ENTRY_LABEL"
info ""
efibootmgr -v
info ""

if [[ "$STATUS_ONLY" -eq 1 ]]; then
  exit 0
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  info "DRY-RUN: would execute:"
  info "  sudo efibootmgr --create --disk \"$PARENT_DISK\" --part \"$PART_NUM\" --label \"$ENTRY_LABEL\" --loader \"$LOADER_PATH\""
  info "  Preserves Ubuntu EFI files and existing Boot0000* Ubuntu entry."
  if [[ "$KEEP_UBUNTU_FIRST" -eq 1 ]]; then
    info "  Keeps existing Ubuntu boot priority first when present."
  fi
  info "Nothing written to UEFI NVRAM."
  exit 0
fi

if [[ "$CONFIRM_TOKEN" != "YES-WRITE-BOOT-ENTRY" ]]; then
  die "refusing to write UEFI boot entry. Run with --status, --dry-run, or --confirm-token YES-WRITE-BOOT-ENTRY." 2
fi

info "Registering independent UEFI boot entry for RaviOS..."
sudo efibootmgr --create \
  --disk "$PARENT_DISK" \
  --part "$PART_NUM" \
  --label "$ENTRY_LABEL" \
  --loader "$LOADER_PATH"

if [[ "$KEEP_UBUNTU_FIRST" -eq 1 ]]; then
  UBUNTU_NUM="$(efibootmgr | awk '/^Boot[0-9A-Fa-f]{4}\*? Ubuntu$/ {sub(/^Boot/,""); sub(/\*$/,""); print $1; exit}')"
  RAVIOS_NUM="$(efibootmgr | awk -v lbl="$ENTRY_LABEL" '$0 ~ (" " lbl "$") {sub(/^Boot/,""); sub(/\*$/,""); print $1; exit}')"
  CURRENT_ORDER="$(efibootmgr | awk -F': ' '/^BootOrder:/ {print $2; exit}')"
  if [[ -n "$UBUNTU_NUM" && -n "$RAVIOS_NUM" && -n "$CURRENT_ORDER" ]]; then
    NEW_ORDER="$(python3 - "$CURRENT_ORDER" "$UBUNTU_NUM" "$RAVIOS_NUM" <<'PY'
import sys
order = [x.strip() for x in sys.argv[1].split(",") if x.strip()]
ub = sys.argv[2].strip()
rv = sys.argv[3].strip()
order = [x for x in order if x != ub and x != rv]
result = [ub, rv] + order
print(",".join(result))
PY
)"
    if [[ -n "$NEW_ORDER" ]]; then
      sudo efibootmgr -o "$NEW_ORDER"
    fi
  fi
fi

info ""
info "=== Updated UEFI Boot Entries ==="
efibootmgr -v
info ""
info "Phase 5 UEFI boot registration completed. Ubuntu entry and EFI files were preserved."