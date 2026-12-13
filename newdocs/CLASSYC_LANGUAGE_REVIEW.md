# ClassyC Language Design Review

*Reviewed against `newdocs/` (`01-tools.md`–`14-libraries.md`, `known-issues.md`, `status.md`), `README.md`, and `cy-validate/SHORTCOMINGS.md` on the `oop` branch (2026-12-12). Updated the same day for commit `8def1cc` (object initializers, PascalCase stdlib, automatic `ToString()`, nullable `T?`, default parameters, built-in `bool`/`null`, `vec<T, N>`); behaviour claims about those features were checked against the compiler with the probes in `sketch/review-probe/`. Rechecked on 2026-12-13 at `2238be4` with `sketch/issues-check/`: the notes below match those runs.*

---

## Executive Summary

ClassyC occupies a genuinely compelling niche: **C11 ABI and zero-FFI C interop + instant MIR JIT + native AOT**, layered with C#-flavored OOP, Go-flavored `defer`/interfaces/fibers, and pragmatic move-aware value semantics. Engineering discipline is unusually strong — verified doc snippets (`newdocs/check.sh`), whole-suite `-fmidopt-audit`, and an honest `known-issues.md` make the compiler far more trustworthy than typical custom C front ends.

The main areas to tighten next are not missing headline features, but **smoothing the seams**: consolidating overlapping memory/API eras in the standard library, eliminating silent runtime footguns (especially around `String`, `dict`, and `goto`/unwinding), and unifying naming and style.

The `8def1cc` batch closes several items this review originally raised: naming is now uniformly PascalCase after `.`, `true`/`false`/`null` are built in, and the docs use `.` throughout. It also adds the C#-style conveniences that were the most visible gaps — object initializers, `T?`, default parameters, `ToString()` interpolation — plus a first-class `vec<T, N>` that makes graphics/game code natural. Those features are mostly well designed; the new seams are where they meet C syntax (named arguments vs. assignment, `0` vs. `NULL` for `T?`, two kinds of null `String`). See §1 "New features".

---

## 1. Language Design Review

### What works exceptionally well

- **String memory layout (`{magic, count}` header immediately before `char *`)** ([03-strings.md](03-strings.md)): Passing `String` straight to `printf("%s", s)` and `const char *` C APIs while getting atomic reference counting and lexical arena cleanup solves C's biggest ergonomic problem without garbage collection.
- **Value semantics + last-use move elision + `-Wcopy`** ([05-classes.md](05-classes.md)): Treating classes as values by default, turning last-use copies into moves automatically, making resource-owning classes move-only, and explaining every remaining copy with `-Wcopy` hits a sweet spot between C++'s complexity and Rust's strictness.
- **`Ref<I>` vs `Any<I>` structural interfaces** ([07-interfaces.md](07-interfaces.md)): Separating a 2-word non-owning fat pointer (`Ref<I>`) from an owning box (`Any<I>`) while allowing plain C-layout classes to satisfy interfaces avoids C++ virtual-inheritance overhead and keeps dispatch fast (`~2.14 ns`).
- **Whole-program devirtualization + MIR inlining** ([06-inheritance.md](06-inheritance.md), [status.md](status.md)): Devirtualized virtuals (`0.54 ns`) and auto-properties (`0.43 ns`) matching plain function/field access make OOP abstractions genuinely cheap.
- **C11 preservation via soft keywords** ([02-language.md](02-language.md)): Keeping real C codebases (SQLite, libvorbis/oggenc) compiling cleanly while offering modern ergonomics in `.cy` files is a major differentiator. The new `true`/`false`/`null` follow the same rule: soft constants that C code can shadow, and `<stdbool.h>` still works.
- **Object initializers in the C11 designated style** ([05-classes.md](05-classes.md)): `new T { .X = 1 }`, `T(args) { .X = 1 }` and `T { ... }` reuse the `.Name = val` syntax C programmers already know from struct initializers, run property setters, and reach inherited members. Requiring the leading `.` (with a targeted "requires a leading '.'" error) keeps them unambiguous next to collection brace-init (`new List<T>{ ... }`).
- **`vec<T, N>` as a compiler primitive** ([02-language.md](02-language.md), `include/vec.h`): exact packed C layout (`sizeof(Vec3f) == 12`), element-wise operators with scalar broadcast, swizzles, open-coded `Dot`/`Cross`/`Lerp`, and bounds-checked indexing. Integer division by a zero lane throws `ArithmeticException` instead of trapping. Passing `Vec3f`/`Color`/`Mat4f` straight to raylib/OpenGL without wrapper structs is a strong selling point.
- **Automatic `ToString()`** ([03-strings.md](03-strings.md)): `f"{obj}"`, `f"{obj:-12s}"` and `str + obj` dispatch virtually, format null pointers and null `T?` as `"null"`, and make interpolating a class without `ToString()` a compile error rather than printing an address.

