# XG-040G-MD patch policy

No speculative kernel, NAND, U-Boot or PPE patches are included.

Add patches only after reviewing the exact source base and kernel version, checking AN7581 DTS/Kconfig/Makefile/driver code, confirming no AN7583-only assumptions, building and booting on the exact device, testing PON/EN8811H/PPPoE/IPv4/IPv6/PPE counters, and documenting recovery. Do not copy Linux 6.12 patches into Linux 6.18 without rebasing and reviewing each hunk.


The separate AN7581 kernel/PPE reference is pinned to [wuziwei/ponwrt-AN7581](https://github.com/wuziwei/ponwrt-AN7581) commit `f3c09fa03243b697a74cc2e2acf0b4dbd53ece65`. This legacy branch still builds from its existing PonWrt base and does not silently transplant the newer ImmortalWrt overlay patch series; that port requires a separate patch-order and full CI review.
