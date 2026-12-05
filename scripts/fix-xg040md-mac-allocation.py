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
import re


def node_body(text: str, label: str, path: Path) -> str:
    marker = f"&{label}"
    node = text.find(marker)
    if node < 0:
        raise SystemExit(f"{path}: missing &{label} node")
    start = text.find("{", node + len(marker))
    if start < 0:
        raise SystemExit(f"{path}: missing opening brace for &{label} node")
    depth = 1
    for pos in range(start + 1, len(text)):
        if text[pos] == "{":
            depth += 1
        elif text[pos] == "}":
            depth -= 1
            if depth == 0:
                return text[start + 1:pos]
    raise SystemExit(f"{path}: unterminated &{label} node")


def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text(encoding="utf-8")
    if new in text:
        return
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{path}: expected one LAN1 MAC anchor, found {count}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def require_mac_offset(text: str, label: str, expected: str, path: Path) -> None:
    body = node_body(text, label, path)
    values = re.findall(r"nvmem-cells\s*=\s*<\s*&macaddr_factory_3e\s*\(?([0-9]+)\)?\s*>;", body)
    if values != [expected]:
        raise SystemExit(f"{path}: &{label} must use macaddr_factory_3e offset {expected}; found {values}")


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

    common_text = common.read_text(encoding="utf-8")
    board_text = board.read_text(encoding="utf-8")
    require_mac_offset(common_text, "gdm1", "1", common)
    require_mac_offset(common_text, "gdm2", "0", common)

    replace_once(
        board,
        "nvmem-cells = <&macaddr_factory_3e (0)>;",
        "nvmem-cells = <&macaddr_factory_3e (2)>;",
    )

    board_text = board.read_text(encoding="utf-8")
    require_mac_offset(board_text, "gdm4", "2", board)
    print("[OK] XG-040G-MD MAC allocation: pon0=base+0, GDM1=base+1, lan1=base+2; br-lan inherits LAN-side MAC.")


if __name__ == "__main__":
    main()
