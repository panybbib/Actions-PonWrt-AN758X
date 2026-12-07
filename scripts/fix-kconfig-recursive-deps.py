#!/usr/bin/env python3
"""Repair known Kconfig recursion defects in the pinned ImmortalWrt feeds.

The affected options are build-time feature switches. Their parent menus/choices
must not depend on the package symbols whose package dependencies reference
those same feature switches.
"""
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

    # qt5base-gui depends on BUILD_qt5base-gui_OPENGL_OPENGLES2 through its
    # package Makefile. Making that choice depend on qt5base-gui creates the
    # reverse edge and therefore a recursive Kconfig dependency.
    replace_once(
        qt,
        'choice\n    prompt "Which OpenGL variant to use"\n'
        '    default BUILD_qt5base-gui_OPENGL_NONE\n'
        '    depends on PACKAGE_qt5base-gui\n',
        'choice\n    prompt "Which OpenGL variant to use"\n'
        '    default BUILD_qt5base-gui_OPENGL_NONE\n',
        "qt5base OpenGL choice recursion",
    )

    # The fwknop menu-level package dependency propagates to FWKNOPD_GPG.
    # luci-app-fwknopd selects fwknopd while depending on FWKNOPD_GPG, so this
    # menu dependency closes a Kconfig cycle. The option remains a global
    # build-time feature switch; its package-level effects are still guarded
    # by fwknop's conditional DEPENDS expressions.
    replace_once(
        fwknop,
        'menu "Configuration"\n\tdepends on PACKAGE_fwknopd || PACKAGE_fwknop\n',
        'menu "Configuration"\n',
        "fwknop GPG option recursion",
    )

    qt_text = qt.read_text(encoding="utf-8")
    choice = qt_text.split("choice", 1)[1].split("endchoice", 1)[0]
    if "depends on PACKAGE_qt5base-gui" in choice:
        raise SystemExit("qt5base OpenGL choice still depends on qt5base-gui")
    fw_text = fwknop.read_text(encoding="utf-8")
    if 'menu "Configuration"\n\tdepends on PACKAGE_fwknopd || PACKAGE_fwknop' in fw_text:
        raise SystemExit("fwknop configuration menu still has the recursive package dependency")

    print("[OK] Kconfig recursion guards passed (qt5base, fwknop)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
