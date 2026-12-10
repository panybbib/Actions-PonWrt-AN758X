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
OFFLOAD="$KERNEL_DIR/include/linux/soc/airoha/airoha_offload.h"
PON_API="$KERNEL_DIR/include/linux/airoha-eth.h"
FLOW_RULE="$KERNEL_DIR/include/net/flow_offload.h"
FLOW_OFFLOAD="$KERNEL_DIR/net/netfilter/nf_flow_table_offload.c"
FLOW_IP="$KERNEL_DIR/net/netfilter/nf_flow_table_ip.c"
for file in "$NPU" "$PPE" "$DEBUGFS" "$REGS" "$OFFLOAD" "$PON_API" "$FLOW_RULE" "$FLOW_OFFLOAD" "$FLOW_IP"; do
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
require_marker "$PPE" 'airoha_ppe_resolve_bridge_port' 'lockless bridge port resolver'
require_marker "$PPE" 'dev_fill_forward_path' 'bridge forwarding-path lookup'
require_marker "$PPE" 'rule->is_bridge || offload_type == PPE_PKT_TYPE_BRIDGE' 'PPE bridge-originated TTL handling'
require_marker "$FLOW_RULE" 'is_bridge;' 'bridge provenance in flow_rule'
require_marker "$FLOW_OFFLOAD" 'flow_rule->rule->is_bridge = true;' 'bridge flow-rule provenance assignment'
require_marker "$FLOW_IP" 'if (flow_table->type->family != NFPROTO_BRIDGE)' 'bridge software hop-limit guard'
require_marker "$DEBUGFS" 'airoha_ppe_debugfs_bind_rate_show' 'PPE bind-rate debugfs control'
require_marker "$ETH_FILE" 'atomic64_inc(&q->rx_desc_done);' 'per-ring RX descriptor completion counter'
require_marker "$ETH_FILE" 'atomic64_inc(&q->rx_drop_desc);' 'per-ring RX descriptor drop counter'
require_marker "$ETH_FILE" 'qdma->hw_initialized = true;' 'QDMA hardware initialization completion state'
require_marker "$DEBUGFS" 'airoha_qdma_debugfs_status_show' 'read-only dual-QDMA status export'
require_marker "$DEBUGFS" 'airoha_qdma_debugfs_rings_show' 'read-only per-ring counters export'
require_marker "$DEBUGFS" 'debugfs_create_dir("qdma", NULL)' 'dual-QDMA debugfs root'
if grep -Fq 'airoha_ppe_debugfs_config_show' "$DEBUGFS"; then
  die "Temporary PPE register-dump debugfs node must not be present"
fi
python3 - "$NPU" "$FLOW_IP" <<'PY'
from pathlib import Path
import sys
npu = Path(sys.argv[1]).read_text(encoding="utf-8")
flow_ip = Path(sys.argv[2]).read_text(encoding="utf-8")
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
echo "[OK] Pinned Linux 6.18 kernel patch series applied; AN7581 PON/PPE/NPU postconditions verified."
