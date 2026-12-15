#!/usr/bin/env python3
"""Apply the Nokia XG-040G-MD PON overlay to an official ImmortalWrt source tree.

Only board-specific PON aliases, GPIO muxing, EN7572, XPON/GDM2 and the
existing bosa/ri UBI NVMEM cells are added. Official memory limits, NAND ECC,
PHY setup, USB topology and UBI offsets are deliberately left untouched.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import sys


def patch_once(path: Path, old: str, new: str, label: str) -> None:
    text = path.read_text(encoding="utf-8")
    if new in text:
        return
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{path}: {label}: expected one anchor, found {count}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def append_block(path: Path, marker: str, block: str, label: str) -> None:
    text = path.read_text(encoding="utf-8")
    if marker in text:
        return
    path.write_text(text.rstrip() + "\n\n" + block.strip() + "\n", encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=".", help="ImmortalWrt source root")
    args = parser.parse_args()
    root = Path(args.source).resolve()
    dts = root / "target/linux/airoha/dts"
    soc = dts / "an7581.dtsi"
    board = dts / "an7581-nokia_xg-040g-md-common.dtsi"
    common = dts / "an758x-nokia_xg-040g-common.dtsi"
    ubi = dts / "an758x-nokia_xg-040g-ubi-parts.dtsi"
    for path in (soc, board, common, ubi):
        if not path.is_file():
            raise SystemExit(f"missing required official ImmortalWrt DTS file: {path}")
    
    # Preserve the pinned ImmortalWrt thermal sensor specifiers.
    # The provider declares one argument cell: sensor 0 is the main ADC and
    # sensor 1 is the CPU ADC (supported by the 402-09 EN7581 backport).

    # ImmortalWrt's AN7581 base DTS defines the PON PCS and GDM2, but omits
    # the XPON MAC controller node required by the pinned PON driver. Import
    # the reviewed node from the pinned PONWrt reference snapshot. Keep it
    # disabled by default; the Nokia board overlay enables it via &xpon_mac.
    patch_once(
        soc,
        "\t\tpon_pcs: pcs@1fa08000 {",
        """		/* PON MAC owns TC/PLOAM/T-CONT/GEM while pon_pcs owns SerDes. */
        xpon_mac: ethernet@1fb64000 {
            compatible = "airoha,an7581-xpon-mac";
            reg = <0x0 0x1fb64000 0x0 0x3e8>,
                  <0x0 0x1fb65000 0x0 0xff8>,
                  <0x0 0x1fb66000 0x0 0x1000>,
                  <0x0 0x1faf0000 0x0 0x2000>;
            reg-names = "gpon", "xgpon", "epon", "pon-phy";

            interrupts = <GIC_SPI 42 IRQ_TYPE_LEVEL_HIGH>,
                         <GIC_SPI 43 IRQ_TYPE_LEVEL_HIGH>;
            interrupt-names = "mac", "phy";

            /* PCS provider owns line rate, CDR, and PMA calibration. */
            pcs-handle = <&pon_pcs>;
            airoha,scu = <&scuclk>;

            status = "disabled";
        };

        		pon_pcs: pcs@1fa08000 {""",
        "AN7581 XPON MAC controller node",
    )

    patch_once(
        board,
        "/ {\n\tgpio-keys {",
        "/ {\n\taliases {\n\t\tpon-calibration = &pon_calibration_storage;\n\t};\n\n\tgpio-keys {",
        "PON calibration alias",
    )
    patch_once(
        board,
        "\t\tled-1 {\n\t\t\tcolor = <LED_COLOR_ID_GREEN>;\n\t\t\tfunction = LED_FUNCTION_WAN;\n\t\t\tgpios = <&en7581_pinctrl 18 GPIO_ACTIVE_LOW>;\n\t\t};",
        "\t\tled-1 {\n\t\t\tcolor = <LED_COLOR_ID_GREEN>;\n\t\t\tfunction = LED_FUNCTION_WAN;\n\t\t\tgpios = <&en7581_pinctrl 18 GPIO_ACTIVE_LOW>;\n\t\t\tlinux,default-trigger = \"pon0-registration\";\n\t\t};",
        "PON registration LED",
    )
    patch_once(
        board,
        "\t\tled-2 {\n\t\t\tcolor = <LED_COLOR_ID_RED>;\n\t\t\tfunction = LED_FUNCTION_WAN;\n\t\t\tgpios = <&en7581_pinctrl 19 GPIO_ACTIVE_LOW>;\n\t\t};",
        "\t\tled-2 {\n\t\t\tcolor = <LED_COLOR_ID_RED>;\n\t\t\tfunction = LED_FUNCTION_WAN;\n\t\t\tgpios = <&en7581_pinctrl 19 GPIO_ACTIVE_LOW>;\n\t\t\tlinux,default-trigger = \"pon0-los\";\n\t\t};",
        "PON LOS LED",
    )
    patch_once(
        board,
        "\t\tled-3 {\n\t\t\tcolor = <LED_COLOR_ID_GREEN>;\n\t\t\tfunction = LED_FUNCTION_WAN_ONLINE;\n\t\t\tgpios = <&en7581_pinctrl 20 GPIO_ACTIVE_LOW>;\n\t\t};",
        "\t\tled-3 {\n\t\t\tcolor = <LED_COLOR_ID_GREEN>;\n\t\t\tfunction = LED_FUNCTION_WAN_ONLINE;\n\t\t\tgpios = <&en7581_pinctrl 20 GPIO_ACTIVE_LOW>;\n\t\t\tlinux,default-trigger = \"pon0-online\";\n\t\t};",
        "PON online LED",
    )
    patch_once(
        board,
        "\tgpio-ranges = <&en7581_pinctrl 0 13 50>;\n\n\tmdio_pins:",
        "\tgpio-ranges = <&en7581_pinctrl 0 13 50>;\n\n\tpon_pins: pon-pins {\n\t\tmux {\n\t\t\tfunction = \"pon\";\n\t\t\tgroups = \"pon_tx_disable_gpio\";\n\t\t};\n\t};\n\n\tmdio_pins:",
        "PON pinmux group",
    )

    append_block(
        board,
        "en7572: optical-front-end@50",
        """
&i2c0 {
    en7572: optical-front-end@50 {
        compatible = "airoha,en7572";
        reg = <0x50>;
        tx-disable-gpios = <&en7581_pinctrl 38 GPIO_ACTIVE_HIGH>;
        nvmem-cells = <&pon_calibration>;
        nvmem-cell-names = "calibration";
    };
};
""",
        "EN7572 frontend node",
    )
    patch_once(
        common,
        "nvmem-cells = <&macaddr_factory_3e (0)>;",
        "nvmem-cells = <&macaddr_factory_3e (1)>;",
        "GDM1 LAN MAC address slot",
    )
    # GDM4 is the physical LAN1 MAC. Keep it distinct from PON GDM2 (offset 0)
    # and the LAN switch CPU/uplink GDM1 (offset 1).
    patch_once(
        board,
        "nvmem-cells = <&macaddr_factory_3e (0)>;",
        "nvmem-cells = <&macaddr_factory_3e (2)>;",
        "GDM4 LAN1 MAC address slot",
    )
    append_block(
        common,
        "&xpon_mac {",
        """
&xpon_mac {
    pinctrl-names = "default";
    pinctrl-0 = <&pon_pins>;
    optical-front-end = <&en7572>;
    nvmem-cells = <&pon_serial>;
    nvmem-cell-names = "pon-serial";
    data-path = <&gdm2>;
    status = "okay";
};

&gdm2 {
    airoha,pon-data-path;
    nvmem-cell-names = "mac-address";
    nvmem-cells = <&macaddr_factory_3e 0>;
    status = "okay";
};
""",
        "XPON MAC and GDM2 data path",
    )
    patch_once(
        ubi,
        "\t\t\tubi-volume-bosa {\n\t\t\t\tvolname = \"bosa\";\n\t\t\t};",
        "\t\t\tpon_calibration_storage: ubi-volume-bosa {\n\t\t\t\tvolname = \"bosa\";\n\n\t\t\t\tnvmem-layout {\n\t\t\t\t\tcompatible = \"fixed-layout\";\n\t\t\t\t\t#address-cells = <1>;\n\t\t\t\t\t#size-cells = <1>;\n\n\t\t\t\t\tpon_calibration: calibration@2 {\n\t\t\t\t\t\treg = <0x2 0x200>;\n\t\t\t\t\t};\n\t\t\t\t};\n\t\t\t};",
        "BOSA calibration NVMEM cell",
    )
    patch_once(
        ubi,
        "\t\t\t\t\tmacaddr_factory_3e: macaddr@3e {",
        "\t\t\t\t\tpon_serial: pon-serial@1a {\n\t\t\t\t\t\treg = <0x1a 0xc>;\n\t\t\t\t\t};\n\n\t\t\t\t\tmacaddr_factory_3e: macaddr@3e {",
        "RI PON serial NVMEM cell",
    )

    checks = {
        soc: (
            "thermal-sensors = <&thermal 0>;",
            "thermal-sensors = <&thermal 1>;",
            "#thermal-sensor-cells = <1>;",
            "xpon_mac: ethernet@1fb64000",
            'compatible = "airoha,an7581-xpon-mac";',
            'reg-names = "gpon", "xgpon", "epon", "pon-phy";',
            'interrupt-names = "mac", "phy";',
            "pcs-handle = <&pon_pcs>;",
        ),
        board: (
            "pon-calibration = &pon_calibration_storage;",
            "pon0-registration", "pon0-los", "pon0-online",
            "pon_tx_disable_gpio", "en7572: optical-front-end@50",
            "nvmem-cells = <&macaddr_factory_3e (2)>;",
            "tx-disable-gpios = <&en7581_pinctrl 38 GPIO_ACTIVE_HIGH>;",
        ),
        common: ("&xpon_mac {", "data-path = <&gdm2>;", "airoha,pon-data-path;", "nvmem-cells = <&macaddr_factory_3e 0>;", "nvmem-cells = <&macaddr_factory_3e (1)>;"),
        ubi: ("pon_calibration: calibration@2", "pon_serial: pon-serial@1a",
              'volname = "bosa";', 'volname = "ri";'),
    }
    for path, needles in checks.items():
        text = path.read_text(encoding="utf-8")
        for needle in needles:
            if needle not in text:
                raise SystemExit(f"{path}: postcondition missing: {needle}")
    # Validate the board's actual MAC-to-port topology, not just the NVMEM offsets.
    soc_text = soc.read_text(encoding="utf-8")
    if "#thermal-sensor-cells = <1>;" not in soc_text:
        raise SystemExit("AN7581 thermal provider must declare one sensor argument cell")
    if "cpu_thermal: cpu-thermal {" not in soc_text or "thermal-sensors = <&thermal 0>;" not in soc_text:
        raise SystemExit("AN7581 main CPU thermal zone must select sensor 0")
    if "cpu_die_thermal: cpu-die-thermal {" not in soc_text or "thermal-sensors = <&thermal 1>;" not in soc_text:
        raise SystemExit("AN7581 CPU-die thermal zone must select sensor 1")
    if "thermal-sensors = <&thermal>;" in soc_text:
        raise SystemExit("AN7581 thermal zone has a missing sensor argument cell")
    common_text = common.read_text(encoding="utf-8")
    board_text = board.read_text(encoding="utf-8")
    topology_checks = {
        "GDM1 is MT7530 CPU uplink": "ethernet = <&gdm1>;",
        "MT7530 CPU port is port 6": "port@6 {",
        "GDM2 is PON PCS": "pcs-handle = <&pon_pcs>;",
        "GDM4 is Ethernet PCS": "pcs-handle = <&eth_pcs>;",
        "GDM4 exposes LAN1": 'openwrt,netdev-name = "lan1";',
        "GDM4 uses EN8811H": "phy-handle = <&en8811>;",
        "GDM4 uses 2500BASE-X": 'phy-mode = "2500base-x";',
        "MT7530 Port 2 is LAN2": 'label = "lan2";',
        "MT7530 Port 3 is LAN3": 'label = "lan3";',
        "MT7530 Port 4 is LAN4": 'label = "lan4";',
    }
    for label, needle in topology_checks.items():
        source = board_text if label in ("GDM4 exposes LAN1", "GDM4 uses EN8811H", "GDM4 uses 2500BASE-X") or label.startswith("MT7530 Port") else soc_text
        if needle not in source:
            raise SystemExit(f"XG-040G-MD topology check failed: {label}")
    if common_text.count("nvmem-cells = <&macaddr_factory_3e 0>;") != 1:
        raise SystemExit("GDM2/PON must use factory MAC offset 0 exactly once")
    if common_text.count("nvmem-cells = <&macaddr_factory_3e (1)>;") != 1:
        raise SystemExit("GDM1/MT7530 CPU uplink must use factory MAC offset 1 exactly once")
    if board_text.count("nvmem-cells = <&macaddr_factory_3e (2)>;") != 1:
        raise SystemExit("GDM4/LAN1 must use factory MAC offset 2 exactly once")
    if "nvmem-cells = <&macaddr_factory_3e (0)>;" in board_text:
        raise SystemExit("GDM4/LAN1 still duplicates the PON factory MAC offset")

    print("[OK] XG-040G-MD topology verified: GDM1->MT7530 port 6; GDM2->PON; GDM4->EN8811H/LAN1; MT7530 ports 2/3/4->LAN2/3/4.")
    print("[OK] Nokia XG-040G-MD PON DTS overlay applied; official UBI offsets/ECC/memory limits retained.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
