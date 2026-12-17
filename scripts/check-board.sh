#!/bin/bash
# Check a board against the contract the tooling relies on (see docs/PORTING.md).
#
#   scripts/check-board.sh <board>             static checks of the merged defconfig and board/<board>/ (no build needed)
#   scripts/check-board.sh <board> --images    ... and of the built images in output/<board>/images/
#
# Every line is PASS, WARN or FAIL (with what to change). Exit status 1 if there is a FAIL.
set -u
BOARD="${1:-}"; MODE="${2:-}"
[ -n "$BOARD" ] || { echo "usage: $0 <board> [--images]" >&2; exit 2; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BOARDCFG="$ROOT/board/$BOARD/defconfig"
DEFCONFIG="$(mktemp)"   # the merged defconfig, what the checks below read
BC="$(mktemp)"          # the generated boot script
trap 'rm -f "$DEFCONFIG" "$BC"' EXIT
BDIR="$ROOT/board/$BOARD"
IMAGES="$ROOT/output/$BOARD/images"
FAILS=0 WARNS=0

pass() { printf 'PASS  %s\n' "$*"; }
warn() { printf 'WARN  %s\n' "$*"; WARNS=$((WARNS+1)); }
fail() { printf 'FAIL  %s\n' "$*"; FAILS=$((FAILS+1)); }
ok()   { # ok <description> <command...>: PASS if the command succeeds
	local d="$1"; shift
	if "$@" >/dev/null 2>&1; then pass "$d"; else fail "$d"; fi
}
# a path from the defconfig ($(BR2_EXTERNAL_NODEM_PATH) = this repository)
resolve() { echo "${1//\$(BR2_EXTERNAL_NODEM_PATH)/$ROOT}"; }
# the value of a string option of the defconfig (unquoted)
opt() { sed -n "s/^$1=\"\\(.*\\)\"\$/\\1/p" "$DEFCONFIG" | tail -1; }
has() { grep -q "^$1\$" "$DEFCONFIG"; }

echo "== $BOARD: defconfig =="
if [ ! -f "$BOARDCFG" ]; then fail "board/$BOARD/defconfig exists"; echo; echo "FAIL: $FAILS"; exit 1; fi
pass "board/$BOARD/defconfig exists"
FAM=$(sed -n 's/^# family: *//p' "$BOARDCFG" | head -1)
LAYERS="$ROOT/defconfig/common.config"
if [ -n "$FAM" ]; then
	if [ -f "$ROOT/defconfig/$FAM.config" ]; then LAYERS="$LAYERS $ROOT/defconfig/$FAM.config"; else fail "family \"$FAM\": defconfig/$FAM.config does not exist"; fi
fi
# shellcheck disable=SC2086
if "$ROOT/scripts/merge-defconfig.py" "$BOARD" $LAYERS "$BOARDCFG" > "$DEFCONFIG"; then pass "layers merge: common${FAM:+, $FAM}, board/$BOARD/defconfig"; else fail "the layers do not merge"; exit 1; fi

[ "$(opt BR2_ROOTFS_POST_SCRIPT_ARGS)" = "$BOARD" ] \
	&& pass "BR2_ROOTFS_POST_SCRIPT_ARGS is \"$BOARD\" (stamps /etc/nodem-release, names the bundle)" \
	|| fail "BR2_ROOTFS_POST_SCRIPT_ARGS must be exactly \"$BOARD\""
case "$(opt BR2_ROOTFS_OVERLAY)" in *board/common/overlay*) pass "overlay list has board/common/overlay";; *) fail "BR2_ROOTFS_OVERLAY must list \$(BR2_EXTERNAL_NODEM_PATH)/board/common/overlay";; esac
case "$(opt BR2_ROOTFS_OVERLAY)" in *board/$BOARD/overlay*) pass "overlay list has board/$BOARD/overlay";; *) fail "BR2_ROOTFS_OVERLAY must list \$(BR2_EXTERNAL_NODEM_PATH)/board/$BOARD/overlay";; esac
case "$(opt BR2_ROOTFS_POST_BUILD_SCRIPT)" in *board/common/scripts/post-build.sh*) pass "common post-build.sh is run";; *) fail "BR2_ROOTFS_POST_BUILD_SCRIPT must include \$(BR2_EXTERNAL_NODEM_PATH)/board/common/scripts/post-build.sh";; esac
PI="$(opt BR2_ROOTFS_POST_IMAGE_SCRIPT)"
case "$PI" in *board/$BOARD/post-image.sh*) pass "board post-image.sh is run (makes sdcard.img)";; *) fail "BR2_ROOTFS_POST_IMAGE_SCRIPT must include board/$BOARD/post-image.sh";; esac
case "$PI" in *board/common/scripts/post-image-bundle.sh*) pass "common post-image-bundle.sh is run (makes the RAUC bundle)";; *) fail "BR2_ROOTFS_POST_IMAGE_SCRIPT must include board/common/scripts/post-image-bundle.sh (after the board script)";; esac
case "$(opt BR2_GLOBAL_PATCH_DIR)" in *BR2_EXTERNAL_NODEM_PATH*/patches*) pass "global patch dir includes this repository's patches/";; *) warn "BR2_GLOBAL_PATCH_DIR does not include \$(BR2_EXTERNAL_NODEM_PATH)/patches (the U-Boot patches would not apply)";; esac

