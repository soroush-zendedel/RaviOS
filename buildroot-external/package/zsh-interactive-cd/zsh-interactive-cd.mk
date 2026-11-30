################################################################################
#
# zsh-interactive-cd
#
################################################################################

ZSH_INTERACTIVE_CD_VERSION = a1c47b444d6bd8ea8127bb11851acf131fe4adeb
ZSH_INTERACTIVE_CD_SITE = $(call github,johannjhang,zsh-interactive-cd,$(ZSH_INTERACTIVE_CD_VERSION))
ZSH_INTERACTIVE_CD_LICENSE = MPL-2.0
ZSH_INTERACTIVE_CD_LICENSE_FILES = LICENSE
ZSH_INTERACTIVE_CD_DEPENDENCIES = zsh fzf

define ZSH_INTERACTIVE_CD_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 \
		$(@D)/zsh-interactive-cd.plugin.zsh \
		$(TARGET_DIR)/usr/share/zsh/plugins/zsh-interactive-cd/zsh-interactive-cd.plugin.zsh
endef

$(eval $(generic-package))