# Conformance files

These `.luau` files are copied unmodified from the Luau project
(https://github.com/luau-lang/luau, tag 0.749, `tests/conformance/`), which is MIT licensed
(Copyright (c) Roblox Corporation). They are used only as a regression gate:
`tests/conformance.sh` runs each through Luau² and diffs PASS/FAIL (and the first error)
against `tests/results/baseline-conformance.txt`, recorded on the unmodified source.
Most failures in the baseline are host-feature gaps (e.g. `debug`, `newproxy`), not regressions.
