# 上游同步现状与配方（2026-12）

本文把「上游同步」从口头建议变成可复现的工程配置。三件事：

1. **feed 已 pin**：`app_airoha` / `pon_drivers` / `onu_config` 三条 airoha 专用 feed
   固定到具体 commit，并由 `.github/scripts/check-feed-pins.sh` 校验。
2. **PON 驱动已真正分叉**，不是「简单落后」。任何一方都不是超集，直接换 feed URL
   会丢提交，必须合并两条线。
3. **NPU 补丁与上游的对应关系**逐条列出，并记录三条「不要动」的判断，避免后人误删
   或误信论坛说法。

所有事实均为 2026-12-05 在本机复验，复验命令与输出见各节「复验方式」。
**标 `需构建验证` / `需实机验证` 的项没有在本机验证过，不要当成已验证。**

---

## 0. 一页结论

| 项 | 状态 | 动作 |
|---|---|---|
| 三条 airoha feed 固定 commit | ✅ 已 pin | `check-feed-pins.sh` 守门 |
| 官方 feed（packages/luci/…） | ✅ 保持跟踪分支 | **不要 pin**（会让 sync-upstream 失效） |
| PON 驱动两条线 | ⚠️ 已分叉（4 vs 10 提交） | 需人工合并，见 §2/§3 |
| pbs05 的 `383e43f`（probe 期死锁） | ❌ 本仓库没有 | **P0**，见 §3.1 |
| `rx_stall` 恢复代码 | ❌ 两个仓库全历史都没有 | 见 §6，文档已改写 |
| `193-03` GDM3/GDM4 QoS 补丁 | ✅ 就是上游已接受的 v12 | 无需动作 |
| `924` mailbox DMA 补丁 | ⚠️ 落后上游 4 个修订，且上游未合入 | 观察，不追 |
| `928-01/928-02` NPU DMA pool | ⚠️ 对应上游 RFC 的 2/3 个补丁 | 等 RFC 转正，见 §4.2 |
| `929` RX ring refill | ✅ 本仓库独有，上游没有 | 保留，见 §5 |
| 7583 相关补丁 | ✅ 不要删 | 见 §7.1 |
| 「关掉 &npu 回收 137 MiB」 | ❌ 论坛误判 | 见 §7.2 |

---

## 1. feed pin

### 1.1 现状

```
src-git app_airoha  https://github.com/naoki66/luci-app-airoha.git^9263b4a64c5a76e51e9cafc88b5df432feec5ed4
src-git pon_drivers https://github.com/naoki66/openwrt-pon-drivers.git^e19bde08ac3f3218a783f22165d9a5ded06046d2
src-git onu_config  https://github.com/naoki66/OpenWrt_ONU_CONFIG.git^3cb13560459f1d51136dac662baa1f399028b2b4
```

复验方式：

```sh
git ls-remote --heads https://github.com/naoki66/luci-app-airoha.git
git ls-remote --heads https://github.com/naoki66/openwrt-pon-drivers.git
git ls-remote --heads https://github.com/naoki66/OpenWrt_ONU_CONFIG.git
```

实测输出（2026-12-05）：

```
9263b4a64c5a76e51e9cafc88b5df432feec5ed4	refs/heads/main   # luci-app-airoha
e19bde08ac3f3218a783f22165d9a5ded06046d2	refs/heads/main   # openwrt-pon-drivers
3cb13560459f1d51136dac662baa1f399028b2b4	refs/heads/main   # OpenWrt_ONU_CONFIG
```

### 1.2 为什么用 `^` 而不是 `;`

`scripts/feeds` 对 source spec 做了两次切分：

```perl
my ($base_branch, $branch) = split(/;/, $src, 2);   # URL;branch
my ($base_commit, $commit) = split(/\^/, $src, 2);  # URL^commit
```

所以 `URL;<sha>` 会被当成「名叫这个 sha 的分支」，落到
`git clone --depth 1 --branch <sha>`，必然失败。本机实测：

