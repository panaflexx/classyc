# 12 Memory and safety

There is no garbage collector. Memory is managed by a small set of
mechanisms, each covering one kind of thing. This page puts them side by
side; the details are in the chapters linked.

| what | who frees it | how you opt out | chapter |
|---|---|---|---|
| Strings | reference counts + the per-scope arena | — | [03](03-strings.md) |
| class values (stack, fields, elements) | scope exit / owner; copies, compiler moves, `move` | `move` | [05](05-classes.md) |
| collections held by value | scope exit | `move`, or hold a pointer | [04](04-collections.md) |
| objects a collection points to | a `List<owned T*>` / `Map<K, owned V*>` | a plain `List<T*>` | [04](04-collections.md) |
| `dict` trees | reference counts, like Strings (Python semantics) | — | [11](11-reflection-json.md) |
| `new` objects | their one owner: `delete`, `defer delete`, an `owned` binding or parameter, an owning collection | — | below |
| Func / Event environments | their owner, like Strings; they hold a reference to each captured dict | — | [09](09-funcs-events.md) |
| exception objects | the handler that catches them | `throw e;` / `Inner` hand them on | [08](08-exceptions.md) |
| `malloc` memory | you: `free` | — | below |

## The String arena

Every String made at run time is tracked. The compiler checkpoints at the
start of a function that allocates and at the top of each loop iteration,
and releases back to the checkpoint at the end / on `continue` / `break`.
A returned String passes to the caller; a stored one (field, global,
collection) holds its own reference, so the release doesn't free it.
There is no user API for the arena (gotcha 1).

A `dict` node carries the same header and is held the same way: by the
scope that made or read it, by a dict slot, a field, a global or a
collection element. A view (`dict t = cfg.tags;`) is one more reference,
so it stays valid after `cfg.tags = 5;` or `delete cfg;`.

A String or dict stored through a raw pointer (`*pp = s;`, a C struct
reached through a pointer) is a compile error: nothing would count that
reference. Keep it in a field, a local, a collection, or return it; a
hand-written container counts its elements with `__adopt` / `__destroy`
(see `include/list.h`).

## Who owns a `new` object

Every `new` object has one owner, and the code says which:

```c
void Show(Box *b) { ... }              // a plain parameter borrows
void Keep(owned Box *b) { ... }        // an owned parameter takes ownership
Box *b = new Box(1);
Show(b);                               // lent: b is still ours to delete
Keep(move b);                          // handed over: written `move`
```

- A plain parameter **borrows**: the callee may read the object, and
  deleting a borrowed parameter is a compile error.
- An `owned` parameter **takes** it. The caller must write `move x` (an
  error otherwise), and the callee must delete it, hand it on or store it
  (a leak warning otherwise, also at a `throw`).
- A function can't give away what it borrowed: `move p` of a plain
  parameter into an `owned` one is an error (the caller still owns it).
- After `move x` into an `owned` parameter, `x` is still readable (the new
  owner keeps the object alive) but no longer yours: deleting it is an
  error. A binding declared `owned` is nulled by the move instead. Where it
  *may* have been handed over (in one branch of an `if`, or in a loop), a
  later `delete` or `move` is a "double-free risk" warning.
- `move x` into a parameter that borrows is a leak warning: nothing takes
  the object.
- A `new` passed straight to a borrowing parameter, or used only as the
  receiver of a call (`new Q().Where(..).ToList()`), is a leak warning.
  Use a value (`Q(..).Where(..)`) or bind it.
- `s.Split(..)` and `arr.ToList()` return a heap list the caller deletes;
  the analyzer tracks them like `new`.
- Collections own their elements by type: `List<owned T*>`
  ([04](04-collections.md)).