### New features (`8def1cc`): design notes

1. **Named arguments collide with C assignment expressions** ([02-language.md](02-language.md))
   - Named arguments (`new Endpoint(port = 9000)`) work only in **`new` constructor calls**, and there they correctly ignore a local of the same name. They are **not** supported in value constructor calls (`T(port = 9000)`), functions or methods: `mk(port = 9000)` with no local `port` is "undeclared identifier port".
   - Worse, with a local `port` in scope, `mk(port = 9000)` compiles silently as C: it assigns `port = 9000` and passes 9000 *positionally* to the first parameter (`sketch/review-probe/named-vs-assign.cy` prints `r=900002 port=9000`). The same call means different things for a constructor and for a function.
   - *Recommendation:* use a syntax that can't be C, such as C#'s `port: 9000`, for every call kind; or at least warn when an assignment used as a call argument targets a name that matches a parameter of the callee.

2. **Virtual calls use the static type's defaults** ([02-language.md](02-language.md))
   - Documented and the same rule as C++/C#, but still surprising: with `Base::Size(int n = 1)` and `Big::Size(int n = 100)`, `g->Size()` is 200 through `Big *` and 2 through `Base *` (`sketch/review-probe/virt-defaults.cy`).
   - *Recommendation:* warn when an `override` declares a default different from the one it overrides.

3. **`T?` and C's null conventions** ([02-language.md](02-language.md))
   - `int? z = 0` is a non-null zero while `int? n = NULL` is null. C programmers treat `0` and `NULL` as interchangeable, so this is easy to get backwards. Testing a `T?` in `if (opt)` is a compile error, which is the right call.
   - `String` is already nullable, so `String?` adds a second null: `String s = null` is a null `String` (equal to `""`), while `String? t = null` has `HasValue == false` and `String? u = ""` has `HasValue == true`.
   - *Recommendation:* document the `0`/`NULL` distinction prominently and consider a warning for `T? x = 0` when `T` is integral; decide whether `String?` should exist or whether `String` itself should become the nullable form.
   - Initializing a `String?` from a `String` variable works (`String s = "hi"; String? o = s;` keeps `HasValue` and the text). Fixed 2026-12-12 in [`bugs/025-nullable-string-from-var.cy`](../bugs/025-nullable-string-from-var.cy); `nullable-zero.cy` prints `from_var has=1 eq=1`.

4. **Doc/test drift on the new features**
   - The `8def1cc` commit message says both `.Name = val` and `Name = val` are accepted in object initializers; the compiler accepts only the dotted form, which is what [05-classes.md](05-classes.md) documents.
   - The same message says the old lowercase method names remain as aliases; they were removed (`s.trim()` is "unknown String method 'trim'").
   - The `val-090` and `val-093` header comments repeated both claims; they were corrected in the commit that added this section.

### Structural tensions to address

