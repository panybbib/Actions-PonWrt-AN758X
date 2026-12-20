#!/usr/bin/env bash
set -Eeuo pipefail
OPENWRT_DIR="${1:-$PWD}"
die() { echo "::error::$*" >&2; exit 1; }
require_marker() {
  local file="$1" marker="$2" label="$3"
  grep -Fq -- "$marker" "$file" || die "Applied kernel tree is missing $label ($marker in $file)"
}
[ -d "$OPENWRT_DIR/build_dir" ] || die "OpenWrt build_dir does not exist: $OPENWRT_DIR/build_dir"
ETH_FILE="$(find "$OPENWRT_DIR/build_dir" -type f -path '*/drivers/net/ethernet/airoha/airoha_eth.c' -print -quit)"
[ -n "$ETH_FILE" ] || die "Prepared Linux source not found; make target/linux/prepare must run first"
KERNEL_DIR="${ETH_FILE%/drivers/net/ethernet/airoha/airoha_eth.c}"
DRIVER_DIR="$KERNEL_DIR/drivers/net/ethernet/airoha"
NPU="$DRIVER_DIR/airoha_npu.c"
PPE="$DRIVER_DIR/airoha_ppe.c"
DEBUGFS="$DRIVER_DIR/airoha_ppe_debugfs.c"
REGS="$DRIVER_DIR/airoha_regs.h"
ETH_HEADER="$DRIVER_DIR/airoha_eth.h"
OFFLOAD="$KERNEL_DIR/include/linux/soc/airoha/airoha_offload.h"
PON_API="$KERNEL_DIR/include/linux/airoha-eth.h"
FLOW_RULE="$KERNEL_DIR/include/net/flow_offload.h"
FLOWTABLE="$KERNEL_DIR/include/net/netfilter/nf_flow_table.h"
NFT_FLOW="$KERNEL_DIR/net/netfilter/nft_flow_offload.c"
QOS_HEADER="$KERNEL_DIR/include/net/skb_qos_priority.h"
FLOW_OFFLOAD="$KERNEL_DIR/net/netfilter/nf_flow_table_offload.c"
FLOW_IP="$KERNEL_DIR/net/netfilter/nf_flow_table_ip.c"
for file in "$NPU" "$PPE" "$DEBUGFS" "$REGS" "$ETH_HEADER" "$OFFLOAD" "$PON_API" "$FLOW_RULE" "$FLOWTABLE" "$NFT_FLOW" "$QOS_HEADER" "$FLOW_OFFLOAD" "$FLOW_IP"; do
  [ -s "$file" ] || die "Expected patched kernel source file is missing: $file"
