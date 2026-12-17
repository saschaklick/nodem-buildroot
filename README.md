# nodem-buildroot

Buildroot `BR2_EXTERNAL` tree (name `NODEM`). Currently targets: **rpi2**.

    make list
    make rpi2                 # fetches Buildroot 2026.05, builds output/rpi2
    make rpi2-menuconfig
    make rpi2-savedefconfig   # writes back to configs/rpi2_defconfig

Build outputs in `output/<board>/images/`:
`sdcard.img` (full card image), `rootfs.ext4` (one slot), `nodem-<board>.raucb` (signed update bundle).

## A/B layout (rpi2)

    1 boot (FAT: firmware, U-Boot, boot.scr, uboot.env) | 2 rootfs A | 3 rootfs B | 4 data

- Firmware starts U-Boot; `boot.scr` picks the slot from `BOOT_ORDER` / `BOOT_x_LEFT`
  (U-Boot env in `uboot.env` on the boot partition) and loads `/boot/zImage` from it.
- The kernel lives inside each rootfs, so kernel and userland update together.
  The DTBs are on the boot partition and are *not* updated by slot updates.
- `S99nodem-markgood` runs `rauc status mark-good`. A slot that never gets marked good
  runs out of attempts and U-Boot falls back to the other slot.
- `/data` (partition 4) persists across updates (RAUC status is stored there).

## Flashing a card

    make rpi2-flash-list                              # candidate cards and their slots
    make rpi2-flash                                   # update the inactive slot of a NODEM card
    make rpi2-flash FLASH_ARGS='--init -d /dev/sdX'   # first flash of a blank card (full image)
    make rpi2-flash FLASH_ARGS='--full'               # rewrite a NODEM card incl. data partition
    make rpi2-flash FLASH_ARGS='--boot'               # update the slot and also refresh the boot partition (config.txt, overlays, U-Boot)

The script only touches cards containing `/etc/nodem-release` in a rootfs slot
(and of the same board), unless `--init` is given. Update mode writes the inactive slot,
verifies it, and puts it first in `BOOT_ORDER`; data and the running slot are untouched.

## Over the network (on the device)

    rauc install http://<host>/nodem-rpi2.raucb && reboot

## Signing keys

`keys/` (git-ignored) holds a **development** key pair, created by `make keys`.
The certificate is baked into the image as the RAUC keyring. Use a real PKI for releases.

## Layout
- `configs/<board>_defconfig` – one per board; the board name is the make target
- `board/common/` – board-independent overlay and scripts (stamp, mark-good, RAUC bundle)
- `board/<board>/` – board-specific: boot script, genimage layout, fstab, RAUC slots, fragments
- `package/` – project packages (`Config.in` + `.mk`)
- `patches/` – global patches
- `scripts/` – host tools (`flash.sh`, `ubootenv.py`, `gen-dev-keys.sh`)

## Adding a board
Copy the closest upstream `buildroot/configs/<x>_defconfig` to `configs/<name>_defconfig`,
add `board/<name>/` (bootloader script, genimage layout, `fstab`, `rauc/system.conf`,
`fw_env.config`), keep partition numbers 1=boot, 2=slot A, 3=slot B, 4=data (the flash
script assumes them), set `BR2_ROOTFS_POST_SCRIPT_ARGS="<name>"`, and `make <name>`.

## nodem-client (HDMI output)

`BR2_PACKAGE_NODEM_CLIENT` builds `saschaklick/nodem-client` and `S90nodem-client` starts it at boot
with `--screen 0` (full screen on HDMI via SDL2 KMSDRM + Mesa vc4). Settings: `/etc/default/nodem-client`;
persistent conf dir `/data/nodem` (seeded from `/etc/nodem-client/config`).

The client has a path dependency on `nodem-rs`, so `scripts/vendor-nodem-client.sh` (run by `make`)
builds a vendored source tarball from the revisions in `package/nodem-client/revs.inc`
(`CLIENT_URL` / `RS_URL` can point at local checkouts).

The revisions are pinned, so a new commit of the client is not built until the pin moves:

    make update-client                                   # NODEM_CLIENT_REV -> the latest commit on GitHub
    CLIENT_URL=$HOME/nodem-client make update-client     # ... of a local checkout (sees unpushed commits)
    make update-client CLIENT_REF=<branch|tag|sha>       # something other than HEAD
    make update-client && CLIENT_URL=$HOME/nodem-client make rpi2

Run `update-client` on its own: `revs.inc` is read when `make` starts, so a build in the same run would use
the old pin. The nodem-rs and virtmach pins are not touched; change those by hand if the client needs newer ones.

## Optional hardware and debugging (all off by default)

`/data/config.example` on the data partition (source: `board/common/data/config.example`) switches on all of
the following. Copy it to `/data/config`, edit it and reboot; an update flash does not touch the data partition.

- **Cloud**: `CLOUD_HOST`, `REG_CODE`, `DEVICE_NAME` are written to `/data/nodem/config` at boot. The image
  itself ships no cloud host or registration code.
- **SPI display** (3.5" ILI9486 + XPT2046 touch, 26-pin): `NODEM_FB_NAME=fb_ili9486` and a `BOOT_CONFIG` with
  the `piscreen` overlay. The firmware reads `config.txt` before Linux starts, so `S12bootconfig` puts the
  `BOOT_CONFIG` lines into it (between `# BEGIN /data/config` and `# END /data/config`) and reboots once when
  that changed the file. The SPI and display drivers are always loaded (`modules-load.d/spi-display.conf`).
  The client writes to the display as a framebuffer (`#fb`), together with the HDMI window.
- **Debug console**: `DEBUG_CONSOLE_PORT=2323` is a root login on that TCP port. No password, no encryption:
  development networks only.
- **Pixel format** of the client's surface: `NODEM_CLIENT_PIXEL_MODE` in `package/nodem-client/nodem-client.mk`
  (default `rgb24`).

The data partition is only written by a full flash (`--init` / `--full`); a card that was flashed before has to
get the file by hand (`cp` it from this repository, or take the `.example` from a new image).