for o in BR2_PACKAGE_RAUC BR2_PACKAGE_HOST_RAUC BR2_PACKAGE_LIBUBOOTENV BR2_PACKAGE_HOST_GENIMAGE BR2_TARGET_ROOTFS_EXT2_4 BR2_TARGET_UBOOT BR2_PACKAGE_HOST_UBOOT_TOOLS BR2_PACKAGE_HOST_UBOOT_TOOLS_BOOT_SCRIPT BR2_PACKAGE_NODEM_CLIENT BR2_PACKAGE_SDL2_KMSDRM BR2_LINUX_KERNEL; do
	has "$o=y" && pass "$o=y" || fail "$o=y is needed"
done
has "BR2_PACKAGE_HOST_DOSFSTOOLS=y" && has "BR2_PACKAGE_HOST_MTOOLS=y" && pass "host dosfstools and mtools (FAT boot partition)" || fail "BR2_PACKAGE_HOST_DOSFSTOOLS=y and BR2_PACKAGE_HOST_MTOOLS=y are needed (genimage vfat)"

case "$(opt BR2_PACKAGE_HOST_UBOOT_TOOLS_BOOT_SCRIPT_SOURCE)" in '$(BASE_DIR)/boot.cmd') pass "boot script source is the generated \$(BASE_DIR)/boot.cmd";; *) fail "BR2_PACKAGE_HOST_UBOOT_TOOLS_BOOT_SCRIPT_SOURCE must be \"\$(BASE_DIR)/boot.cmd\" (generated from board/common/boot.cmd.in and board/$BOARD/boot.vars)";; esac
for k in BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES BR2_TARGET_UBOOT_CONFIG_FRAGMENT_FILES; do
	v="$(opt $k)"
	[ -n "$v" ] || { warn "$k is empty"; continue; }
	for f in $v; do f="$(resolve "$f")"; [ -f "$f" ] && pass "$k: $(basename "$f") exists" || fail "$k: $f does not exist"; done
done

echo; echo "== $BOARD: board/$BOARD =="
for f in boot.vars genimage.cfg post-image.sh overlay/etc/fstab overlay/etc/rauc/system.conf; do
	[ -f "$BDIR/$f" ] && pass "board/$BOARD/$f exists" || fail "board/$BOARD/$f is missing"
done
[ -x "$BDIR/post-image.sh" ] && pass "post-image.sh is executable" || fail "chmod +x board/$BOARD/post-image.sh"

