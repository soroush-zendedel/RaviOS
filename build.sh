#!/usr/bin/env bash
# RaviOS native Ubuntu build driver (Phase 1)
# Equivalent of the container + Buildroot portions of the former build.ps1.
#
# Architecture rules enforced:
# - Ubuntu host + Docker Engine only (no Docker Desktop / WSL / VMware required)
# - Named volumes keep Buildroot source / output / dl / ccache persistent
# - Ordinary build commands never touch physical disks or partition tables
# - Physical installation is a separate, explicit installer workflow
#
# Usage:
#   ./build.sh                     # ensure container, init, defconfig if needed, full build
#   ./build.sh --up                # only ensure container is running + Buildroot initialized
#   ./build.sh --refresh-config    # re-apply ravios_x86_64_defconfig and stop
#   ./build.sh --clean             # remove per-build image products (disk.img etc.), keep caches
#   ./build.sh --clean-rootfs      # also remove rootfs.ext2 / rootfs.ext4
#   ./build.sh --fresh             # HEAVY: clean-rootfs + make clean + defconfig + full rebuild
#                                  # Only when you truly need a wipe of all package build trees
#   ./build.sh --rebuild grub2     # LIGHT: refresh defconfig + rebuild listed packages + incremental make
#   ./build.sh --rebuild grub2,linux
#   ./build.sh --export-image      # copy optional disk.img to ./artifacts/disk.img (VM smoke only)
#   ./build.sh --status            # show volumes, container, and key artifact presence
#   ./build.sh --docker-data Create --disk-size 16G   # optional VM disk.img with embedded docker-data
#   (default) Docker Data mode=None: bare-metal / oneclick path — rootfs+efi artifacts, no disk.img required
#   ./build.sh --help
#
set -Eeuo pipefail

# Avoid Compose Bake warning when buildx is not installed
export COMPOSE_BAKE=false

PROJECT_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$PROJECT_ROOT"

BUILD_CONTAINER="ravios-dev"
COMPOSE_FILE="$PROJECT_ROOT/docker-compose.yml"
DOCKERFILE="$PROJECT_ROOT/docker/development/Dockerfile"
EXTERNAL_DESC="$PROJECT_ROOT/buildroot-external/external.desc"
VERSION_FILE="$PROJECT_ROOT/buildroot-version.txt"
ARTIFACTS_DIR="$PROJECT_ROOT/artifacts"
LOG_DIR="$ARTIFACTS_DIR/logs"
BUILD_ID="$(date "+%Y%m%d-%H%M%S")-$$"
LOG_PATH="$LOG_DIR/build-$BUILD_ID.log"
INVENTORY_GENERATOR="$PROJECT_ROOT/tools/generate-system-inventory.sh"
INITIALIZER="/usr/local/bin/ravios-initialize-buildroot"
EXTERNAL_DESC_IN_CONTAINER="/workspace/buildroot-external/external.desc"
POST_BUILD_HOST="$PROJECT_ROOT/buildroot-external/board/ravios/x86_64/post-build.sh"
POST_IMAGE_HOST="$PROJECT_ROOT/buildroot-external/board/ravios/x86_64/post-image.sh"

REQUIRED_VOLUMES=(
  ravios_buildroot-src
  ravios_buildroot-output
  ravios_buildroot-dl
  ravios_buildroot-ccache
)

# Defaults
DO_UP=0
DO_REFRESH_CONFIG=0
DO_CLEAN=0
DO_CLEAN_ROOTFS=0
DO_FRESH=0
DO_EXPORT=0
DO_STATUS=0
DO_BUILD=1
REBUILD_PKGS=""
DOCKER_DATA="None"
DISK_SIZE="16G"
BUILD_DISK_IMG=0

usage() {
  sed -n '1,30p' "$0" | tail -n +2
  exit 0
}

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo "$*"; }
warn() { echo "WARNING: $*" >&2; }

