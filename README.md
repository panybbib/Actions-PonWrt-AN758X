# XG-040G-MD ZtbWrt custom build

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
| Proxy | None |
| Additional LuCI apps | Scheduled reboot, nftables QoS, SmartDNS, PPPoE relay, Watchcat, msd_lite |

ZeroTier is pinned reproducibly: the LuCI UI uses [Ser9ei/luci-app-zerotier](https://github.com/Ser9ei/luci-app-zerotier) v1.2.4, and the daemon is built from [ZeroTierOne](https://github.com/zerotier/ZeroTierOne) 1.14.2. fw4 remains the firewall backend (nftables); the selected LuCI app manages the ZeroTier service and status but does not create fw4 zones, NAT or forwarding policy. Configure any required ZeroTier-to-LAN/WAN access in firewall4 rather than adding fw3/iptables rules. Note that the app upstream recommends daemon 1.16.2 or later; 1.14.2 is intentionally pinned here per the requested compatibility target and requires on-device validation of all status views.

The default image also includes `luci-app-autoreboot`, `luci-app-nft-qos`, `luci-app-smartdns`, `luci-app-pppoe-relay`, `luci-app-watchcat` and `luci-app-msd_lite`. `luci-app-nft-qos` and its `nft-qos` backend are pulled from a commit-pinned custom feed because they are absent from the current ImmortalWrt LuCI feed. These are package selections only: configure and enable each service as needed. SmartDNS and AdGuard Home must not bind the same address and port; nft-qos shaping needs A/B validation against the Airoha PPE/flow-offload path.

The pinned AN7581 config selects `CONFIG_NET_AIROHA=y`, `CONFIG_NET_AIROHA_NPU=y` and the optional `CONFIG_NET_AIROHA_FLOW_STATS` diagnostic counters. The workflow verifies both built-in driver selections. NPU firmware, nftables offload packages and the LuCI status page do not alone prove PPPoE NAT is handled by PPE. Verify counters and routed WAN-to-LAN tests before claiming 2.5Gbps line rate.

The Linux 6.18 Airoha RX path uses the upstream RX ring-sizing backport `182-v7.4-net-airoha-grow-the-small-RX-rings.patch` (commit `e84b89f17a12`): the default ring size increases from 16 to 32 descriptors and shared ring 4 increases to 128. This branch deliberately does not inject the separate `RX_NO_CPU_DSCP` interrupt patch: its author later asked to drop it after measurements showed it did not address the reproduced stall. See [the technical notes](docs/XG-040G-MD.md#rx-path-reliability-linux-618).

The NPU dashboard is patched at build time to improve telemetry reliability and rate reporting. This experimental branch retains direct CPU PLL controls only behind the absent-by-default `/etc/airoha-npu-overclock.enabled` opt-in marker and a 1450 MHz input ceiling (dashboard source pinned to upstream commit `078003a6eba2bd26e0eb042395000eeba214a667`, package version 1.3.0). The method has no voltage/AVS control; this is not a safe-frequency guarantee and must not be merged into stable without board-specific runtime validation. See [experimental hardware review](docs/AN7581-EXPERIMENTAL-HARDWARE-REVIEW.md#cpu-frequency--direct-pll-overclock-experimental-only).

The IPTV LuCI application is included. It provides configuration UI, not a universal ISP profile: VLAN ID, bridge ports, DHCP/routes and IGMP behavior must be configured and tested for the actual provider.

No unverified NAND patch or bootloader image is included. This branch does not overwrite BL2/FIP/U-Boot, MTD partitions, `ri` or `bosa` calibration data. Identify flash, back up the original device and verify recovery before first UBI migration.

See [docs/XG-040G-MD.md](docs/XG-040G-MD.md).

## Firmware retention

- Only the latest successful XG-040G-MD bare firmware Release is retained by the build workflow.
- Older `ponwrt-*` firmware Releases are deleted after a replacement Release uploads successfully.
- The `toolchain-cache` Release is retained because it contains build-cache data, not firmware.
- Temporary firmware Actions artifacts expire after 2 days; old successful workflow runs are cleaned with a 1-day retention policy (minimum 1 run).
- Git commit history is preserved for source traceability; no historical firmware binaries are committed to the source tree.
