<img src="https://avatars.githubusercontent.com/u/53193414?s=200&v=4" alt="logo" width="200" height="200" align="right">

# ImmortalWrt for Nokia XG-040G-MD

**English** · [简体中文 →](README.md)

[![Upstream](https://img.shields.io/badge/upstream-immortalwrt-blue)](https://github.com/immortalwrt/immortalwrt)
[![Kernel](https://img.shields.io/badge/kernel-6.18-red)](https://www.kernel.org/)
[![SoC](https://img.shields.io/badge/SoC-Airoha%20AN7581-orange)]()
[![License](https://img.shields.io/badge/license-GPL--2.0-green)](https://spdx.org/licenses/GPL-2.0-only.html)

> An [ImmortalWrt](https://github.com/immortalwrt/immortalwrt)-based firmware project for the Airoha AN7581 platform, **pruned down to a single device: the Nokia XG-040G-MD**.

This repository is derived from [naoki66/ImmortalWrt-for-Gemtek-brightspeed](https://github.com/naoki66/ImmortalWrt-for-Gemtek-brightspeed), which maintains several devices and subtargets at once (XR1710G, XG2010G, Nokia XG-040G-MD / XG-040G-TF / XG-040G-MF). Every device definition, device tree, seed config and CI option other than the XG-040G-MD has been removed, leaving only that device build chain.

**Documentation baseline**: pruned from upstream snapshot `475b6b6`. Kernel baseline is `6.18` ([`target/linux/generic/kernel-6.18`](target/linux/generic/kernel-6.18)).

## At a glance

| Device | Role | Seed config | Profile enabled today | Boot scheme |
|--------|------|-------------|-----------------------|-------------|
| Nokia XG-040G-MD (UBI layout) | XG(S)-PON gateway | [`040.config`](040.config) | `nokia_xg-040g-md-ubi` | [naoki66/uboot-an758x](https://github.com/naoki66/uboot-an758x) |
| Nokia XG-040G-MD (stock partition layout) | Same device, stock MTD partitions kept | same file (switch profile) | `nokia_xg-040g-md` | stock U-Boot |

> [!NOTE]
> Both layouts belong to the **same device**: the `-ubi` variant keeps everything but bl2 inside UBI volumes and produces a single `sysupgrade.itb`; the non-`-ubi` variant keeps the stock partitions and additionally emits `factory-kernel.bin` / `factory-rootfs.bin`. Their `SUPPORTED_DEVICES` values differ, so the two **cannot be cross-flashed**.

## Contents

[Quick start](#quick-start) · [Hardware](#hardware) · [Factory defaults](#factory-defaults) · [Build and release](#build-and-release) · [Flashing and upgrade caveats](#flashing-and-upgrade-caveats) · [Credits](#credits) · [License](#license)

## Quick start

**1. Build an image.** See [Build and release](#build-and-release); the artifact is `bin/targets/airoha/an7581/*-squashfs-sysupgrade.itb`.

**2. Flash.** To upgrade an existing installation, open LuCI → System → Backup / Flash Firmware → Flash image and select the file. For a first flash from stock firmware, or when switching to the UBI layout, read [Flashing and upgrade caveats](#flashing-and-upgrade-caveats) first.

**3. Change the credentials immediately.** The `root` account has no password by default.

## Hardware

| Item | Nokia XG-040G-MD |
|------|------------------|
| **Role** | XG(S)-PON gateway |
| **SoC** | Airoha AN7581 / EN7581 (quad Cortex-A53) |
| **RAM** | 512 MiB, 1 GiB on modified boards (auto-detected) |
| **Flash** | 256 MiB SPI-NAND (`all_flash` 0x10000000) |
| **Ethernet** | 1×2.5G EN8811H + 3×1G switch ports (lan2–lan4) |
| **Optical** | EN7572 xPON front end |
| **Wi-Fi** | none |
| **USB** | 2 ports |
| **Device tree** | [`an7581-nokia_xg-040g-md-ubi.dts`](target/linux/airoha/dts/an7581-nokia_xg-040g-md-ubi.dts) / [`an7581-nokia_xg-040g-md.dts`](target/linux/airoha/dts/an7581-nokia_xg-040g-md.dts) |
| **Seed config** | [`040.config`](040.config) |
| **Image rules** | [`an7581.mk`](target/linux/airoha/image/an7581.mk) |

Device-specific runtime logic lives in [`target/linux/airoha/an7581/base-files`](target/linux/airoha/an7581/base-files): LEDs (`01_leds`), networking (`02_network`), PON data and module identity ([`03_pon_data`](target/linux/airoha/base-files/etc/board.d/03_pon_data)), and the upgrade flow ([`platform.sh`](target/linux/airoha/an7581/base-files/lib/upgrade/platform.sh)).

## Factory defaults

| Item | Value |
|------|-------|
| Management URL | `http://192.168.1.1` or `http://immortalwrt.lan` |
| Username / password | `root` / no password |
| WAN | `pon0` (PON side) |
| LAN | `lan1 lan2 lan3 lan4` (`br-lan`) |
| Offload | flow offloading (software + hardware) enabled by default |

IPv6 uses SLAAC/EUI-64 by default, with DHCPv6/NDP and the RA DNS/flag options disabled to reduce compatibility problems on Chinese ISPs.

> [!WARNING]
> The factory credentials are public. Set a root password right after the first login, and review the firewall and SSH settings before exposing the device to the internet.

## Build and release

### Seed config

| File | Target profile | Purpose |
|------|----------------|---------|
| [`040.config`](040.config) | `DEVICE_nokia_xg-040g-md-ubi` | The only remaining seed config (UBI layout, 512 MiB / 1 GiB auto-detect) |

The seed file is never rewritten by `make defconfig` or `make menuconfig`; it is only used as `cp 040.config .config`. The CI `config_seed` input offers `040.config` only.

### Local build

```bash
git clone <this repository> ImmortalWrt-for-Nokia-XG-040G-MD
cd ImmortalWrt-for-Nokia-XG-040G-MD
./scripts/feeds update -a
./scripts/feeds install -a
bash scripts/fix-stale-golang-host.sh
cp 040.config .config
make defconfig
bash scripts/set-build-version.sh .config
make -j$(nproc) world 2>&1 | tee build.log
bash scripts/summarize-build-errors.sh build.log
```

> [!NOTE]
> `make defconfig` and `make menuconfig` only rewrite `.config`. If you ran either of them, re-run `bash scripts/set-build-version.sh .config` before building so that `CONFIG_VERSION_*`, `CONFIG_TARGET_HOSTNAME` and `CONFIG_EXTRA_IMAGE_NAME` are restored, then run `make world`.

Build environment: GNU/Linux (Debian 11+ recommended), AMD64, at least 4 GB RAM and 25 GB free disk (more for parallel builds). See the [OpenWrt build system documentation](https://openwrt.org/docs/guide-developer/build-system/install-buildsystem) for the dependency list.

### Artifact name

| Layout | sysupgrade file name |
|--------|----------------------|
| XG-040G-MD UBI layout | `immortalwrt-naoki66-YYYYMMDD-<repo-hash>-airoha-an7581-nokia_xg-040g-md-ubi-squashfs-sysupgrade.itb` |

## Flashing and upgrade caveats

> [!WARNING]
> **UBI layout upgrades**: before upgrading, `nokia_xg-040g-md-ubi` verifies that the UBI base volumes `fip`, `ubootenv`, `ubootenv2`, `bosa` and `ri` exist and contain data; if any of them is missing the upgrade is refused with a hint to repair the layout from U-Boot recovery. Boot with the `xg-040g-md` target from [naoki66/uboot-an758x](https://github.com/naoki66/uboot-an758x).

> [!WARNING]
> **Cross-version upgrades**: LuCI "keep settings" does not keep extra packages. Back up your configuration and record the installed packages (`apk list --installed` or the LuCI package list) before upgrading, then reinstall anything that is not preinstalled. Use packages that match the new firmware and never restore `kmod-*` modules from an older build.

## Credits

### Upstream firmware

- [immortalwrt/immortalwrt](https://github.com/immortalwrt/immortalwrt) - the ImmortalWrt project
- [immortalwrt/luci](https://github.com/immortalwrt/luci) - LuCI web interface
- [immortalwrt/packages](https://github.com/immortalwrt/packages) - community package feed
- [openwrt/routing](https://github.com/openwrt/routing) - OpenWrt routing packages

### Reference projects

- [naoki66/ImmortalWrt-for-Gemtek-brightspeed](https://github.com/naoki66/ImmortalWrt-for-Gemtek-brightspeed) - upstream of this repository, with the original AN7581 and Nokia XG-040G-MD port
- [naoki66/uboot-an758x](https://github.com/naoki66/uboot-an758x) - U-Boot / UBI boot implementation used by the XG-040G-MD
- [pbs05/uboot-an758x](https://github.com/pbs05/uboot-an758x) - upstream reference for the whole-NAND UBI boot scheme

### PON drivers and userspace

- [pbs05/openwrt-pon-drivers](https://github.com/pbs05/openwrt-pon-drivers) - early 6.18 PON drivers, later forked to [naoki66/openwrt-pon-drivers](https://github.com/naoki66/openwrt-pon-drivers)
- [pbs05/openwrt-pon-userspace](https://github.com/pbs05/openwrt-pon-userspace) - early 6.18 PON userspace, later forked to [naoki66/OpenWrt_ONU_CONFIG](https://github.com/naoki66/OpenWrt_ONU_CONFIG)

### LuCI applications

**[naoki66/luci-app-airoha](https://github.com/naoki66/luci-app-airoha)** provides the Airoha-specific LuCI pages (`luci-app-airoha-npu`, `luci-app-airoha-fancontrol`, `luci-app-netmode`, ...). The exact set that ships is defined by [`040.config`](040.config).

## License

[GPL-2.0-only](https://spdx.org/licenses/GPL-2.0-only.html), inherited from ImmortalWrt.

## Donate

If this firmware helps you, you can buy the author a coffee.

<img src="c6ea388c976395326514814f80d512d5.png" alt="WeChat donation QR code" width="300">
