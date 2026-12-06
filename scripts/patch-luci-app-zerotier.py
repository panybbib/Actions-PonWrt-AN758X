#!/usr/bin/env python3
"""Expose per-network enable/disable in the pinned ZeroTier LuCI package."""

from pathlib import Path
import sys

def replace_once(path: Path, old: str, new: str, label: str) -> None:
    text = path.read_text(encoding="utf-8")
    if new in text:
        print(f"[ZeroTier] {label}: already patched")
        return
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"[ZeroTier] {label}: expected one patch anchor, found {count}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")
    print(f"[ZeroTier] {label}: patched")

if len(sys.argv) != 2:
    raise SystemExit("usage: patch-luci-app-zerotier.py <luci-app-zerotier-directory>")

package = Path(sys.argv[1])
rpc = package / "root/usr/libexec/rpcd/luci.zerotier"
overview = package / "htdocs/luci-static/resources/view/zerotier/overview.js"

for path in (rpc, overview):
    if not path.is_file():
        raise SystemExit(f"[ZeroTier] required source file is missing: {path}")

replace_once(
    rpc,
    'readonly EXTENDED_FEATURES_OPENWRT="\n"\n',
    'readonly EXTENDED_FEATURES_OPENWRT="\nnetwork_enabled:23.05\n"\n',
    "OpenWrt feature detection",
)

replace_once(
    overview,
    """\t\tif (hasFeature(features, 'network_enabled')) {
\t\t\to = s.option(form.Flag, 'enabled', _('Enable'), _('Join this ZeroTier network when the service is running.'));
\t\t\to.default = o.enabled;
\t\t\to.editable = true;
\t\t}
""",
    """\t\tif (hasFeature(features, 'network_enabled')) {
\t\t\to = s.option(form.Flag, 'enabled', _('Enable'), _('Join this ZeroTier network when the service is running.'));
\t\t\to.enabled = '1';
\t\t\to.disabled = '0';
\t\t\to.default = '1';
\t\t\to.rmempty = false;
\t\t\to.editable = true;
\t\t}
""",
    "network enabled flag",
)

rpc_text = rpc.read_text(encoding="utf-8")
ui_text = overview.read_text(encoding="utf-8")
if "network_enabled:23.05" not in rpc_text:
    raise SystemExit("[ZeroTier] network_enabled is not advertised by rpcd")
if "o.default = '1';" not in ui_text or "o.disabled = '0';" not in ui_text:
    raise SystemExit("[ZeroTier] LuCI network flag defaults are incomplete")
