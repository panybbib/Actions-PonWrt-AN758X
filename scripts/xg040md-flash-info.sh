#!/bin/sh
# Read-only NAND/MTD/UBI identification; no write/erase commands.
set -u
echo "===== MTD partitions ====="; cat /proc/mtd 2>/dev/null || true
echo; echo "===== MTD geometry / ECC ====="
for d in /sys/class/mtd/mtd*; do [ -d "$d" ] || continue; echo "--- $d ---"; for f in name type size erasesize writesize subpagesize oobsize ecc_strength ecc_step_size; do [ -r "$d/$f" ] && { printf '%s=' "$f"; cat "$d/$f"; }; done; done
echo; echo "===== NAND / ECC messages ====="; dmesg 2>/dev/null | grep -Ei 'nand|spi-nand|jedec|ecc|oob|flash|ubi' | tail -200 || true
echo; echo "===== UBI metadata ====="; if command -v ubinfo >/dev/null 2>&1; then ubinfo -a 2>/dev/null || true; else echo "ubinfo not installed"; fi
echo; echo "===== UBI sysfs ====="
for d in /sys/class/ubi/ubi*; do [ -d "$d" ] || continue; echo "--- $d ---"; for f in name mtd_num volumes_count eraseblock_size total_eraseblocks reserved_for_bad; do [ -r "$d/$f" ] && { printf '%s=' "$f"; cat "$d/$f"; }; done; done
echo "READ-ONLY ONLY: private calibration partitions are not dumped or modified."
