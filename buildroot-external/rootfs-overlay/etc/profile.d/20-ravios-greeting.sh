# RaviOS – quiet greeting for login shells (skip if not interactive)
case "$-" in
    *i*) ;;
    *) return 0 ;;
esac

# Only once per session
[ -n "${RAVIOS_GREETING_DONE:-}" ] && return 0
export RAVIOS_GREETING_DONE=1

if command -v fastfetch >/dev/null 2>&1; then
    fastfetch --logo-type small 2>/dev/null || true
elif command -v neofetch >/dev/null 2>&1; then
    neofetch --stdout 2>/dev/null || true
fi
