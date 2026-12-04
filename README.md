<img src="https://avatars.githubusercontent.com/u/53193414?s=200&v=4" alt="logo" width="200" height="200" align="right">

# ImmortalWrt for Nokia XG-040G-MD

[English →](README.en.md) · **简体中文**

[![Upstream](https://img.shields.io/badge/upstream-immortalwrt-blue)](https://github.com/immortalwrt/immortalwrt)
[![Kernel](https://img.shields.io/badge/kernel-6.18-red)](https://www.kernel.org/)
[![SoC](https://img.shields.io/badge/SoC-Airoha%20AN7581-orange)]()
[![License](https://img.shields.io/badge/license-GPL--2.0-green)](https://spdx.org/licenses/GPL-2.0-only.html)

> 基于 [ImmortalWrt](https://github.com/immortalwrt/immortalwrt) 的 Airoha AN7581 固件项目，**只保留 Nokia XG-040G-MD 一台设备**。

本仓库由 [naoki66/ImmortalWrt-for-Gemtek-brightspeed](https://github.com/naoki66/ImmortalWrt-for-Gemtek-brightspeed) 裁剪而来：上游同时维护 XR1710G、XG2010G、Nokia XG-040G-MD / XG-040G-TF / XG-040G-MF 等多套设备与子目标；本仓库删除了除 XG-040G-MD 之外的全部设备定义、设备树、种子配置与 CI 选项，只留下这一台设备的完整构建链路。

**文档基线**：裁剪自上游 `475b6b6` 快照。当前内核基线为 `6.18`（[`target/linux/generic/kernel-6.18`](target/linux/generic/kernel-6.18)）。

## 速览

| 设备 | 定位 | 种子配置 | 启用的 profile | 引导方式 |
|------|------|----------|----------------|----------|
| Nokia XG-040G-MD（UBI 布局） | XG(S)-PON 网关 | [`040.config`](040.config) | `nokia_xg-040g-md-ubi` | [naoki66/uboot-an758x](https://github.com/naoki66/uboot-an758x) |
| Nokia XG-040G-MD（原厂分区布局） | 同上，保留原厂 MTD 分区 | 同上（切换 profile） | `nokia_xg-040g-md` | 原厂 U-Boot |

> [!NOTE]
> 两种布局是**同一台设备**的两种刷写方式：`-ubi` 变体把除 bl2 之外的引导链放进 UBI 卷，产出一个 `sysupgrade.itb`；非 `-ubi` 变体保留原厂分区，额外产出 `factory-kernel.bin` / `factory-rootfs.bin`。两者 `SUPPORTED_DEVICES` 不同，**不能互刷**。

## 目录

[快速开始](#快速开始) · [硬件](#硬件) · [首次启动默认设置](#首次启动默认设置) · [构建与发布](#构建与发布) · [刷写与升级注意事项](#刷写与升级注意事项) · [致谢](#致谢) · [许可证](#许可证)

## 快速开始

**1. 构建镜像。** 见[构建与发布](#构建与发布)，产物为 `bin/targets/airoha/an7581/*-squashfs-sysupgrade.itb`。

**2. 刷写。** 已有 OpenWrt 系统时，在 LuCI 中打开「系统 → 备份/升级 → 刷写固件」并选择镜像。首次从原厂固件刷入、或切换到 UBI 布局时，请先阅读[刷写与升级注意事项](#刷写与升级注意事项)。

**3. 首次登录后立即修改凭据。** 默认 `root` 无密码。

## 硬件

| 项目 | Nokia XG-040G-MD |
|------|------------------|
| **定位** | XG(S)-PON 网关 |
| **SoC** | Airoha AN7581 / EN7581（4 核 Cortex-A53） |
| **内存** | 512 MiB，自适应魔改 1 GiB |
| **闪存** | 256 MiB SPI-NAND（`all_flash` 0x10000000） |
| **以太网** | 1×2.5G EN8811H + 3×1G 交换端口（lan2–lan4） |
| **光接入** | EN7572 xPON 前端 |
| **无线** | 无 |
| **USB** | 2 个 USB 端口 |
| **设备树** | [`an7581-nokia_xg-040g-md-ubi.dts`](target/linux/airoha/dts/an7581-nokia_xg-040g-md-ubi.dts) / [`an7581-nokia_xg-040g-md.dts`](target/linux/airoha/dts/an7581-nokia_xg-040g-md.dts) |
| **种子配置** | [`040.config`](040.config) |
| **镜像定义** | [`an7581.mk`](target/linux/airoha/image/an7581.mk) |

设备相关的运行时逻辑集中在 [`target/linux/airoha/an7581/base-files`](target/linux/airoha/an7581/base-files)：LED（`01_leds`）、网络（`02_network`）、PON 数据与光模块身份（[`03_pon_data`](target/linux/airoha/base-files/etc/board.d/03_pon_data)）、升级流程（[`platform.sh`](target/linux/airoha/an7581/base-files/lib/upgrade/platform.sh)）。

## 首次启动默认设置

| 项目 | 值 |
|------|-----|
| 管理地址 | `http://192.168.1.1` 或 `http://immortalwrt.lan` |
| 用户名 / 密码 | `root` / 无密码 |
| WAN | `pon0`（PON 侧） |
| LAN | `lan1 lan2 lan3 lan4`（`br-lan`） |
| 硬件加速 | 默认开启 flow offloading（软件 + 硬件） |

默认 IPv6 使用 SLAAC/EUI-64，关闭 DHCPv6/NDP 与 RA DNS/附加标志，减少国内网络环境下的兼容性问题。

> [!WARNING]
> 出厂凭据是公开信息。首次登录后请立即修改 root 密码；在暴露到公网前，也请检查防火墙与 SSH 设置。

## 构建与发布

### 种子配置

| 文件 | 目标 profile | 用途 |
|------|--------------|------|
| [`040.config`](040.config) | `DEVICE_nokia_xg-040g-md-ubi` | 唯一保留的种子配置（UBI 布局，512 MiB / 1 GiB 自适应） |

种子文件不会被 `make defconfig` 或 `make menuconfig` 改写，它只用于 `cp 040.config .config`。CI 的 `config_seed` 输入只提供 `040.config` 一项。

### 本地构建

```bash
git clone <本仓库地址> ImmortalWrt-for-Nokia-XG-040G-MD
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
> `make defconfig` 与 `make menuconfig` 只会改写 `.config`。如果执行过这两条命令，编译前请重新执行 `bash scripts/set-build-version.sh .config`，恢复 `CONFIG_VERSION_*`、`CONFIG_TARGET_HOSTNAME`、`CONFIG_EXTRA_IMAGE_NAME` 等构建信息，再运行 `make world`。

构建环境：GNU/Linux（推荐 Debian 11+），AMD64 架构，至少 4 GB RAM 与 25 GB 可用磁盘（并行构建建议更高配置）。依赖清单见 [OpenWrt 构建系统文档](https://openwrt.org/docs/guide-developer/build-system/install-buildsystem)。

### 产物文件名

| 布局 | sysupgrade 文件名 |
|------|-------------------|
| XG-040G-MD UBI 布局 | `immortalwrt-naoki66-YYYYMMDD-<repo-hash>-airoha-an7581-nokia_xg-040g-md-ubi-squashfs-sysupgrade.itb` |

## 刷写与升级注意事项

> [!WARNING]
> **UBI 布局升级**：`nokia_xg-040g-md-ubi` 镜像在升级前会校验 `fip`、`ubootenv`、`ubootenv2`、`bosa`、`ri` 等 UBI 基础卷是否存在且已写入内容，任一缺失即拒绝升级并提示从 U-Boot recovery 修复布局。引导请使用 [naoki66/uboot-an758x](https://github.com/naoki66/uboot-an758x) 的 `xg-040g-md` 目标。

> [!WARNING]
> **跨版本升级**：LuCI 的「保留配置」不会保留额外安装的软件包。升级前备份配置并记录已安装的软件包（`apk list --installed` 或 LuCI 已安装软件包列表），升级后需要重新安装未预装组件。请使用与新固件匹配的软件包，不要恢复旧固件的 `kmod-*` 内核模块。

## 致谢

### 上游固件

- [immortalwrt/immortalwrt](https://github.com/immortalwrt/immortalwrt) - ImmortalWrt 主项目
- [immortalwrt/luci](https://github.com/immortalwrt/luci) - LuCI Web 界面
- [immortalwrt/packages](https://github.com/immortalwrt/packages) - 社区软件包仓库
- [openwrt/routing](https://github.com/openwrt/routing) - OpenWrt 路由相关包

### 参考项目

- [naoki66/ImmortalWrt-for-Gemtek-brightspeed](https://github.com/naoki66/ImmortalWrt-for-Gemtek-brightspeed) - 本仓库的上游，提供 AN7581 平台与 Nokia XG-040G-MD 的原始移植
- [naoki66/uboot-an758x](https://github.com/naoki66/uboot-an758x) - Nokia XG-040G-MD 使用的 U-Boot / UBI 引导实现
- [pbs05/uboot-an758x](https://github.com/pbs05/uboot-an758x) - 整盘 UBI 引导方案的上游参考

### PON 驱动与用户态

- [pbs05/openwrt-pon-drivers](https://github.com/pbs05/openwrt-pon-drivers) - 早期 6.18 PON 驱动，后续分叉到 [naoki66/openwrt-pon-drivers](https://github.com/naoki66/openwrt-pon-drivers)
- [pbs05/openwrt-pon-userspace](https://github.com/pbs05/openwrt-pon-userspace) - 早期 6.18 PON 用户态，后续分叉到 [naoki66/OpenWrt_ONU_CONFIG](https://github.com/naoki66/OpenWrt_ONU_CONFIG)

### LuCI 应用来源

**[naoki66/luci-app-airoha](https://github.com/naoki66/luci-app-airoha)** 提供 `luci-app-airoha-npu`、`luci-app-airoha-fancontrol`、`luci-app-netmode` 等 Airoha 设备专属界面；具体预装范围以 [`040.config`](040.config) 为准。

## 许可证

[GPL-2.0-only](https://spdx.org/licenses/GPL-2.0-only.html)（继承 ImmortalWrt）。

## 赞赏

如果这个固件对你有帮助，可以请作者喝杯咖啡。

<img src="c6ea388c976395326514814f80d512d5.png" alt="微信赞赏码" width="300">
