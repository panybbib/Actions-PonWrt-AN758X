# XG-040G-MD / AN7581 kernel patch policy

This overlay carries two reviewed AN7581 PPE fixes from [wuziwei/ponwrt-ZN504-HG5585F](https://github.com/wuziwei/ponwrt-ZN504-HG5585F), pinned to reference snapshot [943daccd](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/tree/943daccd07e31c73a31772f91bc10f7bd308076c):

1. `931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch` — preserves PPPoE session ID in IPv6 subflows, prevents routed IPv6 from falling through to the bridge L2 learning path, avoids unsupported AN7581 IPv6 flow-stat accesses, and adds PPPoE/VLAN frame-size headroom.
2. `932-net-airoha-ppe-support-bridge-fdb-port-offload.patch` — resolves a bridge-master egress to its physical bridge slave using `dev_fill_forward_path()` under RCU, with explicit device references. It avoids RTNL-dependent `br_fdb_find_port()` in the flowtable offload workqueue.

The pinned source already contains the reviewed AN7581 native L2B layout fix (930), PON PPE metadata (925), PPE bind-rate debugfs (928), and RX-ring sizing backport (182). `diy-part1.sh` stages 931 and 932 after those source patches; numeric patch ordering keeps them in the Linux 6.18 Airoha patch series.

3. `933-net-airoha-enable-tdma-pse-shared-buffer.patch` — from upstream commit [d3a1bdbe](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/d3a1bdbe0df270a60698161c352eeca580ef472b). On EN7581 only, clears `PSE_FC_TDMA_SHARE_DIS_MASK` (bit 23) in `REG_FE_PSE_FC_CFG` so PSE Port 7 (CDM4/TDMA) can borrow from the shared page pool. The reference reports a Port 7 input-queue limit/TDMA flow-control lockup under bursty NPU Wi-Fi RX traffic. XG-040G-MD is wired-only, so that exact Wi-Fi trigger is not present; the patch is retained as a narrowly SoC-gated PSE resource fix, but its benefit on this board must be established by runtime tests.

`diy-part1.sh` stages 931, 932 and 933 into the pinned Linux 6.18 Airoha patch series. The new 933 patch is ordered after the PPE flow-offload fixes.

The following reference-repository changes are intentionally **not** copied wholesale:

- WED and MT7916/MT7996 WLAN/NPU patches (990, 992–994): XG-040G-MD has no Wi-Fi device.
- MT7916 98K firmware mailbox/doorbell fix (995): its reported race is tied to a specific vendor Wi-Fi firmware command path; not assumed to apply to the XG-040G-MD generic NPU firmware.
- AN7581 direct-CPU PPE register initialization (991): this is a large alternate hardware initialization path. It is deferred until the 931/932 patch series is built and tested on XG-040G-MD; it must not be transplanted merely because it exists in the reference tree.

These patches are source-level fixes, not proof of successful hardware acceleration. A full Linux 6.18 patch application/build and on-device tests are required. Never copy the reference repository's complete source tree, DTS, firmware, Wi-Fi settings, or board configuration into the XG-040G-MD profile.

## SkyHigh SPI-NAND read reliability

- `600-mtd-spinand-add-skyhigh-robust-read-workaround.patch` adds a bounded, double-read STATUS confirmation after page loads for manufacturer ID `0x01` (SkyHigh), covering both normal page reads and continuous page reads.
- The Linux 6.18 base already contains the SkyHigh SPI-NAND device driver. This is a read-completion workaround, not an additional flash-ID driver or a change to other manufacturers' wait path.
- The patch is vendored from [xiangtailiang/openwrt at 1b5709c5074c6e1f67597abadf5a76f91a94d533](https://github.com/xiangtailiang/openwrt/blob/1b5709c5074c6e1f67597abadf5a76f91a94d533/target/linux/generic/pending-6.18/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch) and staged into `target/linux/generic/pending-6.18`, not the Airoha-only patch directory.
- The device log confirms the SkyHigh manufacturer family and 256 MiB geometry, but does not identify the exact S35ML part number. Treat this as a targeted compatibility workaround; a full kernel patch application, firmware build, reboot and sustained read/write/UBI test are still required.

