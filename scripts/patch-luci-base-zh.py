#!/usr/bin/env python3
"""Complete Simplified Chinese translations for LuCI's odhcpd-generated IPv6 status."""
from pathlib import Path
import re
import sys

def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch-luci-base-zh.py <luci-feed-directory>")
    po = Path(sys.argv[1]) / "modules/luci-base/po/zh_Hans/base.po"
    if not po.is_file():
        raise SystemExit(f"missing LuCI Simplified Chinese catalogue: {po}")
    text = po.read_text(encoding="utf-8")
    translations = {
        "Self-generated IPv6 Addresses": "自行生成的 IPv6 地址",
        "No self-generated addresses found": "未发现自行生成的地址",
    }
    for msgid, msgstr in translations.items():
        qid = msgid.replace("\\", "\\\\").replace('"', '\\"')
        qstr = msgstr.replace("\\", "\\\\").replace('"', '\\"')
        pattern = re.compile(r'(^msgid "' + re.escape(qid) + r'"\\nmsgstr )""', re.M)
        if pattern.search(text):
            text = pattern.sub(lambda m: m.group(1) + '"' + qstr + '"', text, count=1)
        elif not re.search(r'^msgid "' + re.escape(qid) + r'"$', text, re.M):
            text += '\\nmsgid "' + qid + '"\\nmsgstr "' + qstr + '"\\n'
    for msgid, msgstr in translations.items():
        qid = msgid.replace("\\", "\\\\").replace('"', '\\"')
        qstr = msgstr.replace("\\", "\\\\").replace('"', '\\"')
        if not re.search(r'^msgid "' + re.escape(qid) + r'"\\nmsgstr "' + re.escape(qstr) + r'"$', text, re.M):
            raise SystemExit(f"translation verification failed: {msgid}")
    po.write_text(text, encoding="utf-8")
    print("[OK] LuCI odhcpd self-generated IPv6 status strings translated")

if __name__ == "__main__":
    main()