done
require_marker "$ETH_FILE" 'phylink_disconnect_phy(dev->phylink);' 'official 310-10 phylink teardown'
require_marker "$ETH_FILE" 'airoha_qdma_is_pon_control' 'AN7581 PON control RX path'
require_marker "$ETH_FILE" 'airoha_qdma_init_lan_sram_congestion(qdma);' 'AN7581 LAN SRAM congestion call'
require_marker "$ETH_FILE" 'airoha_qdma_init_wan_sram_congestion(qdma);' 'AN7581 WAN SRAM congestion call'
require_marker "$ETH_FILE" 'PSE_FC_TDMA_SHARE_DIS_MASK' 'EN7581 TDMA shared-buffer control'
require_marker "$REGS" 'REG_TXQ_DYN_TOTAL_THR' 'QDMA dynamic threshold register definitions'
require_marker "$REGS" 'REG_FE_PSE_FC_CFG' 'PSE flow-control register definition'
require_marker "$REGS" 'PSE_FC_TDMA_SHARE_DIS_MASK' 'PSE TDMA share-disable bit definition'
require_marker "$PON_API" 'struct airoha_pon_link_ops' 'PON link-operations interface'
require_marker "$ETH_FILE" 'static netdev_tx_t airoha_dev_xmit_common(' 'PON shared-QDMA transmit implementation'
require_marker "$ETH_FILE" 'int airoha_eth_pon_xmit_control(' 'PON control-netdev TX API'
require_marker "$ETH_FILE" 'int airoha_eth_pon_replace_flows(' 'PON VLAN/GEM flow replacement API'
require_marker "$ETH_FILE" 'int airoha_eth_pon_configure(' 'PON bearer configuration API'
require_marker "$ETH_FILE" 'int airoha_eth_pon_configure_epon(' 'EPON LLID configuration API'
require_marker "$ETH_FILE" 'int airoha_eth_pon_get_datapath_stats(' 'PON datapath statistics API'
require_marker "$ETH_FILE" 'int airoha_eth_pon_register_controller(' 'PON line-controller registration API'
require_marker "$ETH_FILE" 'void airoha_eth_pon_unregister_controller(' 'PON line-controller teardown API'
require_marker "$ETH_FILE" 'dev->pon_link_ops->stop(dev->pon_link_priv);' 'PON controller stop before GDM teardown'
require_marker "$ETH_FILE" 'if (of_property_read_bool(np, "airoha,pon-data-path"))' 'GDM2 PON device-tree selection'
require_marker "$ETH_FILE" 'set_bit(AIROHA_DEV_F_PON, &dev->flags);' 'PON GDM device flag initialization'
require_marker "$ETH_FILE" 'airoha_eth_pon_commit_config(' 'serialized PON bearer replacement and FOE invalidation'
require_marker "$NPU" 'dmam_alloc_coherent' 'coherent NPU mailbox buffer from upstream 924'
require_marker "$NPU" 'AIROHA_NPU_MBOX_TIMEOUT_US' 'bounded NPU mailbox wait from 926'
require_marker "$NPU" 'fw_version_show' 'NPU firmware sysfs attribute'
require_marker "$NPU" 'num_cores_show' 'NPU initialized-core-count sysfs attribute'
require_marker "$NPU" 'dma_wmb();' 'NPU mailbox write barrier'
require_marker "$NPU" 'dma_rmb();' 'NPU mailbox read barrier'
require_marker "$OFFLOAD" 'fw_version_valid' 'cached NPU firmware-version state'
require_marker "$DEBUGFS" 'smac_id=%u' 'IPv6 source-MAC selector display'
require_marker "$DEBUGFS" 'pppoe_sid=%u' 'IPv6 PPPoE session-ID display'
require_marker "$PPE" 'AIROHA_FOE_MAC_PPPOE_ID' 'IPv6 PPPoE metadata preservation'
require_marker "$PPE" 'airoha_ppe_smac_get(' 'per-egress IPv6 SMAC slot allocator'
require_marker "$PPE" 'airoha_ppe_smac_put(eth, e->smac_entry);' 'flow-lifetime SMAC reference release'
require_marker "$PPE" 'airoha_ppe_smac_cleanup(eth);' 'PPE teardown SMAC allocator cleanup'
require_marker "$PPE" 'airoha_ppe_init_upd_mem_id(' 'indexed UPDMEM writer'
require_marker "$PPE" 'airoha_ppe_resolve_bridge_port' 'lockless bridge port resolver'
require_marker "$PPE" 'dev_fill_forward_path' 'bridge forwarding-path lookup'
require_marker "$PPE" 'rule->is_bridge || offload_type == PPE_PKT_TYPE_BRIDGE' 'PPE bridge-originated TTL handling'
require_marker "$FLOW_RULE" 'is_bridge;' 'bridge provenance in flow_rule'
require_marker "$FLOW_OFFLOAD" 'flow_rule->rule->is_bridge = true;' 'bridge flow-rule provenance assignment'
require_marker "$FLOW_IP" 'if (flow_table->type->family != NFPROTO_BRIDGE)' 'bridge software hop-limit guard'
require_marker "$DEBUGFS" 'airoha_ppe_debugfs_bind_rate_show' 'PPE bind-rate debugfs control'
require_marker "$DEBUGFS" 'airoha_ppe_debugfs_gdm_ports_show' 'read-only GDM port mapping debugfs table'
require_marker "$DEBUGFS" 'debugfs_create_file("gdm_ports", 0444' 'read-only GDM port mapping debugfs file'
require_marker "$DEBUGFS" 'smp_load_acquire(&eth->ports[i])' 'acquire-safe GDM port pointer read'
require_marker "$ETH_FILE" 'smp_store_release(&eth->ports[p], port)' 'release-safe GDM port publication'
require_marker "$ETH_HEADER" 'atomic64_t rx_desc_done;' 'QDMA per-ring RX descriptor completion counter storage'
require_marker "$ETH_HEADER" 'atomic64_t rx_drop_desc;' 'QDMA per-ring RX descriptor drop counter storage'
require_marker "$ETH_HEADER" 'atomic64_t rx_data_packets;' 'QDMA per-ring RX data packet counter storage'
require_marker "$ETH_HEADER" 'atomic64_t tx_packets;' 'QDMA per-ring TX completion counter storage'
require_marker "$ETH_HEADER" 'atomic64_t tx_dropped;' 'QDMA per-ring TX drop counter storage'
require_marker "$ETH_HEADER" 'u64 hfwd_buf_bytes;' 'QDMA forwarding buffer byte telemetry field'
require_marker "$ETH_HEADER" 'u64 hfwd_desc_bytes;' 'QDMA forwarding descriptor byte telemetry field'
require_marker "$ETH_HEADER" 'u32 hfwd_payload_bytes;' 'QDMA forwarding payload telemetry field'
require_marker "$ETH_HEADER" 'u32 hfwd_desc_count;' 'QDMA forwarding descriptor count telemetry field'
require_marker "$ETH_HEADER" 'u32 lmgr_init_cfg;' 'QDMA LMGR configuration telemetry field'
require_marker "$ETH_HEADER" 'bool hfwd_reserved_mem;' 'QDMA reserved-memory telemetry field'
require_marker "$ETH_HEADER" 'bool lmgr_init_done;' 'QDMA LMGR completion telemetry field'
require_marker "$ETH_HEADER" 'struct dentry *qdma_debugfs_dir;' 'QDMA debugfs directory handle'
require_marker "$ETH_FILE" 'atomic64_inc(&q->rx_desc_done);' 'per-ring RX descriptor completion counter'
require_marker "$ETH_FILE" 'atomic64_inc(&q->rx_data_packets);' 'per-ring RX data packet counter'
require_marker "$ETH_FILE" 'atomic64_inc(&q->rx_drop_desc);' 'per-ring RX descriptor drop counter'
require_marker "$ETH_FILE" 'atomic64_set(&q->rx_desc_done, 0);' 'RX descriptor completion counter initialization'
require_marker "$ETH_FILE" 'atomic64_set(&q->rx_drop_desc, 0);' 'RX descriptor drop counter initialization'
require_marker "$ETH_FILE" 'atomic64_set(&q->rx_data_packets, 0);' 'RX data packet counter initialization'
require_marker "$ETH_FILE" 'atomic64_inc(&q->tx_packets);' 'TX completion counter update'
require_marker "$ETH_FILE" 'atomic64_inc(&q->tx_dropped);' 'TX drop counter update'
require_marker "$ETH_FILE" 'atomic64_set(&q->tx_packets, 0);' 'TX completion counter initialization'
require_marker "$ETH_FILE" 'atomic64_set(&q->tx_dropped, 0);' 'TX drop counter initialization'
require_marker "$ETH_FILE" 'qdma->hfwd_reserved_mem = index >= 0;' 'QDMA reserved memory state capture'
require_marker "$ETH_FILE" 'qdma->hfwd_buf_bytes = (u64)num_desc * buf_size;' 'QDMA forwarding buffer size capture'
require_marker "$ETH_FILE" 'qdma->hfwd_desc_count = num_desc;' 'QDMA forwarding descriptor count capture'
require_marker "$ETH_FILE" 'qdma->hfwd_desc_bytes = (u64)num_desc *' 'QDMA forwarding descriptor table size capture'
require_marker "$ETH_FILE" 'qdma->hfwd_payload_bytes = buf_size;' 'QDMA forwarding payload size capture'
require_marker "$ETH_FILE" 'qdma->lmgr_init_cfg = airoha_qdma_rr(qdma, REG_LMGR_INIT_CFG);' 'QDMA LMGR register snapshot after initialization'
require_marker "$ETH_FILE" 'qdma->lmgr_init_done = !ret &&' 'QDMA LMGR initialization completion state'
require_marker "$DEBUGFS" 'forward_buffer_usable_bytes=' 'QDMA usable forwarding memory debugfs metric'
require_marker "$DEBUGFS" 'forward_descriptor_count=' 'QDMA forwarding descriptor debugfs metric'
require_marker "$DEBUGFS" 'lmgr_cfg_live=' 'QDMA live LMGR debugfs metric'
require_marker "$DEBUGFS" 'dynamic_total_threshold=' 'QDMA dynamic threshold debugfs metric'
require_marker "$DEBUGFS" 'tx %d %d %d %u %u %lld %lld -' 'per-ring TX telemetry output format'
require_marker "$DEBUGFS" 'rx %d %d %d %u %u %lld %lld %lld' 'per-ring RX telemetry output format'
require_marker "$DEBUGFS" 'airoha_qdma_debugfs_status_show' 'read-only dual-QDMA status export'
require_marker "$DEBUGFS" 'airoha_qdma_debugfs_rings_show' 'read-only per-ring counters export'
require_marker "$DEBUGFS" 'debugfs_create_dir("qdma", NULL)' 'dual-QDMA debugfs root'
require_marker "$ETH_FILE" 'skb_get_effective_qos_priority(skb) % AIROHA_NUM_QOS_QUEUES' 'CPU QDMA queue uses the shared inline priority policy'
require_marker "$ETH_FILE" '#include <net/skb_qos_priority.h>' 'CPU driver includes the shared priority header'
require_marker "$PPE" 'priority = rule->priority_valid ? rule->priority :' 'PPE prefers stable flow priority and falls back to DS-field mapping'
require_marker "$PPE" 'rt_tos2priority(dsfield)' 'PPE preserves DS-field-derived QID when no stable flow priority exists'
require_marker "$PPE" 'FIELD_PREP(AIROHA_FOE_QID, priority)' 'PPE maps shared priority to FOE QID'
require_marker "$PPE" 'priority = priority % AIROHA_NUM_QOS_QUEUES;' 'PPE bounds the QID to eight hardware queues'
require_marker "$NFT_FLOW" 'flow->priority = nft_flow_offload_priority(pkt);' 'netfilter reuses the generic stable flowtable priority policy'
require_marker "$QOS_HEADER" 'static inline u32 skb_get_effective_qos_priority' 'shared effective skb priority interface'
require_marker "$QOS_HEADER" 'ipv4_get_dsfield(iph)' 'shared IPv4 DS-field fallback'
require_marker "$QOS_HEADER" 'ipv6_get_dsfield(ipv6h)' 'shared IPv6 DS-field fallback'
require_marker "$NFT_FLOW" 'flow->priority_valid = !!flow->priority;' 'netfilter marks only retained nonzero flow priority as PPE-safe'
require_marker "$FLOW_OFFLOAD" 'flow_rule->rule->priority = flow->priority;' 'flow priority copied into directional flow rules'
require_marker "$FLOW_OFFLOAD" 'flow_rule->rule->priority_valid = flow->priority_valid;' 'flow priority validity copied into rules'
require_marker "$FLOWTABLE" 'priority_valid;' 'flow object stores priority validity'
require_marker "$FLOW_RULE" 'priority_valid;' 'flow rule stores priority validity'
require_marker "$PPE" 'FIELD_GET(AIROHA_PON_QDMA_TCONT_MASK,' 'PPE PON channel remains T-CONT/LLID-derived'
require_marker "$PPE" 'FIELD_PREP(AIROHA_FOE_IB2_NBQ, channel)' 'PPE PON NBQ remains bearer-derived'
require_marker "$PPE" 'FIELD_GET(AIROHA_PON_QDMA_GEM_MASK, pon_tag)' 'PPE GEM metadata remains bearer-derived'
require_marker "$PPE" 'FIELD_PREP(AIROHA_FOE_IB2_DSCP, dsfield)' 'PPE DSCP metadata remains separate from shared QID priority'
require_marker "$ETH_FILE" 'nboq = channel;' 'CPU PON descriptor NBOQ remains bearer-derived'
if grep -Fq 'airoha_ppe_debugfs_config_show' "$DEBUGFS"; then
  die "Temporary PPE register-dump debugfs node must not be present"
