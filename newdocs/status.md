# Status — 2026-12-13

`oop` branch, aarch64 Linux, classyc built unoptimized (the
default `CMAKE_BUILD_TYPE`, on purpose for debugging), so benchmark times
are for comparison between rows, not absolute.

| suite | result |
|---|---|
| `cy-validate/run-validate.sh` | **96 / 98** files pass. `val-056-byval-gate-lifetime.cy` fails 3 destructor-count checks. `val-073-value-semantics.cy` aborts in `make()` (`corrupted double-linked list`). Neither calls `IndexOf` |
| `cy-validate/run-diag.sh` | **9 / 9** pass (2026-12-13), including `string-cast.cy`, `string-switch.cy`, `method-without-call.cy`. Not re-run after `IndexOf` |
| `examples/run-examples.sh` | **111 / 111** matched expectation, 8 skipped by design (servers/interactive/multi-TU), **0 problems** (re-run after `IndexOf`) |
| `cy-bench/run-bench.sh` | all 10 runs complete (`bench-vec.cy` added), every bench prints OK. Not re-run after `IndexOf` |
| `bugs/run-bugs.sh` | **46 / 47** exit 0 (2026-12-13). `034` (macros inside f-string braces) is `WONTFIX` and exits 1. `032` exits 0; its child exits 1 on the uncaught exception and the trace names the throw line. `007` and `015` are diag tests and are not in `bugs/`. The run is `001`–`049` except those two. Not re-run after `IndexOf` |
| `newdocs/check.sh` | **38 / 38** snippets match after `IndexOf` (`strings-basics`, `strings-pitfalls`, and the `port = 9000` warning in `defaults-errors`) |

`String.Find` is gone. `IndexOf` returns a code-point index or `-1`, and
`LastIndexOf` is the same search from the end. `Contains` is `IndexOf >= 0`.
`sketch/issues-check/run.sh` matches every probe's EXPECT, including
`string-indexof.cy` and `string-find-gone.cy`. Bench, bugs, and diag were
not re-run after this search change. The two validate failures are lifetime
tests in the same uncommitted tree as the earlier destructor fixes.

## Benchmarks (ns per operation)

| | |
|---|---|
| C function / non-virtual method / devirtualized virtual | 0.62 / 0.54 / 0.54 |
| virtual, 1 type / 4 types / interface `Ref<I>` | 1.68 / 4.21 / 2.09 |
| field / auto-property read | 0.42 / 0.43 |
| `Func` call / C function pointer | ≈ 4.6 / 1.7 |
| `Vec3f` `p = p + v * dt` / scalar C equivalent | 4.6 / 1.3 |
| `Mat4f` multiply / `TransformPoint` | 37 / 6.9 |
| make + call a closure / store one in a field | 47 / 98 |
| Event fire, per handler | 6–10 |
| `String t = obj.Name` / `strlen(obj.Name)` | 15 / 1.8 |
| try, nothing thrown / throw + catch | 20 / 126 |

Full output: `sh cy-bench/run-bench.sh`.
