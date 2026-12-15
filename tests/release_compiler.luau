--!nonstrict
-- Runtime:releaseCompiler: frees the per-runtime compiler, and a later load still works.
local LS = require("../src/MainModule/_vLuau/LuauSquared")
LS.new():load("return 1")() -- warm module graph so only per-runtime memory is measured
local function live(release)
	collectgarbage("collect"); collectgarbage("collect")
	local before = collectgarbage("count")
	local held = {}
	for i = 1, 40 do
		local rt = LS.new()
		local fn = rt:load("local s=0 for i=1,10 do s+=i end return s + " .. i)
		if release then rt:releaseCompiler() end
		held[i] = fn
	end
	collectgarbage("collect"); collectgarbage("collect")
	local kb = (collectgarbage("count") - before) / 40
	local sum = 0
	for i, fn in held do sum += fn() - i end
	assert(sum == 40 * 55, "released-compiler scripts must still run")
	return kb
end
local kept, released = live(false), live(true)
print(string.format("release_compiler: live KB per script kept=%.1f released=%.1f", kept, released))
assert(released < kept / 5, "releasing the compiler should free most of the per-script memory")
local rt = LS.new()
rt:load("return 1")
rt:releaseCompiler()
assert(rt:load("return 2")() == 2, "load after releaseCompiler must rebuild the compiler and work")
rt:releaseCompiler(); rt:releaseCompiler() -- idempotent
print("release_compiler: PASS")
