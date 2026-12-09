--!nonstrict
-- Dynamic opcode histogram over the behaviour corpus and the benchmark workloads.
-- Each source is normalised to percentages and the two groups are averaged, so neither a long
-- benchmark loop nor the many tiny corpus programs dominate. Used to order the dispatch chain.
local LS = require("../src/MainModule/_vLuau/LuauSquared")
local Opcodes = require("../src/MainModule/_vLuau/generated/Opcodes")
local corpus = require("../tests/corpus")

local function histogram(sources)
	local totals = {}
	for _, src in sources do
		local counts, sum = {}, 0
		local rt = LS.new({ instructionLimit = 2 ^ 40 })
		rt:onOpcode("*", function(op) counts[op] = (counts[op] or 0) + 1; sum += 1 end)
		pcall(function() rt:load(src)(1, 2) end)
		for op, n in counts do totals[op] = (totals[op] or 0) + n / math.max(sum, 1) end
	end
	local out = {}
	for op, share in totals do out[op] = share / #sources end
	return out
end

local programs = {}
for _, name in corpus.order do if name ~= "error_instruction_limit" and name ~= "call_stack_overflow" then programs[#programs + 1] = corpus.P[name] end end
local workloads = {
	[[local n=3000 local a,b,c=1.5,2.25,0 for i=1,n do c=c+(a*i-b)/(i+1)+(i%7)*0.5 a=a+0.001 end return c]],
	[[local n=1000 local t={} for i=1,n do t[i]=i*2 end local s=0 for i=1,n do s=s+t[i] end local h={} for i=1,n//4 do h["k"..i]=i end local c=0 for k,v in h do c=c+v end return s+c]],
	[[local n=200 local p={} for i=1,n do p[#p+1]=string.format("%d:%s",i,("x"):rep(i%5)) end local s=table.concat(p,",") local cnt=0 for w in s:gmatch("%d+") do cnt+=1 end return #s+cnt]],
	[[local function fib(n) if n<2 then return n end return fib(n-1)+fib(n-2) end return fib(14)]],
	[[local n=30 local c=0 for i=1,n do for j=1,n do if (i+j)%3==0 then c+=1 elseif i>j then c+=2 end end end return c]],
	[[local n=1000 local keep={} for i=1,n do keep[i]={i,tostring(i),{i}} end return #keep]],
}
local a, b = histogram(programs), histogram(workloads)
local merged = {}
for op, v in a do merged[op] = (merged[op] or 0) + v / 2 end
for op, v in b do merged[op] = (merged[op] or 0) + v / 2 end
local list = {}
for op, v in merged do list[#list + 1] = { op, v } end
table.sort(list, function(x, y) return x[2] > y[2] end)
for _, e in list do print(string.format("OPFREQ|%s|%d|%.3f", Opcodes.names[e[1]] or tostring(e[1]), e[1], e[2] * 100)) end
