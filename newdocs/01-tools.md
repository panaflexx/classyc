# 01 Tools

## classyc

`./bin/classyc [options] files... [-eg|-ei|-el|-eb [program args]]`

Run from the repository root with `-I include` so the bundled headers
(`list.h`, `map.h`, `file.h`, ...) resolve.

| Mode | |
|---|---|
| `-eg` | generate native code for everything, then run `main` (the usual loop) |
| `-el` | generate each function lazily, the first time it is called |
| `-eb` | lazy, basic-block at a time |
| `-ei` | run in the MIR interpreter |
| `-c` / `-S` | write binary (`.bmir`) / textual (`.mir`) MIR instead of running |
| `-E` | print the preprocessed source |
| `-fsyntax-only` | check only |

Arguments after `-eg` (etc.) go to the program.

### Options `-h` lists

| | |
|---|---|
| `-g` | debug info: source lines, types, variables. Also turns off inlining so every call keeps its frame |
| `-O0` .. `-O3` | MIR generator, midopt and inliner level; `-O2` is the default |
| `-Wcopy` | warn at each deep copy of a class value the compiler couldn't turn into a move ([05](05-classes.md)) |
| `-w` | no warnings |
| `-fno-ownership` | turn the ownership analyzer off ([12](12-memory.md)) |
| `-fobject-guards` | run-time use-after-free / double-free checks on `new` objects ([12](12-memory.md)) |
| `-fno-devirt` | keep every virtual call indirect |
| `-ffibers` | enable `go` / `await` ([13](13-concurrency.md)) |
| `-fmidopt-audit`, `-fdump-midopt` | check / show the optimizer's facts (compiler testing) |
| `-D`, `-U`, `-I`, `-L`, `-l` | as in cc; `-l sqlite3` loads a library into the JIT |

### Options that exist but `-h` doesn't list

All of these are parsed by `src/classyc-driver.c`:

| | default |
|---|---|
| `-fexceptions` / `-fno-exceptions` | on: `try` / `catch` / `throw` and the runtime guards that throw |
| `-fsafety-errors` | off: a *definite* null dereference / out-of-bounds index found by midopt becomes an error instead of a warning |
| `-fauto-release` | off: insert `free` for definite leaks the analyzer finds |
| `-fownership-report` | off: print the analyzer's per-binding report |
| `-fcheck-whole-allocs` | off: analyze several `.cy` files as one unit |
| `-fmidopt` / `-fno-midopt`, `-fdevirt`, `-fno-object-guards`, `-fno-fibers` | the positive / negative forms |

There is no `-Wall`, and `-g` takes no level: `-g3` is rejected
("unknown command line option -g3").

## Ahead of time: classyc-aot.sh

```sh
./classyc-aot.sh -I include prog.cy -o prog            # optimized (-O3 by default)
./classyc-aot.sh -I include -g prog.cy -o prog         # with DWARF line info
./classyc-aot.sh -I include -l sqlite3 app.cy -o app
```

The pipeline is `classyc -c` → `.bmir` → `b2obj` → `.o` → `gcc`, plus the
AOT runtime (`src/mir-aot-runtime.c`) and `mir-tls.c`. Every snippet in
these docs that runs produces the same output JIT and AOT.

**The script only recognises some flags.** It passes `-I -D -U -include
-std= -O* -w -pedantic -fno-*` and `-ffibers` to classyc, and exactly `-g`
to the whole pipeline. Anything else that starts with `-` is *forwarded to
the linker* with a one-line warning, so:

- `-g3` gives a binary with no debug info (gcc links it happily).
- `-fobject-guards`, `-fsafety-errors`, `-Wcopy`, ... make the gcc link
  fail ("unrecognized command-line option").

To use those with AOT, run the steps by hand:

```sh
./bin/classyc -I include -fobject-guards -g -c prog.cy -o prog.bmir
./bin/b2obj prog.bmir prog.o          # DWARF comes along when the .bmir has debug info
gcc -O2 -fno-omit-frame-pointer -c -I include -I ext/mir -I src src/mir-aot-runtime.c -o rt.o
gcc -O2 -c -I ext/mir ext/mir/mir-tls.c -o tls.o
gcc -g -o prog -rdynamic prog.o rt.o tls.o -lm -lpthread -ldl
```

(`classyc-aot.sh -v` prints the exact commands it runs.) `b2obj` takes only
an optional `-O0`..`-O3` and the two file names; the `--dwarf4` flag the
old README shows doesn't exist.

## Debugging with gdb

Build with `-g` (exactly), then break on a **source line**:

```
$ ./classyc-aot.sh -I include -g prog.cy -o prog
$ gdb prog
(gdb) b prog.cy:49
(gdb) r
Breakpoint 1, main () at prog.cy:49
49	int main() {
(gdb) list
```

`b main` stops on main's first instruction, which the line table maps to
line 1 of a synthetic file `<exception-prelude>`, so `list` there says "No
such file". Break on a line in your file instead. `info sources` lists the
`.cy` file plus `<exception-prelude>`, `<environment>` and `<built-in>`.

Without debug info gdb says "No symbol table is loaded" — check that the
build really used `-g`.

## Crash and exception reports

An uncaught exception or a crash prints the stack
([`snippets/exceptions-uncaught.cy`](snippets/exceptions-uncaught.cy)):

```
Unhandled IOException: no path at exceptions-uncaught.cy:6
  at Loader.Load(Loader* this, String path)  [exceptions-uncaught.cy:6]
  at run(Loader* l)  [exceptions-uncaught.cy:8]
  at main()  [exceptions-uncaught.cy:11]
```

With `-g` each frame has its parameters and line. Without `-g` (JIT or AOT)
you get the function names only: `at Loader.Load()`.

## The other binaries

| | |
|---|---|
| `bin/b2obj` | `.bmir` → ELF object (`b2obj [-On] in.bmir out.o`; DWARF when the input has debug info) |
| `bin/nmb` | `nm` for `.bmir` / `.mir`: symbols, trap sites, debug types (`nmb -slt x.bmir`) |
| `bin/classyc-lsp` | language server (diagnostics, for editors) |
| `jitrunner` | hot-reload and DAP debugging; **not built by default**: `bash src/jitrunner/build.sh` puts it in `bin/` |

## Test suites

| | |
|---|---|
| `sh cy-validate/run-validate.sh` | self-checking programs, one per feature area (`val-NNN-*.cy`) |
| `sh cy-validate/run-diag.sh` | diagnostics: every `/* WARN */` line must warn and no other line may |
| `bash cy-validate/run-audit.sh` | runs everything under `-fmidopt-audit`; any report is an optimizer bug |
| `bash examples/run-examples.sh` | every example, against its `@expect:` line |
| `sh cy-bench/run-bench.sh [classyc] [core\|oop\|all]` | benchmarks |
| `sh bugs/run-bugs.sh` | open bug repros: each exits 0 once its bug is fixed |
| `sh newdocs/check.sh` | these docs |

Results for this snapshot are in [status.md](status.md).
