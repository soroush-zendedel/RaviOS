# RaviOS: start graphical session after successful local console login.
# Only on the primary console (tty1), interactive login, root (current product
# limitation), and when a Wayland session is not already active.
#
# This replaces the previous boot-time S90 daemon that raced with getty and
# could lock the keyboard/seat.

# Skip non-interactive shells
case $- in
    *i*) ;;
    *) return 0 2>/dev/null || exit 0 ;;
esac

# Only local primary console
[ "$(tty 2>/dev/null)" = "/dev/tty1" ] || return 0 2>/dev/null || exit 0

# Product currently supports root sessions only
[ "$(id -u 2>/dev/null)" = "0" ] || return 0 2>/dev/null || exit 0

# Do not nest sessions
[ -z "${WAYLAND_DISPLAY:-}" ] || return 0 2>/dev/null || exit 0
[ -z "${NIRI_SOCKET:-}" ] || return 0 2>/dev/null || exit 0

# Allow operator to stay on text console
if [ "${RAVIOS_TEXT_CONSOLE:-0}" = "1" ]; then
    return 0 2>/dev/null || exit 0
fi

if [ -x /usr/bin/ravios-session ]; then
    echo "Starting RaviOS graphical session (Niri)..."
    echo "  (set RAVIOS_TEXT_CONSOLE=1 before login to stay on text console)"
    exec /usr/bin/ravios-session
fi
