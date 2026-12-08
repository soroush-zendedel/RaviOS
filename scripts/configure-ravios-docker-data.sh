#!/usr/bin/env bash
# RaviOS Phase 7 — Discover, validate, and initialize/inspect the dedicated
# docker-data partition bound to installation identity without falling back to
# RootFS or touching Ubuntu's Docker data.
#
# Safety:
#   - Resolves and verifies docker-data strictly via identity JSON (PARTUUID + PARTLABEL).
#   - Fails closed if docker-data is missing, mismatched, or not a valid ext4 filesystem.
#   - Never falls back to writing Docker data into RootFS or Ubuntu partitions.
#   - Requires --confirm-token YES-CONFIGURE-DOCKER-DATA to initialize layout.
#
# Usage:
#   ./scripts/configure-ravios-docker-data.sh --identity artifacts/install-identity-<uuid>.json --status
#   ./scripts/configure-ravios-docker-data.sh --identity artifacts/install-identity-<uuid>.json --dry-run
#   ./scripts/configure-ravios-docker-data.sh --identity artifacts/install-identity-<uuid>.json \
#       --confirm-token YES-CONFIGURE-DOCKER-DATA
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

IDENTITY=""
DRY_RUN=0
STATUS_ONLY=0
CONFIRM_TOKEN=""

DOCKER_MNT=""
DOCKER_OWN_MOUNT=0

die() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
info() { echo "$*"; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }

cleanup() {
  local rc=$?
  set +e
  if [[ "${DOCKER_OWN_MOUNT:-0}" -eq 1 && -n "${DOCKER_MNT:-}" ]]; then
    if mountpoint -q "$DOCKER_MNT" 2>/dev/null; then
      sudo umount "$DOCKER_MNT" 2>/dev/null || true
    fi
    if [[ -d "$DOCKER_MNT" ]]; then
      rmdir "$DOCKER_MNT" 2>/dev/null || true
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
    -h|--help) usage ;;
    *) die "unknown option: $1" 2 ;;
  esac
done

[[ -n "$IDENTITY" && -f "$IDENTITY" ]] || die "need --identity path to install-identity-*.json" 2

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
dd = parts.get("docker-data") or {}
print(f"INSTALL_ID={q(idn.get('install_id',''))}")
print(f"DOCKER_PARTUUID={q(dd.get('partuuid',''))}")
print(f"DOCKER_PARTLABEL={q(dd.get('partlabel',''))}")
print(f"DOCKER_FSUUID={q(dd.get('fsuuid',''))}")
PY
)"

[[ -n "$INSTALL_ID" ]] || die "identity missing install_id"
[[ -n "$DOCKER_PARTUUID" ]] || die "fail-closed: identity missing docker-data partuuid; refusing fallback to RootFS"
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

find_existing_mount() {
  local dev_real="$1"
  lsblk -nr -o PATH,MOUNTPOINT 2>/dev/null | awk -v d="$dev_real" '$1==d && $2!="" {print $2; exit}'
}

DOCKER_DEV="$(resolve_by_partuuid "$DOCKER_PARTUUID")" || die "fail-closed: cannot locate docker-data partition (PARTUUID=$DOCKER_PARTUUID); refusing fallback to RootFS"
DOCKER_DEV="$(readlink -f "$DOCKER_DEV")"

ACTUAL_PU="$(lsblk -n -o PARTUUID "$DOCKER_DEV" 2>/dev/null | head -n1)"
ACTUAL_PL="$(lsblk -n -o PARTLABEL "$DOCKER_DEV" 2>/dev/null | head -n1)"

[[ "$ACTUAL_PU" == "$DOCKER_PARTUUID" ]] || die "fail-closed: docker-data PARTUUID mismatch on $DOCKER_DEV"
if [[ -n "$DOCKER_PARTLABEL" && -n "$ACTUAL_PL" ]]; then
  [[ "$ACTUAL_PL" == "$DOCKER_PARTLABEL" ]] || die "fail-closed: docker-data PARTLABEL mismatch ('$ACTUAL_PL' != '$DOCKER_PARTLABEL')"
fi
if [[ -n "$ACTUAL_PL" && "$ACTUAL_PL" != "RAVIOS-${ID8}-DOCKER" ]]; then
  die "fail-closed: docker-data PARTLABEL '$ACTUAL_PL' does not match expected 'RAVIOS-${ID8}-DOCKER'"
fi

DOCKER_FSTYPE="$(lsblk -no FSTYPE "$DOCKER_DEV" 2>/dev/null | head -n1 || true)"
[[ "$DOCKER_FSTYPE" == "ext4" ]] || die "fail-closed: docker-data ($DOCKER_DEV) expected ext4, got '${DOCKER_FSTYPE:-unknown}'"

