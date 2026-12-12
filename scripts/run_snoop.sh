#!/bin/sh
# 写回忙碌期窥探读响应口径：同组邻路与同路两份样本在两种口径下结论互换
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"
RTL="rtl/addr_decoder.v rtl/tag_array.v rtl/data_array.v rtl/repl_lru.v rtl/hit_arbiter.v rtl/wb_buffer.v rtl/refill_fsm.v rtl/maint_engine.v rtl/perf_counters.v rtl/bus_watchdog.v rtl/line_checksum.v rtl/waycache_top.v"

CUR=$(sh "$ROOT/scripts/snoop_policy.sh")
if [ "$CUR" = "snoop_hit" ]; then
  CUR_FLAG="-DWC_SNOOP_POLICY_IS_HIT"
  OTHER_NAME="snoop_stall"
  OTHER_FLAG="-DWC_SNOOP_POLICY_IS_STALL"
else
  CUR_FLAG="-DWC_SNOOP_POLICY_IS_STALL"
  OTHER_NAME="snoop_hit"
  OTHER_FLAG="-DWC_SNOOP_POLICY_IS_HIT"
fi

# 1) 当前口径下的四档样本（同路 / 同组邻路 / 写回刚结束 / 空闲对照）
iverilog -g2005 $CUR_FLAG -I rtl -o "$OUT/snoop_current.vvp" $RTL tb/tb_snoop_wb.v
vvp "$OUT/snoop_current.vvp" 2>&1 | tee "$OUT/snoop_wb.log"
grep -q "SIM_PASS snoop_wb" "$OUT/snoop_wb.log"

# 2) 另一面口径的对照运行：窗口期内有无成品字必须走出互斥相反的两档
iverilog -g2005 $OTHER_FLAG -I rtl -o "$OUT/snoop_other.vvp" $RTL tb/tb_snoop_wb.v
vvp "$OUT/snoop_other.vvp" 2>&1 | tee "$OUT/snoop_wb_other.log"
grep -q "SIM_PASS snoop_wb" "$OUT/snoop_wb_other.log"

# 3) 两档口径的窗口期交字结论必须相反
CUR_WIN=$(sed -n 's/.*delivered_in_window=\([0-9][0-9]*\).*/\1/p' "$OUT/snoop_wb.log" | tail -n 1)
OTH_WIN=$(sed -n 's/.*delivered_in_window=\([0-9][0-9]*\).*/\1/p' "$OUT/snoop_wb_other.log" | tail -n 1)
case "$CUR_WIN" in ""|*[!0-9]*) echo "SNOOP_FAIL parse_current_window" >&2; exit 1 ;; esac
case "$OTH_WIN" in ""|*[!0-9]*) echo "SNOOP_FAIL parse_other_window" >&2; exit 1 ;; esac
if [ "$CUR_WIN" -ne 0 ] && [ "$OTH_WIN" -ne 0 ]; then
  echo "SNOOP_FAIL windows_not_mutually_exclusive cur=$CUR_WIN other=$OTH_WIN" >&2
  exit 1
fi
if [ "$CUR_WIN" -eq 0 ] && [ "$OTH_WIN" -eq 0 ]; then
  echo "SNOOP_FAIL windows_not_mutually_exclusive cur=$CUR_WIN other=$OTH_WIN" >&2
  exit 1
fi
if [ "$CUR" = "snoop_stall" ] && [ "$CUR_WIN" -ne 0 ]; then
  echo "SNOOP_FAIL stall_policy_delivered_in_window=$CUR_WIN" >&2
  exit 1
fi
if [ "$CUR" = "snoop_hit" ] && [ "$CUR_WIN" -eq 0 ]; then
  echo "SNOOP_FAIL hit_policy_never_delivered_in_window" >&2
  exit 1
fi

echo "SNOOP_WIN_PASS current=$CUR current_window=$CUR_WIN other=$OTHER_NAME other_window=$OTH_WIN"
echo "SNOOP_POLICY_PASS policy=$CUR"
