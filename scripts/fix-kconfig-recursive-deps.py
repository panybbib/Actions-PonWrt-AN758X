#!/usr/bin/env python3
"""Repair recursive Kconfig dependencies in the pinned ImmortalWrt feeds."""
from pathlib import Path
import argparse
import sys


def replace_once(path: Path, old: str, new: str, description: str) -> None:
    text = path.read_text(encoding="utf-8")
    if text.count(old) == 1:
        text = text.replace(old, new, 1)
        path.write_text(text, encoding="utf-8")
        print(f"[OK] patched {description}")
    elif text.count(new) == 1 and old not in text:
        print(f"[OK] already patched {description}")
    else:
        raise SystemExit(f"{description}: expected exactly one old/new block in {path}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    root = parser.parse_args().source.resolve()
    qt = root / "feeds/video/frameworks/qt5/qt5base/Config.in"
    fw_config = root / "feeds/packages/net/fwknop/Config.in"
    fw_makefile = root / "feeds/packages/net/fwknop/Makefile"
    for path in (qt, fw_config, fw_makefile):
        if not path.is_file():
            raise SystemExit(f"required feed file is missing: {path}")

    replace_once(qt,
        'config BUILD_qt5base-gui_DRM\n    bool "Include DRM support"\n    depends on PACKAGE_qt5base-gui\n    default y\n',
        'config BUILD_qt5base-gui_DRM\n    bool "Include DRM support"\n    default y\n',
        "qt5base DRM option recursion")
    replace_once(qt,
        'choice\n    prompt "Which OpenGL variant to use"\n    default BUILD_qt5base-gui_OPENGL_NONE\n    depends on PACKAGE_qt5base-gui\n',
        'choice\n    prompt "Which OpenGL variant to use"\n    default BUILD_qt5base-gui_OPENGL_NONE\n',
        "qt5base OpenGL choice recursion")
    replace_once(fw_config,
        'menu "Configuration"\n\tdepends on PACKAGE_fwknopd || PACKAGE_fwknop\n',
        'menu "Configuration"\n',
        "fwknop configuration menu recursion")
    replace_once(fw_config,
        'config FWKNOPD_GPG\n\tbool "Enable GPG support"\n\tselect PACKAGE_gnupg2\n\tdefault n\n',
        'config FWKNOPD_GPG\n\tbool "Enable GPG support"\n\tdepends on PACKAGE_gnupg2 && PACKAGE_gnupg2-utils && PACKAGE_libgpgme\n\tdefault n\n',
        "fwknop GPG prerequisite direction")

    gpg_deps = '+FWKNOPD_GPG:gnupg2 +FWKNOPD_GPG:gnupg2-utils +FWKNOPD_GPG:libgpgme'
    make_text = fw_makefile.read_text(encoding="utf-8")
    count = make_text.count(gpg_deps)
    if count == 3:
        fw_makefile.write_text(make_text.replace(gpg_deps, ""), encoding="utf-8")
    elif count != 0 or "FWKNOPD_GPG:" in make_text:
        raise SystemExit(f"fwknop Makefile: expected three or zero recursive GPG dependency groups, found {count}")

    qt_text = qt.read_text(encoding="utf-8")
    drm = qt_text.split("config BUILD_qt5base-gui_DRM", 1)[1].split("\nconfig ", 1)[0]
    choice = qt_text.split("choice", 1)[1].split("endchoice", 1)[0]
    if "depends on PACKAGE_qt5base-gui" in drm or "depends on PACKAGE_qt5base-gui" in choice:
        raise SystemExit("qt5base DRM/OpenGL recursive package dependency remains")
    fw_text = fw_config.read_text(encoding="utf-8")
    if "select PACKAGE_gnupg2" in fw_text or "depends on PACKAGE_fwknopd || PACKAGE_fwknop" in fw_text:
        raise SystemExit("fwknop Kconfig package dependency loop remains")
    if "depends on PACKAGE_gnupg2 && PACKAGE_gnupg2-utils && PACKAGE_libgpgme" not in fw_text:
        raise SystemExit("fwknop GPG prerequisites are not explicit")
    if "FWKNOPD_GPG:" in fw_makefile.read_text(encoding="utf-8"):
        raise SystemExit("fwknop Makefile still adds recursive GPG package edges")
    print("[OK] Kconfig recursion checks passed (qt5base DRM/OpenGL, fwknop GPG)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
