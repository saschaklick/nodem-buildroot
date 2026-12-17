# Porting NODEM to a new board

Goal of this document: take a board that is not in `board/*/defconfig` yet to the point where
`make <board>` produces a **flashable `sdcard.img`** plus a RAUC bundle, and the checker
passes. Booting it on hardware is the next step and is covered by the checklist at the end.

`board/rpi2/` is the reference implementation. Work by copying it and replacing what is
board-specific. Do not change `board/common/` for one board's sake: if something in there
turns out to be wrong for a new board, fix it so that rpi2 still passes
`make rpi2-check-images` and say so in the commit message.

Below, `<board>` is the new board's name: lowercase, `[a-z0-9]+`, e.g. `rpi2`. It is used
verbatim as the defconfig name, the directory name, the RAUC compatible string and the
`BOARD=` stamp in `/etc/nodem-release`.

## 1. What the system does (the contract)

Everything in `board/common/`, `scripts/` and the Makefile relies on these facts. A port
must provide them; the rest is free.

| Contract | Why / who uses it |
|---|---|
| Boot medium is an SD card or eMMC with an MBR table of **4 partitions**: `1` boot (FAT), `2` rootfs slot A (ext4), `3` rootfs slot B (ext4), `4` data (ext4, mounted on `/data`) | `scripts/flash.sh`, RAUC, `fstab` |
| A raw bootloader area outside the partition table is allowed (genimage `in-partition-table = false`) | boards whose SoC loads its first stage from a fixed offset |
| The bootloader is **U-Boot**, its environment is the file `uboot.env` on partition 1 | `fw_env.config` (libubootenv on target), `scripts/ubootenv.py` (host) |
| `boot.scr` on partition 1 picks the slot with the RAUC variables `BOOT_ORDER`, `BOOT_A_LEFT`, `BOOT_B_LEFT`, calls `saveenv`, sets `root=/dev/<disk>p<2\|3>` and `rauc.slot=<A\|B>` and boots the kernel found **inside the selected rootfs** (`/boot/...`) | RAUC `bootloader=uboot`, A/B fallback |
| `/etc/rauc/system.conf` has `compatible=nodem-<board>`, slots `A` = partition 2, `B` = partition 3, status file on `/data` | the bundle is built with the same compatible |
| `BR2_ROOTFS_POST_SCRIPT_ARGS="<board>"` | `board/common/scripts/post-build.sh` writes `/etc/nodem-release` (`BOARD=<board>`), `post-image-bundle.sh` names the bundle `nodem-<board>.raucb` |
| Image outputs in `output/<board>/images/`: `sdcard.img`, `rootfs.ext4`, `boot.vfat`, `boot.scr`, `nodem-<board>.raucb` | `make <board>-flash`, `scripts/flash.sh` (`--boot` copies the files out of `boot.vfat`) |
| Common overlay, post-build and post-image-bundle scripts are all listed in the defconfig | init scripts, mark-good service (`S99nodem-markgood`), keyring, stamps |
| The nodem-client package is enabled and SDL2 has the KMSDRM video driver | the product |

Things that exist on rpi2 only and are **not** part of the contract (replace or drop):
`config.txt` / `rpi-firmware` / device-tree overlays, `S12bootconfig` (edits `config.txt`),
`modules-load.d/spi-display.conf`, the Raspberry Pi kernel fork, the `piscreen` panel,
`patches/uboot/` (rpi-specific), the choice whether the boot script draws the logo (`LOGO=1` in `boot.vars`, needs U-Boot video).

## 1a. Boot behaviour is common

What the outputs show, and when, is part of the product and is the same on every board. It is implemented in
`board/common/` and must not be re-implemented or changed per board:

| When | Serial console | Screens (HDMI, SPI, ...) |
|---|---|---|
| Firmware / first-stage | whatever the SoC prints | the board's own (not controllable) |
| U-Boot | text, always | no text, no U-Boot logo (the boot script resets `stdout` to serial, `board/common/uboot.fragment` removes the U-Boot logo) |
| Boot script runs | A/B slot messages | the nodem logo (`LOGO=1`) |
| Kernel | full log (`console=` from `boot.vars`) | no kernel logo, no blinking cursor (`logo.nologo vt.global_cursor_default=0`), no login on the screens (no getty on `tty*`) |
| Userspace | login on the serial console | `nodem-client` starts early (`S15nodem-client`), owns the screens, takes the text console off the framebuffer it writes to |

A board only supplies values (`boot.vars`) and, where its hardware needs it, the way to reach this state
(for example the U-Boot patch that makes `stdout` serial from reset on the Raspberry Pi; without it the screen is quiet
from the first run of the boot script on). `make <board>-check` fails if the generated boot script loses this behaviour.