fi
python3 - "$NPU" "$FLOW_IP" "$ETH_FILE" "$NFT_FLOW" "$PPE" "$FLOW_OFFLOAD" "$QOS_HEADER" <<'PY'
from pathlib import Path
import sys
npu = Path(sys.argv[1]).read_text(encoding="utf-8")
flow_ip = Path(sys.argv[2]).read_text(encoding="utf-8")
eth = Path(sys.argv[3]).read_text(encoding="utf-8")
nft_flow = Path(sys.argv[4]).read_text(encoding="utf-8")
ppe = Path(sys.argv[5]).read_text(encoding="utf-8")
flow_offload = Path(sys.argv[6]).read_text(encoding="utf-8")
qos_header = Path(sys.argv[7]).read_text(encoding="utf-8")

def function_body(source, signature):
    start = source.find(signature)
    if start < 0:
        raise SystemExit(f"ERROR: missing function {signature}")
    end = source.find("\n}\n", start)
    if end < 0:
        raise SystemExit(f"ERROR: cannot delimit {signature}")
    return source[start:end + 2]

if "#include <net/skb_qos_priority.h>" not in eth:
    raise SystemExit("ERROR: CPU driver does not include the shared priority header")
cpu_select = function_body(eth, "static u16 airoha_dev_select_queue(")
if "skb_get_effective_qos_priority(skb) % AIROHA_NUM_QOS_QUEUES" not in cpu_select:
    raise SystemExit("ERROR: CPU ndo_select_queue does not use the shared QID policy")
