#!/usr/bin/env python3
"""Make ZeroTier persistent-path handling safe and keep fw4 includes present."""

from pathlib import Path
import sys

def replace_once(path: Path, old: str, new: str, label: str) -> None:
    text = path.read_text(encoding="utf-8")
    if new in text:
        print(f"[ZeroTier] {label}: already patched")
        return
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"[ZeroTier] {label}: expected one patch anchor, found {count}: {path}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")
    print(f"[ZeroTier] {label}: patched")

if len(sys.argv) != 3:
    raise SystemExit("usage: patch-zerotier-runtime.py <zerotier-init> <zerotier-fw4>")

init = Path(sys.argv[1])
fw4 = Path(sys.argv[2])
for path in (init, fw4):
    if not path.is_file():
        raise SystemExit(f"[ZeroTier] required runtime source is missing: {path}")

old_path_block = """\t# Remove existing link or folder
\trm -rf "@CONFIG_PATH@"

\t# Create link or copy files from config_path to CONFIG_PATH
\tif [ -n "@config_path@" ] && [ "@config_path@" != "@CONFIG_PATH@" ]; then
\t\t[ -d "@config_path@" ] || mkdir -p "@config_path@"

\t\tif [ "@copy_config_path@" -eq 1 ]; then
\t\t\tcp -r "@config_path@" "@CONFIG_PATH@"
\t\telse
\t\t\tln -s "@config_path@" "@CONFIG_PATH@"
\t\tfi
\tfi
"""
new_path_block = """\t# Keep the ZeroTier state directory persistent. Only change the link when
\t# an explicit config_path is configured; never delete the daemon state on
\t# an ordinary restart.
\tif [ -n "@config_path@" ] && [ "@config_path@" != "@CONFIG_PATH@" ]; then
\t\t[ -d "@config_path@" ] || mkdir -p "@config_path@"

\t\tif [ "@copy_config_path@" -eq 1 ]; then
\t\t\trm -rf "@CONFIG_PATH@"
\t\t\tcp -a "@config_path@" "@CONFIG_PATH@"
\t\telif [ -L "@CONFIG_PATH@" ]; then
\t\t\tcurrent_config_path="$(readlink -f "@CONFIG_PATH@")"
\t\t\tdesired_config_path="$(readlink -f "@config_path@")"
\t\t\tif [ "@current_config_path@" != "@desired_config_path@" ]; then
\t\t\t\trm -f "@CONFIG_PATH@"
\t\t\t\tln -s "@config_path@" "@CONFIG_PATH@"
\t\t\tfi
\t\telif [ -e "@CONFIG_PATH@" ]; then
\t\t\techo "ZeroTier CONFIG_PATH exists as a real directory; refusing to replace it with @config_path@" 1>&2
\t\t\treturn 1
\t\telse
\t\t\tln -s "@config_path@" "@CONFIG_PATH@"
\t\tfi
\telse
\t\t[ -d "@CONFIG_PATH@" ] || mkdir -p "@CONFIG_PATH@"
\tfi
"""
for name in ("CONFIG_PATH", "config_path", "copy_config_path", "current_config_path", "desired_config_path"):
    token = "@" + name + "@"
    value = "$" + "{" + name + "}"
    old_path_block = old_path_block.replace(token, value)
    new_path_block = new_path_block.replace(token, value)
replace_once(init, old_path_block, new_path_block, "persistent config path")

old_stop = """stop_service() {
\trm -rf "@CONFIG_PATH@" "@RUN_PATH@"
\tfw4 reload >"/dev/null" 2>&1
}
""".replace("@CONFIG_PATH@", "$" + "{CONFIG_PATH}").replace("@RUN_PATH@", "$" + "{RUN_PATH}")
new_stop = """stop_service() {
\t# CONFIG_PATH contains persistent identity, peer and network state. Do not
\t# remove it while the daemon is shutting down.
\trm -rf "@RUN_PATH@"
\tmkdir -p "@RUN_PATH@/_fw4"
\ttouch "@RUN_PATH@/_fw4/input.nft" "@RUN_PATH@/_fw4/srcnat.nft" "@RUN_PATH@/_fw4/forward.nft"
\tfw4 reload >"/dev/null" 2>&1
}
""".replace("@RUN_PATH@", "$" + "{RUN_PATH}")
replace_once(init, old_stop, new_stop, "stop preserves persistent state")

old_fw = """FW_PATH="/var/run/zerotier-one/_fw4"
[ -d "$FW_PATH" ] || mkdir -p "$FW_PATH"
"""
new_fw = """FW_PATH="/var/run/zerotier-one/_fw4"
[ -d "$FW_PATH" ] || mkdir -p "$FW_PATH"
# fw4 includes all three files unconditionally; keep empty files present when
# a corresponding per-network firewall feature is disabled.
touch "$FW_PATH/input.nft" "$FW_PATH/srcnat.nft" "$FW_PATH/forward.nft"
"""
replace_once(fw4, old_fw, new_fw, "fw4 include placeholders")
