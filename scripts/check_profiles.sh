#!/bin/sh
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
COUNT=0
PROFILE_OK=1
for f in "$ROOT"/configs/profiles/*/profile.cfg; do
  if [ -f "$f" ]; then
    COUNT=$((COUNT + 1))
    CODE=$(sed -n 's/^[[:space:]]*code[[:space:]]*=[[:space:]]*//p' "$f" | tr -d '\r' | head -n 1)
    STATUS=$(sed -n 's/^[[:space:]]*status[[:space:]]*=[[:space:]]*//p' "$f" | tr -d '\r' | head -n 1)
    if [ -z "$CODE" ] || [ -z "$STATUS" ]; then
      echo "PROFILE_FAIL malformed=$f" >&2
      PROFILE_OK=0
    fi
  fi
done
if [ "$COUNT" -lt 24 ]; then
  echo "PROFILE_FAIL expected_at_least_24 got=$COUNT"
  exit 1
fi
if [ "$PROFILE_OK" -ne 1 ]; then
  exit 1
fi
if [ ! -f "$ROOT/configs/snoop_policy.cfg" ]; then
  echo "PROFILE_FAIL missing_configs/snoop_policy.cfg"
  exit 1
fi
POLICY=$(sh "$ROOT/scripts/snoop_policy.sh")
if [ "$POLICY" != "snoop_stall" ] && [ "$POLICY" != "snoop_hit" ]; then
  echo "PROFILE_FAIL unknown_snoop_policy=$POLICY"
  exit 1
fi
echo "PROFILE_PASS count=$COUNT snoop_policy=$POLICY"
