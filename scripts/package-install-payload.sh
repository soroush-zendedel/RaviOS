#!/usr/bin/env bash
# Package Buildroot outputs into a Phase-2 install payload directory.
# Does NOT touch physical disks.
#
# Usage:
#   ./scripts/package-install-payload.sh
#   ./scripts/package-install-payload.sh --output artifacts/install-payload-custom
#
set -Eeuo pipefail

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

CONTAINER="${RAVIOS_CONTAINER:-ravios-dev}"
OUT_BASE="${PROJECT_ROOT}/artifacts"
BUILD_ID="$(date +%Y%m%d-%H%M%S)-$$"
OUT_DIR="${OUT_BASE}/install-payload-${BUILD_ID}"
OS_VERSION_FILE="${PROJECT_ROOT}/buildroot-version.txt"

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo "$*"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output|-o) OUT_DIR="${2:-}"; shift 2 ;;
    -h|--help)
      echo "Usage: $0 [--output DIR]"
      exit 0
      ;;
    *) die "Unknown option: $1" ;;
  esac
done

[[ -f "$OS_VERSION_FILE" ]] || die "Missing buildroot-version.txt"
OS_VER="$(tr -d '[:space:]' < "$OS_VERSION_FILE")"
command -v docker >/dev/null || die "docker not found"
docker ps -q --filter "name=^/${CONTAINER}$" | grep -q . || die "Container $CONTAINER is not running"

# Resolve a *real* rootfs image. Buildroot often does: ln -sf rootfs.ext2 rootfs.ext4
# docker cp of a symlink copies the link (tiny), not the payload — so we must follow it.
resolve_rootfs() {
  local candidates=(
    /workspace/output/images/rootfs.ext2
    /workspace/output/images/rootfs.ext4
  )
  local c real size
  for c in "${candidates[@]}"; do
    if ! docker exec "$CONTAINER" test -e "$c" 2>/dev/null; then
      continue
    fi
    real="$(docker exec "$CONTAINER" readlink -f "$c" 2>/dev/null || echo "$c")"
    if docker exec "$CONTAINER" test -f "$real" 2>/dev/null; then
      size="$(docker exec "$CONTAINER" stat -c %s "$real" 2>/dev/null || echo 0)"
      if [[ "$size" -gt 1048576 ]]; then
        echo "$real"
        return 0
      fi
    fi
  done
  return 1
}

ROOTFS_SRC="$(resolve_rootfs)" || die "No usable rootfs.ext2/ext4 (>1MiB) found. Complete a full build first."
ROOTFS_SIZE="$(docker exec "$CONTAINER" stat -c %s "$ROOTFS_SRC")"
info "Using rootfs source: $ROOTFS_SRC ($ROOTFS_SIZE bytes)"

EFI_DIR_C="/workspace/output/images/efi-part"
KERNEL_SRC_C="/workspace/output/images/bzImage"
DOCKER_SEED_C="/workspace/output/images/docker-data-root"

docker exec "$CONTAINER" test -s "$KERNEL_SRC_C" 2>/dev/null \
  || die "Buildroot kernel is missing or empty: $KERNEL_SRC_C. Complete a kernel build first."

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR/efi" "$OUT_DIR/docker-data-seed"
info "Packaging install payload → $OUT_DIR"

info "Copying rootfs (this may take a minute)..."
docker cp "$CONTAINER:$ROOTFS_SRC" "$OUT_DIR/rootfs.ext4" \
  || die "docker cp rootfs failed"
HOST_ROOTFS_SIZE="$(stat -c %s "$OUT_DIR/rootfs.ext4")"
if [[ "$HOST_ROOTFS_SIZE" -lt 1048576 ]]; then
  die "Copied rootfs is only $HOST_ROOTFS_SIZE bytes — expected a full image. Aborting."
fi
info "rootfs.ext4 on host: $HOST_ROOTFS_SIZE bytes"

if docker exec "$CONTAINER" test -d "$EFI_DIR_C" 2>/dev/null; then
  info "Copying EFI tree from $EFI_DIR_C ..."
  docker cp "$CONTAINER:$EFI_DIR_C/." "$OUT_DIR/efi/"
elif docker exec "$CONTAINER" test -f /workspace/output/images/efi-part.vfat 2>/dev/null; then
  info "WARNING: efi-part/ directory not found; copying efi-part.vfat only."
  docker cp "$CONTAINER:/workspace/output/images/efi-part.vfat" "$OUT_DIR/efi/efi-part.vfat"
else
  die "No EFI payload found (efi-part/ or efi-part.vfat)"
fi

# genimage places bzImage at the root of efi-part.vfat. The efi-part/ source
# directory contains only the EFI/ bootloader tree, so package the kernel
# separately from the same Buildroot images directory.
info "Copying kernel from $KERNEL_SRC_C ..."
docker cp "$CONTAINER:$KERNEL_SRC_C" "$OUT_DIR/efi/bzImage" \
  || die "docker cp kernel failed"
KERNEL_SIZE_HOST="$(stat -c %s "$OUT_DIR/efi/bzImage")"
[[ "$KERNEL_SIZE_HOST" -gt 0 ]] || die "Copied kernel is empty"
info "bzImage on host: $KERNEL_SIZE_HOST bytes"

