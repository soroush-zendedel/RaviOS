#!/usr/bin/env bash
# RaviOS Phase 6 — Validate immutable RootFS slots and initialize/inspect
# persistent-state layout for runtime writable layers (OverlayFS) without
# touching Ubuntu partitions or writing into immutable base RootFS.
#
# Safety:
#   - Resolves and verifies partitions strictly via identity JSON (PARTUUID + PARTLABEL).
#   - Never writes into immutable RootFS partitions; fails closed if persistent-state is
#     missing, unreadable, or fails verification.
#   - Requires --confirm-token YES-CONFIGURE-IMMUTABLE-STATE to write state layout.
#
# Usage:
#   ./scripts/configure-ravios-immutable-state.sh --identity artifacts/install-identity-<uuid>.json --status
#   ./scripts/configure-ravios-immutable-state.sh --identity artifacts/install-identity-<uuid>.json --dry-run
#   ./scripts/configure-ravios-immutable-state.sh --identity artifacts/install-identity-<uuid>.json \
#       --slot a --confirm-token YES-CONFIGURE-IMMUTABLE-STATE
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

IDENTITY=""
SLOT="a"
DRY_RUN=0
STATUS_ONLY=0
CONFIRM_TOKEN=""

STATE_MNT=""
STATE_OWN_MOUNT=0

die() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
info() { echo "$*"; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }

cleanup() {
  local rc=$?
  set +e
  if [[ "${STATE_OWN_MOUNT:-0}" -eq 1 && -n "${STATE_MNT:-}" ]]; then
    if mountpoint -q "$STATE_MNT" 2>/dev/null; then
      sudo umount "$STATE_MNT" 2>/dev/null || true
    fi
    if [[ -d "$STATE_MNT" ]]; then
      rmdir "$STATE_MNT" 2>/dev/null || true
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
    --slot) SLOT="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --status) STATUS_ONLY=1; shift ;;
    --confirm-token) CONFIRM_TOKEN="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) die "unknown option: $1" 2 ;;
  esac
done

[[ -n "$IDENTITY" && -f "$IDENTITY" ]] || die "need --identity path to install-identity-*.json" 2
case "$SLOT" in
  a|b) ;;
  *) die "--slot must be a or b" 2 ;;
esac

need_cmd python3
need_cmd lsblk
need_cmd blkid
need_cmd mount
need_cmd umount

eval "$(python3 - "$IDENTITY" <<'PY'
import json, sys, shlex
with open(sys.argv[1], encoding="utf-8") as f:
    idn = json.load(f)
def q(s):
    return shlex.quote(str(s) if s is not None else "")
parts = idn.get("partitions") or {}
print(f"INSTALL_ID={q(idn.get('install_id',''))}")
for role in ("rootfs-a", "rootfs-b", "persistent-state", "docker-data"):
    p = parts.get(role) or {}
    key = role.upper().replace("-", "_")
    print(f"{key}_PARTUUID={q(p.get('partuuid',''))}")
    print(f"{key}_PARTLABEL={q(p.get('partlabel',''))}")
    print(f"{key}_FSUUID={q(p.get('fsuuid',''))}")
PY
)"

[[ -n "$INSTALL_ID" ]] || die "identity missing install_id"
[[ -n "$PERSISTENT_STATE_PARTUUID" ]] || die "identity missing persistent-state partuuid"
ID8="$(echo "$INSTALL_ID" | tr -d '-' | cut -c1-8 | tr 'a-f' 'A-F')"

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

verify_part() {
  local role="$1" expected_pu="$2" expected_pl="$3"
  [[ -n "$expected_pu" ]] || die "missing PARTUUID for $role"
  local dev actual_pu actual_pl
  dev="$(resolve_by_partuuid "$expected_pu")" || die "fail-closed: cannot find block device for $role (PARTUUID=$expected_pu)"
  dev="$(readlink -f "$dev")"
  actual_pu="$(lsblk -n -o PARTUUID "$dev" 2>/dev/null | head -n1)"
  actual_pl="$(lsblk -n -o PARTLABEL "$dev" 2>/dev/null | head -n1)"
  [[ "$actual_pu" == "$expected_pu" ]] || die "fail-closed: $role PARTUUID mismatch on $dev"
  if [[ -n "$expected_pl" && -n "$actual_pl" ]]; then
    [[ "$actual_pl" == "$expected_pl" ]] || die "fail-closed: $role PARTLABEL mismatch ('$actual_pl' != '$expected_pl')"
  fi
  if [[ -n "$actual_pl" && "$actual_pl" != RAVIOS-${ID8}-* ]]; then
    die "fail-closed: $role PARTLABEL '$actual_pl' does not match RAVIOS-${ID8}-*"
  fi
  echo "$dev"
}

