################################################################################
#
# ravios-nerd-font-jetbrains
#
################################################################################

RAVIOS_NERD_FONT_JETBRAINS_VERSION = 3.5.1
RAVIOS_NERD_FONT_JETBRAINS_SOURCE = JetBrainsMono.tar.xz
RAVIOS_NERD_FONT_JETBRAINS_SITE = https://github.com/ryanoasis/nerd-fonts/releases/download/v$(RAVIOS_NERD_FONT_JETBRAINS_VERSION)
RAVIOS_NERD_FONT_JETBRAINS_LICENSE = OFL-1.1
# Font-only tarball has no LICENSE file at the top level
RAVIOS_NERD_FONT_JETBRAINS_DEPENDENCIES = fontconfig

# Nerd Fonts JetBrainsMono.tar.xz is a FLAT archive (ttf/otf at root).
# Default Buildroot strip-components=1 would drop every file → empty install.
RAVIOS_NERD_FONT_JETBRAINS_STRIP_COMPONENTS = 0

# Only the styles referenced by foot.ini ("JetBrainsMono Nerd Font").
# Full upstream tarball has ~96 files / ~250MB; we keep 4.
define RAVIOS_NERD_FONT_JETBRAINS_INSTALL_TARGET_CMDS
	$(INSTALL) -d $(TARGET_DIR)/usr/share/fonts/truetype/jetbrains-mono-nerd
	n=0; \
	for f in \
		JetBrainsMonoNerdFont-Regular.ttf \
		JetBrainsMonoNerdFont-Bold.ttf \
		JetBrainsMonoNerdFont-Italic.ttf \
		JetBrainsMonoNerdFont-BoldItalic.ttf \
	; do \
		src=$$(find $(@D) -type f -name "$$f" | head -n1); \
		if [ -n "$$src" ]; then \
			$(INSTALL) -m 0644 "$$src" $(TARGET_DIR)/usr/share/fonts/truetype/jetbrains-mono-nerd/; \
			n=$$((n+1)); \
			echo "ravios-nerd-font-jetbrains: + $$f"; \
		else \
			echo "ravios-nerd-font-jetbrains: missing $$f (skipped)" >&2; \
		fi; \
	done; \
	if [ "$$n" -eq 0 ]; then \
		echo "ravios-nerd-font-jetbrains: no required font files found under $(@D)" >&2; \
		find $(@D) -name '*.ttf' | head -30 >&2; \
		exit 1; \
	fi; \
	echo "ravios-nerd-font-jetbrains: installed $$n font files (filtered for foot)"
endef

$(eval $(generic-package))