# ------------------------------------------------------------
# Argument parsing
# ------------------------------------------------------------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --up)              DO_UP=1; DO_BUILD=0; shift ;;
    --refresh-config)  DO_REFRESH_CONFIG=1; DO_BUILD=0; shift ;;
    --clean)           DO_CLEAN=1; DO_BUILD=0; shift ;;
    --clean-rootfs)    DO_CLEAN=1; DO_CLEAN_ROOTFS=1; DO_BUILD=0; shift ;;
    --fresh)           DO_FRESH=1; DO_CLEAN=1; DO_CLEAN_ROOTFS=1; DO_REFRESH_CONFIG=1; DO_BUILD=1; shift ;;
    --rebuild)
      REBUILD_PKGS="${2:-}"
      [[ -n "$REBUILD_PKGS" ]] || die "--rebuild needs a package name (e.g. grub2 or grub2,linux)"
      DO_REFRESH_CONFIG=1
      DO_BUILD=1
      shift 2
      ;;
    --export-image)    DO_EXPORT=1; DO_BUILD=0; shift ;;
    --status)          DO_STATUS=1; DO_BUILD=0; shift ;;
    --docker-data)     DOCKER_DATA="${2:-}"; shift 2 ;;
    --disk-size)       DISK_SIZE="${2:-}"; shift 2 ;;
    --disk-img)        BUILD_DISK_IMG=1; shift ;;
    -h|--help)         usage ;;
    *)                 die "Unknown option: $1 (try --help)" ;;
  esac
done

# ------------------------------------------------------------
# Host-side build logging (Ubuntu)
# ------------------------------------------------------------
mkdir -p "$LOG_DIR"
# Capture all stdout/stderr from this invocation while preserving live terminal output.
exec > >(tee -a "$LOG_PATH") 2>&1

finish_build_log() {
  local rc=$?
  trap - EXIT
  printf '\n[%s] RaviOS build driver finished (exit code: %s)\n' "$(date '+%Y-%m-%d %H:%M:%S %z')" "$rc"
  exit "$rc"
}
trap finish_build_log EXIT

info "Build ID    : $BUILD_ID"
info "Build log   : $LOG_PATH"

# ------------------------------------------------------------
# Preconditions
# ------------------------------------------------------------
command -v docker >/dev/null 2>&1 || die "Docker not found in PATH. Install Docker Engine on Ubuntu."
docker compose version --short >/dev/null 2>&1 || die "Docker Compose v2 is required."

[[ -f "$COMPOSE_FILE" ]]   || die "Missing $COMPOSE_FILE"
[[ -f "$DOCKERFILE" ]]     || die "Missing $DOCKERFILE"
[[ -f "$EXTERNAL_DESC" ]]  || die "Missing $EXTERNAL_DESC (Buildroot external tree incomplete)"
[[ -f "$VERSION_FILE" ]]   || die "Missing $VERSION_FILE"

BUILDROOT_VERSION="$(tr -d '[:space:]' < "$VERSION_FILE")"
[[ "$BUILDROOT_VERSION" =~ ^[0-9]{4}\.[0-9]{2}(\.[0-9]+)?$ ]] \
  || die "Invalid Buildroot version in buildroot-version.txt: '$BUILDROOT_VERSION'"

mkdir -p "$ARTIFACTS_DIR"

COMPOSE_ARGS=(--project-directory "$PROJECT_ROOT" -f "$COMPOSE_FILE")

# ------------------------------------------------------------
# Helper: warn if board scripts are not executable (common after Windows copy)
# ------------------------------------------------------------
check_script_permissions() {
  local f
  for f in "$POST_BUILD_HOST" "$POST_IMAGE_HOST"; do
    if [[ -f "$f" && ! -x "$f" ]]; then
      warn "$f is not executable. Run: chmod +x buildroot-external/board/ravios/x86_64/*.sh"
    fi
  done
}

# ------------------------------------------------------------
# Named volumes (never deleted by this script)
# ------------------------------------------------------------
ensure_volumes() {
  local vol
  for vol in "${REQUIRED_VOLUMES[@]}"; do
    if docker volume ls --quiet --filter "name=^${vol}$" | grep -qx "$vol"; then
      info "Reusing Docker volume: $vol"
    else
      info "Creating missing Docker volume: $vol"
      docker volume create "$vol" >/dev/null
    fi
  done
}

