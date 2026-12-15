--!nonstrict
-- Differential test: the translated numeric primitives Luau² uses for `%` and `//`
-- (ls_mod, ls_idiv) versus the host's own `%` and `//` operators, compared bit-for-bit
-- (sign of zero and infinities included; all NaNs are treated as equal).
local makePrimitives = require("../src/MainModule/_vLuau/generated/Primitives")
local num = makePrimitives()

local function bits(x)
	if x ~= x then return "nan" end
	return string.pack("<d", x)
end

local specials = {
	0, -0, 1, -1, 2, -2, 3, -3, 7, -7, 0.5, -0.5, 1.5, -1.5, 0.1, -0.1, 10, -10, 100, -100,
	1e-308, -1e-308, 5e-324, -5e-324, 2.2250738585072014e-308, 1e-10, -1e-10,
	2^31, -2^31, 2^31 - 1, 2^32, 2^53, -2^53, 2^53 - 1, 2^53 + 2, 2^63, -2^63, 2^64, 1e15, 1e16,
	1e300, -1e300, 1.7976931348623157e308, -1.7976931348623157e308,
	math.huge, -math.huge, 0/0, -(0/0), math.pi, -math.pi, 1/3, -1/3, 4.35, 0.3, 123456789.123,
}

local failures, checked = 0, 0
local function check(a, b)
	checked += 1
	local hostMod, hostIdiv = a % b, a // b
	local primMod, primIdiv = num.ls_mod(a, b), num.ls_idiv(a, b)
	if bits(hostMod) ~= bits(primMod) then
		failures += 1
		if failures <= 20 then print(string.format("MOD  MISMATCH a=%.17g b=%.17g host=%.17g prim=%.17g", a, b, hostMod, primMod)) end
	end
	if bits(hostIdiv) ~= bits(primIdiv) then
		failures += 1
		if failures <= 20 then print(string.format("IDIV MISMATCH a=%.17g b=%.17g host=%.17g prim=%.17g", a, b, hostIdiv, primIdiv)) end
	end
end

for _, a in specials do for _, b in specials do check(a, b) end end
local edgeChecked = checked

-- Deterministic pseudo-random sweep over several magnitude regimes.
local seed = 12345
local function rnd()
	seed = (seed * 1103515245 + 12345) % 2147483648
	return seed / 2147483648
end
local function sample()
	local kind = math.floor(rnd() * 6)
	if kind == 0 then return math.floor(rnd() * 1000) - 500 end
	if kind == 1 then return (rnd() - 0.5) * 2 ^ (math.floor(rnd() * 120) - 60) end
	if kind == 2 then return math.floor((rnd() - 0.5) * 2 ^ 53) end
	if kind == 3 then return rnd() * 10 end
	if kind == 4 then return (rnd() - 0.5) * 1e-300 end
	return -rnd() * 2 ^ (math.floor(rnd() * 1000) - 500)
end
for _ = 1, 400000 do check(sample(), sample()) end

print(string.format("numeric_diff: edge pairs=%d total checked=%d failures=%d", edgeChecked, checked, failures))
if failures > 0 then error("numeric differential FAILED") end
print("numeric_diff: PASS (host % and // are bit-identical to ls_mod / ls_idiv)")
