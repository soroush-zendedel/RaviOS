################################################################################
#
# zsh-autosuggestions
#
################################################################################

ZSH_AUTOSUGGESTIONS_VERSION = 0.7.1
ZSH_AUTOSUGGESTIONS_SITE = $(call github,zsh-users,zsh-autosuggestions,v$(ZSH_AUTOSUGGESTIONS_VERSION))
ZSH_AUTOSUGGESTIONS_LICENSE = MIT
ZSH_AUTOSUGGESTIONS_LICENSE_FILES = LICENSE
ZSH_AUTOSUGGESTIONS_DEPENDENCIES = zsh

define ZSH_AUTOSUGGESTIONS_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/zsh-autosuggestions.zsh \
		$(TARGET_DIR)/usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
endef

$(eval $(generic-package))
