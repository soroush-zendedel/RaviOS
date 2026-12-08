#!/bin/sh

set -eu

BOARD_DIR="$(dirname "$0")"
PROJECT_ROOT="$(CDPATH= cd -- "$BOARD_DIR/../../../.." && pwd)"
DOCKER_DATA_MODE="${RAVIOS_DOCKER_DATA:-Create}"

EFI_SIZE_MIB=256
GPT_START_RESERVE_MIB=1
GPT_END_RESERVE_MIB=1
MIB=1048576

echo "===== Checking UEFI build artifacts ====="

test -f "$BINARIES_DIR/bzImage"
test -f "$BINARIES_DIR/rootfs.ext2"
test -f "$BINARIES_DIR/efi-part/EFI/BOOT/bootx64.efi"

ROOTFS_SIZE_BYTES="$(wc -c < "$BINARIES_DIR/rootfs.ext2")"
ROOTFS_SIZE_MIB=$(((ROOTFS_SIZE_BYTES + MIB - 1) / MIB))

echo "===== Selecting disk layout ====="

case "$DOCKER_DATA_MODE" in
    Create)
        DISK_SIZE="${RAVIOS_DISK_SIZE:-16G}"

        case "$DISK_SIZE" in
            *G)
                DISK_SIZE_GB="${DISK_SIZE%G}"
                ;;
            *)
                echo "Error: Invalid disk size: $DISK_SIZE" >&2
                exit 1
                ;;
        esac

        case "$DISK_SIZE_GB" in
            ''|*[!0-9]*)
                echo "Error: Invalid disk size: $DISK_SIZE" >&2
                exit 1
                ;;
        esac

        if [ "$DISK_SIZE_GB" -lt 3 ]; then
            echo "Error: Disk size must be at least 3G." >&2
            exit 1
        fi

        DISK_SIZE_MIB=$((DISK_SIZE_GB * 1024))

        DOCKER_DATA_SIZE_MIB=$((DISK_SIZE_MIB - GPT_START_RESERVE_MIB - EFI_SIZE_MIB - ROOTFS_SIZE_MIB - GPT_END_RESERVE_MIB))

        if [ "$DOCKER_DATA_SIZE_MIB" -le 0 ]; then
            echo "Error: Not enough disk space for Docker Data." >&2
            exit 1
        fi

        DOCKER_DATA_SIZE="${DOCKER_DATA_SIZE_MIB}M"
        GENIMAGE_CONFIG="$BOARD_DIR/genimage-uefi.cfg"

        echo "Docker Data:     $DOCKER_DATA_SIZE"
        echo "Disk Size:       $DISK_SIZE"
        ;;

    None)
        # Preferred for bare-metal: no 16G docker-data inside disk.img.
        # Real Docker Data is a GPT partition created by create-ravios-partitions
        # (PARTLABEL RAVIOS-*-DOCKER). disk.img is only a small EFI+rootfs smoke image.
        GENIMAGE_CONFIG="$BOARD_DIR/genimage-uefi-no-docker-data.cfg"

        echo "Docker Data:     Not embedded in disk.img (installer / PARTLABEL path)"
        echo "Disk Size:       Automatic (EFI + rootfs only)"
        ;;

    *)
        echo "Error: Invalid Docker Data mode: $DOCKER_DATA_MODE" >&2
        exit 1
        ;;
esac

echo "EFI:             ${EFI_SIZE_MIB}M"
echo "RootFS:          ${ROOTFS_SIZE_MIB}M"

if [ "$DOCKER_DATA_MODE" = "Create" ]; then
    echo "GPT start space: ${GPT_START_RESERVE_MIB}M"
    echo "GPT end space:   ${GPT_END_RESERVE_MIB}M"
fi

echo "===== Extracting RootFS UUID ====="

ROOT_PARTUUID="$(
    dumpe2fs "$BINARIES_DIR/rootfs.ext2" 2>/dev/null |
    sed -n 's/^Filesystem UUID: *//p'
)"

if [ -z "$ROOT_PARTUUID" ]; then
    echo "Error: Could not determine RootFS UUID." >&2
    exit 1
fi

echo "RootFS PARTUUID: $ROOT_PARTUUID"

echo "===== Preparing GRUB configuration ====="

sed "s/ROOT_PARTUUID/$ROOT_PARTUUID/g" \
    "$BOARD_DIR/grub-uefi.cfg" \
    > "$BINARIES_DIR/efi-part/EFI/BOOT/grub.cfg"

