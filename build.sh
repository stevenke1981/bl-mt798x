#!/bin/sh

# Always run from the directory holding this script
cd "$(dirname "$0")" || exit 1

# Defaults, all of them can be overridden from the environment
TOOLCHAIN=${TOOLCHAIN:-${CROSS_COMPILE:-aarch64-linux-gnu-}}
#UBOOT_DIR=uboot-mtk-20220606
UBOOT_DIR=${UBOOT_DIR:-uboot-mtk-20230718-09eda825}
#ATF_DIR=atf-20220606-637ba581b
#ATF_DIR=atf-20240117-bacca82a8
ATF_DIR=${ATF_DIR:-atf-20260123}
if [ -z "$JOBS" ]; then
	JOBS=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)
fi

usage() {
	echo "Usage: SOC=[mt7981|mt7986] BOARD=<board name> MULTI_LAYOUT=[0|1] $0"
	echo "eg: SOC=mt7981 BOARD=360t7 $0"
	echo "eg: SOC=mt7981 BOARD=wr30u MULTI_LAYOUT=1 $0"
	echo "eg: SOC=mt7981 BOARD=cmcc_rax3000m-emmc $0"
	echo "eg: SOC=mt7986 BOARD=redmi_ax6000 MULTI_LAYOUT=1 $0"
	echo "eg: SOC=mt7986 BOARD=jdcloud_re-cp-03 $0"
	echo "eg: SOC=mt7981 BOARD=list $0    (list available boards)"
	echo ""
	echo "Environment variables:"
	echo "  SOC             mt7981 or mt7986 (required)"
	echo "  BOARD           board name, e.g. 360t7; 'list' prints available boards (required)"
	echo "  MULTI_LAYOUT    1 to build the multi mtd layout u-boot (NAND only, default 0)"
	echo "  FIXED_MTDPARTS  0 to allow changing mtdparts in u-boot (NAND only, default 1)"
	echo "  TOOLCHAIN       cross compiler prefix (default \$CROSS_COMPILE, else aarch64-linux-gnu-)"
	echo "  UBOOT_DIR       u-boot source dir (default uboot-mtk-20230718-09eda825)"
	echo "  ATF_DIR         ATF source dir (default atf-20260123)"
	echo "  JOBS            parallel make jobs (default: number of CPUs)"
	echo "Relative UBOOT_DIR/ATF_DIR are relative to the directory of this script."
	echo ""
	echo "Note: .config in UBOOT_DIR is overwritten and both trees are always"
	echo "cleaned before building. Images are written to output/."
}

die() {
	echo "Error: $*" >&2
	exit 1
}

# Print boards that have both an ATF and a u-boot defconfig for $SOC.
# $1 = 1: only boards with a u-boot multi_layout defconfig
list_boards() {
	if [ "$1" = "1" ]; then
		suffix="_multi_layout_defconfig"
		echo "Available $SOC boards with MULTI_LAYOUT=1:"
	else
		suffix="_defconfig"
		echo "Available $SOC boards:"
	fi
	boards=""
	for f in "$UBOOT_DIR/configs/${SOC}_"*"$suffix"; do
		[ -f "$f" ] || continue
		b=${f##*/}
		b=${b#"${SOC}_"}
		b=${b%"$suffix"}
		case "$b" in
		*_multi_layout) continue ;;
		esac
		[ -f "$ATF_DIR/configs/${SOC}_${b}_defconfig" ] || continue
		boards="$boards $b"
	done
	if [ -n "$boards" ]; then
		echo "$boards" | fold -s -w 76 | sed 's/^ *//; s/^/  /'
	else
		echo "  (none)"
	fi
}

if [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
	usage
	exit 0
fi

if [ -z "$SOC" ] || [ -z "$BOARD" ]; then
	usage >&2
	exit 1
fi

case "$SOC" in
mt7981|mt7986) ;;
*) die "unsupported SOC '$SOC', must be mt7981 or mt7986" ;;
esac

case "$JOBS" in
''|*[!0-9]*|0) die "JOBS must be a positive number, got '$JOBS'" ;;
esac

[ -d "$UBOOT_DIR" ] || die "u-boot dir '$UBOOT_DIR' not found!"
[ -d "$ATF_DIR" ] || die "atf dir '$ATF_DIR' not found!"
# Use absolute paths from here on
UBOOT_DIR=$(cd "$UBOOT_DIR" && pwd) || exit 1
ATF_DIR=$(cd "$ATF_DIR" && pwd) || exit 1
# atf-20250711/atf-20260123 configs is a git symlink, a plain file if symlinks are not checked out
[ -d "$ATF_DIR/configs" ] || die "$ATF_DIR/configs is not a directory (git symlink not checked out?)"

if [ "$BOARD" = "list" ]; then
	list_boards "${MULTI_LAYOUT:-0}"
	exit 0
fi

ATF_CFG="${SOC}_${BOARD}_defconfig"
UBOOT_CFG="${SOC}_${BOARD}_defconfig"

if [ ! -f "$ATF_DIR/configs/$ATF_CFG" ]; then
	echo "Error: $ATF_DIR/configs/$ATF_CFG not found!" >&2
	list_boards 0 >&2
	exit 1
fi

if grep -Eq '^(CONFIG_FLASH_DEVICE_EMMC|_BOOT_DEVICE_EMMC)=y' "$ATF_DIR/configs/$ATF_CFG"; then
	# No fixed-mtdparts or multilayout for EMMC
	fixedparts=0
	multilayout=0
	if [ "$MULTI_LAYOUT" = "1" ] || [ "$FIXED_MTDPARTS" = "1" ]; then
		echo "Note: eMMC board, ignoring MULTI_LAYOUT and FIXED_MTDPARTS"
	fi