if docker exec "$CONTAINER" test -d "$DOCKER_SEED_C" 2>/dev/null; then
  info "Copying docker-data seed tree..."
  docker cp "$CONTAINER:$DOCKER_SEED_C/." "$OUT_DIR/docker-data-seed/" || true
fi

# ---------------------------------------------------------------------------
# Always include host-side RaviOS application Bundles in the install payload.
# This is required for bare-metal builds (RAVIOS_DOCKER_DATA=None), where
# post-image does not embed a docker-data filesystem in disk.img.
# ---------------------------------------------------------------------------
seed_apps_from_host_artifacts() {
  local apps_src="${PROJECT_ROOT}/artifacts/ravios-apps"
  local seed_apps="${OUT_DIR}/docker-data-seed/ravios-apps"
  local app_dir base dest alt f found n

  mkdir -p "${OUT_DIR}/docker-data-seed"
  if [[ ! -d "$apps_src" ]]; then
    info "WARNING: $apps_src not found — install payload will have no ravios-apps seed"
    return 0
  fi

  info "Seeding application Bundles from $apps_src → docker-data-seed/ravios-apps/"
  mkdir -p "$seed_apps"
  for app_dir in "$apps_src"/*; do
    [[ -d "$app_dir" ]] || continue
    base="$(basename "$app_dir")"
    [[ -f "$app_dir/app.json" ]] || { info "  skip $base (no app.json)"; continue; }

    dest="$seed_apps/$base"
    # OUT_DIR was recreated above; remove only this staged copy, never source data.
    rm -rf -- "$dest"
    mkdir -p "$dest"
    cp -a "$app_dir"/. "$dest"/
    mkdir -p "$dest/image"

    if [[ -s "$dest/image.tar" && ! -s "$dest/image/image.tar" ]]; then
      info "  migrating legacy image.tar → image/image.tar for $base"
      mv -- "$dest/image.tar" "$dest/image/image.tar"
    fi
    for alt in "$dest"/*.tar; do
      [[ -f "$alt" ]] || continue
      [[ "$(basename "$alt")" == "image.tar" ]] && continue
      info "  normalizing $(basename "$alt") → image/ for $base"
      mv -- "$alt" "$dest/image/$(basename "$alt")"
    done
    rm -f -- "$dest/.prepare-stamp"

    found=0
    for f in "$dest/image"/*.tar "$dest/image"/*.tar.gz "$dest/image"/*.tgz; do
      [[ -f "$f" && -s "$f" ]] || continue
      found=1; break
    done
    if [[ "$found" -eq 1 ]]; then
      info "  prepared $base (image archive under image/)"
    else
      info "  prepared $base metadata only (WARNING: no non-empty image archive under image/)"
    fi
  done
  n="$(find "$seed_apps" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l | tr -d ' ')"
  info "docker-data-seed/ravios-apps: $n app Bundle(s)"
}

seed_apps_from_host_artifacts

info "Writing SHA256SUMS..."
(
  cd "$OUT_DIR"
  find . -type f ! -name SHA256SUMS ! -name manifest.json -print0 \
    | sort -z \
    | xargs -0 sha256sum
) > "$OUT_DIR/SHA256SUMS"

ROOTFS_SHA="$(sha256sum "$OUT_DIR/rootfs.ext4" | awk '{print $1}')"
ROOTFS_SIZE_HOST="$(stat -c %s "$OUT_DIR/rootfs.ext4")"

info "Writing manifest.json..."
cat > "$OUT_DIR/manifest.json" << JSON
{
  "contract_version": 1,
  "product": "RaviOS",
  "os_version": "${OS_VER}-ravi",
  "build_id": "${BUILD_ID}",
  "architecture": "x86_64",
  "min_installer_version": "0.1.0",
  "artifacts": {
    "efi": {
      "path": "efi",
      "type": "directory",
      "sha256": null
    },
    "rootfs": {
      "path": "rootfs.ext4",
      "type": "ext4-image",
      "sha256": "${ROOTFS_SHA}",
      "size_bytes": ${ROOTFS_SIZE_HOST}
    },
    "docker_data_seed": {
      "path": "docker-data-seed",
      "type": "directory",
      "sha256": null,
      "required": false
    }
  },
  "partition_roles": [
    "efi",
    "rootfs-a",
    "rootfs-b",
    "persistent-state",
    "docker-data"
  ],
  "notes": {
    "rootfs_slots": "Installer writes this single rootfs image into slot A and/or B.",
    "uuid_policy": "All UUIDs/PARTUUIDs are generated at install time.",
    "disk_img": "Optional whole-disk disk.img is not part of this contract."
  }
}
JSON

info ""
info "Payload ready: $OUT_DIR"
info "  rootfs.ext4 : $(du -h "$OUT_DIR/rootfs.ext4" | cut -f1)  sha256=${ROOTFS_SHA:0:16}..."
info "  efi/        : $(du -sh "$OUT_DIR/efi" | cut -f1) (including bzImage)"
info "  seed/       : $(du -sh "$OUT_DIR/docker-data-seed" 2>/dev/null | cut -f1 || echo n/a)"
info ""
info "Validate with:"
info "  ./scripts/validate-install-payload.sh $OUT_DIR"
