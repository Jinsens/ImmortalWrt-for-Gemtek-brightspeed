define Device/FitImageLzma
	KERNEL_SUFFIX := -uImage.itb
	KERNEL = kernel-bin | lzma | fit lzma $$(KDIR)/image-$$(DEVICE_DTS).dtb
	KERNEL_NAME := Image
endef

define Device/nokia_xg-040g-md-common
	$(call Device/FitImageLzma)
	DEVICE_VENDOR := Nokia
	DEVICE_MODEL := XG-040G-MD
	BLOCKSIZE := 128k
	PAGESIZE := 2048
	UBINIZE_OPTS := -E 5
	DEVICE_PACKAGES := kmod-gpio-button-hotplug kmod-leds-gpio \
	kmod-phy-airoha-en8811h kmod-regulator-userspace-consumer \
	kmod-usb-ledtrig-usbport kmod-usb3 automount kmod-airoha-en7572 \
	kmod-airoha-xpon airoha-ponctl airoha-pond
endef

define Device/nokia_xg-040g-md
	$(call Device/nokia_xg-040g-md-common)
	DEVICE_DTS := an7581-nokia_xg-040g-md
	IMAGE_SIZE := 131968k
	KERNEL_SIZE := 8192k
	IMAGES += factory-kernel.bin factory-rootfs.bin
	IMAGE/factory-kernel.bin := append-kernel
	IMAGE/factory-rootfs.bin := append-ubi | check-size
	IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += nokia_xg-040g-md

define Device/nokia_xg-040g-md-ubi
	$(call Device/nokia_xg-040g-md-common)
	DEVICE_VARIANT := (UBI)
	DEVICE_DTS := an7581-nokia_xg-040g-md-ubi
	UBOOTENV_IN_UBI := 1
	KERNEL_IN_UBI := 1
	KERNEL := kernel-bin | gzip
	KERNEL_INITRAMFS := kernel-bin | lzma | \
	fit lzma $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd | pad-to 128k
	KERNEL_INITRAMFS_SUFFIX := -recovery.itb
	IMAGES := sysupgrade.itb
	IMAGE/sysupgrade.itb := append-kernel | \
	fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb external-static-with-rootfs | \
	append-metadata
	DEVICE_PACKAGES += fitblk
endef
TARGET_DEVICES += nokia_xg-040g-md-ubi