find_existing_mount() {
  local dev_real="$1"
  lsblk -nr -o PATH,MOUNTPOINT 2>/dev/null | awk -v d="$dev_real" '$1==d && $2!="" {print $2; exit}'
}

ROOTA_DEV="$(verify_part rootfs-a "$ROOTFS_A_PARTUUID" "$ROOTFS_A_PARTLABEL")"
ROOTB_DEV="$(verify_part rootfs-b "$ROOTFS_B_PARTUUID" "$ROOTFS_B_PARTLABEL")"
STATE_DEV="$(verify_part persistent-state "$PERSISTENT_STATE_PARTUUID" "$PERSISTENT_STATE_PARTLABEL")"

STATE_FSTYPE="$(lsblk -no FSTYPE "$STATE_DEV" 2>/dev/null | head -n1 || true)"
[[ "$STATE_FSTYPE" == "ext4" ]] || die "fail-closed: persistent-state ($STATE_DEV) expected ext4, got '${STATE_FSTYPE:-unknown}'"

TARGET_ROOT_DEV="$ROOTA_DEV"
[[ "$SLOT" == "b" ]] && TARGET_ROOT_DEV="$ROOTB_DEV"

info "=== Phase 6 Immutable RootFS & Persistent State ==="
info "  install_id:       $INSTALL_ID"
info "  selected slot:    $SLOT ($TARGET_ROOT_DEV)"
info "  rootfs-a:         $ROOTA_DEV (immutable base target: ro)"
info "  rootfs-b:         $ROOTB_DEV (immutable base target: ro)"
info "  persistent-state: $STATE_DEV ($STATE_FSTYPE, PARTUUID=$PERSISTENT_STATE_PARTUUID)"
info "  docker-data:      kept separate from persistent-state (${DOCKER_DATA_PARTUUID:-unlisted})"
info ""

if [[ "$STATUS_ONLY" -eq 1 ]]; then
  lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID,MOUNTPOINT "$ROOTA_DEV" "$ROOTB_DEV" "$STATE_DEV" 2>/dev/null || true
  exit 0
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  info "DRY-RUN: would validate persistent-state ($STATE_DEV) and prepare:"
  info "  - /overlay/a/upper, /overlay/a/work"
  info "  - /overlay/b/upper, /overlay/b/work"
  info "  - /state"
  info "  - /ravios/state-meta.json (install_id=$INSTALL_ID, active_slot=$SLOT, rootfs_mode=ro)"
  info "  - keep $TARGET_ROOT_DEV read-only (no writes to immutable RootFS)"
  exit 0
fi

if [[ "$CONFIRM_TOKEN" != "YES-CONFIGURE-IMMUTABLE-STATE" ]]; then
  die "refusing to write persistent-state layout. Use --status, --dry-run, or --confirm-token YES-CONFIGURE-IMMUTABLE-STATE." 2
fi

EXISTING_MNT="$(find_existing_mount "$STATE_DEV")"
if [[ -n "$EXISTING_MNT" ]]; then
  STATE_MNT="$EXISTING_MNT"
  STATE_OWN_MOUNT=0
else
  STATE_MNT="$(mktemp -d)"
  STATE_OWN_MOUNT=1
  sudo mount -t ext4 "$STATE_DEV" "$STATE_MNT"
fi

sudo mkdir -p \
  "$STATE_MNT/overlay/a/upper" \
  "$STATE_MNT/overlay/a/work" \
  "$STATE_MNT/overlay/b/upper" \
  "$STATE_MNT/overlay/b/work" \
  "$STATE_MNT/state" \
  "$STATE_MNT/ravios"

cat <<EOF | sudo tee "$STATE_MNT/ravios/state-meta.json" >/dev/null
{
  "install_id": "$INSTALL_ID",
  "active_slot": "$SLOT",
  "rootfs_mount_mode": "ro",
  "overlay_paths": {
    "a": {
      "upper": "/overlay/a/upper",
      "work": "/overlay/a/work"
    },
    "b": {
      "upper": "/overlay/b/upper",
      "work": "/overlay/b/work"
    }
  },
  "persistent_state_dir": "/state"
}
EOF

sync
info "Persistent-state layout initialized on $STATE_DEV:"
find "$STATE_MNT" -maxdepth 3 -ls 2>/dev/null || ls -la "$STATE_MNT"
info ""
info "Phase 6 persistent-state layout configured without modifying immutable RootFS."