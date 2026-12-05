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
    print("[OK] XG-040G-MD MAC allocation: pon0=base+0, GDM1=base+1, lan1=base+2; br-lan inherits LAN-side MAC.")


if __name__ == "__main__":
    main()
