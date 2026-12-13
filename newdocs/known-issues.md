# Known issues

Everything below was reproduced on 2026-12-11 (`oop` branch, commit
8c8eff3); the entries for the features added in `8def1cc` (named arguments,
`String?`, f-string literals) on 2026-12-12. Bugs with a self-checking program are in [`bugs/`](../bugs/); each
exits 0 once fixed (`sh bugs/run-bugs.sh`).

## Compiler and runtime bugs

Open in [`bugs/`](../bugs/): none (`034` is marked `WONTFIX` — see below).

Known gaps:

- A by-value field of a polymorphic class that has only parameterized
  constructors (`OnlyArg O;`) is left zero-filled: a virtual call through
  it crashes unless the constructor assigns it.
- Globals and statics of class type get their type header, but their
  constructor doesn't run.

## Gaps with no warning

- `"literal" + int` is pointer arithmetic. It is an error where the result
  becomes a String, but silent where it is a `char *` (e.g. a `printf`
  argument), even past the end of the literal ([03](03-strings.md)).
- `if (s.Find(x))` reads backwards.
- `f(port = 9000)` is a C assignment, not a named argument: named arguments
  work only in `new T(...)`. With a local `port` in scope, the call assigns it
  and passes 9000 to the *first* parameter, silently ([02](02-language.md)).
- `int? x = 0` has a value; `int? x = NULL` is null ([02](02-language.md)).
- Assigning to a for-in variable over class values changes a copy (C#:
  error CS1654).
- A read through an alias after `delete` isn't caught statically, or by
  `-fobject-guards`.
- A throw runs no cleanup in a function that contains a `goto`, and skips
  the destructor of a stack value the compiler may move out
  ([08](08-exceptions.md)).

## Diagnostics

- `Base b = derived;` first says "use `move d` to hand it over" (which can't
  help), then the real slicing error.
- Collection errors name internal specializations: `__generic_List_int`,
  `__generic_Map_String_int`.
- Use-after-move is reported only once the file has no other errors.
- Runtime guard messages don't say which index, length or key:
  "out-of-bounds index", "missing key in Map".

## Missing or limited features

- f-string format specs are basic printf specs only: no `{n:5}` without a
  conversion letter, no `,` grouping, no C#-style `{x:N2}`.
- A string literal inside f-string braces is a syntax error:
  `f"{tls ? "https" : "http"}"` doesn't parse. Put it in a local first.
- `#define` macros are not expanded inside f-string braces (`WONTFIX`,
  `bugs/034-fstring-macros.cy`): an f-string is a single token during C
  preprocessing. Compute the macro expression into a local first.
- Named arguments only in `new T(...)`: not in value constructor calls
  (`T(port = 1)`), functions or methods.
- A String can't be indexed (`s[i]`); cast to `char *`.
- Binding JSON onto a class with a `Map<K, V> *` field is a compile error.
- Exception filters (`catch ... when`) don't exist.
- `-fobject-guards` checks only the dereferences the analyzer marks as
  maybe-freed.

## Tools

- `classyc-aot.sh` forwards unrecognised flags to the linker: `-g3` builds
  without debug info; `-fobject-guards`, `-fsafety-errors`, `-Wcopy` make
  the gcc link fail. Only `-g`, `-I/-D/-U/-include/-std=/-O*/-w/-pedantic`,
  `-fno-*` and `-ffibers` reach classyc.
- In gdb, `b main` lands on line 1 of `<exception-prelude>`; break on a
  source line instead.
- `classyc -h` doesn't list `-fexceptions`, `-fsafety-errors`,
  `-fauto-release`, `-fownership-report`, `-fcheck-whole-allocs`.
- `classyc version` prints `commit=GITCOMMIT` (the placeholder isn't
  filled in).
- `jitrunner` isn't built by the default build.

## Examples and tests

- `examples/run-examples.sh` runs every file with the same flags, so five
  examples "fail" for lack of flags: `classy-go-chan.cy`,
  `classy-map-bench-fibers.cy` and `http-serve-workers.cy` need `-ffibers`
  (the last also needs `-l sqlite3` and an app); `classy-cchan.cy` and
  `classy-cchan-fibers.cy` need `-I ext/ccchan`. With the right flags
  `classy-go-chan` and `classy-cchan` pass.
- `classy-map-bench-fibers.cy` calls `free()` on detached Strings and
  aborts ("free(): invalid pointer"); since refcounting that must be
  `c2m_str_drop`.
- `classy-cchan-fibers.cy` can't compile on aarch64 (minicoro's top-level
  `__asm__`).
- `classy-safety2.cy` says `-fexceptions` is needed (it is the default).

## Old docs that are wrong now

| claim | reality |
|---|---|
| README: `"rows: " + 128` concatenates | pointer arithmetic; a compile error when assigned to a String |
| README: `"  Schöne Grüße  ".trim().upper()` is `SCHÖNE GRÜSSE` | `SCHöNE GRüßE` |
| README: `b2obj --dwarf4` | no such flag; DWARF is automatic |
| README: "`attach` ... does not emit a runtime call yet" | `String.Attach(p)` works (and consumes `p`) |
| README-OOP: copy `e.Message + ""` to keep it | reading it is enough (refcounted) |
| SHORTCOMINGS gotcha 8: `Map` fields are left empty by JSON binding | compile error |
| `examples/classy-oop-scene.cy`: a class can't take itself by value | it can (`val-073`, `Point.Dot(Point o)`) |
| examples: `(char *)` casts for printf, `typedef T *TP` for `List<T*>` | neither is needed |
