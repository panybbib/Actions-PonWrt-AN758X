# XG-040G-MD / AN7581 custom build

## Source and target
The requested upstream `stable` branch does not exist in `pbs05/ponwrt` as of 2026-11-28; its branch listing exposes only `master`. This build therefore pins commit `f6977f2947eb355b106470354feae3d14868fbdd` from master in `upstream.lock`. This is reproducible, but not an official stable branch.

Target: Nokia XG-040G-MD, AN7581, profile `nokia_xg-040g-md-ubi`, kernel config `target/linux/airoha/an7581/config-6.18`.

## NPU/PPE
The pinned source selects `CONFIG_NET_AIROHA=y` and `CONFIG_NET_AIROHA_NPU=y` as built-in kernel drivers. The workflow checks both. The image also includes the EN7581 NPU firmware.

`luci-app-airoha-npu` is a LuCI monitoring/control interface, not the kernel driver. Selecting `kmod-nf-flow` and `kmod-nft-offload` does not prove PPPoE NAT is forwarded by PPE. Verify PPE counters and real routed WAN-to-LAN tests before claiming hardware acceleration or 2.5Gbps line rate.

## Included services
AdGuard Home core + LuCI, dnsmasq-full for DHCP, ZeroTier daemon + LuCI + TUN. No proxy stack. DNS port 53 is not automatically reassigned on first boot; configure AdGuard Home and verify it before changing dnsmasq to DHCP-only. No ZeroTier ID or private credentials are embedded.

## Flash safety
Flash type is unknown. No SkyHigh/Fudan NAND patch and no BL2/FIP/U-Boot/MTD/ECC/OOB/ri/bosa modifications. Run `scripts/xg040md-flash-info.sh`, identify JEDEC/geometry/ECC/OOB, back up full original flash and device calibration data, and verify recovery before first UBI migration. Never reuse another device's `ri` or `bosa`.

## Diagnostics
The build installs:
- `/usr/sbin/xg040md-runtime-check.sh`: read-only NPU/PPE, PHY, PPPoE and network diagnostics.
- `/usr/sbin/xg040md-flash-info.sh`: read-only MTD/ECC/UBI identification.

## Acceptance
Use two 2.5GbE endpoints on opposite sides of the router. Test NAT baseline, software offload and hardware offload separately. Verify PPE counters during IPv4 PPPoE NAT and IPv6 forwarding; test both directions, single/multiple iperf3 streams, 24-hour stability, redial, WAN link flap, reboot and services-on load. Record throughput, loss, CPU, PHY/PPE counters and temperature. Disable offload if unstable.
