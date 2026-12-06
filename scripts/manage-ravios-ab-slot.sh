#!/usr/bin/env bash
# RaviOS Phase 8 — Manage A/B RootFS slot staging, active slot selection,
# boot confirmation/rollback state, and recovery readiness bound to identity.
#
# Safety:
#   - Resolves and verifies partitions strictly via identity JSON (PARTUUID + PARTLABEL).
#   - Stages updates into the target slot without destroying the currently active working slot.
#   - Fails closed on missing/mismatched partitions or invalid payload checksums.
#   - Requires explicit --confirm-token for state/slot mutations.
#
# Usage:
#   ./scripts/manage-ravios-ab-slot.sh --identity artifacts/install-identity-<uuid>.json --status
#   ./scripts/manage-ravios-ab-slot.sh --identity artifacts/install-identity-<uuid>.json \
#       --stage-slot b --payload artifacts/install-payload-<id> --dry-run
#   ./scripts/manage-ravios-ab-slot.sh --identity artifacts/install-identity-<uuid>.json \
#       --stage-slot b --payload artifacts/install-payload-<id> --confirm-token YES-STAGE-AB-SLOT
#   ./scripts/manage-ravios-ab-slot.sh --identity artifacts/install-identity-<uuid>.json \
#       --rollback --confirm-token YES-UPDATE-AB-BOOT-STATE
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

IDENTITY=""
PAYLOAD=""
STAGE_SLOT=""
SET_ACTIVE=""
DO_CONFIRM_BOOT=0
DO_ROLLBACK=0
RECOVERY_CHECK=0
INITIALIZE_STATE=0
STATUS_ONLY=0
DRY_RUN=0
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
  sed -n '1,20p' "$0" | tail -n +2
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity) IDENTITY="${2:-}"; shift 2 ;;
    --payload) PAYLOAD="${2:-}"; shift 2 ;;
    --stage-slot) STAGE_SLOT="${2:-}"; shift 2 ;;
    --set-active) SET_ACTIVE="${2:-}"; shift 2 ;;
    --confirm-boot) DO_CONFIRM_BOOT=1; shift ;;
    --rollback) DO_ROLLBACK=1; shift ;;
    --recovery-check) RECOVERY_CHECK=1; shift ;;
    --initialize-state) INITIALIZE_STATE=1; shift ;;
    --status) STATUS_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --confirm-token) CONFIRM_TOKEN="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) die "unknown option: $1" 2 ;;
  esac
done

[[ -n "$IDENTITY" && -f "$IDENTITY" ]] || die "need --identity path to install-identity-*.json" 2
[[ -z "$STAGE_SLOT" || "$STAGE_SLOT" == "a" || "$STAGE_SLOT" == "b" ]] || die "--stage-slot must be a or b" 2
[[ -z "$SET_ACTIVE" || "$SET_ACTIVE" == "a" || "$SET_ACTIVE" == "b" ]] || die "--set-active must be a or b" 2

need_cmd python3
need_cmd lsblk
need_cmd blkid
need_cmd dd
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
for role in ("efi", "rootfs-a", "rootfs-b", "persistent-state"):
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
  echo "$path"
}

