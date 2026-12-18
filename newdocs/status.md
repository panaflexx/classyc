# Status — 2026-12-18

`new-memmodel` branch. Suite counts were re-verified on x86-64 Linux.
Benchmark timings below remain from 2026-12-13 on aarch64 Linux with classyc
built unoptimized, so they are for comparison between rows, not absolute.

| suite | result |
|---|---|
| `cy-validate/run-validate.sh` | **101 / 101** files pass, 0 failed, 0 crashed, 0 leaked |
| `cy-validate/run-diag.sh` | **18 / 18** pass |
| `examples/run-examples.sh` | **111 / 111** matched expectation, 8 skipped by design (servers/interactive/multi-TU), **0 problems** |
| `cy-bench/run-bench.sh` | all 10 runs complete (`bench-vec.cy` added), every bench prints OK. Not re-run on 2026-12-18 |
| `bugs/run-bugs.sh` | **59 / 59** exit 0, 0 crashed, 0 leaked |
| `newdocs/check.sh` | **38 / 38** snippets match |

The 2026-12-18 code-review fix pass was also verified with the MIR C tests and
a `-g` AOT build/run. It covers the remaining ownership-runtime edges, safe
`values.c` convergence, owned generic parsing/mangling, thread-safe and
aliasing-safe hashing, and MIR binary/debug handling.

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
