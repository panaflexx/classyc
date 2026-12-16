# ClassyC — Memory & Ownership Model

ClassyC manages memory **statically**, with a **small runtime** and **no garbage
collector**. Instead of a GC, it layers a few complementary, mostly-automatic
mechanisms on top of ordinary C11, and a compile-time analyzer that proves each
heap resource is released exactly once.

The guiding rule: **you opt into as much automation as you want.** Plain C11 and
raw pointers always work as an escape hatch; on top of that sit reference-counted
`String` and `dict`, owning collections, and finally a single-owner `owned` / `move`
/ `readonly` layer that behaves like C#/Java references — but checked at compile
time, freed deterministically, and with zero GC.

---

## The layers at a glance

| Layer | What it manages | How it frees | Opt-in? |
|---|---|---|---|
| **C11** | `malloc`/`free`, raw pointers | you call `free` | always available |
| **String arena** | heap `String`s (`+`, `substr`, helper results) | automatically at scope/loop exit | on by default for `String` |
| **Value-semantic String fields** | a `String` stored in a **class field** | with the object (destructor) | automatic for class fields |
| **dict** | `dict` trees | reference counted: when the last reference goes | automatic |
| **Collections** | `List`/`Map`/`Set` + their elements | `delete` (`List<owned T*>` also deletes its pointer elements) | explicit |
| **Objects** | `new T(...)` instances | `delete`, destructor cascade | explicit, or `owned` |
| **Managed ownership** | single-owner heap objects | auto at scope exit (no `defer delete`) | `owned` keyword |
| **Static analyzer** | proves the above is correct | reports leak / UAF / double-free | runs between check and gen |

---

## 1. Unmanaged C11 — the floor

Everything C does, ClassyC does. `malloc`/`free`, raw pointers, structs by
value. Nothing is automatic here, and nothing gets in your way:

```c
char *buf = malloc(256);
defer free(buf);            // optional: scope-bound cleanup
```

`unowned` opts a declaration *out* of every higher-level automation, handing
you full manual control:

```c
unowned Box* manual = new Box(99);   // the analyzer won't track or auto-free it
delete manual;                        // you own it; you delete it
```

---

## 2. Strings

A `String` is a heap, NUL-terminated, UTF-8 `char*`. There are **two** distinct
lifetime regimes for strings, and knowing which you're in is the key to the
whole model.

### 2a. The String arena (transient / local strings)

Every heap `String` produced by `+`, `.substr`, `.upper`, `.split`, `json(v)`,
`List<String>.join(...)`, or any helper that returns a `String` is **tracked in
a per-scope arena**. The compiler checkpoints at the start of each function (and
each loop iteration) and reclaims everything at scope exit. You write no cleanup:

```c
String greeting = "hi " + name;     // heap String, tracked
// ... used freely ...
// reclaimed automatically at function return — no free() needed
```

A `String` you `return` is automatically kept alive for the caller. An `atexit`
net guarantees a clean exit.

> **The `(String)` concat hint.** `"a" + i` is *pointer arithmetic* on a C
> string literal, not concatenation. To build a string from a literal + a value,
> hint the first operand: `(String)"a" + i`. Once one operand is `String`-typed
> (a variable, a field, a helper result), the rest of the `+` chain
> concatenates without further hints.
>
> ```c
> String s1 = name + " #" + i;        // name is String → concatenates
> String s2 = (String)"#" + i;        // literal start → needs the hint
> ```

### 2b. Value-semantic String fields (strings that live in objects)

A `String` stored in a **class field** outlives the scope that created it, so the
arena rule above doesn't apply. ClassyC gives class String fields **value
semantics**, like C# `string`:

- **Assignment shares.** `this.name = some_string` stores a reference the
  object owns. Strings are immutable and reference counted, so a shared
  String behaves exactly like a private copy, without copying the bytes.
- **The destructor releases it.** When the object is destroyed (`delete`,
  scope exit, owning collection, …), its String fields' references are
  released automatically; the bytes are freed with the last reference.

```c
class User {
    int    id;
    String name;     // owned by the object: copied in, freed on destruction
    String role;
    User(int id, String name, String role) {
        this.id = id;
        this.name = name;       // takes its own reference
        this.role = role;
    }
    ~User() { /* compiler also frees name & role here */ }
};

User* makeUser(int id, String first, String last) {
    // first + " " + last is a transient arena String; the User keeps a reference.
    return new User(id, first + " " + last, id == 1 ? "admin" : "viewer");
}
```

