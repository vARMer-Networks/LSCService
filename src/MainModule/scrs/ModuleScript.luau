local source = script:GetAttribute("Source")
script:SetAttribute("Source", "")

local LuauSquared = require(script:WaitForChild("_vLuau"))
local runtime = LuauSquared.new()

local main = runtime:load(source, nil, nil, getfenv())
runtime:releaseCompiler()
return main()
