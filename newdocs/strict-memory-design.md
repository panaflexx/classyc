# `-fstrict-memory` — Rust-Style Move, Copy & Borrow Checking via `midopt`

Status: **Draft design (2026-12-13)**

This document specifies an opt-in compiler mode (`-fstrict-memory`) that enforces
Rust-like memory, move, copy, and aliasing discipline in ClassyC without adding
explicit lifetime parameters (`'a`) to function signatures. It builds directly
on ClassyC's existing `values.c`, `ownership.c`, and `midopt.c` passes, with
`midopt` acting as the whole-translation-unit rule checker and `[[unsafe]]`
serving as the auditable escape hatch for C FFI and low-level code.

---

## 1. Motivation & compiler pipeline

ClassyC's pipeline in [src/classyc.c](file:///home/rdavenpo/src/classyc/src/classyc.c#L1476-L1511) is:

```text
parse → check → values_run (values.c) → ownership_run (ownership.c) → midopt_run (midopt.c) → gen
```

Most of the building blocks for static memory safety already exist, but today
they are permissive by default:

- **`values.c`** tracks use-after-move, performs last-use move elision, and
  warns on remaining deep copies under `-Wcopy` — but silently allows deep
  copies by default and bails out on functions with `try`/`catch` or `goto`.
- **`ownership.c`** tracks single-owner heap lifecycles (`new`/`malloc`/`fopen`,
  leaks, UAF, double-free, `owned`/`unowned`/`readonly`/`move`/`detach`) — but
  follows only local aliases and the fields / globals that hold an object;
  copies through arrays, collections, integers, closures or out parameters
  go untracked ([known-issues.md](known-issues.md)).
- **`midopt.c`** sees the **whole translation unit**, computes per-function
  side-effect and read-only summaries (`midopt_expr_no_this_write_p`,
  `midopt_byref_expr_ok`), proves null/bounds/div0/shift safety, and promotes
  proven traps to errors under `-fsafety-errors`.

`-fstrict-memory` unifies these into a strict, sound-by-default subset of
ClassyC checked by `midopt`, while keeping normal ClassyC unchanged when the
flag is off.

---

## 2. CLI flags & `cyproj` integration

| Flag | Tier(s) enforced | Summary |
|---|---|---|
| `-fstrict-memory=moves` | Tier 1 | Explicit moves / no silent deep copies; all ownership & safety checks are hard errors. |
| `-fstrict-memory` (or `=borrow`) | Tier 1 + Tier 2 | Adds borrow/alias invalidation, dangling `&local` rejection, and whole-TU `midopt` escape summaries. *(Recommended default for the flag.)* |
| `-fstrict-memory=xor` | Tier 1 + Tier 2 + Tier 3 | Adds Rust-style exclusive mutability (1 mutable borrow OR *N* `readonly` borrows). |
| `-fno-strict-memory` | None | Default ClassyC permissive mode. |

In `cyproj.toml` (see [cyborg-design.md](cyborg-design.md)):

```toml
[compiler]
strict_memory = true            # true (= "borrow") | "moves" | "xor" | false
```

`classyc-aot.sh` forwards `-fstrict-memory*` to `classyc` alongside the other
`-f` safety flags.

---

## 3. Why `midopt.c` is the rule checker

Rust requires `'a` lifetime annotations on function signatures because `rustc`
borrow-checks each function strictly in isolation using only signatures.

ClassyC compiles single-TU (and `cyborg`-managed) programs where `midopt.c`
already analyzes the entire module's call graph and AST before codegen. Using
`midopt.c` as the rule checker provides three major advantages:

1. **Zero `'a` lifetime syntax.** `midopt` runs a bottom-up fixed-point summary
   pass over all defined functions in the TU to infer what each function does to
   every pointer/reference parameter (`READ`, `WRITE`, `FREE`, `ESCAPE`,
   `RETURN_FROM_PARAM`).
2. **Non-lexical lifetimes (NLL) for free.** Backward liveness in `midopt` ends
   a borrow at its *last use*, not at the closing `}` of its block — avoiding
   the classic early-Rust ergonomics pain.
