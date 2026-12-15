# ClassyC — Memory & Ownership Model

ClassyC manages memory **statically**, with a **small runtime** and **no garbage
collector**. Instead of a GC, it layers a few complementary, mostly-automatic
mechanisms on top of ordinary C11, and a compile-time analyzer that proves each
heap resource is released exactly once.

The guiding rule: **you opt into as much automation as you want.** Plain C11 and
raw pointers always work as an escape hatch; on top of that sit arena-managed
`String`, explicitly freed `dict`, owning collections, and finally a single-owner `owned` / `move`
/ `readonly` layer that behaves like C#/Java references — but checked at compile
time, freed deterministically, and with zero GC.

---

## The layers at a glance

| Layer | What it manages | How it frees | Opt-in? |
|---|---|---|---|
| **C11** | `malloc`/`free`, raw pointers | you call `free` | always available |
| **String arena** | heap `String`s (`+`, `substr`, helper results) | automatically at scope/loop exit | on by default for `String` |
| **Value-semantic String fields** | a `String` stored in a **class field** | with the object (destructor) | automatic for class fields |
| **dict** | `dict` trees | `delete d` (whole tree) | explicit |
| **Collections** | `List`/`Map`/`Set` + their elements | `delete` (+ `.owns()` for pointer elements) | explicit |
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
  `c2m_str_drop (s)`, or let it live until exit.
- **`String.attach (p)`** adopts a malloc'd `char *` (from `strdup`, a C
  library) into the current arena as a String; `p` is not usable afterwards.
  The `attach <expr>` keyword is reserved (parses + type-checks today).

---

## 3. dict — JSON-like trees, freed explicitly

A `dict` is a heterogeneous, string-keyed tree. A `dict` variable holds a
pointer to its root. Its lifetime is **explicit**: whoever makes a tree
deletes it.

```c
dict cfg = { "host": "localhost", "port": 8080 };   // brace literal
defer delete cfg;                                    // frees the whole tree

dict p = json(text);                 // a parse makes a tree too
defer delete p;

auto big = new dict(256 * 1024);     // root node in a pre-sized block
defer delete big;
```

`delete d` frees the dict and everything inside it, node by node. Only the
`new dict(N)` root sits in a pre-allocated block; keys, values and nested
nodes are separate allocations in every form.

The analyzer tracks a local that a brace literal, `json(text)` or
`new dict(N)` initializes, the same way it tracks `new`:

- a **leak** warning when it is never deleted, returned or stored
  (`-fauto-release` inserts the `delete`);
- a **use-after-free** error for a use after `delete d` on the same path.

`json(d)` (serialize) only reads the tree. A function that deletes its
`dict` parameter releases the caller's dict, so a use afterwards is an
error too. Passing the dict to a function the analyzer can't see, storing
it in a field, or returning it hands it on, and ends the tracking.

**Views.** `dict t = cfg.tags;` is a view of a subtree `cfg` owns, and
`dict b = a;` is a second name for the same tree. Neither is a copy. The
analyzer follows a view of a tracked dict (or of another view) and reports:

- `delete t;` or `defer delete t;` — an error: `cfg` releases that tree;
- a use of `t` after `delete cfg;` — use-after-free;
- a use of `t` after a store replaced the value it points into
  (`cfg.tags = 5;`, `cfg["tags"] = x;`, or `db.opts = 0;` through another
  view) — use-after-free. A store to another key leaves it alone.

