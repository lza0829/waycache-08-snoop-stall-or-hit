#!/bin/sh
# 双核隔墙页：邻核通道独立窥探会话不串改，私有序列并读各记各账
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"
RTL="rtl/addr_decoder.v rtl/tag_array.v rtl/data_array.v rtl/repl_lru.v rtl/hit_arbiter.v rtl/wb_buffer.v rtl/refill_fsm.v rtl/maint_engine.v rtl/perf_counters.v rtl/bus_watchdog.v rtl/line_checksum.v rtl/waycache_top.v rtl/dual_bank_guard.v"

CUR=$(sh "$ROOT/scripts/snoop_policy.sh")
if [ "$CUR" = "snoop_hit" ]; then
  CUR_FLAG="-DWC_SNOOP_POLICY_IS_HIT"
else
  CUR_FLAG="-DWC_SNOOP_POLICY_IS_STALL"
fi

iverilog -g2005 $CUR_FLAG -I rtl -o "$OUT/snoop_dual.vvp" $RTL tb/tb_snoop_dual.v
vvp "$OUT/snoop_dual.vvp" 2>&1 | tee "$OUT/snoop_dual.log"
grep -q "SIM_PASS snoop_dual" "$OUT/snoop_dual.log"
echo "SNOOP_DUAL_PASS dual_sessions_isolated"
