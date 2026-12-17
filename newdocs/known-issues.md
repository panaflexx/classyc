# Known issues

Rechecked on 2026-12-13 (`oop` branch, commit `2238be4`) with the programs
in [`sketch/issues-check/`](../sketch/issues-check/). The fixes described
below are in the working tree after that recheck. Bugs with a
self-checking program are in [`bugs/`](../bugs/); each exits 0 once fixed
(`sh bugs/run-bugs.sh`: all 47 exit 0).

## Compiler and runtime bugs

Open in [`bugs/`](../bugs/): none.

Known gaps:

- A local `T arr[N];` does not run `T()` on each element (elements with user
  destructors are tracked per slot so `~T()` runs only after a store, and not
  after `move arr[i]`). `thread_local` class objects are not constructed.
  File-scope constructors run only in the translation unit that defines `main`:
  a global with a constructor in another file stays zeroed (a `List`, `Map`
  or `Set` works zeroed, so collections are fine).

Completed. Global and `static` class values are destroyed at process exit,
last first, in every file, not only the one with `main`: each function that
uses one registers its file's destructor with `atexit` on first use
(`bugs/056`).

Completed. A global, a file-scope `static`, and a function-local `static`
of class type run the same default constructor a local `Tick t;` runs,
when that constructor exists (no parameters, or every parameter has a
default). File-scope objects run at the start of `main` (after global `dict`
initializers), in definition order, including one declared after `main`. A
function-local `static` runs the first time control reaches it, and not again
(`global-ctor.cy`). A polymorphic object with no such constructor still
gets only its type header, so a virtual call returns the zeroed fields
instead of crashing (`bugs/023`).