3. **One place for proofs and errors.** The same facts that let `midopt` elide
   bounds/null checks and devirtualize calls also drive the safety rules.

---

## 4. The three enforcement tiers

### Tier 1 — Strict Move, Explicit Copy & Hard Ownership/Safety Errors

1. **No implicit deep copies of owning values:**
   - POD types, `QUIET_VALUE` classes, and `[[copyable_no_release]]` classes
     remain implicitly copyable (analogous to Rust `Copy`).
   - Classes owning heap resources (`String`, `Func`, `Event`, nested owning
     classes, move-only types) **cannot be silently deep-copied**.
   - A value transfer (`P b = a;`, `b = a;`, `f(a)`, `xs.Add(a)`) is accepted
     only if:
     - `values.c` proves it is a **last-use move** (`last_use_p`), or
     - the user writes explicit **`move a`**, or
     - the user requests an explicit copy (e.g. `copy(a)` / `a.Clone()`), or
     - the callee parameter is proven read-only (`borrowed_p` with no copy).
   - Otherwise, every copy that `-Wcopy` currently warns about becomes a
     **compile error** with the same actionable explanation.
2. **Hard errors on ownership & safety diagnostics:**
   - All `ownership.c` leak, potential-leak, UAF, double-free, and
     uninitialized-read warnings become compile errors.
   - Implies `-fsafety-errors` in `midopt.c` (proven null deref, OOB index,
     div0, shift-out-of-range are compile errors).
3. **Close `values.c` analysis bailouts:**
   - Functions with `try`/`catch` must conservatively join moved-sets across
     throw edges rather than skipping `values.c`.
   - `goto` jumping across live owning bindings or into/out of scopes with
     destructors is rejected under `-fstrict-memory` (it already disables unwind
     cleanup).

---

### Tier 2 — Borrow, Alias & Lifetime Invalidation (`midopt.c`)

Closes the primary static-safety gaps in [known-issues.md](known-issues.md):
use-after-free via pointer aliases (`alias-delete.cy`), dangling `&local`
pointers, and container reallocation invalidation.

#### 4.2.1 Origin & borrow model
Every pointer or reference binding tracks a set of **origins** (a bitset per
pointer local in the function):

- `ORIG_HEAP(decl)` — heap allocation owned by local `decl` (`new T`, `malloc`)
- `ORIG_STACK(decl, scope_depth)` — address of stack variable `&decl` (or field
  `&decl.F`, element `&arr[i]`)
- `ORIG_ELEM(coll_decl)` — pointer into a resizable collection's storage
  (`&xs[i]`, `xs.Data()`, etc.)
- `ORIG_PARAM(k)` — derived from parameter `k` of the current function
- `ORIG_GLOBAL` — global / `static` storage (lives forever; never dangles)
- `ORIG_UNKNOWN` — untrackable origin (rejected outside `[[unsafe]]`)

