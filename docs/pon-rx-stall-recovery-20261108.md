# XG-PON RX 停滞：现场记录与状态更正（2026-11-08 记录，2026-12-05 更正）

> **本文已更正。** 2026-11-08 的版本声称「RX stall 恢复修复已推送到两个私有
> feed 的 `main`，`airoha-xpon` 包版本从 r68 升到 r69」。这个声明是**错的**，
> 见 §2。当前构建出的固件**不包含**该文档所描述的内核侧 RX stall 恢复。
> 原文档的现场日志观察（§1）仍然有效，保留下来；被推翻的部分逐条更正。

## 1. 仍然有效的现场记录

日志 `完整日志.txt` 在 16:53:18 和 17:24:16 附近出现
`int=0x8000 fifo=0x180`，随后 PPP LCP 心跳失联、PPPoE PADO 超时。
用户态 watchdog 检测时 ONU 仍处于 O5；重载 xPON 后 PPPoE 恢复。

这组现象是真实的，并且与本仓库的 `929-net-airoha-refill-RX-rings-with-no-host-descriptors.patch`
所描述的根因一致：QDMA 的 `RX_NO_CPU_DSCP` 中断只被清状态、从未唤醒 NAPI，
于是被失败补充掏空的 RX ring 再也不收包，PON MAC 的 MBI RX FIFO 在后面持续
溢出（`fifo=0x180, int=0x8000`）。FIFO 最初为何溢出仍需真机结合 QDMA 队列状态
和流量压力继续验证。

## 2. 更正：内核侧 `rx_stall` 恢复从未存在

原文档用整节篇幅描述 `airoha_xpon_xgpon_rx_stall()` 的状态机（清空
`rx_stall_pending`、更新 `rx_stall_since`、30 秒计时被 IRQ 风暴不断重启等），
并称该修复已推送、包版本 r68→r69。实测结论：

| 声明 | 实测 | 复验方式 |
|---|---|---|
| 两个驱动仓库含 `rx_stall` 代码 | **全历史都没有** | `git log --all -S"rx_stall"` 在 `naoki66/openwrt-pon-drivers` 与 `pbs05/openwrt-pon-drivers` 均为 **0 命中** |
| 工作树里有该函数 | 没有 | `grep -ril "rx_stall"` 两仓库无命中 |
| `airoha-xpon` 版本 r68→r69 | naoki66 `PKG_RELEASE:=68`，pbs05 `:=70`，**不存在 r69** | `grep -n PKG_RELEASE airoha-xpon/Makefile` |
| 有 `tests/check-rx-stall.sh` 驱动测试 | **不存在** | naoki66 无 `tests/` 目录；pbs05 只有 `tests/pon-recovery/` 与 `tests/test_pon_recovery.py` |

复验命令：

```sh
git clone https://github.com/naoki66/openwrt-pon-drivers.git /tmp/ponv/naoki66
git clone https://github.com/pbs05/openwrt-pon-drivers.git /tmp/ponv/pbs05
git -C /tmp/ponv/naoki66 log --all --oneline -S"rx_stall"    # 空
git -C /tmp/ponv/pbs05  log --all --oneline -S"rx_stall"     # 空
grep -n PKG_RELEASE /tmp/ponv/naoki66/airoha-xpon/Makefile   # 68
grep -n PKG_RELEASE /tmp/ponv/pbs05/airoha-xpon/Makefile     # 70
ls /tmp/ponv/naoki66/tests 2>/dev/null                       # 不存在
ls /tmp/ponv/pbs05/tests                                    # pon-recovery test_pon_recovery.py
```

**因此：当前构建出的固件不包含本文旧版描述的「内核侧 RX stall 自动恢复」。**
若曾据此认为该问题已解决，需要重新评估——实际生效的只有：

- 本仓库的 `929` 补丁（修 ring 补充的根因，见 §1）；
- 用户态兜底 `files/usr/sbin/pon-link-watchdog`（见 §3）。

两者都不是旧文档描述的那个状态机修复。

## 3. 用户态兜底（仍然有效）

`files/usr/sbin/pon-link-watchdog` 优先检查 `pppoe`，并要求协议为 PPPoE。
当前 ONU 上网页面的 `internet-apply` 实际生成为 `network.wan`，因此没有
`pppoe` 拨号接口时，仅允许回退到带 `luci_wanup=1` 标记的 PPPoE `wan`。
这不会把普通以太网 WAN 当作 PON 会话。桥接配置没有本机 PPPoE 会话时，
清除故障计时并跳过用户态检测。

同时包含：