# ------------------------------------------------------------
# Image + container lifecycle
# ------------------------------------------------------------
ensure_image() {
  local images image
  images="$(docker compose "${COMPOSE_ARGS[@]}" config --images 2>/dev/null || true)"
  image="$(echo "$images" | awk 'NF{print; exit}')"
  [[ -n "$image" ]] || die "Could not resolve Compose image for service $BUILD_CONTAINER"

  if docker image ls --quiet --filter "reference=$image" | grep -q .; then
    info "Development image present: $image"
  else
    info "Building the Buildroot development image (layer cache enabled)..."
    docker compose "${COMPOSE_ARGS[@]}" build "$BUILD_CONTAINER" \
      || die "Could not build the development image"
  fi
}

ensure_container() {
  local needs_recreate=0
  local running="false"
  local id=""

  id="$(docker ps -aq --filter "name=^/${BUILD_CONTAINER}$" | head -n1 || true)"

  if [[ -n "$id" ]]; then
    running="$(docker inspect --format '{{.State.Running}}' "$id" 2>/dev/null || echo false)"
    if [[ "$running" != "true" ]]; then
      info "Container exists but is stopped; starting..."
      if docker start "$id" >/dev/null 2>&1; then
        running="true"
      else
        needs_recreate=1
      fi
    fi

    if [[ "$running" == "true" ]]; then
      if ! docker exec "$BUILD_CONTAINER" test -f "$EXTERNAL_DESC_IN_CONTAINER" 2>/dev/null; then
        info "External tree mount missing inside container; will recreate."
        needs_recreate=1
      fi
    fi
  else
    needs_recreate=1
  fi

  if [[ "$needs_recreate" -eq 1 ]]; then
    if [[ -n "$id" ]]; then
      info "Refreshing container $BUILD_CONTAINER (named volumes kept)..."
      docker rm -f "$BUILD_CONTAINER" >/dev/null 2>&1 || true
    else
      info "Creating Buildroot container with existing named volumes..."
    fi
    docker compose "${COMPOSE_ARGS[@]}" up -d --no-build "$BUILD_CONTAINER" \
      || die "Could not create/start $BUILD_CONTAINER"
  else
    info "Buildroot container is current; reusing it."
  fi

  running="$(docker inspect --format '{{.State.Running}}' "$BUILD_CONTAINER" 2>/dev/null || echo false)"
  [[ "$running" == "true" ]] || die "Container $BUILD_CONTAINER is not running"

  docker exec "$BUILD_CONTAINER" test -f "$EXTERNAL_DESC_IN_CONTAINER" \
    || die "External tree not mounted at $EXTERNAL_DESC_IN_CONTAINER"
}

# ------------------------------------------------------------
# Buildroot initialize + config
# ------------------------------------------------------------
initialize_buildroot() {
  docker exec "$BUILD_CONTAINER" test -f "$INITIALIZER" \
    || die "Initializer missing inside container: $INITIALIZER"

  info "Initializing or reusing persistent Buildroot source (version $BUILDROOT_VERSION)..."
  docker exec "$BUILD_CONTAINER" bash "$INITIALIZER" "$BUILDROOT_VERSION" \
    || die "Buildroot source initialization failed"
}

apply_defconfig_if_needed() {
  local force="$1"
  if [[ "$force" -eq 1 ]] || ! docker exec "$BUILD_CONTAINER" test -s /workspace/output/.config 2>/dev/null; then
    if [[ "$force" -eq 1 ]]; then
      info "RefreshConfig: re-applying ravios_x86_64_defconfig..."
    else
      info "No output .config found; applying ravios_x86_64_defconfig..."
    fi
    docker exec "$BUILD_CONTAINER" make -C /workspace/buildroot \
      O=/workspace/output \
      BR2_EXTERNAL=/workspace/buildroot-external \
      ravios_x86_64_defconfig \
      || die "Failed to apply ravios_x86_64_defconfig"
  else
    info "Existing Buildroot .config found; reusing it (pass --refresh-config to reset)."
  fi
}