Because every holder (a scope, a field, a global, a collection slot) has its
own reference, this is safe across scopes, lists, threads and reassignment
with **no leaks and no GC** — strings live as long as their last holder.
Reassigning a field releases the old value:

```c
u->name = "renamed";            // old value released; a literal is static
u->name = u->name + " (v2)";    // self-derived reassign: the old one is released
```

Every String has a small header (its count) before its bytes. A string
literal used as a String is emitted with a static one, and a `char *` or
`char` array becomes a String by a copy (`String s = buf;`). So don't
`free ()` a String: give C code that frees a buffer `strdup ((char *) s)`.

### 2c. Manual escape / adopt

- **`detach <expr>`** removes a `String` (or pointer-to-class) from the current
  arena and yields the same value — now owned by whoever receives it (a C
  array of keys, another thread). Release a detached String with
  `c2m_str_drop (s)`, or let it live until exit. Passing a detached String to
  a ClassyC call, storing it in a field or global, or returning it warns: those
  take their own reference, so the detached one is never released.
- **`String.attach (p)`** adopts a malloc'd `char *` (from `strdup`, a C
  library) into the current arena as a String; `p` is not usable afterwards.
  The `attach <expr>` keyword is reserved (parses + type-checks today).

---

## 3. dict — JSON-like trees, reference counted

A `dict` is a heterogeneous, string-keyed tree. A `dict` value is a counted
reference to a node, with Python's semantics: nothing to free by hand, and
no view can dangle.

```c
dict cfg = { "host": "localhost", "tags": ["a", "b"] };   // the scope holds it
dict p = json(text);                 // so does a parse, or new dict(N)

dict tags = cfg.tags;                // another reference to the same array
cfg.tags = 5;                        // the slot lets go; tags keeps the array
dict same = cfg;                     // the same tree, not a copy
delete cfg;                          // unbinds cfg; same still holds the tree
```

Every node carries the same `{magic, count}` header a `String` has, so a dict
is held exactly like a `String` (section 1):

