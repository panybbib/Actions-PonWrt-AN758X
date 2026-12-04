#!/usr/bin/env python3
"""Patch LuCI nftables status to detect only the iptables-legacy backend."""
from pathlib import Path
import argparse

parser = argparse.ArgumentParser()
parser.add_argument("--source", type=Path, required=True,
                    help="OpenWrt/ImmortalWrt source root")
args = parser.parse_args()

target = (args.source / "feeds/luci/modules/luci-mod-status/htdocs/"
          "luci-static/resources/view/status/nftables.js")
if not target.is_file():
    raise SystemExit(f"LuCI nftables status source not found: {target}")

content = target.read_text(encoding="utf-8")
fallback4 = "return L.resolveDefault(fs.exec_direct('/usr/sbin/iptables-save'), '');"
fallback6 = "return L.resolveDefault(fs.exec_direct('/usr/sbin/ip6tables-save'), '');"

if fallback4 in content or fallback6 in content:
    if content.count(fallback4) != 1 or content.count(fallback6) != 1:
        raise SystemExit("Unexpected LuCI legacy-detection code; refusing partial patch")
    # Absence of the legacy-specific binary means no legacy rules can be
    # positively established. Never substitute iptables-nft save output.
    content = content.replace(fallback4, "return '';", 1)
    content = content.replace(fallback6, "return '';", 1)
elif ("fs.exec_direct('/usr/sbin/iptables-legacy-save')" not in content or
      "fs.exec_direct('/usr/sbin/ip6tables-legacy-save')" not in content):
    raise SystemExit("LuCI legacy-detection source differs from the reviewed upstream layout")

if "fs.exec_direct('/usr/sbin/iptables-save')" in content or "fs.exec_direct('/usr/sbin/ip6tables-save')" in content:
    raise SystemExit("Unsafe fallback to iptables-nft save remains in LuCI source")

target.write_text(content, encoding="utf-8")
verified = target.read_text(encoding="utf-8")
if "fs.exec_direct('/usr/sbin/iptables-legacy-save')" not in verified:
    raise SystemExit("IPv4 legacy backend probe missing after patch")
if "fs.exec_direct('/usr/sbin/ip6tables-legacy-save')" not in verified:
    raise SystemExit("IPv6 legacy backend probe missing after patch")
if "fs.exec_direct('/usr/sbin/iptables-save')" in verified or "fs.exec_direct('/usr/sbin/ip6tables-save')" in verified:
    raise SystemExit("iptables-nft fallback unexpectedly remains")
print("[OK] LuCI legacy warning now checks only iptables-legacy-save/ip6tables-legacy-save")