```
$ git clone --depth 1 --branch 3e93665b8692e1389368bf7b1747294c2a8cf39e file:///tmp/gittest/src out1
致命错误：远程分支 3e93665b8692e1389368bf7b1747294c2a8cf39e 在上游 origin 未找到

$ git clone --depth 1 file:///tmp/gittest/src out2 && cd out2 &&
  git fetch --depth=1 origin 3e93665b8692e1389368bf7b1747294c2a8cf39e &&
  git checkout 3e93665b8692e1389368bf7b1747294c2a8cf39e
checked out 3e93665b8692e1389368bf7b1747294c2a8cf39e     # ← '^' 走的正是这条
```

用 `^` 还有一个附带好处：pin 过的 feed 在 `./scripts/feeds update` 时会被**跳过**
（源码注释：*in case git hash has been provided don't update the feed*），
这正是可复现构建想要的语义。

### 1.3 为什么官方 feed 不 pin

`.github/workflows/sync-upstream.yml` 会定期把 `immortalwrt/immortalwrt` 合进本树。
如果 packages / luci / routing / telephony / argon 也 pin 死，合并后构建出的仍是
合并前的软件包集合——合并流程等于白做。`check-feed-pins.sh` 会反向检查这一点：
官方 feed 一旦出现 `^` 直接 FAIL。

### 1.4 升级 pin 的步骤

```sh
# 1) 看会进来什么
git ls-remote --heads https://github.com/naoki66/openwrt-pon-drivers.git
git clone https://github.com/naoki66/openwrt-pon-drivers.git /tmp/pon
git -C /tmp/pon log --oneline e19bde0..<新 sha>

# 2) 改 feeds.conf.default 里的 sha

# 3) 校验
bash .github/scripts/check-feed-pins.sh

# 4) 刷新 checkout（pin 的 feed 不会被 feeds update 自动更新，必须先删）
rm -rf feeds/pon_drivers feeds/pon_drivers.index feeds/pon_drivers.targetindex
./scripts/feeds update pon_drivers
./scripts/feeds install -a -p pon_drivers

# 5) 构建 + 实机验证（需构建验证 / 需实机验证）
```

---

## 2. PON 驱动：两条线已分叉

### 2.1 分叉图

```
                         53743cb  2026-09-23  Initial import of OpenWrt PON drivers
                            │
                         db7a8ea  2026-09-26  airoha-xpon: defer data paths until PLOAM assigns their Alloc-IDs
                            │
   ┌────────────────────────┴────────────────────────┐
   │  e5194d2  2026-09-26  Merge PR #2 (nyacat/airoha-xpon-defer-data-paths)
   │  ↑ 共同祖先 / merge base（两条线最后共同提交）
   │
   ├── naoki66/openwrt-pon-drivers  main = e19bde0  (2026-10-12)  airoha-xpon PKG_RELEASE=68
   │     e19bde0  report the seven G.987.3 ONU states, including POPUP and O7
   │     6fe5886  Merge PR #1 (liuyuf78fk/mydev)
   │     3e581b6  fix potential deadlock in PLOAMd IRQ handling
   │     6bf6bb6  propagate AES key-switch timeout error
   │
   └── pbs05/openwrt-pon-drivers    main = 47ad313  (2026-11-16)  airoha-xpon PKG_RELEASE=70
         47ad313  simplify EPON TX recovery diagnostics
         801c16b  Merge PR #12 (xiaoshao9704/codex/epon-reprepare-tx)
         0d4fca1  tests: assert EPON recovery through production worker and MAC functions
         e81133b  re-prepare an unprepared frontend before arming EPON TX
         2789b97  bump package releases                      ← r69/r70 在这里
         6e3a978  Merge PR #11 (DE3PDARKFANTASY/epon-coldstart-recovery)
         a24ef29  recover a wedged EPON burst path
         33e02a3  airoha-pon-frontends: report EN7572 TX readiness and allow a reload
         2f24839  Merge PR #9 (EngineerLuo/main)
         383e43f  use netif_tx_stop_all_queues() instead of netif_tx_disable()   ← 关键
```

- naoki66 独有 **4** 个提交，pbs05 独有 **10** 个提交。
- **任何一方都不是超集。** 把 feed URL 从 naoki66 换成 pbs05 会丢 naoki66 的 4 个；
  留在 naoki66 则缺 pbs05 的 10 个（含 `383e43f`）。
- 注意：任务简报里写的「共同祖先 53743cb / db7a8ea」不够精确。这两个确实是共同祖先，
  但**分叉点（merge base）是 `e5194d2`**，即把 `db7a8ea` 合进来的那个 merge commit。

