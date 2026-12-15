# AN7581 experimental hardware-feature review

> Branch: `experiment/an7581-combined`  
> Integration baseline: `XG-040G-MD-custom` + `experiment/an7581-community-tuning` + `experiment/an7581-hw-risk-review`  
> Upstream: `pbs05/ponwrt@f6977f2947eb355b106470354feae3d14868fbdd`  
> Status: **compile/runtime validation pending; do not merge into the stable build branch yet.**

This branch isolates optional experiments from `XG-040G-MD-custom`. It does not alter BL2/FIP/U-Boot, MTD layout, `ri`/ `bosa` calibration data, PON identity data, or the MD DTS interrupt definitions.

The combined experiment enables `flow_offloading=1` and `flow_offloading_hw=1` while leaving `packet_steering=0`. Optional `CONFIG_NET_AIROHA_FLOW_STATS` remains disabled in the AN7581 kernel fragment; statistics instrumentation is not treated as a prerequisite for PPE offload.

## Decision summary

| Candidate | Decision in this branch | Risk | Reason / gate |
|---|---|---:|---|
| Fixed 1.4 GHz CPU overclock | Not implemented | Critical | AN7581 DTS OPP table tops out at 1.2 GHz and uses the Airoha CPU power-domain/SMCC path. No evidence that secure firmware accepts a 1.4 GHz level or that voltage/thermal limits support it. |
| 300,000 conntrack entries and sysctl bundle | Not enabled | High | A fixed table limit can reserve/consume substantial kernel memory and alter hash-chain pressure, timeout behavior and reclaim load. No measured concurrent-flow requirement or RAM budget was supplied. |
| EIP93 hardware crypto | Enabled only on this experimental branch | Medium-high | AN7581 DTS contains `inside-secure,safexcel-eip93ies` at `0x1fb70000`, IRQ SPI 44; upstream `crypto.mk` provides `kmod-crypto-hw-eip93` for `TARGET_airoha`. This establishes a plausible hardware/driver match, not successful runtime acceleration. |
| nft software + Airoha PPE hardware flow offload | Enabled for this experimental branch only | Medium-high | Tests the complete flowtable-to-PPE path while keeping optional `CONFIG_NET_AIROHA_FLOW_STATS` disabled; requires runtime proof of PPE binding and packet-ordering/VoIP/IPTV stability. Stable branch remains unchanged. |
| Bulk GPIO export / forced GPIO scripts | Not implemented | Critical | Board DTS assigns GPIO0 reset; GPIO17-20 LEDs; GPIO24 USB 5V enable; GPIO31 EN8811H reset; GPIO38 optical TX-disable; GPIO34/35 USB LEDs; GPIO44-46 PHY LED mux. Blind export or writes can conflict with active kernel consumers and optical/PHY control. |
| Delete/rewrite DTS interrupts | Explicitly prohibited | Critical | MD DTS assigns switch PHY2/3/4 interrupts. It documents that MD uses PHY2 link-change IRQ; TF removes the property and relies on phylib polling. Blanket deletion is not a safe generic workaround. |

## EIP93 experiment

The experimental profile adds:

```
CONFIG_PACKAGE_kmod-crypto-hw-eip93=y
```

The upstream package definition enables `CONFIG_CRYPTO_DEV_EIP93` and its dependencies. The AN7581 SoC DTS already describes the EIP93-compatible device and interrupt. The driver is therefore worth compiling and testing independently.

This does **not** mean all encryption workloads will use EIP93. Linux Crypto API algorithm registration, priority/selection, algorithm coverage, fallback behavior and application interfaces must be checked. Do not claim that OpenSSL TLS, WireGuard, ZeroTier or IPsec is accelerated merely because the module loads. The reference project's `libopenssl-devcrypto` selection is intentionally not copied: user-space engine availability/configuration is a separate test.

### Required runtime checks

1. Confirm `crypto-hw-eip93` loads without probe, DMA, IRQ or reset errors.
2. Inspect `dmesg`, `/proc/interrupts`, `/proc/crypto` and the registered driver names/priorities.
3. Run crypto self-tests / `cryptsetup` or AF_ALG test workloads only where supported; compare software and hardware algorithm results.
4. Measure CPU utilization, throughput, latency and errors for AES-CBC/CTR and HMAC-SHA1/SHA256 combinations supported by the driver.
5. Repeat with module disabled/unloaded as a control; test reboot, sustained load and simultaneous PPPoE/PPE traffic.
6. Verify no regression to PON registration, OMCI, PPPoE, NPU/PPE forwarding or thermal behavior.

If the driver fails to probe cleanly, causes kernel warnings, or degrades PON/NPU stability, disable the package and retain the baseline.

## Deferred candidates

### CPU frequency / direct PLL overclock (experimental only)

