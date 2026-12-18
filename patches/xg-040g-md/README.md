# XG-040G-MD / AN7581 patch overlay

The firmware base is official ImmortalWrt master, pinned in `upstream.lock`. This overlay carries only selected PON and EN7581 patches that are absent from that base; it is not a copy of the complete PonWrt Airoha patch directory.

## PON hardware path

The following patches are vendored from the pinned [pbs05/ponwrt](https://github.com/pbs05/ponwrt) reference snapshot `f6977f2947eb355b106470354feae3d14868fbdd`:

- `202-28`: separates the Nokia XG-040G-MD active-high GPIO38 TX_DISABLE line from the global PON pin group so the EN7572 frontend can own it.
- `608`: adds the AN7581/AN7583 PON PCS line modes and receiver lifecycle.
- `922`: adds the AN7581 PON GDM2 data path, GEM/T-CONT/LLID classification, OMCI/OAM control netdevs and shared-QDMA APIs consumed by the PON driver feed.
- `925`: carries GEM and T-CONT/LLID metadata into PPE flow entries; flows whose P-bit cannot be determined safely remain in software. It layers over the pinned `191` + `915-02` QoS sequence: `dsfield` remains a separate FOE DSCP metadata input, while the shared skb priority is passed independently to `AIROHA_FOE_QID` without replacing PON bearer fields.
- `926`: bounds the Airoha NPU mailbox wait and reports timeouts.
- `927`: selects the correct NBQ for PPE egress on external SerDes ports, including GDM4.

The DTS helper adds the EN7572 frontend node, TX_DISABLE GPIO, XPON MAC / GDM2 data path and read-only NVMEM cells for the existing `bosa` and `ri` UBI volumes. It deliberately preserves the official ImmortalWrt memory range, SPI-NAND ECC settings, UBI offsets, EN8811H PHY wiring and boot artifact definitions.

## EN7581 PPE / Ethernet path

- `928`: exposes writable L2B/L3 PPE bind-rate thresholds through debugfs for runtime tuning; `xg040md-ppe-bind-rate.sh` provides a guarded runtime interface.
- `930`: preserves the native AN7581 L2B ingress key layout rather than interpreting it using the software bridge template.
- `931`: fixes AN7581 IPv6 PPPoE PPE flow-offload state, PPPoE session-ID preservation and VLAN/PPPoE frame headroom.
- `932`: resolves bridge-master egress to a physical slave using the lockless forwarding-path API and explicit device references.
- `933`: on EN7581 only, clears PSE TDMA shared-buffer-disable bit 23 in `REG_FE_PSE_FC_CFG`. This remains a narrowly gated robustness candidate; the reference trigger involved bursty Wi-Fi NPU RX and is not the XG-040G-MD wired-only workload.


## Selected sync from wuziwei/ponwrt-ZN504-HG5585F

The following targeted fixes are imported from the reference tree. They are applied after the official ImmortalWrt Linux 6.18 patch series and are not a wholesale board configuration sync.

The pinned official ImmortalWrt `310-10-net-airoha-add-phylink-support.patch` already disconnects phylink in `airoha_dev_stop()` and moves MIB reads onto the shared `port->lock`. Reference patches `310-11` and `310-12` duplicate changes whose original contexts have already been consumed by `310-10`; they are deliberately excluded to avoid patch-application conflicts.
- `941-01`: exposes cached NPU firmware version and initialized core count as read-only sysfs attributes. The LuCI patcher consumes these attributes; firmware-file parsing remains a fallback and watchdog IRQ count is displayed separately.
- `941-02`: decodes IPv6 PPE `src_mac_hi` as SMAC selector / PPPoE SID metadata instead of fabricating an Ethernet source MAC. It depends on metadata definitions added by `931`.
- `947` LAN and WAN: initialize separate AN7581 QDMA0/QDMA1 SRAM congestion profiles, only when the corresponding 16K descriptor-pool mode is detected. If the mode differs, the helpers leave the registers unchanged.
- `951-01` and `951-02`: preserve IPv4 TTL / IPv6 hop-limit for bridge fastpath flows in software and PPE, while routed flows retain normal TTL decrement semantics.
- `995`: orders mailbox payload and control writes before the NPU doorbell and uses DMA read/write barriers around the coherent response handoff.
- `997`: adds the single inline priority policy in `include/net/skb_qos_priority.h` and carries its result with each netfilter flowtable entry into both directional `flow_rule` objects before asynchronous offload work. A nonzero `skb->priority` wins; zero falls back to IPv4/IPv6 DS-field precedence. Since PPE captures the first packet's value for the flow, the classification must be stable in both directions; flows whose DS field changes during their lifetime should remain on the software path.
- `998`: makes the Airoha CPU queue selector and PPE FOE builder call/use that same inline priority policy. It feeds the captured value to `AIROHA_FOE_QID` only; QDMA engine selection, PON T-CONT/LLID channel, NBQ and GEM metadata remain unchanged.
- `996`: adds read-only `/sys/kernel/debug/qdma/qdma0|qdma1/{status,rings}` telemetry. Status reports the driver-observed forwarding-buffer allocation, LMGR initialization and live congestion-register readback. Ring counters report TX completions/DROP descriptors and RX completed descriptors, packets, and driver-observed descriptor drops at the RX discard path; `rx_drop_desc` is not a silicon-global overflow counter.

The two QDMA congestion patches are guarded by SoC, QDMA instance and descriptor-pool mode; their SDK-derived thresholds still require throughput/drop-counter validation on the Nokia board. The 941 sysfs attributes are read-only. No wireless device, WED datapath or MT7916 firmware is enabled by this sync.

The PSE shared-buffer fix is already present locally as `933`; its content matches the current reference `948` patch. The LuCI package is already pinned to the current `luanmuc/luci-app-airoha-npu` v1.3.1 commit `56febd36be0789b8f2f1fcb46041a3e82cd88ec3`; this sync connects its NPU identity panel to the new 941-01 sysfs attributes rather than fetching a duplicate package.

The broad `991` direct-CPU PPE initialization change and Wi-Fi/WED/98K-specific patches (`990`, `992`-`994`, plus 98K firmware changes) are deliberately not imported. They change PPE/NPU initialization architecture or require wireless hardware and need separate AN7581/PON regression review.

## Multicast safety

- `980`: reverts default fraglist GRO enablement because oversize aggregated UDP skbs can be dropped by routed IPv4 multicast forwarding before egress GSO segmentation. This is relevant to IPTV / multicast routing.

The official ImmortalWrt source already supplies the reviewed RX ring-size backport `182` and Airoha LRO patch `194`; the build checks those in place rather than duplicating them.

## Deliberately not imported

The branch does not copy the entire PonWrt patch series. Parallel-NAND, ESMT SPI-NAND variants, RTL8261/RTL8221 PHYs, AN7583 eFUSE, Wi-Fi/WED and unrelated-board changes are excluded. The large alternative direct-CPU PPE initialization patch is also deferred pending separate hardware review.

These are source-level patches. Full Linux 6.18 patch application, package compilation, a firmware build and device runtime validation are still required. They are not proof by themselves of working PON registration, stable PPPoE or hardware-offload throughput.

## SkyHigh SPI-NAND read reliability

- `600-mtd-spinand-add-skyhigh-robust-read-workaround.patch` adds a bounded, double-read STATUS confirmation after page loads for manufacturer ID `0x01` (SkyHigh), covering both normal page reads and continuous page reads.
- The Linux 6.18 base already contains the SkyHigh SPI-NAND device driver. This is a read-completion workaround, not an additional flash-ID driver or a change to other manufacturers' wait path.
- The patch is vendored from [xiangtailiang/openwrt at 1b5709c5074c6e1f67597abadf5a76f91a94d533](https://github.com/xiangtailiang/openwrt/blob/1b5709c5074c6e1f67597abadf5a76f91a94d533/target/linux/generic/pending-6.18/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch) and staged into `target/linux/generic/pending-6.18`, not the Airoha-only patch directory.
- The device log confirms the SkyHigh manufacturer family and 256 MiB geometry, but does not identify the exact S35ML part number. Treat this as a targeted compatibility workaround; a full kernel patch application, firmware build, reboot and sustained read/write/UBI test are still required.



## Latest AN7581 reference sync (2026-12-18)

Pinned patch-reference snapshot: [wuziwei/ponwrt-AN7581](https://github.com/wuziwei/ponwrt-AN7581) at `e8c1216dfd451893aef9419641418c26f536dbcb`. This repository is used as a patch reference only; the firmware build base remains the pinned official ImmortalWrt commit `73bc086a62f951d96e5d7404f04c4d73e141cad2`.

### Imported AN7581 / XG-040G-MD kernel fixes

- `745`: include AN7581 E2 silicon in the guarded manual Ethernet PCS RX calibration path.
- `746`: deassert MT7530 child-PHY reset GPIOs before MDIO bus scanning; the XG-040G-MD DTS declares the external EN8811H reset line.
- `748`: select the shared USB1 SerDes HSGMII lane for Ethernet PCS SGMII/1000BASE-X/2500BASE-X modes while retaining USB selection for USB operation.
- `939-01`: reserve QDMA TX ring descriptors before DSA/TSO skb header mutation so `NETDEV_TX_BUSY` leaves qdisc retry state intact.
- `940-05` and `940-06`: preserve IPv4/IPv6 DS-field and hop-limit values across UDP fraglist segmentation and validate multicast GSO segments against each egress MTU.
- `946-04`: use an explicit PSE queue read selector rather than replaying command bits through read-modify-write.
- `950`: report software TX failures through the netdev core per-CPU drop counter.
- `952`: wire `NETIF_F_RXCSUM` through feature changes and RX checksum metadata. A device hotplug rule disables RX checksum only on `eth0` (GDM1 / MT7530 conduit); it does not alter `pon0` or the external EN8811H LAN1.
- `953`: preserve the original skb netdev identity while completing scattered RX fragments.
- `998-05` and `998-06`: propagate PCS configuration errors and add bounded lane-local AN7581 HSGMII RX-lock recovery for the external 2.5G path.
- `998-08`: allocate fallback GDM MAC addresses from one controller-scoped base so multiple GDMs share the required OUI.

### PON userspace, watchdog and board wiring

- `07-pon-userspace-ctc-preserve-all-vlans.patch`: retain up to 32 independently provisioned CTC VLAN object instances instead of replacing the prior rule on each Set.
- `08-pon-userspace-huawei-omci-me.patch`: add Huawei vendor managed entities, ONU capability replies and an ANI-G instance. Both patches are based on the exact pinned `openwrt-pon-userspace` source revision in `upstream.lock`.
- The board patcher adds the EN8811H `lan1` LED rule for the UBI board. A migration default retains any existing user LED selection.
- The procd watchdog backport clamps only the default timeout to the AN7581 watchdog's reported 28-second maximum; explicit user timeout requests and devices without a sysfs maximum remain unchanged.
- ARM64 AES/NEON acceleration and watchdog sysfs support are enabled in the AN7581 kernel fragment. `kmod-regulator-userspace-consumer` exposes the board's existing USB 5 V regulator.

### NPU UI pin and deliberate exclusions

`luci-app-airoha-npu` is already pinned to current upstream `main` commit `a4a1f20a01718f9cda99ffbba0095866ff2c7772`; the existing dashboard patcher already applies the XG-040G-MD GDM1/2/4 topology and NPU/PPE telemetry, so no duplicate package copy is required.

No MT7916 firmware or `mt76` driver, mac80211/cfg80211/wpad/hostapd package, WED/SER patch, wireless IRQ/RPS tuning, WiFi temperature probe, or 5 GHz setup script is imported. The cross-ingress L2 collision safeguard `998-07` and AN7581 atomic PCI clock-disable fix `609-03` are included. The reverted external-GDM PAUSE change `998-04` remains excluded. The `pon0` GRO-off policy and conntrack liberal fallback remain unchanged. No WiFi driver, firmware, WED/SER, radio IRQ or radio temperature tuning is imported.

These changes update source integration and static postconditions only. A complete Linux 6.18 patch-series replay, PON userspace package build, full firmware build, PON registration, 2.5G link negotiation, traffic-loss, PPPoE redial and device-side performance validation are still required.


## XG-040G-MD PON recovery and PPE flow-offload hardening

Reference snapshot: `wuziwei/ponwrt-AN7581` `e8c1216dfd451893aef9419641418c26f536dbcb`.

- PON driver `01`: EN7572 cold-start TX-ready debounce, EPON LLID epoch diagnostics and asynchronous line reopen recovery.
- PON driver `05`: XG-PON O5 RX MBI overrun storm recovery: 5-second window, at least 10 events, 60-second cooldown and runtime `xgpon_rx_overrun_recovery` module parameter.
- PON userspace `02`: configurable leading/trailing zero padding of 24-byte LOID, actual wire-byte reporting and LuCI controls; apply before `07` CTC VLAN and `08` Huawei OMCI patches.
- Kernel `609-03`: atomic-context-safe PCI clock disable; `991`: AN7581 direct PPE initialization; `998-07`: 10-second cross-ingress same-MAC L2 collision guard.
- Existing local `934` is the rebased all-PPE MTU/UPDMEM equivalent of upstream `997`; local `999-01` is the current IPv6 SMAC/UPDMEM rebase of upstream `996`. Do not apply duplicate upstream copies.
- Firewall4 `003`–`006` are explicitly staged: TUN exclusion, generic bridge/control traffic handling, sysfs devtype and per-device hardware offload isolation, and macvlan lower-device resolution. Patch 004's bridge handling is generic; no WiFi drivers, firmware, WED/SER or radio tuning are selected.
- Hardware flow offload defaults on, fullcone and packet steering default off. PPPoE hotplug validates flowtable membership and hardware offload flags. RXCSUM is disabled only on `eth0`; GRO is disabled only on `pon0`.

These settings request PPE offload but do not prove it. Full patch replay, PON package compilation, firewall4 compilation, full firmware build and device validation remain mandatory.

- Kernel patch `998-03`: enable AN7581 QDMA0 SRAM hardware WRED after programming normal/DEI bands and moderate drop probabilities. The WRED patch is layered after the existing 947 LAN/WAN SRAM congestion initialization; patch replay must validate that combined context.
- Upstream `998-02` is represented by the already integrated local `935` flow-cache rebind reset. Upstream `998-01`'s AN7581 LAN fast-path guard is represented by local `999-02`; its remaining WED TX-free IRQ hunk is WiFi/WED-only and is deliberately not imported for this wired target.