SC="$BDIR/overlay/etc/rauc/system.conf"
if [ -f "$SC" ]; then
	grep -q "^compatible=nodem-$BOARD\$" "$SC" && pass "system.conf compatible=nodem-$BOARD (must match the bundle)" || fail "system.conf: compatible=nodem-$BOARD"
	grep -q '^bootloader=uboot$' "$SC" && pass "system.conf bootloader=uboot" || fail "system.conf: bootloader=uboot"
	grep -q '^bootname=A$' "$SC" && grep -q '^bootname=B$' "$SC" && pass "system.conf slots are bootname A and B" || fail "system.conf: two rootfs slots with bootname=A and bootname=B"
	SA=$(awk '/^\[slot.rootfs.0\]/{f=1} f&&/^device=/{sub("device=","");print;exit}' "$SC")
	SB=$(awk '/^\[slot.rootfs.1\]/{f=1} f&&/^device=/{sub("device=","");print;exit}' "$SC")
	echo "$SA" | grep -Eq 'p?2$' && echo "$SB" | grep -Eq 'p?3$' && pass "slot A = partition 2 ($SA), slot B = partition 3 ($SB)" || fail "system.conf: slot A must be partition 2 and slot B partition 3 (flash.sh, the boot script)"
fi
FS="$BDIR/overlay/etc/fstab"
if [ -f "$FS" ]; then
	grep -Eq '^/dev/[a-z0-9]+p?1[[:space:]]+/mnt/boot[[:space:]]+vfat' "$FS" && pass "fstab: partition 1 is /mnt/boot (vfat)" || fail "fstab: partition 1 must be mounted on /mnt/boot as vfat"
	grep -Eq '^/dev/[a-z0-9]+p?4[[:space:]]+/data[[:space:]]+ext4' "$FS" && pass "fstab: partition 4 is /data (ext4)" || fail "fstab: partition 4 must be mounted on /data as ext4"
fi
[ -f "$ROOT/board/common/overlay/etc/fw_env.config" ] && ! [ -e "$BDIR/overlay/etc/fw_env.config" ] && pass "fw_env.config comes from board/common (/mnt/boot/uboot.env)" || fail "fw_env.config belongs to board/common/overlay/etc only (board/$BOARD must not have its own)"

GI="$BDIR/genimage.cfg"
if [ -f "$GI" ]; then
	grep -q 'image boot.vfat' "$GI" && pass "genimage: image boot.vfat" || fail "genimage.cfg: an image boot.vfat (scripts/flash.sh --boot reads it)"
	grep -q 'image data.ext4' "$GI" && pass "genimage: image data.ext4" || fail "genimage.cfg: an image data.ext4"
	grep -q 'image sdcard.img' "$GI" && pass "genimage: image sdcard.img" || fail "genimage.cfg: an image sdcard.img"
	grep -q '"boot.scr"' "$GI" && pass "genimage: boot.scr is on the boot partition" || fail "genimage.cfg: boot.vfat must contain boot.scr"
	[ "$(grep -c 'image = "rootfs.ext4"' "$GI")" = 2 ] && pass "genimage: rootfs.ext4 in two slots" || fail "genimage.cfg: rootfs.ext4 must be the image of two partitions (slots A and B)"
	P=$(awk '/image sdcard.img/{f=1} f&&/^\tpartition /{print $2}' "$GI" | tr '\n' ' ')
	case "$P" in "boot rootfs-a rootfs-b data ") pass "genimage: partition order boot, rootfs-a, rootfs-b, data";; *) warn "genimage: sdcard.img partitions are [$P]; the tooling expects 1 boot, 2 rootfs A, 3 rootfs B, 4 data (raw bootloader areas must have in-partition-table = false)";; esac
fi