- the **scope** that made or read it holds a reference, released at scope or
  loop-iteration exit (a returned dict moves to the caller's scope);
- a dict **slot** holds a reference to its value: replacing or removing the
  key releases it, and a view of the old value keeps it alive;
- an object **field**, a **global** and a **collection** element
  (`List<dict>`, `Map<K, dict>`) hold their own reference, released with
  the object, on reassignment, or on removal;
- a dict stored through a raw pointer (`this.data[i] = d` in a hand-written
  container) takes a reference that is never released: a leak, never a
  dangling pointer. The library collections count properly.

When the count reaches zero the node is freed, and so is every child
nothing else references (iteratively: a deep tree can't overflow the stack).

`delete d;` on a local is optional: it unbinds `d` (it becomes null) and
frees the tree right away when nothing else holds it. On a field or global
it drops that reference. `delete d.key;` / `delete d["key"];` removes the
key. `delete` of any other dict expression (`delete list->Get(i);`) does
nothing and draws a warning. Reassigning a local (`d = json(next);`) also
frees the old tree when nothing else holds it, so a loop that reparses into
the same variable stays bounded.

`d["k"] = other;` stores a **copy** of `other` (so a tree can never contain
itself, and counting needs no cycle collector).

A program run with `CY_MEM_STATS=1` prints how many dict nodes are still
alive at exit: 0, except for trees a global holds.

> Note: a `String` read out of a dict (`String n = d["name"];`, a typed bind)
> is a copy, so it outlives the dict. A `char *` read keeps pointing into the
> dict's nodes.

---

## 4. Collections — explicit, `owned` in the type for elements

`new List<T>` / `Map<K,V>` / `Set<T>` are heap objects you own; pair them with
`defer delete` (or make the binding `owned`, see §6):

```c
List<int>* nums = new List<int>{ 1, 2, 3 };
defer delete nums;
```

For collections of **pointers**, ownership of the elements is part of the
type. `List<T*>` (and `Set<T*>`, `Map<K, V*>`) only points; `List<owned T*>`
(`Set<owned T*>`, `Map<K, owned V*>`, `Map<owned K*, V>`) owns its elements:
removing one deletes it, and `delete` destroys each element too:

```c
auto library = new List<owned Track*>();     // owns the Tracks
library->Add(new Track("Kashmir", 508));     // Add takes ownership
Track *t = new Track("Ramble On", 263);
library->Add(move t);                        // a named one is handed over with move
defer delete library;                        // frees the list AND every Track
```

- **One owner per object.** Make the owning collection `List<owned T*>`;
  functions that only read take the plain `List<T*>*` (an owning list
  converts to it). Views and transform results (`Filter`/`Slice`/`Copy`/…)
  are plain, non-owning lists.
- `Add` / `Insert` / `Set` of an owning collection are `owned` parameters
  (§6); `TakeAt(i)` and `Pop()` hand an element back to the caller.
- `.Owns()` / `.OwnsValues()` / `.OwnsKeys()`, the older run-time switch,
  still work but warn: ownership switched on at run time is invisible to the
  analyzer at the call sites.
- **By-value elements** (`List<Track>`, not `List<Track*>`) are destroyed
  automatically via the `__destroy` intrinsic — no `owned` needed. Their
  `String` fields are freed too (value semantics, §2b).

> Strings stored into a collection inside a loop are kept alive at function
> scope (the analyzer disables per-iteration arena release for that loop), so
> `for (...) names->Add(label(i));` is safe to read after the loop.

---

## 5. Objects — `new` / `delete` and destructor cascades

`new T(...)` allocates and runs the constructor; `delete p` runs the destructor
(if any) and frees. `delete` is **null-safe** (deleting `null` is a no-op).

Ownership inside an object tree lives in its destructors: each node deletes the
children it owns. An owning collection field makes that a one-liner:

```c
class Team {
    String name;                       // owned String field (value semantics)
    List<owned Employee*>* members;    // the Team owns its employees
    Team(String n) { this.name = n; this.members = new List<owned Employee*>(); }
    void Hire(owned Employee *e) { this.members->Add(move e); }
    ~Team() { delete this.members; }   // cascade: frees every Employee
};
```

Arena-managed `any<I>(...)` handles use the same scope-bound model as Strings; a
handle you `return` is detached to the caller.

---

## 6. The managed ownership layer — `owned` / `move` / `readonly`

This is the opt-in, GC-like layer for **single-owner** heap objects. It makes the
common cases automatic while staying static and deterministic.

### `owned` — single owner, auto-released

Mark a local binding `owned` and the compiler guarantees it is released
**exactly once** at the end of its scope — no `defer delete`, no manual cleanup:

```c
owned auto repo = new Repo();    // released at scope exit, automatically
owned auto users = new List<owned User*>();   // also frees its elements
```

The release runs through the same `defer` machinery, so it unwinds on every
`return` / `break` / `continue` path. A binding initialized by `move` is also
`owned` (ownership flowed in).

### `move` — transfer ownership (consuming)

`move x` transfers ownership out of `x` into the receiver. **`move` consumes its
source:** after `move x`, `x` is *dead* — any later use (read or write) is a
**compile-time error**. At runtime the source pointer is nulled, so the
single-owner cleanup never double-frees.

```c
owned auto u = new User(1, "Ada", "admin");
repo->add(move u);          // add (owned User *u): ownership u -> repo; u is now dead
// u->id  // <- compile error: use of moved value
```

To keep using the object, use the **new owner** (or take a `readonly` view
*before* moving). Conditional moves are handled correctly: on the path where you
didn't move, the binding is still cleaned up; on the path where you did, cleanup
is a no-op.

```c
Response* createUser(Repo* repo, int id, String name) {
    owned auto u = new User(id, name, "viewer");
    if (name.empty()) return new Response(400, "bad");  // u freed here
    repo->add(move u);                                   // u handed to repo
    return new Response(201, "ok");                      // u not freed (moved)
}
```

### Parameters — borrowed unless `owned`

What a call does with a pointer is what the callee's signature says; the
analyzer doesn't guess from the body:

```c
void Show(Box *b);              // borrows: may read b, may not delete it
void Keep(owned Box *b);        // takes ownership: deletes it or hands it on
Box *b = new Box(1);
Show(b);                        // lent; b is still the caller's to delete
Keep(move b);                   // handed over (plain `Keep(b)` is an error)
```

- `delete p` of a plain (borrowed) parameter is a compile error, and so is
  `move p` of one into an `owned` parameter (giving away a borrow).
- An `owned` parameter must be deleted, handed on or stored before the
  function returns or throws (a leak warning otherwise).
- Passing a named binding to an `owned` parameter needs `move`; a fresh
  value (`Keep(new Box(2))`, `Keep(make())`) needs nothing.
- After `move b` to an `owned` parameter, a plain pointer local stays
  **readable** — the new owner keeps the object alive — but is no longer the
  caller's: deleting it is an error. (An `owned` local is nulled and dead
  instead, as above.) This keeps the common "add it, keep using it" code
  working: `list.Add(move b); b.Name = ...;`.
- `move b` to a parameter that only borrows is a leak warning, and so is a
  `new` passed to one, or a `new` used only as a call's receiver
  (`new Q().Where(..).ToList()` — use a value, `Q().Where(..)`).
- Plain C memory (`malloc`, `strdup`, `fopen`) keeps C's rules: a C function
  that frees its parameter on every path is recognised from its body (also
  through a local copy: `T *p = (T *) param; free (p);`). Passed to a
  function whose body isn't visible, it is "lent": maybe kept, so no leak
  report, and a later `free` is fine; a second `free` is still an error.
- `goto` is followed to its label, so error paths (`goto err; ... err:
  free (p);`) are checked like any other.

### `readonly` — non-owning borrow

`readonly y` yields the same pointer value but confers **no ownership**. A view
never releases anything and may be held anywhere — a local, a global, or a field
— with the single rule that it must not outlive its owner.

```c
auto v = readonly repo->find(id);   // borrow; repo still owns and frees it
print(v->name);                     // reading through the view is fine
```

### Putting it together

```c
owned auto x = new Box(1);   // x is the single owner
auto y = move x;             // ownership x -> y; x is dead
auto z = readonly y;         // z borrows a non-owning view of y
print(y->v, z->v);           // read through the owner or the view
// at scope exit: y released once; x and z release nothing
```

---

## 7. The static ownership analyzer

Between the type checker and code generator, ClassyC runs a CFG-based forward
dataflow over every function. It tracks each owned resource through a lattice:

| State | Meaning |
|---|---|
| **Unowned** | holds a value it does not own |
| **Owned** | owns a resource; must be released once |
| **Detached** | ownership transferred out (`detach`, return, store) |
| **Released** | explicitly released; further use is use-after-free |
| **MaybeOwned** | join-point conflict (owned on some paths, gone on others) |
| **MaybeFreed** | MaybeOwned whose other paths released it; a use warns |
| **Lent** | owned, but passed to a C function whose body isn't visible: maybe kept (no leak report), still freeable |
| **Moved** | consumed by `move`; the binding is dead — any use is an error |

A null check narrows: on the null side the binding holds nothing (Unowned),
so `if (p) use (p); free (p);` is fine, and `free (p); p = NULL;` empties it.

Tracked acquisitions include `malloc`/`calloc`/`realloc`/`strdup`/`strndup`,
ClassyC `new T(...)`, `owned` bindings, and `move` targets. The analyzer emits:

- `warning: leak` — still Owned at a function exit, never released/returned/stored
- `warning: potential leak` — MaybeOwned on some path
- `error: use-after-free` — used after Released
- `warning: use after free` — used when Released on some paths (MaybeFreed)
- `error: double-free` (and `double-free risk` on Detached / loop back-edges)
- `error: use of moved value` — used after `move` (consumed)

**Aliases**: `Box *b = a;` (casts, `void *` locals, `k ? a : null` and
functions that only return their argument included) puts `b` in `a`'s alias
group; releasing any member releases all of them, so a later use or `delete`
through another name is an error. Moving a member into an `owned` parameter
the callee always deletes releases the rest. A field or global that holds
the object (a direct store `c.Last = b`, a call that keeps a plain pointer
argument such as `c.Remember (b)`, or a constructor `new View (b)`) joins
the group; reading it after the delete, or calling a method that reads it,
warns. Assigning it, assigning the holding variable, or a later call that
may change it ends that. Closures that captured the object, out parameters
(`put (&b, a)`), the list an object was moved into (`delete l`), and a copy
of a field a method deletes (`b = o.Item; o.Reset ()`) are followed too; a
delete on only some paths makes a later read through another name warn.
Deleting a copy of a borrowed parameter is the same error as deleting it.

`switch` is followed case by case (`break` leaves the switch; a switch
without `default` may skip every case).

It is **interprocedural** where C needs it: it infers whether a function
returns an owned pointer, and which parameters plain C code frees. For `new`
objects a parameter borrows unless it is declared `owned` (§6). `s.Split(..)`
and `arr.ToList()` count as acquisitions (the caller deletes the list).
Null-check narrowing (`if (!p) ...`) refines paths.

### Driver flags

| Flag | Effect |
|---|---|
| `-fownership-report` | per-function/-class dump of every tracked allocation and where its ownership was disposed |
| `-fauto-release` | silently synthesize `defer free/delete` for definite leaks (legacy; `owned` supersedes it) |
| `-fcheck-whole-allocs` | stitch multiple `.cy` files into one virtual TU for whole-program ownership |
| `-v` | show each tracked candidate, summary, and synthesized cleanup |

`owned` bindings are auto-released **unconditionally** (it's the type's
contract), regardless of `-fauto-release`.

### Leaks at exit: `CY_MEM_STATS`

The run time counts live Strings, dict nodes and `new` objects. Set
`CY_MEM_STATS` to see what a program left behind:

| value | report at exit |
|---|---|
| `1` | `mem: S strings, D dict nodes, O objects alive at exit` |
| `2` | the same, then each allocation still alive (`file:line` in a JIT run with `-g`, the address in an AOT binary) |
| `check` | silent when everything was freed, else the counts and exit status 70 |

Globals are released and global class values destroyed first, so a correct
program prints `0 0 0`; a program that ends with an unhandled exception isn't
checked. Every test runner uses `check`; a program that leaks on purpose
carries a `MEM-ALIVE: reason` comment.

---

## 8. Keyword & operator reference

| Keyword | Position | Meaning |
|---|---|---|
| `new T(...)` | expression | allocate + construct on the heap |
| `delete p` | statement | run destructor + free (null-safe) |
| `defer <stmt>` | statement | run `<stmt>` at enclosing scope exit (LIFO) |
| `owned <decl>` | declaration prefix | single-owner, move-only, auto-released at scope exit |
| `owned T *p` | parameter | the callee takes ownership; callers pass `move x` |
| `List<owned T*>` | type argument | the collection owns (and deletes) its pointer elements |
| `move <expr>` | expression | transfer ownership; **consumes** the source (it becomes dead) |
| `readonly <expr>` | expression | non-owning read-only borrow/view |
| `unowned <decl>` | declaration prefix | opt out of all tracking; you manage it manually |
| `detach <expr>` | expression | remove value from the current arena; caller now owns it |
| `attach <expr>` | statement | adopt an external value into the current arena (reserved) |
| `.Owns()` | method | deprecated run-time form of `List<owned T*>` |

Soft-keyword notes: `move` / `readonly` / `detach` are **expression-leading**
soft keywords — they only shadow an identifier when they start an expression
(`a + move` reads the variable `move`; `move x` transfers). `owned` / `unowned`
are **declaration-prefix** soft keywords and stay usable as identifiers in
expressions.

---

## 9. Cheat sheet

- **Transient string?** Just use it — the arena frees it.
- **String in an object?** Just assign it — the object copies and owns it; freed
  with the object. Use `(String)` to hint a literal-led concat.
- **One heap object, scoped lifetime?** `owned auto x = new T(...);` — done.
- **Hand an object to a long-lived owner?** Declare the parameter
  `owned T *p`, call `owner->Take(move x);`.
- **Pass an object just to be read?** A plain parameter borrows: `Show(x);`.
- **Read without taking ownership?** `auto v = readonly x;`.
- **Collection of pointers you own?** `new List<owned T*>()`.
- **Did anything leak?** `CY_MEM_STATS=2` at exit (build with `-g` for lines).
- **A `dict`?** Just use it: it is reference counted, like Python's. `delete d;` frees it early if nothing else holds it.
- **Going fully manual?** `unowned` + raw `malloc`/`free`.

Run `-fownership-report` to see exactly what the analyzer proved, and build
AOT + `valgrind` to confirm zero leaks and zero double-frees.