- 用 JSON 字段读取接口 up 状态，兼容紧凑 JSON。
- 在 10 秒采样后再次确认 PPPoE 仍未恢复，且没有切换为桥接。
- 用进程锁避免恢复过程超过 cron 间隔时重叠执行。
- O5 或 service_ready 等待超时后重新 ifup PPPoE，让后续自动重连继续工作。
- 仅在「WAN 持续 down + O5 + 上下行都不动 + 有 MBI overrun」同时成立时重载 PON MAC，
  避免把普通断网当成接收路径卡死。

主机侧回归检查 `scripts/check-pon-link-watchdog.sh` 覆盖 13 个场景
（PPPoE/桥接判定、持久窗口、采样期间恢复、锁独占等）。

## 4. 更正：onu_config 的版本号

原文档称 `onu_config` 的 daemon 包「从 r2 升到 r3，后续修正 MSK name 的
ONU/OLT challenge 顺序后升到 r4」。实测 `naoki66/OpenWrt_ONU_CONFIG` main
（`3cb1356`，2026-10-22）中 `airoha-pon-daemons/Makefile` 的
`PKG_RELEASE:=2`——**没有 r3/r4**。

代码侧确认存在的部分：`airoha-pon-daemons/src/src/omci/backend.rs` 有
`ALLOC_ID_RECHECK_INTERVAL: Duration = Duration::from_secs(1)`，
`oam/mod.rs` 有 `service_ready` 的发布与核对逻辑，与「每秒核对一次」的方向一致。
但原文档对 OMCI/OAM 恢复行为的逐条断言**未逐条复验**，不能当作已验证结论。

## 5. 本固件仓库内的补丁与 feed 关系

本固件仓库**没有** `patches/feeds/` 下针对 pon/onu 的补丁
（`find patches -type f | grep -iE 'pon|onu'` 无命中），
与「已移除重复 feed 补丁」的说法一致。

`git pull` 只更新固件主仓库；`feeds/onu_config` 和 `feeds/pon_drivers` 是独立
checkout，不会随之更新。自本次 pin 生效后，两条 feed 由
`feeds.conf.default` 里的 commit sha 决定（见 `docs/upstream-sync-2026-12.md`），
`./scripts/feeds update` 会跳过已 pin 的 feed，因此升级 pin 时必须先删除旧
checkout：

```sh
rm -rf feeds/pon_drivers feeds/pon_drivers.index feeds/pon_drivers.targetindex
./scripts/feeds update pon_drivers
./scripts/feeds install -a -p pon_drivers
```

固件专用的 `files/usr/sbin/pon-link-watchdog`、检查脚本和本文继续留在固件仓库。

## 6. 验证状态

已验证（本机可复现）：

- 两个 PON 仓库全历史无 `rx_stall`；`PKG_RELEASE` 分别为 68 / 70；无 r69；
  无 `tests/check-rx-stall.sh`。
- `onu_config` 的 daemon `PKG_RELEASE:=2`。

**需构建验证**：合并 pbs05 提交后驱动能否编过、`airoha-xpon.ko` 能否正常链接
（本机无工具链）。

**需实机验证**：`int=0x8000 fifo=0x180` 在应用 `929` 后是否仍出现；
`383e43f`（probe 期死锁）是否真的解决冷启动 netifd 起不来；
6.18.60 冷启动 lan1 RX 死链（ponwrt #131）。旧文档里「在 WSL Ubuntu 中运行
`sh feeds/pon_drivers/tests/check-rx-stall.sh`」这一步**无法执行**，因为该文件不存在。

真机验收应检查：桥接下用户态 watchdog 静默、内核仍能恢复 RX stall；
本机拨号正常时清除 `/tmp/pon-link-watchdog.down`；复现 overrun 后约 30 秒出现
`without downstream progress ... resetting the MAC epoch`，并恢复业务。
`Key_Control error=-110` 和 nlbwmon netlink 缓冲不足属于独立待查项。

## 7. 后续动作

1. **P0**：把 pbs05 的 `383e43f` 等提交合并进 `pon_drivers` 线，再升 pin
   （配方见 `docs/upstream-sync-2026-12.md` §3）。
2. 合并后确认 `929` 仍在补丁集中。它改的是树内内核驱动
   `drivers/net/ethernet/airoha/airoha_eth.c`，而 pbs05 那 10 个提交只动 feed 包
   （`airoha-xpon/`、`airoha-pon-frontends/`、`tests/`），**两边文件零重叠**
   （`git -C pbs05 diff --name-only e5194d2 main` 核对），因此不会互相冲突。
3. 若确实需要内核侧 RX stall 状态机，那是一项**尚不存在**的新工作，需要重新
   设计并在实机上验证，不能引用本文旧版当作已完成。
