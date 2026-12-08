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
        raise SystemExit(
            f"{description}: expected exactly one old or new source block "
            f"(old={text.count(old)}, new={text.count(new)}) in {path}"
        )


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

    drm_old = (
        'config BUILD_qt5base-gui_DRM\n'
        '    bool "Include DRM support"\n'
        '    depends on PACKAGE_qt5base-gui\n'
        '    default y\n'
    )
    drm_new = (
        'config BUILD_qt5base-gui_DRM\n'
        '    bool "Include DRM support"\n'
        '    default y\n'
    )
    replace_once(qt, drm_old, drm_new, "qt5base DRM option recursion")

    choice_old = (
        'choice\n'
        '    prompt "Which OpenGL variant to use"\n'
        '    default BUILD_qt5base-gui_OPENGL_NONE\n'
        '    depends on PACKAGE_qt5base-gui\n'
    )
    choice_new = (
        'choice\n'
        '    prompt "Which OpenGL variant to use"\n'
        '    default BUILD_qt5base-gui_OPENGL_NONE\n'
    )
    replace_once(qt, choice_old, choice_new, "qt5base OpenGL choice recursion")

    menu_old = (
        'menu "Configuration"\n'
        '\tdepends on PACKAGE_fwknopd || PACKAGE_fwknop\n'
    )
    menu_new = 'menu "Configuration"\n'
    replace_once(fw_config, menu_old, menu_new, "fwknop configuration menu recursion")

    gpg_old = (
        'config FWKNOPD_GPG\n'
        '\tbool "Enable GPG support"\n'
        '\tselect PACKAGE_gnupg2\n'
        '\tdefault n\n'
    )
    gpg_new = (
        'config FWKNOPD_GPG\n'
        '\tbool "Enable GPG support"\n'
        '\tdepends on PACKAGE_gnupg2 && PACKAGE_gnupg2-utils && PACKAGE_libgpgme\n'
        '\tdefault n\n'
    )
    replace_once(fw_config, gpg_old, gpg_new, "fwknop GPG prerequisite direction")

    gpg_deps = (
        '+FWKNOPD_GPG:gnupg2 +FWKNOPD_GPG:gnupg2-utils +FWKNOPD_GPG:libgpgme'
    )
    make_text = fw_makefile.read_text(encoding="utf-8")
    count = make_text.count(gpg_deps)
    if count == 3:
        make_text = make_text.replace(gpg_deps, "")
        fw_makefile.write_text(make_text, encoding="utf-8")
        print("[OK] removed recursive conditional GPG package dependencies")
    elif count == 0 and "FWKNOPD_GPG:" not in make_text:
        print("[OK] recursive conditional GPG package dependencies already removed")
    else:
        raise SystemExit(
            "fwknop package Makefile: expected exactly three conditional GPG "
            f"dependency groups (found {count})"
        )

    qt_text = qt.read_text(encoding="utf-8")
    drm_block = qt_text.split("config BUILD_qt5base-gui_DRM", 1)[1].split(
        "\nconfig ", 1
    )[0]
    choice_block = qt_text.split("choice", 1)[1].split("endchoice", 1)[0]
    if "depends on PACKAGE_qt5base-gui" in drm_block:
        raise SystemExit("qt5base DRM option still depends on qt5base-gui")
    if "depends on PACKAGE_qt5base-gui" in choice_block:
        raise SystemExit("qt5base OpenGL choice still depends on qt5base-gui")

    fw_text = fw_config.read_text(encoding="utf-8")
    if "select PACKAGE_gnupg2" in fw_text:
        raise SystemExit("fwknop GPG option still selects gnupg2")
    if "depends on PACKAGE_fwknopd || PACKAGE_fwknop" in fw_text:
        raise SystemExit("fwknop configuration menu still depends on daemon/client")
    if "depends on PACKAGE_gnupg2 && PACKAGE_gnupg2-utils && PACKAGE_libgpgme" not in fw_text:
        raise SystemExit("fwknop GPG option does not declare its explicit prerequisites")

    fw_make_text = fw_makefile.read_text(encoding="utf-8")
    if "FWKNOPD_GPG:" in fw_make_text:
        raise SystemExit("fwknop package Makefile still has conditional GPG package edges")

    print("[OK] Kconfig recursion checks passed (qt5base DRM/OpenGL, fwknop GPG)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