C functions keep C's rules: memory from `malloc` / `strdup` passed to a
C function may be freed by it (the analyzer reads the callee's body). Passed
to a function whose body it can't see (`atoi`, `stat`, a library call), the
memory may have been kept: no leak is reported from there on, and freeing it
afterwards is fine.

## new / delete and the ownership analyzer

Between type checking and code generation, a flow analysis follows each
`new` / `malloc` binding. Snippets:
[`ownership.cy`](snippets/ownership.cy),
[`ownership-errors.cy`](snippets/ownership-errors.cy).

**Errors:** a double `free` / `delete` of the same variable, use of a
variable after it was freed, on a path the analyzer can see, and `delete` of
a `readonly` view.

**Warnings:** a leak (still owned at the end of the function and not
deleted, returned or stored), a "potential leak" (owned on some paths), a
`new` object lent to a call that doesn't take it, and a pointer collection
that holds new objects without owning them.

```c
owned auto x = new Box(2);     // released exactly once at the end of the scope
owned auto y = move x;         // ownership moves; x becomes a read-only view
auto view = readonly y;        // a borrowed view: can't release it
unowned Box *u = new Box(4);   // the analyzer ignores this binding
defer delete d;                // released at scope exit (and across a throw)
```

`delete p;` sets `p` to null, so a second `delete p;` does nothing.

`delete view` of a `readonly` view is a compile error ("`x` owns the object
and releases it"). After `delete p` (or `move p`) the variable is null: testing it (`p == 0`,
`!p`) is fine, and a dereference is a compile error.

**Aliases** are followed: `Box *b = a;` makes `b` a second name for the
object, so after `delete a` a use of `b`, or `delete b`, is an error, and
deleting through `b` releases `a`. The copy may go through casts, a `void *`
local, `k ? a : null`, or a function that only returns its argument, and
`b` may be declared outside a loop. Setting `b = null` or pointing it at
another object takes it out. Moving `a` into an `owned` parameter that the
callee always deletes (`take (move a)`) releases the other names too.

A field or global that holds the object is a second name too. That covers a
direct store (`c.Last = b;`, `g = b;`), and a call or constructor that keeps
a plain pointer argument (`c.Remember (b)` storing it in `c.Last`, also
through another method on `this`; `new View (b)`; `keep (b)` storing it in
a global). Reading it after `delete b` warns, and so does calling a method
that reads it (`c.Peek ()`). Assigning the field or the holding variable, or
a later call that may change the field, ends it.

Also followed: a closure that captured the object (`() => b.V`, captured by
value) used after the delete; an out parameter (`put (&b, a)` where `put`
does `*slot = b`); deleting the list an object was moved into
(`l.Add (move a); delete l;` leaves `a`'s other names dangling, unless
`Pop` / `TakeAt` took it back first); a copy of a field read after a method
deletes the field (`Box *b = o.Item; o.Reset ();`); and deleting a copy of
a borrowed parameter (`void *p = b; delete (Box *) p;` is the same error as
`delete b`). When the delete happened on only some paths, a later read
(through the same name or another) warns instead of erroring. A null check
or `p = NULL` after the release clears it: `if (p) free (p);`,
`free (p); p = NULL;` and `if (p) use (p); free (p);` are fine.

What it misses or gets wrong (all verified):

- **Untracked copies:** a pointer copied into an array slot, a whole
  struct copy, a collection (read back out of it), through an integer or
  `memcpy`, isn't followed; nor is an object deleted by a collection method
  (`Clear`, `RemoveAt`) or by a class's destructor. (Dicts need no tracking: they are reference counted.)
- The leak warning also fires for `new` inside a `try` whose constructor
  always throws, and for a pointer list whose elements you delete by hand.

`-fno-ownership` turns the checking off for fast compiles (a function with
hundreds of tracked objects compiles several times faster). Programs behave
the same: `owned` locals are still deleted at scope exit, a `move` into an
`owned` parameter still leaves the variable readable, and `-fobject-guards`
still places its checks. A program the checker would reject compiles, and
`-fauto-release` and `-fownership-report` do nothing.

Flags: `-fno-ownership` (no checking), `-fownership-report` (per-binding report),
`-fauto-release` (insert frees for definite leaks), `-fcheck-whole-allocs`
(several files as one unit).

## Checking for leaks at exit: CY_MEM_STATS

The run time counts live Strings, dict nodes and `new` objects. With
`CY_MEM_STATS` set, it reports what is still alive when the program exits
(after releasing what globals hold, and running the destructors of global
class values):

```
CY_MEM_STATS=1 ./bin/classyc -I include prog.cy -eg
mem: 0 strings, 0 dict nodes, 0 objects alive at exit
```

| value | report |
|---|---|
| `1` | the counts, always |
| `2` | the counts, then each live allocation: `live object from prog.cy:42 (main)` (a JIT run built with `-g` gives the line; an AOT binary prints the address), `live String (count 1): "text"` |
| `check` | nothing when everything was freed; otherwise the counts and exit status 70 |

A correct program prints `0 0 0`. It isn't checked when the program ends
with an unhandled exception. The test runners (`cy-validate/run-validate.sh`,
`bugs/run-bugs.sh`, `newdocs/check.sh`, `examples/run-examples.sh`) run
every program with `CY_MEM_STATS=check`, so a leak fails the suite; a
program that leaks on purpose says so with a `MEM-ALIVE: reason` comment.

## -fobject-guards

Opt-in run-time checks for `new` objects
([`object-guards.cy`](snippets/object-guards.cy)):

```
freed: RuntimeException: use-after-free        // object freed in another function, then used
slot delete: RuntimeException: double free of object
```

Only dereferences the analyzer marks as "maybe freed" are checked; a read
through an untracked copy (an array slot, a view) straight after `delete`
is not. `classyc-aot.sh` passes
`-fobject-guards` through to classyc ([01](01-tools.md)).

## Runtime guards and midopt

Null dereference, array / collection bounds, division by zero and invalid
shifts are checked at run time and throw ([08](08-exceptions.md)). midopt,
the mid-level optimizer, removes a check only where it has proved the
value safe, and warns when it proves the check *will* fail ("definite null
dereference", "definite out-of-bounds index"). `-fsafety-errors` makes
those definite findings errors. `-fmidopt-audit` re-checks every removed
check at run time (the test suite runs everything this way:
`cy-validate/run-audit.sh`).