if ("static u32 nft_flow_offload_priority" not in nft_flow or
        "flow->priority = nft_flow_offload_priority(pkt);" not in nft_flow or
        "sysctl_ip_fwd_update_priority" not in nft_flow):
    raise SystemExit("ERROR: nft flowtable does not use the generic stable flow-priority policy")
for marker in ("if (skb->priority)", "skb_network_offset(skb)",
               "ipv4_get_dsfield(iph)", "ipv6_get_dsfield(ipv6h)",
               "rt_tos2priority", "#include <net/ip.h>",
               "#include <net/ipv6.h>"):
    if marker not in qos_header:
        raise SystemExit(f"ERROR: shared priority header lacks {marker}")
if "flow->priority = nft_flow_offload_priority(pkt);" not in nft_flow:
    raise SystemExit("ERROR: nft flowtable does not retain the generic flowtable priority")
eval_body = function_body(nft_flow, "static void nft_flow_offload_eval(")
capture_pos = eval_body.find("flow->priority = nft_flow_offload_priority(pkt);")
valid_pos = eval_body.find("flow->priority_valid = !!flow->priority;")
queue_pos = eval_body.find("flow_offload_add(flowtable, flow);")
if min(capture_pos, valid_pos, queue_pos) < 0 or not (capture_pos < valid_pos < queue_pos):
    raise SystemExit("ERROR: retained flow priority must be marked valid before asynchronous offload is queued")
