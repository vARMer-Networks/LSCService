--!nonstrict
-- Per-operation cost inside the Luau² interpreter. Each guest loop runs N iterations; the
-- empty loop is measured too so its cost can be subtracted. Heap growth is a lower bound
-- (see lib.heapGrowthKB); N is small enough that usually no GC cycle completes.
local Lib = require("./lib")
local LS = require("../src/MainModule/_vLuau/LuauSquared")
local N = 4000
local CASES = {
	{ "empty_loop", "for i=1,%d do end" },
	{ "add", "local a=0 for i=1,%d do a=a+i end" },
	{ "mul_div", "local a=1 for i=1,%d do a=i*2/3 end" },
	{ "mod", "local a=0 for i=1,%d do a=i%%7 end" },
	{ "idiv", "local a=0 for i=1,%d do a=i//7 end" },
	{ "getglobal_setglobal", "for i=1,%d do g=i end" },
	{ "table_index", "local t={1,2,3} local a for i=1,%d do a=t[2] end" },
	{ "table_field_set", "local t={} for i=1,%d do t.x=i end" },
	{ "import_math_floor", "local a for i=1,%d do a=math.floor(i) end" },
	{ "guest_call", "local function f(x) return x end local a for i=1,%d do a=f(i) end" },
	{ "native_call_select", "local a for i=1,%d do a=select('#',i) end" },
	{ "concat", "local s for i=1,%d do s='a'..i end" },
	{ "string_method", "local s='abc' local a for i=1,%d do a=s:sub(1,1) end" },
	{ "closure_create", "local f for i=1,%d do f=function() return i end end" },
	{ "newtable_empty", "local t for i=1,%d do t={} end" },
}
local rt = LS.new({ instructionLimit = 2 ^ 53 - 1 })
local baseline
for _, case in CASES do
	local name, tpl = case[1], case[2]
	local fn = rt:load(string.format(tpl, N))
	local result = Lib.time("micro", name, function() fn() end, 7, 1)
	local growth = math.huge
	for _ = 1, 5 do
		local g = Lib.heapGrowthKB(fn)
		if g >= 0 and g < growth then growth = g end
	end
	local perIterNs = result.median * 1e6 / N
	if name == "empty_loop" then baseline = perIterNs end
	Lib.emit("micro", name, "ns_per_iter", string.format("%.0f", perIterNs))
	Lib.emit("micro", name, "ns_per_iter_minus_empty_loop", string.format("%.0f", perIterNs - (baseline or 0)))
	Lib.emit("micro", name, "heap_bytes_per_iter_lower_bound", if growth == math.huge then "n/a" else string.format("%.0f", growth * 1024 / N))
end
