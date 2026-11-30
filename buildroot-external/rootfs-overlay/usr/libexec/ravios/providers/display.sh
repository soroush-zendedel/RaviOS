#!/bin/sh
# RaviOS Display resource provider
# Host must provide standard groups (see S05ravios-groups / post-build).
#
# Wayland sockets are often mode 600/660 and owned by the session user (root
# on the default RaviOS desktop). Containerised apps run as non-root (e.g.
# Chromium UID 1000), so we relax the socket ACL on the host just enough for
# the bind-mounted socket to be usable inside the container. RaviOS is a
# single-user appliance; this is intentional.

provider_display_resolve() {
    if [ -z "${WAYLAND_DISPLAY:-}" ] || [ -z "${XDG_RUNTIME_DIR:-}" ]; then
        echo "ERROR:display: WAYLAND_DISPLAY or XDG_RUNTIME_DIR not set" >&2
        return 1
    fi

    SOCKET_PATH="${XDG_RUNTIME_DIR}/${WAYLAND_DISPLAY}"
    if [ ! -S "$SOCKET_PATH" ]; then
        echo "ERROR:display: Wayland socket not found at $SOCKET_PATH" >&2
        return 1
    fi

    # Allow non-root container users to connect to the session compositor.
    chmod 666 "$SOCKET_PATH" 2>/dev/null || true

    CONTAINER_RUNTIME="/tmp/runtime-ravios"
    echo "VOLUME:${SOCKET_PATH}:${CONTAINER_RUNTIME}/${WAYLAND_DISPLAY}"
    echo "ENV:WAYLAND_DISPLAY=${WAYLAND_DISPLAY}"
    echo "ENV:XDG_RUNTIME_DIR=${CONTAINER_RUNTIME}"
    echo "ENV:XDG_SESSION_TYPE=wayland"

    echo "GROUP:video"

    return 0
}