else
	# Build fixed-mtdparts by default for NAND
	fixedparts=${FIXED_MTDPARTS:-1}
	multilayout=${MULTI_LAYOUT:-0}
	if [ "$multilayout" = "1" ]; then
		UBOOT_CFG="${SOC}_${BOARD}_multi_layout_defconfig"
	fi
fi

if [ ! -f "$UBOOT_DIR/configs/$UBOOT_CFG" ]; then
	echo "Error: $UBOOT_DIR/configs/$UBOOT_CFG not found!" >&2
	list_boards "$multilayout" >&2
	exit 1
fi

# Check if Python is installed on the system
command -v python3 >/dev/null 2>&1 || die "python3 is not installed on this system."

echo "Trying cross compiler..."
command -v "${TOOLCHAIN}gcc" >/dev/null 2>&1 || \
	die "${TOOLCHAIN}gcc not found! Set TOOLCHAIN (or CROSS_COMPILE) to the cross compiler prefix."
export CROSS_COMPILE="$TOOLCHAIN"

echo "Building for: ${SOC}_${BOARD}, fixed-mtdparts: $fixedparts, multi-layout: $multilayout"
echo "u-boot dir: $UBOOT_DIR"
echo "atf dir: $ATF_DIR"

echo "Build u-boot..."
rm -f "$UBOOT_DIR/u-boot.bin"
cp -f "$UBOOT_DIR/configs/$UBOOT_CFG" "$UBOOT_DIR/.config" || die "failed to copy $UBOOT_CFG"
if [ "$fixedparts" = "1" ]; then
	echo "Build u-boot with fixed-mtdparts!"
	echo "CONFIG_MEDIATEK_UBI_FIXED_MTDPARTS=y" >> "$UBOOT_DIR/.config"
	echo "CONFIG_MTK_FIXED_MTD_MTDPARTS=y" >> "$UBOOT_DIR/.config"
fi
make -C "$UBOOT_DIR" olddefconfig || die "u-boot olddefconfig failed!"
if [ "$fixedparts" = "1" ] && \
	! grep -Eq '^(CONFIG_MEDIATEK_UBI_FIXED_MTDPARTS|CONFIG_MTK_FIXED_MTD_MTDPARTS)=y' "$UBOOT_DIR/.config"; then
	# Dropped by olddefconfig: the board does not enable the UBI/MTD bootmenu
	echo "Warning: fixed-mtdparts is not supported by $UBOOT_CFG, building without it" >&2
	fixedparts=0
fi
make -C "$UBOOT_DIR" clean || die "u-boot clean failed!"
make -C "$UBOOT_DIR" -j "$JOBS" all || die "u-boot build fail!"
if [ -f "$UBOOT_DIR/u-boot.bin" ]; then
	echo "u-boot build done!"
else
	die "u-boot build fail!"
fi

echo "Build atf..."
if [ -e "$ATF_DIR/makefile" ]; then
	ATF_MKFILE="makefile"
else
	ATF_MKFILE="Makefile"
fi
make -C "$ATF_DIR" -f "$ATF_MKFILE" clean CONFIG_CROSS_COMPILER="$TOOLCHAIN" CROSS_COMPILER="$TOOLCHAIN" || \
	die "atf clean failed!"
rm -rf "$ATF_DIR/build"
make -C "$ATF_DIR" -f "$ATF_MKFILE" "$ATF_CFG" CONFIG_CROSS_COMPILER="$TOOLCHAIN" CROSS_COMPILER="$TOOLCHAIN" || \
	die "atf $ATF_CFG failed!"
make -C "$ATF_DIR" -f "$ATF_MKFILE" all CONFIG_CROSS_COMPILER="$TOOLCHAIN" CROSS_COMPILER="$TOOLCHAIN" \
	CONFIG_BL33="$UBOOT_DIR/u-boot.bin" BL33="$UBOOT_DIR/u-boot.bin" -j "$JOBS" || \
	die "atf build fail!"

mkdir -p "output" || die "failed to create output dir"
if [ -f "$ATF_DIR/build/$SOC/release/fip.bin" ]; then
	FIP_NAME="${SOC}_${BOARD}-fip"
	if [ "$fixedparts" = "1" ]; then
		FIP_NAME="${FIP_NAME}-fixed-parts"
	fi
	if [ "$multilayout" = "1" ]; then
		FIP_NAME="${FIP_NAME}-multi-layout"
	fi
	cp -f "$ATF_DIR/build/$SOC/release/fip.bin" "output/$FIP_NAME.bin" || die "failed to copy fip"
	echo "$FIP_NAME build done"
else
	die "fip build fail!"
fi
# Export bl2 if:
#  - CONFIG_TARGET_ALL_NO_SEC_BOOT=y: old-style ATF (20220606) without secure boot
#  - ^_: new-style Kconfig ATF (20240117/20250711/20260123), every config line starts
#    with "_", so bl2 is always exported there
if grep -Eq '(^_|CONFIG_TARGET_ALL_NO_SEC_BOOT=y)' "$ATF_DIR/configs/$ATF_CFG"; then
	if [ -f "$ATF_DIR/build/$SOC/release/bl2.img" ]; then
		BL2_NAME="${SOC}_${BOARD}-bl2"
		cp -f "$ATF_DIR/build/$SOC/release/bl2.img" "output/$BL2_NAME.bin" || die "failed to copy bl2"
		echo "$BL2_NAME build done"
	else
		die "bl2 build fail!"
	fi
fi
