# XG-040G-MD PPWrt custom build

Dedicated to **Nokia XG-040G-MD (Airoha AN7581)**.

| Item | Selection |
|---|---|
| Device | `nokia_xg-040g-md-ubi` |
| SoC | AN7581 |
| Flash target | UBI (identify exact NAND/ECC before migration) |
| Source | `pbs05/ponwrt`, pinned in `upstream.lock` |
| WAN | PPPoE-ready |
| Network | IPv4 NAT / IPv6; nftables FullCone NAT support |
| DNS | AdGuard Home + SmartDNS (configure distinct listen ports) |
| Remote management | ZeroTier |
| IPTV | `luci-app-iptv` + Simplified Chinese translation (ISP-specific VLAN/multicast configuration required) |
| PON / ONU status | `luci-app-pon` + `luci-app-pon-status` optics overview (Rx/Tx power, temperature, voltage and bias) |
| Proxy | None |
| Additional LuCI apps | AdGuard Home, SmartDNS, ZeroTier, DDNS, scheduled reboot, nftables QoS, PPPoE relay, Watchcat, per-client HQoS (CPU/IFB fallback), rtp2httpd |

ZeroTier is pinned reproducibly: the LuCI UI uses [Ser9ei/luci-app-zerotier](https://github.com/Ser9ei/luci-app-zerotier) v1.2.4, and the daemon is built from [ZeroTierOne](https://github.com/zerotier/ZeroTierOne) 1.14.2. fw4 remains the firewall backend (nftables); the selected LuCI app manages the ZeroTier service and status but does not create fw4 zones, NAT or forwarding policy. Configure any required ZeroTier-to-LAN/WAN access in firewall4 rather than adding fw3/iptables rules. Note that the app upstream recommends daemon 1.16.2 or later; 1.14.2 is intentionally pinned here per the requested compatibility target and requires on-device validation of all status views.

The default image also includes `luci-app-adguardhome`, `luci-app-autoreboot`, `luci-app-ddns`, `luci-app-nft-qos`, `luci-app-smartdns`, `luci-app-pppoe-relay`, `luci-app-watchcat`, `luci-app-zerotier`, `luci-app-hqos` and the PON/ONU status applications. MSD Lite remains deliberately disabled. `luci-app-nft-qos` and its `nft-qos` backend are pulled from a commit-pinned custom feed because they are absent from the current ImmortalWrt LuCI feed. These are package selections only: configure and enable each service as needed. SmartDNS and AdGuard Home must not bind the same address and port; nft-qos shaping needs A/B validation against the Airoha PPE/flow-offload path.

The pinned AN7581 config selects `CONFIG_NET_AIROHA=y`, `CONFIG_NET_AIROHA_NPU=y` and the optional `CONFIG_NET_AIROHA_FLOW_STATS` diagnostic counters. The workflow verifies both built-in driver selections. NPU firmware, nftables offload packages and the LuCI status page do not alone prove PPPoE NAT is handled by PPE. Verify counters and routed WAN-to-LAN tests before claiming 2.5Gbps line rate.

The LuCI NPU dashboard is pinned to upstream commit `56febd36be0789b8f2f1fcb46041a3e82cd88ec3` from the v1.3.1 line and then receives the XG-040G-MD telemetry/PLL policy patch. The upstream follow-ups add explicit LuCI feed package naming, prefer the CPU-die thermal sensor, read the firmware version from the path actually requested by the driver, and make failed Frame Engine register reads degrade to valid zero-valued telemetry instead of breaking the JSON response. Stable firmware retains governor/cpufreq controls and the direct PLL module with a strict 500–1400 MHz input range; this is a software input limit, not a stability or safety certification. The backend retains checked PLL writes and rollback, while rpcd ACL does not grant the LuCI session raw `/dev/mem` access. GDM/CDM sampled rates, PPE occupancy trends and accurate WDT IRQ-line labeling are also included. See [dashboard and PLL policy](docs/XG-040G-MD.md#luci-npu-dashboard-and-cpu-pll-policy).

The Linux 6.18 Airoha RX path uses the upstream RX ring-sizing backport `182-v7.4-net-airoha-grow-the-small-RX-rings.patch` (commit `e84b89f17a12`): the default ring size increases from 16 to 32 descriptors and shared ring 4 increases to 128. This branch deliberately does not inject the separate `RX_NO_CPU_DSCP` interrupt patch: its author later asked to drop it after measurements showed it did not address the reproduced stall. See [the technical notes](docs/XG-040G-MD.md#rx-path-reliability-linux-618).

The IPTV LuCI application is included. It provides configuration UI, not a universal ISP profile: VLAN ID, bridge ports, DHCP/routes and IGMP behavior must be configured and tested for the actual provider.

No unverified NAND patch or bootloader image is included. This branch does not overwrite BL2/FIP/U-Boot, MTD partitions, `ri` or `bosa` calibration data. Identify flash, back up the original device and verify recovery before first UBI migration.

See [docs/XG-040G-MD.md](docs/XG-040G-MD.md).

## Firmware retention

- Only the latest successful XG-040G-MD bare firmware Release is retained by the build workflow.
- Older `ponwrt-*` firmware Releases are deleted after a replacement Release uploads successfully.
- The `toolchain-cache` Release is retained because it contains build-cache data, not firmware.
- Temporary firmware Actions artifacts expire after 2 days; old successful workflow runs are cleaned with a 1-day retention policy (minimum 1 run).
- Git commit history is preserved for source traceability; no historical firmware binaries are committed to the source tree.

The experimental EIP93 crypto path selects `kmod-crypto-hw-eip93` together with `kmod-cryptodev` and `libopenssl-devcrypto`. These package selections expose the crypto interface and OpenSSL integration; they do not prove hardware acceleration is active. Validate algorithm registration, `/dev/crypto` operation and throughput on the device before relying on the engine.
