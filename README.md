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
| DNS | AdGuard Home |
| Remote management | ZeroTier |
| IPTV | `luci-app-iptv` + Simplified Chinese translation (ISP-specific VLAN/multicast configuration required) |
| Proxy | None |

The pinned AN7581 config selects `CONFIG_NET_AIROHA=y`, `CONFIG_NET_AIROHA_NPU=y` and the optional `CONFIG_NET_AIROHA_FLOW_STATS` diagnostic counters. The workflow verifies both built-in driver selections. NPU firmware, nftables offload packages and the LuCI status page do not alone prove PPPoE NAT is handled by PPE. Verify counters and routed WAN-to-LAN tests before claiming 2.5Gbps line rate.

The LuCI NPU dashboard is pinned to upstream v1.3.0 with XG-040G-MD telemetry improvements. Stable firmware retains governor/cpufreq controls and the direct PLL module with a strict 500–1500 MHz range; frequencies above the upstream 1400 MHz tested marker require confirmation. The backend retains checked PLL writes and rollback, while rpcd ACL does not grant the LuCI session raw `/dev/mem` access. GDM/CDM sampled rates, PPE occupancy trends and accurate WDT IRQ-line labeling are also included. See [dashboard and PLL policy](docs/XG-040G-MD.md#luci-npu-dashboard-and-cpu-pll-policy).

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