if [ -f "$BDIR/boot.vars" ]; then
	if "$ROOT/scripts/gen-bootscript.py" "$BOARD" > "$BC"; then
		pass "boot.vars: complete, boot script generates"
		grep -q 'BOOT_ORDER' "$BC" && grep -q 'rauc.slot=' "$BC" && grep -q 'saveenv' "$BC" && pass "boot script: A/B slot logic, saveenv, rauc.slot" || fail "boot script lacks the A/B logic (board/common/boot.cmd.in was changed?)"
		grep -q '^setenv stdout serial' "$BC" && grep -q 'logo.nologo vt.global_cursor_default=0' "$BC" && pass "boot script: screens kept quiet (serial-only U-Boot console, no kernel logo/cursor)" || fail "boot script lacks the silent-screen behaviour (board/common/boot.cmd.in was changed?)"
		BCON=$(sed -n 's/^CONSOLE=\([a-zA-Z0-9]*\).*/\1/p' "$BDIR/boot.vars")
		GPORT=$(opt BR2_TARGET_GENERIC_GETTY_PORT)
		[ -n "$GPORT" ] && [ "$BCON" = "$GPORT" ] && pass "console: CONSOLE in boot.vars = BR2_TARGET_GENERIC_GETTY_PORT ($GPORT)" || fail "console mismatch: CONSOLE=$BCON in boot.vars, BR2_TARGET_GENERIC_GETTY_PORT=\"$GPORT\""
		BDEV=$(sed -n 's/^BOOT_DEV=//p' "$BDIR/boot.vars")
		UFILES="$(for f in $(opt BR2_TARGET_UBOOT_CONFIG_FRAGMENT_FILES); do resolve "$f"; done)"
		# shellcheck disable=SC2086
		grep -hq "^CONFIG_ENV_FAT_DEVICE_AND_PART=\"$BDEV:1\"" $UFILES && pass "BOOT_DEV=$BDEV matches the U-Boot environment device ($BDEV:1)" || fail "BOOT_DEV=$BDEV in boot.vars but CONFIG_ENV_FAT_DEVICE_AND_PART is not \"$BDEV:1\" in the U-Boot fragments"
		if grep -q '^LOGO=1' "$BDIR/boot.vars"; then
			grep -q '"nodem-logo.bmp"' "$BDIR/genimage.cfg" && pass "LOGO=1: nodem-logo.bmp is on the boot partition" || fail "LOGO=1 but genimage.cfg does not put nodem-logo.bmp in boot.vfat"
		fi
	else
		fail "scripts/gen-bootscript.py $BOARD fails (see the message above)"
	fi
fi

KF="$(for f in $(opt BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES); do resolve "$f"; done)"
if [ -n "$KF" ]; then
	for o in BLK_DEV_LOOP BLK_DEV_DM DM_VERITY CRYPTO_SHA256 SQUASHFS EXT4_FS VFAT_FS; do
		# shellcheck disable=SC2086
		grep -hq "^CONFIG_$o=y" $KF && pass "kernel: CONFIG_$o=y" || warn "kernel: CONFIG_$o=y not in the fragments (RAUC bundles / the A/B layout need it; fine if the kernel defconfig already has it)"
	done
fi
UF="$(for f in $(opt BR2_TARGET_UBOOT_CONFIG_FRAGMENT_FILES); do resolve "$f"; done)"
if [ -n "$UF" ]; then
	# shellcheck disable=SC2086
	grep -hq '^CONFIG_ENV_IS_IN_FAT=y' $UF && grep -hq '^CONFIG_ENV_FAT_FILE="uboot.env"' $UF && grep -hq '^CONFIG_ENV_FAT_DEVICE_AND_PART="[0-9]*:1"' $UF \
		&& pass "u-boot: environment is uboot.env on partition 1 of the boot device" \
		|| fail "u-boot fragment: CONFIG_ENV_IS_IN_FAT=y, CONFIG_ENV_FAT_FILE=\"uboot.env\" and CONFIG_ENV_FAT_DEVICE_AND_PART=\"<dev>:1\""
fi

