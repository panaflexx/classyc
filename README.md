# ClassyC

ClassyC is a **C11 compiler** with a tight set of extensions that make everyday
systems code less painful: value-first classes, UTF-8 `String`, JSON-shaped
`dict`, generic `List` / `Map` / `Set`, nullable `T?`, SIMD vectors, closures,
exceptions, fibers, and a JIT that runs your program the moment it compiles.

It is a heavily modified [c2m](https://github.com/vnmakarov/mir) front end on
[MIR](https://github.com/vnmakarov/mir). 

Instantly interpret, JIT, or AOT to a native binary.

```bash
./bin/classyc -I include examples/readme-taste.cy -eg
```

```text
4 tracks, 2 of them stretch out
  Led Zeppelin — Kashmir (8:28)
  Pink Floyd — Echoes (23:32)
mood=late  artists=4  vol=07
```

That file is [`examples/readme-taste.cy`](examples/readme-taste.cy). It is a
real program, not a sketch.

---

## What you get

- **C11**
- **Value-first classes**
- **Structural interfaces**
- **UTF-8 `String`, `switch` on strings & f-strings**
- **`dict` & JSON binding**
- **Generic `List<T>` / `Map<K,V>` / `Set<T>`**
- **Lambdas, `Func<R(A...)>` & `Event<void(A...)>`**
- **Nullable `T?` and SIMD `Vec` / `Mat4f`**
- **Exceptions & safety traps on by default**
- **Fibers & channels**
- **JIT, tiny AOT binaries & tooling**
- **Project runner & incremental build tool (`cyborg`)**

---

## Build & Install

`ext/mir` is a git submodule. Clone with `--recurse-submodules`, or:

```bash
git submodule update --init ext/mir
cmake -B build -S .
cmake --build build -j
```

In-tree `cmake . && make` also works (`build/bin/` out-of-tree, `bin/` in-tree)
and builds `classyc`, `cyborg`, `b2obj`, `nmb`, and `classyc-lsp`. Hosts: Linux
x86_64 and aarch64, macOS x86_64 (10.12+) and Apple Silicon.

To install `classyc`, `cyborg`, and the rest onto `PATH` (with auto-discovered
headers and platform configs so `-I include` is no longer needed):

```bash
./install.sh          # /usr/local/{bin,include/classyc,lib,share/classyc}
./install.sh --user   # ~/.classyc/{bin,include/classyc,lib,share/classyc} (no sudo)
./uninstall.sh        # (or --user) removes everything in install_manifest.txt
```

---

## Run

```bash
# JIT-compile and run (the usual loop)
./bin/classyc -I include examples/readme-taste.cy -eg

# Lazy JIT: compile each function on first call
./bin/classyc -I include examples/readme-taste.cy -el

# Native AOT binary (classyc -> .bmir -> b2obj -> cc)
./classyc-aot.sh -I include examples/readme-taste.cy -o /tmp/taste

# AOT with DWARF v4 line info for gdb / lldb
./classyc-aot.sh -I include -g examples/readme-taste.cy -o /tmp/taste
```

| Flag | What it does |
|---|---|
| `-eg` / `-el` / `-eb` | JIT-compile eagerly, per-function lazily, or per-block lazily and run |
| `-ei` | interpret MIR |
| `-c` / `-S` | emit `.bmir` or textual MIR |
| `-g` | emit source locations (DWARF v4 in AOT; frames + params in JIT stack traces) |
| `-On` | MIR + midopt level (`-O2` default; `-O3` for max AOT speed) |
| `-ffibers` | enable `go` / `await` |
| `-fno-exceptions` | disable exceptions and runtime safety traps |
| `-Wcopy` | report every deep class-value copy that could not be turned into a move |
| `-fauto-release` / `-fsafety-errors` / `-fobject-guards` | ownership auto-release, promote proven safety traps to errors, heap-use guards |
| `-l name` / `-L dir` / `-framework name` | link/load C libraries and macOS frameworks in JIT and AOT (`-l/path/libfoo.so.1` loads a file) |
| `-isystem dir` / `-nostdinc` / `@file` | add a system header directory, drop the built-in ones, read options from a file |

---

## Projects with `cyborg`

`cyborg` is the project runner and build tool, written in ClassyC. A project
is a `cyproj.toml` plus sources; `cyborg` builds it incrementally and in
parallel (`classyc -c` → `b2obj` → `cc`), tracks `#include` dependencies,
runs `[steps]` hooks, and builds `[deps]` libraries first.

```bash
# Built automatically by CMake (disable with -DCLASSYC_BUILD_CYBORG=OFF);
# by hand it is:
./classyc-aot.sh -I include -I src/cyborg src/cyborg/cyborg.cy -o bin/cyborg

cyborg init hello && cyborg run          # scaffold cyproj.toml + run in JIT
cyborg run --aot -- arg1 arg2            # native build, then run
cyborg build --release                   # build/release/hello
cyborg info                              # resolved sources, deps, libraries
cyborg clean                             # remove build/ (--all: also .cyborg/)
cyborg run script.cy                     # single file: no manifest needed
```

```toml
name = "app"
kind = "exe"                  # or "lib" (lib_type = "static" | "shared")
sources = ["src/**/*.cy"]

[compiler]
auto_release = true           # -fauto-release

[link]
libs = ["sqlite3"]

[deps]
geom = "../geom"              # a kind = "lib" project, built and linked first

[steps]
pre_build = ["sh gen.sh"]     # optional hooks run before building
```

Where headers and libraries live and how to link comes from
[`platforms/*.toml`](platforms/README.md), one file per OS or distro family,
chosen by detection and overridable per machine or per project:
`cyborg platform` shows what was picked, and `cyborg info` shows where each
library was found. Details:
[`newdocs/cyborg-design.md`](newdocs/cyborg-design.md).

Real projects built with `cyborg`:
- [`examples/dungeon`](examples/dungeon/README.md) — *The Lantern Below*, a
  multi-file text adventure with a parser, drawn map, and TOML world data.
- [`examples/nanogui-cpp-interop`](examples/nanogui-cpp-interop/README.md) —
  live C++17 NanoGUI2 desktop app using [`src/cpp2classyc`](src/cpp2classyc/README.md)
  to generate bindings via `[steps] pre_build`.

### C++ interop with `cpp2classyc`

[`src/cpp2classyc`](src/cpp2classyc/README.md) is a `libclang`-powered
C++→ClassyC binding generator, written in ClassyC and built with `cyborg`.
Point it at a C++ header and it emits a thin `extern "C"` shim (`<out>_shim.cpp`)
plus an idiomatic ClassyC header (`<out>.cyh`) covering RAII destructors,
inheritance/CRTP upcasts, public-field properties, default arguments,
`std::string` ↔ `String`, `std::function` ↔ lambdas, and `std::exception` →
`CppException`.

```bash
bash src/cpp2classyc/run-demo.sh         # build + end-to-end JIT & AOT demo
```

See [`examples/nanogui-cpp-interop`](examples/nanogui-cpp-interop/README.md)
for a full C++17 library bound and run in both JIT and AOT.

---

## A first program

[`examples/readme-taste.cy`](examples/readme-taste.cy) — a record crate, not a
tutorial in disguise:

```c
#include <stdio.h>
#include "list.h"
#include "map.h"

class Track {
    String title;
    String artist;
    int    seconds;

    Track (String title, String artist, int seconds) {
        this.title = title;
        this.artist = artist;
        this.seconds = seconds;
    }

    int IsLong () { return seconds >= 360; }
    String Label () { return f"{artist} — {title} ({seconds / 60}:{seconds % 60:02d})"; }
};

int main (void) {
    auto crate = List<Track> ();
    crate.Add (Track ("Kashmir", "Led Zeppelin", 508));
    crate.Add (Track ("Africa", "Toto", 295));
    crate.Add (Track ("Tom Sawyer", "Rush", 276));
    crate.Add (Track ("Echoes", "Pink Floyd", 1412));

    auto epics = crate.Where ((Track t) => t.IsLong ());
    puts (f"{crate.Count ()} tracks, {epics.Count ()} of them stretch out");

    for (auto t in epics)
        puts (f"  {t.Label ()}");

    auto counts = Map<String, int> ();
    for (auto t in crate)
        counts[t.artist] = counts.GetOr (t.artist, 0) + 1;

    dict night = { "mood": "late", "volume": 7 };
    puts (f"mood={(char *) night.mood}  artists={counts.Count ()}  vol={(int) night.volume:02d}");
    return 0;
}
```

- `auto crate = List<Track>()` is a **stack value**; `~List` frees its buffer
  and each `Track`'s `String` fields at scope exit, and `Where` returns a value
  `List`.
- Classes with a user destructor are move-only by default; mark one
  `[[copyable_no_release]]` only if its destructor does not release a unique
  resource (e.g. logging or counting).
- `f"...{seconds % 60:02d}"` formats directly into a `String`, which passes
  straight to C functions like `puts` / `printf` with no cast and cleans itself
  up automatically.

---

## Feature tour

### UTF-8 `String`, `switch` & f-strings

`Length()` counts **code points**, not bytes (`"héllo".Length() == 5`). Two
`String`s compare and order by UTF-8 text (`"Z" < "a"`, `"z" < "é"`), and
`switch` works directly on `String` values (matching text, with `case ""` also
matching null). Comparing a `String` with a `char *` variable compares
addresses and warns; cast to `(String)` for text or `(char *)` for addresses.

```c
String s = "  hello world  ".Trim().Upper();      // "HELLO WORLD"
int i    = "hello world".IndexOf("world");        // 6, or -1 (also LastIndexOf, Contains)
String p = "report.pdf".Replace(".pdf", ".txt");  // or Replace(pos, len, repl)
String m = f"index={i:04d}, pi={3.14159:.2f}";    // printf specs + #define macros in {...}

String cmd = "run";
switch (cmd) {
case "build":
case "run":
    printf("executing: %s\n", cmd);
    break;
case "":
    printf("empty or null\n");
    break;
default:
    printf("unknown: %s\n", cmd);
}
```

A bare `"literal" + int` stays C pointer arithmetic (warns as `char *`, errors
when assigned to a `String`); write `f"rows: {n}"` or `(String)"rows: " + n`.
Full details: [`newdocs/03-strings.md`](newdocs/03-strings.md).

### Classes, properties, inheritance & interfaces

```c
class Shape {
    String Label { get; set; } = "shape";
    abstract double Area();
    virtual String Kind() { return "shape"; }
};

class Rect : Shape {
    double W, H;
    Rect(double w = 1.0, double h = 1.0) { W = w; H = h; }
    override double Area() { return W * H; }
    sealed override String Kind() { return "rect"; }
};

Rect r = Rect(3.0, 4.0) { .Label = "panel" };     // ctor + designated initializer
Shape *s = new Rect(h = 5.0);                     // named arg on new T(...)
if (s is Rect) { Rect *rp = s as Rect; }
```

- Virtual calls with no overriding subclass in the TU devirtualize to direct
  inlinable calls (`-fno-devirt` disables).
- File-scope and function-local `static` class objects run their default
  constructor once (file-scope at the start of `main`, function-local on first
  entry).
- Structural interfaces (`interface Drawable { void Draw(); }`, `class Circle
  impl Drawable`) dispatch through `Ref<I>` (non-owning) and `Any<I>` (owning).
- `[[reflect]]` adds runtime method metadata and typed `Invoke` on top of
  `typeinfo<T>()`.

Details: [`05-classes.md`](newdocs/05-classes.md),
[`06-inheritance.md`](newdocs/06-inheritance.md),
[`07-interfaces.md`](newdocs/07-interfaces.md),
[`11-reflection-json.md`](newdocs/11-reflection-json.md).

### Collections, lambdas, `Func` & `Event`

```c
auto nums = List<int>();
for (int i = 1; i <= 6; i++) nums.Add(i);

int thr = 3;
auto big = nums.Where((int x) => x > thr).Map((int x) => x * 10);

typedef Func<int(int)> IntOp;
IntOp adder(int k) { return x => x + k; }         // closure returned by value

class Model {
    int V;
    Event<void(int)> Changed;
    void Set(int v) { V = v; Changed(v); }
};
m.Changed += view.Render;                         // bound method (virtuals dispatch)
m.Changed += v => printf("v=%d\n", v);            // closure handler
```

Non-capturing lambdas decay to thin C function pointers. Capturing lambdas
open-code in collection HOFs (`Where`, `Map`, `Sort`, `ForEach`, `Any`, `All`,
`Find`, `Select`, `GroupBy`) or become managed closures in `Func<R(A...)>`.
Details: [`04-collections.md`](newdocs/04-collections.md),
[`09-funcs-events.md`](newdocs/09-funcs-events.md).

### Nullable `T?`, SIMD vectors & JSON `dict`

```c
#include "vec.h"

class Hit {
    Vec3f Point;
    float Distance;
    Hit(Vec3f pt, float d) { Point = pt; Distance = d; }
    String ToString() { return f"Hit({Point}, d={Distance:.1f})"; }
};

Hit? raycast_y0(Vec3f origin, Vec3f dir) {
    if (dir.y >= -1e-5f) return null;
    float t = -origin.y / dir.y;
    if (t < 0.0f) return null;
    return Hit(origin + dir * t, t);
}

Vec2f xz = (Vec3f(1, 2, 3) + Vec3f(0, 1, 0) * 2.0f).xz;  // swizzles + broadcast
int?  port = null;
int   use  = port ?? 8080;                                // lazy coalescing
String? tag = null;                                       // String? uses NULL directly
```

```c
class Address { String city; int zip; };
class User    { String name; int age; Address addr; };

dict d  = json("{\"name\":\"Ada\",\"age\":36,\"addr\":{\"city\":\"London\",\"zip\":1}}");
User u  = (User) d;     // strict bind: missing key throws KeyException
User u2 = (User)? d;    // lenient bind: missing fields stay 0 / null
```

Details: [`02-language.md`](newdocs/02-language.md),
[`11-reflection-json.md`](newdocs/11-reflection-json.md),
[`examples/classy-vec.cy`](examples/classy-vec.cy),
[`examples/classy-nullable.cy`](examples/classy-nullable.cy).

### Exceptions, safety traps & memory

```c
try {
    int *p = 0;
    int v = *p;
} catch (NullException e) {
    printf("caught: %s\n", e.Message);
} finally {
    cleanup();
}
```

Built-in exception hierarchy under `Exception`: `NullException`,
`OutOfBoundsException`, `ArithmeticException`, `RuntimeException`,
`IOException`, `ValueException`, `TypeException`, `KeyException`,
`InvalidOperationException`, `ArgumentException`. Uncaught exceptions print a
stack trace (`file:line` in JIT `-g`) and exit `1`.

Memory has four composable layers (all opt-in except `String` management):

1. **Strings**: immutable, atomically ref-counted, arena-reclaimed per function
   and per loop iteration; returned strings and field/collection stores survive
   automatically.
2. **Class values & collections**: deep-copy on copy, elided to moves on last
   use (`values.c`), destroyed LIFO at scope exit. Move-only classes (those with
   destructors, collections, or `Event`s) require `move`.
3. **Heap pointers**: one owner per object, written in the code: `delete` /
   `defer delete`, `owned` bindings and parameters (a plain parameter
   borrows; handing over is `move x`), and owning collections
   (`List<owned T*>`), all checked by the CFG ownership pass. `throw p`
   hands `p` to the handler that catches it.
   `CY_MEM_STATS=check` fails a run that leaves anything alive at exit.
4. **Escape hatches**: `detach` and `unowned` when handing memory to C.

Details: [`08-exceptions.md`](newdocs/08-exceptions.md),
[`12-memory.md`](newdocs/12-memory.md).

### Fibers, channels & bundled headers

Opt in with `-ffibers` (`go` and `await` stay ordinary identifiers without it):

```c
#include "chan.h"

void worker(Chan<int> *ch) {
    for (int i = 0; i < 100; i++) ch.Send(i);
    ch.Close();
}

int main(void) {
    auto ch = new Chan<int>(16);
    go worker(ch);
    int sum = 0, v = 0;
    while (ch.Recv(&v)) sum += v;
    add_scheduler(1);           // n > 1 starts n pthread workers
    delete ch;
    return sum == 4950 ? 0 : 1;
}
```

Bundled in `include/`: `list.h`, `map.h`, `set.h`, `chan.h`, `vec.h`, `file.h`
(`File`, `Path` and `Dir`: text I/O returning `String`, path joins and
`**` globs, directory walks), `toml.h` (a header-only TOML parser with
`file:line:col` errors), `term.h`, `tcp.h`, `httpclient.h` (HTTPS via
on-demand OpenSSL), `httpserve.h`, and `sqlite.h` (`-l sqlite3`). Details:
[`13-concurrency.md`](newdocs/13-concurrency.md),
[`14-libraries.md`](newdocs/14-libraries.md).

---

## Feature details

- **C11**, minus complex numbers. Trailing flexible arrays (`T a[1]` / `T a[]`),
  atomics, and `_Thread_local` work; VLAs are limited.
- **Value-first classes** — constructors, destructors, single inheritance
  (`virtual` / `override` / `abstract` / `sealed`), `is` / `as`, C#-style
  properties, default parameters, `.Field = val` object initializers, and
  compile-time `[[reflect]]` + `Invoke`.
- **Structural interfaces** — `interface` / `impl` with `Ref<I>` (borrowed view)
  and `Any<I>` (owning box), no inheritance required.
- **UTF-8 `String`, `switch` on strings & f-strings** — code-point indexing,
  `==` / `<` text order, `switch (s) { case "go": ... }`, methods on literals
  (`"MiXeD".Lower()`), printf format specs (`{x:.2f}`), and scoped `#define`
  macros inside `{...}`.
- **`dict` & JSON binding** — JSON literals, `json()`, and `(User) d` /
  `(User)? d` to bind a `dict` straight onto a class or struct.
- **Generic `List<T>` / `Map<K,V>` / `Set<T>`** — stack values with RAII
  cleanup, value-returning pipelines, `for-in`, and generic constraints.
- **Lambdas, `Func<R(A...)>` & `Event<void(A...)>`** — non-capturing lambdas
  stay thin C function pointers; capturing lambdas open-code in HOFs or become
  closures in `Func` / `Event`.
- **Nullable `T?` and SIMD `Vec` / `Mat4f`** — `null`, `?.`, `??`, `String?`,
  plus `Vec2f`/`Vec3f`/`Vec4f`/`Color`/`Mat4f` with swizzles (`.xz`, `.zyx`).
- **Exceptions & safety traps on by default** — null deref, divide-by-zero,
  OOB index, and shift-out-of-range throw catchable `Exception` objects with
  stack traces. Opt out with `-fno-exceptions`.
- **Fibers & channels** (`-ffibers`) — `go f(args)`, `await`, and `Chan<T>`
  with work-stealing pthread schedulers.
- **JIT, tiny AOT binaries & tooling** — `bin/classyc`, `bin/b2obj`
  (ELF / Mach-O), `classyc-aot.sh` (~200 KB stripped native binaries with no VM
  or GC), DWARF v4 debug info, `bin/nmb`, `bin/classyc-lsp`, the `bin/jitrunner`
  hot-reload / DAP runner, and [`src/cpp2classyc`](src/cpp2classyc/README.md)
  for `libclang`-based C++ bindings.
- **Project runner & incremental build tool (`cyborg`)** — `cyproj.toml`
  manifests, parallel incremental AOT builds, `#include` dependency tracking,
  workspace `[deps]`, `[steps]` hooks, and `platforms/*.toml` library discovery.

---

## Performance & binary size

### Tiny native AOT binaries

AOT builds link only `libc` / `libm` plus ClassyC's small C runtime (no VM, no
GC). Measured on aarch64 Linux (`./classyc-aot.sh -O3`):

| Program | Features used | Unstripped | Stripped |
|---|---|---:|---:|
| minimal `hello.cy` | `printf` + exception runtime | 220 KB | **195 KB** |
| [`examples/readme-taste.cy`](examples/readme-taste.cy) | `List<Track>`, `Map`, `String`, f-strings, `dict`, lambdas | 227 KB | **196 KB** |
| [`examples/classy-nullable.cy`](examples/classy-nullable.cy) | `T?`, `Vec3f`, `List<int?>`, `ToString`, f-strings | 233 KB | **199 KB** |
| [`examples/classy-oop-scene.cy`](examples/classy-oop-scene.cy) | inheritance, vtables, `is`/`as`, reflection, `List<Shape*>` | 234 KB | **200 KB** |
| [`examples/classy-oop-events.cy`](examples/classy-oop-events.cy) | `Event<>`, bound methods, closures, undo stack | 305 KB | **263 KB** |

### AOT compile & runtime vs GCC

Real-world AOT comparison on LLVM's 58,362-line single-file Vorbis encoder
(`oggenc.c`, aarch64 Linux, GCC 16.1.1 vs `classyc` + `b2obj`, bit-identical
output, 6.6 MB WAV median of 5 runs):

| Configuration | AOT compile time | Encode runtime | vs `gcc -O3` runtime |
|---|---:|---:|---:|
| `gcc -O0` | 1,143 ms | 1,496.3 ms | 3.18× |
| `gcc -O2` | 4,609 ms | 491.6 ms | 1.05× |
| `gcc -O3` | 8,122 ms | **470.2 ms** | **1.00×** |
| `classyc -O0` (`-fexceptions`) | 2,458 ms | 1,055.5 ms | 2.24× *(1.42× faster than `gcc -O0`)* |
| `classyc -O3` (`-fexceptions`, default) | 3,354 ms | 641.4 ms | **1.36×** *(73% of `gcc -O3`, +6.3% guard cost)* |
| `classyc -O3 -fno-exceptions` | **3,182 ms** *(2.55× faster compile)* | **603.5 ms** | **1.28×** *(78% of `gcc -O3`, 82% of `gcc -O2`)* |

*(Even with `bin/classyc` itself built unoptimized `-O0` for debugging, AOT
compile is 2.4–2.5× faster than `gcc -O3`.)*

Microbenchmarks and full suite numbers live in
[`newdocs/status.md`](newdocs/status.md) (`sh cy-bench/run-bench.sh`).

---

## Documentation, examples & tests

The verified manual is in **[`newdocs/`](newdocs/README.md)** — every snippet is
compiled, run, and diffed against recorded output by `sh newdocs/check.sh`.

| Topic | Doc |
|---|---|
| Tools, JIT/AOT, gdb, `jitrunner`, `nmb`, `classyc-lsp` | [`newdocs/01-tools.md`](newdocs/01-tools.md) |
| Language basics, `auto`, `for-in`, `defer`, `T?`, defaults | [`newdocs/02-language.md`](newdocs/02-language.md) |
| Strings & f-strings | [`newdocs/03-strings.md`](newdocs/03-strings.md) |
| Collections (`List`, `Map`, `Set`, `dict`) | [`newdocs/04-collections.md`](newdocs/04-collections.md) |
| Classes, values, inheritance, interfaces | [`05`](newdocs/05-classes.md), [`06`](newdocs/06-inheritance.md), [`07`](newdocs/07-interfaces.md) |
| Exceptions, `Func` / `Event`, generics, reflection & JSON | [`08`](newdocs/08-exceptions.md), [`09`](newdocs/09-funcs-events.md), [`10`](newdocs/10-generics.md), [`11`](newdocs/11-reflection-json.md) |
| Memory model, concurrency & bundled libraries | [`12`](newdocs/12-memory.md), [`13`](newdocs/13-concurrency.md), [`14`](newdocs/14-libraries.md) |
| Known issues, suite status & language review | [`known-issues.md`](newdocs/known-issues.md), [`status.md`](newdocs/status.md), [`CLASSYC_LANGUAGE_REVIEW.md`](newdocs/CLASSYC_LANGUAGE_REVIEW.md) |
| `cyborg` build tool, planned `-fstrict-memory` | [`cyborg-design.md`](newdocs/cyborg-design.md), [`strict-memory-design.md`](newdocs/strict-memory-design.md) |

### Standout examples

| Example | Shows |
|---|---|
| [`examples/readme-taste.cy`](examples/readme-taste.cy) | Value `List<Track>`, `Map`, lambdas, f-strings, `dict` |
| [`examples/classy-vec.cy`](examples/classy-vec.cy) | `Vec2f`/`Vec3f`/`Color`/`Mat4f`, swizzles, math |
| [`examples/classy-nullable.cy`](examples/classy-nullable.cy) | `T?`, `String?`, `?.`, `??`, raycast returning `Hit?` |
| [`examples/classy-object-init.cy`](examples/classy-object-init.cy) | Value & heap `.Name = val` object initializers |
| [`examples/classy-default-params.cy`](examples/classy-default-params.cy) | Default parameter values across functions, ctors, virtuals |
| [`examples/classy-oop-scene.cy`](examples/classy-oop-scene.cy) | Inheritance, `virtual`/`abstract`/`sealed`, `is`/`as`, `GetType` |
| [`examples/classy-oop-events.cy`](examples/classy-oop-events.cy) | Widget toolkit with `Event<>`, bound methods, closures, undo |
| [`examples/classy-oop-ledger.cy`](examples/classy-oop-ledger.cy) | Exception hierarchy, `Inner`, `finally`, rethrow, runtime traps |
| [`examples/classy-go-chan.cy`](examples/classy-go-chan.cy) | `-ffibers`, `go`, `Chan<T>`, pthread workers |
| [`examples/classy-fetch.cy`](examples/classy-fetch.cy) | HTTPS client + JSON `dict` |
| [`examples/classy-restful.cy`](examples/classy-restful.cy) | SQLite REST wrapper (`-l sqlite3`) |
| [`examples/dungeon/`](examples/dungeon/README.md) | `cyborg` multi-file text adventure with parser, map & TOML world |
| [`examples/nanogui-cpp-interop/`](examples/nanogui-cpp-interop/README.md) | `cyborg` + `cpp2classyc` live C++17 NanoGUI2 interop (JIT & AOT) |
| [`examples/http_crud/`](examples/http_crud/) | Multi-file HTTP CRUD server |
| [`examples/spaceway3k/`](examples/spaceway3k/) | 3D/NanoVG game demo |
| [`examples/beyond-demo/`](examples/beyond-demo/) | Multi-file database engine & stress benchmark |

### Test suites

```bash
sh cy-validate/run-validate.sh     # 103 / 103 validation programs
sh cy-validate/run-diag.sh         # 19 / 19 diagnostic suites
sh bugs/run-bugs.sh                # 76 / 76 self-checking bug regressions
sh newdocs/check.sh                # 38 / 38 documented snippets
bash examples/run-examples.sh      # 111 example checks (+ pre-existing untracked stubs)
sh sketch/cyborg/test-cyborg.sh    # cyborg end to end (builds, deps, libs, platforms)
sh ext/mir/c-tests/runtests.sh ext/mir/c-tests/use-c2m-gen-O3 bin/classyc
```

---

## How it is put together

```text
pre → parse → check → values → ownership → midopt → gen → MIR
                                                            ↘ JIT  (-eg / -el / -eb / -ei)
                                                            ↘ .bmir → b2obj → native
```

The parser is hand-written and stays close to C11. `check` handles types,
generics, and constant folding. `values` tracks class-value moves and last-use
elision. `ownership` runs the leak/UAF CFG lattice. `midopt` prunes dead
methods, devirtualizes, and proves safety elisions before any MIR exists. MIR
handles SSA optimization (GVN/CCP, DCE, LICM) and machine code generation.

---

## Honest limits

Full list in [`newdocs/known-issues.md`](newdocs/known-issues.md):

- **C11 gaps**: no `_Complex`; VLAs are limited; named arguments only work in
  `new T(...)` (`f(port = 1)` is a C assignment and warns).
- **Initialization & destruction edges**: local `T arr[N];` does not run `T()`
  on each element (destructors run only on slots written to); `thread_local`
  class objects are not constructed; file-scope constructors currently run
  only in the translation unit defining `main`.
- **Unwind & safety gaps**: a `goto` in a function disables throw-time cleanup
  for that function (with a warning); a read through a pointer alias after
  `delete` is not caught statically yet (addressed in the planned
  [`-fstrict-memory`](newdocs/strict-memory-design.md) design).
- **JSON & strings**: `dict` does not support array-literal assignment
  (`d.tags = [1, 2]`), JSON binding does not yet fill `Map<K,V>*` fields, a
  `String` cannot be indexed directly (`s[i]` — cast to `char *`), and
  `#define F(x) f"{x}"` does not substitute macro parameter `x` (macros in scope
  do expand inside `{...}`).
- **`attach`**: parses and type-checks, emits no runtime call (`String.Attach`
  does adopt a `malloc`'d buffer).
- **`jitrunner`**: not built by default (`bash src/jitrunner/build.sh`).

This is a working compiler with a real validation suite, not a promise that
every C corner is finished. Contributions, bug reports, and
slightly-too-ambitious programs are welcome.

---

Made with ❤️ with [MIR](https://github.com/vnmakarov/mir)