1. **Overlapping memory models increase cognitive load** ([12-memory.md](12-memory.md))
   - Today a user has to internalize eight distinct lifetime rules: refcounted+arena `String`, value-copied/moved stack classes, move-only value collections, `.Owns()` on pointer collections, manual `new`/`delete`, `defer delete`, `owned`/`move`/`readonly`/`unowned`, `Any<I>*` object arena, and raw `malloc`/`free`.
   - Two generations of the language coexist in the standard library: newer collection pipelines return by-value `List<T>` (`Where`, `Take`, `Select`), while older APIs return heap pointers (`"a,b,c".Split(",")` → `List<String> *`, `db.Query()` → `List<dict> *`) or `malloc`'d `char *` (`File.ReadText()`). The PascalCase rename kept these return types unchanged.
   - **Recommendation:** Standardize the stdlib on **by-value collections and `String` returns** wherever possible so users rarely need `defer delete` or `free()` in everyday code.

2. **No read-only / `const` method annotations undermines value semantics** ([05-classes.md](05-classes.md), `cy-validate/SHORTCOMINGS.md` #10)
   - Passing a class by value borrows it *unless* the callee invokes any method on it — even a pure observer like `IsLong()` or `ToString()` — which forces a defensive copy on entry.
   - **Recommendation:** Either infer non-mutating methods during checking/midopt (similar to ownership borrow summaries) or support `const`/`readonly` method qualifiers so read-only calls on borrowed values stay zero-copy.

3. **No visibility modifiers (`private`/`protected`)** ([05-classes.md](05-classes.md))
   - Expression-bodied properties (`T Prop => field;`) expose read-only getters, but external callers can still mutate the backing field directly. This is fine if "consenting adults" is an explicit design choice, though `private` fields (or `private set` on auto-properties) would help larger applications preserve class invariants.

4. **`setjmp`/`longjmp` exceptions vs C control flow & RAII** ([08-exceptions.md](08-exceptions.md))
   - `setjmp`/`longjmp` is fast (`~20 ns` try, `~120 ns` throw) and portable across MIR, but a `goto` still disables all unwind cleanup in the enclosing function. The compiler now warns once when that happens. A stack value the compiler may move out is destroyed on throw when it was not moved. A throwing constructor still leaks anything allocated prior to the throw.
   - **Recommendation:** A full `setjmp` rewrite of `goto` functions is still open. The warning is the current guard.

---

## 2. Style & Consistency Review

ClassyC's intended voice — clean value-first C with C# OOP and Go `defer`/interfaces — reads very well in [newdocs/README.md](README.md). The main stylistic friction is inconsistency between older and newer parts of the ecosystem:

- **Naming standard adopted (Option 1 — PascalCase after `.`):**
  - *Adopted 2026-12-12 and documented in [02-language.md](02-language.md).* Every method/property on classes and built-in types (`String`, `dict`, `List`/`Map`/`Set`, `File`, `Sqlite`, `Chan`, `Http`, `Buffer`, `Exception`, `TypeInfo`, `Func`, `Event`) uses `PascalCase` (`s.Trim()`, `s.StartsWith()`, `xs.Owns()`, `xs.Join()`, `d.Length()`, `d.Type()`, `File.ReadText()`, `db.Query()`, `ch.Send()`, `Http.Get()`), while free C functions and language operators (`printf`, `json()`, `nameof()`, `typeof()`, `typeinfo()`) stay lowercase. Legacy lowercase aliases were removed and all examples, tests, `jitrunner`, and `newdocs/` were migrated.
- **`.` vs `->`:** *Resolved.* [13-concurrency.md](13-concurrency.md) and [14-libraries.md](14-libraries.md) now use `.` like the rest of the docs.
- **Minor syntactic asymmetries:**
  - `class C { ... };` requires a trailing semicolon (C struct rule), while `interface I { ... }` in [07-interfaces.md](07-interfaces.md) omits it. Allowing an optional `;` on both avoids friction.
  - *Resolved:* `true`, `false` and `null` are now built in as soft constants ([02-language.md](02-language.md)); `<stdbool.h>` is no longer needed.
  - `List` exposes overlapping LINQ and functional names (`Where`/`Filter`, `Map` vs `Select<U>`), and `Map` silently truncates type-changing lambdas like `(int x) => x * 0.5` back to `int` ([04-collections.md](04-collections.md)). Warning on narrowing lambda returns (or letting `Map` infer `U`) would prevent surprise truncation.
- **Documentation alignment:**
  - Root `README.md` and `README-OOP.md` had four stale sentences corrected on 2026-12-13: `"rows: " + 128` as concatenation, `b2obj --dwarf4`, copying `e.Message` to keep it, and "explicit type arguments don't parse". The `attach` statement sentence was checked and left as written: it still emits no runtime call. `String.Attach` is the method that adopts a buffer. Older example comments and `SHORTCOMINGS.md` gotcha 8 are still listed in [known-issues.md](known-issues.md).
  - [05-classes.md](05-classes.md) and [08-exceptions.md](08-exceptions.md) agree about a `throw`: stack values are destroyed, including a value the compiler may move out when that move did not happen. Every cleanup in a function that contains a `goto` is still skipped, and the compiler warns once. `throw-goto.cy` and `throw-moveout.cy` match that.

---

## 3. Footguns Audit

### A. Silent / Subtle Runtime Footguns (highest priority)

These compile cleanly (or with no warning) and produce surprising behavior or memory errors at runtime:

1. **Null `String` vs `""` equivalence breaks at the C boundary** ([03-strings.md](03-strings.md))
   - When `String s = 0;` (or `= null`), `s == 0`, `s == ""`, `s.Equals("")`, and `switch (s) { case "": }` are all true — yet `s` is still `NULL` if passed to `printf("%s", s)`, `strlen(s)`, or `strcmp`.
   - *Fix idea:* Either initialize default `String` to `""` (static empty literal) so null Strings are rare, or separate `null` from `""` in equality/switch. The new `String?` makes this more pressing: it introduces a second, distinct notion of a null String (see §1 "New features", item 3).

2. **`String` compared with a `char *` is still an address compare** ([03-strings.md](03-strings.md))
   - `==`, `!=`, and `< <= > >=` on two Strings compare text. `string-cmp.cy`: two heap copies of `"a"` compare equal while their pointers differ, and `a < b` is true when `a`'s pointer is greater than `b`'s. `"Z" < "a"` and `"z" < "é"` hold. A String compared with a `char *` variable or a `char[]` still compares addresses (`hi == buf` is 0 for the same bytes). `"hi" == "hi"` is pointer identity and was 0 for the two literals in that file.
   - *Fix idea:* compare `String` with `char *` by text, or reject it with a warning.

3. **`goto` disables throw-time cleanup for the whole function** ([08-exceptions.md](08-exceptions.md))
   - Adding a C-style `goto` to a function that uses `defer` or stack `List<T>` still skips that cleanup on a throw. The compiler warns once: "goto in this function disables destructor and defer cleanup when a throw unwinds it" (`throw-goto.cy`).

4. **`defer delete x;` normal-exit vs throw-path divergence** ([08-exceptions.md](08-exceptions.md), `SHORTCOMINGS.md` #9)
   - On normal exit, `defer delete x;` deletes the *current* value of `x`; on a `throw`, the shadow stack deletes the value captured when `defer` executed. Similarly, `owned` + `move` + `throw` can double-free.
   - *Fix idea:* Warn on reassigning a `defer delete` variable or combining `owned` + `move` in a throwing scope, or unify capture semantics.

5. **`dict` pointer casts** ([11-reflection-json.md](11-reflection-json.md))
   - `(int)` and `(double)` on a numeric leaf convert (`bugs/038`). `(char *)` on a numeric leaf throws `TypeException: dict value is not a string` (`dict-ptr-cast.cy`). A string leaf and a null leaf stay as they were.

6. **Overwrite of class values, and silent copy mutation in `for-in`** ([04-collections.md](04-collections.md), [05-classes.md](05-classes.md))
   - `*p = v;` and `arr[i] = v;` destroy the old class value once, then store the new one (`overwrite-ptr.cy`, `overwrite-arr.cy`: `deaths=1 last_v=1 slot=2`).
   - `for (Person p in people) p.Age++;` still silently modifies a temporary copy.
   - *Fix idea:* Warn (or error, like C# CS1654) when assigning to a value-type `for-in` loop variable.

7. **Virtual calls inside base constructors see zeroed derived fields** ([06-inheritance.md](06-inheritance.md))
   - Following C#'s dispatch rule means overriding methods run before the derived constructor sets its fields.
   - *Fix idea:* Emit a warning on virtual method calls inside constructors (analogous to Roslyn CA2214).

8. **`File.ReadText()` returning `malloc`'d `char *` invites `free(String)` crashes or leaks** ([14-libraries.md](14-libraries.md), `SHORTCOMINGS.md` #11)
   - Writing `String s = File.ReadText(path);` copies and leaks the `malloc` buffer; calling `free()` on a `String` aborts (`invalid pointer`, as seen in `examples/classy-map-bench-fibers.cy`).
   - *Fix idea:* Return `String` from `file.h` helpers (using `String.Attach` internally).

9. **Dangling pointers in `Func` closures and `Event` listeners** ([09-funcs-events.md](09-funcs-events.md))
   - Capturing `this` or subscribing a bound method (`model.Changed += view.Render`) holds a raw pointer without tracking lifetime. Deleting `view` without unsubscribing causes a UAF on the next `Fire`. Worth calling out prominently in docs for event-driven/GUI code.

10. **By-value polymorphic fields with only parameterized constructors** ([known-issues.md](known-issues.md))
    - Fixed: `OnlyArg O;` is a compile error ("field 'O' requires a constructor call") when the enclosing constructor does not assign it. Assigning the field, or a constructor that can be called with no arguments, still constructs it.

### B. High-Leverage Quick Wins

- ~~Make `true` and `false` built-in without `<stdbool.h>`.~~ Done in `8def1cc`.
- ~~Fix the `String? o = s;` MIR failure.~~ Done in `bugs/025` (2026-12-12). `nullable-zero.cy` passes.
- ~~Warn when a call argument is an assignment to a name that matches one of the callee's parameters.~~ The warning is in. Named arguments are still only recognized in `new T(...)`. `named-assign.cy` still prints `r=900002 port=9000`, and now warns on `mk(port = 9000)` and `Endpoint(port = 9000)`.
- ~~Fix `classyc-aot.sh` flag parsing so `-fobject-guards`, `-fsafety-errors`, `-Wcopy`, and `-g*` reach `classyc`.~~ Those flags are forwarded. `-g3` gives classyc `-g` and passes `-g3` to the linker ([01-tools.md](01-tools.md)).
- ~~`String.Find` returned a `size_t`, so `if (s.Find(x))` was backwards.~~ `Find` is gone. `IndexOf` returns the code-point index or `-1`, and `Contains` is the test ([03-strings.md](03-strings.md)).
- Return `List<String>` by value from `String.Split()` and `List<dict>` by value from `db.Query()`. `include/cstring.h` still returns a heap `List<String> *`; `File.ReadText` still returns `malloc`'d `char *`.
- `classyc -h` lists `-fexceptions`, `-fauto-release`, `-fownership-report`, `-fcheck-whole-allocs`, and `-fsafety-errors`. The footer still prints `commit=GITCOMMIT`. There is no `version` subcommand ([known-issues.md](known-issues.md)).
- Include actual index/length/key values in runtime guard messages (`OutOfBoundsException`, `KeyException`) ([08-exceptions.md](08-exceptions.md)). The bug suite still prints "out-of-bounds index" and "missing key in Map".

---

## 4. Apps to Build With ClassyC

ClassyC shines wherever you want **native C library access + fast script-like JIT iteration + single-binary AOT deployment + built-in Strings/JSON/SQLite/OOP/Events/Reflection**. Strong candidates (which also serve as real-world dogfooding tests):

### 1. Reflection-Driven Local Web / REST App
- **Leverages:** `httpserve.h`, `sqlite.h`, `dict`, `(T) json(...)`, `[[reflect]]` + `Method.Invoke`.
- **Idea:** A lightweight, single-binary local web service where a `[[reflect]]` controller class automatically wires JSON routes, argument conversion, and OpenAPI schema generation — e.g., a **personal bookmark/RSS archiver**, **local issue/kanban board**, or **finance ledger** with SQLite + HTMX.

### 2. Zero-Dependency Native TUI Developer Tools
- **Leverages:** `term.h` (or `ncurses` directly via C headers), `file.h`, `sqlite.h`, `dict`, `List`/`Map` pipelines, instant startup.
- **Ideas:**
  - **SQLite & JSONL Explorer TUI** (mini `visidata`/`lnav`): interactive table browsing, live lambda filtering, schema inspection, query history.
  - **Codebase / Notes Fuzzy Searcher** (evolving `examples/classy-docsearch.cy` with SQLite FTS5 + incremental indexing).
  - **Scriptable HTTP / API Client CLI** (`httpie` + Bruno style): `httpclient.h` + `dict` + SQLite history + `.cy` test assertions JIT-run directly.

### 3. Hot-Reloadable 2D Game, Simulation, or Audio Synth
- **Leverages:** Zero-boilerplate C library linking (`#include <raylib.h>` + `-lraylib`, SDL2, OpenGL, PipeWire/ALSA), built-in `vec<T, N>` with `include/vec.h` (`Vec2f`/`Vec3f`, `Color`, `Mat4f` in C-compatible layout), object initializers for entity setup, OOP entity hierarchies, `Event<>` signals, and `jitrunner --watch` hot-reload.
- **Ideas:**
  - **2D Physics Sandbox / Arcade Game** with live-reloaded gameplay logic.
  - **Live-Coding Audio Synthesizer / Sequencer** using native audio C headers, value-type DSP blocks, and fibers/threads.

### 4. Concurrent CLI & Network Daemons (`-ffibers`)
- **Leverages:** `-ffibers`, `Chan<T>`, `tcp.h`, `httpclient.h`, `sqlite.h`.
- **Ideas:**
  - **Local Dev Reverse Proxy / Webhook Inspector:** captures HTTP requests into SQLite, lets you inspect/replay them live in a TUI.
  - **Parallel Feed Poller / Link Checker / Site Crawler:** fiber worker pool over `Chan<String>`, structured JSON/SQLite reports.

### 5. ClassyC-Native Build & Task Runner
- **Leverages:** Instant MIR JIT (`classyc -eg`), POSIX C APIs, `String`, `File`, `dict`.
- **Idea:** A `just`/Mage-style task runner where `tasks.cy` is compiled and run in milliseconds with full type safety and zero shell-escaping bugs.

---

## 5. Suggested Next-Step Priorities

1. **Quick safety & ergonomics wins:** `String` vs `char *` is still an address compare. *(Done in the working tree after `2238be4`: assignment-argument warning, `classyc-aot.sh` flag forwarding, `(char *)` on a numeric dict leaf throws `TypeException`, `String.IndexOf` returns an `int` or `-1` (`String.Find` is gone), `goto` + unwind warning, `"literal" + int` warning when the result stays `char *`. Earlier: built-in `true`/`false`/`null` in `8def1cc`; `String?` from a variable in `bugs/025`; text ordering of two Strings; numeric `dict` casts in `bugs/038`.)*
2. **Stdlib modernization pass:** *(PascalCase naming and `.` standardization in compiler, headers, and `newdocs/` completed 2026-12-12, commit `8def1cc`.)* Next: return `String` from `file.h`, return by-value `List` from `String.Split()` and `Sqlite.Query()`. The root README sentences checked on 2026-12-13 were updated; example comments and `SHORTCOMINGS.md` gotcha 8 are still behind.
3. **Nullable story:** settle `String` vs `String?` and the `0` vs `NULL` initialization rule for `T?` before more code depends on them.
4. **Value-semantics polish:** infer read-only methods (or add `const` methods) to eliminate unnecessary by-value parameter copies. *(Done in the working tree: `*p = v` / `arr[i] = v` destroy the old value; a by-value polymorphic field with no callable default constructor is a compile error.)*
5. **Dogfood with one real app:** pick one project from Section 4 (e.g., a SQLite/JSONL TUI explorer or a Raylib hot-reload prototype) to pressure-test ergonomics end to end.