if [ "$MODE" = "--images" ]; then
	echo; echo "== $BOARD: built images ($IMAGES) =="
	for f in sdcard.img rootfs.ext4 boot.vfat "nodem-$BOARD.raucb" boot.scr; do
		[ -f "$IMAGES/$f" ] && pass "images/$f" || fail "images/$f is missing (build with: make $BOARD)"
	done
	if [ -f "$IMAGES/rootfs.ext4" ]; then
		REL=$(debugfs -R "cat /etc/nodem-release" "$IMAGES/rootfs.ext4" 2>/dev/null)
		grep -q "^BOARD=$BOARD\$" <<<"$REL" && pass "rootfs: /etc/nodem-release has BOARD=$BOARD" || fail "rootfs: /etc/nodem-release lacks BOARD=$BOARD"
		debugfs -R "cat /etc/rauc/system.conf" "$IMAGES/rootfs.ext4" 2>/dev/null | grep -q "^compatible=nodem-$BOARD\$" && pass "rootfs: rauc system.conf compatible=nodem-$BOARD" || fail "rootfs: /etc/rauc/system.conf is missing or has another compatible"
		debugfs -R "stat /etc/rauc/keyring.pem" "$IMAGES/rootfs.ext4" >/dev/null 2>&1 && pass "rootfs: RAUC keyring" || fail "rootfs: /etc/rauc/keyring.pem missing (run: make keys, rebuild)"
		debugfs -R "stat /usr/bin/nodem-client" "$IMAGES/rootfs.ext4" >/dev/null 2>&1 && pass "rootfs: /usr/bin/nodem-client" || fail "rootfs: nodem-client is not installed"
		debugfs -R "stat /etc/init.d/S99nodem-markgood" "$IMAGES/rootfs.ext4" >/dev/null 2>&1 && pass "rootfs: mark-good service" || fail "rootfs: S99nodem-markgood missing (the A/B fallback would never see a good boot)"
		debugfs -R "stat /boot/zImage" "$IMAGES/rootfs.ext4" >/dev/null 2>&1 \
			|| debugfs -R "ls /boot" "$IMAGES/rootfs.ext4" 2>/dev/null | grep -Eq 'Image|zImage|uImage' \
			&& pass "rootfs: a kernel image in /boot (the boot script loads it from the slot)" || fail "rootfs: no kernel image in /boot (BR2_LINUX_KERNEL_INSTALL_TARGET=y?) - check KERNEL_PATH in boot.vars"
		SZ=$(stat -L -c %s "$IMAGES/rootfs.ext4")
		echo "INFO  rootfs.ext4 is $((SZ/1048576)) MiB (each slot in genimage.cfg must be at least that big)"
	fi
	if [ -f "$IMAGES/boot.vfat" ] && command -v mdir >/dev/null; then
		LS=$(mdir -b -i "$IMAGES/boot.vfat" :: 2>/dev/null)
		grep -qi 'boot.scr' <<<"$LS" && pass "boot.vfat: boot.scr" || fail "boot.vfat: boot.scr is missing"
		grep -qi 'u-boot\|MLO\|SPL\|idbloader\|bl31' <<<"$LS" && pass "boot.vfat: a bootloader file" || warn "boot.vfat: no obvious bootloader file (fine if the bootloader is in a raw area of sdcard.img)"
	fi
	if [ -f "$IMAGES/boot.scr" ]; then
		strings "$IMAGES/boot.scr" | grep -q 'rauc.slot=' && pass "boot.scr: contains the A/B bootargs" || fail "boot.scr has no rauc.slot= (stale? make $BOARD-host-uboot-tools-dirclean && make $BOARD)"
	fi
	if [ -f "$IMAGES/sdcard.img" ]; then
		if command -v sfdisk >/dev/null; then
			N=$(sfdisk -d "$IMAGES/sdcard.img" 2>/dev/null | grep -c '^[^ ]*sdcard.img[0-9]* :')
			[ "$N" = 4 ] && pass "sdcard.img: 4 partitions" || warn "sdcard.img: $N partitions in the table (expected 4: boot, rootfs A, rootfs B, data)"
		else
			warn "sfdisk not installed: partition table not checked"
		fi
		DEND=$(stat -L -c %s "$IMAGES/sdcard.img"); echo "INFO  sdcard.img is $((DEND/1048576)) MiB (the card must be larger)"
	fi
	if [ -x "$ROOT/output/$BOARD/host/bin/rauc" ] && [ -f "$IMAGES/nodem-$BOARD.raucb" ]; then
		"$ROOT/output/$BOARD/host/bin/rauc" info --no-verify "$IMAGES/nodem-$BOARD.raucb" 2>/dev/null | grep -q "compatible=nodem-$BOARD\|Compatible:.*nodem-$BOARD" && pass "bundle: compatible nodem-$BOARD" || warn "bundle: could not read compatible (rauc info)"
	fi
fi

echo
echo "result: $FAILS FAIL, $WARNS WARN"
[ "$FAILS" = 0 ]
