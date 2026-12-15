#!/usr/bin/env bash
# Interleaved A/B benchmark: alternates a pristine baseline checkout and the working tree so that
# machine drift (shared CPU) hits both equally.
# Usage: bench/ab.sh <luau> <baseline_root> <new_root> <rounds> <bench>...   (bench = micro|runtime|creation|compiler)
set -u
LUAU="$(realpath "$1")"; A="$(realpath "$2")"; B="$(realpath "$3")"; ROUNDS="$4"; shift 4
OUT="$B/bench/results/ab"; rm -rf "$OUT"; mkdir -p "$OUT"
for r in $(seq 1 "$ROUNDS"); do
  for b in "$@"; do
    # copy the bench harness into the baseline tree (it only exists on the audit branch)
    mkdir -p "$A/bench"; cp "$B"/bench/*.luau "$A/bench/"
    (cd "$A/bench" && "$LUAU" "$b.luau" 2>&1 | grep '^RESULT' > "$OUT/A_${b}_$r.txt")
    (cd "$B/bench" && "$LUAU" "$b.luau" 2>&1 | grep '^RESULT' > "$OUT/B_${b}_$r.txt")
  done
done
python3 "$B/bench/compare.py" "$OUT"
