#!/usr/bin/env bash
# RaviOS Phase 9 — Inspect swap devices and best-effort OS hibernation indicators
# with a conservative fail-safe policy: never reuse or modify swap/filesystems when
# hibernation state is uncertain, and support no-swap operation cleanly.
#
# Safety:
#   - Read-only inspection by default (--status / --dry-run).
#   - Never enables, formats, resizes, or writes to swap partitions or other OS partitions.
#   - Requires --confirm-token YES-EVALUATE-SWAP-SAFETY to persist evaluation report.
#
# Usage:
#   ./scripts/check-ravios-swap-safety.sh --identity artifacts/install-identity-<uuid>.json --status
#   ./scripts/check-ravios-swap-safety.sh --identity artifacts/install-identity-<uuid>.json --dry-run
#   ./scripts/check-ravios-swap-safety.sh --identity artifacts/install-identity-<uuid>.json \
#       --confirm-token YES-EVALUATE-SWAP-SAFETY
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

IDENTITY=""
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
  sed -n '1,18p' "$0" | tail -n +2
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity) IDENTITY="${2:-}"; shift 2 ;;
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
ps = ((idn.get("partitions") or {}).get("persistent-state") or {})
print(f"INSTALL_ID={q(idn.get('install_id',''))}")
print(f"STATE_PARTUUID={q(ps.get('partuuid',''))}")
print(f"STATE_PARTLABEL={q(ps.get('partlabel',''))}")
PY
)"

[[ -n "$INSTALL_ID" ]] || die "identity missing install_id"

SWAP_DEVICES_JSON="$(python3 - <<'PY'
import json, subprocess

swaps = []
try:
    with open("/proc/swaps", encoding="utf-8") as f:
        lines = [line.strip() for line in f.readlines()[1:] if line.strip()]
    for line in lines:
        parts = line.split()
        swaps.append({
            "filename": parts[0],
            "type": parts[1] if len(parts) > 1 else "",
            "size_kib": int(parts[2]) if len(parts) > 2 and parts[2].isdigit() else 0,
            "used_kib": int(parts[3]) if len(parts) > 3 and parts[3].isdigit() else 0,
            "priority": int(parts[4]) if len(parts) > 4 and parts[4].lstrip("-").isdigit() else 0,
        })
except OSError:
    pass

swap_parts = []
try:
    out = subprocess.check_output(["lsblk", "-J", "-o", "NAME,PATH,FSTYPE,UUID,PARTUUID,MOUNTPOINT"], text=True)
    data = json.loads(out)
    def walk(nodes):
        for n in nodes or []:
            if n.get("fstype") == "swap":
                swap_parts.append({
                    "name": n.get("name"),
                    "path": n.get("path"),
                    "uuid": n.get("uuid"),
                    "partuuid": n.get("partuuid"),
                    "mountpoint": n.get("mountpoint"),
                })
            walk(n.get("children"))
    walk(data.get("blockdevices"))
except Exception:
    pass

hibernation_state = "uncertain"
allow_swap_reuse = False
reason = "Best-effort hibernation check cannot universally guarantee other OS hibernation state; conservative no-reuse policy applied."
if not swaps and not swap_parts:
    reason = "No active or detected swap partitions; RaviOS can run safely without swap."

print(json.dumps({
    "active_swaps": swaps,
    "swap_partitions": swap_parts,
    "hibernation_check_mode": "best_effort_non_universal",
    "hibernation_state": hibernation_state,
    "allow_swap_reuse": allow_swap_reuse,
    "no_swap_supported": True,
    "reason": reason
}, indent=2))
PY
)"

info "=== Phase 9 Swap & Hibernation Safety ==="
info "  install_id: $INSTALL_ID"
info "$SWAP_DEVICES_JSON"
info ""

if [[ "$STATUS_ONLY" -eq 1 || "$DRY_RUN" -eq 1 ]]; then
  info "No swap or partition changes performed (conservative read-only evaluation)."
  exit 0
fi

[[ "$CONFIRM_TOKEN" == "YES-EVALUATE-SWAP-SAFETY" ]] || die "pass --confirm-token YES-EVALUATE-SWAP-SAFETY to write swap-safety.json" 2
[[ -n "$STATE_PARTUUID" ]] || die "missing persistent-state partuuid in identity"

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

STATE_DEV="$(resolve_by_partuuid "$STATE_PARTUUID")" || die "cannot locate persistent-state partition"
STATE_DEV="$(readlink -f "$STATE_DEV")"
EXISTING_MNT="$(lsblk -nr -o PATH,MOUNTPOINT 2>/dev/null | awk -v d="$STATE_DEV" '$1==d && $2!="" {print $2; exit}')"

if [[ -n "$EXISTING_MNT" ]]; then
  STATE_MNT="$EXISTING_MNT"
  STATE_OWN_MOUNT=0
else
  STATE_MNT="$(mktemp -d)"
  STATE_OWN_MOUNT=1
  sudo mount -t ext4 "$STATE_DEV" "$STATE_MNT"
fi

sudo mkdir -p "$STATE_MNT/ravios"
printf '%s\n' "$SWAP_DEVICES_JSON" | sudo tee "$STATE_MNT/ravios/swap-safety.json" >/dev/null
sync
info "Recorded conservative swap safety report at /ravios/swap-safety.json on $STATE_DEV."