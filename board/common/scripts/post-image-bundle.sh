#!/bin/sh
# Board-independent: build a signed RAUC update bundle from rootfs.ext4.
# $1 = images dir, $2 = board name (BR2_ROOTFS_POST_SCRIPT_ARGS).
set -eu
BINARIES_DIR="$1"
BOARD="${2:?board name missing}"
KEYDIR="${BR2_EXTERNAL_NODEM_PATH}/keys"
REV="$(git -C "${BR2_EXTERNAL_NODEM_PATH}" describe --always --dirty 2>/dev/null || echo nogit)"
WORK="${BUILD_DIR}/rauc-bundle"
BUNDLE="${BINARIES_DIR}/nodem-${BOARD}.raucb"

rm -rf "${WORK}" "${BUNDLE}"
mkdir -p "${WORK}"
cp "${BINARIES_DIR}/rootfs.ext4" "${WORK}/rootfs.ext4"
cat > "${WORK}/manifest.raucm" <<EOT
[update]
compatible=nodem-${BOARD}
version=${REV}

[bundle]
format=verity

[image.rootfs]
filename=rootfs.ext4
EOT
"${HOST_DIR}/bin/rauc" bundle \
	--cert "${KEYDIR}/dev.cert.pem" --key "${KEYDIR}/dev.key.pem" \
	"${WORK}" "${BUNDLE}"
echo "bundle: ${BUNDLE}"
