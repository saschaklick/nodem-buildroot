#!/bin/bash
# Assemble sdcard.img (boot + rootfs A + rootfs B + data) with genimage.
set -e
BOARD_DIR="$(dirname "$0")"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"
# Empty rootpath: the rootfs is inserted as a prebuilt image, no copy needed.
ROOTPATH_TMP="$(mktemp -d)"
trap 'rm -rf "${ROOTPATH_TMP}"' EXIT
# What goes on the (otherwise empty) data partition
mkdir -p "${ROOTPATH_TMP}/data"
cp -r "${BOARD_DIR}/../common/data/." "${ROOTPATH_TMP}/data/"
rm -rf "${GENIMAGE_TMP}"
# The logo the boot script draws (genimage takes the boot files from BINARIES_DIR)
cp "${BOARD_DIR}/nodem-logo.bmp" "${BINARIES_DIR}/nodem-logo.bmp"
genimage \
	--rootpath "${ROOTPATH_TMP}" \
	--tmppath "${GENIMAGE_TMP}" \
	--inputpath "${BINARIES_DIR}" \
	--outputpath "${BINARIES_DIR}" \
	--config "${BOARD_DIR}/genimage.cfg"
