# XG-040G-MD / AN7581 custom build

## Source and target
The build base is official [ImmortalWrt master](https://github.com/immortalwrt/immortalwrt), pinned to `73bc086a62f951d96e5d7404f04c4d73e141cad2`. PON kernel drivers and PON user space are pulled from the separately pinned `pbs05/openwrt-pon-drivers` and `pbs05/openwrt-pon-userspace` feeds. The `pbs05/ponwrt` snapshot `f6977f2947eb355b106470354feae3d14868fbdd` is retained only as provenance for selected kernel patches.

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

The pinned ImmortalWrt base plus the selected EN7581 overlay already carries the nftables FullCone implementation: the `nft-fullcone` kernel package, nftables/libnftnl expression support, and the firewall4 integration patch. The XG-040G-MD profile now selects `kmod-nft-fullcone`, and the configuration checker requires it so `make defconfig` cannot silently drop the feature.

The current nft-fullcone package description identifies UDP as the supported full-cone protocol; other protocols fall back to ordinary masquerading. The firewall4 integration patch defaults IPv4 FullCone on and IPv6 FullCone off. Keep IPv6 FullCone disabled unless there is a specific requirement.

FullCone availability is not proof of PPE hardware acceleration. Test four combinations separately: FullCone off/on and software/hardware flow offload. During IPv4 PPPoE NAT tests, inspect nft rules, conntrack behavior, PPE counters, CPU load, packet loss and bidirectional throughput. If FullCone causes missed flows, instability or a throughput regression with PPE, disable FullCone or hardware offload according to the measured result rather than assuming both features compose correctly.

## NPU/PPE

The pinned AN7581 kernel fragment leaves `CONFIG_NET_AIROHA_FLOW_STATS` disabled, and this experimental branch deliberately keeps it disabled. This is an optional statistics feature, not the software or hardware flow-offload switch. `diy-part1.sh` enforces the disabled state so the first PPE offload experiment does not depend on NPU flow-statistics setup. Revisit this option separately after confirming that the matching NPU firmware supports the driver's statistics interface.

The pinned source selects `CONFIG_NET_AIROHA=y` and `CONFIG_NET_AIROHA_NPU=y` as built-in kernel drivers. The workflow checks both. The image also includes the EN7581 NPU firmware.

`luci-app-airoha-npu` is a LuCI monitoring/control interface, not the kernel driver. Selecting `kmod-nf-flow` and `kmod-nft-offload` does not prove PPPoE NAT is forwarded by PPE. Verify PPE counters and real routed WAN-to-LAN tests before claiming hardware acceleration or 2.5Gbps line rate.


## HQoS and forwarding-order policy

The image includes the pinned per-client `luci-app-hqos` interface. The package's current Airoha backend probes `/sys/bus/platform/devices/an7581-bsp-ppe.0.auto/hqos_clients` and requires a matching BSP driver status. The official ImmortalWrt base and the selected PON feeds do not define `kmod-airoha-an7581-ppe` or that BSP sysfs interface, so the build removes only that unavailable package dependency. HQoS therefore uses the supported CPU/IFB software-shaping backend; it does not constitute native Airoha PPE HQoS. The service is disabled by default and must be explicitly enabled/configured.

The stable branch keeps `flow_offloading=0` and `flow_offloading_hw=0`. This combined experimental branch changes both to `1` to test nftables software flowtable plus Airoha PPE hardware offload. `packet_steering` remains `0` and its init service remains disabled; LLDP forwarding through `br-lan` with bridge `group_fwd_mask=0x4000` is retained as an independent bridge policy. This is an experiment, not a claim that offload is already proven stable: compare software-only, hardware-offload and baseline forwarding for PPPoE NAT, bidirectional traffic, VoIP, IPTV/IGMP, LLDP and QoS before considering any stable-branch change.

The PSE dashboard distinguishes drops newly observed during the current polling interval from historical cumulative hardware counters. Its **Reset Drop Baseline** button stores a per-browser baseline; it does not clear hardware counters. A counter reset/wrap below the saved baseline automatically reinitializes that port's baseline.

The build pins `rtp2httpd`/LuCI to upstream v3.17.2 (commit `a54b5ebfbfd7155054900e4dd6e88387053d2160`) and its Chinese translation source; the source tarball is SHA256-locked. The build also installs `xg040md-ppe-bind-rate.sh` for reversible PPE threshold experiments. The current Airoha driver default is 30 pps. Once hardware flow offload is initialized, `xg040md-ppe-bind-rate.sh set 5` applies 5 pps to both L2B and L3; `default` restores the driver default of 30/30. Because the stable image keeps hardware flow offload disabled, this setting is dormant under the default policy and is not applied automatically. Do not enable flowtable merely to activate this threshold without separately testing packet ordering and VoIP stability.

The boot default cpufreq governor is changed to `conservative`; the service presets `up_threshold=70`, `down_threshold=30`, `freq_step=10`, and `sampling_down_factor=2` where the kernel exposes those tunables. It also leaves `ondemand` available with `up_threshold=75`, `sampling_down_factor=2`, and `powersave_bias=100` (10% in the governor's 0–1000 scale). Temperature around 68°C is a tuning objective, not a guaranteed result; validate under identical load and ambient conditions.

## LuCI NPU dashboard and CPU PLL policy

The build pins `luanmuc/luci-app-airoha-npu` to upstream v1.3.1 commit `56febd36be0789b8f2f1fcb46041a3e82cd88ec3` and applies the XG-040G-MD policy/telemetry patch after checkout. The upstream PLL implementation checks register reads and writes, snapshots the original values and restores them on failed transitions; it also identifies the SoC before selecting the PLL register map. Follow-up fixes make the feed package name explicit, prefer the CPU-die thermal sensor, obtain the NPU firmware version from the path actually requested by the driver, and add a safe `devmem_dec()` fallback so a failed Frame Engine register read cannot produce malformed JSON. These improvements are retained rather than carrying forward the older v1.2.1 PLL writer. v1.3.1 also adds minimum-frequency selection and persists governor/min/max cpufreq policy through `/etc/config/cpufreq`, re-applying it at boot through `/etc/init.d/airoha-npu`; the package now explicitly depends on `jsonfilter`. Direct PLL overclock writes remain temporary and are not restored after reboot.

The stable image **retains** the LuCI CPU governor, cpufreq minimum/maximum-frequency and direct PLL overclock controls. Stable mode has a non-overridable 500–1400 MHz ARM CPU PLL range. The combined experimental branch raises only that dashboard's direct ARM CPU PLL input ceiling to 1500 MHz and requires `/etc/airoha-npu-overclock.enabled`; the confirmation threshold remains 1400 MHz. This is a software input limit, not a claim that 1500 MHz is safe or stable on this board. AN7581's stock DTS OPP table tops out at 1.2 GHz, and the direct PLL path has no voltage/AVS control: frequencies above stock operate without a corresponding voltage increase. Treat any frequency above the stock 1.2 GHz OPP ceiling as experimental, use serial recovery, and validate cold boot, sustained CPU load, thermal behavior, PON registration/OMCI, PPPoE and concurrent PPE forwarding before relying on it.

The rpcd ACL exposes only the required ubus methods and does not grant the LuCI session direct `/dev/mem` file access. Frame Engine register reads and PLL writes remain behind the root-owned rpcd helper. BusyBox `devmem` and kernel `/dev/mem` support are selected in the XG-040G-MD profile because the helper requires them; the ACL does not expose raw memory access to the web session.

The dashboard labels the watchdog interrupt count as **WDT IRQ lines**, not NPU core count. GDM/CDM counters expose sampled packet rates using the ten-second refresh interval in upstream v1.3.1. A likely 32-bit counter wrap is accounted for; a decrease outside the wrap boundary is treated as a reset and that sample's rate is suppressed. PPE Bound/Total are table-occupancy gauges, so their displayed deltas are occupancy trends, not packet throughput. The latest upstream follow-up additionally routes Frame Engine counter reads through `devmem_dec()`: an unavailable, empty or malformed register value falls back to zero, keeping the RPC JSON valid instead of blanking the complete card. The backend also strips JSON control characters and accepts alphanumeric NPU firmware-version suffixes.

These measurements help diagnose traffic paths but do not prove that a particular PPPoE/NAT flow is hardware-offloaded. Correlate rates with actual WAN-LAN traffic, kernel/PPE counters, CPU load and packet loss.

## RX path reliability (Linux 6.18)

The pinned ImmortalWrt snapshot already includes `182-v7.4-net-airoha-grow-the-small-RX-rings.patch`, from upstream commit [`e84b89f17a12`](https://github.com/torvalds/linux/commit/e84b89f17a12a7cfc526eb1c18ac02e8777e18c9). It raises the fallback RX ring size from 16 to 32 descriptors and assigns 128 descriptors to shared VIP/control ring 4 (alongside rings 2, 11 and 15). Ring 4 receives bursty control traffic including BOOTP, PPPoE discovery and PPP negotiation. The commit explains that a 16-entry ring could leave hardware completion state outside the sequential consumer's reachable range during PPPoE negotiation.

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
- EIP93 crypto offload (selected only in the combined experimental profile and still awaiting device validation), or unrelated Wi-Fi/USB modem packages;
- floating-branch package cloning and unpinned package-version replacement.

These changes can affect boot, IRQ routing, thermal stability, memory pressure, package reproducibility or unrelated hardware. The forum URL supplied for this review (thread 8487964) returned an anti-bot/WAF page in the available retrieval path, so its post contents could not be independently verified; no patch is attributed to that thread.

## Included services
AdGuard Home core + LuCI, dnsmasq-full for DHCP, ZeroTier daemon + LuCI + TUN, and LuCI IPTV configuration. No proxy stack. DNS port 53 is not automatically reassigned on first boot; configure AdGuard Home and verify it before changing dnsmasq to DHCP-only. No ZeroTier ID or private credentials are embedded.

The default image additionally includes seven LuCI applications: `luci-app-autoreboot`, `luci-app-nft-qos`, `luci-app-smartdns`, `luci-app-pppoe-relay`, `luci-app-watchcat`, `luci-app-hqos`, and the `rtp2httpd` service, LuCI application and Chinese translation. `msd_lite` and its LuCI application are deliberately excluded. `luci-app-nft-qos` is sourced from the pinned custom repository `rosywrt/nft-qos` at commit `2458d96e93964df4366cc01aa02a4b2296188eb6`; its frontend is adapted to the current LuCI feed layout and depends on `luci-compat` because it uses the older CBI API.

`nft-qos` creates its own `inet`/`netdev` nftables tables and does not install firewall3/iptables rules, so it remains on the fw4/nftables stack. Its source is an older implementation; validate its rule generation and rate enforcement on the actual fw4/Linux 6.18 image. Airoha PPE/nft flow offload may bypass some software QoS hooks, so compare QoS behavior with flow offload enabled and disabled before relying on shaping. The package is installed but rate limiting defaults to disabled (`limit_enable=0`); no QoS shaping policy is activated automatically by this build.

SmartDNS and AdGuard Home are installed together, but must use distinct listen endpoints/ports if both are started. Keep the existing DNS service as the only listener on a given address and port, and explicitly configure the upstream direction. The PPPoE relay configuration is empty until server/client interfaces are selected. Autoreboot ships with its schedule disabled. Watchcat is included for optional use. IPTV multicast-to-HTTP forwarding is provided by `rtp2httpd`; the UI is configuration/monitoring only and still requires correct ISP multicast interfaces and stream configuration.

### ZeroTier: pinned daemon, LuCI UI and fw4

The build replaces the feed-provided `luci-app-zerotier` with the pinned [Ser9ei/luci-app-zerotier](https://github.com/Ser9ei/luci-app-zerotier) v1.2.4 commit `aa4d96c319adb11ff24b06a6a3945fa979fd9faf`. The LuCI package is an RPC/ubus management interface and depends on the separate `zerotier` daemon package.

The daemon is pinned to ZeroTierOne tag `1.16.2` / commit `fc5c3ec22090b5b2a0f274e863651fe9ca489bf4`, with source archive SHA256 `2c607f573c6e38815433af289d364a689a203b18b51125f06c4472014d0657f0`. The active `immortalwrt/packages` feed recipe uses the same version/hash, `PKG_RELEASE:=1` and `MPL-2.0` license; the build helper preserves the feed's toolchain integration, excludes non-free controller components (`ZT_NONFREE=0`) and pins the matching miniupnpc 2.2.8 API-18 compatibility patch.

The selected app does not invoke legacy `iptables`/`ip6tables` commands or install firewall3 rules. It also does not automatically create firewall zones, masquerading or forwarding policy. The system continues to use `firewall4`/nftables; configure the needed ZeroTier interface zone and forwarding policy there. Do not mix legacy fw3 rules into this image.

The selected daemon version now meets the app's upstream 1.16.2 minimum recommendation. The exact daemon/LuCI combination still requires testing on the target firmware: verify version reporting, node info, `listnetworks -j`, `listpeers -j`, network status rendering, joining/rejoining and service restart behavior.

## Flash safety
Flash type is unknown. No SkyHigh/Fudan NAND patch and no BL2/FIP/U-Boot/MTD/ECC/OOB/ri/bosa modifications. Run `scripts/xg040md-flash-info.sh`, identify JEDEC/geometry/ECC/OOB, back up full original flash and device calibration data, and verify recovery before first UBI migration. Never reuse another device's `ri` or `bosa`.

## Diagnostics
The build installs:
- `/usr/sbin/xg040md-runtime-check.sh`: read-only NPU/PPE, PHY, PPPoE and network diagnostics.
- `/usr/sbin/xg040md-flash-info.sh`: read-only MTD/ECC/UBI identification.

## Acceptance
Use two 2.5GbE endpoints on opposite sides of the router. Test the original no-offload baseline, software-only flow offload and software+hardware flow offload separately. Confirm the runtime UCI values, inspect nftables flowtable flags and conntrack `[HW_OFFLOAD]` state where exposed, and verify that PPE counters change during eligible IPv4 PPPoE NAT flows. Test IPv4/IPv6 separately, both directions, single/multiple iperf3 streams, CPU load, packet loss, 24-hour stability, redial, WAN link flap, reboot and services-on load. For IPTV, separately test VLAN tagging, STB DHCP, unicast VOD, IGMP join/leave, channel switching, multicast loss and WAN route isolation. Record throughput, loss, CPU, PHY/PPE counters and temperature. Disable offload if unstable.

## Upstream refresh audit (2026-12-02)

- `luanmuc/luci-app-airoha-npu`: refreshed from v1.3.0 to v1.3.1. The new minimum-frequency RPC, shared cpufreq UCI persistence, boot-time re-apply service, corrected GDM/PPE reporting and 10-second hidden-tab-aware polling are retained. Product-specific 1400 MHz stable / 1500 MHz experimental ARM CPU PLL limits are applied after checkout.
- `zerotier/ZeroTierOne`: refreshed from 1.14.2 to 1.16.2 using the active ImmortalWrt packages-feed source hash and MPL-2.0 configuration; miniupnpc 2.2.8 compatibility follows the 1.16.2 source context.
- `pbs05/ponwrt`, `rosywrt/nft-qos`, `stackia/rtp2httpd`, `Ser9ei/luci-app-zerotier` and the pinned HQoS subtree were checked. Their current relevant content is unchanged from the existing pins, so no speculative revision bump was made.


## Reference-derived AN7581 PPE fixes

The combined experimental branch now stages two reviewed Linux 6.18 patches from [wuziwei/ponwrt-ZN504-HG5585F](https://github.com/wuziwei/ponwrt-ZN504-HG5585F): patch 931 fixes AN7581 IPv6 PPPoE flow-offload state, PPPoE session-ID preservation and frame-size headroom; patch 932 resolves `br-lan` bridge-master egress to a physical bridge slave using the lockless forwarding-path API. Their exact source provenance and the reference project's earlier IPv6 CDN regression/re-enable history are recorded in [AN7581 PPE reference review](AN7581-PPE-FLOW-OFFLOAD-REFERENCE.md). These patches are staged after the existing native-L2B patch 930.

The reference project's reported ~4% CPU at gigabit dual-stack line rate is maintainer-reported, not independently reproduced and not evidence of 2.5Gbps performance on XG-040G-MD. WED/MT7916-specific patches are excluded. The large direct-CPU PPE initialization patch 991 is deferred because it changes the AN7581 hardware initialization path and needs a separate device-specific justification and test cycle. The latest reference update [d3a1bdbe](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/d3a1bdbe0df270a60698161c352eeca580ef472b) is also carried as local patch 933: on EN7581 it clears PSE flow-control bit 23 so Port 7 / CDM4-TDMA can use the shared PSE page pool. The upstream reproducer involved bursty NPU Wi-Fi RX, which XG-040G-MD does not have; therefore the change is included as a narrowly SoC-gated robustness candidate, not as a proven fix or throughput gain on this wired-only board. Validate PSE counters, PON/PPPoE, bidirectional traffic and IPTV/multicast after building.

Use `/usr/sbin/xg040md-ppe-diagnostics.sh` to collect a read-only snapshot of flowtable, conntrack, PPE and interface counters after each A/B mode. Full firmware build and XG-040G-MD runtime testing remain required.


## ImmortalWrt base migration

This branch now builds from official ImmortalWrt master commit
`73bc086a62f951d96e5d7404f04c4d73e141cad2`, rather than using
`pbs05/ponwrt` as the complete source tree. The PON feeds are independently
pinned in `upstream.lock`:

- `openwrt-pon-drivers`: `47ad31349807099cf84c8ca9fb1a3f10120ef9ee`
- `openwrt-pon-userspace`: `a903fcc80f4b89f9b9e59a02d3ba1fc5550819a5`

The PON data/control kernel API is not part of the official device profile by
itself. This branch therefore vendors selected PON PCS, GDM2 data/control and
PPE metadata patches from the pinned PonWrt reference snapshot. The
`scripts/patch-pon-dts.py` helper merges the optical frontend wiring and
existing `bosa` / `ri` NVMEM cells into the official DTS without replacing its
memory limits, NAND ECC settings, UBI geometry, PHY wiring or boot artifacts.

This migration remains source-level until a full ImmortalWrt build completes.
Before replacing an existing image, verify Linux patch application, PON
registration and OMCI, optical telemetry, PPPoE IPv4/IPv6, WAN/LAN links, PPE
counters, IPTV multicast, reboot and recovery on the actual XG-040G-MD.