# ------------------------------------------------------------
# Clean (ephemeral products only — never touches named volume data beyond images/)
# ------------------------------------------------------------
clean_ephemeral() {
  info "Cleaning per-build disposable artifacts (compile caches kept)..."
  local rm_list=(
    /workspace/output/images/disk.img
    /workspace/output/images/docker-data.ext4
    /workspace/output/images/efi-part.vfat
    /workspace/output/images/genimage.cfg
    /workspace/output/images/genimage-uefi.cfg
  )
  if [[ "$DO_CLEAN_ROOTFS" -eq 1 ]]; then
    rm_list+=(
      /workspace/output/images/rootfs.ext2
      /workspace/output/images/rootfs.ext4
      /workspace/output/images/rootfs.tar
    )
  fi

  local cmd="rm -f ${rm_list[*]}; rm -rf /workspace/output/images/docker-data-root /workspace/output/images/docker-data-mnt /workspace/output/build/genimage.tmp; mkdir -p /workspace/output/images; exit 0"
  if docker ps -q --filter "name=^/${BUILD_CONTAINER}$" | grep -q .; then
    docker exec "$BUILD_CONTAINER" sh -c "$cmd" >/dev/null 2>&1 || true
  else
    docker run --rm -v ravios_buildroot-output:/workspace/output alpine \
      sh -c "$cmd" >/dev/null 2>&1 || true
  fi

  rm -f "$ARTIFACTS_DIR"/disk.img \
        "$ARTIFACTS_DIR"/.ravios-*.pending \
        "$ARTIFACTS_DIR"/.RaviOS-Dev-*.pending.* 2>/dev/null || true

  info "Per-build cleanup finished."
}

# ------------------------------------------------------------
# make clean inside Buildroot output (keeps /workspace/dl and ccache volumes)
# Forces package reinstall on next build after .mk / overlay / kernel config edits.
# ------------------------------------------------------------
make_clean_output() {
  info "Running Buildroot 'make clean' (dl + ccache volumes kept)..."
  docker exec "$BUILD_CONTAINER" make -C /workspace/buildroot     O=/workspace/output     BR2_EXTERNAL=/workspace/buildroot-external     clean     || die "Buildroot make clean failed"
  info "Buildroot output cleaned."
}

# Rebuild specific Buildroot packages then continue with incremental make.
# Example: --rebuild grub2   or   --rebuild grub2,linux
rebuild_packages() {
  local list="$1"
  local pkg
  [[ -n "$list" ]] || return 0
  info "Rebuilding selected packages (dirclean + rebuild): $list"
  IFS=',' read -ra pkgs <<< "$list"
  for pkg in "${pkgs[@]}"; do
    pkg="$(echo "$pkg" | tr -d '[:space:]')"
    [[ -n "$pkg" ]] || continue
    info "--- $pkg-dirclean ---"
    docker exec "$BUILD_CONTAINER" make -C /workspace/buildroot \
      O=/workspace/output \
      BR2_EXTERNAL=/workspace/buildroot-external \
      "${pkg}-dirclean" \
      || die "make ${pkg}-dirclean failed"
    info "--- $pkg-rebuild ---"
    docker exec "$BUILD_CONTAINER" make -C /workspace/buildroot \
      O=/workspace/output \
      BR2_EXTERNAL=/workspace/buildroot-external \
      "${pkg}-rebuild" \
      || die "make ${pkg}-rebuild failed"
  done
  info "Selected package rebuilds finished."
}


