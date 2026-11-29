
################################################################################
#
# zsh-syntax-highlighting
#
################################################################################

ZSH_SYNTAX_HIGHLIGHTING_VERSION = 0.8.0
ZSH_SYNTAX_HIGHLIGHTING_SITE = $(call github,zsh-users,zsh-syntax-highlighting,$(ZSH_SYNTAX_HIGHLIGHTING_VERSION))
ZSH_SYNTAX_HIGHLIGHTING_LICENSE = BSD-3-Clause
ZSH_SYNTAX_HIGHLIGHTING_LICENSE_FILES = COPYING.md
ZSH_SYNTAX_HIGHLIGHTING_DEPENDENCIES = zsh

define ZSH_SYNTAX_HIGHLIGHTING_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/zsh-syntax-highlighting.zsh \
		$(TARGET_DIR)/usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
	$(INSTALL) -D -m 0644 $(@D)/zsh-syntax-highlighting.plugin.zsh \
		$(TARGET_DIR)/usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.plugin.zsh
	$(INSTALL) -D -m 0644 $(@D)/.version \
		$(TARGET_DIR)/usr/share/zsh/plugins/zsh-syntax-highlighting/.version
	$(INSTALL) -D -m 0644 $(@D)/.revision-hash \
		$(TARGET_DIR)/usr/share/zsh/plugins/zsh-syntax-highlighting/.revision-hash
	for file in $(@D)/highlighters/*/*-highlighter.zsh; do \
		relative=$${file#"$(@D)/"}; \
		$(INSTALL) -D -m 0644 "$$file" \
			"$(TARGET_DIR)/usr/share/zsh/plugins/zsh-syntax-highlighting/$$relative"; \
	done
endef

$(eval $(generic-package))
