# ClassyC — Shortcomings & Gotchas (validation findings)

Real, current **language/compiler** shortcomings and gotchas, each with a
**workaround** and a runnable code sample. Living document — fixed items
move to the "Fixed" list below as a one-line pointer to their regression
test, not a postmortem.

Compiler/runtime tested via: `./bin/classyc -g -I include <file>.cy -eg`.
Everything here is exercised by `cy-validate/` (`sh cy-validate/run-validate.sh`);
README code snippets are kept in sync with this file.

---

## Current gotchas

### 1. The String arena has no manual API
```c
String arena = String.checkpoint();   // compile error: no such static method
defer String.release_to(arena);
```
String arena reclamation is fully automatic (per-function and per-loop-iteration
checkpoints, emitted by the compiler). There is no user-facing surface — delete
calls like this and just allocate normally:
```c
String build(int i) {
    String s = (String)"item-" + i;   // tracked automatically
    return s;                          // survives the caller's release
}
int main() {
    for (int i = 0; i < 3; i++) printf("%s\n", (char*)build(i));
    return 0;                          // -> item-0 / item-1 / item-2, no leak
}
```
Validated in `val-002-string-arena.cy`.

### 2. `if (s.find(x))` is a buggy idiom — use `contains()`
`find` returns a code-point index, or `(size_t)-1` when not found. `(size_t)-1`
is truthy (looks "found"); a match at index 0 is falsy:
```c
String s = "hello world";
if (s.find("hello")) { /* never runs */ }        // BUG: match at 0 is falsy
if (s.contains("hello")) { /* runs */ }           // correct
if (s.find("xyz") != (size_t)-1) { /* skipped */ } // correct, and gives the index
```

### 3. `printf("%s", dict_value)` is rejected or unsafe
```c
dict cfg = { "host": "localhost", "timeout": 30 };
printf("%s\n", cfg.host);            // compile error (dict is non-pointer)
printf("%s\n", (char*)cfg.timeout);  // compiles, segfaults — timeout is numeric
```
A dict dot/subscript yields a tagged `dict` value; casting a *numeric* leaf to
`char*` and printing it dereferences garbage.

**Workaround:** stringify with `json()`, or cast only a leaf you know is a string;
read numeric leaves with `(int)`/`(double)`:
```c
printf("%s\n", (char*)json(cfg));   // {"host":"localhost","timeout":30}
printf("%s\n", (char*)cfg.host);    // "localhost" — safe, host really is a string
int t = (int)cfg.timeout;           // 30 — read the numeric leaf as a scalar
```
For a value whose shape you don't know ahead of time, check the runtime tag
first instead of guessing — see gotcha #4.

### 4. (GUARDED) Don't `#include "dict.h"` from user code
`dict.h` is the compiler/runtime's own implementation (full `DictValue` struct,
JSON parser, BSON codec) — not a user-facing API. Casting a `dict` value to
`DictValue*` and reading a field directly looks plausible but is wrong: every
`dict`→pointer cast in `.cy` code unwraps to the union payload (the scalar at
offset 8), so `((DictValue*)v)->type` reads payload bytes, not the real tag.

