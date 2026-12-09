--!nonstrict
-- Behaviour transcript test. Every program runs under Luau² and under native Luau
-- (loadstring, CLI only). Prints one TRANSCRIPT line per program with the Luau² outcome
-- so two runs (before/after a change) can be diffed byte-for-byte, and reports
-- native-vs-Luau² differences separately (informational, not regressions).
local LS = require("../src/MainModule/_vLuau/LuauSquared")

local corpus = require("./corpus")
local P, order = corpus.P, corpus.order

local function serialize(v, depth)
	depth = depth or 0
	local kind = type(v)
	if kind == "number" then
		if v ~= v then return "nan" end
		if v == 0 and 1 / v < 0 then return "-0" end
		return string.format("%.17g", v)
	elseif kind == "string" then return string.format("%q", v)
	elseif kind == "table" then
		if depth > 3 then return "{...}" end
		local keys = {}
		for k in v do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		local parts = {}
		for _, k in keys do parts[#parts + 1] = serialize(k, depth + 1) .. "=" .. serialize(v[k], depth + 1) end
		return "{" .. table.concat(parts, ",") .. "}"
	elseif kind == "function" or kind == "thread" or kind == "userdata" then return kind
	elseif kind == "vector" then return "vector"
	else return tostring(v) end
end

local function outcome(runner)
	local packed = table.pack(pcall(runner))
	if packed[1] then
		local parts = {}
		for i = 2, packed.n do parts[#parts + 1] = serialize(packed[i]) end
		return "OK " .. table.concat(parts, " ; ")
	end
	local message = tostring(packed[2])
	return "ERR " .. (message:gsub('^%[string "[^"]*"%]:%d+: ', ""))
end

-- Programs that cannot terminate natively (no instruction limit in plain Luau).
local GUEST_ONLY = { error_instruction_limit = true }
local rt = LS.new({ instructionLimit = 200000 })
local diffs, total = 0, 0
for _, name in order do
	local src = P[name]
	local guest = outcome(function() return rt:load(src, "=" .. name)(1, 2) end)
	print("TRANSCRIPT|" .. name .. "|" .. guest)
	total += 1
	local native
	if GUEST_ONLY[name] then
		native = guest
	else
		local nativeFn, compileError = loadstring(src, "=" .. name)
		native = if nativeFn then outcome(function() return nativeFn(1, 2) end) else "COMPILE-ERR " .. tostring(compileError)
	end
	if guest ~= native then
		diffs += 1
		print("NATIVE-DIFF|" .. name .. "|native=" .. native)
	end
end
print(string.format("equivalence: %d programs, %d differ from native Luau (informational)", total, diffs))
