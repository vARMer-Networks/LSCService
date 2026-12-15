--!nonstrict
-- Tiny benchmark helpers shared by every standalone benchmark.
-- Output format (one line per metric, machine-diffable):
--   RESULT|<group>|<name>|<metric>|<value>
local Lib = {}

function Lib.emit(group, name, metric, value)
	print(string.format("RESULT|%s|%s|%s|%s", group, name, metric, tostring(value)))
end

local function percentile(sorted, p)
	local idx = math.max(1, math.min(#sorted, math.ceil(#sorted * p)))
	return sorted[idx]
end

-- Runs fn() `iterations` times after `warmup` unmeasured runs.
-- Reports min / median / p90 / mean in milliseconds.
function Lib.time(group, name, fn, iterations, warmup)
	iterations = iterations or 7
	warmup = warmup or 1
	for _ = 1, warmup do fn() end
	local samples = table.create(iterations)
	for i = 1, iterations do
		collectgarbage("collect")
		local t0 = os.clock()
		fn()
		samples[i] = (os.clock() - t0) * 1000
	end
	table.sort(samples)
	local sum = 0
	for _, s in samples do sum += s end
	local result = {
		min = samples[1], median = percentile(samples, 0.5),
		p90 = percentile(samples, 0.9), mean = sum / #samples,
	}
	Lib.emit(group, name, "min_ms", string.format("%.4f", result.min))
	Lib.emit(group, name, "median_ms", string.format("%.4f", result.median))
	Lib.emit(group, name, "p90_ms", string.format("%.4f", result.p90))
	return result
end

-- Heap retained (KB) by whatever `build` returns, measured after full collections.
-- The returned value is kept alive during the second measurement.
function Lib.retainedKB(build)
	collectgarbage("collect"); collectgarbage("collect")
	local before = collectgarbage("count")
	local held = build()
	collectgarbage("collect"); collectgarbage("collect")
	local after = collectgarbage("count")
	return after - before, held
end

-- Heap growth (KB) across one call of fn with the collector left running.
-- Luau's collectgarbage() only supports "collect" and "count", so allocation cannot be
-- counted exactly. This is a LOWER BOUND on allocation: it is exact only when no GC
-- cycle completes during the call. A negative value means a cycle did run (unusable).
function Lib.heapGrowthKB(fn)
	collectgarbage("collect")
	local before = collectgarbage("count")
	fn()
	return collectgarbage("count") - before
end

-- Deterministic source generators (unique suffix defeats the compiler's exact-source cache).
local uid = 0
function Lib.unique() uid += 1 return uid end

function Lib.smallSource()
	return "local s=0 for i=1,100 do s+=i end return s -- " .. Lib.unique()
end

local function functionBlock(n)
	return string.format([[
local function f%d(a, b)
	local t = {}
	for i = 1, 10 do t[i] = a * i + b end
	if #t > 5 then return t[5] .. "x" else return t[1] end
end
]], n)
end

function Lib.sourceOfApproxBytes(target)
	local parts, size, n = {}, 0, 0
	while size < target do
		n += 1
		local block = functionBlock(n)
		parts[#parts + 1] = block
		size += #block
	end
	parts[#parts + 1] = "return f1(1,2) -- " .. Lib.unique()
	return table.concat(parts)
end

return Lib