`dict.h` now guards itself: it only compiles when `DICT_CLASSYC_INTERNAL` is
defined first (the compiler's own C sources define it before including), so a
plain `.cy`-side include fails with one clear message instead of a wall of
confusing ownership-checker findings against the runtime's own internals:
```c
#include "dict.h"
int main() { return 0; }
```
```
include/dict.h:1350:2: error -- #error "dict.h is ClassyC's internal runtime
header, not for .cy user code; #include \"dict_types.h\" and use d.type()
instead (see cy-validate/SHORTCOMINGS.md)"
```

**Workaround:** include `dict_types.h` instead — it exports just the
`DictType` enum for use with the `d.type()` builtin:
```c
#include "dict_types.h"
dict cfg = { "host": "localhost", "timeout": 30 };
switch (cfg.host.type()) {
    case DICT_STRING: printf("host: %s\n", (char*)cfg.host); break;
    default: break;
}
switch (cfg.timeout.type()) {
    case DICT_INT64:  printf("timeout: %d\n", (int)cfg.timeout); break;
    case DICT_NUMBER: printf("timeout: %f\n", (double)cfg.timeout); break;
    default: break;
}
```
(If you truly need the runtime internals — e.g. hand-rolling a serializer —
`#define DICT_CLASSYC_INTERNAL` before the `#include`, plus `-fno-ownership`
for the checker findings against `dict.h`'s own code; you're on your own for
safety at that point.)

### 5. `+` concat needs a `String`-typed left operand
`"tmp" + i` is C pointer arithmetic (`char* + int`), not concatenation:
```c
int i = 2;
char *bad = "hello" + i;             // pointer arithmetic -> "llo"
printf("%s\n", bad);

String good1 = (String)"hello" + i;  // forces concatenation -> "hello2"
String base  = "hello";
String good2 = base + i;             // base is already String -> "hello2"
```

### 6. `dict` array literals work in an initializer, not in a bare assignment
```c
dict d = { "tags": ["fast", "safe"] };   // works
d.tags = ["fast", "safe"];               // syntax error
```
`[e1, e2, …]` is only recognized inside `P(initializer)`; an assignment
expression never reaches that parse path.

**Workaround:** build the array into the initializer, or go through JSON:
```c
dict d = json("{\"tags\":[\"fast\",\"safe\"]}");
```

### 7. `List<T>.Map` is same-type only (`T → T`)
`List<T>* Map(T(*fn)(T))` chains with `Filter`/`ForEach` but can't change the
element type (`nums.Map((int x) => f"{x}")` to get a `List<String>*` from a
`List<int>*` does not compile).

**Workaround:** use the lowercase seq methods over a C array/slice instead —
they allow a type change through `.map()`:
```c
int arr[] = {1, 2, 3, 4};
List<String> *strs = arr.filter((int x) => x > 1)
                         .map((int x) => f"n{x}")
                         .ToList();
for (auto s in strs) printf("%s\n", (char*)s);   // n2 / n3 / n4
```

### 8. Typed JSON binding doesn't fill `Map<K,V>*` fields
```c
class Config { Map<String,int> *scores; };
Config c = (Config) d;   // error: dict->collection bind: '...' has no Add(T) method
```
Scalars, `String`, nested class/struct, and any `Add(T)`-protocol collection
(`List<T>*`, including pointer-to-class elements) bind automatically; `Map<K,V>*`
needs `set(K,V)` dispatch that isn't implemented yet. This fails loudly at
compile time — no silent corruption.

**Workaround:** walk the dict object yourself and populate the `Map`:
```c
#include "map.h"
dict d = json("{\"scores\":{\"alice\":90,\"bob\":75}}");
dict scores = d.scores;

auto m = Map<String, int>();
for (auto key, val in scores)      // key is char*, val is dict
    m[(String)key] = (int)val;

printf("alice=%d bob=%d\n", m["alice"], m["bob"]);
```
See `val-024-json-binding-collections.cy`.

### 9. What still doesn't run across a `throw`: RAII stack dtors, non-`delete` defers, non-class deletes
A `throw` lowers to `cy_exc_throw()` + `longjmp` straight to the enclosing
`try`'s `setjmp` point, bypassing every *syntactic* exit point
(`return`/`break`/`continue`/fall-through) where cleanup code is normally
emitted. Three of the four cleanup mechanisms are now covered across that
jump — the String and `Any<I>` arenas (banked marks), explicit
`defer delete <class-ptr>;`, and `owned` class bindings (a runtime shadow
stack of cleanup thunks, `cy__defer_stack` in `include/cyexc.h`: registration
pushes `(thunk, ptr)`, normal exits discard as they replay, the exception-
dispatch path invokes everything pushed since the catching try's entry —
works across any number of unwound call frames):
```c
try {
    auto x = new Box(1);
    defer delete x;                       // now runs across the throw
    owned auto b = new Box(2);            // so does this
    throw new RuntimeException("oops");
} catch (Exception e) { /* ~Box ran for both */ }
```
Regression test: `cy-validate/val-062-defer-throw.cy`.

**Still open:**

- **RAII stack-object destructors** — `Point q = Point(1, 2);` inside a try
  body (or an unwound frame) still never runs `~Point` on the exception path.
  The shadow stack captures its argument by value at registration; a captured
  *stack address* is a dead-frame pointer once `longjmp` has unwound past it,
  so running the destructor through it would corrupt rather than clean up.
  This one genuinely needs real stack unwinding.
- **Arbitrary `defer` bodies** — only `defer delete <class-ptr-expr>;` is
  shadow-registered. `defer fclose(f);`, `defer free(p);`, `delete` of a
  non-class pointer, etc. are still skipped across a throw.
- **The deferred pointer is captured at registration** (Go-style), not read
  back at scope exit. Reassigning the variable between the `defer` and the
  `throw` cleans up the *registered* value:
  ```c
  Box *x = new Box(1);
  defer delete x;
  x = new Box(2);      // normal exit deletes Box(2); a throw deletes Box(1)
  ```
- **`owned` + `move` + a later `throw` can double-free**: the shadow entry
  holds the pre-`move` pointer, and the moved-to owner releases it too. Don't
  mix `move` with code that can throw into an enclosing try.
- **An `owned` binding declared after a try/catch in the same function** is
  a separate, pre-existing ownership-pass bug (marked `Unowned`, leaks even
  without a throw) — see `bugs/013-owned-after-try.cy`.

**Workaround (for everything still open):** clean up explicitly inside the
`catch` (which *does* run normally) instead of relying on `defer`/`owned`
/RAII for anything allocated before a possible `throw`:
```c
Box *x = new Box(1);
try {
    throw new RuntimeException("oops");
} catch (Exception e) {
    printf("caught: %s\n", (char*)e.Message);
    delete x;      // manual cleanup here runs correctly
}
```
See `DOC/FOOTGUNS_AND_IMPROVEMENTS.md` for the fuller writeup.

### 10. Where class values still aren't destroyed
Class values are values now (see "Copying class values" in README.md), but
a few places still don't clean up:
- A call result used in a `while` / `for` / `do` condition
  (`while (make ().Age > 3)`) leaks what it owns. Put it in a local
  first. (An `if` condition is fine.)
- `move` out of a field or through a pointer (`move obj.Port`) zeroes
  it, and its destructor still runs on the zeroed fields later. (A local
  that was moved from is skipped.) Write destructors that do nothing for
  a zeroed object.
- In a function with `goto`, a label or `try`, or in a template, copies
  are never turned into moves and use after `move` isn't reported.
- Copying a for-in variable or a `(T) { ... }` literal is never turned
  into a move (`-Wcopy` reports it); write `move x` for the variable.
- A by-value parameter the function calls a method on is copied on
  entry, even when the method only reads. Take a pointer parameter if
  `-Wcopy` shows it matters.
- A class named with one letter that generics use as a type parameter
  (`T`, `U`, `K`, `V`, `G`) can't be a type argument (`List<T>` with
  `class T`): the parser can't tell it from the parameter. The error
  says to rename it; other one-letter names work.