## 2. Facts to collect first

Write the answers down in `board/<board>/README.md` (short, one line each). Unknown values
are the main source of a port that builds and does not boot, so look them up rather than
guess: the board vendor's documentation, the Buildroot board directory, the U-Boot board
documentation (`doc/board/`) and the mainline device tree.

1. **SoC, architecture, 32/64 bit, CPU** (`BR2_arm`/`BR2_aarch64`, `BR2_cortex_a7`, ...).
2. **Closest upstream Buildroot defconfig**: `make -C buildroot list-defconfigs | grep -i <soc-or-board>`.
   Read it and its `board/<vendor>/<board>/` directory (`genimage.cfg`, `boot.cmd` or
   `extlinux.conf`, `post-image.sh`, patches, readme). It already answers 2 to 7 for most boards.
3. **Kernel**: upstream (`BR2_LINUX_KERNEL_USE_ARCH_DEFAULT_CONFIG` / `USE_DEFCONFIG`) or vendor tree, version,
   defconfig name, **device-tree file name**, image type (`zImage`, `Image`, `uImage`).
4. **U-Boot**: version, defconfig name (`configs/<name>_defconfig` in the U-Boot source), whether it needs
   firmware blobs (ATF `bl31`, TPL/SPL, DDR blobs, `idbloader`, `u-boot-sunxi-with-spl`, ...).
5. **Where the first stage must be written**: file on the FAT partition (Raspberry Pi) or raw
   offset in sectors on the card (Allwinner 8 KiB, Rockchip 32 KiB / 8 MiB, i.MX 1 KiB / 32 KiB, ...).
6. **Boot medium device name and numbering in U-Boot and in Linux** (`mmc 0` vs `mmc 1`;
   `/dev/mmcblk0` vs `/dev/mmcblk1`; the SD card is often not the same one in both).
7. **Console**: Linux console device and baud rate (`ttyS0`, `ttyAMA0`, `ttyS2`, ... at 115200 or 1500000).
   Set `BR2_TARGET_GENERIC_GETTY_PORT` and `CONSOLE` in `boot.vars` to the same port.
8. **Load addresses** for U-Boot (`kernel_addr_r`, `fdt_addr_r`, `ramdisk_addr_r`): usually already
   in the board's U-Boot environment; use the variables, not numbers.
9. **Display and GPU**: DRM/KMS driver for the display controller (so that SDL2 `kmsdrm` works) and the
   GPU/Mesa driver (`BR2_PACKAGE_MESA3D_GALLIUM_DRIVER_*`, `BR2_PACKAGE_MESA3D_OPENGL_EGL/ES`).
   If the GPU has no Mesa driver, use `llvmpipe`/`softpipe` only as a stop-gap and say so in the board README.
10. **Rust target**: `nodem-client` needs the Rust target triple of the board's toolchain to be supported by the
    pinned Rust (`BR2_PACKAGE_HOST_RUST_BIN` supports the usual ARM/AArch64 Linux targets). Check that the
    `NODEM_CLIENT_RUSTFLAGS` in `package/nodem-client/nodem-client.mk` make sense for the CPU
    (`-Ctarget-cpu=$(BR2_GCC_TARGET_CPU)` is derived from the defconfig and normally just works).
11. **Other hardware** nodem needs: Wi-Fi/Ethernet driver (kernel config + firmware package), RTC, buttons.
    These are optional for a first image.

## 3. Steps

### 3.1 Defconfig (layers)

A board's defconfig is **merged** by `scripts/merge-defconfig.py` (the Makefile does it, result in
`output/<board>/merged.defconfig`) from three layers, later ones win:

1. `defconfig/common.config`: everything that makes an image a NODEM image (RAUC, genimage, U-Boot tools, rootfs,
   SDL2/Mesa/Rust/nodem-client, Wi-Fi, the common overlay and scripts). `@BOARD@` in it becomes the board name.
   Board-independent: do not put SoC or board facts here.
2. `defconfig/<family>.config`, optional: what all boards of a family share (for `rpi`: firmware, upstream board
   support, kernel repository). Selected by a first line `# family: <family>` in the board file. A new family is a new
   file; a SoC with a single board needs none.
3. `board/<board>/defconfig`: the board itself. About 15 lines: CPU/toolchain, kernel (defconfig, fragment, DTS names),
   U-Boot (defconfig, fragment), console (`BR2_TARGET_GENERIC_GETTY_PORT`), rootfs size, GPU driver of Mesa.

