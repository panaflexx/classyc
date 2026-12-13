# Status — 2026-12-13

`oop` branch, aarch64 Linux, classyc built unoptimized (the
default `CMAKE_BUILD_TYPE`, on purpose for debugging), so benchmark times
are for comparison between rows, not absolute.

| suite | result |
|---|---|
| `cy-validate/run-validate.sh` | **98 / 98** files pass (val-090..096 added for PascalCase, bool/vec, ToString/T?, defaults/object initializers, Unicode case, String ops/ordering, `Chan<T>` value ownership) |
| `cy-validate/run-diag.sh` | **8 / 8** pass (`string-switch.cy`, `method-without-call.cy` added) |
| `examples/run-examples.sh` | 107 as expected, 7 skipped by design, 5 "problems" — all flag or stale-example issues, see below |
| `cy-bench/run-bench.sh` | all 10 runs complete (`bench-vec.cy` added), every bench prints OK |
| `bugs/run-bugs.sh` | **33 / 35** exit 0 (34 fixed; `032` exits 1 on purpose with an uncaught exception pointing at its throw line). Open: `034` (macros inside f-string braces, [known issues](known-issues.md)). Fixed 2026-12-11..13: `003`, `004`, `012`–`014`, `016`–`033`, `035`–`037`; `007` and `015` became diag tests |
| `newdocs/check.sh` | **38 / 38** snippets match (`static-fields.cy`, defaults, nullable, vectors, object initializers, ToString, lazy generic methods added) |

## The five example "problems"

| example | cause | with the right flags |
|---|---|---|
| `classy-go-chan.cy` | needs `-ffibers` | passes |
| `classy-cchan.cy` | needs `-I ext/ccchan` | passes |
| `classy-map-bench-fibers.cy` | needs `-ffibers`; then `free()` on detached Strings | aborts: "free(): invalid pointer" |
| `classy-cchan-fibers.cy` | needs `-I ext/ccchan`; minicoro's `__asm__` | doesn't compile on aarch64 |
| `http-serve-workers.cy` | a server part, needs an app, `-ffibers`, `-l sqlite3` | not meant to run alone |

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
