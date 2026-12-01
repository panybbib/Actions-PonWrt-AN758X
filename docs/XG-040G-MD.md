# XG-040G-MD / AN7581 custom build

## Source and target
The requested upstream `stable` branch does not exist in `pbs05/ponwrt` as of 2026-11-28; its branch listing exposes only `master`. This build therefore pins commit `f6977f2947eb355b106470354feae3d14868fbdd` from master in `upstream.lock`. This is reproducible, but not an official stable branch.

Target: Nokia XG-040G-MD, AN7581, profile `nokia_xg-040g-md-ubi`, kernel config `target/linux/airoha/an7581/config-6.18`.

## PON and Ethernet
The profile keeps the EN7572 optical-front-end driver, PON frontend and xPON MAC drivers, PON userspace daemon/control tools, EN8811H 2.5GbE PHY driver/firmware, and the platform USB host-controller support. These are hardware-specific selections; do not replace them with another AN758x model's profile.

## IPTV
The profile also selects `rtp2httpd`, `luci-app-rtp2httpd` and `luci-i18n-rtp2httpd-zh-cn`. The stream-forwarding daemon is disabled until explicitly configured; `msd_lite` is excluded as requested.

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

## HQoS package and packet-ordering policy

The image includes the pinned per-client `luci-app-hqos` interface. The pinned kernel source has no `kmod-airoha-an7581-ppe` package or matching `an7581-bsp-ppe.0.auto` sysfs device, so the build removes that unavailable optional dependency and retains the CPU/IFB shaping backend. This is **not** native AN7581 PPE HQoS. Hardware mode remains dependent on a matching BSP driver and its runtime readiness flags; do not claim it is active on this source pin.

The default network policy disables software and hardware flow offload, sets `packet_steering=0`, stops/disables `packet_steering`, and forwards LLDP through `br-lan` with `group_fwd_mask=0x4000`. Consequently, the PPE bind-rate helper is a manual runtime experiment only and is dormant under the default offload policy. The PSE dashboard now distinguishes historical cumulative drops from drops observed during the latest poll; its reset button stores a browser-local baseline and does not clear hardware counters.

## Community network tuning experiments

The community-tuning branch carries an opt-in comparison profile in `files/etc/sysctl.d/99-xg040md-community-net.conf`. It sets `vm.percpu_pagelist_high_fraction=128`, `netdev_max_backlog=16384`, `netdev_budget=600`, `dev_weight=128`, and 16 MiB maximum/autotune TCP and socket buffer ceilings. The TCP receive/send default remains 256 KiB rather than 16 MiB to avoid multiplying memory use across sockets. `net.core.rmem_max/wmem_max` constrain permitted socket buffer sizes; they do not preallocate that amount for each socket.

Linux 6.18 documents `percpu_pagelist_high_fraction` as the denominator used to calculate the high watermark of hot per-CPU page lists from each zone's managed pages. It is not a universal memory-fragmentation fix; compare allocator pressure, `/proc/vmstat`, latency, free memory and sustained throughput before retaining it. The 16 MiB ceilings and enlarged NAPI budgets are also experiment values, not stable defaults. Larger NAPI budgets can process more packets per polling cycle but should be evaluated against latency and CPU fairness.

The same branch adds `files/etc/nftables.d/30-xg040md-discovery-notrack.nft`, an experimental firewall4 `inet` prerouting chain for LAN SSDP (`239.255.255.250:1900`) and WSD (`239.255.255.250:3702`, `ff02::c`) multicast. It uses NOTRACK before conntrack. The current rules match ingress interface `br-lan`; they must be validated on the actual bridge topology and with firewall4 rule counters before concluding all AP-to-AP bridged multicast is bypassing conntrack. Bridged L2-only frames may follow a different hook path. This is not enabled on the stable branch.

A/B test with the same traffic mix and duration. Capture `nft list chain inet fw4 xg040md_discovery_notrack`, `conntrack -S`, `/proc/net/softnet_stat`, `/proc/vmstat`, socket memory, CPU softirq, packet loss, and latency before and after the change. Revert this file/profile if it worsens latency, memory pressure, IPTV, or router control-plane reachability.

