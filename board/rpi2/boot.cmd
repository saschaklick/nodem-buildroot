# No text on the screen: an environment saved by an earlier U-Boot still has the video console in it
# (saved below, so from the next boot on it is quiet from the start).
setenv stdin serial
setenv stdout serial
setenv stderr serial

# The nodem logo on the screen, as early as the script runs (a missing file or screen is no reason not to boot).
if load mmc 0:1 ${ramdisk_addr_r} nodem-logo.bmp; then
	bmp display ${ramdisk_addr_r} m m
fi

# A/B slot selection, RAUC U-Boot boot-selection scheme.
# BOOT_ORDER: slots in priority order; BOOT_x_LEFT: remaining boot attempts.
# A slot's counter is reset to 3 by RAUC on install and kept by `rauc status
# mark-good` once the system is up. A slot that never gets marked good runs out
# of attempts and we fall back to the other one.
test -n "${BOOT_ORDER}" || setenv BOOT_ORDER "A B"
test -n "${BOOT_A_LEFT}" || setenv BOOT_A_LEFT 3
test -n "${BOOT_B_LEFT}" || setenv BOOT_B_LEFT 3

setenv rootpart
setenv raucslot
for BOOT_SLOT in "${BOOT_ORDER}"; do
	if test -n "${rootpart}"; then
		echo "Skipping slot ${BOOT_SLOT}"
	elif test "x${BOOT_SLOT}" = "xA"; then
		if test ${BOOT_A_LEFT} -gt 0; then
			setexpr BOOT_A_LEFT ${BOOT_A_LEFT} - 1
			echo "Trying slot A, ${BOOT_A_LEFT} attempts left afterwards"
			setenv rootpart 2
			setenv raucslot A
		fi
	elif test "x${BOOT_SLOT}" = "xB"; then
		if test ${BOOT_B_LEFT} -gt 0; then
			setexpr BOOT_B_LEFT ${BOOT_B_LEFT} - 1
			echo "Trying slot B, ${BOOT_B_LEFT} attempts left afterwards"
			setenv rootpart 3
			setenv raucslot B
		fi
	fi
done

if test -n "${rootpart}"; then
	saveenv
else
	echo "No bootable slot left, resetting attempt counters"
	setenv BOOT_A_LEFT 3
	setenv BOOT_B_LEFT 3
	saveenv
	reset
fi

setenv bootargs "console=ttyAMA0,115200 logo.nologo vt.global_cursor_default=0 root=/dev/mmcblk0p${rootpart} rootfstype=ext4 rootwait rw rauc.slot=${raucslot}"
load mmc 0:${rootpart} ${kernel_addr_r} /boot/zImage
bootz ${kernel_addr_r} - ${fdt_addr}