if "flow_rule->rule->priority = flow->priority;" not in flow_offload:
    raise SystemExit("ERROR: flow priority is not copied into directional flow rules")
if "flow_rule->rule->priority_valid = flow->priority_valid;" not in flow_offload:
    raise SystemExit("ERROR: flow priority validity is not copied into directional flow rules")
flow_common = function_body(flow_offload, "nf_flow_rule_route_common(")
rule_priority_pos = flow_common.find("flow_rule->rule->priority = flow->priority;")
rule_valid_pos = flow_common.find("flow_rule->rule->priority_valid = flow->priority_valid;")
route_pos = flow_common.find("if (flow_offload_decap_tunnel(")
if min(rule_priority_pos, rule_valid_pos, route_pos) < 0 or not (rule_priority_pos < route_pos and rule_valid_pos < route_pos):
    raise SystemExit("ERROR: stable flow priority is not copied before constructing each directional offload rule")
flow_alloc = function_body(flow_offload, "static int nf_flow_offload_alloc(")
if "FLOW_OFFLOAD_DIR_ORIGINAL" not in flow_alloc or "FLOW_OFFLOAD_DIR_REPLY" not in flow_alloc:
    raise SystemExit("ERROR: flow priority is not exported for both original and reply directions")
if ("priority = rule->priority_valid ? rule->priority :" not in ppe or
        "rt_tos2priority(dsfield)" not in ppe):
    raise SystemExit("ERROR: PPE must prefer stable flow priority and fall back to DS-field QID")
