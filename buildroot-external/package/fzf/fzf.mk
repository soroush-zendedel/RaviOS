################################################################################
#
# fzf
#
################################################################################

FZF_VERSION = 0.75.0
FZF_SITE = $(call github,junegunn,fzf,v$(FZF_VERSION))
FZF_LICENSE = MIT
FZF_LICENSE_FILES = LICENSE

FZF_GOMOD = github.com/junegunn/fzf

# Git metadata is unavailable in Buildroot's source archive.
FZF_LDFLAGS = -s -w \
	-X main.version=$(FZF_VERSION) \
	-X main.revision=buildroot

$(eval $(golang-package))