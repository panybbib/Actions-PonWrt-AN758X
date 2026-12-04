# XG-040G-MD / AN7581 patch overlay

The firmware base is official ImmortalWrt master, pinned in `upstream.lock`. This overlay carries only selected PON and EN7581 patches that are absent from that base; it is not a copy of the complete PonWrt Airoha patch directory.

## PON hardware path

The following patches are vendored from the pinned [pbs05/ponwrt](https://github.com/pbs05/ponwrt) reference snapshot `f6977f2947eb355b106470354feae3d14868fbdd`:

- `202-28`: separates the Nokia XG-040G-MD active-high GPIO38 TX_DISABLE line from the global PON pin group so the EN7572 frontend can own it.
- `608`: adds the AN7581/AN7583 PON PCS line modes and receiver lifecycle.
- `922`: adds the AN7581 PON GDM2 data path, GEM/T-CONT/LLID classification, OMCI/OAM control netdevs and shared-QDMA APIs consumed by the PON driver feed.
- `925`: carries GEM and T-CONT/LLID metadata into PPE flow entries; flows whose P-bit cannot be determined safely remain in software.
- `926`: bounds the Airoha NPU mailbox wait and reports timeouts.
- `927`: selects the correct NBQ for PPE egress on external SerDes ports, including GDM4.

The DTS helper adds the EN7572 frontend node, TX_DISABLE GPIO, XPON MAC / GDM2 data path and read-only NVMEM cells for the existing `bosa` and `ri` UBI volumes. It deliberately preserves the official ImmortalWrt memory range, SPI-NAND ECC settings, UBI offsets, EN8811H PHY wiring and boot artifact definitions.

## EN7581 PPE / Ethernet path

- `928`: exposes writable L2B/L3 PPE bind-rate thresholds through debugfs for runtime tuning; `xg040md-ppe-bind-rate.sh` provides a guarded runtime interface.
- `930`: preserves the native AN7581 L2B ingress key layout rather than interpreting it using the software bridge template.
- `931`: fixes AN7581 IPv6 PPPoE PPE flow-offload state, PPPoE session-ID preservation and VLAN/PPPoE frame headroom.
- `932`: resolves bridge-master egress to a physical slave using the lockless forwarding-path API and explicit device references.
- `933`: on EN7581 only, clears PSE TDMA shared-buffer-disable bit 23 in `REG_FE_PSE_FC_CFG`. This remains a narrowly gated robustness candidate; the reference trigger involved bursty Wi-Fi NPU RX and is not the XG-040G-MD wired-only workload.

## Multicast safety

- `980`: reverts default fraglist GRO enablement because oversize aggregated UDP skbs can be dropped by routed IPv4 multicast forwarding before egress GSO segmentation. This is relevant to IPTV / multicast routing.

The official ImmortalWrt source already supplies the reviewed RX ring-size backport `182` and Airoha LRO patch `194`; the build checks those in place rather than duplicating them.

## Deliberately not imported

The branch does not copy the entire PonWrt patch series. Parallel-NAND, ESMT SPI-NAND variants, RTL8261/RTL8221 PHYs, AN7583 eFUSE, Wi-Fi/WED and unrelated-board changes are excluded. Patches `310-11` and `310-12` are deferred until their exact contexts are checked against this ImmortalWrt source revision. The large alternative direct-CPU PPE initialization patch is also deferred pending separate hardware review.

These are source-level patches. Full Linux 6.18 patch application, package compilation, a firmware build and device runtime validation are still required. They are not proof by themselves of working PON registration, stable PPPoE or hardware-offload throughput.

## SkyHigh SPI-NAND read reliability

- `600-mtd-spinand-add-skyhigh-robust-read-workaround.patch` adds a bounded, double-read STATUS confirmation after page loads for manufacturer ID `0x01` (SkyHigh), covering both normal page reads and continuous page reads.
- The Linux 6.18 base already contains the SkyHigh SPI-NAND device driver. This is a read-completion workaround, not an additional flash-ID driver or a change to other manufacturers' wait path.
- The patch is vendored from [xiangtailiang/openwrt at 1b5709c5074c6e1f67597abadf5a76f91a94d533](https://github.com/xiangtailiang/openwrt/blob/1b5709c5074c6e1f67597abadf5a76f91a94d533/target/linux/generic/pending-6.18/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch) and staged into `target/linux/generic/pending-6.18`, not the Airoha-only patch directory.
- The device log confirms the SkyHigh manufacturer family and 256 MiB geometry, but does not identify the exact S35ML part number. Treat this as a targeted compatibility workaround; a full kernel patch application, firmware build, reboot and sustained read/write/UBI test are still required.

