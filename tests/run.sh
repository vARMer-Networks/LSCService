#!/usr/bin/env bash
# Usage: tests/run.sh <luau-binary> [--record]
# Runs the regression tests. With --record, (re)writes tests/results/baseline-transcript.txt;
# otherwise diffs the Luau² behaviour transcript against it.
set -u
LUAU="$(realpath "${1:?path to luau CLI}")"; MODE="${2:-}"
cd "$(dirname "$0")"
mkdir -p results
status=0
echo "== numeric differential (host %,// vs ls_mod/ls_idiv) =="
"$LUAU" numeric_diff.luau || status=1
echo "== releaseCompiler =="
"$LUAU" release_compiler.luau || status=1
echo "== behaviour transcript =="
timeout 120 "$LUAU" equivalence.luau > results/current-output.txt 2>&1 || { echo "equivalence run failed"; tail -5 results/current-output.txt; status=1; }
grep '^TRANSCRIPT' results/current-output.txt > results/current-transcript.txt
tail -1 results/current-output.txt
if [ "$MODE" = "--record" ]; then
  cp results/current-transcript.txt results/baseline-transcript.txt
  echo "recorded $(wc -l < results/baseline-transcript.txt) transcript lines"
else
  if diff -u results/baseline-transcript.txt results/current-transcript.txt > results/transcript.diff; then
    echo "TRANSCRIPT IDENTICAL to baseline ($(wc -l < results/current-transcript.txt) programs)"
  else
    echo "TRANSCRIPT DIFFERS from baseline:"; head -40 results/transcript.diff; status=1
  fi
fi
exit $status