复验方式：

```sh
git clone https://github.com/naoki66/openwrt-pon-drivers.git /tmp/ponv/naoki66
git clone https://github.com/pbs05/openwrt-pon-drivers.git /tmp/ponv/pbs05
cd /tmp/ponv/naoki66 && git remote add pbs05 /tmp/ponv/pbs05 && git fetch -q pbs05
git merge-base main pbs05/main                              # e5194d2...
git log --oneline main ^pbs05/main                          # 4 条
git log --oneline pbs05/main ^main                           # 10 条
grep -n PKG_RELEASE airoha-xpon/Makefile                     # 68
grep -n PKG_RELEASE /tmp/ponv/pbs05/airoha-xpon/Makefile     # 70
```

### 2.2 `383e43f` 为什么是 P0

提交说明原文（节选）：

> `airoha_xpon_set_data_path_link()` is called from `airoha_xpon_probe()` in
> deferred probe context. `netif_tx_disable()` acquires `tx_global_lock` and
> per-queue `_xmit_lock`, which can deadlock and **permanently block
> `deferred_probe_work`, preventing netifd from starting**.

后果不是「网口慢」，而是**开机后所有网口都不存在**——netifd 起不来，整机不可用。
naoki66 的 r68 没有这个修复。

---

## 3. 合并配方

原则：**两个上游仓库都只读**。所有合并发生在自己 fork 的分支上，本仓库只改 pin。

### 3.1 正向：把 pbs05 的修复搬进 naoki66 线（P0）

```sh
git clone https://github.com/naoki66/openwrt-pon-drivers.git pon
cd pon
git remote add pbs05 https://github.com/pbs05/openwrt-pon-drivers.git
git fetch pbs05 main
git checkout -b sync/pbs05-2026-11 main

# 只挑需要的提交，-x 记录来源，便于日后审计
git cherry-pick -x 383e43f     # probe 期死锁（P0，必须先做）
git cherry-pick -x 33e02a3     # EN7572 TX readiness + reload
git cherry-pick -x a24ef29     # 卡死的 EPON burst 路径
git cherry-pick -x e81133b     # 未 prepare 的 frontend 先 re-prepare
git cherry-pick -x 0d4fca1     # EPON 恢复测试

# PKG_RELEASE 必须单调递增；2789b97 已经把 pbs05 抬到 70，这里取 71
sed -i 's/^PKG_RELEASE:=.*/PKG_RELEASE:=71/' airoha-xpon/Makefile
git commit -am "airoha-xpon: bump PKG_RELEASE after forward-porting pbs05 fixes"
```

推送 fork → 更新 `feeds.conf.default` 的 `pon_drivers` pin → 跑
`check-feed-pins.sh` → 构建 → 实机验证。

### 3.2 反向：把 naoki66 的 4 个提交搬进 pbs05 线

```sh
git checkout -b sync/naoki66-2026-10 <pbs05 main>
git cherry-pick -x e19bde0 6fe5886 3e581b6 6bf6bb6
sed -i 's/^PKG_RELEASE:=.*/PKG_RELEASE:=71/' airoha-xpon/Makefile
```

**两条线各做一次，然后决定以哪条为基线。** 若两边都推进，PKG_RELEASE 取
`max(两条线) + 1`，不要各自从自己的数字往上加——否则两个 feed 会撞在同一个版本号上，
而 `scripts/apply-feed-patches.sh` 对 `PKG_RELEASE` 的补丁冲突会直接阻断构建
（本仓库历史上就踩过：同一处 `PKG_RELEASE` 被 r2→r3→r4 两个补丁先后修改，
正向应用和反向检查都失败）。

### 3.3 PKG_RELEASE 规则

| 场景 | 动作 |
|---|---|
| 只搬上游提交、没改包内文件 | 仍需 bump（内容变了，版本号必须变） |
| 两边都 bump 过 | 取 `max + 1`，不要复用任一侧的数字 |
| 回滚 pin | **不**下调 PKG_RELEASE；用回旧的 pin（旧版本号本来就小） |

### 3.4 回滚验证

任何 pin 变更都要能回到原状，且能证明回去了：

