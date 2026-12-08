--!nonstrict
-- Standalone VM benchmarks: Luau² interpreter vs native Luau (reference only; Roblox has no loadstring).
-- Each workload also checks that both VMs return the same checksum (a correctness probe).
local Lib = require("./lib")
local LS = require("../src/MainModule/_vLuau/LuauSquared")

local WORKLOADS = {
	arithmetic = { base = 20000, src = [[local n=%d local a,b,c=1.5,2.25,0 for i=1,n do c=c+(a*i-b)/(i+1)+(i%%7)*0.5 a=a+0.001 end return c]] },
	table = { base = 5000, src = [[local n=%d local t={} for i=1,n do t[i]=i*2 end local s=0 for i=1,n do s=s+t[i] end local h={} for i=1,n//4 do h["k"..i]=i end local c=0 for k,v in h do c=c+v end return s+c]] },
	string = { base = 1000, src = [[local n=%d local p={} for i=1,n do p[#p+1]=string.format("%%d:%%s",i,("x"):rep(i%%5)) end local s=table.concat(p,",") local cnt=0 for w in s:gmatch("%%d+") do cnt+=1 end return #s+cnt+(s:find("99:",1,true) or 0)]] },
	call = { base = 15, src = [[local function fib(n) if n<2 then return n end return fib(n-1)+fib(n-2) end return fib(%d)]], step = 2 },
	loop = { base = 60, src = [[local n=%d local c=0 for i=1,n do for j=1,n do if (i+j)%%3==0 then c+=1 elseif i>j then c+=2 end end end return c]] },
	memory = { base = 5000, src = [[local n=%d local keep={} for i=1,n do keep[i]={i,tostring(i),{i}} end return #keep]] },
}
local ORDER = { "arithmetic", "table", "string", "call", "loop", "memory" }
local SCALES = { 1, 2, 4 }

local rt = LS.new({ instructionLimit = 2 ^ 53 - 1 })
local function scaled(w, scale)
	if w.step then return w.base + w.step * (scale - 1) * 1 end -- fib grows exponentially; +2 per scale step
	return w.base * scale
end

for _, name in ORDER do
	local w = WORKLOADS[name]
	for _, scale in SCALES do
		local n = scaled(w, scale)
		local src = string.format(w.src, n)
		local label = string.format("%s_x%d", name, scale)
		local guestFn = rt:load(src)
		local nativeFn = loadstring(src)
		local guestResult, nativeResult
		local g = Lib.time("runtime", label .. "_luau2", function() guestResult = guestFn() end, 5, 1)
		local nat = Lib.time("runtime", label .. "_native", function() nativeResult = nativeFn() end, 5, 1)
		Lib.emit("runtime", label, "param_n", n)
		Lib.emit("runtime", label, "slowdown_vs_native", string.format("%.1f", g.median / math.max(nat.median, 1e-6)))
		Lib.emit("runtime", label, "checksum_match", tostring(guestResult == nativeResult))
		Lib.emit("runtime", label, "heap_growth_kb_luau2_lower_bound", string.format("%.0f", Lib.heapGrowthKB(function() guestFn() end)))
		Lib.emit("runtime", label, "heap_growth_kb_native_lower_bound", string.format("%.0f", Lib.heapGrowthKB(function() nativeFn() end)))
		if name == "memory" then
			local kb = Lib.retainedKB(function() return { guestFn() } end)
			Lib.emit("runtime", label, "retained_kb_after_return", string.format("%.1f", kb))
		end
	end
end
