--!nonstrict
-- Behaviour transcript test. Every program runs under Luau² and under native Luau
-- (loadstring, CLI only). Prints one TRANSCRIPT line per program with the Luau² outcome
-- so two runs (before/after a change) can be diffed byte-for-byte, and reports
-- native-vs-Luau² differences separately (informational, not regressions).
local LS = require("../src/MainModule/_vLuau/LuauSquared")

local P = {} -- name -> source
local order = {}
local function add(name, src) P[name] = src; order[#order + 1] = name end

-- arithmetic (register, constant, reverse-constant forms; mod/idiv edge cases)
add("arith_basic", "local a,b=7,3 return a+b,a-b,a*b,a/b,a%b,a//b,a^b")
add("arith_const", "local a=7 return a+3,a-3,a*3,a/3,a%3,a//3,a^3,3-a,3/a,3%a,3//a,3^a")
add("arith_negative_mod", "local r={} for _,a in {7,-7,7.5,-7.5,0,-0} do for _,b in {3,-3,2.5,-2.5} do r[#r+1]=a%b r[#r+1]=a//b end end return table.concat(r,',')")
add("arith_mod_special", "local i,n=math.huge,0/0 return 5%i,-5%i,5%-i,i%5,n%5,5%n,5%0,-5%0,0%5,5//0,-5//0,0//0,i//5,5//i,-5//i")
add("arith_zero_sign", "local z=-0 return 1/z, 1/(0*-1), 1/(-0%5), 1/(0%-5), 1/(-0//5)")
add("arith_large", "return 2^53+1, 2^53%3, (2^53)//3, 1e308*10, -1e308*10, 1e300%7, 5e-324//1")
add("arith_precedence", "return 2+3*4^2%5//2-1, -2^2, (2^3)^2, 2^3^2, 7%4*2, 7//2%3")
add("arith_vector_like", "local t=setmetatable({},{__add=function(a,b) return 'add' end,__mod=function() return 'mod' end,__idiv=function() return 'idiv' end,__unm=function() return 'unm' end}) return t+1,1+t,t%2,2%t,t//2,2//t,-t")
add("arith_string_coerce", "return '10'+5, '3'*'4', '7'%'4', '7'//'2', pcall(function() return {}+1 end)")
add("arith_errors", "local ok1,e1=pcall(function() local a='x' return a+1 end) local ok2,e2=pcall(function() local a=nil return a%2 end) local ok3,e3=pcall(function() local a={} return a//2 end) return ok1,e1,ok2,e2,ok3,e3")
add("compare_all", "local r={} local vals={1,2,2.5,-1,0,'a','b'} for _,a in vals do for _,b in vals do if type(a)==type(b) then r[#r+1]=(a<b and 1 or 0)..(a<=b and 1 or 0)..(a>b and 1 or 0)..(a>=b and 1 or 0)..(a==b and 1 or 0)..(a~=b and 1 or 0) end end end return table.concat(r,',')")
add("compare_mixed_error", "local ok,e=pcall(function() return 1<'a' end) return ok,e")
add("compare_nan", "local n=0/0 return n==n,n~=n,n<n,n<=n,n>n,n>=n,n<1,1<n")
add("jumpxeq_k", "local r={} for _,v in {nil,true,false,1,2,'a','b'} do r[#r+1]=tostring((v==nil and 'n') or (v==true and 't') or (v==1 and 'one') or (v=='a' and 'A') or 'other') end return table.concat(r,',')")
add("logic_and_or", "local a,b,c=nil,false,0 return a and 1,b and 1,c and 1,a or 2,b or 2,c or 2,(a or b) and 3, not a, not c")
add("logic_andk_ork", "local x=false local y=5 return x and 'k', x or 'k', y and 'k', y or 'k'")
-- loops
add("for_basic", "local s=0 for i=1,10 do s+=i end return s")
add("for_step", "local r={} for i=10,1,-3 do r[#r+1]=i end for i=1,2,0.25 do r[#r+1]=i end for i=3,1 do r[#r+1]='never' end return table.concat(r,',')")
add("for_float_accum", "local c=0 for i=0,1,0.1 do c+=1 end return c")
add("for_errors", "local ok1,e1=pcall(function() for i=1,'x' do end end) local ok2,e2=pcall(function() for i=1,10,0 do break end return 'zero-step-ok' end) local ok3,e3=pcall(function() for i={},1 do end end) return ok1,e1,ok2,e2,ok3,e3")
add("for_numeric_strings", "local c=0 for i='1','3' do c+=i end return c")
add("for_nested_break_continue", "local r={} for i=1,5 do for j=1,5 do if j>i then break end if (i+j)%2==0 then continue end r[#r+1]=i*10+j end end return table.concat(r,',')")
add("while_repeat", "local i,s=0,0 while i<5 do i+=1 s+=i end repeat s+=1 i-=1 until i<=0 return s,i")
add("generic_for_pairs", "local t={a=1,b=2,c=3,10,20,30} local n,s=0,0 for k,v in pairs(t) do n+=1 s+=v end return n,s")
add("generic_for_ipairs_next", "local t={5,6,nil,8} local r={} for i,v in ipairs(t) do r[#r+1]=i..'='..v end for k,v in next,{x=1} do r[#r+1]=k..v end return table.concat(r,',')")
add("generic_for_iter_mt", "local t=setmetatable({},{__iter=function(self) local i=0 return function() i+=1 if i<=3 then return i,i*i end end end}) local r={} for k,v in t do r[#r+1]=k..':'..v end return table.concat(r,',')")
add("generic_for_custom", "local function range(n) local i=0 return function() i+=1 if i<=n then return i end end end local s=0 for v in range(100) do s+=v end return s")
add("generic_for_table_direct", "local t={10,20,30,x=1} local r={} for k,v in t do r[#r+1]=tostring(k)..'='..v end table.sort(r) return table.concat(r,',')")
-- calls, closures, varargs
add("call_multi_return", "local function f(...) return ... end local a,b,c=f(1,2,3) local t={f(1,2,3)} local u={f(1,2,3),10} return a,b,c,#t,#u,(f(7,8,9))")
add("call_varargs", "local function f(...) local n=select('#',...) return n,... end return f(),f(nil),f(nil,nil),(f(1,2,3))")
add("call_select_unpack", "return select(2,'a','b','c'), select(-1,'a','b','c'), select('#'), table.unpack({1,2,3},2), table.unpack({1,2,3},1,5)")
add("call_recursion", "local function fib(n) if n<2 then return n end return fib(n-1)+fib(n-2) end return fib(15)")
add("call_deep", "local function d(n) if n==0 then return 0 end return 1+d(n-1) end return d(1500)")
add("call_stack_overflow", "local function d() return 1+d() end local ok,e=pcall(d) return ok, tostring(e):match('stack overflow') ~= nil")
add("call_tail", "local function f(n,acc) if n==0 then return acc end return f(n-1,acc+n) end return f(3000,0)")
add("call_method", "local obj={v=5} function obj:get(x) return self.v+x end function obj.static(a,b) return a*b end return obj:get(2),obj.static(3,4),('abc'):upper(),('x'):rep(3)")
add("call_nonfunction_error", "local ok,e=pcall(function() local t={} t.x() end) local ok2,e2=pcall(function() local t={} t:y() end) local ok3,e3=pcall(function() local f=nil f() end) return ok,e,ok2,e2,ok3,e3")
add("closure_upvalue_shared", "local function mk() local n=0 return function() n+=1 return n end,function() return n end end local inc,get=mk() inc() inc() return get(), (function() inc() return get() end)()")
add("closure_loop_capture", "local fs={} for i=1,3 do fs[i]=function() return i end end local r={} for _,f in fs do r[#r+1]=f() end local ws={} local j=0 while j<3 do j+=1 local k=j ws[j]=function() k+=10 return k end end return table.concat(r,','),ws[1](),ws[1](),ws[2]()")
add("closure_recursive_local", "local function f(n) return n<=1 and 1 or n*f(n-1) end local g=f return g(10)")
add("closure_setfenv_getfenv", "local f=function() return x end local before=f() setfenv(f,{x=42}) return before,f(),type(getfenv(f))")
add("globals_rw", "gx=1 gx+=1 local r=gx gx=nil return r,gx,type(print),_G==getfenv()")
add("import_chain", "return math.floor(2.7),math.max(1,5,3),string.format('%05.1f',3.14159),table.concat({1,2},'-'),math.pi>3,bit32.band(0xFF,0x0F),utf8.char(72,105)")
-- tables
add("table_ctor", "local t={1,2,3,x=1,[10]=5,y={z=1}} return #t,t.x,t[10],t.y.z,t[2]")
add("table_setlist_varargs", "local function f(...) return {...},{n=select('#',...),...} end local a,b=f(1,2,nil,4) return #a,b.n,b[4]")
add("table_dup_constant", "local r={} for i=1,3 do local t={a=1,b=2} t.a+=i r[#r+1]=t.a..t.b end return table.concat(r,',')")
add("table_len_border", "local t={} for i=1,100 do t[i]=i end t[#t]=nil t[#t+1]=1 return #t, rawlen(t)")
add("table_funcs", "local t={5,2,8,1} table.sort(t) table.insert(t,3) table.insert(t,1,0) local r=table.remove(t) return table.concat(t,','),r,#t,table.find(t,8),table.unpack(t,1,2)")
add("table_clear_clone_freeze", "local t=table.freeze({1,2}) local c=table.clone(t) c[3]=3 local ok=pcall(function() t[3]=1 end) return #c,ok,table.isfrozen(t),table.isfrozen(c)")
add("table_metatable_index", "local base={greet=function() return 'hi' end} local obj=setmetatable({},{__index=base,__newindex=function(t,k,v) rawset(t,k,v*2) end,__len=function() return 99 end,__call=function(self,a) return a+1 end}) obj.v=5 return obj.greet(),obj.v,#obj,obj(1)")
add("table_metatable_eq_lt_concat", "local mt={__eq=function() return true end,__lt=function() return true end,__le=function() return false end,__concat=function(a,b) return 'cat' end} local a,b=setmetatable({},mt),setmetatable({},mt) return a==b,a<b,a<=b,a..'x','x'..a")
add("table_index_nonexistent_error", "local ok,e=pcall(function() local t=nil return t.x end) local ok2,e2=pcall(function() local t={} t.x.y=1 end) return ok,e,ok2,e2")
add("table_next_during_modify", "local t={a=1,b=2,c=3} for k in pairs(t) do t[k]=nil end return next(t)")
-- strings
add("string_concat_ops", "local a,b='x',5 return a..b, a..b..a, 1 ..2, ('a'):rep(3,'-'), #('héllo')")
add("string_methods", "local s='Hello, World' return s:lower(),s:upper(),s:len(),s:sub(2,4),s:sub(-5),s:find('World'),s:find('o',1,true),s:match('(%a+), (%a+)'),s:gsub('o','0'),s:byte(1,3),s:rep(2,'|'),s:reverse()")
add("string_format", "return string.format('%d|%5.2f|%s|%q|%x|%05d|%-5s|%%',42,3.14159,'s','q\"',255,42,'ab')")
add("string_gmatch_gsub", "local r={} for k,v in ('a=1, b=2'):gmatch('(%w+)=(%w+)') do r[#r+1]=k..v end return table.concat(r,','),(('hello'):gsub('l',{l='L'})),(('abc'):gsub('%w',function(c) return c:upper() end))")
add("string_index_error", "local ok,e=pcall(function() local s='x' return s.y.z end) return ok,e")
add("string_tostring_tonumber", "return tostring(1e15),tostring(1e16),tostring(0.1),tostring(-0),tostring(1/0),tostring(0/0),tonumber('0x10'),tonumber('  5  '),tonumber('5x'),tonumber('10',2),tonumber(nil)")
add("string_coerce_concat_numbers", "return 1.5 ..'', 10 ..'', 2^53 ..'', -0 ..''")
-- errors, pcall, error values
add("error_string_position", "local ok,e=pcall(function() error('boom') end) local ok2,e2=pcall(function() error('lvl0',0) end) local ok3,e3=pcall(function() error('lvl2',2) end) return ok,e,ok2,e2,ok3,e3")
add("error_table_value", "local ok,e=pcall(function() error({code=7}) end) return ok,type(e),e.code")
add("error_xpcall_handler", "local ok,e=xpcall(function() error('x') end,function(m) return 'handled:'..tostring(m) end) return ok,e")
add("error_assert", "local ok,e=pcall(assert,false,'amsg') local ok2,e2=pcall(assert,nil) local ok3,v=pcall(assert,1,'unused') return ok,e,ok2,e2,ok3,v")
add("error_nested_pcall", "local ok,inner=pcall(function() local ok2,e2=pcall(error,'in') error('out:'..e2,0) end) return ok,inner")
add("error_runtime_messages", "local msgs={} for _,f in {function() return #nil end,function() return -{} end,function() return nil..'x' end,function() return ({})() end,function() return 1<{} end} do local ok,e=pcall(f) msgs[#msgs+1]=tostring(e) end return table.concat(msgs,'|')")
add("error_instruction_limit", "local ok,e=pcall(function() while true do end end) return ok,e")
-- coroutines
add("coroutine_basic", "local co=coroutine.create(function(a,b) local c=coroutine.yield(a+b) local d,e=coroutine.yield(c*2) return d+e end) local r={} local _,x=coroutine.resume(co,1,2) r[#r+1]=x _,x=coroutine.resume(co,10) r[#r+1]=x _,x=coroutine.resume(co,3,4) r[#r+1]=x r[#r+1]=coroutine.status(co) r[#r+1]=tostring(coroutine.resume(co)) return table.concat(r,',')")
add("coroutine_wrap_loop", "local gen=coroutine.wrap(function() for i=1,5 do coroutine.yield(i*i) end end) local r={} for i=1,5 do r[#r+1]=gen() end return table.concat(r,',')")
add("coroutine_error", "local co=coroutine.create(function() error('co-err') end) local ok,e=coroutine.resume(co) return ok,e,coroutine.status(co)")
add("coroutine_yield_in_pcall", "local co=coroutine.create(function() local ok,v=pcall(function() local x=coroutine.yield(1) error('after:'..x) end) coroutine.yield(tostring(ok)..tostring(v)) return 'done' end) local _,a=coroutine.resume(co) local _,b=coroutine.resume(co,'X') local _,c=coroutine.resume(co) return a,b,c")
add("coroutine_isyieldable_running", "local co=coroutine.create(function() return coroutine.isyieldable(),coroutine.running()~=nil end) local ok,a,b=coroutine.resume(co) return ok,a,b,coroutine.isyieldable()")
-- misc library
add("math_funcs", "return math.abs(-3),math.ceil(1.2),math.floor(-1.2),math.sqrt(16),math.clamp(15,0,10),math.sign(-4),math.round(2.5),math.fmod(7,3),math.fmod(-7,3),math.log(8,2),math.max(1),pcall(math.max)")
add("bit32_ops", "return bit32.band(0xF0F0,0xFF00),bit32.bor(1,2,4),bit32.bxor(5,3),bit32.bnot(0),bit32.lshift(1,31),bit32.rshift(0x80000000,31),bit32.arshift(-8,1),bit32.extract(0xABCD,4,8),bit32.countlz(1)")
add("select_negative_and_type", "return type(nil),type(1),type('s'),type({}),type(print),type(function() end),typeof and typeof(1),select('#',nil,nil)")
add("rawops", "local t=setmetatable({},{__index=function() return 'mt' end,__newindex=function() error('no') end}) rawset(t,'a',1) return rawget(t,'a'),rawget(t,'b'),t.b,rawequal(t,t),rawlen({1,2})")
add("buffer_ops", "local b=buffer.create(8) buffer.writeu32(b,0,0xDEADBEEF) buffer.writef32(b,4,1.5) return buffer.readu32(b,0),buffer.readf32(b,4),buffer.len(b),buffer.readu8(b,0)")
add("utf8_ops", "local s='héllo' local n=0 for _,c in utf8.codes(s) do n+=1 end return utf8.len(s),n,utf8.char(233),#utf8.charpattern")
add("vararg_in_main", "local a,b=... return select('#',...),a,b")
add("integer_float_keys", "local t={} t[1]=1 t[1.0]=2 t[2^53]=3 return t[1],#t,t[2^53]")
add("shadowing_scopes", "local x=1 do local x=2 do local x=3 end end local f=function() local x=x+10 return x end return x,f()")
add("long_expression_chain", "local a=1 return ((((a+1)*2-3)/4+5)%6)^2//1 .. '', (a<2 and a>0 and 'in' or 'out')")
add("numeric_loop_mixed_ops", "local c=0 for i=1,200 do c=c+(i*3)%7-(i//5)+i/(i+1) end return c")
add("string_heavy_loop", "local p={} for i=1,50 do p[#p+1]=('%d:%s'):format(i,('x'):rep(i%4)) end local s=table.concat(p,',') return #s,select(2,s:gsub('x','')),s:sub(1,20)")
add("table_heavy_loop", "local t={} for i=1,200 do t[i]={i,tostring(i)} end local s=0 for _,v in t do s+=v[1]+#v[2] end return s,#t")
add("object_oop", "local A={} A.__index=A function A.new(v) return setmetatable({v=v},A) end function A:add(o) return A.new(self.v+o.v) end local B=setmetatable({},{__index=A}) B.__index=B function B.new(v) local o=A.new(v) return setmetatable(o,B) end function B:double() return self:add(self) end return B.new(21):double().v")
add("vector_if_available", "if vector then local v=vector.create(1,2,3) return v.x+v.y+v.z,(v*2).x,#tostring(v)>0 end return 'no-vector'")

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