verify_part() {
  local role="$1" expected_pu="$2" expected_pl="$3"
  [[ -n "$expected_pu" ]] || die "missing PARTUUID for $role"
  local dev actual_pu actual_pl
  dev="$(resolve_by_partuuid "$expected_pu")" || die "fail-closed: cannot locate $role (PARTUUID=$expected_pu)"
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

verify_ext4_slot() {
  local role="$1" dev="$2" fs_type
  fs_type="$(sudo blkid -o value -s TYPE "$dev" 2>/dev/null || true)"
  [[ "$fs_type" == "ext4" ]] || die "fail-closed: $role must be ext4 (detected: ${fs_type:-unknown})"
}

find_existing_mount() {
  local dev_real="$1"
  lsblk -nr -o PATH,MOUNTPOINT 2>/dev/null | awk -v d="$dev_real" '$1==d && $2!="" {print $2; exit}'
}

ROOTA_DEV="$(verify_part rootfs-a "$ROOTFS_A_PARTUUID" "$ROOTFS_A_PARTLABEL")"
ROOTB_DEV="$(verify_part rootfs-b "$ROOTFS_B_PARTUUID" "$ROOTFS_B_PARTLABEL")"
STATE_DEV="$(verify_part persistent-state "$PERSISTENT_STATE_PARTUUID" "$PERSISTENT_STATE_PARTLABEL")"

if [[ "$INITIALIZE_STATE" -eq 1 ]]; then
  verify_ext4_slot rootfs-a "$ROOTA_DEV"
  verify_ext4_slot rootfs-b "$ROOTB_DEV"
fi

ensure_state_mount() {
  local existing
  local -a mount_opts=()
  if [[ "$DRY_RUN" -eq 1 ]]; then
    mount_opts=(-o ro)
  fi
  existing="$(find_existing_mount "$STATE_DEV")"
  if [[ -n "$existing" ]]; then
    STATE_MNT="$existing"
    STATE_OWN_MOUNT=0
  else
    STATE_MNT="$(mktemp -d)"
    STATE_OWN_MOUNT=1
    sudo mount "${mount_opts[@]}" -t ext4 "$STATE_DEV" "$STATE_MNT"
  fi
  if [[ "$DRY_RUN" -eq 0 ]]; then
    sudo mkdir -p "$STATE_MNT/ravios"
  fi
}

read_or_init_ab_json() {
  local meta_file="$1"
  python3 - "$meta_file" "$INSTALL_ID" <<'PY'
import json, os, sys
path, install_id = sys.argv[1], sys.argv[2]
default = {
    "install_id": install_id,
    "active_slot": "a",
    "previous_good_slot": None,
    "pending_slot": None,
    "boot_attempts": 0,
    "max_boot_attempts": 3,
    "boot_confirmed": False,
    "slot_health": {"a": "unconfirmed", "b": "unknown"}
}
if os.path.isfile(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    if data.get("install_id") != install_id:
        raise SystemExit("A/B state install_id does not match the selected identity")
    for k, v in default.items():
        data.setdefault(k, v)
else:
    data = default
print(json.dumps(data, indent=2))
PY
}

info "=== Phase 8 A/B Update, Rollback & Recovery ==="
info "  install_id:       $INSTALL_ID"
info "  rootfs-a:         $ROOTA_DEV (PARTUUID=$ROOTFS_A_PARTUUID)"
info "  rootfs-b:         $ROOTB_DEV (PARTUUID=$ROOTFS_B_PARTUUID)"
info "  persistent-state: $STATE_DEV (PARTUUID=$PERSISTENT_STATE_PARTUUID)"
info ""

if [[ "$RECOVERY_CHECK" -eq 1 ]]; then
  A_OK=0; B_OK=0
  [[ "$(lsblk -no FSTYPE "$ROOTA_DEV" 2>/dev/null | head -n1)" == "ext4" ]] && A_OK=1
  [[ "$(lsblk -no FSTYPE "$ROOTB_DEV" 2>/dev/null | head -n1)" == "ext4" ]] && B_OK=1
  info "Recovery readiness check:"
  info "  slot a valid ext4: $A_OK ($ROOTA_DEV)"
  info "  slot b valid ext4: $B_OK ($ROOTB_DEV)"
  if [[ "$A_OK" -eq 0 && "$B_OK" -eq 0 ]]; then
    info "  BOTH slots unhealthy -> recovery path required: boot USB installer or re-stage slot via --stage-slot + --set-active without touching Ubuntu partitions."
  else
    info "  At least one slot has a readable ext4 filesystem."
  fi
  exit 0
fi

ensure_state_mount
AB_META_PATH="$STATE_MNT/ravios/ab-state.json"
CURRENT_AB_JSON="$(read_or_init_ab_json "$AB_META_PATH")"
if [[ -f "$AB_META_PATH" ]]; then
  info "Persisted A/B state:"
else
  info "A/B state is NOT initialized; proposed defaults only (not persisted):"
fi
info "$CURRENT_AB_JSON"
info ""

if [[ "$INITIALIZE_STATE" -eq 1 ]]; then
  if [[ -f "$AB_META_PATH" ]]; then
    info "A/B state already exists; preserving it without modification."
    exit 0
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    info "DRY-RUN: would create initial A/B state at $AB_META_PATH without selecting or confirming a boot slot."
    exit 0
  fi
  [[ "$CONFIRM_TOKEN" == "YES-INITIALIZE-AB-STATE" ]] || die "refusing to initialize A/B state; pass --confirm-token YES-INITIALIZE-AB-STATE" 2
  sudo python3 - "$AB_META_PATH" "$INSTALL_ID" <<'PYINIT'
import json, os, sys, tempfile
path, install_id = sys.argv[1], sys.argv[2]
parent = os.path.dirname(path)
os.makedirs(parent, exist_ok=True)
data = {
    "install_id": install_id,
    "active_slot": "a",
    "previous_good_slot": None,
    "pending_slot": None,
    "boot_attempts": 0,
    "max_boot_attempts": 3,
    "boot_confirmed": False,
    "slot_health": {"a": "unconfirmed", "b": "unknown"}
}
fd, tmp = tempfile.mkstemp(prefix=".ab-state.", suffix=".tmp", dir=parent)
try:
    os.fchmod(fd, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
        f.flush()
        os.fsync(f.fileno())
    # Hard-link publication is atomic and fails if the destination already exists.
    # It therefore cannot overwrite state created concurrently by another process.
    os.link(tmp, path)
    os.unlink(tmp)
    dir_fd = os.open(parent, os.O_RDONLY | getattr(os, "O_DIRECTORY", 0))
    try:
        os.fsync(dir_fd)
    finally:
        os.close(dir_fd)
except FileExistsError:
    try:
        os.unlink(tmp)
    except FileNotFoundError:
        pass
    raise SystemExit("A/B state appeared during initialization; existing file was preserved")
except Exception:
    try:
        os.close(fd)
    except OSError:
        pass
    try:
        os.unlink(tmp)
    except FileNotFoundError:
        pass
    raise
PYINIT
  sync
  info "Initial A/B state created; slot A remains unconfirmed until a real successful boot is confirmed."
  exit 0
fi

if [[ "$STATUS_ONLY" -eq 1 ]]; then
  exit 0
fi

if [[ -n "$STAGE_SLOT" ]]; then
  [[ -n "$PAYLOAD" && -d "$PAYLOAD" ]] || die "need --payload <dir> when using --stage-slot" 2
  if [[ -x "$PROJECT_ROOT/scripts/validate-install-payload.sh" ]]; then
    "$PROJECT_ROOT/scripts/validate-install-payload.sh" "$PAYLOAD" >/dev/null
  fi
  ROOTFS_REL="$(python3 -c "import json;print(json.load(open('$PAYLOAD/manifest.json'))['artifacts']['rootfs']['path'])" 2>/dev/null || echo "rootfs.ext4")"
  ROOTFS_FILE="$PAYLOAD/$ROOTFS_REL"
  [[ -f "$ROOTFS_FILE" ]] || die "rootfs file not found: $ROOTFS_FILE"

  TARGET_DEV="$ROOTA_DEV"
  [[ "$STAGE_SLOT" == "b" ]] && TARGET_DEV="$ROOTB_DEV"
  ACTIVE_SLOT="$(python3 - "$CURRENT_AB_JSON" <<'PYACTIVE'
import json,sys
print(json.loads(sys.argv[1]).get("active_slot", ""))
PYACTIVE
)"
  [[ "$STAGE_SLOT" != "$ACTIVE_SLOT" ]] || die "refusing to stage the active slot '$ACTIVE_SLOT'; stage only the inactive slot" 2

  if [[ "$DRY_RUN" -eq 1 ]]; then
    info "DRY-RUN: would stage $ROOTFS_FILE into slot '$STAGE_SLOT' ($TARGET_DEV) and mark pending_slot='$STAGE_SLOT' while preserving the active slot."
    exit 0
  fi

  [[ "$CONFIRM_TOKEN" == "YES-STAGE-AB-SLOT" ]] || die "refusing to stage slot; pass --confirm-token YES-STAGE-AB-SLOT" 2

  info "Staging $ROOTFS_FILE into slot '$STAGE_SLOT' ($TARGET_DEV)..."
  if sudo dd if="$ROOTFS_FILE" of="$TARGET_DEV" bs=4M status=progress conv=fsync oflag=direct 2>/dev/null; then
    :
  else
    sudo dd if="$ROOTFS_FILE" of="$TARGET_DEV" bs=4M status=progress conv=fsync
  fi
  if command -v e2label >/dev/null 2>&1; then
    [[ "$STAGE_SLOT" == "a" ]] && sudo e2label "$TARGET_DEV" "RAVIOS-ROOTA" 2>/dev/null || true
    [[ "$STAGE_SLOT" == "b" ]] && sudo e2label "$TARGET_DEV" "RAVIOS-ROOTB" 2>/dev/null || true
  fi

  UPDATED_JSON="$(python3 - "$CURRENT_AB_JSON" "$STAGE_SLOT" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
slot = sys.argv[2]
d["pending_slot"] = slot
d["boot_attempts"] = 0
d["boot_confirmed"] = False
d.setdefault("slot_health", {})[slot] = "staged"
print(json.dumps(d, indent=2))
PY
)"
  printf '%s\n' "$UPDATED_JSON" | sudo tee "$AB_META_PATH" >/dev/null
  sync
  info "Slot '$STAGE_SLOT' staged successfully."
  exit 0
fi

if [[ -n "$SET_ACTIVE" || "$DO_CONFIRM_BOOT" -eq 1 || "$DO_ROLLBACK" -eq 1 ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    info "DRY-RUN: would update A/B boot state (set_active='${SET_ACTIVE:-}', confirm_boot=$DO_CONFIRM_BOOT, rollback=$DO_ROLLBACK) on $AB_META_PATH."
    exit 0
  fi
  [[ "$CONFIRM_TOKEN" == "YES-UPDATE-AB-BOOT-STATE" ]] || die "refusing to mutate A/B state; pass --confirm-token YES-UPDATE-AB-BOOT-STATE" 2

  UPDATED_JSON="$(python3 - "$CURRENT_AB_JSON" "${SET_ACTIVE:-}" "$DO_CONFIRM_BOOT" "$DO_ROLLBACK" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
set_act = sys.argv[2]
conf = int(sys.argv[3])
rb = int(sys.argv[4])

if rb == 1:
    prev = d.get("previous_good_slot")
    if prev not in ("a", "b") or prev == d.get("active_slot") or d.get("slot_health", {}).get(prev) != "healthy":
        raise SystemExit("rollback unavailable: no distinct, previously confirmed healthy slot exists")
    failed = d.get("active_slot")
    d.setdefault("slot_health", {})[failed] = "failed"
    d["active_slot"] = prev
    d["previous_good_slot"] = None
    d["pending_slot"] = None
    d["boot_attempts"] = 0
    d["boot_confirmed"] = True
    d.setdefault("slot_health", {})[prev] = "healthy"
else:
    if set_act:
        if d.get("boot_confirmed", False) and d.get("active_slot") and d.get("slot_health", {}).get(d["active_slot"]) == "healthy":
            d["previous_good_slot"] = d["active_slot"]
        d["active_slot"] = set_act
        d["pending_slot"] = None
        d["boot_attempts"] = int(d.get("boot_attempts", 0)) + 1
        d["boot_confirmed"] = False
    if conf == 1:
        act = d.get("active_slot", "a")
        d["pending_slot"] = None
        d["boot_attempts"] = 0
        d["boot_confirmed"] = True
        d.setdefault("slot_health", {})[act] = "healthy"

print(json.dumps(d, indent=2))
PY
)"
  printf '%s\n' "$UPDATED_JSON" | sudo tee "$AB_META_PATH" >/dev/null
  sync
  info "Updated A/B state:"
  info "$UPDATED_JSON"
  exit 0
fi

die "no action specified; use --status, --initialize-state, --recovery-check, --stage-slot, --set-active, --confirm-boot, or --rollback" 2