--!nonstrict
-- LSCService Roblox-side benchmark harness.
-- *** NOT EXECUTED during the audit: no Roblox Studio/runtime was available. Treat every result
-- *** it prints as unmeasured until you run it. Output lines use the same format as bench/run.sh:
-- ***   RESULT|roblox|<name>|<metric>|<value>
--
-- Build + run:  rojo build bench/roblox/default.project.json -o LSCServiceBench.rbxl
--               open in Studio, press Play (server), read the Output window.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local moduleInstance = ReplicatedStorage:WaitForChild("LSCService")
local LSCService = require(moduleInstance)

local function emit(name, metric, value) print(string.format("RESULT|roblox|%s|%s|%s", name, metric, tostring(value))) end
local function ms(t0) return (os.clock() - t0) * 1000 end
local function median(list) table.sort(list) return list[math.ceil(#list / 2)] end
local function memMB() return Stats:GetTotalMemoryUsageMb() end

local function measure(name, iterations, fn)
	local samples = table.create(iterations)
	for i = 1, iterations do
		local t0 = os.clock()
		fn(i)
		samples[i] = ms(t0)
	end
	table.sort(samples)
	emit(name, "min_ms", string.format("%.4f", samples[1]))
	emit(name, "median_ms", string.format("%.4f", median(samples)))
	emit(name, "max_ms", string.format("%.4f", samples[#samples]))
	return samples
end

local function sourceOfApproxBytes(target)
	local parts, size, n = {}, 0, 0
	while size < target do
		n += 1
		local block = string.format("local function f%d(a, b)\n\tlocal t = {}\n\tfor i = 1, 10 do t[i] = a * i + b end\n\treturn t[1]\nend\n", n)
		parts[#parts + 1] = block
		size += #block
	end
	parts[#parts + 1] = "return f1(1,2) -- " .. os.clock()
	return table.concat(parts)
end

-- 1. Script container creation (unparented, so nothing starts running) -----------------------
local CONFIGS = {
	{ "script", { type = "Script" } },
	{ "localscript", { type = "LocalScript" } },
	{ "modulescript", { type = "ModuleScript" } },
	{ "runcontext_client", { type = "Script", runcontext = Enum.RunContext.Client } },
	{ "runcontext_server", { type = "Script", runcontext = Enum.RunContext.Server } },
}
for _, entry in CONFIGS do
	local config = table.clone(entry[2])
	config.source = "return 1"
	measure("create_" .. entry[1], 20, function() LSCService(config):Destroy() end)
end
local vluauClone = LSCService("vLuau")
emit("vluau_tree", "descendants", #vluauClone:GetDescendants() + 1)
vluauClone:Destroy()
-- Burst under load: 100 creations back to back, memory before/after (Destroyed afterwards).
do
	local before, t0, made = memMB(), os.clock(), {}
	for i = 1, 100 do made[i] = LSCService({ source = "return " .. i, type = "ModuleScript" }) end
	emit("create_burst_100", "per_script_ms", string.format("%.3f", ms(t0) / 100))
	emit("create_burst_100", "memory_mb_delta_alive", string.format("%.1f", memMB() - before))
	for _, s in made do s:Destroy() end
end

-- 2. Dispatch internals, replicated in isolation (what MainModule/init.luau does per call) ----
do
	local folder = moduleInstance.scrs
	local config = { source = "return 1", type = "Script", runcontext = nil }
	local bind = Instance.new("BindableFunction")
	bind.OnInvoke = function(c) return c.type end
	local direct = function(c) return c.type end
	measure("dispatch_bindablefunction_invoke_x1000", 7, function() for _ = 1, 1000 do bind:Invoke(config) end end)
	measure("dispatch_direct_call_x1000", 7, function() for _ = 1, 1000 do direct(config) end end)
	local templates = {}
	for _, child in folder:GetChildren() do if templates[child.Name] == nil then templates[child.Name] = child end end
	measure("template_findfirstchild_x1000", 7, function() for _ = 1, 1000 do local _ = folder:FindFirstChild(config.type) or folder.Script end end)
	measure("template_dictionary_x1000", 7, function() for _ = 1, 1000 do local _ = templates[config.type] or templates.Script end end)
	measure("template_iife_closure_x1000", 7, function() for _ = 1, 1000 do local _ = (function() return folder:FindFirstChild(config.type) end)() end end)
	local template = folder.Script
	measure("clone_template_only", 20, function() template:Clone():Destroy() end)
	measure("clone_vluau_tree", 20, function() moduleInstance._vLuau:Clone():Destroy() end)
	bind:Destroy()
end

-- 3. Fresh-clone require / compiler cold start (the key unknown behind finding #1) ------------
-- Each created script owns a *new clone* of _vLuau, so each one re-requires the whole module
-- graph and (on first compile) re-instantiates the compiler. Does Roblox share work between clones?
do
	local clones, firstRequire, firstLoad, secondLoad = {}, {}, {}, {}
	for i = 1, 5 do
		local clone = moduleInstance._vLuau:Clone()
		clone.Parent = ServerStorage
		local t0 = os.clock()
		local vluau = require(clone)
		firstRequire[i] = ms(t0)
		local runtime = vluau.new()
		t0 = os.clock()
		local fn = runtime:load("return 1")
		firstLoad[i] = ms(t0)
		fn()
		t0 = os.clock()
		runtime:load("return 2")()
		secondLoad[i] = ms(t0)
		clones[i] = clone
	end
	for i = 1, 5 do
		emit("fresh_clone_" .. i, "first_require_ms", string.format("%.2f", firstRequire[i]))
		emit("fresh_clone_" .. i, "first_runtime_load_ms", string.format("%.2f", firstLoad[i]))
		emit("fresh_clone_" .. i, "second_load_ms", string.format("%.3f", secondLoad[i]))
	end
	local before = memMB()
	for _, c in clones do c:Destroy() end
	task.wait(1)
	emit("fresh_clone", "memory_mb_released_after_destroy", string.format("%.1f", before - memMB()))
end

-- 4. End to end: LSCService(config) -> guest code actually running --------------------------
do
	local samples = {}
	for i = 1, 10 do
		local key = "lsc_bench_done_" .. i
		local t0 = os.clock()
		local signal = workspace:GetAttributeChangedSignal(key)
		local done = false
		signal:Once(function() done = true end)
		local scr = LSCService({
			source = string.format("workspace:SetAttribute(%q, 1)", key),
			type = "Script", parent = workspace,
		})
		while not done and os.clock() - t0 < 30 do RunService.Heartbeat:Wait() end
		samples[i] = if done then ms(t0) else math.huge
		scr:Destroy()
		workspace:SetAttribute(key, nil)
	end
	emit("end_to_end_script_start", "first_ms", string.format("%.1f", samples[1]))
	emit("end_to_end_script_start", "median_ms", string.format("%.1f", median(samples)))
end

-- 5. Compilation: synchronous vs Actor pool (throughput mode). Resolution is limited by
--    Heartbeat polling, so only the medium/large sources are meaningful. -----------------------
do
	local vluau = require(LSCService("vLuau"))
	local compiler = vluau.Compiler()
	local pool = vluau.ParallelCompiler.new({ numWorkers = 2 })
	local ok, info = pool:prewarm(60)
	emit("parallel_pool", "prewarm_ok", tostring(ok))
	if ok then
		for i, worker in info.workers do
			emit("parallel_pool", "worker" .. i .. "_module_require_ms", string.format("%.1f", worker.moduleRequireMs or -1))
			emit("parallel_pool", "worker" .. i .. "_instance_ms", string.format("%.1f", worker.instanceMs or -1))
			emit("parallel_pool", "worker" .. i .. "_committed_bytes", worker.committedBytes or -1)
		end
		compiler.compile("return 0", { raw = true }) -- warm
		for _, spec in { { "small", 60 }, { "medium", 8 * 1024 }, { "large", 100 * 1024 } } do
			local label, bytes = spec[1], spec[2]
			local function src() return if label == "small" then "return 1 -- " .. os.clock() else sourceOfApproxBytes(bytes) end
			local t0 = os.clock()
			compiler.compile(src(), { raw = true })
			emit("compile_" .. label, "sync_ms", string.format("%.2f", ms(t0)))
			t0 = os.clock()
			pool:compileAsync(src(), { raw = true })
			emit("compile_" .. label, "pool_single_job_ms", string.format("%.2f", ms(t0)))
			-- 8 jobs: sequential synchronous vs concurrent on the pool.
			t0 = os.clock()
			for _ = 1, 8 do compiler.compile(src(), { raw = true }) end
			emit("compile_" .. label, "sync_8_jobs_ms", string.format("%.2f", ms(t0)))
			t0 = os.clock()
			local finished = 0
			for _ = 1, 8 do task.spawn(function() pool:compileAsync(src(), { raw = true }); finished += 1 end) end
			while finished < 8 do RunService.Heartbeat:Wait() end
			emit("compile_" .. label, "pool_8_jobs_ms", string.format("%.2f", ms(t0)))
		end
	end
	pool:destroy()
end
print("LSCServiceBench finished")