A by-value field of a polymorphic class that has only parameterized
constructors is a compile error (`poly-field-onlyarg.cy`: "field 'O'
requires a constructor call"). Assigning the field in the constructor
still constructs it (`poly-field-assigned.cy` prints `v=4`). A
constructor whose parameters all have defaults counts as callable with
no arguments (`poly-field-default.cy` prints `b=1 l=2`).

`*p = v` and `arr[i] = v` destroy the old class value once
(`overwrite-ptr.cy` and `overwrite-arr.cy` print `deaths=1 last_v=1
slot=2`). A throw destroys a stack value the compiler may move out when
that value was not moved (`throw-moveout.cy`: `maybe` prints `dtor 2`
then `dtor 1`; after `x = move v`, the assignment destroys the old `x`
and the throw destroys `x` and not `v`). `(char *)` on a numeric `dict`
leaf throws `TypeException: dict value is not a string`
(`dict-ptr-cast.cy`). `(double)` and `(int)` casts still convert, and a
string leaf still yields the string.

`json(text)` no longer crashes on bad input. Invalid JSON, JSON nested
deeper than 512 arrays/objects (`DICT_MAX_DEPTH`), and an object with
more than 4096 keys (`DICT_MAX_KEYS`, per object) give a null dict; check
with `d.Type() == DICT_NULL` (`sketch/memdesign/own/badjson2.cy`,
`depth-edge.cy`, `sketch/hash/json-keys.cy`). Dict objects look keys up
by linear scan, so the key limit is what keeps one hostile object from
costing seconds of parsing. Freeing a dict no
longer recurses. Before, any parse error wrote through an uninitialized
pointer (gen passed one of the parser's three arguments), and a
1,000,000-deep `[[[...]]]` overflowed the stack.

`String.Find` is gone. `IndexOf` returns the code-point index, or `-1`,
and `LastIndexOf` is the same search from the end. `Contains` is
`IndexOf >= 0` (`string-indexof.cy`). `List.Find` still returns the
element.

Completed. `String?` is `String`: a null pointer has no value
(`HasValue`, `??`), and a real `""` does. A null `String` compares equal
to `""`, and `printf` / `strlen` still see `NULL`, so C11 and that
presence flag both stay. `int? x = 0` has a value; `int? x = NULL` is
null ([02](02-language.md)).

## Gaps that warn, and still behave the same way

- `"literal" + int` is pointer arithmetic. It is an error where the result
  becomes a String, and a warning where it stays a `char *`
  (`lit-plus-charptr.cy` still prints `in=ello`), even past the end of
  the literal ([03](03-strings.md)). `(String)"rows: " + n` stays
  concatenation.
- `f(port = 9000)` and `T(port = 9000)` are C assignments, not named
  arguments. The compiler warns. Named arguments work only in `new T(...)`.
  With a local `port` in scope, the call assigns it and passes 9000 to the
  *first* parameter (`named-assign.cy`: `r=900002`, and
  `Endpoint(port = 9000)` sets the host to 9000 and the port field to the
  default). `new Endpoint(port = 9000)` sets the port and leaves the local
  alone ([02](02-language.md)).
- A throw runs no cleanup in a function that contains a `goto`. The
  compiler warns once in a function that has a destructor or `defer` to skip (`throw-goto.cy`: the `goto` path
  still prints `deaths=0 defs=0`).
- A `String` compared with a `char *` variable compares addresses. The
  compiler warns (`string-cmp.cy`: `hi == buf` is 0 for the same bytes).
  `(String) p` compares text. `(char *) s` compares addresses. Two
  `String`s compare text. `char *` compared with `char *` does not warn.

## Gaps with no warning

- `dict t = cfg.tags;` in a loop costs about 12 ns more than before
  (reference count plus scope tracking).
- Lending to an `owned` parameter is an error only for a named local: an
  expression such as `slot[0]` or `p->next` passed without `move` isn't
  reported. Ownership that depends on correlated conditions
  (`if (c) take(move p); ... if (!c) delete p;`) gives a "double-free risk"
  warning on the `delete` (the analyzer doesn't relate the two conditions).
- A pointer copied somewhere the analyzer doesn't follow (an array slot, a
  struct copied whole, an integer, `memcpy`, or a collection or a view of
  one) isn't tracked: a double `delete` through it is caught only at run
  time (`-fobject-guards` throws; otherwise the C library aborts), and a
  read after free isn't caught. Objects a collection method (`Clear`,
  `RemoveAt`) or a destructor deletes aren't followed either. Tracked: local
  aliases (casts, `void *`, `?:`, identity functions, out parameters, across
  loop iterations), fields and globals that hold the object (direct stores,
  calls, constructors), closures that captured it, copies of a field a
  method deletes, moves into a callee that deletes or into a list later
  deleted, and deletes on only some paths (a warning). `sketch/evade/`
  holds one program per case (a*: aliases and holders; f*: correct
  programs that must stay quiet).

- Assigning to a for-in variable over class values changes a copy (C#:
  error CS1654).
- A read through an untracked copy after `delete` (see above) isn't
  caught by `-fobject-guards` either: it reads freed memory.

- Under `-fno-ownership`, an `owned` pointer from a C allocator
  (`owned char *p = malloc (..)`) that is passed to a C function isn't freed
  at scope exit (the reduced pass doesn't read the callee to see it only
  borrows; the full analysis does). `owned` `new` objects are unaffected.

## Diagnostics

- `Base b = derived;` reports the slicing error once: a copyable value
  (`slice-msg.cy`), a move-only value (`slice-move.cy`), and `Base b = move d`
  (`slice-move-kw.cy`). A same-type copy of a move-only value is still an
  error.
- Collection errors name internal specializations: `__generic_List_int`,
  `__generic_Map_String_int`.
- Use-after-move is reported only once the file has no other errors.
- Runtime guard messages don't say which index, length or key:
  "out-of-bounds index", "missing key in Map".

## Missing or limited features

- f-string format specs are basic printf specs only: no `{n:5}` without a
  conversion letter, no `,` grouping, no C#-style `{x:N2}`.
- `#define` macros in scope expand inside f-string `{...}` braces
  (`bugs/034-fstring-macros.cy`), including standard macros like `atomic_load`,
  while literal text outside braces is untouched. Because `#define` still
  tokenizes `f"..."` as a single literal, macro parameter substitution inside a
  macro body (`#define F(x) f"{x}"`) is not supported.
- Named arguments only in `new T(...)`: not in value constructor calls
  (`T(port = 1)`), functions or methods. Those forms are C assignments and
  warn (see above).
- The `attach` statement type-checks and emits no runtime call
  (`attach-stmt.cy` prints the original buffer, which `free` can still
  release). `String.Attach(p)` does adopt a `malloc`'d buffer
  (`attach.cy`).
- A String can't be indexed (`s[i]`); cast to `char *`.
- Binding JSON onto a class with a `Map<K, V> *` field is a compile error.
- Exception filters (`catch ... when`) don't exist.
- `-fobject-guards` checks only the dereferences the analyzer marks as
  maybe-freed.

## Tools

- `classyc-aot.sh` forwards `-Wcopy`, `-fexceptions`, `-fauto-release`,
  `-fownership-report`, `-fcheck-whole-allocs`, `-fobject-guards`,
  `-fsafety-errors`, and the other classyc `-f` flags listed in the
  script to classyc. `-fno-*` already did. `-g3` gives classyc `-g` and
  passes `-g3` to the linker. A flag the script does not recognise is
  still forwarded to the linker with a warning.
- In gdb, `b main` stops in `main`'s prologue (`main+8` here), which has
  no line number, so `list` has no source. `<exception-prelude>` is in
  the line table of a program that uses exceptions, and it is not where
  `b main` stops. Break on a source line (`b file.cy:N`). A line with no
  code slides forward to the next line that has some. See [01](01-tools.md).
- `classyc -h` lists `-fexceptions` / `-fno-exceptions` (on by default),
  `-fauto-release`, `-fownership-report`, `-fcheck-whole-allocs`,
  `-fsafety-errors`, and `-fobject-guards` / `-fno-object-guards`.
  There is no `-Wall`. `-g3` is rejected
  (`unknown command line option -g3`).
- The `-h` footer prints `version commit=GITCOMMIT` (the placeholder
  isn't filled in). There is no `version` subcommand: `classyc version`
  tries to open a file named `version`.
- `jitrunner` isn't built by the default build.

## Examples and tests

- `examples/classy-safety2.cy` says "When -fexceptions is active" and
  shows `classyc examples/classy-safety2.cy -eg` with no flag. The flag
  is already the default, so that command is the right one.

## Old docs that are wrong now

Corrected in the root README and README-OOP on 2026-12-13, after the
probes: `"rows: " + 128` is pointer arithmetic (a compile error when the
result is a String; `"rows: " + 3` prints `s: ` as a `char *`); `b2obj`
has no `--dwarf4` (DWARF 4 is what `-g` already emits); reading
`e.Message` into a String keeps it (`message-lives.cy`); explicit type
arguments on a generic function parse (`Max<int>(3, 5)`, `bugs/046`).
The `attach` statement really does emit no runtime call. `String.Attach`
is a separate method and does adopt its buffer. `"  Schöne Grüße  ".Trim().Upper()`
is `SCHÖNE GRÜßE` (`ß` stays `ß`); that sentence is not in the README.

Still wrong in older writeups:

| claim | reality |
|---|---|
| SHORTCOMINGS gotcha 8: `Map` fields are left empty by JSON binding | compile error (`json-map-field.cy`: `__generic_Map_String_int` has no `Add(T)`) |
| `examples/classy-oop-scene.cy`: a class can't take itself by value | it can (`val-073`, `Point.Dot(Point o)`) |
| examples: `(char *)` casts for printf, `typedef T *TP` for `List<T*>` | neither is needed |
