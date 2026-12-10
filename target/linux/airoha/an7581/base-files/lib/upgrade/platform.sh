RAMFS_COPY_BIN='fitblk fit_check_sign'

REQUIRE_IMAGE_METADATA=1

airoha_require_ubi_layout()
{
	local ubidev volume fip_volume found

	ubidev="$(nand_find_ubi ubi)"
	[ -n "$ubidev" ] || {
		echo "UBI is not initialized; create the base volumes from U-Boot recovery."
		return 1
	}

	for volume in fip ubootenv ubootenv2 "$@"; do
		# nand_find_volume prints the volume name (ubi0_0 style) and returns
		# non-zero when it is absent.  Keep the output: checking the exit
		# status alone lets an initialized UBI device with missing volumes
		# through, and the upgrade then overwrites a layout without
		# ubootenv -- the same class of bug as ponwrt #59.
		if ! found="$(nand_find_volume "$ubidev" "$volume")" || [ -z "$found" ]; then
			echo "UBI base volume $volume is missing; repair the layout from U-Boot recovery."
			return 1
		fi
	done

	fip_volume="$(nand_find_volume "$ubidev" fip)"
	[ -s "/sys/class/ubi/$fip_volume/data_bytes" ] &&
		[ "$(cat "/sys/class/ubi/$fip_volume/data_bytes")" -gt 0 ] || {
		echo "The fip volume does not contain BL31/U-Boot; install the boot chain first."
		return 1
	}
}

# The stock-parts (non-UBI) image keeps the vendor tcboot and only rewrites the
# bootloader environment, the kernel and the rootfs.  Before flashing it, verify
# the `flash read` subcommand on the device's own bootloader:
#
#   * the offset 0xc0000 is confirmed (mtd0 0x80000 + mtd1 0x40000 = start of
#     mtd2) and 0x85000000 is a legal load address (DRAM base 0x80000000,
#     512 MiB; 0x85000000 = base + 80 MiB, above the NPU region at 0x84100000);
#   * but `flash read` itself is NOT proven: the vendor bootloader's plaintext
#     only shows `flash imgread`.  If the subcommand is named differently, this
#     bootcmd leaves a device that cannot boot at all.
#
# So: do not change the command here, and before using the stock-parts route
# interrupt the bootloader over the serial console (bootdelay=3) and run `help`
# to confirm the subcommand name.  The UBI route does not use this function.
nokia_initial_setup()
{
	[ "$(rootfs_type)" = "tmpfs" ] || return 0

	fw_setenv bootcmd "flash read 0xc0000 0x800000 0x85000000; bootm 0x85000000"
}

platform_check_image() {
	local board=$(board_name)

	[ "$#" -gt 1 ] && return 1

	case "$board" in
	nokia,xg-040g-md)
		nand_do_platform_check "$board" "$1"
		return $?
		;;
	nokia,xg-040g-md-ubi)
		fit_check_image "$1"
		return $?
		;;
	esac

	return 0
}

platform_do_upgrade() {
	local board=$(board_name)

	case "$board" in
		nokia,xg-040g-md-ubi)
			airoha_require_ubi_layout bosa ri && fit_do_upgrade "$1"
			;;
		*)
			nand_do_upgrade "$1"
			;;
	esac
}

platform_pre_upgrade() {
	local board=$(board_name)

	case "$board" in
	nokia,xg-040g-md)
		nokia_initial_setup
		;;
	*)
		;;
	esac
}
