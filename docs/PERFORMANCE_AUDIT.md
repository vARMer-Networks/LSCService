# LSCService performance audit

Baseline: `main` @ `b638cd5`. Branch: `optimization/performance-audit` (10 code/test/bench commits listed in D, plus documentation and housekeeping commits).
Line numbers below refer to the **baseline** commit unless stated.

**Read this first: what is and is not verified.** Everything measured here ran in the standalone Luau CLI
(release 0.749) on a shared 1-vCPU Intel Xeon @ 2.30 GHz container with 4 GB RAM. No Roblox Studio or
Roblox runtime was available. Anything that depends on Roblox (instance cloning, `require` of cloned
trees, `BindableFunction`, Actors, Roblox's own Luau build) is **unverified**; a ready-to-run harness is in
`bench/roblox/`. The repo shipped with no tests, benchmarks or build configuration beyond
`default.project.json` and `rokit.toml`, so "existing tests" did not exist to run.

---

## A. Architecture assessment

**Ownership.** LSCService-authored code is `src/MainModule/init.luau` and `src/MainModule/scrs/*`
(five template scripts). Everything under `src/MainModule/_vLuau/` is Luau² by adiont (MIT); git history
shows it landing in one commit, and upstream was not reachable from the sandbox, so per-file edits by
LSCService before this audit cannot be told apart from upstream.

**Script creation path** (`init.luau`)
1. At require time (line 13) it clones `scrs` and `_vLuau` once, creates a `BindableFunction` (14), and
   freezes the environment with `setfenv(0/1, table.freeze{})` (16-17).
2. Each call goes through `bindfunction:Invoke(...)` (53-55) into `handleInteraction`. `"vLuau"` returns a
   clone of the module tree (20). Otherwise the config is validated, a template is chosen with an
   immediately-invoked closure and `FindFirstChild` (30-38), cloned (40), given the source as an attribute
   (42), **and a full clone of the `_vLuau` tree is parented under every new script** (44).
3. Each template does `require(script._vLuau)`, `LuauSquared.new()`, `runtime:load(source, ..., getfenv())`.

**Runtime/compiler path**
- `_vLuau/init.luau` (13-24) eagerly requires every sibling, including the 124 KB `Licenses` text, the
  incremental and parallel compiler wrappers. `compiler/ParallelCompiler.luau` (750 lines) is not required
  by anything on this path.
- `Runtime.new` (LuauSquared 894) is cheap: 0.04 ms measured.
- `Runtime:compile` (2375) creates a **new Texere compiler per runtime** (2393-2394). A Texere compiler is
  a Luau-hosted translation of the Luau compiler with a 16 MiB memory profile
  (`TexereCompiler.luau` 10, 54), cache per instance (68), instantiated eagerly (97-118). Because every
  script owns its own runtime, the compiler's exact-source cache can never hit across scripts.
- The VM is a Luau interpreter written in Luau: `Runtime:_run` (1794) decodes one 32-bit word per
  instruction, dispatches through an if/elseif chain (1911+), keeps registers in a table `r`, and creates four
  closures per frame (`cell` 1823, `get` 1828, `put` 1832, `capture` 1837).
- "Incremental" (`TexereIncrementalCompiler`) is **resumable, time-sliced compilation**, not incremental
  recompilation: there is no dependency tracking or invalidation; an edit recompiles everything.
- "Parallel" (`TexereParallelCompiler`) is an Actor pool; each worker builds its own 16 MiB compiler with the
  cache disabled; jobs and results cross by message.
- GC (`GC.luau`) is opt-in: with no gc config nothing is tracked, so it costs nothing by default.

**Behaviour notes, deliberately left unchanged**
- An unknown `type`, or a table config with `type = "vLuau"`, silently falls back to the `Script` template
  (`init.luau` 37), although the README lists `"vLuau"` among the type values.
- Built with Rojo 7.4.1: `ClientRunContext` is a `LocalScript`; `ServerRunContext` is a `Script` with
  `RunContext = Legacy`. The `runcontext` option therefore selects a template; it does not set the created
  script's `RunContext` property.
- `_vLuau/init.luau` falls back to `require("./src/...")` outside Roblox, which does not match this repo's layout.

## B. Optimization audit

| # | Severity | Finding | Where (baseline) | Status |
|---|---|---|---|---|
| 1 | CRITICAL, **unverified** | Every script gets its own clone of a 63-instance tree holding ~17.9 MB of source (`_vLuau` is 17,905,651 bytes on disk) and re-requires it; a fresh clone also re-instantiates the compiler. Standalone proxy: ~12 ms to require the module graph, ~0.4 s once-per-process cold start (first compiler instance). Whether Roblox shares compiled work between clones is not known | `init.luau` 13, 44; `_vLuau/init.luau` 13-24 | Not changed. Measure with `bench/roblox` section 3 |
| 2 | HIGH, measured | Each runtime keeps its own compiler alive: 777.5 KB retained per instance, 803-807 KB live per script, +~1.1 ms to build; the templates never compile again | `LuauSquared` 2393-2394 | **Fixed** (cecfa58): 807 KB -> 28.6 KB live per script |
| 3 | HIGH, measured | `%` and `//` went through translated primitives (4 host calls + typed-export wrapper): 753 B and 529 B allocated per operation | `LuauSquared` 2256-2257 | **Fixed** (e9706b1) |
| 4 | HIGH, measured | Linear opcode dispatch over 51 branches / 73 comparison terms: the `ADD..POWK` arithmetic branch was last (preceded by 69 terms), the `FORNPREP/FORNLOOP` branch preceded by 53, `CALL` by 27, `RETURN` by 29; each term = upvalue + table lookup | `LuauSquared` 1911-2276 | **Fixed** (43e3048, a24537e) |
| 5 | MEDIUM, measured | Per-instruction `fields()` call (5 returns) and `assert()` call | `LuauSquared` 1370, 1891-1892 | **Fixed** (0289b6d) |
| 6 | MEDIUM, measured | A guest call allocated ~1 KB: argument table + re-packed copy + result table + return table + `r`, `cells`, 4 closures | `LuauSquared` 2106-2130, 1823-1837 | **Partly fixed** (5cd0d19): 1001 -> 761 B/call. Frame tables/closures remain |
| 7 | MEDIUM | `execution.remaining` and `r.current` table writes on every instruction; every register access goes through `get`/`put` | `LuauSquared` 1880-1888, 1828-1836 | Not changed (see E) |
| 8 | LOW, unverified | Per-call closure and `FindFirstChild` in the dispatcher; eager `Licenses` require; unused 750-line `ParallelCompiler.luau` shipped in every clone | `init.luau` 30-38; `_vLuau/init.luau` 13 | Not changed: not measurable here, negligible next to finding 1 |
| 9 | NOT RECOMMENDED | Replace the `BindableFunction`: it probably gives the config a clean copy (isolation); removal changes semantics. Needs a Roblox measurement and a security decision first | `init.luau` 14, 51-55 | - |
| 10 | NOT RECOMMENDED | Frame/object pooling and GC tuning: GC is opt-in so it costs nothing by default; pooled frames would extend lifetimes of guest-visible state for an unmeasured gain | - | - |
| 11 | NOT RECOMMENDED | Editing the generated Texere code (compile time scales superlinearly: 8.3 KB -> 71 ms, 102 KB -> 1.5 s, i.e. 12x bytes -> ~21x time). Generated files should be fixed in their generator | `generated/texere/**` | Roadmap |
| 12 | Observation | Resumable compile is ~1.6x slower than synchronous for the same 8 KB source (115 ms vs 71 ms) and stepping at a 1 ms budget needed ~140 steps; a one-byte edit costs a full recompile | `TexereIncrementalCompiler` | Expected from its design |
| 13 | Observation, unverified | Parallel compilation cannot be measured outside Roblox. Single-compile costs measured here (0.9 ms at 47 B; 71 ms at 8 KB; 1.5 s at 102 KB) suggest dispatch overhead dominates for tiny sources and parallelism can only pay for large ones; each worker also pays module load + a 16 MiB-profile instance. This is a hypothesis, not a result | `TexereParallelCompiler` | Harness section 5 |

## C. Benchmark report

**Method.** `bench/` (standalone) and `tests/`. Absolute timings on this shared core drift by ~30% between
sequential runs (the unchanged native-Luau control rows were the proof), so all comparisons use
`bench/ab.sh`: baseline and branch trees alternate in the same session and the **minimum over 3 rounds**
(2 for compiler/cold) is compared. Native-Luau control rows stayed at 0.97-1.02x, which is the noise floor
(about +-3%). Heap growth is a lower bound: Luau's `collectgarbage` only supports `"collect"` and `"count"`.
Native Luau is shown only as a reference; Roblox has no `loadstring`. Sequential full runs:
`bench/results/baseline.txt`, `bench/results/optimized.txt`.

**VM workloads (min ms, x1 size; scaling at x2/x4 was linear in work before and after)**

| Workload | Baseline | Branch | Speed-up | Slowdown vs native: before -> after |
|---|---|---|---|---|
| arithmetic | 199.6 | 51.8 | 3.9x | ~505x -> ~128x |
| loop | 20.5 | 5.9 | 3.5x | ~344x -> ~100x |
| table | 24.9 | 11.0 | 2.3x | ~77x -> ~34x |
| string | 14.6 | 8.5 | 1.7x | ~39x -> ~22x |
| call (fib) | 9.3 | 5.2 | 1.8x | ~239x -> ~137x |
| memory | 29.6 | 17.6 | 1.7x | ~56x -> ~33x |

All 18 workload/size combinations still return the same checksum as native Luau.

**Per-operation (time ratio branch/baseline; allocation per operation)**

| Op | Time | Allocation |
|---|---|---|
| empty loop iteration | 0.42x | 0 |
| add | 0.37x | 0 |
| `%` | 0.19x | 753 B -> 1 B |
| `//` | 0.22x | 529 B -> 1 B |
| guest call | 0.57x | 1001 B -> 761 B |
| native call (`select`) | 0.58x | 177 B -> 81 B |
| imported call (`math.floor`) | 0.54x | 160 B -> 64 B |

**Per-script creation (standalone approximation: runtime + compile + load + run)**
- Warm end-to-end 2.8 ms with a fresh compiler vs 1.4 ms with a shared compiler (probe only, not shippable
  because scripts live in separate module clones). Of the 2.8 ms, 2.6 ms is compilation.
- 200-script burst: 3.74 -> 3.46 ms per script (VM changes only; compile dominates).
- Live heap per script: **803 KB -> 28.7 KB** with the compiler released (the new template behaviour).
- No leak after dropping runtimes (3 KB over 30 runtimes).
- Cold start (once per process): ~12 ms require, ~0.4 s first compiler instance. Unchanged.

**Compiler / incremental:** unchanged by this work (A/B ratios 0.99-1.00x for warm medium, large and
incremental). A few sub-millisecond and one-shot rows (cold first instance, fresh instance, cache hit) moved
+-50% in the interleaved run even though the files they exercise were not touched; treat those as noise.

**Not measured (Roblox only):** real `LSCService(config)` latency, clone cost, fresh-clone `require`,
`BindableFunction` overhead, Actor pool throughput, native code generation, Roblox's own Luau build.

## D. Implementation report

Branch `optimization/performance-audit`. Files modified in `src/`: `_vLuau/LuauSquared.luau` (**Luau² by
adiont, MIT; headers and attribution untouched**) and the five LSCService templates in `scrs/`.
`MainModule/init.luau` was not modified. No public LSCService API changed; `Runtime:releaseCompiler()` is an
additive method on the embedded runtime.

| Commit | Change |
|---|---|
| `8ef390e` | bench suite + baseline (no source change) |
| `98295a7` | numeric differential test, 87-program behaviour transcript, recorded on unmodified source |
| `0f1f9aa` | Luau conformance gate: 22 upstream MIT files, baseline 13/22 pass (the rest fail at fixed lines on missing host features) |
| `e9706b1` | host `%` and `//` for numbers (bit-identical on 403,025 operand pairs incl. signed zero, inf, NaN, subnormals) |
| `43e3048` | dispatch chain ordered by measured opcode share; 51 branch conditions parsed and proven pairwise disjoint over 83 opcodes (`tools/dispatch.py check`) |
| `5cd0d19` | CALL/RETURN skip unobservable tables (kept when `onCall`/`afterCall`/op hooks are installed) |
| `0289b6d` | inline instruction decode; drop per-instruction `assert` |
| `a24537e` | opcode literals with `--[[NAME]]` annotations (generated by the tool), a load-time guard that asserts each literal still equals `Opcodes.luau` (shown to fire when `ADD` is renumbered), and an offline checker |
| `cecfa58` | `Runtime:releaseCompiler()`; the five templates call it right after load |
| `1faa149` | Roblox-side harness (builds with Rojo 7.4.1, never run) |

**Verification actually performed (standalone Luau 0.749):**
- `tests/numeric_diff.luau`: PASS.
- `tests/equivalence.luau`: the Luau² transcript for all 87 programs is **byte-identical** to the baseline
  recorded before any change. (One program differs from native Luau at baseline and still does:
  `globals_rw`; informational.)
- `tests/conformance.sh`: identical PASS/FAIL set and identical first error text for all 22 files
  (13 pass), before and after.
- `tests/release_compiler.luau`: PASS (memory freed; a later load rebuilds the compiler; idempotent).
- `python3 tools/dispatch.py check`: PASS.
- Rojo 7.4.1 builds both `default.project.json` and `bench/roblox/default.project.json`.

**Not verified:** that the edited templates run inside Roblox (the edit is two lines each and uses only the
new method); that Roblox's Luau `%` and `//` equal the CLI's (they are Luau's own definitions, but only the
CLI was tested); every Roblox-dependent behaviour in section C. The behaviour corpus and conformance files
are a regression gate, not a proof of equivalence: nine conformance files stop at their first host-feature
failure, so they exercise only the code before that line.

## E. Remaining bottlenecks (not implemented)

- **Per-clone `_vLuau` re-require and compiler cold start (finding 1).** Biggest suspected cost, but any fix
  changes the isolation/architecture model; decide after the Roblox numbers.
- **Per-frame allocations in `_run`:** `r`, `cells`, and the `cell/get/put/capture` closures (~761 B/call
  remain). Removing them means restructuring register access and passing state to `capture` explicitly; larger
  blast radius than the changes made, so it was left for a separately reviewed change.
- **Per-instruction table writes** (`execution.remaining`, `r.current`): `r.current` feeds error positions and
  tracebacks, so it cannot simply be deferred without a design for exact positions.
- **Compile-time scaling** in the generated Texere output (superlinear), and compile cost in general
  (0.9 ms for a 47-byte script dominates per-script creation).
- **MainModule micro-costs** (closure per call, `FindFirstChild`, `BindableFunction`): unmeasurable here.

## F. Future roadmap (highest value first)

1. Run `bench/roblox` on `b638cd5` and on the branch tip. Section 3 decides finding 1; sections 2 and 4 decide
   whether MainModule changes are worth anything; section 5 gives the parallel break-even.
2. If clones do not share work: load heavy modules lazily (`Licenses`, the incremental/parallel wrappers,
   compiler chunk modules) and/or share one `_vLuau` instance across scripts, with an explicit isolation review.
3. Refactor `_run` frames: closures out of the per-call path; captured-register analysis at load time so only
   captured registers pay cell indirection.
4. Pre-decode instructions at load time into parallel arrays (op/a/b/c/d) and measure the memory trade-off;
   consider batching the instruction-budget decrement per straight-line run.
5. Investigate the superlinear compile scaling in the Texere generator (allocator / memory profile), not by
   hand-editing generated files.
6. Decide whether `ParallelCompiler.luau` should stay in every clone.
