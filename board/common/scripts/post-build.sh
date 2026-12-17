#!/bin/sh
# Board-independent post-build hook.
# $1 = TARGET_DIR, $2 = board name (BR2_ROOTFS_POST_SCRIPT_ARGS).
set -eu
TARGET_DIR="$1"
BOARD="${2:-unknown}"
KEYDIR="${BR2_EXTERNAL_NODEM_PATH}/keys"

# Stamp the rootfs so scripts/flash.sh can recognise our images on an SD card.
REV="$(git -C "${BR2_EXTERNAL_NODEM_PATH}" describe --always --dirty 2>/dev/null || echo nogit)"
cat > "${TARGET_DIR}/etc/nodem-release" <<EOT
ID=nodem
BOARD=${BOARD}
REVISION=${REV}
BUILD_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
EOT

# Mount points used by the A/B layout and trust anchor for update bundles.
mkdir -p "${TARGET_DIR}/mnt/boot" "${TARGET_DIR}/data" "${TARGET_DIR}/etc/rauc"
[ -f "${KEYDIR}/dev.cert.pem" ] || { echo "missing ${KEYDIR}/dev.cert.pem (run: make keys)" >&2; exit 1; }
cp "${KEYDIR}/dev.cert.pem" "${TARGET_DIR}/etc/rauc/keyring.pem"

# Buildroot's own telnetd script (port 23) comes with the busybox telnetd; the debug console
# (S43debug-console, /etc/default/debug-console) replaces it.
rm -f "${TARGET_DIR}/etc/init.d/S50telnet"

# The screens belong to the client: no login on tty1 (the serial port and the debug console remain).
sed -i '/^tty[0-9]*::/d' "${TARGET_DIR}/etc/inittab"
