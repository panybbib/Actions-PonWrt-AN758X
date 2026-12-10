# AN7581 dual-QDMA telemetry and MAC-aware HQoS

## Scope and invariants

Target: Nokia XG-040G-MD / AN7581. The AN7581DT package suffix still needs physical marking confirmation.

- QDMA0 serves LAN GDM devices; DTS reserves 32 MiB with 2 KiB payload buffers (16,384 expected buffers).
- QDMA1 serves WAN/PON GDM2; DTS reserves 16 MiB with 1 KiB payload buffers (16,384 expected buffers).
- Each engine has four QoS channels and each channel has eight QoS queues. Channel numbers are local to an engine.
- The kernel driver owns channel allocation and collision protection. A user-space shadow bitmap is not authoritative.
- PON T-CONT/LLID/GEM selection is a bearer contract and must never be overwritten by client classification.

## Stage A: read-only telemetry

The dashboard should show both engines separately and keep DTS-derived capacity separate from runtime state. Patch `996` adds the kernel telemetry source; actual register values and counter behaviour still require a successful firmware build and on-device validation.

Required read-only debugfs contract:

- /sys/kernel/debug/qdma/qdma0/status
- /sys/kernel/debug/qdma/qdma1/status

Patch `996` implements the read-only `/sys/kernel/debug/qdma/qdma0|qdma1/status` and `rings` nodes. Status reports driver-observed forwarding-buffer allocation, payload size, descriptor count/table allocation, LMGR initialization state/readback, live congestion thresholds, and the per-engine QoS channel bitmap. The `rings` node reports active TX/RX ring descriptor depth, queue occupancy, indices and monotonic counters. `rx_desc_done` counts RX descriptors consumed by NAPI; `rx_drop_desc` counts descriptor-level discard events at the driver's `free_frag` path. It is not a silicon-wide hardware overflow counter.

Per-ring telemetry is implemented as software-observed event accounting: TX completion descriptors are split by the hardware DROP bit; RX descriptor completion and driver discard events are counted at the actual NAPI paths. These counters are monotonic and reads do not clear them. The driver does not yet expose a verified silicon-global RX overflow counter, so do not label `rx_drop_desc` as hardware FIFO overflow.

These are non-destructive reads; the individual register fields and ring indices are sampled sequentially, not as one atomic hardware snapshot. The implementation deliberately avoids status registers with read-clear or write-one-to-clear semantics.

## Stage B: unified classifier and CPU path

Canonical identity is bridge domain + VLAN ID + MAC. IP, DHCP lease, ARP/ND neighbour, bridge FDB and conntrack are mutable bindings to this identity, not identity keys alone.

LAN egress selects QDMA0; PON/WAN egress selects QDMA1. Queue selection is 0..7 within a channel already selected by the driver/port/bearer. CPU classification must set skb priority or queue mapping before ndo_select_queue while preserving DSA port and PON bearer metadata.

Channel allocation must be serialized and reconciled with the driver's per-QDMA bitmap. Do not allocate channels independently per GDM netdev.

## Stage C: PPE FOE path

CPU and PPE forwarding must consume the same classifier result. For routed/NAT upload, recover original client identity from conntrack original-direction tuple plus ingress neighbour/FDB/VLAN binding; never classify using post-NAT WAN source MAC.

FOE create/replace/remove must obey flow_offload_mutex and flow-table lifetime rules. On MAC/VLAN/FDB changes, invalidate only affected FOEs. Ambiguous identities remain in software.

Preserve QDMA engine selection, DSA port metadata, PON T-CONT/LLID/GEM and NBQ fields, and existing DS-field priority when no client policy applies.

## Acceptance tests

1. Cold boot: both SRAM pools initialize and status matches DTS reservations.
2. Simultaneous LAN and PON load: QDMA0/QDMA1 counters advance independently.
3. Saturate TX/RX rings; drop counters increment monotonically and reads do not clear them.
4. Two GDM netdevs sharing QDMA0 request the same channel: second allocation returns -EBUSY; same channel number on QDMA1 succeeds.
5. Identical client flow through CPU and PPE paths gets identical channel/QID.
6. NAT upload/download recover original client identity; unknown identity refuses PPE offload.
7. PON bearer remapping invalidates affected FOEs without corrupting bearer metadata.
8. Reboot, FDB move, VLAN change and DHCP renewal remove stale classifier/FOE state.

No per-MAC hardware QoS capability is active until these tests pass on XG-040G-MD.