- A store through a pointer or an index (`*p = v;`, `arr[i] = v;`) copies
  `v` but doesn't destroy the value that was there.
- Neither runs across a `throw`, as with the RAII destructors in gotcha 9.

### 11. A String is not a `char *` you can `free ()`
Strings are reference counted (README.md, "Memory"): each has a header
before its bytes. A `char *` or `char` array becomes a String by a copy,
so a String never aliases a C buffer, and `free ()` on a String (or on
a buffer you stored as one) is an error:
```c
unowned String text = f->read_all ();   // a copy of the malloc'd buffer...
free (text);                            // ...so this frees the wrong pointer
char *text = f->read_all ();            // right: keep it a char *
free (text);
```
To hand C code a buffer it frees, `strdup ((char *) s)`. A `.detach ()`ed
String is released with `c2m_str_drop (s)`, not `free`.
`examples/classy-file.cy`, `val-076-string-refcount.cy`.

---

## Fixed

Each item below used to be broken; it isn't anymore. One line + the
regression test that proves it — see git history / `src/classyc.c` if you
need the "why."

- **midopt kept a range through a conversion that changes it.** `signed
  char c = 200` holds -56 and `unsigned char u = 260` holds 4, but midopt
  kept [200,200] and [260,260] and dropped the bounds checks those proved.
  A range now survives an assignment or initializer only when it fits the
  variable's type. `val-087-midopt-convert.cy`.
- **midopt kept facts about globals, statics and volatiles.** `idx = 0;
  bump (); arr[idx]` kept `idx == 0` after `bump` set it to 100, and a
  volatile read after `setjmp` returned again kept its value from before
  the first return; both dropped the bounds check. Variables a call or a
  longjmp can change now carry no facts. `val-086-midopt-untracked.cy`.
