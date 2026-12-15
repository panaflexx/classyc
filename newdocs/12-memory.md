# 12 Memory and safety

There is no garbage collector. Memory is managed by a small set of
mechanisms, each covering one kind of thing. This page puts them side by
side; the details are in the chapters linked.

| what | who frees it | how you opt out | chapter |
|---|---|---|---|
| Strings | reference counts + the per-scope arena | `Detach()` / `c2m_str_drop` | [03](03-strings.md) |
| class values (stack, fields, elements) | scope exit / owner; copies, compiler moves, `move` | `move` | [05](05-classes.md) |
| collections held by value | scope exit | `move`, or hold a pointer | [04](04-collections.md) |
| objects a collection points to | the collection, after `Owns()` | don't call `Owns()` | [04](04-collections.md) |
| `dict` trees (brace literal, `json(text)`, `new dict(N)`) | you: `delete d` / `defer delete d` | — | [11](11-reflection-json.md) |
| `new` objects | you: `delete`, `defer delete`, or an `owned` binding | — | below |
| Func / Event environments | their owner, like Strings | — | [09](09-funcs-events.md) |
| exception objects | the handler that catches them | `throw e;` / `Inner` hand them on | [08](08-exceptions.md) |
| `malloc` memory | you: `free` | — | below |

## The String arena

Every String made at run time is tracked. The compiler checkpoints at the
start of a function that allocates and at the top of each loop iteration,
and releases back to the checkpoint at the end / on `continue` / `break`.
A returned String passes to the caller; a stored one (field, global,
collection) holds its own reference, so the release doesn't free it.
There is no user API for the arena (gotcha 1).

## new / delete and the ownership analyzer

Between type checking and code generation, a flow analysis follows each
`new` / `malloc` binding, and each `dict` local made by a brace literal,
`json(text)` or `new dict(N)`. Snippets:
[`ownership.cy`](snippets/ownership.cy),
[`ownership-errors.cy`](snippets/ownership-errors.cy).

**Errors:** a double `free` / `delete` of the same variable, use of a
variable after it was freed, on a path the analyzer can see, and `delete` of
a `readonly` view.

**Warnings:** a leak (still owned at the end of the function and not
deleted, returned or stored), a "potential leak" (owned on some paths), and
a pointer collection with no `Owns()`.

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

What it misses or gets wrong (all verified):

- **Aliases:** `Box *alias = a; delete a; alias.V` isn't reported. Dicts
  are the exception: `dict b = a;` and `dict t = cfg.tags;` are tracked as
  views of `cfg`'s tree ([11](11-reflection-json.md)). Deleting a view is an
  error, and so is using one after `delete cfg` or after a store replaced
  the value it points into. A replacement on only some paths, or through a
  non-constant key (`cfg[k] = x`), isn't reported.
- A dict a function returns (`dict m = make();`) isn't tracked; only the
  three forms above are.
- The leak warning also fires for `new` inside a `try` whose constructor
  always throws, and for a pointer list whose elements you delete by hand.

Flags: `-fno-ownership` (off), `-fownership-report` (per-binding report),
`-fauto-release` (insert frees for definite leaks), `-fcheck-whole-allocs`
(several files as one unit).

## -fobject-guards

Opt-in run-time checks for `new` objects
([`object-guards.cy`](snippets/object-guards.cy)):

```
freed: RuntimeException: use-after-free        // object freed in another function, then used
alias delete: RuntimeException: double free of object
```

Only dereferences the analyzer marks as "maybe freed" are checked; a read
through an alias straight after `delete` is not. `classyc-aot.sh` passes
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
