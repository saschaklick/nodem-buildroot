#!/bin/bash
# Flash a NODEM SD card (A/B layout), but only a card that already carries a
# NODEM image (identified by /etc/nodem-release in either rootfs slot).
#
# Layout (see board/<board>/genimage.cfg):  1 boot | 2 rootfs A | 3 rootfs B | 4 data
#
# Modes
#   update (default for NODEM cards)  write rootfs into the INACTIVE slot, make it
#                                     the first boot choice. Data partition and
#                                     the running slot stay untouched.
#   --boot                            in update mode, also refresh the boot partition from
#                                     the image's boot.vfat (config.txt, firmware, overlays,
#                                     U-Boot, boot.scr); uboot.env stays. This replaces a
#                                     config.txt edited on the card.
#   --full                            rewrite the whole card (wipes data partition)
#   --init                            first flash of a card without NODEM image
#                                     (implies --full)
#
#   flash.sh --board rpi2 --image sdcard.img --rootfs rootfs.ext4 [options]
#     -d, --device DEV   target disk (default: auto-detect NODEM cards)
#     -y, --yes          skip confirmation (update mode on verified NODEM cards)
#     --list             list candidate cards and their slots
#     --identify DEV     print /etc/nodem-release of DEV (partition or file)
set -euo pipefail

SLOT_PART_A=2 SLOT_PART_B=3
HERE="$(cd "$(dirname "$0")" && pwd)"
BOARD="" IMAGE="" ROOTFS="" DEV="" YES=0 INIT=0 FULL=0 LIST=0 IDENT="" SYNCBOOT=0

die() { echo "error: $*" >&2; exit 1; }
SUDO=""; [ "$(id -u)" -eq 0 ] || SUDO="sudo"

while [ $# -gt 0 ]; do
	case "$1" in
	--board) BOARD="$2"; shift 2;;
	--image) IMAGE="$2"; shift 2;;
	--rootfs) ROOTFS="$2"; shift 2;;
	-d|--device) DEV="$2"; shift 2;;
	-y|--yes) YES=1; shift;;
	--init) INIT=1; FULL=1; shift;;
	--full) FULL=1; shift;;
	--boot) SYNCBOOT=1; shift;;
	--list) LIST=1; shift;;
	--identify) IDENT="$2"; shift 2;;
	*) die "unknown option $1";;
	esac
done

part_path() { # disk partno -> partition node
	case "$1" in *[0-9]) echo "${1}p${2}";; *) echo "${1}${2}";; esac
}

# Print /etc/nodem-release of a partition/file; empty output if not ours.
# debugfs exits 0 even when it cannot open the device (e.g. /dev/sdX is root:disk),
# so judge by the output: if it is not ours, retry with sudo.
read_release() {
	local out
	out=$(debugfs -R "cat /etc/nodem-release" "$1" 2>/dev/null || true)
	if ! grep -q '^ID=nodem$' <<<"$out" && [ -n "$SUDO" ] && [ -b "$1" ]; then
		out=$($SUDO debugfs -R "cat /etc/nodem-release" "$1" 2>/dev/null || true)
	fi
	if grep -q '^ID=nodem$' <<<"$out"; then echo "$out"; fi
	return 0
}

# Block devices need root: ask for the password once, up front.
need_root() {
	[ -z "$SUDO" ] && return 0
	sudo -v || die "root access is needed to read/write $DEV_HINT (sudo failed)"
}
DEV_HINT="the SD card"

if [ -n "$IDENT" ]; then
	rel=$(read_release "$IDENT")
	[ -n "$rel" ] || die "$IDENT: not a NODEM image"
	echo "$rel"; exit 0
fi

# Removable/SD/USB whole disks that do not hold the running system.
candidates() {
	local sysdisk
	sysdisk=$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" 2>/dev/null | head -1 || true)
	lsblk -dpno NAME,TYPE,RM,TRAN | while read -r name type rm tran; do
		[ "$type" = disk ] || continue
		[ "${name#/dev/}" != "$sysdisk" ] || continue
		if [ "$rm" = 1 ] || [ "$tran" = usb ] || [[ "$name" == /dev/mmcblk* ]]; then
			echo "$name"
		fi
	done
}

rel_field() { sed -n "s/^$2=//p" <<<"$1"; }

# Sets globals: REL_A REL_B (release text or empty), NODEM_BOARD, SLOT_SUMMARY
inspect() {
	REL_A=$(read_release "$(part_path "$1" $SLOT_PART_A)")
	REL_B=$(read_release "$(part_path "$1" $SLOT_PART_B)")
	NODEM_BOARD=$(rel_field "${REL_A:-$REL_B}" BOARD)
	local ra rb
	ra=$([ -n "$REL_A" ] && rel_field "$REL_A" REVISION || echo empty)
	rb=$([ -n "$REL_B" ] && rel_field "$REL_B" REVISION || echo empty)
	SLOT_SUMMARY="A: $ra  B: $rb"
	[ -n "${REL_A}${REL_B}" ]
}

need_root

if [ -z "$DEV" ] || [ "$LIST" = 1 ]; then
	found=()
	while read -r d; do
		[ -n "$d" ] || continue
		if inspect "$d"; then
			echo "$d  $(lsblk -dno SIZE,MODEL "$d" | xargs)  -> NODEM board=$NODEM_BOARD  $SLOT_SUMMARY"
			found+=("$d")
		else
			echo "$d  $(lsblk -dno SIZE,MODEL "$d" | xargs)  -> not a NODEM image"
		fi
	done < <(candidates)
	if [ "$LIST" = 1 ]; then exit 0; fi
	[ "${#found[@]}" -gt 0 ] || die "no NODEM card found (blank card? use --init -d DEV)"
	[ "${#found[@]}" -eq 1 ] || die "several NODEM cards found, pick one with -d"
	DEV="${found[0]}"