Line forms in a layer: `OPT=value` replaces, `# OPT is not set` unsets, `OPT+="a b"` appends to a string option,
`OPT^="a b"` prepends. Lists that several layers contribute to (overlay, patch dir, post-build/post-image scripts) use
`+=`/`^=`, so a board never has to repeat what common sets.

To create the board: `mkdir board/<board>`, write `board/<board>/defconfig` with the values from step 2 (take them from
the upstream defconfig found in 2.2: architecture, toolchain, kernel, bootloader), start with
`cp board/rpi2/defconfig board/<board>/defconfig`, delete the `# family: rpi` line and the Raspberry Pi values.
Things to keep in mind:

- `BR2_TARGET_ROOTFS_EXT2_SIZE` must fit each slot of `genimage.cfg`.
- Option the board does not want from common (e.g. Wi-Fi firmware on a board without USB): unset it in the board file
  (`# BR2_PACKAGE_... is not set`); if several boards will do that, move the block to an optional layer instead.
- Patches: `patches/<package>/` applies to every board that builds that package. Name and scope them accordingly, and
  prefer a kernel/U-Boot config fragment to a patch.
- `make <board>-menuconfig` works; `<board>-savedefconfig` is disabled because the result is layered. Use
  `make <board>-defconfig-diff` to see what changed against the merge and copy it into the right layer.

### 3.2 `board/<board>/`

`cp -r board/rpi2 board/<board>`, then:

| File | What to do |
|---|---|
| `boot.vars` | The values for the common boot script (`board/common/boot.cmd.in`): `BOOT_DEV` (U-Boot's `mmc` number), `ROOT_DISK` (e.g. `/dev/mmcblk0p`), `CONSOLE` (e.g. `ttyAMA0,115200`, same port as the getty), `KERNEL_PATH` (in the slot's rootfs), `KERNEL_BOOT_CMD` (`bootz ...`/`booti ...` with the board's address variables), `LOGO=1` if the board's U-Boot has video, optional `BOOTARGS_EXTRA`. **There is no per-board boot script**: A/B selection and the screen behaviour are common, see below. |
| `genimage.cfg` | Partition order and names stay `boot`, `rootfs-a`, `rootfs-b`, `data`. Change the boot-partition file list (bootloader/firmware files that must be on the FAT partition, `boot.scr`), sizes if necessary, and add the raw bootloader area (`partition spl { in-partition-table = false; offset = ...; image = ... }`) if the SoC needs one. `boot.vfat`, `data.ext4`, `sdcard.img` must remain image names. |
| `post-image.sh` | Keep the structure (put `board/common/data` into the data image, call genimage). Remove the Raspberry Pi specific copying. |
| `linux.fragment` | Options RAUC and the A/B layout need (loop, device-mapper, dm-verity, SHA-256, SquashFS, ext4, VFAT) plus what the board needs. Start from the rpi2 one. Prefer `=y` over modules for the boot path (storage, filesystems). |
| `uboot.fragment` | Environment in a file on FAT: `CONFIG_ENV_FAT_DEVICE_AND_PART="<dev>:1"` (the same `<dev>` as `BOOT_DEV`; the rest of the environment setup is in `board/common/uboot.fragment`, which every board gets), and `CONFIG_CMD_FAT`/`CONFIG_CMD_EXT4`/`CONFIG_FAT_WRITE` as the board needs. Add the board's own debug UART and the like. Use `+=` for `BR2_TARGET_UBOOT_CONFIG_FRAGMENT_FILES` in the board's defconfig. |
| `overlay/etc/fstab` | Partition 1 on `/mnt/boot` (vfat), partition 4 on `/data` (ext4), device names from step 2.6. |
| `overlay/etc/rauc/system.conf` | `compatible=nodem-<board>`, `bootloader=uboot`, slot A = partition 2 (`bootname=A`), slot B = partition 3 (`bootname=B`). |
| `README.md` | The facts from step 2, what is untested, how to get a serial console on this board. |

### 3.3 Build and check, without hardware

```
make <board>-check                  # static: configs and board/<board>/ against the contract
CLIENT_URL=... make <board>         # build (see README for BUILDROOT_DIR, BR2_DL_DIR, CLIENT_URL)
make <board>-check-images           # built images against the contract
```

`make <board>-check` can be run before the first build and after every edit, it takes a second.
Fix every `FAIL`; read every `WARN` and either fix it or write down why it is fine in `board/<board>/README.md`.

Beyond the checker, look at the images, since they are what gets flashed:

- `output/<board>/images/sdcard.img`: `sfdisk -d sdcard.img` shows four partitions in the right order;
  the raw bootloader offset is where the SoC expects it (step 2.5).
- `mdir -i output/<board>/images/boot.vfat ::` lists the bootloader files, `boot.scr`, and whatever else
  the firmware needs.
- `strings output/<board>/images/boot.scr` shows the commands that will run; the `mmc` device and partition
  numbers there must match step 2.6.
- `debugfs -R "ls /boot" output/<board>/images/rootfs.ext4` shows the kernel image and device tree
  where `KERNEL_PATH` and the device-tree variables of `KERNEL_BOOT_CMD` look for them. A device-tree name that does not match is the most common cause of
  "builds fine, does not boot".
- If the board can be emulated by QEMU (some can, e.g. `qemu_arm_vexpress`), boot the kernel and rootfs
  there for a smoke test; otherwise stop at the images.

The port is **done at this stage of the work** when `make <board>-check-images` reports `0 FAIL`, the
facts file is filled in, and `make rpi2-check-images` still passes. Do not claim a board boots until it did.

## 4. Hardware checklist (for whoever flashes the image)

Flash a blank card with `make <board>-flash FLASH_ARGS='--init -d /dev/sdX'` (only wipes the chosen device;
the script refuses to touch anything but a card it created, unless `--init` is given). Connect a serial console
(step 2.7) before the first boot. In this order:

1. Bootloader banner appears on serial. If not: raw bootloader offset, `boot0`/boot-ROM boot order (some SoCs
   try eMMC first), card slot, console device.
2. `boot.scr` is found and run (`Running bootscript`). If not: `mmc` device number, FAT partition, file name.
3. Kernel starts and the rootfs is mounted. If not: kernel not found (`/boot` path), device-tree name,
   `root=` device number, missing storage driver (`=y`, not module), `rootwait`.
4. Login prompt on serial, `cat /etc/nodem-release` shows `BOARD=<board>`.
5. `rauc status` shows slot A booted and good; `fw_printenv` works (reads `/mnt/boot/uboot.env`).
6. `nodem-client` runs (`ps`, log), the display output works through KMSDRM (`ls /dev/dri`).
7. Update the other slot with `make <board>-flash` and boot it (A/B switch).

Capture for the port's README or issue: the full serial log from power-on, `dmesg`, `rauc status`, `ls /dev/dri /dev/fb*`.

## 5. Pitfalls (all seen on rpi2)

- **Stale files in the target.** Buildroot's overlay step does not delete files that were removed or renamed in an
  overlay. After removing/renaming an overlay file, delete it from `output/<board>/target/` by hand or do a clean build.
- **`boot.scr` is made by `host-uboot-tools`.** After editing `boot.vars` or `board/common/boot.cmd.in` (the Makefile regenerates `output/<board>/boot.cmd`):
  `make <board>-host-uboot-tools-dirclean && make <board>`.
- **U-Boot changes** (fragment, patch): `make <board>-uboot-dirclean`. Same for the kernel (`linux-dirclean`) when only
  the fragment changed and the config is not regenerated.
- **Firmware-config files** copied by a package (`rpi-firmware` copies `config.txt`) are only refreshed when that package
  rebuilds (`-dirclean`).
- **Cargo takes ONE rustflags source.** Buildroot sets `CARGO_TARGET_<TRIPLE>_RUSTFLAGS`, which overrides the client's
  own `.cargo/config.toml`. Flags the client needs must be in `NODEM_CLIENT_RUSTFLAGS` in `nodem-client.mk`.
- **An update flash only rewrites the inactive rootfs slot**, not the boot partition. Files that live on partition 1
  (bootloader, firmware config, device trees on boards that keep them there) change on a card only with `--boot`/`--full`.
- **Never build into the same `output/<board>` twice at once** (also not while flashing from it).
- **Do not put board facts in `board/common/`**: partition device names, console, kernel paths, load addresses and
  such belong in `board/<board>/`. `make rpi2-check-images` after any change to common files.
- **The first stage often is not on the FAT partition.** Many SoCs read it from a raw offset; if it is missing from the
  card the board is silent, which looks like every other failure.

## 6. What changes about the tree

A finished port consists of exactly these files, and no changes outside this list should be needed
(if one is, note why in the commit message):

```
board/<board>/{defconfig,boot.vars,genimage.cfg,post-image.sh,linux.fragment,uboot.fragment,README.md}
board/<board>/overlay/etc/{fstab,rauc/system.conf}
patches/<package>/*.patch        (only if unavoidable)
defconfig/<family>.config        (only if the board starts a new family)
```

`make list` shows the board once its defconfig exists, `make <board>-check` validates it.
