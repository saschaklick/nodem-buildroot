# Wrapper: fetches a pinned Buildroot and drives it with this tree as BR2_EXTERNAL.
#   make list              list boards (configs/*_defconfig)
#   make rpi2              build board "rpi2" into output/rpi2
#   make rpi2-menuconfig   any buildroot target: <board>-<target>
#   make rpi2-savedefconfig
#   make rpi2-flash        build, then update the inactive A/B slot of a NODEM card
#   make rpi2-flash FLASH_ARGS='--init -d /dev/sdX'   first (full) flash of a blank card
#   make rpi2-flash FLASH_ARGS='--full'              rewrite a NODEM card completely
#   make rpi2-flash FLASH_ARGS='--boot'              update, and also refresh the boot partition (config.txt etc.)
#   make update-client     pin nodem-client to the latest commit (revs.inc); CLIENT_URL=$$HOME/nodem-client for a local
#                          checkout, CLIENT_REF=<branch|tag|sha>. A separate run: make update-client && make rpi2
#   make keys              create dev signing keys (done automatically)
#   make rpi2-flash-list   show candidate cards and what they contain
include package/nodem-client/revs.inc

BUILDROOT_VERSION ?= 2026.05
BUILDROOT_DIR     ?= $(CURDIR)/buildroot
EXT               := $(CURDIR)
BOARDS            := $(patsubst configs/%_defconfig,%,$(wildcard configs/*_defconfig))

.PHONY: all list keys update-client $(BOARDS)
all: list

list:
	@printf '%s\n' $(BOARDS)

$(BUILDROOT_DIR)/Makefile:
	mkdir -p $(BUILDROOT_DIR)
	wget -qO- https://buildroot.org/downloads/buildroot-$(BUILDROOT_VERSION).tar.gz \
		| tar xz --strip-components=1 -C $(BUILDROOT_DIR)

vendor/nodem-client-$(NODEM_CLIENT_REV).tar.gz: package/nodem-client/revs.inc scripts/vendor-nodem-client.sh
	scripts/vendor-nodem-client.sh $(NODEM_CLIENT_REV) $(NODEM_RS_REV) $(VIRTMACH_REV)

# revs.inc is read when this Makefile starts, so a build in the same run would still use the old pin
update-client:
ifneq ($(words $(MAKECMDGOALS)),1)
	@echo "error: run 'make update-client' on its own, then the build ('make update-client && make rpi2')" >&2; exit 1
endif
	scripts/update-client.sh $(CLIENT_REF)

keys/dev.cert.pem:
	scripts/gen-dev-keys.sh
keys: keys/dev.cert.pem

define BOARD_RULES
output/$(1)/.config: $(BUILDROOT_DIR)/Makefile configs/$(1)_defconfig keys/dev.cert.pem
	$$(MAKE) -C $(BUILDROOT_DIR) O=$(CURDIR)/output/$(1) BR2_EXTERNAL=$(EXT) $(1)_defconfig
$(1): output/$(1)/.config vendor/nodem-client-$(NODEM_CLIENT_REV).tar.gz
	$$(MAKE) -C output/$(1)
$(1)-flash: $(1)
	scripts/flash.sh --board $(1) --image output/$(1)/images/sdcard.img \
		--rootfs output/$(1)/images/rootfs.ext4 $(FLASH_ARGS)
$(1)-flash-list:
	scripts/flash.sh --list
$(1)-%: output/$(1)/.config
	$$(MAKE) -C output/$(1) $$*
endef
$(foreach b,$(BOARDS),$(eval $(call BOARD_RULES,$(b))))
