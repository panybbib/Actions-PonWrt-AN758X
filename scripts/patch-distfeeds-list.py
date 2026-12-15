#!/usr/bin/env python3
"""Pin the generated APK distfeeds.list to the supported Vsean snapshots."""

from __future__ import annotations

import argparse
import re
from pathlib import Path


REPOSITORIES = (
    "https://mirrors.vsean.net/openwrt/snapshots/targets/airoha/an7581/packages/packages.adb",
    "https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/base/packages.adb",
    "https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/luci/packages.adb",
    "https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/packages/packages.adb",
    "https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/routing/packages.adb",
    "https://mirrors.vsean.net/openwrt/snapshots/packages/aarch64_cortex-a53/telephony/packages.adb",
)


def render_macro() -> str:
    lines = ["define FeedSourcesAppendAPK", "( \\"]
    lines.extend(f"  echo '{url}'; \\" for url in REPOSITORIES)
    lines.extend([") >> $(1)", "endef"])
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Replace the generated APK feed list with the six supported Vsean feeds."
    )
    parser.add_argument("--source", default=".", help="OpenWrt/ImmortalWrt source root")
    args = parser.parse_args()

    source = Path(args.source).resolve()
    feeds_mk = source / "include" / "feeds.mk"
    base_files_mk = source / "package" / "base-files" / "Makefile"

    if not feeds_mk.is_file() or not base_files_mk.is_file():
        raise SystemExit(f"[distfeeds] Not an OpenWrt source tree: {source}")

    base_files_text = base_files_mk.read_text(encoding="utf-8")
    if "FeedSourcesAppendAPK" not in base_files_text:
        print("[distfeeds] This source does not generate APK distfeeds.list; skipping")
        return 0

    feeds_text = feeds_mk.read_text(encoding="utf-8")
    pattern = re.compile(
        r"(?ms)^define FeedSourcesAppendAPK[ \t]*\r?\n.*?^endef[ \t]*"
    )
    matches = list(pattern.finditer(feeds_text))
    if len(matches) != 1:
        raise SystemExit(
            "[distfeeds] Expected exactly one FeedSourcesAppendAPK macro in "
            f"{feeds_mk}; found {len(matches)}"
        )

    expected = render_macro()
    current = matches[0].group(0)
    if current == expected:
        print("[distfeeds] FeedSourcesAppendAPK already uses the six Vsean repositories")
        return 0

    updated = feeds_text[:matches[0].start()] + expected + feeds_text[matches[0].end():]
    feeds_mk.write_text(updated, encoding="utf-8")

    verified = list(pattern.finditer(feeds_mk.read_text(encoding="utf-8")))
    if len(verified) != 1 or verified[0].group(0) != expected:
        raise SystemExit("[distfeeds] Verification failed after updating FeedSourcesAppendAPK")

    for url in REPOSITORIES:
        if verified[0].group(0).count(url) != 1:
            raise SystemExit(f"[distfeeds] Expected exactly one occurrence of {url}")

    print("[distfeeds] Replaced generated APK distfeeds.list with exactly six Vsean repositories")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