if "FIELD_PREP(AIROHA_FOE_QID, priority)" not in ppe:
    raise SystemExit("ERROR: FOE QID is not derived from propagated priority")
ppe_replace = function_body(ppe, "static int airoha_ppe_flow_offload_replace(")
pon_ppe = function_body(ppe, "static int airoha_ppe_foe_entry_prepare(")
priority_pos = ppe_replace.find("priority = rule->priority_valid ? rule->priority :")
prepare_pos = ppe_replace.find("err = airoha_ppe_foe_entry_prepare(")
if min(priority_pos, prepare_pos) < 0 or not priority_pos < prepare_pos:
    raise SystemExit("ERROR: PPE must resolve stable-priority/DS-field fallback before building the FOE entry")
if "priority = priority % AIROHA_NUM_QOS_QUEUES;" not in pon_ppe:
    raise SystemExit("ERROR: PPE priority is not bounded to the eight hardware queues")
if "rt_tos2priority(dsfield)" in pon_ppe:
    raise SystemExit("ERROR: DS-field fallback belongs in flow replacement before FOE preparation")
if "FIELD_PREP(AIROHA_FOE_QID, priority)" not in pon_ppe:
    raise SystemExit("ERROR: PPE FOE QID is not derived from the propagated priority")
if "FIELD_PREP(AIROHA_FOE_IB2_DSCP, dsfield)" not in pon_ppe:
    raise SystemExit("ERROR: PPE DSCP metadata is not kept separate from QID priority")
pon_cpu = function_body(eth, "static netdev_tx_t airoha_dev_xmit_common(")
for marker in ("channel = FIELD_GET(AIROHA_PON_QDMA_TCONT_MASK, pon_tag);",
               "nboq = channel;", "FIELD_PREP(QDMA_ETH_TXMSG_QUEUE_MASK",
               "qid % AIROHA_NUM_QOS_QUEUES"):
    if marker not in pon_cpu:
        raise SystemExit(f"ERROR: CPU PON bearer/QID contract missing {marker}")
for marker in ("channel = FIELD_GET(AIROHA_PON_QDMA_TCONT_MASK,",
               "FIELD_PREP(AIROHA_FOE_IB2_NBQ, channel)",
               "FIELD_GET(AIROHA_PON_QDMA_GEM_MASK, pon_tag)",
               "FIELD_PREP(AIROHA_FOE_IB2_DSCP, dsfield)",
               "FIELD_PREP(AIROHA_FOE_QID, priority)"):
    if marker not in pon_ppe:
        raise SystemExit(f"ERROR: PPE PON bearer/QID contract missing {marker}")