It stays quiet when the store happened on only some paths, when the key
isn't a constant (`cfg[k] = x`), and for views of a dict it doesn't track
(a parameter, a field, a function's result).

`d["k"] = other;` stores a **copy** of `other`, which you still delete.

> Note: a `String` read out of a dict (`String n = d["name"];`, a typed bind)
> is a copy, so it outlives the dict. A `char *` read keeps pointing into the
> dict's nodes.

---

## 4. Collections — explicit, with `.owns()` for elements

`new List<T>` / `Map<K,V>` / `Set<T>` are heap objects you own; pair them with
`defer delete` (or make the binding `owned`, see §6):

```c
List<int>* nums = new List<int>{ 1, 2, 3 };
defer delete nums;
```

For collections of **pointers**, the container is non-owning by default. Add
`.owns()` (`.ownsValues()` / `.ownsKeys()` on `Map`) to transfer element
ownership — `delete` then also destroys each element:

```c
auto library = new List<Track*>().owns();   // owns the Tracks
library->Add(new Track("Kashmir", 508));
defer delete library;                        // frees the list AND every Track
```

- **One owner per object.** Make the owning collection `.owns()`; leave sharing
  views and transform results (`Filter`/`Slice`/`Copy`/…) non-owning.
- **By-value elements** (`List<Track>`, not `List<Track*>`) are destroyed
  automatically via the `__destroy` intrinsic — no `.owns()` needed. Their
  `String` fields are freed too (value semantics, §2b).

> Strings stored into a collection inside a loop are kept alive at function
> scope (the analyzer disables per-iteration arena release for that loop), so
> `for (...) names->Add(label(i));` is safe to read after the loop.

---

## 5. Objects — `new` / `delete` and destructor cascades

`new T(...)` allocates and runs the constructor; `delete p` runs the destructor
(if any) and frees. `delete` is **null-safe** (deleting `null` is a no-op).

Ownership inside an object tree lives in its destructors: each node deletes the
children it owns. A `.owns()` collection field makes that a one-liner:

```c
class Team {
    String name;                  // owned String field (value semantics)
    List<Employee*>* members;     // the Team owns its employees
    Team(String n) { this.name = n; this.members = new List<Employee*>().owns(); }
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
owned auto users = new List<User*>().owns();   // also frees its elements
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
repo->add(move u);          // ownership u -> repo; u is now dead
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
| **Moved** | consumed by `move`; the binding is dead — any use is an error |

Tracked acquisitions include `malloc`/`calloc`/`realloc`/`strdup`/`strndup`,
ClassyC `new T(...)`, `owned` bindings, and `move` targets. The analyzer emits:

- `warning: leak` — still Owned at a function exit, never released/returned/stored
- `warning: potential leak` — MaybeOwned on some path
- `error: use-after-free` — used after Released
- `error: double-free` (and `double-free risk` on Detached / loop back-edges)
- `error: use of moved value` — used after `move` (consumed)

It is **interprocedural**: it infers per-parameter `((borrows))` / `((releases))`
and whether a function returns an owned pointer, then consults those summaries at
call sites. Null-check narrowing (`if (!p) ...`) refines paths.

### Driver flags

| Flag | Effect |
|---|---|
| `-fownership-report` | per-function/-class dump of every tracked allocation and where its ownership was disposed |
| `-fauto-release` | silently synthesize `defer free/delete` for definite leaks (legacy; `owned` supersedes it) |
| `-fcheck-whole-allocs` | stitch multiple `.cy` files into one virtual TU for whole-program ownership |
| `-v` | show each tracked candidate, summary, and synthesized cleanup |

`owned` bindings are auto-released **unconditionally** (it's the type's
contract), regardless of `-fauto-release`.

---

## 8. Keyword & operator reference

| Keyword | Position | Meaning |
|---|---|---|
| `new T(...)` | expression | allocate + construct on the heap |
| `delete p` | statement | run destructor + free (null-safe) |
| `defer <stmt>` | statement | run `<stmt>` at enclosing scope exit (LIFO) |
| `owned <decl>` | declaration prefix | single-owner, move-only, auto-released at scope exit |
| `move <expr>` | expression | transfer ownership; **consumes** the source (it becomes dead) |
| `readonly <expr>` | expression | non-owning read-only borrow/view |
| `unowned <decl>` | declaration prefix | opt out of all tracking; you manage it manually |
| `detach <expr>` | expression | remove value from the current arena; caller now owns it |
| `attach <expr>` | statement | adopt an external value into the current arena (reserved) |
| `.owns()` | method | collection owns (and frees) its pointer elements |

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
- **Hand an object to a long-lived owner?** `owner->take(move x);` — `x` is then
  dead; use the new owner.
- **Read without taking ownership?** `auto v = readonly x;`.
- **Collection of pointers you own?** `new List<T*>().owns();`.
- **A `dict`?** `defer delete d;` after a brace literal, `json(text)` or `new dict(N)`; never delete a view (`cfg.tags`).
- **Going fully manual?** `unowned` + raw `malloc`/`free`.

Run `-fownership-report` to see exactly what the analyzer proved, and build
AOT + `valgrind` to confirm zero leaks and zero double-frees.
