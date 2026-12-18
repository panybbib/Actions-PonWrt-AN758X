#!/usr/bin/env python3
"""Apply XG-040G-MD PON WAN and EN8811H LAN1 LED board policy."""
from __future__ import annotations

import argparse
from pathlib import Path


NETWORK_OLD = """\tnokia,xg-040g-md |\\
\tnokia,xg-040g-md-ubi)
\t\tucidef_set_interface_lan "lan1 lan2 lan3 lan4"
\t\t;;"""
NETWORK_NEW = """\tnokia,xg-040g-md |\\
\tnokia,xg-040g-md-ubi)
\t\tucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" "pon0"
\t\t;;"""

LED_OLD = """nokia,xg-040g-md|\\
nokia,xg-040g-md-ubi)
\tucidef_set_led_netdev "lan2" "lan2" "mt7530-0:0a:green:lan-2" "lan2" "link tx rx"
\tucidef_set_led_netdev "lan3" "lan3" "mt7530-0:0b:green:lan-3" "lan3" "link tx rx"
\tucidef_set_led_netdev "lan4" "lan4" "mt7530-0:0c:green:lan-4" "lan4" "link tx rx"
\t;;"""
LED_NEW = """nokia,xg-040g-md|\\
nokia,xg-040g-md-ubi)
\tif [ "$board" = "nokia,xg-040g-md-ubi" ]; then
\t\tucidef_set_led_netdev "lan1" "lan1" "mt7530-0:0f:green:lan-1" "lan1" "link tx rx"
\tfi
\tucidef_set_led_netdev "lan2" "lan2" "mt7530-0:0a:green:lan-2" "lan2" "link tx rx"
\tucidef_set_led_netdev "lan3" "lan3" "mt7530-0:0b:green:lan-3" "lan3" "link tx rx"
\tucidef_set_led_netdev "lan4" "lan4" "mt7530-0:0c:green:lan-4" "lan4" "link tx rx"
\t;;"""


def replace_exact(path: Path, old: str, new: str, marker: str, label: str) -> None:
    if not path.is_file():
        raise SystemExit(f"missing AN7581 board script: {path}")
    text = path.read_text(encoding="utf-8")
    if marker in text:
        if text.count(marker) != 1:
            raise SystemExit(f"{path}: duplicate {label} marker")
        print(f"[OK] {label} already configured.")
        return
    count = text.count(old)
    if count != 1:
        raise SystemExit(
            f"{path}: expected exactly one stock {label} block; found {count}. "
            "Refusing an ambiguous board-script edit."
        )
    updated = text.replace(old, new, 1)
    if updated.count(marker) != 1:
        raise SystemExit(f"{path}: failed to install exactly one {label}")
    path.write_text(updated, encoding="utf-8")
    if marker not in path.read_text(encoding="utf-8"):
        raise SystemExit(f"{path}: post-write verification failed for {label}")
    print(f"[OK] {label} installed.")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=".", help="ImmortalWrt source root")
    args = parser.parse_args()
    root = Path(args.source).resolve()
    base = root / "target/linux/airoha/an7581/base-files/etc/board.d"
    replace_exact(
        base / "02_network",
        NETWORK_OLD,
        NETWORK_NEW,
        'ucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" "pon0"',
        "XG-040G-MD PON WAN mapping",
    )
    replace_exact(
        base / "01_leds",
        LED_OLD,
        LED_NEW,
        'ucidef_set_led_netdev "lan1" "lan1" "mt7530-0:0f:green:lan-1"',
        "XG-040G-MD EN8811H LAN1 LED",
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