print("[OK] CPU/PPE priority extractors match; PON bearer channel/NBQ/GEM remain independent of QID")
start = npu.find("static int __airoha_npu_send_msg(")
if start < 0:
    raise SystemExit("ERROR: upstream 924 mailbox helper is not present")
end = npu.find("\n}\n", start)
if end < 0:
    raise SystemExit("ERROR: cannot delimit __airoha_npu_send_msg()")
body = npu[start:end]
ordered = [
    "memcpy(core->buf, data, len);",
    "dma_wmb();",
    "regmap_write(npu->regmap, REG_CR_MBQ0_CTRL(3) + offset, val);",
    "regmap_read(npu->regmap, REG_CR_MBQ0_CTRL(2) + offset, &val);",
    "regmap_write(npu->regmap, REG_CR_MBQ0_CTRL(2) + offset, val + 1);",
]
positions = [body.find(item) for item in ordered]
if any(pos < 0 for pos in positions) or positions != sorted(positions):
    raise SystemExit("ERROR: NPU mailbox payload/control/doorbell ordering is not correct")
reply_barrier = body.find("dma_rmb();")
reply_copy = body.find("memcpy(reply, core->buf")
if reply_barrier < 0 or reply_copy < 0 or reply_barrier > reply_copy:
    raise SystemExit("ERROR: NPU mailbox response copy is not protected by dma_rmb()")
if flow_ip.count("if (flow_table->type->family != NFPROTO_BRIDGE)") != 2:
    raise SystemExit("ERROR: expected both IPv4 TTL and IPv6 hop-limit bridge guards")
print("[OK] NPU mailbox ordering and both software bridge hop-limit guards verified")
PY
# GNU patch may leave .orig backups for successfully patched files. They are
# expected and do not indicate a failed hunk. Only .rej files are failures.
REJECTS="$(find "$KERNEL_DIR" -name '*.rej' -print)"
[ -z "$REJECTS" ] || { printf '%s\n' "$REJECTS"; die "Patch reject files remain in the prepared kernel tree"; }
python3 - "$PPE" "$KERNEL_DIR/drivers/net/dsa/mt7530.c" <<'PY'
from pathlib import Path
import sys

ppe = Path(sys.argv[1]).read_text(encoding="utf-8")
mt7530 = Path(sys.argv[2]).read_text(encoding="utf-8")

def function_body(source, signature):
    start = source.find(signature)
    if start < 0:
        raise SystemExit(f"ERROR: missing function {signature}")
    end = source.find("\n}\n", start)
    if end < 0:
        raise SystemExit(f"ERROR: cannot delimit {signature}")
    return source[start:end + 2]

smac_get = function_body(ppe, "airoha_ppe_smac_get(")
for marker in ("entry->egress_port != port", "ether_addr_equal(entry->addr, addr)",
               "airoha_ppe_init_upd_mem_id(eth, dev, id, addr)",
               "list_add_tail(&entry->list, &airoha_ppe_smac_entries)"):
    if marker not in smac_get:
        raise SystemExit(f"ERROR: per-egress SMAC allocator invariant missing: {marker}")

replace = function_body(ppe, "static int airoha_ppe_flow_offload_replace(")
smac_pos = replace.find("airoha_ppe_smac_get(eth, egress_dev, data.eth.h_source,")
store_pos = replace.find("e->smac_entry = smac_entry;")
commit_pos = replace.find("airoha_ppe_foe_flow_commit_entry(eth->ppe, e);")
if min(smac_pos, store_pos, commit_pos) < 0 or not (smac_pos < store_pos < commit_pos):
    raise SystemExit("ERROR: SMAC slot must be programmed and retained before FOE commit")
if "FIELD_PREP(AIROHA_FOE_MAC_SMAC_ID, smac_entry->id)" not in replace:
    raise SystemExit("ERROR: routed IPv6 FOE does not use its allocated SMAC selector")
