# Status — 2026-12-11

`oop` branch at 8c8eff3, aarch64 Linux, classyc built unoptimized (the
default `CMAKE_BUILD_TYPE`, on purpose for debugging), so benchmark times
are for comparison between rows, not absolute.

| suite | result |
|---|---|
| `cy-validate/run-validate.sh` | **89 / 89** files pass |
| `cy-validate/run-diag.sh` | **6 / 6** pass (`use-after-free.cy`, `readonly-view.cy`, `string-literal-plus.cy`, `fstring-spec.cy` added) |
| `examples/run-examples.sh` | 102 as expected, 7 skipped by design, 5 "problems" — all flag or stale-example issues, see below |
| `cy-bench/run-bench.sh` | all 8 runs complete, every bench prints OK |
| `bugs/run-bugs.sh` | **22 / 22** pass. Fixed 2026-12-11: 003, 004, 012–014, 016–024; 007 and 015 became diag tests |
| `newdocs/check.sh` | **28 / 28** snippets match; every runnable one also matches when built AOT |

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
| virtual, 1 type / 4 types / interface `Ref<I>` | 1.67 / 4.19 / 2.14 |
| field / auto-property read | 0.42 / 0.43 |
| `Func` call / C function pointer | ≈ 4.6 / 1.7 |
| make + call a closure / store one in a field | 46 / 100 |
| Event fire, per handler | 6–10 |
| `String t = obj.Name` / `strlen(obj.Name)` | 15 / 1.8 |
| try, nothing thrown / throw + catch | 20 / 120 |

Full output: `sh cy-bench/run-bench.sh`.
