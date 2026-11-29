# XG-040G-MD / AN7581 custom build

## Source and target
The requested upstream `stable` branch does not exist in `pbs05/ponwrt` as of 2026-11-28; its branch listing exposes only `master`. This build therefore pins commit `f6977f2947eb355b106470354feae3d14868fbdd` from master in `upstream.lock`. This is reproducible, but not an official stable branch.

Target: Nokia XG-040G-MD, AN7581, profile `nokia_xg-040g-md-ubi`, kernel config `target/linux/airoha/an7581/config-6.18`.

## PON and Ethernet
The profile keeps the EN7572 optical-front-end driver, PON frontend and xPON MAC drivers, PON userspace daemon/control tools, EN8811H 2.5GbE PHY driver/firmware, and the platform USB host-controller support. These are hardware-specific selections; do not replace them with another AN758x model's profile.

## IPTV
`CONFIG_PACKAGE_luci-app-iptv=y` is enabled in `configs/nokia_xg-040g-md-ubi.config` and is enforced by `scripts/check-xg040md-config.sh` after `make defconfig`. The profile also builds the IPTV Simplified Chinese translation (`luci-i18n-iptv-zh-cn`) and retains `kmod-nft-bridge` and `kmod-nf-conntrack-bridge` for bridge-family firewall/conntrack use cases.

The LuCI application is a configuration interface; it does not know the ISP's IPTV VLAN ID, DHCP/route requirements, multicast upstream interface, or set-top-box LAN port automatically. After installation, configure the provider-specific VLAN/bridge topology in LuCI and verify:
- the IPTV VLAN reaches the intended WAN/ONT port and STB-facing LAN port;
- DHCP and routes are isolated from the ordinary Internet WAN as required by the ISP;
- IGMP snooping/querier behavior matches the bridge topology;
- routed multicast, if required, has a separately configured IGMP proxy (for example `igmpproxy`) and the correct upstream/downstream interfaces.

No IGMP proxy or UDP-to-HTTP relay is forced into the base image: those are topology- and provider-dependent. The IPTV UI being present does not by itself mean multicast is routed or that an ISP service will work without configuration.

## FullCone NAT

The pinned PonWrt source already carries the nftables FullCone implementation: the `nft-fullcone` kernel package, nftables/libnftnl expression support, and the firewall4 integration patch. The XG-040G-MD profile now selects `kmod-nft-fullcone`, and the configuration checker requires it so `make defconfig` cannot silently drop the feature.

The current nft-fullcone package description identifies UDP as the supported full-cone protocol; other protocols fall back to ordinary masquerading. The firewall4 integration patch defaults IPv4 FullCone on and IPv6 FullCone off. Keep IPv6 FullCone disabled unless there is a specific requirement.

FullCone availability is not proof of PPE hardware acceleration. Test four combinations separately: FullCone off/on and software/hardware flow offload. During IPv4 PPPoE NAT tests, inspect nft rules, conntrack behavior, PPE counters, CPU load, packet loss and bidirectional throughput. If FullCone causes missed flows, instability or a throughput regression with PPE, disable FullCone or hardware offload according to the measured result rather than assuming both features compose correctly.

## NPU/PPE

The pinned AN7581 kernel fragment initially leaves `CONFIG_NET_AIROHA_FLOW_STATS` disabled. This is a native Linux Kconfig symbol, not an OpenWrt top-level `CONFIG_KERNEL_*` option in this source snapshot. `diy-part1.sh` therefore changes the single entry in `target/linux/airoha/an7581/config-6.18` to `CONFIG_NET_AIROHA_FLOW_STATS=y`; the build checker validates that kernel fragment directly after the DIY step. This enables flow-statistics instrumentation for NPU/PPE diagnosis; it is not proof that a flow is hardware-offloaded. Correlate the exposed counters with traffic tests and CPU load.

The pinned source selects `CONFIG_NET_AIROHA=y` and `CONFIG_NET_AIROHA_NPU=y` as built-in kernel drivers. The workflow checks both. The image also includes the EN7581 NPU firmware.

`luci-app-airoha-npu` is a LuCI monitoring/control interface, not the kernel driver. Selecting `kmod-nf-flow` and `kmod-nft-offload` does not prove PPPoE NAT is forwarded by PPE. Verify PPE counters and real routed WAN-to-LAN tests before claiming hardware acceleration or 2.5Gbps line rate.

## RX path reliability (Linux 6.18)

The pinned upstream snapshot already includes `182-v7.4-net-airoha-grow-the-small-RX-rings.patch` (upstream backport commit `002faeed3c91792a02abdb6f39b1a6b74052e992`). It raises the default RX ring size from 16 to 32 descriptors and gives shared VIP/control ring 4 a 128-descriptor ring. This is important because the hardware can write descriptors beyond a 16-entry ring boundary; the reported failure included kernel-memory corruption. The patch was tested on AN7583, and the upstream report also records 570+ forced reconnect cycles on AN7581 without regression.