```sh
# 变更前：记录基线
git -C feeds/pon_drivers rev-parse HEAD          # e19bde0...
grep -h 'DISTRIB_REVISION\|PKG_RELEASE' bin/targets/airoha/an7581/version.buildinfo 2>/dev/null

# 回滚：把 feeds.conf.default 的 pin 改回旧 sha
rm -rf feeds/pon_drivers feeds/pon_drivers.index feeds/pon_drivers.targetindex
./scripts/feeds update pon_drivers && ./scripts/feeds install -a -p pon_drivers
git -C feeds/pon_drivers rev-parse HEAD          # 必须等于旧 sha

# 重新构建并对比行为（需构建验证）
```

判定标准：`git -C feeds/<name> rev-parse HEAD` 必须**逐字符等于** pin 的 sha。
pin 语义是 detached checkout，所以这一步是可靠的。

---

## 4. NPU 补丁 vs 上游

### 4.1 本地补丁版本分布

`target/linux/airoha/patches-6.18/` 共 198 个补丁，文件名里的 `vX.Y` 是**目标内核
版本**（不是补丁系列 revision）：

| 标签 | 数量 |
|---|---|
| 无标签 | 101 |
| v6.19 | 21 |
| v7.0 | 6 |
| v7.1 | 13 |
| v7.2 | 37 |
| v7.3 | 19 |
| v7.4 | 1 |

```sh
cd target/linux/airoha/patches-6.18
for f in *; do
	v=$(echo "$f" | grep -oE 'v[0-9]+\.[0-9]+' | head -1)
	echo "${v:-NOTAG}"
done | sort | uniq -c
```

### 4.2 逐条对照