# ------------------------------------------------------------
# Export disk.img to host artifacts/ (read-only copy) — optional VM smoke path
# ------------------------------------------------------------
export_image() {
  mkdir -p "$ARTIFACTS_DIR"
  info "Copying disk.img from build volume to $ARTIFACTS_DIR/disk.img ..."
  if docker ps -q --filter "name=^/${BUILD_CONTAINER}$" | grep -q .; then
    docker cp "$BUILD_CONTAINER:/workspace/output/images/disk.img" "$ARTIFACTS_DIR/disk.img" \
      || die "docker cp failed — is disk.img present? Run a full build first."
  else
    docker run --rm \
      -v ravios_buildroot-output:/out:ro \
      -v "$ARTIFACTS_DIR":/host \
      alpine cp /out/images/disk.img /host/disk.img \
      || die "Could not copy disk.img from volume"
  fi
  ls -lh "$ARTIFACTS_DIR/disk.img"
  info "Export done. You can inspect with: fdisk -l artifacts/disk.img"
}

# ------------------------------------------------------------
# Status
# ------------------------------------------------------------
show_status() {
  info "=== RaviOS build status ==="
  info "Project root : $PROJECT_ROOT"
  info "Buildroot    : $BUILDROOT_VERSION"
  info ""
  info "Volumes:"
  local vol
  for vol in "${REQUIRED_VOLUMES[@]}"; do
    if docker volume ls --quiet --filter "name=^${vol}$" | grep -qx "$vol"; then
      info "  [present] $vol"
    else
      info "  [missing] $vol"
    fi
  done
  info ""
  if docker ps -q --filter "name=^/${BUILD_CONTAINER}$" | grep -q .; then
    info "Container: $BUILD_CONTAINER is running"
    docker exec "$BUILD_CONTAINER" sh -c '
      echo "  /workspace/dl size:        $(du -sh /workspace/dl 2>/dev/null | cut -f1)"
      echo "  /workspace/output size:    $(du -sh /workspace/output 2>/dev/null | cut -f1)"
      if [ -f /workspace/output/images/disk.img ]; then
        echo "  disk.img logical size:   $(stat -c %s /workspace/output/images/disk.img) bytes"
      else
        echo "  disk.img:                (not present)"
      fi
      if [ -f /workspace/output/.config ]; then
        echo "  .config:                 present"
      else
        echo "  .config:                 missing"
      fi
    ' 2>/dev/null || true
  else
    info "Container: $BUILD_CONTAINER is not running"
  fi
  if [[ -f "$ARTIFACTS_DIR/disk.img" ]]; then
    info "Host artifact: $ARTIFACTS_DIR/disk.img ($(du -h "$ARTIFACTS_DIR/disk.img" | cut -f1))"
  else
    info "Host artifact: (no artifacts/disk.img yet — use --export-image)"
  fi
  check_script_permissions
}

# ------------------------------------------------------------
# Generate system inventory from the final Buildroot output.
# This is best-effort: a report-generation problem must not invalidate
# an otherwise successful Buildroot build, and the previous report is kept.
# ------------------------------------------------------------
generate_system_inventory() {
  info ""
  info "Generating docs/system-inventory.md..."
  if [[ ! -f "$INVENTORY_GENERATOR" ]]; then
    warn "System inventory generator not found: $INVENTORY_GENERATOR"
    return 0
  fi
  local inventory_disk_size="Automatic"
  [[ "$DOCKER_DATA" == "Create" ]] && inventory_disk_size="$DISK_SIZE"

  if "$INVENTORY_GENERATOR" \
      "$BUILD_CONTAINER" \
      "$BUILD_ID" \
      "$DOCKER_DATA" \
      "$inventory_disk_size"; then
    info "System inventory updated: docs/system-inventory.md"
  else
    warn "System inventory generation failed; previous report, if any, was preserved."
  fi
}