fi

[ -b "$DEV" ] || die "$DEV is not a block device"
[ "$(lsblk -dno TYPE "$DEV")" = disk ] || die "$DEV is not a whole disk"
candidates | grep -qx "$DEV" || die "$DEV is not an SD/removable disk or holds the running system"

if inspect "$DEV"; then
	echo "target: $DEV ($(lsblk -dno SIZE,MODEL "$DEV" | xargs)) -> NODEM board=$NODEM_BOARD  $SLOT_SUMMARY"
	if [ -n "$BOARD" ] && [ "$NODEM_BOARD" != "$BOARD" ]; then
		die "card holds board '$NODEM_BOARD', image is for '$BOARD'; refusing (use --init --full to override)"
	fi
else
	echo "target: $DEV ($(lsblk -dno SIZE,MODEL "$DEV" | xargs)) -> not a NODEM image"
	[ "$INIT" = 1 ] || die "$DEV does not contain a NODEM image; refusing (--init for a first flash)"
fi

confirm() {
	if [ "$YES" != 1 ] || [ "$FULL" = 1 ]; then
		read -r -p "$1 Type the device name to confirm: " ans
		[ "$ans" = "$DEV" ] || die "aborted"
	fi
}

unmount_all() { $SUDO umount "${DEV}"* 2>/dev/null || true; }

write_verify() { # file target
	$SUDO dd if="$1" of="$2" bs=4M conv=fsync status=progress
	sync
	echo "verifying $2 ..."
	$SUDO cmp -n "$(stat -c %s "$1")" "$1" "$2" || die "verification failed on $2"
}

if [ "$FULL" = 1 ]; then
	[ -f "$IMAGE" ] || die "image not found: '$IMAGE' (build it first)"
	[ "$(stat -c %s "$IMAGE")" -le "$(lsblk -bdno SIZE "$DEV")" ] || die "image larger than card"
	confirm "FULL flash: overwrites $DEV completely, including the data partition."
	unmount_all
	write_verify "$IMAGE" "$DEV"
	$SUDO partprobe "$DEV" 2>/dev/null || true
	echo "done: $DEV fully flashed"
	exit 0
fi

# ---- update mode: write the inactive slot ----
[ -f "$ROOTFS" ] || die "rootfs image not found: '$ROOTFS' (build it first)"
BOOTPART=$(part_path "$DEV" 1)
unmount_all
MNT=$(mktemp -d)
trap '$SUDO umount "$MNT" 2>/dev/null; rmdir "$MNT" 2>/dev/null || true' EXIT
$SUDO mount "$BOOTPART" "$MNT" || die "cannot mount boot partition $BOOTPART"

ENVFILE="$MNT/uboot.env"
order="A B"
HAVE_ENV=0
if [ -f "$ENVFILE" ]; then
	HAVE_ENV=1
	order=$($SUDO python3 -I "$HERE/ubootenv.py" "$ENVFILE" get BOOT_ORDER 2>/dev/null || echo "A B")
fi
active=${order%% *}
case "$active" in A|B) ;; *) active=A; order="A B";; esac
if [ "$HAVE_ENV" = 1 ]; then
	if [ "$active" = A ]; then target=B; else target=A; fi
else
	# Never booted: U-Boot will start slot A. Both slots hold the same initial
	# image, so replace A and keep the default order.
	target=A
fi
echo "boot order: $order  (active: $active) -> updating slot $target"

if [ "$target" = A ]; then tpart=$(part_path "$DEV" $SLOT_PART_A); else tpart=$(part_path "$DEV" $SLOT_PART_B); fi
[ "$(stat -c %s "$ROOTFS")" -le "$(lsblk -bdno SIZE "$tpart")" ] || die "rootfs larger than slot $target"
confirm "Update slot $target of $DEV (data partition untouched)."

write_verify "$ROOTFS" "$tpart"

if [ "$SYNCBOOT" = 1 ]; then
	BOOTIMG="$(dirname "$IMAGE")/boot.vfat"
	[ -f "$BOOTIMG" ] || die "--boot: $BOOTIMG not found"
	SRC=$(mktemp -d)
	$SUDO mount -o loop,ro "$BOOTIMG" "$SRC" || die "cannot mount $BOOTIMG"
	echo "refreshing the boot partition from $BOOTIMG (uboot.env kept)"
	# the lines /data/config put into config.txt (S12bootconfig) stay, or the device would have to reboot once
	# more to put them back
	KEEP=$(mktemp)
	$SUDO sed -n '/^# BEGIN \/data\/config$/,/^# END \/data\/config$/p' "$MNT/config.txt" 2>/dev/null > "$KEEP" || true
	( cd "$SRC" && find . -type f ! -name uboot.env -print0 ) | while IFS= read -r -d '' f; do
		$SUDO mkdir -p "$MNT/$(dirname "$f")"
		$SUDO cp --no-preserve=all "$SRC/$f" "$MNT/$f"
	done
	if [ -s "$KEEP" ]; then
		echo "kept the /data/config block of config.txt"
		cat "$KEEP" | $SUDO tee -a "$MNT/config.txt" >/dev/null
	fi
	rm -f "$KEEP"
	$SUDO umount "$SRC"; rmdir "$SRC"
	sync
fi

if [ "$HAVE_ENV" = 1 ]; then
	other=$([ "$target" = A ] && echo B || echo A)
	$SUDO python3 -I "$HERE/ubootenv.py" "$ENVFILE" set \
		"BOOT_ORDER=$target $other" "BOOT_${target}_LEFT=3"
	sync
	echo "slot $target is now first in boot order (3 attempts)"
fi
echo "done: slot $target of $DEV updated"