The AN7581 base DTS declares OPPs from 500 MHz through 1.2 GHz and connects CPU performance to `airoha,en7581-cpufreq` / SMCC OPP levels. Both branches retain the SoC Status direct ARM CPU PLL control: stable mode caps it at 1400 MHz, while the combined experimental branch caps it at 1500 MHz and adds an explicit opt-in file gate.

The experimental RPC is **disabled by default**. After boot, deliberate opt-in requires creating `/etc/airoha-npu-overclock.enabled`; remove that file to disable the operation again. The UI/backend input ceiling is 1500 MHz. Upstream v1.3.1 still marks 1400 MHz as the highest tested frequency, so requests from 1400 to 1500 MHz require explicit confirmation and remain unvalidated on this board. This limit is a software guardrail, not a safe operating-frequency certification. The implementation changes the ARM CPU PLL registers directly and has no voltage/AVS control; it does not change the NPU accelerator clock, extend the DTS OPP table or prove that the installed BL31 firmware supports the selected operating point. A failed transition may hang the router or require hardware recovery. A failed transition may hang the router or require hardware recovery.

Do not enable this on a production gateway. Before any board test, back up configuration and flash/recovery data, establish serial/UART recovery, confirm the exact BL31 variant, and test conservative frequency steps with cold boots, sustained CPU stress, thermal monitoring, PON registration/OMCI, PPPoE redial and concurrent PPE forwarding. Compile success and PLL readback alone are not stability evidence. Keep the feature disabled unless full runtime testing demonstrates repeatable stability and acceptable thermals.

### Conntrack capacity

The upstream default conntrack sysctl file sets accounting/checksum/timeouts but does not set `nf_conntrack_max=300000`. Do not assume the reference project's generated config proves that 300k is safe. First measure:
- physical RAM and free/available memory under normal services;
- baseline and peak `nf_conntrack_count`;
- memory per tracked flow and slab usage;
- expected simultaneous TCP/UDP/NAT flows;
- hashsize/bucket distribution, insertion failures and eviction/drop counters.

Only then consider a reversible test setting. Increase in stages (for example, 65k -> 100k -> 150k) and record memory pressure, OOM events, CPU/softirq and connection creation rate. A 300k limit should be the final stress point, not the default. Do not tune hashsize independently without understanding the kernel module's allocation and boot-time parameter behavior.

### GPIO

Do not create an automatic GPIO sweep/export script. Use the existing DTS consumers and the kernel GPIO character-device interface for read-only discovery. Any future board-specific control must identify the exact signal, active polarity, pinmux owner, reset state and safe electrical level, and must avoid GPIOs already claimed by LED, regulator, PHY reset or optical frontend drivers.

### DTS interrupts

Keep the MD DTS interrupt declarations unchanged. If a specific IRQ malfunction is reproduced, inspect the switch interrupt-controller mapping, PHY IRQ status/ack path, interrupt polarity/trigger type and driver handling. A targeted correction must be supported by logs and board-level evidence; removing every `interrupts` line is not an acceptable diagnostic fix.

## Build and merge gates

- Run shell/YAML/config syntax checks and `make defconfig`; verify `CONFIG_PACKAGE_kmod-crypto-hw-eip93=y` survives dependency resolution.
- Complete a full firmware compile before flashing.
- Flash only with full original NAND and `ri`/`bosa` backups and a verified recovery path.
- Run the EIP93 checks above plus PON registration/OMCI, PPPoE redial, IPv4/IPv6, 2.5G NAT, PPE counters, IPTV and long-duration thermal/stability tests.
- Merge only the individually validated change. Do not merge the entire experimental branch solely because it builds.

No full firmware build or device test is started by this branch commit.

The NPU dashboard source is pinned to upstream v1.3.1. This version adds minimum-frequency selection and persists governor/min/max cpufreq policy through the shared `/etc/config/cpufreq` schema, re-applying it at boot with `/etc/init.d/airoha-npu`. Direct PLL overclock requests remain temporary and are not re-applied at boot.


## Reference-derived PPE flow-offload changes

The experimental source now includes AN7581 PPE patch 931 (IPv6 PPPoE state/MTU/statistics safety) and patch 932 (bridge-master to physical-slave egress resolution). They are staged after native-L2B patch 930. See [the reference comparison and A/B test plan](AN7581-PPE-FLOW-OFFLOAD-REFERENCE.md).

The reference repository history records a prior IPv6 CDN regression when hardware PPE offload was enabled, a temporary software-only policy, and subsequent re-enablement after patch 931. Its current gigabit/~4% CPU statement is a maintainer-reported benchmark, not an XG-040G-MD result. Do not merge this policy into stable until the exact device passes IPv4/IPv6 PPPoE, bridge egress, VoIP, IPTV/IGMP, QoS and 24-hour stability tests.