# Ship GRUB loadable modules next to bootx64.efi so insmod chain/search_* works
# even if a given module was not embedded into the EFI image.
echo "===== Installing GRUB EFI modules for chainload (other OS) ====="
GRUB_MOD_SRC="${TARGET_DIR}/usr/lib/grub/x86_64-efi"
GRUB_MOD_DST="${BINARIES_DIR}/efi-part/EFI/BOOT/x86_64-efi"
if [ -d "$GRUB_MOD_SRC" ]; then
    mkdir -p "$GRUB_MOD_DST"
    for m in \
        chain search search_fs_uuid search_label search_fs_file \
        part_gpt part_msdos fat normal configfile \
        efi_gop efi_uga linux boot reboot echo test true \
        gzio xzio lzopio ext2
    do
        if [ -f "${GRUB_MOD_SRC}/${m}.mod" ]; then
            cp -f "${GRUB_MOD_SRC}/${m}.mod" "${GRUB_MOD_DST}/"
        fi
    done
    if [ -f "${GRUB_MOD_SRC}/../fonts/unicode.pf2" ]; then
        mkdir -p "${BINARIES_DIR}/efi-part/EFI/BOOT/fonts"
        cp -f "${GRUB_MOD_SRC}/../fonts/unicode.pf2" "${BINARIES_DIR}/efi-part/EFI/BOOT/fonts/" || true
    fi
    echo "GRUB modules installed under EFI/BOOT/x86_64-efi/:"
    ls -1 "$GRUB_MOD_DST" | sed 's/^/  /' || true
else
    echo "WARNING: ${GRUB_MOD_SRC} not found — other-OS chainload may fail until GRUB tools/modules are built." >&2
fi

