#!/bin/sh
# RaviOS Chromium entrypoint
# - Fixes ownership of volume mounts for non-root user browser (UID 1000)
# - Prepares XDG_RUNTIME_DIR paths used by display/audio providers
# - Drops privileges, then execs Chromium

set -eu

log() { echo "chromium-entrypoint: $*" >&2; }

prepare_runtime_dir() {
    _d="$1"
    mkdir -p "$_d"
    chown browser:browser "$_d" 2>/dev/null || true
    chmod 700 "$_d" 2>/dev/null || true
}

if [ "$(id -u)" = "0" ]; then
    for d in /data /cache; do
        if [ -d "$d" ]; then
            chown -R browser:browser "$d" 2>/dev/null || true
            mkdir -p "$d/Downloads" 2>/dev/null || true
            chown browser:browser "$d/Downloads" 2>/dev/null || true
        fi
    done

    # Paths used by ENV from display/audio providers and Dockerfile defaults
    prepare_runtime_dir /tmp/runtime-browser
    prepare_runtime_dir /tmp/runtime-ravios

    if command -v setpriv >/dev/null 2>&1; then
        log "dropping privileges to browser (uid=1000) via setpriv"
        exec setpriv --reuid=1000 --regid=1000 --init-groups -- "$@"
    fi
    if command -v runuser >/dev/null 2>&1; then
        log "dropping privileges to browser via runuser"
        exec runuser -u browser -- "$@"
    fi
    log "WARN: setpriv/runuser missing; falling back to su"
    exec su -s /bin/sh browser -c 'exec "$@"' -- "$@"
fi

exec "$@"