A binding `q` **borrows** origin `O` from the statement where `q` acquires `O`
until the **last live use** of `q` (computed by backward liveness over the
function's CFG).

#### 4.2.2 Rules enforced at every CFG node
- **Rule 2A — No dangling stack borrows:**
  - `ORIG_STACK(decl, d)` cannot flow into:
    - a `return` statement,
    - a global or `static` variable,
    - a local pointer declared at scope depth `< d` that remains live past `d`'s
      exit, or
    - a heap object field / collection whose lifetime outlives `d`.
  ```c
  Person *p;
  {
      Person local = Person("hi");
      p = &local;                  // ERROR: `&local` escapes its scope into `p`
  }
  printf("%s\n", p->Name);
  ```
- **Rule 2B — No invalidation while a borrow is live:**
  - If any alias `q` with origin `O` is **live after statement S**, then `S`
    cannot invalidate `O`:
    - `delete p` / `free(p)` / `move p` / `detach p` when `O == ORIG_HEAP(p)`
    - `move v` or reassigning `v` (which destroys the old value) when
      `O == ORIG_STACK(v, ...)`
    - mutating/resizing a collection (`Add`, `Remove`, `Clear`, `Pop`,
      `Reserve`, `move xs`) when `O == ORIG_ELEM(xs)`
  ```c
  Box *p = new Box(1);
  Box *alias = p;                  // `alias` borrows `p`
  delete p;                        // ERROR: cannot delete `p` while borrow `alias` is still live
  printf("%d\n", alias->V);        //   note: `alias` is last used here
  ```
  *(If `alias` is never read after `delete p`, backward liveness marks `alias`
  dead before `delete p`, so `delete p` succeeds — NLL behavior.)*
- **Rule 2C — Whole-TU inter-procedural summaries (in `midopt.c`):**
  For every defined function `F` and each pointer parameter `i`, `midopt`
  computes a fixed-point summary bitmask:
  - `PS_READ` — dereferences param `i`
  - `PS_WRITE` — mutates `*param[i]` (or calls a mutating method on it)
  - `PS_FREE` — calls `delete`/`free`/destructor on param `i`
  - `PS_ESCAPE` — stores param `i` into a global, heap field, collection, or
    out-param
  - `PS_RETURN` — return value (or an out-param) may alias param `i`
  - `PS_REALLOC` — may reallocate/invalidate elements of collection param `i`

  At a call `r = F(arg_0, ...)`:
  - If `PS_FREE` on `i`: treat as invalidating `origins(arg_i)` (error if any
    alias is live after the call).
  - If `PS_ESCAPE` on `i`: reject `ORIG_STACK` (dangling stack escape).
  - If `PS_RETURN` on `i`: `origins(r) |= origins(arg_i)` (propagates the
    borrow to the caller seamlessly, with zero `'a` annotations).
  - If `PS_REALLOC` on `i`: invalidates any live `ORIG_ELEM(arg_i)`.
  - **Virtual / `Func` / function-pointer calls:** summarize conservatively as
    the join of all reachable overrides / compatible targets in the TU (which
    `midopt` already collects for devirtualization!), or require `readonly`
    method signatures on the interface/base.

---

### Tier 3 — Exclusive Mutability / XOR Aliasing (`-fstrict-memory=xor`)

Adds Rust's aliasing invariant on top of Tier 1 + Tier 2:

> At any program point, an origin `O` may have **either** any number of live
> shared (`readonly`) borrows, **or** at most one live mutable borrow — never
> both.

#### 4.3.1 How it builds on existing ClassyC features
- ClassyC already has the `readonly` pointer qualifier (`readonly T *r = p;`)
  and `midopt`'s read-only method inference (`PS_WRITE == 0`).
- Each borrow edge in `midopt`'s borrow table carries a `mut_p` bit:
  - `readonly T *r = ...` or passing to a parameter with `PS_WRITE == 0` creates
    a **shared borrow** (`mut_p = 0`).
  - `T *m = ...` or passing to a parameter with `PS_WRITE == 1` creates a
    **mutable borrow** (`mut_p = 1`).
- **Rules:**
  - While any borrow (shared or mutable) of `O` is live: direct mutation of the
    owner `O` (or creating a mutable borrow of `O`) is an error.
  - While a **mutable** borrow `m` of `O` is live: any read or write through the
    owner `O` or any other borrow of `O` is an error.
  - Calling `f(a, b)` where `origins(a) ∩ origins(b) != ∅` and either parameter
    has `PS_WRITE` is an error (prevents C aliasing bugs and guarantees
    `restrict`-equivalent semantics!).
- **Split-field borrows (essential for ergonomics):**
  - Origins distinguish direct struct/class fields (`ORIG_FIELD(decl, field_id)`),
    so borrowing `&obj.A` mutably and `&obj.B` mutably at the same time is
    disjoint and allowed.
- **Known friction under Tier 3:**
  - Classic intrusive graphs, doubly-linked lists, and parent-child back-pointers
    conflict with XOR aliasing (just as in Rust). In `-fstrict-memory=xor`,
    these use index handles into a `List<Node>` or isolate raw pointer
    manipulation inside a `[[unsafe]]` helper.

---

## 5. `[[unsafe]]` & C FFI boundaries

ClassyC already parses C23-style `[[...]]` attributes (used by
`[[copyable_no_release]]`, `[[reflect]]`, and `[[registry("...")]]`). Strict
memory mode reuses this exact syntax — no new keywords needed.

### 5.1 What is disallowed outside `[[unsafe]]` under `-fstrict-memory`
1. Calling an unannotated `extern` C function that accepts or returns raw
   pointers (since `midopt` has no body to summarize).
2. Raw pointer arithmetic (`p + n`, `p - n`, `p++`, `p[i]` on a raw non-array
   pointer without a known slice/collection bound).
3. Arbitrary pointer casts (`(Other *) p`, `(T *) int_val`) other than safe
   upcasts (`Derived *` → `Base *`) and checked `as` casts.
4. Reading/writing pointers through a `union` (type punning).
5. `unowned` / `detach` / `attach` overrides that bypass ownership proofs.
6. Calling a function marked `[[unsafe]]`.

### 5.2 Marking FFI wrappers and low-level helpers with `[[unsafe]]`

`[[unsafe]]` can annotate a function, a method, or a compound statement block:

```c
// Function-level boundary: caller must also be [[unsafe]] or use a safe wrapper
[[unsafe]]
static void raw_copy(uint8_t *dst, const uint8_t *src, size_t n) {
    memcpy(dst, src, n);
}

// Safe public wrapper around an internal [[unsafe]] block
void copy_slice(List<uint8_t> *dst, readonly List<uint8_t> *src) {
    if (dst->Count() < src->Count()) throw new ArgumentException("too small");
    [[unsafe]] {
        memcpy(dst->Data(), src->Data(), (size_t) src->Count());
    }
}
```

- Inside a `[[unsafe]]` function or `[[unsafe]] { ... }` block, `midopt`
  suspends strict-memory errors (still running normal type-checking and
  non-strict ownership/safety checks) and treats the enclosing safe function's
  signature as trusted at the boundary.
- A function marked `[[unsafe]]` itself can only be called from inside another
  `[[unsafe]]` function or `[[unsafe]] { ... }` block — so unsafe boundaries
  remain explicit and grep-able across the codebase.

### 5.3 FFI contract attributes for `extern` C declarations

Requiring `[[unsafe]] { ... }` around every `printf`, `strlen`, or `memcmp`
would make strict mode noisy. `extern` C declarations (especially in bundled
`include/*.h` and standard libc shims) can carry lightweight contract
attributes so `midopt` knows their parameter summary without a body:

| Attribute on `extern` decl | Meaning to `midopt` |
|---|---|
| `[[ffi_readonly]]` | Only reads pointer arguments during the call; never mutates, frees, or retains them. Compatible with Tier 3 shared borrows (e.g. `strlen`, `strcmp`, `memcmp`, `printf`). |
| `[[ffi_borrow]]` | May read/write pointer arguments during the call; never frees or retains them past return (e.g. `memcpy`, `snprintf`, `qsort` buffer). |
| `[[ffi_alloc]]` | Returns a newly owned heap pointer (`ORIG_HEAP`, e.g. `malloc`, `calloc`, `strdup`, `fopen`). |
| `[[ffi_free(N)]]` | Releases ownership of parameter `N` (e.g. `free`, `fclose`). |
| `[[ffi_unsafe]]` | Explicitly requires `[[unsafe]]` at every call site (same as unannotated `extern` with pointers). |

Example in a bundled header:

```c
[[ffi_readonly]] extern size_t strlen(const char *s);
[[ffi_alloc]]    extern FILE *fopen(const char *path, const char *mode);
[[ffi_free(0)]]  extern int fclose(FILE *fp);
```

- Any `extern` C function with **only scalar arguments and scalar return** (e.g.
  `sin(double)`, `abs(int)`, `time(0)`) is automatically safe without
  annotation.
- Any unannotated `extern` C function taking or returning a pointer defaults to
  requiring `[[unsafe]]` under `-fstrict-memory`.

---

## 6. Diagnostic style

Errors should always point to **both** the offending operation and the active
borrow / copy reason, matching the clarity of `-Wcopy`:

```text
app.cy:18:5: error -- cannot delete `p` while borrow `alias` is still live (-fstrict-memory)
  note: `alias` borrowed `p` at app.cy:16:18
  note: `alias` is still used at app.cy:19:20
```

```text
app.cy:42:14: error -- implicit copy of `cfg` (a Config: 2 Strings) is disallowed under -fstrict-memory
  note: `cfg` is used again at app.cy:45:12
  hint: pass `move cfg` to transfer ownership, or call `copy(cfg)` for an explicit deep copy
```

```text
app.cy:61:5: error -- calling unverified extern C function `sqlite3_exec` with pointer arguments requires [[unsafe]] (-fstrict-memory)
  hint: wrap the call in `[[unsafe]] { ... }` or declare an FFI contract attribute
```

---

## 7. Implementation plan in `src/`

| File | Changes |
|---|---|
| `src/classyc.c` | Add `strict_memory_level` (`0`=off, `1`=moves, `2`=borrow, `3`=xor) to `c2m_options`; parse `-fstrict-memory[=moves\|borrow\|xor]` / `-fno-strict-memory`; run `midopt` rule-check before `gen_mir` and abort if errors > 0. |
| `src/parser.c` | Parse `[[unsafe]]` on functions, methods, and compound statements (`N_BLOCK` flag `unsafe_p`), plus `[[ffi_readonly]]` / `[[ffi_borrow]]` / `[[ffi_alloc]]` / `[[ffi_free(N)]]` on `extern` declarations. |
| `src/values.c` | Under `strict_memory_level >= 1`: promote `-Wcopy` findings to errors; add conservative `try`/`catch` moved-set joins; reject `goto` across live owning locals. |
| `src/ownership.c` | Under `strict_memory_level >= 1`: promote ownership warnings to errors; respect `[[unsafe]]` scopes. |
| `src/midopt.c` | Add whole-TU parameter-effect fixed-point summary pass (`PS_READ`/`PS_WRITE`/`PS_FREE`/`PS_ESCAPE`/`PS_RETURN`/`PS_REALLOC`); add Tier 2 origin/borrow/liveness checker (Rules 2A/2B/2C); add Tier 3 XOR mutability & split-field borrow checker; enforce `[[unsafe]]` on raw pointer ops and unannotated pointer FFI. |
| `include/*.h` | Annotate bundled stdlib / libc shims (`strlen`, `printf`, `fopen`, `fclose`, `List`/`Map`/`Set`/`String` helpers) with `[[ffi_*]]` contracts so standard ClassyC programs compile cleanly under `-fstrict-memory`. |
| `classyc-aot.sh` | Forward `-fstrict-memory*` to `classyc`. |

### Phased rollout
1. **Phase 1 — Tier 1 + `[[unsafe]]` plumbing**: CLI flag, `[[unsafe]]` on
   functions & blocks, `-Wcopy` → error, `ownership.c` + `-fsafety-errors` →
   error, `try`/`catch` + `goto` rules in `values.c`, `[[ffi_*]]` on libc/stdlib
   headers.
2. **Phase 2 — `midopt` TU summaries & Tier 2 borrow checker**: fixed-point
   parameter summaries, origin tracking, NLL backward liveness, dangling
   `&local` rejection, alias-invalidation rejection (turns `alias-delete.cy`
   into a compile-time error!), container invalidation checks.
3. **Phase 3 — Tier 3 XOR mutability**: `mut_p` tracking on borrows, split-field
   origins, `readonly` enforcement, virtual/interface read-only contract checks.
4. **Tests**: new `cy-validate/diag/strict-memory-*.cy` suite testing each rule
   plus positive tests ensuring `[[unsafe]]` wrappers, NLL last-use borrows,
   split-field borrows, and `List`/`Map`/`String` code compile cleanly.
