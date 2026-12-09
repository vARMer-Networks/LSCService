# Roblox-side benchmark harness (NOT executed in the audit)

`LSCServiceBench.server.luau` measures what the standalone Luau CLI suite cannot:

| Section | Question it answers |
| --- | --- |
| 1 `create_*`, `create_burst_100` | Real cost of `LSCService(config)` per template type / RunContext, and memory while scripts live |
| 2 `dispatch_*`, `template_*`, `clone_*` | Cost of `BindableFunction:Invoke`, `FindFirstChild`, the per-call closure, template clone, and the `_vLuau` tree clone (replicated in isolation) |
| 3 `fresh_clone_*` | Does requiring a *fresh clone* of `_vLuau` (what every created script does) cost the same each time, or does Roblox share work between clones? First `runtime:load` shows compiler cold start per clone |
| 4 `end_to_end_script_start` | Time from `LSCService(...)` to guest code running |
| 5 `compile_*`, `parallel_pool_*` | Synchronous compiler vs Actor pool (single job and 8 concurrent jobs), worker startup and committed memory |

Run: `rojo build bench/roblox/default.project.json -o LSCServiceBench.rbxl`, open in Studio, Play, read Output.
Run it once on the baseline commit (`b638cd5`) and once on the branch tip; the `RESULT|roblox|...` lines
can be diffed like the standalone results.
The harness project builds with Rojo 7.4.1 and the script parses cleanly under `luau-analyze`, but it has never been run in Roblox Studio.