# ----------------------------------------------------------------------
# Prepare Docker Data seed tree on the normal filesystem (no loop mount).
# mke2fs -d will copy this tree into docker-data.ext4 during genimage.
# Layout on the partition root (Bundle SSOT):
#   /ravios-apps/<app>/app.json
#   /ravios-apps/<app>/image/*.tar
# Legacy root-level image.tar is migrated into image/ during seed.
# ----------------------------------------------------------------------
prepare_docker_data_seed() {
    # IMPORTANT: only the seed path is written to stdout (captured by caller).
    # All status messages go to stderr.
    SEED_ROOT="$BINARIES_DIR/docker-data-root"
    rm -rf "$SEED_ROOT"
    mkdir -p "$SEED_ROOT"

    # Always prepare app seed for bare-metal installer packaging.
    # disk.img embedding (Create mode) is optional and separate.
    APPS_SRC="$PROJECT_ROOT/artifacts/ravios-apps"
    SEED_APPS="$SEED_ROOT/ravios-apps"
    mkdir -p "$SEED_APPS"

    echo "===== Preparing Docker Data seed tree (no loop-mount) =====" >&2
    echo "Source: $APPS_SRC" >&2
    echo "Seed:   $SEED_APPS" >&2

    if [ ! -d "$APPS_SRC" ]; then
        echo "WARNING: $APPS_SRC not found; Docker Data will be empty of apps." >&2
        printf '%s\n' "$SEED_ROOT"
        return 0
    fi

    for app_dir in "$APPS_SRC"/*; do
        [ -d "$app_dir" ] || continue
        base="$(basename "$app_dir")"
        [ -f "$app_dir/app.json" ] || {
            echo "  skip $base (no app.json)" >&2
            continue
        }

        dest="$SEED_APPS/$base"
        mkdir -p "$dest"
        cp -a "$app_dir/." "$dest/"
        mkdir -p "$dest/image"

        # Migrate legacy root-level image.tar into image/
        if [ -s "$dest/image.tar" ] && [ ! -s "$dest/image/image.tar" ]; then
            echo "  migrating legacy image.tar -> image/image.tar for $base" >&2
            mv -f "$dest/image.tar" "$dest/image/image.tar"
        fi

        # Normalize any loose *.tar sitting in the Bundle root into image/
        for alt in "$dest"/*.tar; do
            [ -f "$alt" ] || continue
            case "$(basename "$alt")" in
                image.tar) continue ;;
            esac
            echo "  normalizing $(basename "$alt") -> image/ for $base" >&2
            mv -f "$alt" "$dest/image/$(basename "$alt")"
        done

        # Drop prepare stamp from the seeded image (build-host only)
        rm -f "$dest/.prepare-stamp"

        found=0
        for f in "$dest/image"/*.tar "$dest/image"/*.tar.gz "$dest/image"/*.tgz; do
            [ -f "$f" ] && [ -s "$f" ] || continue
            found=1
            break
        done
        if [ "$found" -eq 1 ]; then
            echo "  prepared $base (image archive under image/)" >&2
        else
            echo "  prepared $base metadata only (WARNING: no image archive under image/)" >&2
        fi
    done

    printf '%s\n' "$SEED_ROOT"
}

echo "===== Preparing Genimage configuration ====="

if [ "$DOCKER_DATA_MODE" = "Create" ]; then
    SEED_ROOT="$(prepare_docker_data_seed)"
    # mke2fs -d needs an absolute path; SEED_ROOT must be a single path line
    SEED_ROOT_ABS="$(CDPATH= cd -- "$SEED_ROOT" && pwd)"

    sed \
        -e "s/ROOT_PARTUUID/$ROOT_PARTUUID/g" \
        -e "s/DISK_SIZE_PLACEHOLDER/$DISK_SIZE/g" \
        -e "s/DOCKER_DATA_SIZE_PLACEHOLDER/$DOCKER_DATA_SIZE/g" \
        -e "s|DOCKER_DATA_SEED_PLACEHOLDER|$SEED_ROOT_ABS|g" \
        "$GENIMAGE_CONFIG" \
        > "$BINARIES_DIR/genimage-uefi.cfg"

    echo "Docker Data seed directory for mke2fs -d: $SEED_ROOT_ABS"
else
    # Bare-metal (None): materialize the seed tree for package-install-payload.
    # It is not embedded in disk.img; the installer copies it to the real partition.
    SEED_ROOT="$(prepare_docker_data_seed)"
    echo "Docker Data seed tree prepared for packaging (not embedded in disk.img): $SEED_ROOT"

    sed \
        -e "s/ROOT_PARTUUID/$ROOT_PARTUUID/g" \
        "$GENIMAGE_CONFIG" \
        > "$BINARIES_DIR/genimage-uefi.cfg"
fi

# Bare-metal path needs: rootfs.ext2, bzImage, efi-part/, optional docker-data-root seed.
# disk.img is only for QEMU/VM smoke tests — skip it unless explicitly requested.
BUILD_DISK_IMG="${RAVIOS_BUILD_DISK_IMG:-}"
if [ -z "$BUILD_DISK_IMG" ]; then
    if [ "$DOCKER_DATA_MODE" = "Create" ]; then
        BUILD_DISK_IMG=1
    else
        BUILD_DISK_IMG=0
    fi
fi

if [ "$BUILD_DISK_IMG" = "1" ]; then
    echo "===== Creating RaviOS UEFI disk image ====="

    support/scripts/genimage.sh         -c "$BINARIES_DIR/genimage-uefi.cfg"

    echo "===== RaviOS UEFI image generation completed ====="

    if command -v fallocate >/dev/null 2>&1; then
        echo "===== Sparse-optimizing disk.img (fallocate -d) ====="
        fallocate -d "$BINARIES_DIR/disk.img" || true
    elif command -v truncate >/dev/null 2>&1; then
        if cp --sparse=always "$BINARIES_DIR/disk.img" "$BINARIES_DIR/disk.img.sparse" 2>/dev/null; then
            mv -f "$BINARIES_DIR/disk.img.sparse" "$BINARIES_DIR/disk.img"
        fi
    fi

    IMAGE_SIZE_BYTES="$(wc -c < "$BINARIES_DIR/disk.img")"
    IMAGE_BLOCKS_APPARENT="$(du -B1 "$BINARIES_DIR/disk.img" 2>/dev/null | awk '{print $1}')"
    echo "Final image logical size:  $IMAGE_SIZE_BYTES bytes"
    if [ -n "$IMAGE_BLOCKS_APPARENT" ]; then
        echo "Final image on-disk size:  $IMAGE_BLOCKS_APPARENT bytes (sparse)"
    fi
else
    echo "===== Skipping disk.img (bare-metal / installer path) ====="
    echo "Artifacts ready for package-install-payload: rootfs, bzImage, efi-part/"
    echo "To build a VM disk.img: RAVIOS_BUILD_DISK_IMG=1 ./build.sh"
    echo "  or: ./build.sh --docker-data Create --disk-size 16G"
    rm -f "$BINARIES_DIR/disk.img"
fi

# Always keep the Docker Data seed tree for package-install-payload / oneclick.
if [ -d "$BINARIES_DIR/docker-data-root" ]; then
    echo "===== Preserving Docker Data seed tree for installer payload ====="
    echo "Seed: $BINARIES_DIR/docker-data-root"
fi
