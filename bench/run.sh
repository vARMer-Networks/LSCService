#!/usr/bin/env bash
# Usage: bench/run.sh <luau-binary> <output-file>
# Runs every standalone benchmark (each in a fresh process) and writes META/RESULT lines.
set -u
LUAU="$(realpath "${1:?path to luau CLI}")"; OUT_ARG="${2:?output file}"
mkdir -p "$(dirname "$OUT_ARG")"; OUT="$(realpath "$OUT_ARG")"
cd "$(dirname "$0")"
{
  echo "META|luau_cli|$("$LUAU" --help 2>&1 | head -1 | tr -d '|')"
  echo "META|date_utc|$(date -u +%FT%TZ)"
  echo "META|cpu|$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs)"
  echo "META|cores|$(nproc)"
  echo "META|mem_mb|$(free -m | awk '/Mem:/{print $2}')"
  echo "META|git_rev|$(git rev-parse --short HEAD 2>/dev/null)"
  for i in 1 2 3; do "$LUAU" cold.luau 2>&1 | sed "s/|process|/|process_run$i|/"; done
  for f in compiler runtime micro creation; do "$LUAU" "$f.luau" 2>&1; done
} > "$OUT"
echo "metrics recorded: $(grep -c '^RESULT' "$OUT")"
grep -E '^(error|stacktrace)|\.luau:[0-9]+:' "$OUT" | head -5