This branch adds a separate local patch, `patches/181-v7.4-net-airoha-handle-RX_NO_CPU_DSCP-interrupt.patch`, injected by `diy-part1.sh` into the upstream `target/linux/airoha/patches-6.18/` directory. It handles the already-unmasked `RX_NO_CPU_DSCP` interrupt as an RX NAPI scheduling event and re-enables it when NAPI completes. Without this, a ring drained of posted descriptors can lose the only event that would schedule the refill path. Patch 181 is ordered before the existing ring-size patch 182.

The integration deliberately does **not** include the separate hardware-completion-stall recovery work item or its ethtool counter. That recovery pauses RX DMA for the whole QDMA instance, not just the affected ring, and the patch author classified it as `net-next` due to the lack of a fresh reproduction in the later stress round. It adds nontrivial concurrency/lifecycle behavior and is not necessary to take the two independently reviewed RX fixes. It should only be reconsidered with a specific reproducer and a measured impact assessment.

The interrupt patch has maintainer Ack, but the mailing-list patchwork notice did not identify a corresponding merged upstream commit for v3 1/2. It is therefore treated here as a deliberate downstream backport, not as an upstream-integrated fix. The patch author also documented a possible repeated-interrupt condition if page-pool allocation remains exhausted: NAPI is rescheduled so the ring can recover when memory becomes available, but sustained allocation failure could produce repeated NO_CPU_DSCP interrupts. Monitor kernel logs, softirq load and memory pressure during stress testing.

The original #24715 failure was reproduced on AN7583; the issue discussion says AN7581 did not reproduce that same PPPoE-drop symptom. The RX interrupt fix is nevertheless generic to the shared driver path, while the ring-size fix has explicit AN7581 stress-test evidence. Neither source integration nor static CI proves the XG-040G-MD hardware is stable: after compilation, test PPPoE discovery/LCP/IPCP/CHAP, DHCP renewal, IPv6 DHCPv6, link flap, repeated reconnects, RX drop/error counters and long-duration traffic on the actual device.

## Reference-porting decisions
The reference `bingoguo93/OpenWRT-CI-XG-040G-MD` confirms useful package choices such as `luci-app-iptv`, PON utilities, EN7581 NPU firmware, EN8811H firmware and USB host support; the current profile already contains the platform-specific PON/PHY/USB/NPU components, so they are not duplicated.

The following reference changes are intentionally not copied without device-specific evidence:
- removing or rewriting DTS interrupt declarations;
- GPIO number sweeps or forced GPIO export/unexport at boot;
- fixed 1.4 GHz overclocking, enlarged conntrack limits or unverified CPU/sysctl tuning;
- EIP93 crypto offload or unrelated Wi-Fi/USB modem packages;
- floating-branch package cloning and unpinned package-version replacement.

These changes can affect boot, IRQ routing, thermal stability, memory pressure, package reproducibility or unrelated hardware. The forum URL supplied for this review (thread 8487964) returned an anti-bot/WAF page in the available retrieval path, so its post contents could not be independently verified; no patch is attributed to that thread.

## Included services
AdGuard Home core + LuCI, dnsmasq-full for DHCP, ZeroTier daemon + LuCI + TUN, and LuCI IPTV configuration. No proxy stack. DNS port 53 is not automatically reassigned on first boot; configure AdGuard Home and verify it before changing dnsmasq to DHCP-only. No ZeroTier ID or private credentials are embedded.

## Flash safety
Flash type is unknown. No SkyHigh/Fudan NAND patch and no BL2/FIP/U-Boot/MTD/ECC/OOB/ri/bosa modifications. Run `scripts/xg040md-flash-info.sh`, identify JEDEC/geometry/ECC/OOB, back up full original flash and device calibration data, and verify recovery before first UBI migration. Never reuse another device's `ri` or `bosa`.

## Diagnostics
The build installs:
- `/usr/sbin/xg040md-runtime-check.sh`: read-only NPU/PPE, PHY, PPPoE and network diagnostics.
- `/usr/sbin/xg040md-flash-info.sh`: read-only MTD/ECC/UBI identification.

## Acceptance
Use two 2.5GbE endpoints on opposite sides of the router. Test NAT baseline, software offload and hardware offload separately. Verify PPE counters during IPv4 PPPoE NAT and IPv6 forwarding; test both directions, single/multiple iperf3 streams, 24-hour stability, redial, WAN link flap, reboot and services-on load. For IPTV, separately test VLAN tagging, STB DHCP, unicast VOD, IGMP join/leave, channel switching, multicast loss and WAN route isolation. Record throughput, loss, CPU, PHY/PPE counters and temperature. Disable offload if unstable.