## NPU/PPE

The pinned AN7581 kernel fragment initially leaves `CONFIG_NET_AIROHA_FLOW_STATS` disabled. This is a native Linux Kconfig symbol, not an OpenWrt top-level `CONFIG_KERNEL_*` option in this source snapshot. `diy-part1.sh` therefore changes the single entry in `target/linux/airoha/an7581/config-6.18` to `CONFIG_NET_AIROHA_FLOW_STATS=y`; the build checker validates that kernel fragment directly after the DIY step. This enables flow-statistics instrumentation for NPU/PPE diagnosis; it is not proof that a flow is hardware-offloaded. Correlate the exposed counters with traffic tests and CPU load.

The pinned source selects `CONFIG_NET_AIROHA=y` and `CONFIG_NET_AIROHA_NPU=y` as built-in kernel drivers. The workflow checks both. The image also includes the EN7581 NPU firmware.

### PPE bind-rate threshold

The pinned PonWrt snapshot contains [Airoha patch 928](https://github.com/pbs05/ponwrt/blob/f6977f2947eb355b106470354feae3d14868fbdd/target/linux/airoha/patches-6.18/928-net-airoha-expose-PPE-bind-rate-threshold.patch), contributed by [1261685372 in PR #58](https://github.com/pbs05/ponwrt/pull/58). The PR explicitly records testing on Nokia XG-040G-MD / AN7581. It creates `/sys/kernel/debug/ppe/bind_rate`, reports L2B and L3 thresholds for each PPE instance, and writes both thresholds to every PPE. The driver default is `0x1e` (30 packets per second), not 30 consecutive packets.

The MD image installs `/usr/sbin/xg040md-ppe-bind-rate.sh` for temporary, reversible runtime A/B tests:

~~~sh
# Read current L2B/L3 values (run after hardware flow offload is initialized)
xg040md-ppe-bind-rate.sh show

# L3-only experiment: leave L2B at baseline and test L3 at 10, 4, then 2 pps
xg040md-ppe-bind-rate.sh set 30 10
xg040md-ppe-bind-rate.sh set 30 4
xg040md-ppe-bind-rate.sh set 30 2

# Separate L2B-only experiment: leave L3 at baseline
xg040md-ppe-bind-rate.sh set 10 30
xg040md-ppe-bind-rate.sh set 4 30
xg040md-ppe-bind-rate.sh set 2 30

# Restore the driver default
xg040md-ppe-bind-rate.sh default
~~~

Run one variable at a time, with identical traffic mixes and test duration. For routed PPPoE/NAT, focus on L3; for pure bridge forwarding, focus on L2B. Record the threshold, PPE bound/total occupancy, GDM/CDM packet rates, CPU/softirq, bidirectional throughput, latency, loss and connection churn. A lower threshold may accelerate offload of short-lived flows but can also consume FOE entries sooner; `2` is an experiment point, not a recommended permanent default. The helper does not edit UCI or boot scripts. Hardware-offload initialization or driver reinitialization can restore the driver's default, so re-read the register and reapply only after confirming the data path is active. The debugfs file may show zero before `flow_offloading_hw` has initialized the PPE.

### Hardware LRO and fraglist GRO are different features

The same pinned kernel source contains [Airoha hardware LRO patch 194](https://github.com/pbs05/ponwrt/blob/f6977f2947eb355b106470354feae3d14868fbdd/target/linux/airoha/patches-6.18/194-v7.2-net-airoha-add-LRO-offload-support.patch). It uses dedicated RX queues 24–31. LRO is configured per QDMA and is available only when that QDMA has a single user; the driver withdraws `NETIF_F_LRO` when multiple devices share the QDMA. The LRO queues also do not support scatter-gather. The read-only `xg040md-runtime-check.sh` diagnostic now prints `large-receive-offload`, `generic-receive-offload`, `rx-gro-list`, TSO/GSO state and the PPE `bind_rate` register values. Alternatively inspect a single interface with `ethtool -k <wan-device>`; do not force-enable LRO in a boot script. The upstream performance comparison used a 10Gbps NIC (software GRO ~2.7 Gbps vs hardware LRO ~8.2 Gbps) and is not a throughput prediction for the XG-040G-MD.

For multicast IPTV, keep the target-local [patch 980](https://github.com/pbs05/ponwrt/blob/f6977f2947eb355b106470354feae3d14868fbdd/target/linux/airoha/patches-6.18/980-revert-fraglist-gro-by-default.patch). It restores the upstream opt-in default for `NETIF_F_GRO_FRAGLIST` while leaving ordinary GRO available. The reason is a confirmed routed IPv4 multicast failure: fraglist GRO can coalesce same-flow UDP datagrams into an oversized GSO skb that `ipmr_prepare_xmit()` rejects before egress segmentation, increasing `FragFails` and breaking high-bitrate routed IPTV. This is tracked in [OpenWrt #25713](https://github.com/openwrt/openwrt/issues/25713) and related [#18214](https://github.com/openwrt/openwrt/issues/18214); it is a software multicast-path issue, not a PPE offload fix. Do not re-enable `rx-gro-list` globally as a generic speed tweak.

Patch 930 is particularly important for AN7581 bridge offload: native L2B entries have a hardware layout distinct from the software bridge template and IPv4/IPv6 entries. The patch preserves the hardware-learned source-MAC ingress key and writes the native forwarding/VLAN fields at their AN7581 offsets; it also avoids decoding native L2B counters through an unverified NPU statistics layout. Keep this patch when reviewing any bridge change from another model. A proposed MF `br_fdb_find_port` change is not a substitute for this layout fix; bridge FDB egress-port resolution and routed IPv4 TTL / IPv6 HopLimit handling must be reviewed as separate paths.

The MD build step now fails early if patches 928, 930, 980 or 194 disappear from the pinned Airoha patch series. This prevents a future upstream-pin update from silently dropping the reviewed PPE controls, AN7581 table-layout fix, IPTV GRO safety default or LRO support.

`luci-app-airoha-npu` is a LuCI monitoring/control interface, not the kernel driver. Selecting `kmod-nf-flow` and `kmod-nft-offload` does not prove PPPoE NAT is forwarded by PPE. Verify PPE counters and real routed WAN-to-LAN tests before claiming hardware acceleration or 2.5Gbps line rate.

## LuCI NPU dashboard and CPU PLL policy

The build pins `luanmuc/luci-app-airoha-npu` to reviewed upstream commit `078003a6eba2bd26e0eb042395000eeba214a667` (the package still reports version 1.3.0) and applies the XG-040G-MD policy/telemetry patch after checkout. The upstream PLL implementation checks register reads and writes, snapshots the original values and restores them on failed transitions; it also identifies the SoC before selecting the PLL register map. Follow-up fixes make the feed package name explicit, prefer the CPU-die thermal sensor, obtain the NPU firmware version from the path actually requested by the driver, and add a safe `devmem_dec()` fallback so a failed Frame Engine register read cannot produce malformed JSON. These improvements are retained rather than carrying forward the older v1.2.1 PLL writer.

The stable image **retains** the LuCI CPU governor, cpufreq maximum-frequency and direct PLL overclock controls. The PLL backend has a non-overridable 500–1400 MHz range; the LuCI input is independently clamped to the same 1400 MHz ceiling. This is a software input limit, not a claim that 1400 MHz is safe or stable on this board. AN7581's stock DTS OPP table tops out at 1.2 GHz, and the direct PLL path has no voltage/AVS control: frequencies above stock operate without a corresponding voltage increase. Treat any frequency above the stock 1.2 GHz OPP ceiling as experimental, use serial recovery, and validate cold boot, sustained CPU load, thermal behavior, PON registration/OMCI, PPPoE and concurrent PPE forwarding before relying on it.

The rpcd ACL exposes only the required ubus methods and does not grant the LuCI session direct `/dev/mem` file access. Frame Engine register reads and PLL writes remain behind the root-owned rpcd helper. BusyBox `devmem` and kernel `/dev/mem` support are selected in the XG-040G-MD profile because the helper requires them; the ACL does not expose raw memory access to the web session.

The dashboard labels the watchdog interrupt count as **WDT IRQ lines**, not NPU core count. GDM/CDM counters expose sampled packet rates using the five-second refresh interval. A likely 32-bit counter wrap is accounted for; a decrease outside the wrap boundary is treated as a reset and that sample's rate is suppressed. PPE Bound/Total are table-occupancy gauges, so their displayed deltas are occupancy trends, not packet throughput. The latest upstream follow-up additionally routes Frame Engine counter reads through `devmem_dec()`: an unavailable, empty or malformed register value falls back to zero, keeping the RPC JSON valid instead of blanking the complete card. The backend also strips JSON control characters and accepts alphanumeric NPU firmware-version suffixes.

These measurements help diagnose traffic paths but do not prove that a particular PPPoE/NAT flow is hardware-offloaded. Correlate rates with actual WAN-LAN traffic, kernel/PPE counters, CPU load and packet loss.

## RX path reliability (Linux 6.18)

The pinned PonWrt snapshot already includes `182-v7.4-net-airoha-grow-the-small-RX-rings.patch`, from upstream commit [`e84b89f17a12`](https://github.com/torvalds/linux/commit/e84b89f17a12a7cfc526eb1c18ac02e8777e18c9). It raises the fallback RX ring size from 16 to 32 descriptors and assigns 128 descriptors to shared VIP/control ring 4 (alongside rings 2, 11 and 15). Ring 4 receives bursty control traffic including BOOTP, PPPoE discovery and PPP negotiation. The commit explains that a 16-entry ring could leave hardware completion state outside the sequential consumer's reachable range during PPPoE negotiation.

The ring expansion has a documented memory cost: 544 additional descriptors per QDMA instance, 1,088 total, approximately 2.1 MiB of RX buffers plus 34 KiB of coherent descriptor memory. The upstream commit reports 508 forced reconnects over 20 hours without recurrence on a Nokia XG-040G-MF. That is useful evidence for the shared driver change, but it is not a test of this XG-040G-MD / AN7581 target and must not be represented as such.

This branch deliberately does **not** carry or inject the separate `RX_NO_CPU_DSCP` interrupt-to-NAPI patch (the proposed v3 1/2). In a follow-up dated 2026-09-11, the patch author explicitly asked to drop it: instrumented runs recorded zero `NO_CPU_DSCP` events, the RX queue never reached zero posted descriptors, and images with and without the interrupt patch stalled identically. The reproduced failure was instead attributed to undersized RX rings and addressed by the ring-sizing patch above. See the [author's follow-up in the series discussion](https://lore-kernel.gnuweeb.org/all/20260906080249.944732-1-sochnev.v.74%40gmail.com/T/).

The separate whole-QDMA hardware-completion-stall recovery work item is also excluded. It pauses RX DMA for the entire QDMA instance and was not part of the accepted ring-size fix. Do not add either experimental recovery change without a new reproducer and measured justification.

The source patch and upstream testing do not establish XG-040G-MD hardware stability. After building and booting on the actual device, test PPPoE discovery/LCP/IPCP/CHAP, DHCP renewal, IPv6 DHCPv6, link flap, repeated reconnects, RX drop/error counters and long-duration bidirectional traffic.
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

The default image additionally includes seven LuCI applications: `luci-app-autoreboot`, `luci-app-nft-qos`, `luci-app-smartdns`, `luci-app-pppoe-relay`, `luci-app-watchcat`, `luci-app-hqos`, and the `rtp2httpd` service, LuCI application and Chinese translation. `msd_lite` and its LuCI application are deliberately excluded. `luci-app-nft-qos` is sourced from the pinned custom repository `rosywrt/nft-qos` at commit `2458d96e93964df4366cc01aa02a4b2296188eb6`; its frontend is adapted to the current LuCI feed layout and depends on `luci-compat` because it uses the older CBI API.

`nft-qos` creates its own `inet`/`netdev` nftables tables and does not install firewall3/iptables rules, so it remains on the fw4/nftables stack. Its source is an older implementation; validate its rule generation and rate enforcement on the actual fw4/Linux 6.18 image. Airoha PPE/nft flow offload may bypass some software QoS hooks, so compare QoS behavior with flow offload enabled and disabled before relying on shaping. The package is installed but rate limiting defaults to disabled (`limit_enable=0`); no QoS shaping policy is activated automatically by this build.

SmartDNS and AdGuard Home are installed together, but must use distinct listen endpoints/ports if both are started. Keep the existing DNS service as the only listener on a given address and port, and explicitly configure the upstream direction. The PPPoE relay configuration is empty until server/client interfaces are selected. Autoreboot ships with its schedule disabled. Watchcat is included for optional use. IPTV multicast-to-HTTP forwarding is provided by `rtp2httpd`; the UI provides configuration and monitoring, while actual IPTV operation still requires provider-specific multicast interfaces and stream configuration.

### ZeroTier: pinned daemon, LuCI UI and fw4

The build replaces the feed-provided `luci-app-zerotier` with the pinned [Ser9ei/luci-app-zerotier](https://github.com/Ser9ei/luci-app-zerotier) v1.2.4 commit `aa4d96c319adb11ff24b06a6a3945fa979fd9faf`. The LuCI package is an RPC/ubus management interface and depends on the separate `zerotier` daemon package.

The daemon is pinned to ZeroTierOne tag `1.14.2` / commit `185a3a2c76e6bf1b1c0415871f43076638eb007c`, with source archive SHA256 `c2f64339fccf5148a7af089b896678d655fbfccac52ddce7714314a59d7bddbb`. The packages feed Makefile is version-overridden at build time; the 2.2.8 miniupnpc patch is backported with the exact 1.14.2 source context. This preserves source integrity and avoids a silent build failure from applying the 1.16.x patch hunk to 1.14.2 formatting.

The selected app does not invoke legacy `iptables`/`ip6tables` commands or install firewall3 rules. It also does not automatically create firewall zones, masquerading or forwarding policy. The system continues to use `firewall4`/nftables; configure the needed ZeroTier interface zone and forwarding policy there. Do not mix legacy fw3 rules into this image.

The app's upstream README recommends ZeroTier 1.16.2 or later. The requested 1.14.2 pin is therefore below its current recommendation. The basic CLI calls used by the backend (version, node info, `listnetworks -j` and `listpeers -j`) exist in 1.14.2, but the version combination must be validated on the actual firmware, especially peer/network status rendering. If those functions are a priority over the requested version pin, move the core to a supported 1.16.x release in a separate change.

## Flash safety
Flash type is unknown. No SkyHigh/Fudan NAND patch and no BL2/FIP/U-Boot/MTD/ECC/OOB/ri/bosa modifications. Run `scripts/xg040md-flash-info.sh`, identify JEDEC/geometry/ECC/OOB, back up full original flash and device calibration data, and verify recovery before first UBI migration. Never reuse another device's `ri` or `bosa`.

## Diagnostics
The build installs:
- `/usr/sbin/xg040md-runtime-check.sh`: read-only NPU/PPE, PHY, PPPoE and network diagnostics.
- `/usr/sbin/xg040md-flash-info.sh`: read-only MTD/ECC/UBI identification.

## Acceptance
Use two 2.5GbE endpoints on opposite sides of the router. Test NAT baseline, software offload and hardware offload separately. Verify PPE counters during IPv4 PPPoE NAT and IPv6 forwarding; test both directions, single/multiple iperf3 streams, 24-hour stability, redial, WAN link flap, reboot and services-on load. For IPTV, separately test VLAN tagging, STB DHCP, unicast VOD, IGMP join/leave, channel switching, multicast loss and WAN route isolation. Record throughput, loss, CPU, PHY/PPE counters and temperature. Disable offload if unstable.