# ------------------------------------------------------------
# Full Buildroot build (no physical disk, no VM)
# ------------------------------------------------------------
run_build() {
  check_script_permissions

  info ""
  info "Building RaviOS (Buildroot)..."
  info "  BR2_EXTERNAL = /workspace/buildroot-external"
  info "  O            = /workspace/output"
  info "  RAVIOS_DOCKER_DATA = $DOCKER_DATA"
  [[ "$DOCKER_DATA" == "Create" ]] && info "  RAVIOS_DISK_SIZE   = $DISK_SIZE"
  info ""

  local env_args=(-e "RAVIOS_DOCKER_DATA=$DOCKER_DATA")
  if [[ "$DOCKER_DATA" == "Create" ]]; then
    env_args+=(-e "RAVIOS_DISK_SIZE=$DISK_SIZE")
    BUILD_DISK_IMG=1
  fi
  env_args+=(-e "RAVIOS_BUILD_DISK_IMG=$BUILD_DISK_IMG")

  docker exec "${env_args[@]}" "$BUILD_CONTAINER" \
    make -C /workspace/buildroot \
    O=/workspace/output \
    BR2_EXTERNAL=/workspace/buildroot-external \
    || die "RaviOS Buildroot build failed"

  generate_system_inventory

  if docker exec "$BUILD_CONTAINER" test -s /workspace/output/images/disk.img 2>/dev/null; then
    local size
    size="$(docker exec "$BUILD_CONTAINER" stat -c %s /workspace/output/images/disk.img)"
    info "Build completed. disk.img size = $size bytes (VM/smoke image)"
    info "To copy to host: ./build.sh --export-image"
  else
    info "Build completed without disk.img (normal for bare-metal / oneclick)."
  fi
  if docker exec "$BUILD_CONTAINER" test -d /workspace/output/images/docker-data-root 2>/dev/null; then
    info "Docker Data app seed tree is available for installer packaging."
  fi
}

# ------------------------------------------------------------
# Main
# ------------------------------------------------------------
info "=== RaviOS native build (Ubuntu + Docker Engine) ==="
info "Project root : $PROJECT_ROOT"
info "Buildroot    : $BUILDROOT_VERSION"
info ""

if [[ "$DO_STATUS" -eq 1 ]]; then
  show_status
  exit 0
fi

ensure_volumes

if [[ "$DO_EXPORT" -eq 1 ]]; then
  export_image
  exit 0
fi

ensure_image
ensure_container
initialize_buildroot

# --fresh: clean images + make clean + re-apply defconfig + full build (keep dl/ccache)
if [[ "$DO_FRESH" -eq 1 ]]; then
  info "=== FRESH build (clean-rootfs + make clean + refresh defconfig + build) ==="
  info "Named volumes kept: ravios_buildroot-dl, ravios_buildroot-ccache, buildroot source"
  clean_ephemeral
  make_clean_output
  apply_defconfig_if_needed 1
  run_build
  info ""
  info "Fresh build done. Package with: ./scripts/package-install-payload.sh"
  info "Or: sudo ./scripts/ravios-oneclick.sh --build-only / --update"
  exit 0
fi

if [[ "$DO_CLEAN" -eq 1 ]]; then
  clean_ephemeral
  info "Clean finished. No build was performed."
  exit 0
fi

apply_defconfig_if_needed "$DO_REFRESH_CONFIG"

# --refresh-config alone: stop here. Combined with --rebuild or normal build: continue.
if [[ "$DO_REFRESH_CONFIG" -eq 1 && "$DO_BUILD" -eq 0 ]]; then
  info "RefreshConfig completed. Run without --refresh-config to build, or use --rebuild <pkg>."
  exit 0
fi

if [[ "$DO_UP" -eq 1 ]]; then
  check_script_permissions
  info "Container is up and Buildroot is initialized."
  exit 0
fi

if [[ "$DO_BUILD" -eq 1 ]]; then
  if [[ -n "$REBUILD_PKGS" ]]; then
    # Defconfig already applied above when DO_REFRESH_CONFIG=1
    if [[ "$DO_REFRESH_CONFIG" -ne 1 ]]; then
      apply_defconfig_if_needed 1
    fi
    rebuild_packages "$REBUILD_PKGS"
  fi
  if [[ -f "$PROJECT_ROOT/scripts/make-image-tar.sh" ]]; then
    info "Note: offline app image seeds can be prepared with scripts/make-image-tar.sh when needed."
  fi
  run_build
fi

info ""
info "Done. For bare-metal install/update use: sudo ./scripts/ravios-oneclick.sh"