- **midopt walked both arms of `?:`, all of `??`, and a statement
  expression as straight-line code.** `x < y ? x++ : y++` counted both
  increments, `p ?? (k = 0, q)` always set `k`, and an `if` inside
  `({ ... })` always ran; each claimed a value the variable didn't have
  and dropped a bounds check. The arms of `?:` now each start from their
  side of the condition (so `q?.x` on a null `q` is no longer a "definite
  null dereference"). `val-085-midopt-arms.cy`.
- **midopt bounded `j` by the smallest `i` under `i > j`.** The true side of
  `i > j` (or `j < i`) proves only `j <= max(i) - 1`; with `i` in [0,3]
  midopt claimed `j <= -1`, so `100 / (j - 1)` lost its division check and
  `j == 1` died with SIGFPE instead of throwing.
  `val-084-midopt-relational.cy`.
- **midopt forgot every range at the end of any loop, and lost facts a
  loop never disturbed.** A loop body now starts from a fixpoint of the
  loop head (joining `continue` and the bottom of the body), and the exit
  keeps whatever the loop doesn't write: `k = 0; while (...) g++;
  a[k - 1]` is reported, and `buf = tmp` after `if (!tmp) break;` keeps
  `buf` non-null. `cy-validate/diag/midopt-loops.c` (`run-diag.sh`).
- **midopt removed null and bounds checks on paths it never looked at.**
  It walked a function in source order, so `case 2:` saw `case 1:`'s
  assignment, a goto label saw only the fall-through, and a `catch` saw
  the end of the `try` body rather than the throw. A local written
  through a pointer (`int *pj = &j; *pj = 100; a[j]`) kept its old range.
  Each lost a check it needed: a segfault, or a silent write out of
  bounds. `val-083-midopt-sound.cy`.
- **midopt kept pre-loop facts through a loop, and removed a null check
  it shouldn't have.** `p = &n; for (...) { p->v; p = NULL; }` segfaulted on
  the second iteration instead of throwing. The same stale facts gave
  false "definite" null and out-of-bounds diagnostics
  (`prev->next` in a list-linking loop, `a[i - 1]`), and `offsetof`'s
  `&((T *) 0)->f` was a "definite null dereference". `val-082-loop-facts.cy`.
- **Plain C drew hundreds of false "use of uninitialized value" warnings.**
  A loop's back edge met as uninitialized on the first pass, so a local
  assigned before a loop was "possibly uninitialized" inside it. `f (&p)`
  counted as reading `p`, and so did `sizeof (*p)`. SQLite drew 1,325, now
  8 (real path-correlated maybes). `cy-validate/diag/da-uninit.c`
  (`run-diag.sh`).
- **A local accessed through a pointer of another type aborted the
  aarch64 back end, and `-O3` miscompiled a local whose address escaped.**
  `uint32_t *ix = (uint32_t *) &x;` on a float `x` made the generator put
  an integer AND on a float register (libvorbis's unitnorm). At `-O3` an
  escaping local was kept in a register, and oggenc wrote a wrong
  stream serial. Fixed in `ext/mir`. `val-081-type-pun-local.cy`;
  oggenc's output is byte-identical to gcc's at `-O0` through `-O3`.
- **Plain C `clear (p); free (p);` and `memset (p, 0, n); free (p);`
  were "double-free risk" errors.** `memset`, `memcpy`, `strcpy` and the
  like weren't known to keep no reference to their pointer. A function
  whose only use of a parameter sat under `if (p)` wasn't summarized as
  borrowing it. A call through a prototype declared before the
  definition found no summary at all. libvorbis and libogg (oggenc) hit
  all three. `val-080-c-free-patterns.cy`.
- **A trailing array bounded by a `short` or `char` count failed to
  load: "wrong type for var D_5: got 'i16'".** The bounds check loaded
  the count into a 16-bit temp, which came out named as a long double
  register. SQLite's structs have this shape. `val-079-narrow-fam-bound.cy`.
- **Under `-ei` an exception rethrown from an unmatched inner `catch` was
  never caught.** The interpreter kept one resume point per function for
  `setjmp`, so with a `try` nested in a `try` a longjmp to the outer
  buffer resumed at the inner one. val-010 and val-062 failed under `-ei`.
  Fixed in `ext/mir`. `val-078-setjmp-volatile.cy`, `sketch/ei-exc/`.
- **A `volatile` local lost its value across a plain C `longjmp`.**
  `volatile int v = 0; if (setjmp (j) == 0) { v = 5; longjmp (j, 1); }`
  left `v` at 0: the variable was a MIR register, and the longjmp put it
  back to its value at the setjmp. A `volatile` scalar now always gets a
  stack slot. Functions with a `try` already did this for every scalar.
  `val-078-setjmp-volatile.cy`.
- **Threaded programs crashed under `-ei` and `-el`.** The interpreter
  shared its call buffers across threads and built a function's code on
  first call without a lock. Lazy generation ran the one code generator
  on any thread. On Linux/aarch64, writing code took execute permission
  off the page that other threads were running. All three are fixed in
  `ext/mir`. `sketch/ei-threads/stress.sh` (val-076, val-054 and val-055
  plus a plain C repro, in both modes).
- **JIT code and the runtime used different allocators when `malloc`
  was replaced.** The JIT's import resolver took `malloc`/`free` straight
  from a dlopen'd libc, while the runtime compiled into classyc used
  whatever allocator the process had. With tcmalloc or jemalloc
  `LD_PRELOAD`ed, deleting an `Any<I>*` handle crashed (val-012/013/014,
  059-062) and so did val-076. Under AddressSanitizer the same thing showed
  as "free on address which was not malloc()-ed", and threads JIT code
  started were invisible to it. The resolvers now hand JIT code the host's
  `malloc`, `calloc`, `realloc`, `free`, `posix_memalign` and
  `pthread_create`. `sketch/any-free/preload.sh` (all of validate under
  both allocators).
- **`__func__`, `__FUNCTION__` and `__PRETTY_FUNCTION__` printed garbage.**
  The lexer cleared every identifier's string length (a workaround for
  an old crash, since gone), so the hidden `static const char __func__[]`
  was sized 0 and printing it showed the bytes after it.
  `val-077-func-name.cy`.
- **Strings shared across threads were corrupted, and a String read
  from a collection died with its slot.** Four threads reading one
  `List<String>` saw thousands of bad reads; `String s = xs.Get (0);
  xs.RemoveAt (0);` left `s` dangling; a long-running JSON service grew
  to 3.2 GB. Strings are now reference counted with atomic counts, and a
  collection read takes its own reference (README-OOP 6d).
  `val-076-string-refcount.cy`, `sketch/bench-str/` (t1 threads, soak: 19
  MB flat over 3M requests).
- **Closure and Event environments were freed as if malloc'd when they
  weren't.** AddressSanitizer reported "attempting free on address which
  was not malloc()-ed" thousands of times in `val-064`, `val-065` and
  `val-073`. Environments are now headed String blocks, allocated and
  released by the String runtime.
- **A String global assigned in a loop kept every iteration's Strings
  until the function returned.** `for (...) { g = (String) "k" + i; }`
  disabled per-iteration release (1.8 MB over 20,000 rounds). A global
  holds its own reference now, so it no longer pins the iteration.
  `val-076-string-refcount.cy` ("no leaks").

- **A class temporary in an `if` condition leaked.** `if (make ().Age >
  3)` never destroyed what `make ()` returned. It is now destroyed at the
  start of either branch. `val-073-value-semantics.cy`.
- **`f (move x)` leaked x's Strings.** For a class with String fields a
  by-value parameter is a borrow (the callee copies what it keeps), but
  `move x` zeroed x and left the moved value to nobody. It is now
  destroyed after the call (`xs.Add (move a)`, `m[k] = move c`).
  `val-073-value-semantics.cy`.
- **`m[k] = v` leaked a class value with String fields.** The store is a
  call to `Set (k, v)`, which copies what it keeps, but v was also copied
  (or moved) into an owned temporary nobody destroyed: one copy of every
  String field leaked per store. v is now passed like any `Set` argument.
  `val-073-value-semantics.cy`.
- **A String read from a dict dangled after the dict was deleted.**
  `String s = d["name"]` (also an argument or a return) pointed into the
  dict's own buffer, so a String kept in a List, or past `delete d`, read
  freed memory. It is now an arena copy. `val-027-dict-string-ownership.cy`
  (5).
- **`x is I` / `x as I` with an interface didn't work.** Now `as I` gives
  a `Ref<I>` (empty when x isn't one) that calls the object's own (most
  derived) methods, and `if (x is I v)` binds it. `val-067-devirt.cy`,
  `sketch/oop-3c-typetests-errors.cy`, `cy-testhard/cy-155.cy`.
- **`?:` between bound methods didn't convert to a Func.** `Func<int()> f
  = c ? obj.Get : obj.K;` was "function does not match": only a whole
  initializer was converted. Each arm is now. `val-063-func-values.cy`.
- **`if (x is C v)` didn't parse.** The tour's test-and-bind form gave
  "syntax error on identifier 'v'". It now declares `C *v` around the
  if / while; elsewhere it's an error.
  `val-067-devirt.cy`, `cy-testhard/cy-155.cy`.
- **`abstract class` and `sealed class` didn't parse.** README-OOP's
  tour used both; the parser stopped with "syntax error on { (expected
  '{')". Now an abstract class can't be instantiated and a sealed one
  can't be derived from. `val-067-devirt.cy`,
  `sketch/oop-3b-virtual-errors.cy`, `cy-testhard/cy-146.cy`, `cy-148.cy`.
- **`?:` couldn't pick class values or a String and a literal.** `c ? a :
  b` with class values, `c ? s : "lit"`, and `c ? a : move b` were
  rejected. They work now: a variable arm is copied, a temporary arm
  moved, and a result nobody keeps (`(c ? a : f ()).x`, an argument) is
  destroyed after the statement. `val-073-value-semantics.cy`,
  `cy-testhard/cy-138.cy`, `cy-177.cy`.
- **Assigning a loop-local String leaked every iteration.** `String s;
  s = f (i);` in a loop body turned off the loop's per-iteration arena
  release (any String assignment did, in case it escaped), so each
  iteration's String lived until the function returned. Now only
  assigning a variable declared outside the loop does.
  `val-019-loop-arena.cy` (d).
- **A method couldn't take its own class by value.** `Vec Add (Vec o)`
  inside `Vec` was "incomplete parameter type" (the class isn't
  finished while its methods are checked); returning `Vec` already
  worked. `val-073-value-semantics.cy`, `cy-testhard/cy-182.cy`.
- **Four nested generics didn't parse.** `Box<Box<Box<Box<int>>>>` gave
  "expected '>'": a list closed by an inner `>>` checked for its own
  `>` before using the pending half, so with two `>>` tokens the count
  came out wrong. `cy-testhard/cy-171.cy`.
- **A one-letter class name broke generics.** `List<P>` with `class P`
  failed ("implicit declaration of __generic_List_P"): every single
  capital letter was taken for an open type parameter. Now a declared
  class works unless generics use that letter as a parameter name, and
  that case gets an error that says so. `cy-testhard/cy-145.cy`.
- **A property and a field (or method) of the same name were accepted.**
  `int X; int X { get {...} }` compiled, and `x.X` silently read the
  field. Now an error. `sketch/oop-5b-properties-errors.cy`.
- **`Set.Remove` could lose an element's slot.** Swap-remove copied the
  last element into the hole, then looked it up by key -- and found the
  hole first, so the survivor's real slot kept pointing past the end; a
  removed key could reappear and be added twice. It also never destroyed
  what it removed, and a table full of tombstones doubled forever (Map
  too). `val-008-set.cy`, `cy-testhard/cy-161.cy`.
- **A value whose address a call kept could be moved.** `poke (&x);
  P y = x;` (and `Func f = x.Method; P y = x;`) turned the copy into a
  move, since any `&x` passed first to a call counted as a method's
  `this`, so the kept pointer shared y's Strings. Now only the `this`
  the compiler passes for `x.Method ()` (and a Func field store) is a
  borrow; every `&x` the program writes stops the move.
  `val-074-last-use-moves.cy`, `sketch/oop-addr-escape.cy`.
- **A moved-from local still ran its destructor, and every copy was
  deep.** `Handle b = move a;` ran `~Handle` for `a` on zeroed fields;
  `P b = a;` copied `a`'s Strings even when `a` was never used again.
  Now a moved-from local is skipped (drop flag), a copy from a dead local
  is a move, and using a value after `move` is an error.
  `val-074-last-use-moves.cy`, `sketch/oop-moves-errors.cy`.
- **Copying a class value shared its Strings, and stack values leaked.**
  `P b = a;` copied bytes, so `a` and `b` shared String buffers (changing
  one through a field reassignment freed the other's); a class value on the
  stack never freed its String fields or ran its class fields' destructors
  (a `List<int>` field leaked); a value initialized from a call never ran
  its destructor; call results nobody kept leaked. Now copies are deep,
  every class value is destroyed at scope exit, returns move, parameters
  are borrowed, temporaries die at the end of their statement, and classes
  that can't be copied safely are move-only.
  `val-073-value-semantics.cy`.
- **Generic methods were second-class.** A bare member name in one was
  "undeclared" (only `this.x` worked); `T Pick<T> (...)` inside a class
  broke the whole class ("'class' is a reserved keyword"); a generic
  method of a non-generic class was "not found"; a static one had "no
  static method"; one declared in a base class had "no member"; a bare
  recursive call was an unresolved import; `xs.Count ()` inside a method
  named `Count<T>` called the method itself; `T` wasn't inferred from a
  `List<T>` argument.
  `val-072-generic-methods.cy`.
- **At -O3 (the AOT default), locals read in a `catch` could be stale or
  garbage.** MIR-gen's GVN kept the value of a stack slot whose address
  never escapes in a register across calls, including `_setjmp`, so after
  a throw the catch block saw the register, not the memory the try body
  had updated (`caught++` in ten catches printed 1990092177). A function
  that calls `setjmp` / `_setjmp` / `sigsetjmp` now counts its frame as
  escaped (ext/mir `compute_full_escape`). Covers plain C `setjmp` code
  too. `val-071-reflect.cy` (under AOT).
- **Class field initializers were ignored** (`int Lim = 100;` read 0
  after `new`, a constructor call or a plain declaration; only arrays of
  class values used them), and a String field initializer crashed (the
  literal was stored as if owned). They now run in every constructor
  before its body, once per object. `val-068-properties.cy`.
- **Generic functions inferred `String` for any pointer argument** (a
  `Dog*` gave `T = String`) and couldn't infer `T` from a `T *x`
  parameter; generic methods only inferred from a function-pointer
  argument. `val-070-generic-constraints.cy`.
- **`delete` didn't destroy by-value class fields**: a `List<T>` field
  leaked its buffer, a field's `~T ()` never ran. `val-069-class-values.cy`.
- **`C c = C ();` failed for a class with no constructor** (`__ctor_C`
  undeclared); every class now has an implicit `C ()`, as in C#.
  `val-069-class-values.cy`.
- **Direct method calls were never MIR-inlined**, even when midopt marked
  the method; only plain function calls were. `cy-bench/bench-oop-properties.cy`.

- **A String read from a field, or stored in a global, dangled** (were
  gotchas 10 and 11) — `String from = obj.Field;` shared the field's
  buffer, which the next `obj.Field = ...` freed; a global assigned a
  String built in a function kept pointing into that function's released
  arena. Now a local initialized / assigned from a field or global, and a
  String returned from one, is a copy (`s.clone ()`), and a String global
  keeps a private copy of each stored value. `val-066-string-copy-on-read.cy`.
- **`obj.Method (...) as C` reported "too many arguments"** — the type
  test checked a shallow copy of its operand, which shares the call's
  argument list, so the method call was rewritten twice. Now a deep copy.
  `examples/classy-oop-events.cy`.
- **False use-after-free in a loop that deletes what it takes from a
  collection** — `while (...) { J *j = q.Pop (); ...; delete j; }`: the
  next iteration's declaration did not clear last iteration's "released".
  `examples/classy-oop-funcs.cy`.
- **`defer` in a function returning `double` / `float`** — the return value
  was saved with an integer move (MIR verifier error). `force_reg` now
  moves by type. `examples/classy-oop-funcs.cy`.
- **A closure calling the function that contains it** (no prototype) —
  the closure is emitted first, and the call had no MIR item to refer to;
  gen now creates a forward item. `examples/classy-oop-funcs.cy`.
- **Stack overflow in long loops passing or returning class values** —
  every call returning a class by value (`P q = make(i);`, also each
  Func conversion) took a fresh `alloca` for its result, so a loop of a few
  million iterations overflowed the stack. The temporary is now a frame
  slot per call site. Separately, MIR's inliner copied a by-value struct
  argument into an `alloca` at the call site without a BSTART/BEND around
  the inlined body (any `-O2` call of a small function taking a struct,
  in a loop, plain C included); fixed in `ext/mir/mir.c`.
  `val-065-events.cy` (section 5).
- **False "leak" warning after a lambda argument** — a lambda passed as an
  argument (`call((int x) => x + 1, 1)`, `new C(..., x => ...)`) made the
  ownership pass read the lambda's own `return` as the enclosing function's,
  so every live `new` binding was reported as leaked there. Lambda bodies
  are now skipped (they are analyzed as their own functions).
  `val-063-func-values.cy`.
- **Cross-function String arena reclamation** — a helper returning `String`
  (incl. `json()`, `list->join()`) used to leave the caller's loop unbounded.
  Now automatic, layered with a per-iteration loop scope. `val-019-loop-arena.cy`.
- **Struct-hack / flexible-array-member OOB guard** — `T a[1]` trailing arrays
  on heap structs (SQLite's `ExprList` shape) used to over-trap the runtime
  OOB guard. Bound is now inferred from a sibling capacity field.
  `val-057-flex-array.cy`.
- **`#include "list.h"` / `"map.h"` / `"set.h"` needing `-I include`** —
  `classyc` now auto-discovers its own `include/` next to the binary.
- **`#include "dict.h"` from user code compiling into a wall of confusing
  ownership-checker errors** — `dict.h` now gates its whole body on
  `DICT_CLASSYC_INTERNAL` and fails with one clear message instead. See
  current gotcha #4 for the intended replacement (`dict_types.h` + `d.type()`).
- **`replace(needle, repl)` search-and-replace** — now an overload alongside
  the positional `replace(pos, len, repl)`. `val-015-string-literal-and-replace.cy`.
- **String methods on a string-literal receiver** — `"MiXeD".lower()` etc. now
  dispatch without a cast. `val-015-string-literal-and-replace.cy`.
- **Stack/value `List<T>` / `Set<T>` / `Map<K,V>`** — `auto xs = List<int>();`,
  move-only transfer, brace-init all work; heap `new` form still works too.
  `val-038`–`val-040`.
- **Stack class instances with constructor arguments** — `Point p = Point(1,2);`
  runs the ctor in place, `~Point()` at scope exit.
- **Array literals nested inside a dict initializer** — `{ "powers": [1,2,3] }`
  now parses and binds (bare assignment still doesn't — see gotcha #6).
- **`d.length()` / `d.count()`** — expose array length / pair count as methods
  (don't collide with real dict keys of the same name).
- **Deep dict-leaf access** — `d.items[0].value` stays a tagged `DictValue*`
  instead of silently unwrapping (which used to segfault on a bare read);
  cast explicitly to read a scalar.
- **`for-in` over a dict array** — dispatches correctly on the runtime
  `DictType` tag for both single- and two-variable forms. `val-004-dict-arrays.cy`.
- **Typed JSON binding into `List<ClassPtr>*`** (e.g. `List<User*>*`) — used to
  compile silently and hand back corrupted element pointers that crashed on
  first use (`scalar_type_p()` swallowed the pointer-to-class case before it
  reached dedicated handling). Now allocates and binds real objects, including
  through nested by-value members. `val-058-json-bind-list-classptr.cy`.
- **Returning an `Any<I>*` handle from a function** — used to be a
  use-after-free (arena released the handle before the caller read it). Now
  detached from the arena before release, so the caller owns it.
  `val-013-any-edge.cy`, `val-014-any-return-mem.cy`.
- **`Any<I>*` handles retained in a collection** — a collection returned from
  a function, or built by adding a freshly-erased handle inside a loop, used
  to have its elements freed by the (per-iteration or function-level) object
  arena while the collection still held them — a use-after-free needing no
  `return` at all to trigger. `subtree_retains_object_in_collection_p` now
  detects a handle passed into a generic collection's method call and
  disables automatic reclamation for that scope; such a collection needs
  `.owns()` / `.ownsValues()` (or manual per-element `delete`) like any other
  pointer collection. `val-059-any-collection-escape.cy`. (Uncovered a
  separate atexit-sweep crash in the process, since fixed — see the
  "leaked `Any<I>*` handle crashes at process exit" entry below.)
- **Erasing the same class to two different interfaces** — used to abort MIR
  generation with a duplicate-thunk redeclaration. Thunk definitions are now
  deduplicated per class, with forward declarations for later erasures.
  `val-013-any-edge.cy`.
- **String / `Any<I>*` arena cleanup skipped by `throw`** — see gotcha #9:
  a `try` block now banks its String/object arena marks into `cy_exc`'s own
  frame stack at entry and releases back to them on the exception-dispatch
  path, so heap Strings and `Any<I>*` handles allocated before a caught
  `throw` are correctly freed instead of leaked.
- **Explicit `defer delete` / `owned` cleanup skipped by `throw`** — a
  runtime shadow stack of per-class cleanup thunks (`cy__defer_stack` in
  `include/cyexc.h`): `defer delete <class-ptr>;` and `owned` class bindings
  push `(thunk, ptr)` at registration (pointer captured by value), normal
  exits discard the entry as they replay the AST, and the exception-dispatch
  path invokes everything pushed since the catching try's entry — across any
  number of unwound call frames. `cy-validate/val-062-defer-throw.cy`.
  Remaining limits (RAII stack dtors, non-`delete` defer bodies, non-class
  deletes) are in gotcha #9.
- **A leaked `Any<I>*` handle crashed at process exit instead of just
  leaking** — the object arena's `atexit()` safety net (`c2m_obj_cleanup` in
  `include/cobjarena.h`) called each leaked handle's destructor thunk
  *after* `classyc-driver.c` had already unloaded the JIT-generated code
  (`MIR_gen_finish`/`MIR_finish` run before the real process `exit()` that
  triggers libc's `atexit` chain), so the call jumped into unmapped memory.
  The driver now calls `exit()` immediately after execution finishes, in all
  four exec modes (`-ei`/`-eg`/`-el`/`-eb`), while the generated code is
  still live. `val-061-atexit-leak-cleanup.cy`.
- **No compile-time signal for a pointer-collection missing `.owns()`** —
  `List<T*>`/`Set<T*>`/`Map<K,T*>` built up via `Add()`/`Set()` with fresh
  `new`/`any<I>()` elements used to compile silently with no ownership
  acknowledgment at all — exactly the shape that crashed
  `examples/test-any-arena.cy` and `examples/test-any-implicit.cy` at exit.
  `ownership.c` now warns when such a collection never calls
  `.owns()`/`.ownsValues()`/`.ownsKeys()` (chained or separate), and never
  has its elements deleted by hand either. `val-060-owns-warning.cy`.

---

## Also confirmed solid

Not shortcomings — spot-checks worth knowing hold up, mostly so you don't
have to wonder:

- `dict`: nested init, dot/subscript read-write, dynamic keys, `"k" in d`,
  `for (auto k[, v] in d)`, `json()` round-trip.
- Interface conformance checking is sound in both directions (`class C impl I`
  and `any<I>(new C(...))` both reject a class missing a method; a handle only
  exposes the interface surface, not the concrete class's extra methods).
- Non-trivial erased dispatch through `Any<I>*` — non-`void` returns, methods
  with arguments, mutation through the handle, passing/returning a handle,
  storing single handles in `List<Any<I>*>` / `Map<K, Any<I>*>`.
  `val-012-interfaces-any.cy`, `val-013-any-edge.cy`.
- Generic functions (`T Max<T>(T a, T b)`): call-site inference,
  multi-parameter templates, specialization cache. `val-023-generic-fns.cy`.
- The runtime stack trace on faults resolves source locations
  (`main() [file:line]`), not just addresses.
