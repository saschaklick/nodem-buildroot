#!/bin/bash
# Runs before the board's post-image.sh: puts the files that every board's boot partition may use into
# BINARIES_DIR, where genimage takes them from (a board lists the ones it wants in its genimage.cfg).
set -e
COMMON_DIR="$(dirname "$0")/.."
# the logo the boot script draws (boards whose U-Boot has video, LOGO=1 in board/<board>/boot.vars)
cp "${COMMON_DIR}/nodem-logo.bmp" "${BINARIES_DIR}/nodem-logo.bmp"
