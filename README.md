# ImmortalWrt for Nokia XG-040G-MD (UBI)

This branch builds a PON-capable Nokia XG-040G-MD firmware from the **official ImmortalWrt master source**, with PON support kept in two independently pinned feeds and a narrowly scoped EN7581 hardware patch overlay.

## Source layers

| Layer | Source | Pin |
|---|---|---|
| Base system and device target | [immortalwrt/immortalwrt](https://github.com/immortalwrt/immortalwrt) | `73bc086a62f951d96e5d7404f04c4d73e141cad2` |
| PON kernel drivers | [pbs05/openwrt-pon-drivers](https://github.com/pbs05/openwrt-pon-drivers) | `47ad31349807099cf84c8ca9fb1a3f10120ef9ee` |
| PON user space and LuCI | [pbs05/openwrt-pon-userspace](https://github.com/pbs05/openwrt-pon-userspace) | `a903fcc80f4b89f9b9e59a02d3ba1fc5550819a5` |
| Selected PON/EN7581 patch provenance | [pbs05/ponwrt](https://github.com/pbs05/ponwrt) | `f6977f2947eb355b106470354feae3d14868fbdd` |

All source pins are recorded in `upstream.lock`. The PON reference repository is used only as a patch provenance source; it is no longer the firmware base.

## PON integration

The two PON feeds provide the EN7581 XPON MAC / EN7572 frontend drivers, `airoha-pond` (OMCI/OAM), `airoha-ponctl`, diagnostics, and the PON/IPTV LuCI applications. The branch vendors only the reviewed PON PCS, PON data/control path, PPE metadata, EN7581 L2B/PPE and multicast-GRO kernel patches needed by this board.

`scripts/patch-pon-dts.py` adds the PON-specific Nokia DTS nodes and NVMEM cells to the official ImmortalWrt DTS. It preserves the official UBI offsets, NAND ECC settings, usable-memory range, PHY configuration and boot artifacts.

The PON driver project is explicitly work in progress. Its current README marks XG-PON and 10G/1G EPON tested, while GPON is not implemented and XGS-PON / 10G/10G EPON remain untested. A successful firmware build does not prove ONU registration or optical compatibility.

## Build

This branch is dedicated to **Nokia XG-040G-MD (UBI)**. The `configs/` directory intentionally contains only `nokia_xg-040g-md-ubi.config`; configuration files for other AN7581/AN7583 boards are not part of this branch. The GitHub Actions workflow builds only this device profile. It pins the ImmortalWrt base and both PON feeds, stages the EN7581 patch overlay, then applies the existing NPU dashboard, nft-qos, RTP2HTTPD, PPPoE Relay and ZeroTier customizations.

Run the repository/static checks with:

```sh
bash scripts/check-xg040md-repo.sh
bash scripts/check-xg040md-config.sh configs/nokia_xg-040g-md-ubi.config
```

These checks validate source configuration and package staging. They are not a full firmware build or a device test.

## Flash safety

Do not use a generic sysupgrade image from another XG-040G-MD variant. Back up the complete original flash and the device-specific `bosa` and `ri` UBI data before changing firmware. The DTS overlay only exposes these existing data regions through read-only NVMEM cells; it does not write calibration or identity data. Verify serial recovery and the exact SPI-NAND geometry before first installation.

## Acceptance testing

After a complete build and boot on the actual device, test PON registration / OMCI, EN7572 optical readings, PPPoE IPv4 and IPv6, LAN/WAN PHY links, NPU/PPE counters, software and hardware flow offload, IPTV VLAN/IGMP/multicast, reboot and recovery. Do not claim 2.5 Gbit/s PPE performance or full PON compatibility from static checks alone.
