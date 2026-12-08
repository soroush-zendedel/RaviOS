# RaviOS Terminal UX

Modern terminal experience for Foot + ZSH + Starship.

## What is configured in the overlay

| Path | Purpose |
|------|---------|
| `/etc/xdg/foot/foot.ini` | Catppuccin Mocha, Nerd Font fallback, Ctrl+Shift+C/V, padding, beam cursor |
| `/etc/ravios/starship.toml` | Powerline-style prompt, git, docker, duration, memory |
| `/etc/zshrc` | History, aliases, eza/bat/zoxide/fzf auto-detect, ravi trampoline handler |
| `/etc/ravios/session.d/10-foot.sh` | Launch Foot with system config |
| `/etc/profile.d/20-ravios-greeting.sh` | Optional fastfetch on login |

## Recommended Buildroot packages (optional but recommended)

Add to `ravios_x86_64_defconfig` when available upstream or via external packages:

```
BR2_PACKAGE_WL_CLIPBOARD=y
BR2_PACKAGE_FZF=y
# eza, bat, zoxide, fastfetch – add external packages if not in Buildroot
```

### Fonts

For full icon support install a Nerd Font (e.g. JetBrainsMono Nerd Font) into the rootfs
and keep the `font=` line in `foot.ini`. Without it, Foot falls back to `monospace`.

### Copy / paste

- **Ctrl+Shift+C** → copy  
- **Ctrl+Shift+V** → paste  
- **Middle click** → primary paste  

Requires `wl-clipboard` for best results under Niri/Wayland.

## Quick test after rebuild

```sh
# Appearance
echo $STARSHIP_CONFIG
foot --version

# QoL (if packages present)
ll
z --help
fzf --version

# Ravi trampoline still works after pull
docker pull python:alpine
python-alpine --temp
```

## External packages added for terminal UX

Enable in defconfig:

```
BR2_PACKAGE_RAVIOS_NERD_FONT_JETBRAINS=y
BR2_PACKAGE_FASTFETCH=y
```

Optional (if present in your Buildroot tree):

```
BR2_PACKAGE_BAT=y
BR2_PACKAGE_EZA=y
BR2_PACKAGE_ZOXIDE=y
```

After build, verify:

```
fc-list | grep -i jetbrains
fastfetch --version
```