| 本地 | 内容 | 上游状态（patchwork netdevbpf） | 判定 |
|---|---|---|---|
| `193-03-v7.2-…defer-GDM3-GDM4-WAN-mode…` | GDM3/GDM4 WAN 模式与 GDM2 loopback 延后到 QoS offload | **net-next v12，2026-07-25，state=accepted，commit_ref=`78a35725e533eef0afe83f6f96cffd69be9eaac7`** | ✅ **本地就是已接受的 v12**，无需动作 |
| `924-net-airoha-npu-use-coherent-mailbox-dma` | mailbox 走 coherent DMA | 同名系列 v1(08-05)…**v6(2026-08-09, changes-requested)**；后续改名 v7「use aligned streaming DMA…」(08-14) → v8/v9/**v10「use cacheline-sized buffers for mailbox DMA」(2026-08-20, changes-requested)**。全部未合入 | ⚠️ 本地=上游 v6。上游仍在改且未合入，**不追**，等合入 |
| `928-01-net-airoha-npu-attach-coherent-pool` | NPU window 内挂 coherent pool | RFC net-next 系列 **1192706**「keep NPU-shared DMA buffers in the NPU window」v1 2026-10-24 的 **[2/3]**，state=rfc，commit_ref=None | ⚠️ 等 RFC 转正 |
| `928-02-dt-bindings-…-npu-dma-pool` | dt-bindings 增加 DMA pool 区域 | 同一 RFC 的 **[1/3]**，state=rfc | ⚠️ 等 RFC 转正 |
| —（本地没有） | `net: airoha: npu: use coherent memory for mailbox messages` | 同一 RFC 的 **[3/3]**，state=rfc | 本地缺这一片 |

**关键澄清**：任务简报把 `193-03` 的 `v7.2` 与上游 `v12` 对比，其实是把
「目标内核版本」和「补丁系列 revision」当成了同一维度。`193-03` 的内容
**就是**上游已接受的 v12 提交本身——证据是补丁首行：

```
From 78a35725e533eef0afe83f6f96cffd69be9eaac7 Mon Sep 17 00:00:00 2001
```

与 patchwork 上 v12 的 `commit_ref` 完全一致。所以这条**不需要任何动作**。

**928-01 vs RFC [2/3] 是否同源**：逐行比对过新增内容，结论是同源。两边都改
`drivers/net/ethernet/airoha/airoha_npu.c`，都新增 `airoha_npu_rmem_release()`，
都在 probe 里加 `of_reserved_mem_device_init_by_name(dev, dev->of_node, "dma")` +
`devm_add_action_or_reset()`；只有行号偏移不同（RFC 的 hunk 在 693/776 行，
本地在 717/800 行），因为本地树多打了其他补丁。所以「RFC 是否取代 PR 版本」的
答案是：**是同一份工作的 RFC 形态，且 RFC 多一片 [3/3]**。RFC 还是 RFC，
没有可追踪的 stable commit，因此现在不动。

**未复验**：`openwrt/openwrt` PR #25928 的合并状态——GitHub API 返回 403
（限流），只能用本地补丁头里的
`Upstream-Status: Submitted [PR head 23d295c6cb760da37e958aec725024bd3f25f527]`
作为间接证据。

---

## 5. 本仓库领先上游的项

| 项 | 说明 |
|---|---|
| `929-net-airoha-refill-RX-rings-with-no-host-descriptors.patch` | QDMA 的 `RX_NO_CPU_DSCP` 只被清状态、没有唤醒 NAPI，ring 空掉后永远收不到包，PON MBI RX FIFO 一直溢出（`fifo=0x180, int=0x8000`）。本仓库把该事件当作 NAPI wakeup 处理。**ponwrt 两个仓库都没有这个补丁**，是根因修复，不是 workaround。 |
| `980-revert-fraglist-gro-by-default.patch` | 上游 OpenWrt 的 `hack-6.18/600-net-enable-fraglist-GRO-by-default.patch` 仍默认打开 fraglist GRO，组播转发路径 `ipmr_prepare_xmit()` 会静默丢包（IPTV 受影响，单播正常）。上游未修，本补丁必须长期保留；`scripts/check-repo-consistency.sh` 有存在性断言。 |
| PON 用户态兜底 `files/usr/sbin/pon-link-watchdog` | 区分「WAN 断了」和「下行接收路径卡死」，只重载 PON MAC。上游无对应实现。 |

---

## 6. 上游领先本仓库的项

| 项 | 严重度 | 动作 |
|---|---|---|
| pbs05 `383e43f` probe 期死锁 → netifd 起不来 | **P0** | 见 §3.1，必须搬 |
| pbs05 `33e02a3` / `a24ef29` / `e81133b` / `0d4fca1` / `47ad313` | P1 | 随 §3.1 一起搬 |
| pbs05 `2789b97`（r70） | P2 | 随合并自然带上，注意 PKG_RELEASE 取 max+1 |
| NPU RFC [3/3]「use coherent memory for mailbox messages」 | P2 | 等 RFC 转正 |
| NPU mailbox 系列 v7–v10 | P3 | 上游反复改且未合入，**不追** |
| `6.18.60` 冷启动 lan1 RX 死链（ponwrt #131，6.18.55 不复现） | P0（需实机验证） | 本仓库基线正是 6.18.60，**需实机验证**，无法在本机复现 |
| MBI RX overrun（ponwrt #135/#129/#50/#49 均 open） | P1 | `929` 已覆盖根因的一半；#49 的 MAC epoch reset 补丁未合入，需上游 |

---

## 7. 明确「不要做」的三件事

### 7.1 不要删 7583 相关补丁

`102-03`、`202-24`/`202-25`、`206`、`602-04`、`607-01`/`607-02` 看起来像「为另一个
SoC 打的补丁」，但它们是**同族 SoC 的通用驱动代码**：`AN7581` 与 `EN7583` 共用
`airoha` 这套 net/npu/phy 驱动。删掉可能破坏 7581 的编译，也会断掉未来复用。

判定依据：这些补丁改的是 `drivers/net/ethernet/airoha/` 下的通用路径（PPE/NPU/PHY），
不是 `arch/arm64/boot/dts/` 里某个具体板子的节点。

### 7.2 不要相信「关掉 `&npu` 能回收 137 MiB」

论坛说法是错的，两条理由：

1. **那部分内存本来就不存在**。本仓库 MD 的 dts 链是
   `an7581-nokia_xg-040g-md.dts` → `an7581-nokia_xg-040g-md-common.dtsi` →
   `an7581.dtsi` + `an758x-nokia_xg-040g-common.dtsi`（+ stock-parts / ubi-parts），
   **从未包含 `npu-wlan.dtsi`**。`grep -rn npu-wlan target/linux/airoha/` 无任何命中，
   所以没有「关掉就能省」的 WLAN 保留区。
2. **`&npu` 必须 okay**。`an758x-nokia_xg-040g-common.dtsi` 里
   `&npu { status = "okay"; };`——关掉它会切断 PPE offload，硬件加速整体失效。

`an7581.dtsi` 里真实存在的保留区是 `npu_binary@84000000` 与
`npu_dma: dma-pool@84a00000`（16 MiB，`no-map`，2 MiB 对齐），
并通过 `memory-region-names = "firmware", "dma"` 挂在 npu 节点上。
这些是 NPU 固件和 NPU 共享 DMA 缓冲，**不是可回收的余量**。

---

## 8. 验证状态

| 已验证（本机可复现） | 方式 |
|---|---|
| 三条 feed 的 main sha | `git ls-remote --heads` |
| PON 两仓库分叉结构、提交归属、PKG_RELEASE | 本地 clone + `git log` / `merge-base` |
| `rx_stall` 在两个仓库全历史都不存在 | `git log --all -S"rx_stall"`（两边均 0 命中） |
| 本地补丁版本分布 | 文件名统计 |
| `193-03` == 上游 accepted v12 | 补丁首行 sha 与 patchwork `commit_ref` 比对 |
| `928-01` == RFC [2/3] | 新增 hunk 逐行比对 |
| NPU 上游各系列的 revision/state | patchwork.kernel.org REST API（project 399） |
| `npu-wlan` 不在 dts 链、`&npu` 为 okay | `grep` + dts include 链 |

| **需构建验证** | 原因 |
|---|---|
| 合并后的 PON 驱动能编过、`airoha-xpon.ko` 正常链接 | 本机无工具链 |
| PKG_RELEASE 变更不会与 `patches/feeds/*` 冲突 | 需跑 `apply-feed-patches.sh` |
| pin 变更后 `./scripts/feeds update` 能取到正确 checkout | 需真实 feeds 环境 |

| **需实机验证** | 原因 |
|---|---|
| `383e43f` 是否真的解决冷启动 netifd 起不来 | 需要重启设备复现 |
| `6.18.60` 冷启动 lan1 RX 死链（ponwrt #131） | 需实机冷启动 |
| MBI overrun 在合并后是否仍在（`int=0x8000 fifo=0x180`） | 需实机流量压力 |
| 硬件看门狗超时值 | 原厂 `/sys/class/watchdog/` 不存在，不可读 |

---

## 9. 本文件修正过的错误说法

记在这里，避免后人重新引入：

1. ❌「RX stall 修复已推到 pon_drivers main，包版本 r68→r69」
   → 两个仓库全历史没有 `rx_stall`；naoki66 是 r68、pbs05 是 r70，**不存在 r69**。
   见 `docs/pon-rx-stall-recovery-20261108.md` 的修正。
2. ❌「naoki66 只是落后 pbs05 10 个提交」
   → 是分叉：naoki66 另有 4 个 pbs05 没有的提交，换 URL 会丢。
3. ❌「共同祖先是 53743cb / db7a8ea」
   → 二者是共同祖先，但 merge base 是 `e5194d2`。
4. ❌「本地 193-03 标 v7.2，比上游 v12 旧」
   → `v7.2` 是目标内核版本标签；本地内容就是上游已接受的 v12 提交
   `78a35725e533…`。
5. ❌「上游 mailbox DMA 最新是 v10 2026-09-30」
   → v10 是 **2026-08-20**，state=changes-requested。
6. ❌「`airoha-pon-daemons` 已升到 r3/r4」
   → 实际 `PKG_RELEASE:=2`（见 §10）。
7. ❌「`feeds/pon_drivers/tests/check-rx-stall.sh`」
   → 两个仓库都没有这个文件（naoki66 无 `tests/`，pbs05 只有
   `tests/pon-recovery/` 与 `tests/test_pon_recovery.py`）。

---

## 10. onu_config 当前状态（顺带核对）

`naoki66/OpenWrt_ONU_CONFIG` main = `3cb1356`（2026-10-22），
`airoha-pon-daemons/Makefile` 的 `PKG_RELEASE:=2`。

代码侧确认存在：`airoha-pon-daemons/src/src/omci/backend.rs` 有
`ALLOC_ID_RECHECK_INTERVAL: Duration = Duration::from_secs(1)`，
`oam/mod.rs` 有 `service_ready` 的发布与核对逻辑——与旧文档描述的「每秒核对一次」
方向一致。但**旧文档声称的 r3/r4 版本号不存在**，逐条行为断言也未逐条复验。
