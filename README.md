# ClassyC

ClassyC is a **C11 compiler** with a small set of extensions that make
everyday systems code less painful: classes, UTF-8 `String`, JSON-like
`dict`, generic `List` / `Map` / `Set`, and a JIT that runs your program
the moment it compiles.

It is a heavily modified [c2m](https://github.com/vnmakarov/mir) front
end on [MIR](https://github.com/vnmakarov/mir). You can interpret, JIT,
or AOT to a native binary. Ordinary C still compiles.

```bash
./bin/classyc -I include examples/readme-taste.cy -eg
```

```
4 tracks, 2 of them stretch out
  Led Zeppelin — Kashmir (508s)
  Pink Floyd — Echoes (1412s)
mood=late  artists=4
```

That file is `examples/readme-taste.cy`. It is a real program, not a
sketch.

---

## What you get

- **C11**, minus complex numbers. Variable-length arrays are limited;
  trailing flexible arrays (`T a[1]` / `T a[]`) work. Atomics and
  `_Thread_local` are supported.
- **Classes** with constructors, destructors, `new` / `delete`, and
  `this`.
- **`String`** — UTF-8, `+` concatenation, methods on values *and*
  literals (`"MiXeD".Lower()`).
- **`dict`** — JSON-shaped maps and arrays, plus `(User) d` to bind a
  dict onto a class or struct.
- **`List<T>` / `Map<K,V>` / `Set<T>`** as stack values. Pipelines
  return values. Prefer that over `new` / `delete` for locals.
- **Lambdas** that stay C-shaped: a non-capturing `=>` is a function
  pointer; a capturing one is inlined as a collection callback, or
  becomes a closure when stored in a `Func<R(A...)>`.
- **Exceptions and safety traps on by default** (null, divide-by-zero,
  OOB). Opt out with `-fno-exceptions`.
- **JIT and AOT** on the same front end. An LSP (`bin/classyc-lsp`)
  and a DAP runner (`bin/jitrunner`) are in the tree.

---

## Build

`ext/mir` is a git submodule. Clone with `--recurse-submodules`, or:

```bash
git submodule update --init ext/mir
cmake -B build -S .
cmake --build build -j
```

In-tree `cmake . && make` also works. Either way the compiler lands at
`bin/classyc`. Linux gets `bin/b2obj` (ELF); macOS builds `b2objmac`
and aliases it as `b2obj`.

Hosts: Linux x86_64 and aarch64 (Debian/Fedora and Arch-style `/usr/lib`
layouts), macOS x86_64 (10.12+) and Apple Silicon. Interpreter, JIT and
AOT work on all four.

---

## Install

```bash
./install.sh          # system install: /usr/local/{bin,include/classyc,lib,share/classyc}
                       # (sudo needed for the final `cmake --install` step)
./install.sh --user    # per-user install: ~/.classyc/{bin,include/classyc,lib,share/classyc}
                       # no sudo needed; add ~/.classyc/bin to PATH as prompted
```

Both give you `classyc`, `classyc-lsp`, `nmb`, `b2obj`/`b2objmac`, and
`classyc-aot` (the AOT driver script, installed under that name) on `PATH`,
plus a namespaced header tree so `#include "list.h"` etc. just works with no
`-I` flags — `classyc` auto-discovers `<prefix>/include/classyc` relative to
its own binary. AOT builds (`classyc-aot`, `--with-mir`, `-ffibers`) work the
same way, installed or run straight from the repo.

Under the hood these are thin wrappers around plain CMake:

```bash
cmake -B build -S . -DCMAKE_INSTALL_PREFIX=/wherever
cmake --build build -j
cmake --install build
```

Uninstall with `./uninstall.sh` (or `./uninstall.sh --user`), which just runs
the `uninstall` CMake target — removes exactly what `install()` put down, by
reading `install_manifest.txt`.

---

## Run

```bash
# JIT-compile and run (this is the usual loop)
./bin/classyc -I include examples/readme-taste.cy -eg

# Same, but lazy: generate a function the first time it is called
./bin/classyc -I include examples/readme-taste.cy -el

# Compile to binary MIR, then a native object, then a binary
./bin/classyc -I include -c examples/readme-taste.cy -o /tmp/taste.bmir
./bin/b2obj /tmp/taste.bmir /tmp/taste.o
# or, one shot:
./classyc-aot.sh -I include examples/readme-taste.cy -o /tmp/taste
```

`-I include` is how `list.h`, `map.h`, `set.h`, `chan.h`, and friends
are found. Quoted includes also search the current directory, so some
examples write `#include "include/httpclient.h"` and still work from
the repo root.

| Flag | What it does |
|------|----------------|
| `-eg` | generate machine code and run |
| `-el` | lazy per-function generation |
| `-eb` | lazy per-basic-block generation |
| `-ei` | interpret MIR |
| `-c` / `-S` | emit `.bmir` or textual MIR |
| `-g` | source locations for gdb / jitrunner |
| `-On` | MIR + midopt level (`-O2` is the default) |
| `-ffibers` | enable `go` / `await` |
| `-fno-exceptions` | no exceptions, no safety traps |
| `-l name` / `-L dir` | same idea as `cc` (`-l sqlite3`, not a path) |
| `-F dir` / `-framework name` | clang-style frameworks (`<OpenGL/gl.h>`, JIT-load `OpenGL.framework`; `-lGL` aliases that on Darwin) |

`classyc` is also a C compiler. The MIR c-test suite is
`sh ext/mir/c-tests/runtests.sh ext/mir/c-tests/use-c2m-gen-O3 bin/classyc`.

---

## A first program

`examples/readme-taste.cy` — a record crate, not a tutorial in
disguise.

```c
#include <stdio.h>
#include "list.h"
#include "map.h"

[[copyable_no_release]]
class Track {
    String title;
    String artist;
    int    seconds;

    Track (String title, String artist, int seconds) {
        this.title = title;
        this.artist = artist;
        this.seconds = seconds;
    }
    ~Track () {}

    int IsLong () { return seconds >= 360; }

    String Label () { return f"{artist} — {title}"; }
};

int main (void) {
    auto crate = List<Track> ();
    crate.Add (Track ("Kashmir", "Led Zeppelin", 508));
    crate.Add (Track ("Africa", "Toto", 295));
    crate.Add (Track ("Tom Sawyer", "Rush", 276));
    crate.Add (Track ("Echoes", "Pink Floyd", 1412));

    auto epics = crate.Where ((Track t) => t.IsLong ());
    printf ("%d tracks, %d of them stretch out\n", crate.Count (), epics.Count ());

    for (auto t in epics)
        printf ("  %s (%ds)\n", t.Label (), t.seconds);

    auto counts = Map<String, int> ();
    for (auto t in crate)
        counts[t.artist] = counts.GetOr (t.artist, 0) + 1;

    dict night = { "mood": "late", "volume": 7 };
    printf ("mood=%s  artists=%d\n", (char *) night.mood, counts.Count ());
    return 0;
}
```

A few things that file is quietly showing:

- A **class** is a semicolon-terminated definition, like a struct.
- **`this.field`** is only required when a parameter shadows the field.
  Bare `seconds` in `IsLong` is the member.
- **`[[copyable_no_release]]`** marks a class whose destructor does not
  free a unique resource. `List<Track>` stores `Track` by value and
  relocates elements with `memcpy`, so a destructor that `free`s would
  be a double-free. `String` fields are fine under this attribute;
  unique heap resources belong in `List<T*>` with `.Owns()`.
- **`auto crate = List<Track>()`** is a stack shell. `~List` frees the
  buffer at the `}` of `main`. `Where` returns another stack `List`.
- **`f"{artist} — {title}"`** is an f-string.
- **`dict`** is a tagged JSON value. A string leaf prints with
  `(char *)`; a number leaf reads with `(int)` / `(double)`.

---

## Strings

`String` is a built-in UTF-8 type. `Length()` counts **code points**,
not bytes. `"héllo".Length()` is 5.

```c
String s = "  hello world  ";
s = s.Trim().Upper();                    // HELLO WORLD
int n = "hello world".IndexOf("world");    // 6, or -1
String path = "report.pdf".Replace(".pdf", ".txt");

List<String> *parts = "a,b,c".Split(",");
String back = parts.Join("|");           // "a|b|c"

printf("%s\n", "MiXeD".Lower());         // mixed
```

`Replace(needle, repl)` is search-and-replace. `Replace(pos, len, repl)`
is positional — handy next to `IndexOf`. Also: `Substr`, `StartsWith`,
`EndsWith`, `Contains`, `Equals`, `Empty`.

`+` concatenates a String with another String, and with a number once
the left side is already a String (`(String) "rows: " + 128`, or
`f"rows: {128}"`). A bare literal plus a number is pointer arithmetic
(`"rows: " + 3` is the `char *` `"s: "`), and assigning that to a String
is an error. Heap strings are tracked and reclaimed for you; see
[Memory](#memory).

---

## dict and JSON

A `dict` is a tagged box: object, array, number, string, bool, or null.

```c
dict cfg = {
    "server": { "host": "localhost", "port": 8080 },
    "debug": 1,
    "logfiles": ["access.log", "error.log"]
};

printf("%s\n", (char *)cfg.server.host);
int port = (int)cfg.server.port;
cfg.retries = 5;                         // new key

dict d = json("{\"items\":[{\"name\":\"ada\",\"score\":42}]}");
printf("%s\n", (char *)d.items[0].name); // ada
int n = (int)d.items.Length();           // 1  (alias: .Count())

for (auto i, item in d.items)
    printf("%d: %s\n", i, (char *)item.name);
```

`for-in` looks at the runtime tag: an object yields `(key, value)`, an
array yields `(index, element)`. `json(v)` stringifies any box.

Array-*literal* assignment (`d.tags = ["fast"];`) is not implemented.
Build arrays with JSON, or with `dict_create_array` / `dict_array_append`.

### Bind a dict onto a type

```c
class Address { String city; int zip; };
class User    { String name; int age; Address addr; };

dict d = json(req.body);
User u  = (User) d;     // missing field → KeyException
User u2 = (User)? d;    // missing fields stay 0 / NULL
```

That walk is driven by the declared members. Names must match keys
exactly. Scalars, `String`, nested class/struct values, and any
`Add(T)`-protocol collection field (`List<T>*` / `Set<T>*`, including
pointer-to-class elements like `List<User*>*`) all work. `Map<K,V>*`
fields are not bound yet.

`cy-validate/val-020-json-binding.cy`,
`val-024-json-binding-collections.cy`, and
`val-058-json-bind-list-classptr.cy` are the spec.

---

## Lists, maps, sets

House style: **stack shells, values in the buffer, pipelines that
return values.**

```c
#include "list.h"
#include "map.h"
#include "set.h"

auto nums = List<int> ();
for (int i = 1; i <= 6; i++) nums.Add (i);

auto evens  = nums.Where ((int x) => x % 2 == 0);
auto doubled = evens.Map ((int x) => x * 2);
auto top3   = nums.Take (3);
int  found  = nums.Find ((int x) => x == 4);   // miss → 0 for scalars

auto tags = Set<String> ();
tags.Add ("c"); tags.Add ("c"); tags.Add ("rust");
printf ("%d\n", tags.Count ());                // 2 — String hashes by content

auto ages = Map<String, int> ();
ages["Ada"] = 36;
if (ages.Contains ("Ada"))
    ages["Ada"] = ages["Ada"] + 1;
```

`list[i]` and `map[k]` are real lvalues when `GetMut` exists, so
`fleet[0].Boost(5)` mutates the buffer. `fleet.Get(0).Boost(5)` mutates
a copy and throws the work away.

`Map.Get(k)` **throws** `KeyException` on a miss. Use `GetOr(k, fallback)`
or `TryGet` when absence is normal.

Bare assignment of `List` / `Map` / `Set` is rejected (they are
move-only). Transfer with `move`, or bind a by-value return.

A C array can become a list: `names.ToList()`, or
`new List<String>(names)`. The compiler threads the length next to the
decayed `T*` so a constructor can ask `items.count()`.

Going the other way: `ToArray`, `CopyTo`, `ToJsonArray` / `ToJson`,
`FromJson`. `Map<String,V>` has `ToDict` / `ToJson` and
`Keys()` / `Values()` as value `List`s.

### Lambdas

| Form | What it becomes | Where |
|------|-----------------|--------|
| Non-capturing | a `static` function, thin `T(*)(…)` | anywhere a function pointer is legal |
| Capturing | open-coded at the **call site** | **direct** argument of a listed HOF |
| Capturing | a closure (function + environment) | stored in a `Func<R(A...)>` |

```c
int is_even (int x) { return (x & 1) == 0; }
auto a = nums.Where (is_even);
auto b = nums.Where ((int x) => (x & 1) == 0);   // same path

int thr = 3;
auto big = nums.Where ((int x) => x > thr);      // captures thr

int flip = -1;
nums.Sort ((int a, int b) => flip * (a - b));

auto pred = (int x) => x > thr;   // error — not a HOF argument or a Func
Func<int(int)> above = x => x > thr; // a closure: thr is copied in
```

HOFs that accept a capturing literal today:

- `List`: `Where` / `Filter` / `Map` / `ForEach` / `Any` / `All` /
  `Find` / `Sort` / `Select`
- `Map`: `Where` / `ForEach` / `Any` / `All`
- `Set`: `Filter` / `ForEach` / `Any` / `All`

No `[=]` / `[&]`: captures are always by value.

### Func values

`Func<R(A...)>` holds any function of that signature: a named function, a
function pointer, a lambda (untyped parameters take the Func's types), a
bound method (`obj.M`; virtual methods dispatch), or a capturing lambda.

```c
typedef Func<int(int)> IntOp;
IntOp adder (int k) { return x => x + k; }   // a closure, returned

IntOp f = add1;              // named function
IntOp g = adder (3);         // g (1) == 4
IntOp m = counter.Add;       // bound method
Func<void(String)> log;      // empty: log == 0; calling it throws NullException
f (2); f.Invoke (2);
```

Captures are copies made when the lambda is created; assigning to one
inside the lambda is an error. Strings are copied into the closure, a
captured Func is copied with its own captures, a class pointer is copied
(the object is shared), and a by-value object whose class has a destructor
can't be captured (capture a pointer). Inside a method, naming a member
(`x => Total += x`) captures `this`.

Lifetime follows Strings: a closure is freed when the function (or loop
iteration) that made it ends, unless it is returned. Storing a Func in a
class field, a global, or a `List` / `Map` element stores a private copy
that the owner frees.

`Event<void(A...)>` is a list of handlers of that signature:

```c
class Model {
    int V;
    Event<void(int)> Changed;
    void Set (int v) { V = v; Changed (v); }   // or Changed.Fire (v)
};
m.Changed += view.Render;                     // bound method
m.Changed += v => printf ("%s: %d\n", name, v);  // closure
m.Changed -= view.Render;   // same function and captured values (same object)
m.Changed.Count (); m.Changed.Clear ();
```

Handlers run in order; `+=` / `-=` made while firing apply from the next
Fire. The Event owns its handlers. It can't be copied or passed by value
(pass a pointer). Design: [`README-OOP.md`](README-OOP.md#storable-closures).

### When you actually want pointers

```c
auto library = List<Track*> ();
library.Owns ();
library.Add (new Track ("Kashmir", "Led Zeppelin", 508));
// ~library deletes every Track

auto epics = library.Where ((Track *t) => t.seconds > 360);
// view — does not steal .Owns(), does not free the Tracks
```

One owner per heap object. `Where` / `Copy` / `Take` never copy
`.Owns()`. `Map` has `.OwnsValues()`, `.OwnsKeys()`, and `.Owns()`.

---

## Classes, `new`, `defer`

```c
class Point {
    int x, y;

    Point (int x, int y) { this.x = x; this.y = y; }
    ~Point () { printf ("~Point(%d,%d)\n", x, y); }

    Point *withX (int v) { x = v; return this; }
    int sum () { return x + y; }
};

Point *p = new Point (3, 4).withX (10);
defer delete p;                 // LIFO, also on return / break / continue

Point q = Point (1, 2);         // stack: ~Point at scope exit
```

`new T(args) { .field = value, ... }` runs the constructor, then the
designators. The leading `.` is what separates that from collection
brace-init (`new List<int>{1, 2, 3}`, which calls `Add`).

`defer` is the cleanup you write. Heap **Strings** are not your
problem; objects you `new` are, unless you mark them `owned`.

Field initializers (`int Limit = 100;`) run in every constructor, before
its body, like C#.

### Copying class values

A class value is a value, like an `int`: it owns its `String` fields, its
`Func` fields' environments and its by-value class fields.

```c
class Person { String Name; int Age; };

Person a; a.Name = "ann";
Person b = a;          // b gets its own copy of Name
b.Name = "bob";        // a.Name is still "ann"
```

1. **Copying copies.** `P b = a;`, `b = a;`, storing into a field, a
   global or a `List<P>`, and returning a field or a global all copy
   deeply. Assignment destroys the old value first.
2. **Some classes are move-only.** A class with a destructor, a
   `List` / `Map` / `Set`, or an `Event`, or a class with a field like
   that, can't be copied: write `move a` (which empties `a`) and the
   error message says so. `[[copyable_no_release]]` opts a class with a
   harmless destructor back in.
3. **Most passing doesn't copy.** Returning a local moves it. A call
   result moves into the variable it initializes. A by-value parameter
   borrows the caller's value; a function that changes the parameter
   (or calls a method on it) gets its own copy first. A move-only
   parameter belongs to the function, which destroys it. A copy from a
   local that is never read again is a move too, so `P b = a;` as `a`'s
   last use costs nothing. After `move a`, using `a` is an error until
   it is assigned again.
4. **Everything is destroyed at the end of its scope**: the destructor,
   then `String` / `Func` / `Event` fields, then by-value class fields.
   A call result nobody keeps (`make ().Name`, `f (make ())`) is
   destroyed at the end of its statement.

To see what copying is left, compile with `-Wcopy`: it reports each
deep copy the compiler couldn't turn into a move, with what it copies
and why ("copies b (a Person: 1 String): it is used again
afterwards"), and each parameter
that gets its own copy on entry because the function assigns to it,
takes its address, calls a method on it or moves it.

What is still missing is gotcha 10 in [`cy-validate/SHORTCOMINGS.md`](cy-validate/SHORTCOMINGS.md).

### Inheritance and virtual methods

```c
class Shape {
    String Label = "shape";
    abstract double Area ();
    virtual String Kind () { return "shape"; }
};
class Rect : Shape {
    double W, H;
    Rect (double w, double h) : base () { W = w; H = h; }
    override double Area () { return W * H; }
    sealed override String Kind () { return "rect"; }
};

Shape *s = new Rect (2, 3);
s.Area ();                         // 6, through the vtable
if (s is Rect) { Rect *r = s as Rect; }
```

Single inheritance. `virtual`, `override`, `abstract` and `sealed` work as
in C#. A call to a method that nothing below the receiver's type
overrides is a direct (inlinable) call; `-fno-devirt` turns that off.

### Properties

```c
class Temperature {
    double celsius;
    double Fahrenheit {
        get { return celsius * 9 / 5 + 32; }
        set { celsius = (value - 32) * 5 / 9; }
    }
    double Kelvin => celsius + 273.15;     // read-only, computed
    int Samples { get; set; } = 0;         // auto-property
    String Site { get; }                   // set only in a constructor
    Temperature (String site) { Site = site; }
};

t.Fahrenheit = 212;   t.Samples++;   t.Samples += 2;
```

C# syntax, no keyword. Accessors can be `virtual` / `override` /
`abstract` / `sealed`, and interfaces can declare properties
(`double Area { get; }`). Simple getters and setters are inlined, so an
auto-property costs what a field does. There are no access modifiers:
for a value that is read-only outside the class, use a field and
`T P => field;`. An assignment to a property has no value (no `a = o.P = 1`),
and you can't take a property's address.

---

## `auto` and `for-in`

```c
auto x   = 42;                              // int
auto d   = { "name": "Ada", "age": 36 };    // dict
auto arr = { 1, 2, 3 };                     // int[3]
```

`for (auto x in …)` walks arrays, `dict`, `List`, `Set`, `Map`, and
string arrays. Two-var form: `for (auto k, v in m)` for `dict` and
`Map`. You can name the type and the element is coerced:

```c
for (String s in d.tags) printf ("%s\n", s);
for (int n in d.xs)      sum += n;
```

On a dict *object*, a single `auto` variable is the **key**. Use two
variables when you want the value too.

---

## Interfaces

```c
interface Drawable { void draw (); }
class Circle impl Drawable { /* ... */ };

Any<Drawable> d = any<Drawable> (new Circle ());
```

An interface is a contract checked at compile time; `Ref<I>` (a
borrowed view) and `Any<I>` (an owning box) dispatch through it, with no
inheritance needed between the classes.

### Generic constraints

```c
class Cage<T : Animal> { List<T*> Items; /* ... */ };
T *Bigger<T : Sized> (T *a, T *b) { return a.Size () >= b.Size () ? a : b; }

Cage<Rock> c;   // error: class Cage<T : Animal>: Rock does not derive from Animal
```

A type parameter of a generic class, function or method can name a base
class or an interface. A type argument that doesn't meet it is one error
at the use, instead of errors from inside the expanded body.

Generic methods work like any other method: in any class, `static` or
not, with bare member names (`Offset` for `this.Offset`) and the type
parameter as the return type (`T Pick<T> (T a, T b)`).

### Reflection

```c
[[reflect]]
class Account {
    String Owner; long Balance;
    long Deposit (long amount) { Balance += amount; return Balance; }
    String Summary (String prefix) { return f"{prefix}{Owner}: {Balance}"; }
};

TypeInfo *t = typeinfo<Account> ();          // any type: Name, Size, Fields, ...
for (int i = 0; i < t.NMethods; i++)          // [[reflect]] classes: methods too
    printf ("%s/%d\n", t.Methods[i].Name, t.Methods[i].NParams);

long b   = (long) t.Method ("Deposit").Invoke (acct, 5);
String s = (String) t.Method ("Summary").Invoke (acct, "> ");
```

`Invoke` takes the object (0 for a static method) and the arguments, each
passed with its static type; the cast says what result you want. Numbers
widen, and a pointer converts to a base, or to a derived class if the
object really is one. Anything else (wrong count, wrong type, wrong kind
of object) throws `ArgumentException`; a null object throws
`NullException`. Arguments and results can be numbers, `bool`, enums,
`String` and pointers. A method that takes or returns a struct by value
is listed but can't be invoked.

---

## Exceptions

On by default. A null deref, a divide by zero, or an OOB slice becomes
a catchable exception rather than a mysterious JIT crash.

```c
try {
    int *p = 0;
    int v = *p;
} catch (NullException e) {
    printf ("caught: %s\n", e.Message);
}

throw new OutOfBoundsException ("bad index");
```

Exceptions are objects. The built-in classes (no include) all derive
from `Exception`: `NullException`, `OutOfBoundsException`,
`ArithmeticException`, `RuntimeException`, `IOException`,
`ValueException`, `TypeException`, `KeyException`,
`InvalidOperationException`. `Exception` has `Message`, `File`, `Line`
(the throw site, filled in by `throw`), `Inner`, and a virtual
`ToString ()`. Your own exceptions derive from it:

```c
class ConfigError : Exception {
    String Key;
    ConfigError (String key, Exception *inner) : base ("bad config", inner) { Key = key; }
};

try { load (); }
catch (KeyException e) { ... }          // e is KeyException*; first match wins
catch (Exception e)    { printf ("%s\n", e.ToString ()); }
finally                { cleanup (); }
```

The handler owns the caught object and deletes it when the handler
exits. A String read from it (`String m = e.Message;`) stays valid
afterwards. `throw;` rethrows
it; `throw e;` too. Storing it as another exception's `Inner` hands it
over. Uncaught exceptions print `Unhandled KeyException: msg at
file:line` and the call stack, then **`exit(1)`**:

```
Unhandled ConfigError: relative path not allowed at app.cy:9
  at Loader.Load(Loader* this, char* path)  [app.cy:9]
  at parse_args(int n)  [app.cy:13]
  at main()  [app.cy:14]
```

A crash (SIGSEGV and friends, including stack overflow) prints the same
kind of trace. With `-g` every call keeps its frame (no inlining) and
frames show parameters and the line being executed; without it, names
only. AOT binaries print names only (`gdb` has the lines). `CY_EXC_ABORT=1` if you
want a core. `-fno-exceptions` turns the whole mechanism off.

---

## Fibers

Opt-in: `-ffibers`. Without it, `go` and `await` are ordinary
identifiers.

```c
#include "chan.h"

void worker (Chan<int> *ch) {
    for (int i = 0; i < 100; i++) ch.Send (i);
    ch.Close ();
}

int main (void) {
    auto ch = new Chan<int> (16);     // new Chan<int>() is rendezvous
    go worker (ch);
    int sum = 0, v = 0;
    while (ch.Recv (&v)) sum += v;    // false after close+drain
    add_scheduler (1);                // run the scheduler on this thread
    delete ch;
    return sum == 4950 ? 0 : 1;
}
```

`go f(args)` takes a **plain function**, arguments packed by value
(at most 8, integer or pointer). `await;` yields. `add_scheduler(n)`
with `n > 1` starts `n` pthread workers. `send` after close throws;
so does a second `close`.

```bash
./bin/classyc -I include -ffibers examples/classy-go-chan.cy -eg
```

More: [`DOC/FIBERS.md`](DOC/FIBERS.md), [`DOC/TLS-IMPLEMENTATION.md`](DOC/TLS-IMPLEMENTATION.md),
[`DOC/CLASSY-ATOMICS.md`](DOC/CLASSY-ATOMICS.md).

---

## HTTP, SQLite, a server

```c
#include "httpclient.h"

auto resp = Http.Get ("https://pokeapi.co/api/v2/pokemon/ditto");
defer delete resp;
if (resp.Ok ()) {
    dict d = resp.AsDict ();
    printf ("#%d %s\n", (int)d.id, (char *)d.name);
}
```

OpenSSL is loaded on demand; you do not link it. Full tour:
`examples/classy-fetch.cy`.

`include/sqlite.h` is a small wrapper: `Sqlite.Open`, bound
`Execute` / `Query` → `List<dict>*`, `(User) row` binding,
transactions. Needs `-l sqlite3`. See `examples/classy-restful.cy`
and `examples/classy-querybuilder.cy`.

`include/httpserve.h` is a gunicorn-shaped request/response server.
`examples/http-serve.c` and `examples/classy-http-app.c` link as one
program.

---

## Memory

Four layers, all optional except the String arena (which is just
there):

**Strings.** Every heap `String` — from `+`, methods, `json()`,
`join`, or a helper that returns `String` — is tracked. The compiler
checkpoints at the start of an allocating function and at the top of
each loop iteration, and releases at the bottom / on `continue` /
on `break`. A `return`ed `String` is kept for the caller. If you
assign a tracked string to a local declared *outside* the loop,
per-iteration release is disabled for that loop (the function still
cleans up on return).

Strings are immutable and reference counted. A class field, a global
and a collection slot each hold a reference: storing a String there
shares its bytes (no copy) and releases the old value's reference.
Reading one into a local, a collection read included, gives the
current scope its own reference, so `String from = door.State;
door.State = "open";` leaves `from` intact, and `String s = xs.Get (0);
xs.RemoveAt (0);` leaves `s` intact. Counts are atomic, so threads can
share Strings. A string literal is static and never counted; a `char *`
or `char` array becomes a String by a copy (`String s = buf;`). Don't
`free ()` a String; give C code that frees a buffer `strdup ((char *) s)`.

**Class values** own their Strings too and copy them when copied: see
"Copying class values" above.

**Collections.** `auto xs = List<T>()` is RAII. Transforms return
values. Use `new` / `owned auto` when a pointer must escape.

**`owned` / `move` / `readonly`.** Opt a *single-owner* heap object
into the static checker. `owned auto x = new Box(1);` is released
exactly once at the end of `x`'s scope. `move x` transfers ownership
and leaves `x` as a read-only view. `readonly y` borrows without
owning. Use-after-move and `delete` of a view are compile errors.

**`detach` / `unowned` / `attach`.** `detach expr` takes a `String`
or class pointer off the current arena ledger and yields the same
value — the explicit escape hatch. A detached String lives until
`c2m_str_drop (s)` releases it (or the program ends). `unowned` on a declaration opts
that binding out of ownership tracking entirely. `attach` parses and
type-checks; it does not emit a runtime call yet.

Between check and gen, a CFG ownership pass warns about leaks and
errors on use-after-free / double-free for `malloc`/`new` bindings.
Useful flags: `-fauto-release` (insert `defer free` for definite
leaks), `-fownership-report`, `-fcheck-whole-allocs` (several `.cy`
files as one TU). `-fno-ownership` turns the analyzer off.

The long form lives in [`DOC/readme-ownership.md`](DOC/readme-ownership.md)
and [`DOC/BY-VALUE.md`](DOC/BY-VALUE.md).

---

## AOT and debug info

```bash
./bin/classyc -I include -c -g examples/readme-taste.cy -o /tmp/taste.bmir
./bin/b2obj /tmp/taste.bmir /tmp/taste.o
cc -g -o /tmp/taste /tmp/taste.o
gdb /tmp/taste
```

Or `./classyc-aot.sh -I include -g examples/readme-taste.cy -o /tmp/taste`.
Line information is DWARF v4.

`bin/nmb` is `nm` for `.bmir` / `.mir`: symbols, trap sites, debug types.

```bash
./bin/nmb -slt examples/http_crud/http_crud.bmir
```

### jitrunner

Hot-reload and DAP (Zed / VS Code) sit in `bin/jitrunner`:

```bash
bash src/jitrunner/build.sh

./bin/classyc -I include -c -g -o /tmp/prog.bmir examples/readme-taste.cy
./bin/jitrunner /tmp/prog.bmir
./bin/jitrunner /tmp/prog.bmir --watch
./bin/jitrunner --compile examples/readme-taste.cy --watch

./bin/jitrunner --dap-stdio /tmp/prog.bmir --mode interp
./bin/jitrunner --dap 4711
```

`--watch` watches a `.bmir` or, with `--compile`, the source. It does
not take a directory plus `--dap` on the same line. Details:
[`src/jitrunner/JITRUNNER.md`](src/jitrunner/JITRUNNER.md).

`bin/classyc-lsp` is the language server.

---

## Examples and tests

Curated, all `.cy` unless noted:

| File | What it is |
|------|------------|
| `examples/readme-taste.cy` | the crate at the top of this page |
| `examples/classy-aurora-ops.cy` | by-value `List<Ship>` / `Map`, GetMut, GroupBy |
| `examples/classy-neon-grid.cy` | another value-first pipeline |
| `examples/classy-map.cy` | `Map<K,V>` |
| `examples/classy-lambda.cy` | thin lambdas + capturing HOFs |
| `examples/classy-docsearch.cy` | TUI search; capturing `Where` |
| `examples/classy-fetch.cy` | HTTPS + `dict` |
| `examples/classy-go-chan.cy` | fibers (`-ffibers`) |
| `examples/classy-restful.cy` | SQLite REST (`-l sqlite3`) |
| `examples/classy-querybuilder.cy` | `QueryBuilder<T>` |
| `examples/classy-exceptions.cy` | try / catch / throw |
| `examples/classy-oop-scene.cy` | inheritance, virtual / abstract / sealed, `is` / `as`, `GetType`, composite shapes |
| `examples/classy-oop-events.cy` | widget toolkit: `Event<>`, bound methods, closures, undo with `Func<void()>` |
| `examples/classy-oop-ledger.cy` | exception hierarchy, `Inner`, `finally`, rethrow, runtime guards as objects |
| `examples/classy-oop-funcs.cy` | `Func<>`: operator table, compose, memoize, retry, event simulation |
| `examples/classy-safety.cy` | default-on traps |

The rest of `examples/` is fair game. From the repo root:

```bash
./examples/run-examples.sh
```

Behavior claimed here is supposed to stay true in
**[`cy-validate/`](cy-validate/)** (77 programs):

```bash
sh cy-validate/run-validate.sh
```

Regressions: `sh bugs/run-bugs.sh`. Warnings, line by line:
`sh cy-validate/run-diag.sh`. The facts the optimizer removes checks on,
checked at run time over every program in the repo:
`bash cy-validate/run-audit.sh`. Rough edges:
[`cy-validate/SHORTCOMINGS.md`](cy-validate/SHORTCOMINGS.md).

Deeper notes, all under [`DOC/`](DOC/):
[`BY-VALUE.md`](DOC/BY-VALUE.md),
[`GENERICSMEM.md`](DOC/GENERICSMEM.md),
[`LAMBDA-CAPTURE.md`](DOC/LAMBDA-CAPTURE.md),
[`FIBERS.md`](DOC/FIBERS.md),
[`GEN-OPT.md`](DOC/GEN-OPT.md).

---

## How it is put together

```
pre → parse → check → ownership → midopt → gen → MIR
                                              ↘ JIT  (-eg / -el / -eb / -ei)
                                              ↘ .bmir → b2obj → native
```

The parser is hand-written and stays close to the C11 grammar. Check
does types, monomorphization, and most const folding. Ownership is the
leak/UAF lattice. Midopt prunes dead class methods and proves some
safety elisions before any MIR exists. MIR does the SSA work
(GVN/CCP, DCE, LICM, …).

String and dict helpers are small C runtimes imported during
generation. `List` / `Map` / `Set` are headers that the compiler
monomorphizes.

---

## Honest limits

- Generic functions and methods infer type arguments (`Max(3, 5)`,
  also from a `List<T>` argument) and accept explicit ones
  (`Max<int>(3, 5)`, `Zero<int>()`).
- `dict` cannot be assigned an array literal.
- JSON bind does not yet fill `Map<K,V>*` fields.
- `attach` is a reserved statement with no runtime effect.
- This is a working compiler with a validation suite, not a promise
  that every C corner or every collection edge is done. Read
  `SHORTCOMINGS.md` before betting a service on a dark corner.

Contributions, bug reports, and slightly-too-ambitious programs are
welcome.

*Built on MIR. Original c2mir by Vladimir Makarov.*
