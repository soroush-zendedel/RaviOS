#!/bin/sh
# RaviOS – start Foot with system config (Catppuccin + modern keybindings)

set -eu

if [ -z "${WAYLAND_DISPLAY:-}" ]; then
    echo "ravios-foot: WAYLAND_DISPLAY is not set" >&2
    exit 1
fi

# Prefer system XDG config (rootfs-overlay/etc/xdg/foot/foot.ini)
export XDG_CONFIG_DIRS="${XDG_CONFIG_DIRS:-/etc/xdg}"

# wl-clipboard helpers when available (improves Ctrl+Shift+C/V on Wayland)
if command -v wl-copy >/dev/null 2>&1; then
    export FOOT_CLIPBOARD_TOOL=wayland
fi

exec /usr/bin/foot --login-shell /bin/zsh
