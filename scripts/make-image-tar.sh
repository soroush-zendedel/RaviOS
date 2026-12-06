#!/bin/sh
# Create offline image.tar seeds for RaviOS apps.
# Run on a machine that has Docker and network access.
#
# Usage:
#   ./make-image-tar.sh portainer/portainer-ce:lts   artifacts/ravios-apps/portainer
#   ./make-image-tar.sh portainer/portainer-ce:lts   artifacts/ravios-apps/portainer --mirror docker.iranserver.com
#   ./make-image-tar.sh getarcaneapp/manager:latest artifacts/ravios-apps/arcane --mirror docker.iranserver.com

set -eu

IMAGE=""
DEST_DIR=""
MIRROR=""

while [ $# -gt 0 ]; do
    case "$1" in
        --mirror|--miror)
            shift
            MIRROR="${1:-}"
            [ -n "$MIRROR" ] || { echo "error: --mirror requires a host" >&2; exit 1; }
            shift
            ;;
        -h|--help)
            echo "Usage: $0 <image:tag> <app-seed-dir> [--mirror <host>]"
            echo "Example: $0 portainer/portainer-ce:lts artifacts/ravios-apps/portainer --mirror docker.iranserver.com"
            exit 0
            ;;
        *)
            if [ -z "$IMAGE" ]; then
                IMAGE="$1"
            elif [ -z "$DEST_DIR" ]; then
                DEST_DIR="$1"
            else
                echo "error: unexpected argument: $1" >&2
                exit 1
            fi
            shift
            ;;
    esac
done

if [ -z "$IMAGE" ] || [ -z "$DEST_DIR" ]; then
    echo "Usage: $0 <image:tag> <app-seed-dir> [--mirror <host>]"
    echo "Example: $0 portainer/portainer-ce:lts artifacts/ravios-apps/portainer --mirror docker.iranserver.com"
    exit 1
fi

mirror_ref() {
    img="$1"
    host="$2"
    case "$img" in
        docker.io/*) img="${img#docker.io/}" ;;
    esac
    case "$img" in
        */*) printf '%s/%s\n' "$host" "$img" ;;
        *)   printf '%s/library/%s\n' "$host" "$img" ;;
    esac
}

mkdir -p "$DEST_DIR/image"
OUT="$DEST_DIR/image/image.tar"

PULL_REF="$IMAGE"
if [ -n "$MIRROR" ]; then
    MIRROR="${MIRROR%/}"
    PULL_REF="$(mirror_ref "$IMAGE" "$MIRROR")"
    echo "Using mirror: $MIRROR"
    echo "Pulling $PULL_REF ..."
else
    echo "Pulling $IMAGE ..."
fi

docker pull "$PULL_REF"

if [ "$PULL_REF" != "$IMAGE" ]; then
    echo "Tagging $PULL_REF -> $IMAGE ..."
    docker tag "$PULL_REF" "$IMAGE"
fi

echo "Saving $IMAGE to $OUT ..."
rm -f "$OUT"
docker save -o "$OUT" "$IMAGE"

ls -lh "$OUT"
echo "Done. Place this directory under the Docker Data ravios-apps seed."
