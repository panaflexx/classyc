# Status — 2026-12-13

`oop` branch, aarch64 Linux, classyc built unoptimized (the
default `CMAKE_BUILD_TYPE`, on purpose for debugging), so benchmark times
are for comparison between rows, not absolute.

| suite | result |
|---|---|
| `cy-validate/run-validate.sh` | **98 / 98** files pass, 0 failed, 0 crashed (`val-056` and `val-073` fixed) |
| `cy-validate/run-diag.sh` | **10 / 10** pass, including `string-char-cmp.cy`, `string-cast.cy`, `string-switch.cy`, `method-without-call.cy` |
| `examples/run-examples.sh` | **111 / 111** matched expectation, 8 skipped by design (servers/interactive/multi-TU), **0 problems** (re-run after `IndexOf`) |
| `cy-bench/run-bench.sh` | all 10 runs complete (`bench-vec.cy` added), every bench prints OK. Not re-run after `IndexOf` |
| `bugs/run-bugs.sh` | **47 / 47** exit 0 (`034-fstring-macros.cy` fixed; `032` exits 0 and its child exits 1 on the uncaught exception naming the throw line; `007` and `015` are diag tests) |
| `newdocs/check.sh` | **38 / 38** snippets match (`strings-basics`, `strings-pitfalls`, and the `port = 9000` warning in `defaults-errors`) |

Recent fixes verified across JIT and AOT (`b2obj` / `classyc-aot.sh`): file-scope
and function-local `static` default constructors (after global `dict`
initializers), per-element live tracking for uninitialized local `T arr[N]`,
`String` vs `char *` address-comparison warning, and scoped `#define` macro
expansion inside f-string `{...}` braces. `sketch/issues-check/run.sh` matches
every probe's EXPECT.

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