info "=== Phase 7 Docker Data Integration ==="
info "  install_id:  $INSTALL_ID"
info "  docker-data: $DOCKER_DEV ($DOCKER_FSTYPE, PARTUUID=$DOCKER_PARTUUID)"
info "  partlabel:   ${ACTUAL_PL:-none}"
info "  policy:      dedicated partition only; never fallback to RootFS or Ubuntu /var/lib/docker"
info ""

if [[ "$STATUS_ONLY" -eq 1 ]]; then
  lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTUUID,MOUNTPOINT "$DOCKER_DEV" 2>/dev/null || true
  exit 0
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  info "DRY-RUN: would validate $DOCKER_DEV and prepare:"
  info "  - /docker (dedicated Docker Engine data root on $DOCKER_DEV)"
  info "  - /ravios/docker-meta.json (install_id=$INSTALL_ID, docker_root=/docker)"
  info "  - /ravios-apps/<app>/app.json (seeded from artifacts/ravios-apps when available)"
  info "  - /ravios-apps/<app>/app.json (seeded from artifacts/ravios-apps when available)"
  info "Nothing written."
  exit 0
fi

if [[ "$CONFIRM_TOKEN" != "YES-CONFIGURE-DOCKER-DATA" ]]; then
  die "refusing to modify docker-data. Use --status, --dry-run, or --confirm-token YES-CONFIGURE-DOCKER-DATA." 2
fi

EXISTING_MNT="$(find_existing_mount "$DOCKER_DEV")"
if [[ -n "$EXISTING_MNT" ]]; then
  DOCKER_MNT="$EXISTING_MNT"
  DOCKER_OWN_MOUNT=0
else
  DOCKER_MNT="$(mktemp -d)"
  DOCKER_OWN_MOUNT=1
  sudo mount -t ext4 "$DOCKER_DEV" "$DOCKER_MNT"
fi

sudo mkdir -p "$DOCKER_MNT/docker" "$DOCKER_MNT/ravios"
cat <<EOF | sudo tee "$DOCKER_MNT/ravios/docker-meta.json" >/dev/null
{
  "install_id": "$INSTALL_ID",
  "docker_data_partuuid": "$DOCKER_PARTUUID",
  "docker_root": "/docker",
  "reinstall_policy": "recreate_ravios_owned_unless_explicitly_confirmed"
}
EOF

# Seed application Bundles without deleting unrelated/existing docker-data content.
# Existing files with the same relative path are updated from the project Bundle;
# files not present in the source are retained.
seed_ravios_apps_onto_docker_data() {
  local apps_src="${PROJECT_ROOT}/artifacts/ravios-apps"
  local seed_apps="$DOCKER_MNT/ravios-apps"
  local app_dir base dest alt f found n

  if [[ ! -d "$apps_src" ]]; then
    info "WARNING: $apps_src not found — docker-data has no ravios-apps seed"
    return 0
  fi
  info "Seeding application Bundles onto docker-data from $apps_src ..."
  sudo mkdir -p "$seed_apps"
  for app_dir in "$apps_src"/*; do
    [[ -d "$app_dir" ]] || continue
    base="$(basename "$app_dir")"
    [[ -f "$app_dir/app.json" ]] || { info "  skip $base (no app.json)"; continue; }
    dest="$seed_apps/$base"
    sudo mkdir -p "$dest"
    sudo cp -a "$app_dir"/. "$dest"/
    sudo mkdir -p "$dest/image"

    if [[ -s "$dest/image.tar" && ! -s "$dest/image/image.tar" ]]; then
      info "  migrating legacy image.tar → image/image.tar for $base"
      sudo mv -- "$dest/image.tar" "$dest/image/image.tar"
    fi
    for alt in "$dest"/*.tar; do
      [[ -f "$alt" ]] || continue
      [[ "$(basename "$alt")" == "image.tar" ]] && continue
      info "  normalizing $(basename "$alt") → image/ for $base"
      sudo mv -- "$alt" "$dest/image/$(basename "$alt")"
    done
    sudo rm -f -- "$dest/.prepare-stamp"
    found=0
    for f in "$dest/image"/*.tar "$dest/image"/*.tar.gz "$dest/image"/*.tgz; do
      [[ -f "$f" && -s "$f" ]] || continue
      found=1; break
    done
    if [[ "$found" -eq 1 ]]; then
      info "  seeded $base (image archive under image/)"
    else
      info "  seeded $base metadata only (WARNING: no non-empty image archive under image/)"
    fi
  done
  sudo find "$seed_apps" -type d -exec chmod u+rwx,go+rx {} \; 2>/dev/null || true
  sudo find "$seed_apps" -type f -exec chmod u+rw,go+r {} \; 2>/dev/null || true
  n="$(find "$seed_apps" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l | tr -d ' ')"
  info "docker-data/ravios-apps: $n app Bundle(s)"
}

seed_ravios_apps_onto_docker_data


sync
info "Docker data layout initialized on $DOCKER_DEV:"
ls -la "$DOCKER_MNT"
info ""
info "Phase 7 docker-data layout verified without touching RootFS or Ubuntu."