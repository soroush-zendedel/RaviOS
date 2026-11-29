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

define RAVIOS_NERD_FONT_JETBRAINS_INSTALL_TARGET_CMDS
	$(INSTALL) -d $(TARGET_DIR)/usr/share/fonts/truetype/jetbrains-mono-nerd
	# Count fonts first so a bad extract fails the build instead of shipping an empty dir
	n=$$(find $(@D) -type f \( -name '*.ttf' -o -name '*.otf' \) | wc -l); \
	if [ "$$n" -eq 0 ]; then \
		echo "ravios-nerd-font-jetbrains: no ttf/otf found under $(@D)" >&2; \
		find $(@D) | head -50 >&2; \
		exit 1; \
	fi; \
	find $(@D) -type f \( -name '*.ttf' -o -name '*.otf' \) -exec \
		$(INSTALL) -m 0644 {} $(TARGET_DIR)/usr/share/fonts/truetype/jetbrains-mono-nerd/ \;
	echo "ravios-nerd-font-jetbrains: installed $$n font files"
endef

$(eval $(generic-package))
