#!/usr/bin/env python3
"""Give Nokia XG-040G-MD LAN1 its own factory MAC offset.

The RI macaddr@3e NVMEM cell is a mac-base provider:
  GDM2 / pon0: offset 0
  GDM1 / LAN switch CPU uplink: offset 1
  GDM4 / lan1: offset 2

The bridge is intentionally left to inherit the LAN-side MAC from its first
member (lan1); do not hard-code a runtime MAC in UCI.
"""
from __future__ import annotations

import argparse
from pathlib import Path


def validate_mac_offsets(common: Path, board: Path) -> None:
    common_text = common.read_text(encoding="utf-8")
    board_text = board.read_text(encoding="utf-8")
    expected = {
        "PON GDM2 offset 0": "nvmem-cells = <&macaddr_factory_3e 0>;",
        "LAN switch GDM1 offset 1": "nvmem-cells = <&macaddr_factory_3e 1>;",
    }
    for label, value in expected.items():
        if common_text.count(value) != 1:
            raise SystemExit(f"{common}: expected exactly one {label} reference")
    if board_text.count("nvmem-cells = <&macaddr_factory_3e (2)>;") != 1:
        raise SystemExit(f"{board}: GDM4/LAN1 must use factory MAC offset 2")
    if "nvmem-cells = <&macaddr_factory_3e (0)>;" in board_text:
        raise SystemExit(f"{board}: duplicate PON/LAN1 factory MAC offset 0 remains")


def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text(encoding="utf-8")
    if new in text:
        return
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{path}: expected one LAN1 MAC anchor, found {count}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def validate_hardware_topology(dts: Path, root: Path) -> None:
    soc = (dts / "an7581.dtsi").read_text(encoding="utf-8")
    common = (dts / "an758x-nokia_xg-040g-common.dtsi").read_text(encoding="utf-8")
    board = (dts / "an7581-nokia_xg-040g-md-common.dtsi").read_text(encoding="utf-8")
    checks = {
        "GDM1 is MT7530 CPU uplink": "ethernet = <&gdm1>;",
        "MT7530 CPU port 6 exists": "port@6 {",
        "GDM2 PON PCS": "pcs-handle = <&pon_pcs>;",
        "GDM4 Ethernet PCS": "pcs-handle = <&eth_pcs>;",
        "GDM4 netdev is LAN1": 'openwrt,netdev-name = "lan1";',
        "GDM4 uses EN8811H": "phy-handle = <&en8811>;",
        "GDM4 uses 2500BASE-X": 'phy-mode = "2500base-x";',
        "MT7530 Port 2 is LAN2": 'label = "lan2";',
        "MT7530 Port 3 is LAN3": 'label = "lan3";',
        "MT7530 Port 4 is LAN4": 'label = "lan4";',
    }
    for label, needle in checks.items():
        source = board if label in ("GDM4 netdev is LAN1", "GDM4 uses EN8811H", "GDM4 uses 2500BASE-X") or label.startswith("MT7530 Port") else soc
        if needle not in source:
            raise SystemExit(f"XG-040G-MD hardware topology check failed: {label}")
    if common.count("nvmem-cells = <&macaddr_factory_3e 0>;") != 1:
        raise SystemExit("GDM2/PON must use factory MAC offset 0 exactly once")
    if common.count("nvmem-cells = <&macaddr_factory_3e 1>;") != 1:
        raise SystemExit("GDM1/MT7530 CPU uplink must use factory MAC offset 1 exactly once")
    if board.count("nvmem-cells = <&macaddr_factory_3e (2)>;") != 1:
        raise SystemExit("GDM4/LAN1 must use factory MAC offset 2 exactly once")

    # LAN bridge membership must contain only LAN netdevs; pon0 must remain WAN.
    network = dts.parent / "an7581/base-files/etc/board.d/02_network"
    if not network.is_file():
        raise SystemExit(f"missing AN7581 board network script: {network}")
    network_text = network.read_text(encoding="utf-8")
    if 'ucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" "pon0"' not in network_text:
        raise SystemExit("XG-040G-MD network defaults must bridge lan1-lan4 and keep pon0 as WAN")
    if 'nokia,xg-040g-md-ubi' not in network_text:
        raise SystemExit("XG-040G-MD board match is missing from network defaults")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=Path("."))
    root = parser.parse_args().source.resolve()
    dts = root / "target/linux/airoha/dts"
    common = dts / "an758x-nokia_xg-040g-common.dtsi"
    board = dts / "an7581-nokia_xg-040g-md-common.dtsi"
    for path in (common, board):
        if not path.is_file():
            raise SystemExit(f"missing required Nokia XG-040G-MD DTS file: {path}")

    replace_once(
        board,
        "nvmem-cells = <&macaddr_factory_3e (0)>;",
        "nvmem-cells = <&macaddr_factory_3e (2)>;",
    )
    validate_mac_offsets(common, board)
    validate_hardware_topology(dts, root)
    print("[OK] XG-040G-MD MAC allocation: pon0=base+0, GDM1=base+1, lan1=base+2; br-lan inherits LAN-side MAC.")


if __name__ == "__main__":
    main()
