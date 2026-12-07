#!/usr/bin/env python3
"""Repair known Kconfig recursion defects in the pinned ImmortalWrt feeds."""
from pathlib import Path
import argparse
import sys


def replace_once(path: Path, old: str, new: str, description: str) -> None:
    text = path.read_text(encoding="utf-8")
    if old in text:
        if text.count(old) != 1:
            raise SystemExit(f"{description}: expected one occurrence, found {text.count(old)}")
        text = text.replace(old, new, 1)
        path.write_text(text, encoding="utf-8")
        print(f"[OK] patched {description}")
    elif new in text:
        print(f"[OK] already patched {description}")
    else:
        raise SystemExit(f"{description}: expected source context not found in {path}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    root = parser.parse_args().source.resolve()

    qt = root / "feeds/video/frameworks/qt5/qt5base/Config.in"
    fwknop = root / "feeds/packages/net/fwknop/Config.in"
    for path in (qt, fwknop):
        if not path.is_file():
            raise SystemExit(f"required feed Kconfig file is missing: {path}")

    # qt5base-gui depends on the OpenGL build option through its package
    # Makefile. The choice must not depend back on qt5base-gui.
    qt_old = (
        'choice' + "\\n"
        '    prompt "Which OpenGL variant to use"' + "\\n"
        '    default BUILD_qt5base-gui_OPENGL_NONE' + "\\n"
        '    depends on PACKAGE_qt5base-gui' + "\\n"
    )
    qt_new = (
        'choice' + "\\n"
        '    prompt "Which OpenGL variant to use"' + "\\n"
        '    default BUILD_qt5base-gui_OPENGL_NONE' + "\\n"
    )
    replace_once(qt, qt_old, qt_new, "qt5base OpenGL choice recursion")

    # This menu dependency propagates PACKAGE_fwknopd into FWKNOPD_GPG.
    # luci-app-fwknopd selects fwknopd while depending on FWKNOPD_GPG,
    # closing a recursive dependency. Keep the feature switch independent.
    fw_old = 'menu "Configuration"' + "\\n" + '\\tdepends on PACKAGE_fwknopd || PACKAGE_fwknop' + "\\n"
    fw_new = 'menu "Configuration"' + "\\n"
    replace_once(fwknop, fw_old, fw_new, "fwknop GPG option recursion")

    qt_text = qt.read_text(encoding="utf-8")
    choice = qt_text.split("choice", 1)[1].split("endchoice", 1)[0]
    if "depends on PACKAGE_qt5base-gui" in choice:
        raise SystemExit("qt5base OpenGL choice still depends on qt5base-gui")
    fw_text = fwknop.read_text(encoding="utf-8")
    if 'depends on PACKAGE_fwknopd || PACKAGE_fwknop' in fw_text:
        raise SystemExit("fwknop configuration menu still has the recursive package dependency")

    print("[OK] Kconfig recursion guards passed (qt5base, fwknop)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
