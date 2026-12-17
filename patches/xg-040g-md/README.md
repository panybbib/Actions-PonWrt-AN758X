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

The `991` direct-CPU PPE initialization patch is currently staged by `diy-part1.sh` and gated to AN7581. It changes PPE/NPU initialization architecture, so it remains a high-risk, explicitly reviewed exception requiring dedicated AN7581/PON hardware regression. Wi-Fi/WED/98K-specific patches (`990`, `992`-`994`, plus 98K firmware changes) are not imported because they require hardware or datapaths absent from the wired-only Nokia MD profile.

## Multicast safety

- `980`: reverts default fraglist GRO enablement because oversize aggregated UDP skbs can be dropped by routed IPv4 multicast forwarding before egress GSO segmentation. This is relevant to IPTV / multicast routing.

The official ImmortalWrt source already supplies the reviewed RX ring-size backport `182` and Airoha LRO patch `194`; the build checks those in place rather than duplicating them.

## Deliberately not imported

The branch does not copy the entire PonWrt patch series. Parallel-NAND, ESMT SPI-NAND variants, RTL8261/RTL8221 PHYs, AN7583 eFUSE, Wi-Fi/WED and unrelated-board changes are excluded. The AN7581-specific `991` direct-CPU PPE initialization patch is the explicitly staged exception described above; other alternative PPE initialization variants remain deferred pending separate hardware review.

These are source-level patches. Full Linux 6.18 patch application, package compilation, a firmware build and device runtime validation are still required. They are not proof by themselves of working PON registration, stable PPPoE or hardware-offload throughput.

## SkyHigh SPI-NAND read reliability

- `600-mtd-spinand-add-skyhigh-robust-read-workaround.patch` adds a bounded, double-read STATUS confirmation after page loads for manufacturer ID `0x01` (SkyHigh), covering both normal page reads and continuous page reads.
- The Linux 6.18 base already contains the SkyHigh SPI-NAND device driver. This is a read-completion workaround, not an additional flash-ID driver or a change to other manufacturers' wait path.
- The patch is vendored from [xiangtailiang/openwrt at 1b5709c5074c6e1f67597abadf5a76f91a94d533](https://github.com/xiangtailiang/openwrt/blob/1b5709c5074c6e1f67597abadf5a76f91a94d533/target/linux/generic/pending-6.18/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch) and staged into `target/linux/generic/pending-6.18`, not the Airoha-only patch directory.
- The device log confirms the SkyHigh manufacturer family and 256 MiB geometry, but does not identify the exact S35ML part number. Treat this as a targeted compatibility workaround; a full kernel patch application, firmware build, reboot and sustained read/write/UBI test are still required.



## Routed IPv6 SMAC / UPDMEM safety

- `999-01`: resolves a LAN SMAC selector only when a registered LAN GDM netdev exactly matches the routed packet's source MAC. If no exact match exists, it returns selector `0xf` rather than guessing the first LAN GDM or programming that device's UPDMEM with an unrelated MAC. The existing egress-port fallback remains local to the actual egress GDM path; Wi-Fi/NPU egress retains the original-source selector when no LAN match exists.
- `1000`: serializes the two-word UPDMEM DATA/CTRL update sequence across flowtable offload and netdev MAC-address writers, including all PPE instances. This prevents concurrent writers from interleaving the shared register sequence. It does **not** solve the separate shared-slot aliasing problem when multiple VLAN/netdev egress identities on one GDM port use different source MACs; that needs per-identity SMAC allocation and explicit lifecycle management.
- `1001`: allocates AN7581 routed-IPv6 SMAC slots per `(eth, egress GDM device, source MAC)` identity. GDM slots 0..4 remain reserved; selector `0xf` remains the hardware keep-original marker; dynamic slots are 5..14 because UPDMEM's address field is four bits. Same-identity flows share a slot with a reference count. The indexed writer programs every PPE before the FOE is committed; references are released on replace failure, FLOW_CLS_DESTROY, PON egress-mapping invalidation, committed netdev MAC-address changes, and final PPE teardown cleanup. Exhaustion returns `-ENOSPC`, leaving that flow on the software path rather than reusing a live slot. This provides at most ten concurrent distinct dynamic identities per Ethernet controller. The allocator is limited to AN7581 routed IPv6 GDM egress; non-GDM/WED egress retains the existing selector handling.
- `999-02` (AN7581 LAN fast-path flag exclusion) is deliberately **not staged**. Its impact on the AN7581 HFWD/SRAM descriptor path has not been established on the Nokia board and it remains deferred pending controlled A/B and hardware forwarding/drop telemetry.


The additional patch provenance is pinned to [wuziwei/ponwrt-AN7581](https://github.com/wuziwei/ponwrt-AN7581) at `f3c09fa03243b697a74cc2e2acf0b4dbd53ece65`. The firmware base remains official ImmortalWrt; this repository is a reviewed patch reference only.

- `934`: rebases the upstream all-PPE MTU / UPDMEM update. It deliberately preserves the local `VLAN_ETH_HLEN + 16` PPPoE/VLAN headroom and programs every PPE instance, including PPE1 used by the 2.5G GDM4 path.
- `935`: restores the cached PPE flow entry to BIND before re-committing a flow, avoiding a stale FIN state after statistics polling.
- `999`: enables MT7530 MFC conduit CPU-port handling for EN7581/AN7583 so trapped LLDP/BPDU frames can reach the CPU-side conduit.

The local `996-net-airoha-fix-ipv6-wed-and-bridge-smac` patch is retained only for its wired LAN/bridge SMAC selection logic. Its WED-only SMAC hook has been removed because the Nokia XG-040G-MD has no wireless device. The later `1001` patch owns per-egress IPv6 SMAC slot allocation and lifecycle; no WED datapath or wireless module is enabled. The upstream WED/SER patch is not applicable to the wired-only Nokia MD profile. The active `998-01` patch is a safety exclusion: it clears `AIROHA_FOE_IB2_FAST_PATH` for AN7581 LAN GDM and contains no WED/TXFREE IRQ or wireless hook; it prevents the vendor LAN fast-path mode associated with burst drops. The separate `998-03` QDMA0 WRED enablement remains deferred pending controlled hardware A/B and drop-counter validation, and the staging script removes any stale copy from reused build trees.
