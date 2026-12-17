################################################################################
#
# nodem-client
#
################################################################################

include $(BR2_EXTERNAL_NODEM_PATH)/package/nodem-client/revs.inc

NODEM_CLIENT_VERSION = $(NODEM_CLIENT_REV)
NODEM_CLIENT_SOURCE = nodem-client-$(NODEM_CLIENT_VERSION).tar.gz
# Made by scripts/vendor-nodem-client.sh (contains nodem-rs and VENDOR/)
NODEM_CLIENT_SITE = $(BR2_EXTERNAL_NODEM_PATH)/vendor
NODEM_CLIENT_SITE_METHOD = file
NODEM_CLIENT_DEPENDENCIES = sdl2 host-pkgconf

# Defaults seeded into the persistent conf dir by S15nodem-client
define NODEM_CLIENT_INSTALL_CONF
	mkdir -p $(TARGET_DIR)/usr/share/nodem-client
	cp -r $(@D)/conf $(TARGET_DIR)/usr/share/nodem-client/conf
	rm -f $(TARGET_DIR)/usr/share/nodem-client/conf/peripherals.json.example
endef
NODEM_CLIENT_POST_INSTALL_TARGET_HOOKS += NODEM_CLIENT_INSTALL_CONF

# Only the client, not the fleet generator. The rpi feature is the periph interrupt on the Pi's own gpio,
# i2c, uart and pwm (kernel interfaces only, see the client's src/rpi).
NODEM_CLIENT_CARGO_INSTALL_OPTS = --bin nodem-client --features rpi

# Pixel format of the nodem-rs framebuffer (the client's .cargo/config.toml has rgb24 = 8 bits per color, 24 per
# pixel; without it nodem-rs is a 1 bit indexed surface). Cargo uses only ONE source of rustflags, and the
# CARGO_TARGET_<triple>_RUSTFLAGS that Buildroot sets for arm (below) wins over that file, so the cfg has to
# be given here, together with Buildroot's own flag. One of rgb332 rgb444 rgb555 rgb565 rgb666 rgb24.
NODEM_CLIENT_PIXEL_MODE ?= rgb24
NODEM_CLIENT_RUSTFLAGS = --cfg nodem_mode=\"$(NODEM_CLIENT_PIXEL_MODE)\"
ifeq ($(NORMALIZED_ARCH),arm)
NODEM_CLIENT_RUSTFLAGS += -Clink-arg=-Wl,--allow-multiple-definition
# rustc knows nothing of the toolchain's -mcpu: without this it is generic ARMv7 without NEON, and the pixel
# loops (surface, scaling, format conversion) are scalar
NODEM_CLIENT_RUSTFLAGS += -Ctarget-cpu=$(call qstrip,$(BR2_GCC_TARGET_CPU))
endif
# The pixel loops are what the client spends its time in: speed over size, whole program in one unit
NODEM_CLIENT_CARGO_ENV = CARGO_PROFILE_RELEASE_OPT_LEVEL=3 CARGO_PROFILE_RELEASE_LTO=fat CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 \
	CARGO_TARGET_$(call UPPERCASE,$(RUSTC_TARGET_NAME))_RUSTFLAGS="$(NODEM_CLIENT_RUSTFLAGS)"

$(eval $(cargo-package))
