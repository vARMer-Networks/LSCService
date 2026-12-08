--!nonstrict
-- Standalone compiler benchmarks (Texere² backend as shipped in LSCService).
local Lib = require("./lib")
local TexereCompiler = require("../src/MainModule/_vLuau/compiler/TexereCompiler")
local Incremental = require("../src/MainModule/_vLuau/compiler/TexereIncrementalCompiler")
local OPTS = { optimizationLevel = 1, debugLevel = 1, raw = true }

-- Cold start: first compiler instance + first compile in this process.
local t0 = os.clock()
local compiler = TexereCompiler.new()
local t1 = os.clock()
compiler.compile(Lib.smallSource(), OPTS)
local t2 = os.clock()
Lib.emit("compiler", "cold", "first_instance_ms", string.format("%.2f", (t1 - t0) * 1000))
Lib.emit("compiler", "cold", "first_compile_ms", string.format("%.2f", (t2 - t1) * 1000))

-- Warm compile at three source sizes (unique source each call, so no cache hit).
for _, spec in { { "small", 60 }, { "medium", 8 * 1024 }, { "large", 100 * 1024 } } do
	local label, bytes = spec[1], spec[2]
	local sample = if label == "small" then Lib.smallSource() else Lib.sourceOfApproxBytes(bytes)
	Lib.emit("compiler", "warm_" .. label, "source_bytes", #sample)
	local iters = if label == "large" then 3 else 7
	Lib.time("compiler", "warm_" .. label, function()
		local src = if label == "small" then Lib.smallSource() else Lib.sourceOfApproxBytes(bytes)
		compiler.compile(src, OPTS)
	end, iters, 1)
end

-- Source generation is part of the timed closure above; measure it alone so it can be subtracted.
for _, spec in { { "small", 60 }, { "medium", 8 * 1024 }, { "large", 100 * 1024 } } do
	local label, bytes = spec[1], spec[2]
	Lib.time("compiler", "sourcegen_" .. label, function()
		if label == "small" then Lib.smallSource() else Lib.sourceOfApproxBytes(bytes) end
	end, 7, 1)
end

-- Repeated identical source: exact-source LRU cache hit.
local fixed = Lib.sourceOfApproxBytes(8 * 1024)
compiler.compile(fixed, OPTS)
Lib.time("compiler", "identical_cached_medium", function() compiler.compile(fixed, OPTS) end, 15, 1)
local stats = compiler.getCacheStats()
Lib.emit("compiler", "cache", "hits", stats.hits)
Lib.emit("compiler", "cache", "entries", stats.entries)

-- Fresh compiler instance (what every LSCService script pays, since each Runtime builds its own).
Lib.time("compiler", "fresh_instance", function() TexereCompiler.new() end, 7, 1)
local kb = Lib.retainedKB(function()
	local list = {}
	for i = 1, 20 do list[i] = TexereCompiler.new() end
	return list
end)
Lib.emit("compiler", "fresh_instance", "retained_kb_per_instance", string.format("%.1f", kb / 20))

-- Incremental (resumable, time-sliced) compiler: whole-compile vs stepped, same medium source.
local tc0 = os.clock()
local inc = Incremental.new()
local tc1 = os.clock()
Lib.emit("compiler", "incremental_cold", "instance_ms", string.format("%.2f", (tc1 - tc0) * 1000))
local medium = function() return Lib.sourceOfApproxBytes(8 * 1024) end
inc:compile(medium(), OPTS) -- first-use warmup (lazy chunk load)
Lib.time("compiler", "incremental_whole_medium", function() inc:compile(medium(), OPTS) end, 5, 1)
local stepCount = 0
Lib.time("compiler", "incremental_stepped_medium", function()
	local job = inc:beginCompile(medium(), OPTS)
	local steps = 0
	while not job:step(1) do steps += 1 end
	stepCount = steps + 1
end, 5, 1)
Lib.emit("compiler", "incremental_stepped_medium", "steps_at_1ms_budget", stepCount)
-- Incremental recompilation after a small edit: there is no dependency tracking, so a
-- one-byte change is a full recompile. Measured, not assumed:
local base = medium()
inc:compile(base, OPTS)
local edited = base .. " "
Lib.time("compiler", "incremental_small_edit_medium", function() inc:compile(edited .. string.rep(" ", Lib.unique()), OPTS) end, 5, 1)