subflow = function_body(ppe, "airoha_ppe_foe_commit_subflow_entry(")
subflow_normalized = " ".join(subflow.split())
selector_mask = "hwe.ipv6.l2.src_mac_hi &= AIROHA_FOE_MAC_SMAC_ID | AIROHA_FOE_MAC_PPPOE_ID;"
if selector_mask not in subflow_normalized:
    raise SystemExit("ERROR: IPv6 subflow commit must preserve both the allocated SMAC selector and PPPoE SID")
if "FIELD_PREP(AIROHA_FOE_MAC_SMAC_ID, 0xf)" in subflow_normalized:
    raise SystemExit("ERROR: IPv6 subflow commit still overwrites the allocated SMAC selector with 0xf")

destroy = function_body(ppe, "static int airoha_ppe_flow_offload_destroy(")
foe_remove = destroy.find("airoha_ppe_foe_flow_remove_entry(eth->ppe, e);")
smac_put = destroy.find("airoha_ppe_smac_put(eth, e->smac_entry);")
free_entry = destroy.find("kfree(e);")
if min(foe_remove, smac_put, free_entry) < 0 or not (foe_remove < smac_put < free_entry):
    raise SystemExit("ERROR: SMAC reference must be released only after FOE invalidation")

remove_egress = function_body(ppe, "void airoha_ppe_remove_egress_flows(")
remove_foe = remove_egress.find("airoha_ppe_foe_flow_remove_entry(eth->ppe, e);")
remove_index = remove_egress.find("rhashtable_remove_fast(&eth->flow_table, &e->node,")
remove_smac = remove_egress.find("airoha_ppe_smac_put(eth, e->smac_entry);")
remove_free = remove_egress.find("kfree(e);")
if min(remove_foe, remove_index, remove_smac, remove_free) < 0 or not (remove_foe < remove_index < remove_smac < remove_free):
    raise SystemExit("ERROR: PON mapping invalidation must remove the FOE and hash entry before releasing its SMAC reference")

replace_gc = replace.find("INIT_LIST_HEAD(&e->gc_node);")
replace_egress = replace.find("e->egress_dev = egress_dev;")
if min(replace_gc, replace_egress, commit_pos) < 0 or not (replace_gc < replace_egress < commit_pos):
    raise SystemExit("ERROR: PON egress-flow GC metadata must be initialized before FOE publication")

upd = function_body(ppe, "int airoha_ppe_init_upd_mem_id(")
for marker in ("((u32)addr[2] << 24)", "((u32)addr[3] << 16)",
               "for (i = 0; i < eth->soc->num_ppe; i++)",
               "REG_UPDMEM_DATA(i)", "REG_UPDMEM_CTRL(i)"):
    if marker not in upd:
        raise SystemExit(f"ERROR: indexed UPDMEM all-PPE/unsigned packing invariant missing: {marker}")

mt_start = mt7530.find("mt753x_conduit_state_change(")
if mt_start < 0:
    raise SystemExit("ERROR: MT7530 conduit state-change function missing")
brace = mt7530.find("{", mt_start)
depth = 0
mt_end = -1
for pos in range(brace, len(mt7530)):
    if mt7530[pos] == "{":
        depth += 1
    elif mt7530[pos] == "}":
        depth -= 1
        if depth == 0:
            mt_end = pos
            break
if brace < 0 or mt_end < 0:
    raise SystemExit("ERROR: cannot delimit MT7530 conduit state-change function")
mt_body = mt7530[brace:mt_end]
if "ID_EN7581" not in mt_body or "ID_AN7583" not in mt_body:
    raise SystemExit("ERROR: MT7530 conduit MFC condition omits EN7581 or AN7583")
print("[OK] Per-egress SMAC selector survives IPv6 subflow commit; SMAC lifetime, FOE ordering, all-PPE UPDMEM packing and MT7530 conduit IDs verified")
PY

echo "[OK] Pinned Linux 6.18 kernel patch series applied; AN7581 PON/PPE/NPU postconditions verified."
