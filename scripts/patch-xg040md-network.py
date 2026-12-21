#!/usr/bin/env python3
"""Assign the Nokia XG-040G-MD PON netdev as the default WAN in ImmortalWrt.

ImmortalWrt's generic AN7581 board script configures the MD LAN ports but
omits the PON WAN mapping carried by the PonWrt reference tree. Keep this
change restricted to the two XG-040G-MD compatible strings.
"""
from __future__ import annotations

import argparse
from pathlib import Path


OLD = """\tnokia,xg-040g-md |\\
\tnokia,xg-040g-md-ubi)
\t\tucidef_set_interface_lan "lan1 lan2 lan3 lan4"
\t\t;;"""
NEW = """\tnokia,xg-040g-md |\\
\tnokia,xg-040g-md-ubi)
\t\tucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" "pon0"
\t\t;;"""


def patch_xg040md_lan1_led(root: Path) -> None:
    path = root / "target/linux/airoha/an7581/base-files/etc/board.d/01_leds"
    if not path.is_file():
        raise SystemExit(f"missing AN7581 board LED script: {path}")

    marker = "nokia,xg-040g-md|" + chr(92) + "\n" + "nokia,xg-040g-md-ubi)\n"
    led = (
        '\tif [ "$board" = "nokia,xg-040g-md-ubi" ]; then\n'
        '\t\tucidef_set_led_netdev "lan1" "lan1" '
        '"mt7530-0:0f:green:lan-1" "lan1" "link tx rx"\n'
        '\tfi\n'
    )
    text = path.read_text(encoding="utf-8")
    if 'mt7530-0:0f:green:lan-1' in text:
        print("[OK] XG-040G-MD LAN1 LED is already configured.")
        return
    if text.count(marker) != 1:
        raise SystemExit(
            f"{path}: expected exactly one XG-040G-MD LED case; "
            f"found {text.count(marker)}"
        )
    path.write_text(text.replace(marker, marker + led, 1), encoding="utf-8")
    verified = path.read_text(encoding="utf-8")
    if verified.count('mt7530-0:0f:green:lan-1') != 1:
        raise SystemExit("post-write verification failed for XG-040G-MD LAN1 LED")
    print("[OK] XG-040G-MD LAN1 LED is configured as link/traffic indicator.")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=".", help="ImmortalWrt source root")
    args = parser.parse_args()

    path = (
        Path(args.source).resolve()
        / "target/linux/airoha/an7581/base-files/etc/board.d/02_network"
    )
    if not path.is_file():
        raise SystemExit(f"missing AN7581 board network script: {path}")

    text = path.read_text(encoding="utf-8")
    if NEW in text:
        print("[OK] XG-040G-MD board network already maps pon0 to WAN.")
    else:
        count = text.count(OLD)
        if count != 1:
            raise SystemExit(
                f"{path}: expected exactly one unmodified XG-040G-MD network block; "
                f"found {count}. Refusing an ambiguous board-script edit."
            )

        updated = text.replace(OLD, NEW, 1)
        if updated.count(NEW) != 1:
            raise SystemExit("failed to install exactly one XG-040G-MD PON WAN mapping")
        if 'ucidef_set_interface_lan "lan1 lan2 lan3 lan4"' in updated:
            # This generic LAN-only form must not remain in the XG-040G-MD case.
            block_start = updated.index("nokia,xg-040g-md |\\")
            block_end = updated.index("\n\t\t;;", block_start)
            if 'ucidef_set_interface_lan "lan1 lan2 lan3 lan4"' in updated[block_start:block_end]:
                raise SystemExit("XG-040G-MD is still configured as LAN-only")

        path.write_text(updated, encoding="utf-8")
        verified = path.read_text(encoding="utf-8")
        if verified.count(NEW) != 1:
            raise SystemExit("post-write verification failed for XG-040G-MD PON WAN mapping")

        print("[OK] XG-040G-MD: lan1-lan4 remain LAN; pon0 is configured as WAN.")

    # Always run this independently: an already-patched WAN block must not
    # prevent recovery of a missing LAN1 LED default.
    patch_xg040md_lan1_led(Path(args.source).resolve())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
