--!nonstrict
-- Standalone approximation of the per-script work LSCService's templates do:
--   LuauSquared.new() -> runtime:load(source) -> run main chunk.
-- (Instance cloning / require-per-clone costs are Roblox-only; see bench/roblox/.)
local Lib = require("./lib")
local LS = require("../src/MainModule/_vLuau/LuauSquared")
local TexereCompiler = require("../src/MainModule/_vLuau/compiler/TexereCompiler")

local SRC = "print = print local s=0 for i=1,100 do s+=i end return s"
-- Process-level cold start is measured separately by cold.luau; warm the module graph once here.
LS.new():load(Lib.smallSource())

local function splitSample(shared)
	local t0 = os.clock()
	local rt = LS.new()
	local t1 = os.clock()
	if shared then rt._compiler = shared end -- probe only: injects a pre-built compiler
	local bytes = rt:compile(Lib.smallSource(), nil, true)
	local t2 = os.clock()
	local fn = rt:loadBytecode(bytes)
	local t3 = os.clock()
	fn()
	local t4 = os.clock()
	return (t1 - t0) * 1000, (t2 - t1) * 1000, (t3 - t2) * 1000, (t4 - t3) * 1000
end

local function medianOf(list) table.sort(list) return list[math.ceil(#list / 2)] end

for _, mode in { "fresh_compiler_per_runtime", "shared_compiler_probe" } do
	local shared = if mode == "shared_compiler_probe" then TexereCompiler.new() else nil
	local newT, compT, loadT, runT = {}, {}, {}, {}
	splitSample(shared) -- warmup
	for i = 1, 15 do
		collectgarbage("collect")
		local a, b, c, d = splitSample(shared)
		newT[i], compT[i], loadT[i], runT[i] = a, b, c, d
	end
	Lib.emit("creation", mode, "runtime_new_median_ms", string.format("%.4f", medianOf(newT)))
	Lib.emit("creation", mode, "compile_median_ms", string.format("%.4f", medianOf(compT)))
	Lib.emit("creation", mode, "decode_load_median_ms", string.format("%.4f", medianOf(loadT)))
	Lib.emit("creation", mode, "run_median_ms", string.format("%.4f", medianOf(runT)))
	Lib.time("creation", mode .. "_end_to_end", function()
		local rt = LS.new()
		if shared then rt._compiler = shared end
		rt:load(Lib.smallSource())()
	end, 15, 2)
end

-- Repeated creation under load: N scripts back to back, and what stays alive afterwards.
for _, count in { 50, 200 } do
	local t0 = os.clock()
	local held = {}
	for i = 1, count do
		local rt = LS.new()
		held[i] = rt:load(Lib.smallSource())
		held[i]()
	end
	local elapsed = (os.clock() - t0) * 1000
	Lib.emit("creation", "burst_" .. count, "total_ms", string.format("%.1f", elapsed))
	Lib.emit("creation", "burst_" .. count, "per_script_ms", string.format("%.3f", elapsed / count))
	collectgarbage("collect"); collectgarbage("collect")
	local withLive = collectgarbage("count")
	held = nil
	collectgarbage("collect"); collectgarbage("collect")
	local afterDrop = collectgarbage("count")
	Lib.emit("creation", "burst_" .. count, "live_kb_per_script", string.format("%.1f", (withLive - afterDrop) / count))
end

-- Same burst, but releasing the compiler right after load, as the shipped templates now do.
-- (Baseline trees lack Runtime:releaseCompiler, so fall back to clearing the private field.)
do
	local count = 200
	local release = LS.new().releaseCompiler or function(self) self._compiler = nil end
	collectgarbage("collect"); collectgarbage("collect")
	local before = collectgarbage("count")
	local t0 = os.clock()
	local held = {}
	for i = 1, count do
		local rt = LS.new()
		local fn = rt:load(Lib.smallSource())
		release(rt)
		fn()
		held[i] = fn
	end
	local elapsed = (os.clock() - t0) * 1000
	collectgarbage("collect"); collectgarbage("collect")
	Lib.emit("creation", "burst_released_200", "per_script_ms", string.format("%.3f", elapsed / count))
	Lib.emit("creation", "burst_released_200", "live_kb_per_script", string.format("%.1f", (collectgarbage("count") - before) / count))
	held = nil
end

-- Retention check: do dropped runtimes release their compilers?
collectgarbage("collect"); collectgarbage("collect")
local before = collectgarbage("count")
do
	local list = {}
	for i = 1, 30 do local rt = LS.new() rt:load(Lib.smallSource()) list[i] = rt end
	list = nil
end
collectgarbage("collect"); collectgarbage("collect")
Lib.emit("creation", "retention", "leaked_kb_after_30_dropped_runtimes", string.format("%.1f", collectgarbage("count") - before))
