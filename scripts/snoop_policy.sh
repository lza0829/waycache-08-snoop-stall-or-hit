#!/bin/sh
# 读取当前窥探响应口径设置（默认 snoop_stall），并输出对应的编译宏
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
CFG="$ROOT/configs/snoop_policy.cfg"
POLICY="snoop_stall"
if [ -f "$CFG" ]; then
  RAW=$(sed -n 's/^[[:space:]]*policy[[:space:]]*=[[:space:]]*//p' "$CFG" | tr -d '\r' | head -n 1)
  case "$RAW" in
    snoop_hit|snoop_stall) POLICY="$RAW" ;;
    "") ;;
    *)
      echo "SNOOP_POLICY_FAIL unknown_policy=$RAW" >&2
      exit 2
      ;;
  esac
fi
echo "$POLICY"
