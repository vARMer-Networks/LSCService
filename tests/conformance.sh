#!/usr/bin/env bash
# Usage: tests/conformance.sh <luau-binary> [--record]
# Runs Luau's own conformance files (tests/conformance/*.luau, fetched from luau-lang/luau
# tag 0.749) through Luau², one process per file. Records PASS/FAIL (+ first error text).
# With --record writes results/baseline-conformance.txt; otherwise diffs against it.
set -u
LUAU="$(realpath "${1:?path to luau CLI}")"; MODE="${2:-}"
cd "$(dirname "$0")"; mkdir -p results conformance/_gen
: > results/current-conformance.txt
for f in conformance/*.luau; do
  name="$(basename "$f" .luau)"
  python3 - "$f" "conformance/_gen/run_$name.luau" "$name" <<'PY'
import sys
src=open(sys.argv[1],encoding='latin-1').read(); out=sys.argv[2]; name=sys.argv[3]
lvl=5
while ']'+'='*lvl+']' in src: lvl+=1
eq='='*lvl
open(out,'w',encoding='latin-1').write(f'''--!nonstrict
local LS = require("../../../src/MainModule/_vLuau/LuauSquared")
local src = [{eq}[{src}]{eq}]
local rt
local function guestLoadstring(code, chunk)
	local ok, fn = pcall(function() return rt:load(code, if chunk then "=" .. chunk else nil) end)
	if ok then return fn end
	return nil, fn
end
local function guestCollect(option)
	if option == "count" then return collectgarbage("count") end
	collectgarbage("collect")
	return 0
end
rt = LS.new({{ instructionLimit = 2 ^ 40, limits = {{ sourceBytes = 1024 * 1024 }},
	environment = {{ loadstring = guestLoadstring, collectgarbage = guestCollect }} }})
local ok, err = pcall(function() return rt:load(src, "={name}")() end)
local text = tostring(err):gsub("[\\r\\n]+", " ")
print("CONF|{name}|" .. (if ok then "PASS" else "FAIL " .. text:sub(1, 240)))
''')
PY
  res="$(timeout 45 "$LUAU" "conformance/_gen/run_$name.luau" 2>&1 | grep '^CONF|' | head -1)"
  [ -z "$res" ] && res="CONF|$name|NO-RESULT (crash/timeout)"
  echo "$res" >> results/current-conformance.txt
done
sort -o results/current-conformance.txt results/current-conformance.txt
echo "pass: $(grep -c '|PASS' results/current-conformance.txt) / $(wc -l < results/current-conformance.txt)"
if [ "$MODE" = "--record" ]; then cp results/current-conformance.txt results/baseline-conformance.txt; echo recorded; else
  if diff -u results/baseline-conformance.txt results/current-conformance.txt; then echo "CONFORMANCE IDENTICAL to baseline"; else echo "CONFORMANCE DIFFERS"; exit 1; fi
fi
