# Code Review: `new-memmodel` branch (2026-12-17)

Scope: reviewed the `new-memmodel` branch against `README.md` and `newdocs/` (`12-memory.md`, `03-strings.md`, `04-collections.md`, `known-issues.md`, `strict-memory-design.md`), covering `src/ownership.c`, `values.c`, `check.c`, `parser.c`, `gen.c`, `midopt.c`, `classyc.c`, the runtime headers in `include/`, and the `ext/mir` diff. Static review only (no build or test execution).

## Overall assessment

The **layered design is sound and pragmatic**: keeping C11 at the floor, unifying `String`, `dict`, closure environments, and `Event` blocks under one 8-byte `{magic, rc}` header and per-thread registry, making owning collections part of the type (`List<owned T*>`), and enforcing single-owner heap lifecycles in a separate CFG pass keeps the language usable without a GC. Several implementation choices are genuinely good:

- **Self-relative offset tables** in closure/Event blocks (`c2m__env_each`, `c2m__evt_each`), so `realloc` of an `Event` block doesn't invalidate handle offsets.
- **Iterative `dict__free_node`** with an explicit stack and graceful OOM fallback, plus depth/key caps in the JSON parser.
- **`CY_MEM_STATS=check` wired into the test runners** as a zero-leak gate.
- **MIR changes are mostly clean**: the rotate-idiom combine (`mir-gen.c:8233`), binary MIR v2→v3 opcode mapping (`mir.c:5602`), and AArch64 DWARF register mapping check out. The `-g` "stale register → `<optimized out>`" approach is conservative in the right direction (better `<optimized out>` than a wrong value).

The main theme of the review: **the runtime/RC model and codegen have several refcount/scope-confusion bugs, and `ownership.c` has outgrown its lattice and alias model.** A number of programs that should be rejected compile cleanly into double-frees/UAFs, while some valid programs get false hard errors or lose their `NullException` guard.

> **Verification pass (2026-12-17, against `bin/classyc` built from `a41e90da`).**
> Each claim was checked by reading the cited code and, where practical, by compiling and running a small repro (`classyc -I include x.cy -eg`, with `CY_MEM_STATS=check` and/or `-fobject-guards`). Results are noted inline as **✅ Confirmed**, **⚠️ Partly confirmed / corrected**, **❌ Not reproduced**, or **🔍 Code-only** (code matches the description, no runtime repro attempted).
>
> | Item | Verdict | Item | Verdict |
> |---|---|---|---|
> | 1.1 move on String/dict | ✅ | 2.4 DEREF_GUARD_SAFE | ✅ |
> | 1.2 c2m_str_detach | ✅ | 2.5 sticky warned_p | ✅ |
> | 1.3 dict rc / rc_delete | ✅ (pinning, not a leak) | 2.6 smaller analyzer bugs | ✅ (FAM: 🔍) |
> | 1.4 struct fields in loops | ✅ | §3 high/medium | ✅ all six |
> | 1.5 detach on dict | ⚠️ no-op confirmed, UAF claim wrong | §3 lower severity | ✅ / 🔍 |
> | 1.6 for-in pinning | ✅ | §4 values/parser/driver | ✅ (driver: lower impact) |
> | 1.7 owned view conversion | ✅ | MIR | 🔍 (two spot-checked) |
> | 1.8 unwind/dtor gaps | ⚠️ real bugs; midopt cause wrong | §5 | ✅ (spot-checked) |
> | 2.1 state_meet | ✅ | | |
> | 2.2 alias members | ✅ (`p = p` C-only) | | |
> | 2.3 borrowed params | ✅ | | |
>
> **Fix pass (2026-12-17):** items marked **FIXED** below are implemented in the working tree, with regression tests in `bugs/058`–`bugs/070` (auto-discovered by `bugs/run-bugs.sh`).

---

## 1. Codegen & RC runtime bugs (`src/gen.c`, `include/cstring.h`, `include/dict.h`)

These are the highest-confidence runtime bugs because they don't depend on analyzer heuristics.

### 1.1 `move` on `String`/`dict` is a runtime no-op, but exempts raw-pointer stores
- **Where:** `src/gen.c:5871` (`raw_rc_store_error`), `src/gen.c:14913-14917` (`N_MOVE`)
- `N_MOVE` only nulls the source for `TM_PTR` and `TM_CLASS`. `String` (`TM_BASIC`/`TP_STRING`) and `dict` (`TM_DICT`) hit the scalar pass-through branch: no detach, no nulling, no ref transfer.
- Yet `raw_rc_store_error` returns early for `rhs->code == N_MOVE` ("the reference moves with the value"). So `p->S = move s;` stores an uncounted borrowed pointer, and `moved_in(&slot, f"hello")` leaves `slot.S` dangling when the caller's scope releases `f"hello"`.
- **Fix:** either make `move` on RC handles emit `c2m_str_detach`, or reject `move` on `String`/`dict` and remove the `N_MOVE` exemption in `raw_rc_store_error`.

> **✅ Confirmed.** `gen.c:14912` falls through to the scalar pass-through for anything that isn't `TM_PTR`. Repro: `for (i < 3) moved_in(&slot, f"hello{i}");` then allocate another String → `printf("%s", slot.S)` prints `1` (reused memory) instead of `hello2`. Also `String b = move a;` leaves `a` non-null. Note `cy-validate/diag/raw-store.cy:14` (`p->S = move s;`) codifies the broken case as *accepted*, so it needs updating with the fix.

> **FIXED.** `raw_rc_store_error` now exempts `*(data + j) = move tmp` only inside generic specializations; in user code `p->S = move s;` is a compile error. `cy-validate/diag/raw-store.cy` updated to expect the warning.

### 1.2 `c2m_str_detach` steals outer/caller scope entries
- **Where:** `include/cstring.h:734-744`
- `c2m_str_detach(s)` scans `c2m__str_registry` all the way down to `0`, with no lower bound for the current function's checkpoint. If `s` is a borrowed `String` parameter (tracked in the *caller's* scope), `s.Detach()` pops the caller's registry entry without adding a reference.
- If the callee then drops it, the caller's variable dangles; even without dropping, repeated detaches inside a loop leak a reference.
- **Fix:** pass the current scope's `mark` to `c2m_str_detach(mark, s)` and only search `[mark, len)`, falling back to `c2m__str_ref(s)` when `s` is owned by an outer scope.

> **✅ Confirmed** (now at `cstring.h:734-745`). Repros: `void f(String s) { c2m_str_drop(s.Detach()); }` called with a caller-local → the caller's `a` then prints garbage (`2`); `void f(String s) { for (5) { String d = s.Detach(); } }` → `CY_MEM_STATS: 1 strings alive at exit`. Additional detail: the removal is a swap-with-last, so when the hit is below the current mark, the current scope's newest entry is relocated into the caller's range and outlives this scope (delayed release, not corruption). Side note: `c2m_str_drop` is documented as the release API but isn't declared for user code (implicit-declaration warning).

> **FIXED.** Compiled `detach` / `.Detach()` now calls `c2m_str_detach_at(mark, s)` (`include/cstring.h`), which only takes over entries in `[mark, reg_len)` and adds a reference for borrowed/outer Strings. Regression: `bugs/058-detach-borrowed-string.cy`.

### 1.3 Returned `dict`s are double-/triple-counted; `c2m_rc_delete` won't drop shared refs
- **Where:** `src/gen.c:14531-14535` (`N_RETURN`), `src/gen.c:5789-5799` (`dict_fresh_expr_p`), `src/gen.c:12916`, `5941`; `include/cstring.h:306-318`, `326-339`
- Two interacting problems:
  1. On `return d;` (`TM_DICT`), `gen` calls `gen_rc_share(val)` (+1 RC, +1 entry) and then `c2m_str_release_keeping`, which keeps **every** matching entry. Unlike `String` (`gen.c:14537`), it doesn't check whether `val` already has a scope entry. Then the caller's `dict x = f();` / `x = f();` calls `gen_rc_share` **again** because `dict_fresh_expr_p` doesn't treat user calls as fresh. `dict x = f();` ends up with `rc = 3` and 3 registry entries for one logical value.
  2. `c2m_rc_delete` starts with `if (h == NULL || h->rc != 1 ...) return;`. So `delete tags;` or `delete b;` when anything else shares the tree is a **silent no-op** until function exit — contradicting `cy-validate/diag/dict-ownership.cy:55` (`delete tags; /* drops tags' reference only */`). In a loop with per-iteration release disabled, this pins every tree until the function returns.
- **Fix:** drop the `h->rc != 1` early-out in `c2m_rc_delete` (search `[mark, len)`, remove one entry, `c2m__str_unref(d)` once — borrowed params/globals have no entry `>= mark`, so this is safe), and make dict returns match `String` returns (transfer the existing scope entry instead of adding another, and don't re-share call results in the caller).

> **✅ Confirmed, but severity is "pinning", not corruption.** Measured the header rc: `dict x = mk();` → `rc=3`; `dict b = cfg;` → `rc=2`; after `delete tags;` and `delete b;` the rc is unchanged (both no-ops). Refs and registry entries stay balanced, so `CY_MEM_STATS=check` reports no leak at exit; the cost is memory held until function exit (and the doc comment on `c2m_rc_delete` describes the current behaviour as intended, "as with Python's `del`" — which is actually the opposite of Python, where `del` always drops the name's reference). The proposed fix relies on every dict local owning its own registry entry; `dict b = cfg;` does (rc goes 1→2), but audit any dict-binding path that doesn't share before removing the guard.

> **FIXED.** Added `c2m_rc_return(mark, keep)` (leaves exactly one scope entry for the caller) used by `N_RETURN` for `TM_DICT`; `dict_fresh_expr_p` treats compiled `dict`-returning calls as fresh; `c2m_rc_delete` drops the `h->rc != 1` early-out so `delete` removes that name's entry even when shared. Regression: `bugs/059-dict-return-refcount.cy`.

### 1.4 Local C-struct `String`/`dict` fields dangle across loop iterations
- **Where:** `src/gen.c:10249-10276`, `5928-5938`, `6194-6207`, `6323`
- For `struct S { String s; dict d; } v;`, `v.s = f"item{i}"` falls through to a plain scalar store of a borrowed pointer, and `v.d = { ... }` returns a fresh value as-is. Because the LHS is `N_FIELD` rather than `N_ID`, `subtree_assigns_tracked_id_p` returns false, so per-iteration release stays enabled:
  ```c
  struct S { String s; dict d; } v;
  for (int i = 0; i < 3; i++) { v.s = f"item{i}"; v.d = { "i": i }; }
  printf("%s\n", v.s); // UAF: freed at the end of iteration 0
  ```
- **Fix:** treat local struct/array RC stores as scope-owned (detach/share appropriately) and include them in `subtree_assigns_tracked_id_in_p`.

> **✅ Confirmed.** The exact snippet above prints an empty string and `v.d.i == 0` (expected `item2` / `2`), with no compile-time diagnostic. Outside a loop (`v.s = f"item{1}"; printf(v.s)`) it works, so the loop-release interaction is the trigger. `subtree_assigns_tracked_id_in_p` (`gen.c:6192`) only looks at `N_ID` LHS.

> **FIXED.** `subtree_assigns_tracked_id_in_p` now uses `local_aggregate_base_id` to recognize `String`/`dict` stores into fields/elements of local structs and arrays, disabling per-iteration release for them. Regression: `bugs/060-local-struct-rc-fields-in-loop.cy`.

### 1.5 `detach` on a `dict` silently emits nothing
- **Where:** `src/check.c:18846-18862`, `src/gen.c:14829-14840`
- `N_DETACH` handles `builtin_string_type_p` and `TM_PTR` but not `TM_DICT`. `return detach d;` emits no runtime call, so `d` is freed at scope exit → UAF.

> **⚠️ Partly confirmed.** The no-op is real: a `TM_DICT` operand falls to the final `else` in `check.c:18858` (`def_node = NULL`) with **no warning** (unlike the `TM_BASIC`/struct branch), and gen emits nothing. But the UAF example is wrong: `dict f() { dict d = {...}; return detach d; }` works correctly because the `N_RETURN` dict path (`gen.c:14531`) shares the value anyway — `x.a` reads `1` after allocating other dicts. Since every dict store (field, global, collection, return) counts its own reference and raw-pointer stores are rejected, I couldn't find a shape where the missing detach dangles. Recommend reclassifying as "silently ignored keyword": either warn like the scalar case, or implement it.

> **FIXED.** `N_DETACH` accepts `TM_DICT` (`src/check.c`) and emits `c2m_str_detach_at`; the detached-value store/return warnings in `ownership.c` also cover `dict`. Regression: `bugs/061-dict-detach.cy`.

### 1.6 `for-in` String/`dict` sharing pins every element
- **Where:** `src/gen.c:13924`, `14409`, `6323`
- `forin_share_rc` takes a reference on every element when the body assigns a tracked ID or returns, but that same condition (`subtree_assigns_tracked_id_p`) disables per-iteration release. `for (String s in bigList) { if (pred(s)) best = s; }` retains all N Strings and grows the registry by N entries until the function exits.
- **Fix:** take the per-iteration checkpoint *before* sharing the loop variable (so non-escaping shares are reclaimed each iteration), or release the loop variable's temporary share at iteration end.

> **✅ Confirmed.** With `List<String> l` of 5 items and `for (String s in l) { if (s.Length() > 100) best = s; }` (never true), element 0's rc goes 3 → 5 across two identical loops — one extra retained ref per element per loop, released only at function exit. Note the fix's first option needs care: the checkpoint at `gen.c:14409` is entered *after* the share but `gen_loop_body_scope_enter` disables it for exactly these bodies, so the share must be released separately rather than relying on that checkpoint.

> **FIXED.** Plain `best = s;` assignments from a `for-in` variable no longer set `forin_share_rc`; the loop binds the variable as a view (`forin_views`) and `gen_rc_share` runs at the assignment site only when it executes (`forin_body_keeps_other_p` still shares for other keeping patterns). Regression: `bugs/062-forin-keep-pins-only-kept.cy`.

### 1.7 `List<owned T*>*` → `List<T*>*` view conversion erases ownership statically but not dynamically
- **Where:** `src/check.c:3427-3450` (`owned_view_p`), `include/list.h:129,194,420,440` (same pattern in `map.h`/`set.h`)
- `List<owned T*>` sets `_owns_ptrs = 1` in the object, and `Clear`/`RemoveAt`/`~List` check `_owns_ptrs || __owns(0)`. After converting to `List<T*>* view`, calls statically bind to the non-owning specialization:
  - `view.Clear()` **deletes** the elements at runtime (because `_owns_ptrs == 1`), while `ownership.c` sees a borrowing list and doesn't invalidate aliases → UAF.
  - `view.Add(x)` inserts an unowned pointer into a list that will delete it on destruction → double-free.
- Also, `owned_view_p` works by stripping `"_owned"` from the mangled name string; comparing generic template + args structurally would be much more robust.
- **Fix:** either make the view read-only (no mutating methods), or have `ownership.c` propagate an "actually owning at runtime" bit through view conversions.

> **✅ Confirmed.** Passing `&l` (`List<owned Box*>`) to `void clear_view(List<Box*>* v) { v->Clear(); }` and `void add_view(List<Box*>* v, Box *b) { v->Add(b); }` compiles with **no diagnostics**. At runtime the `Clear` deletes the element (a previously fetched `peek->V` is a silent UAF read), and `Add(b); delete b;` aborts with `free(): double free detected` in `~List` (or `RuntimeException: double free of object` under `-fobject-guards`).

> **FIXED (runtime guard).** Owning `List`/`Map`/`Set` specializations set `_owns_* = 2`; mutating methods on the non-owning specialization call `_view_write()`, throwing `InvalidOperationException` instead of corrupting ownership. Regression: `bugs/063-owned-collection-view-write.cy`.

### 1.8 Unwind / destructor pruning gaps
- **Non-class `owned` locals get no throw cleanup:** `owned char *p = malloc(n);` (`gen.c:13064-13071`, `3129-3145`). `defer_shadow_thunk_item` only builds thunks for `N_DELETE` of `TM_CLASS*`; `free(p)` and `delete` of `int*` return `NULL`, so a `throw` leaks them.
- **`midopt` prunes live global/array dtors:** `midopt_keep_dtors_on_class` (`midopt.c:4119`) skips `TM_ARR` of `TM_CLASS` fields, and file-scope seeds (`midopt.c:4254`) never mark `dd->dtor_call`. A global `C g;` accessed only via fields (`main() { g.x = 1; }`) has `~C()` pruned, and `gen_call_dtor` silently skips it (`u.item == NULL`).
- **Global dtor registration is source-order dependent:** `global_value_decls` (`gen.c:12648-12662`, `13280-13292`) is populated during codegen, so `main() { g.x = 1; } C g;` (global declared *after* `main`) or an `extern`-only use from another TU never registers `__cy_greg`. Collect globals in a pre-pass before emitting functions.

> **Verification:**
> - *Throw cleanup for non-class `owned` locals* — **🔍 Code-only, confirmed.** `defer_shadow_thunk_item` (`gen.c:3129`) returns `NULL` unless the operand is a pointer to a named class, and the call site comment at `gen.c:13068` says so explicitly ("No-op for non-class `release(p);` shapes").
> - *midopt pruning* — **⚠️ Symptom is real, attributed cause is wrong.** A global `C g;` touched only via `g.x = 1;` **does** run `~C` (not pruned). But dtors of **arrays of class type** are missing everywhere, **including at `-O0` (no midopt)**: `C ga[2];` (global), `class Outer { C arr[2]; }` as a local or via `new`/`delete` — none run `~C`. Only a *global* `Outer` with an array field ran them. So the root cause is in gen/check's array-of-class destruction, not just `midopt_keep_dtors_on_class`; the midopt `TM_ARR` gap may be a second layer once gen is fixed.
> - *Source-order registration* — **✅ Confirmed** (with corrected repro). The literal `main() { g.x = 1; } C g;` is just an undeclared-identifier error. The real case is `extern C g; int main() { g.x = 1; } C g;` → `~C` never runs, at `-O2` and `-O0`.

> **FIXED.** Non-class `owned` locals get throw cleanup via `cy_defer_push_ix` / `cy_defer_set` / `cy_defer_free` (`bugs/064-owned-local-throw-unwind.cy`); `midopt_keep_dtors_on_class` unwraps `TM_ARR` fields (`bugs/065-array-field-and-late-global-dtors.cy`); `func_uses_global_values_p` checks global types directly so late `extern` globals register `__cy_greg` (also in `bugs/065`).

---

## 2. Ownership analyzer (`src/ownership.c`)

`ownership.c` grew from ~4,100 to ~6,660 lines on this branch. Its biggest structural issue is that the lattice meet and alias/holder model aren't closed under the operations added on top of them.

### 2.1 The `state_meet` join is unsound and non-associative
- **Where:** `src/ownership.c:762-793`, `1022-1034`
- `meet(OS_LENT, OS_RELEASED)` returns `OS_DETACHED`:
  ```c
  char *p = malloc(8);
  if (a) h(p);                 // p: Lent
  if (b) foo(); else free(p);  // join(Lent, Released) -> Detached
  use(p);                      // MISSED UAF on !b path
  ```
  Replacing `use(p)` with `free(p)` produces a **false hard "double-free risk" error** on the path where `p` was only lent.
- Worse, it's **non-associative**: `meet(meet(Lent, Owned), Released) == Detached`, whereas `meet(meet(Owned, Released), Lent) == MaybeOwned` — so results depend on `bb->preds` order (`:4447-4450`).
- `meet(OS_MAYBE_OWNED, OS_RELEASED)` stays `OS_MAYBE_OWNED`, losing "freed on some paths".
- **Fix:** define a proper finite-height semilattice with an explicit partial order and associative/commutative/idempotent join (e.g. a bitset of path facts: `MayOwn`, `MayBeFreed`, `MayBeMoved`, `Escaped`), rather than ad-hoc pairwise enum cases.

> **✅ Confirmed** (`state_meet` is now at `ownership.c:769`). The `use(p)` version compiles with no diagnostic; the `free(p)` version gives `error -- double-free risk: \`p\` was already escaped (detach/return/store) on this path`. Small correction to the associativity example: `meet(Owned, Released)` is `OS_MAYBE_FREED` (not `MaybeOwned`), and `meet(MaybeFreed, Lent)` then yields `OS_MAYBE_OWNED` — so the two orders give `Detached` vs `MaybeOwned` and the non-associativity conclusion stands. `meet(MaybeOwned, Released) == MaybeOwned` confirmed by reading.

> **FIXED.** `state_meet` / `state_meet_c` now use a 4-bit powerset lattice over `{OWN, GONE, FREED, LENT}` with a canonical decode (`bits(state(bits(s))) == bits(s)`), making the join associative, commutative, idempotent and monotone regardless of predecessor order. Added `OS_MAYBE_OWNED_FREED`, `OS_MAYBE_OWNED_LENT`, `OS_MAYBE_FREED_LENT` and `OS_MAYBE_ANY_LENT`: `Lent + Released` and `Detached + Released` now warn on later reads (maybe-UAF) and later releases (double-free risk warning, not a hard "already escaped" error), without false leak reports when all owning paths were lent. Regression: `cy-validate/diag/ownership-lattice.cy`.

### 2.2 Alias-group members bypass transfer rules, and `b = a` is treated as a move
- **Where:** `src/ownership.c:2306-2346`, `2627-2641`, `2774-2807`, `3133-3141`, `5196-5226`
- An alias `b` (`b.alias_root == a`) sits in `OS_DETACHED` while live. `take(b)` to an `owned` parameter, `return b;`, `throw b;`, and `g = b;` only check `OS_OWNED`/`OS_LENT`/`MaybeOwned` and never forward to `alias_root` → `owned auto a` still gets a scope-exit `delete a` (**double-free**), or a false leak warning + lost `returns_owned_p` summary.
- `transfer_assign` Case B (`:2306`) treats `lhs = rhs` between two tracked candidates as an ownership *move* (`rhs → OS_DETACHED`, `unsafe_escape_p = 1`). For `owned auto a = ...; Box *b = 0; if (c) b = a;`, this detaches `a` without nulling it, suppressing `a`'s cleanup while `b` (`da_only_p`) isn't leak-checked → **leak**. And `p = p;` falls into Case C (`rhs_idx == lhs_idx` fails Case B) and detaches `p` → false double-free error on `free(p)`.
- Repointing an alias (`b = a; b = other;`) sets `sc[b].bad = 1` in `compute_alias_groups`, so `b.alias_root = -1`; then `delete other; delete b;` is a **silent double-free**.
- **Fix:** canonicalize every escape/release/use of an alias member to its `alias_root`; distinguish plain C pointer copies (new alias) from `move` (ownership transfer) in `transfer_assign`.

> **✅ Confirmed** (all compiled with no diagnostics unless noted, run with `-fobject-guards`):
> - `owned auto a = new Box(); Box *b = a; take(b);` → `~Box` runs twice, `double free of object`.
> - `owned auto a = ...; Box *b = 0; if (c) b = a;` → `CY_MEM_STATS: 1 objects alive at exit` (leak).
> - `b = a; b = other; delete a; delete other; delete b;` → `double free of object` at runtime, nothing at compile time.
> - `p = p;` — **only for the C/malloc path**: `char *p = malloc(8); p = p; free(p);` gives the false `double-free risk ... already escaped` error. The class version (`Box *p = new Box(); p = p; delete p;`) compiles and runs cleanly.

> **FIXED.** Added a flow-sensitive alias root (`candidate_t.cur_root`, tracked as `root_in`/`root_out` over the CFG): `take(b)`, `take(move b)`, `return b`, `throw b` and `g = b` act on the owning root, and repointed aliases (`b = a; b = other;`) track the object they name on each path. In `transfer_assign`, `p = p;` is a no-op, and assignment into a non-owning (`da_only_p`) local borrows rather than detaching an `owned` source. Plain C copies/field stores are distinguished from `return`/`throw`/`detach` via `escaped_away_p`, so `buf = tmp; free(tmp);` and `c.Last = b; delete b;` stay legal; single-write aliases (`T *info = (T *) i;`) propagate null-test narrowing to their root (`if (info) free(info);` infers `PA_RELEASES`). Regressions: `cy-validate/diag/ownership-lattice.cy`, `bugs/071-ownership-alias-and-move.cy`.

### 2.3 Borrowed parameters and `owned` sinks leak/double-free across functions
- **Where:** `src/ownership.c:2411-2439`, `2627-2641`, `3091-3148`
- `check_borrowed_param_given` is only called for `PA_TAKES` call arguments. `void f(Box *p) { owned Box *g = move p; }`, `return move p;`, and `throw p;` all compile with no error, while summary inference falls back to `PA_DEFAULT` (borrowed) → caller frees `p` after `g` already freed it.
- In `transfer_call`, `pa == PA_TAKES` only handles `OS_OWNED`/`OS_LENT`/`MaybeOwned`:
  ```c
  take(move b);
  take(b);      // no error: b is OS_DETACHED, callee frees it again
  delete b;
  take(b);      // no error: b is OS_RELEASED, passed to owned param
  ```
- **Fix:** reject moving/returning/throwing a non-`owned` parameter unless the function's contract takes ownership, and diagnose `Released`/`Detached`/`Moved` arguments to `PA_TAKES`.

> **✅ Confirmed.** `void f(Box *p) { owned Box *g = move p; }` + caller `f(b); delete b;` compiles silently and fails with `double free of object`. `Box *g2(Box *p) { return move p; }`, `take(move b); take(b);` and `delete b; take(b);` all compile with zero diagnostics.

> **FIXED.** `PA_TAKES` now diagnoses `OS_RELEASED` (UAF), `os_may_dangle_p` (maybe-UAF), `OS_MOVED`, and `OS_DETACHED` (already handed over vs. missing `move`). `check_borrowed_param_given` also runs on `N_SPEC_DECL` initializers (`owned Box *g = move p;`) and `return move p;`, and `check_borrowed_param_handoff` rejects `throw p;` / `throw move p;` / `detach p;` on borrowed parameters. Regression: `cy-validate/diag/ownership-lattice.cy`.

### 2.4 `DEREF_GUARD_SAFE` elides null checks on nullable `OS_OWNED` pointers
- **Where:** `src/ownership.c:3301`, `3616-3620`; `src/gen.c:8562`, `8695-8697`; `src/midopt.c:4031`
- `N_SPEC_DECL` sets `c->state = OS_OWNED` whenever `has_init || c->managed_p` — including `owned Box *p = NULL;` and `Box *p = make_box();` where `make_box()` can return `NULL`. `DEREF_GUARD_SAFE` then tells `gen` to omit the null guard, and `midopt` skips re-checking `SAFE` nodes → **raw SIGSEGV instead of `NullException`**.
- **Fix:** `Owned` must not imply non-null. Only stamp `DEREF_GUARD_SAFE` when nullness is separately proven (e.g. initialized by `new`, or dominated by a non-null check).

> **✅ Confirmed.** `Box *p = make_box(0); int v = p->V;` inside `try { } catch (NullException e) {}` dies with `SIGSEGV at 0x0` instead of being caught. `owned Box *p = NULL; return p->V;` also SIGSEGVs at `-O0` (it does get a compile-time "definite null dereference" warning, so the `make_box` case is the more important one — no warning there).

> **FIXED.** `DEREF_GUARD_SAFE` now also requires `c->nonnull_p` (initializer is `new`, and `mark_nullable_writes` clears it on any non-`new` assignment in the function) plus `!addr_taken_p && !out_written_p`. Regression: `bugs/070-owned-maybe-null-deref.cy`.

### 2.5 Shared sticky `warned_p` masks real errors
- **Where:** `src/ownership.c:1328`, `1389-1408`, `2644-2668`, `2936-2964`, `4706`, `4715-4720`
- The diagnostic replay visits blocks in **BB-creation order** (outer merge blocks before inner `if` bodies), and a single `warned_p` bit gates *all* diagnostics on a candidate. If an outer `return;` emits a "potential leak" warning first, a later definite `delete p; delete p;` error is silently suppressed. `try_synthesize_auto_release` setting `warned_p = 1` has the same masking effect.
- **Fix:** track warned state per `(candidate, diagnostic_kind)` (or per AST node), and don't let leak warnings suppress UAF/double-free errors.

> **✅ Confirmed.** `char *p = malloc(8); if (c) return; free(p); free(p);` reports only the leak warning on the early return; the definite double-free is dropped. The same body without the early return reports `error -- double-free`.

> **FIXED.** Split `leak_warned_p` out of `warned_p`: leak warnings and synthesized auto-releases set `leak_warned_p`, so they no longer suppress later UAF / double-free errors.

### 2.6 Smaller analyzer bugs with concrete fixes
- **`func_might_return_owned_inline` always returns 0** (`src/ownership.c:5033-5053`): `N_BLOCK` is `[labels, items]`, but it loops over `NL_HEAD(block->u.ops)` (labels), and reads `NL_EL(ret->u.ops, 0)` (labels) instead of `1`. So `char *make(int n) { return (char *)malloc(n); }` is classified as trivial (`returns_owned_p = 0`) and callers never track the result.
- **`defer { ... }` block form is ignored** (`src/ownership.c:3407-3470`): only bare `N_DELETE`/`N_CALL` bodies are recognized. `owned char *p = ...; defer { free(p); }` leaves `unsafe_escape_p == 0`, so a **second `free(p)` is synthesized**. Also, an inner-block `defer delete p;` marks `p` `OS_DETACHED` at the `defer` statement rather than at block exit (missed UAF after the block), and the `return` skips recursing into `body` despite the comment.
- **`try`/`catch` edges** (`src/ownership.c:4194-4260`): handlers only get edges from `entry_bb` and explicit `N_THROW`s (missing throws from callees and runtime guards), while the `entry_bb → handler` edge downgrades `try { delete p; throw ...; } catch (...) {}` to `MaybeFreed` (false potential-leak warning). `catch_all_p` only matches the literal name `"Exception"`, missing user base classes derived from `Exception`.
- **`N_DELETE` operand not analyzed** (`src/ownership.c:2899-2981`): `free(p); delete p->next;` misses the UAF on `p`, and `delete p` never checks `da_state` for uninitialized `p`.
- **FAM bound recovery is flow-insensitive** (`src/ownership.c:6005-6232`): a conditionally executed larger `malloc` sets `nels` at the join, stamping `elide_oob_p` on paths where only the smaller buffer was allocated.
- **`ow_moved_into_receiver`** (`src/ownership.c:3059-3063`): clears `owned_by` on *any* pointer-returning method (`l.Get(0)`, `l.First()`, `l.Filter(...)`), losing element-lifetime tracking after `delete l`.
- **`if (p)` after conditional `delete p`** (`src/ownership.c:765-769`, `4041-4053`): narrowing only fires on the null edge, so `if (c) delete p; if (p) use(p);` warns UAF even though `delete` nulls `p` (contradicts `12-memory.md:134`).

> **Verification of 2.6:**
> - `func_might_return_owned_inline` — **✅ Confirmed.** `char *make(int n) { return (char *)malloc(n); }` + `char *q = make(4);` → no leak warning; the two-statement version of `make` gets `leak: q allocated by make()`.
> - `defer { free(p); }` — **✅ Confirmed.** `owned char *p = malloc(8); defer { free(p); }` compiles silently and aborts with `free(): double free detected`. (Inner-block `defer delete` timing not separately tested.)
> - `try`/`catch` — **✅ Confirmed.** `try { delete p; throw new AppErr("z"); } catch (AppErr e) {}` gives a false "potential leak". Missing callee-throw edges: `try { free(p); thrower(); } catch (MyErr e) { free(p); }` compiles silently and double-frees at runtime. (With `delete` instead of `free` it's harmless because `delete` nulls `p`.) `catch_all_p` literal-name match confirmed at `ownership.c:4236`.
> - `N_DELETE` operand — **✅ Confirmed.** `delete p; delete p->next;` and `Node *p; delete p;` both produce no diagnostic.
> - FAM bound recovery — **🔍 Not verified** (no repro attempted).
> - `ow_moved_into_receiver` — **✅ Confirmed.** `l->Add(move b); delete l; return alias->V;` → `error -- use-after-free`; inserting `Box *first = l->Get(0);` before `delete l` makes the error disappear.
> - `if (p)` after conditional `delete` — **✅ Confirmed.** `if (c) delete p; if (p) use(p);` warns "use after free ... deleted on some paths".

> **PARTLY FIXED:** `func_might_return_owned_inline` (now `subtree_returns_acquire_p`), `defer { ... }` double-free (`defer_mark_releases`, `bugs/069-defer-block-release.cy`), `N_DELETE` operand recursion + uninitialized-`delete` warning, `ow_moved_into_receiver` (`ow_hands_out_p`), `if (p)` after conditional `delete` (`nonnull_decl` + `ow_delete_nulls_p`), and `try`/`catch` pre-statement throw edges (`ow_may_throw_p`), typed throw matching (`ow_catch_matches`), and removal of the unconditional `entry_bb → handler` edge.
>
> **FIXED (third pass — all §2.6 leftovers).** Inner-block `defer delete p;` now keeps `p` valid inside the block and releases it at block end via a synthetic `N_DEFER` block-exit marker (`defer_pending_p` suppresses false leak warnings on early returns without hiding `overwrite_p`). `ow_catch_all_selector_p` recognizes user `Exception` subclasses as catch-all when every exception class in the TU derives from them (note: with `<exception-prelude>` present, `NullException` & co. don't derive from a user base, so `catch (AppErr)` correctly stays non-catch-all there). FAM bound recovery (`ow_fam_analyze_func`) now runs a flow-sensitive dataflow over the function CFG: bounds are used only when every reaching path agrees on the same constant allocation size, closing the conditional-`malloc` unsound elision. Regressions: `cy-validate/diag/ownership-leftovers.cy`, `bugs/072-ownership-leftovers.cy`.

---

## 3. Collections, exceptions & concurrency runtime (`include/`)

### High / Medium
- **Data race → OOB heap write in `cy_exc_throw_obj`** (`include/cyexc.h:374-397`): the field-offset cache (`off_type`, `off_msg`, `off_file`, `off_line`, `off_inner`) is plain `static`, while everything else in `cyexc.h` is `_Thread_local`. Two threads throwing different exception classes can write `file`/`line` at another class's offsets. Make the cache `_Thread_local` (or precompute offsets in `cy_typeinfo_t`).
- **Self-overwrite double-free in owning `Set`/`Map::Set`** (`include/list.h:338-347`, `include/map.h:483-498`): `l.Set(i, l.Get(i))` (or `move` of an `unowned` alias of the slot) deletes the old element and stores the dangling pointer right back. Guard `if (*(this->data + index) == item) return;` like `dict_object_set` does (`dict.h:462`).
- **`Map::TryAdd` leaks owned args on duplicate key** (`include/map.h:503-509`): `if (this->table[slot] >= 0) return false;` returns without consuming `key`/`val`. Also `Map::GetOrAdd` and `Map::AddOrUpdate` (`:557`, `:573`) lack `owned_if` annotations, allowing double ownership.
- **`List::InsertRange` raw-copies pointers** (`include/list.h:483-524`): `InsertRange` memcpy's pointer bits + `__adopt` (a no-op for `T*`) without clearing `other`, so two owning lists delete the same objects. `Concat`/`AddRange` call `Add(*(other->data + i))` without `move`. Also `List(T firstItem)` (`:144`) is missing `owned_if(0)`.
- **Rethrow uses dangling `msg`/`file`/`line` after a nested catch** (`include/cyexc.h:233-248`, `347-361`): `cy_exc_rethrow_handler` restores `{obj, free_fn}` from the handler entry but not `msg`/`file`/`line`, which the inner catch overwrote and freed. Save all four in `cy__exc_handlers`.
- **`DictArena` is unaligned** (`include/dict.h:61-67`): `dict_alloc` bumps `used` by exact byte counts. After `dict_strdup_arena` of a non-multiple-of-8 string, `DictValue` headers and `double`/`int64_t` fields are misaligned, making `__atomic_*` on `h->rc` undefined behavior (and `SIGBUS` on strict-alignment targets). Round allocations up to `_Alignof(max_align_t)`.

> **Verification of §3 High/Medium:**
> - `cy_exc_throw_obj` offset cache — **🔍 Code-only, confirmed** (`cyexc.h:374-375` are plain `static`; `off_type` is also published without any ordering, so a reader can see the new `off_type` with old offsets). Only matters with multiple threads throwing.
> - `List::Set` self-overwrite — **✅ Confirmed.** `l.Set(0, l.Get(0))` on `List<owned Box*>` compiles silently, runs `~Box` immediately, and the list dtor then hits `double free of object`. `Map::Set` has the same shape (`destroy_val_at` before store, `map.h:494`).
> - `Map::TryAdd` — **✅ Confirmed.** A duplicate-key `TryAdd(1, move b)` leaks `b` (`1 objects alive at exit`). The analyzer itself already flags it when compiling `map.h:503` ("the `owned` parameter `val` is still held at this return"), so it's been warning on every user of `Map<..., owned T*>`. `GetOrAdd`/`AddOrUpdate` lacking `owned_if` confirmed by reading.
> - `InsertRange`/`AddRange` — **✅ Confirmed.** Both `b.AddRange(&a)` and `b.InsertRange(0, &a)` between two `List<owned Box*>` → `double free of object` at exit. `List(T firstItem)` missing `owned_if(0)` confirmed by reading (`list.h:144`).
> - Rethrow after nested catch — **✅ Confirmed.** Catch `AErr`, run an inner `try/catch (BErr)`, then `throw;` → `Unhandled AErr: �R������message-that-is-longish at t35.cy:4` (garbage message from the freed inner exception, and the inner throw's line instead of the outer one).
> - `DictArena` alignment — **🔍 Code-only, confirmed** (`dict.h:62-68`, no rounding).

> **FIXED (all six).** `_Thread_local` offset cache in `cy_exc_throw_obj`; `List::Set`/`Map::Set` identity guards; `Map::TryAdd`/`GetOrAdd`/`AddOrUpdate` `owned_if` + hit-path release; `List::AddRange`/`Concat`/`InsertRange` move out of owning sources; `cy__exc_handler_entry` saves/restores `msg`/`file`/`line` on rethrow; 8-byte `DictArena` alignment. Regressions: `bugs/067-collection-ownership-edges.cy`, `bugs/068-template-param-address-class-value.cy`.

### Lower severity / pre-existing in touched code
- **`c2m__list_str_new` allocates 16 bytes for a 24-byte `List<String>`** (`include/cstring.h:1033-1050` vs `include/list.h:110-114`): `_owns_ptrs` is missing, so `~List<String>()` reads 4 bytes past the allocation (currently masked from deleting Strings only because `is_pointer<String>()` is 0). Its OOM path also leaks the `c2m__obj_live` count and leaves a stale `c2m__mt_tab` entry.
- **`cy_hash.h`** (`:91-163`): lazy global seed (`cy_hash_state`/`cy_hash_seeded`) races on first concurrent table creation; `cy_hash_load64`/`uint32_t*` casts violate strict aliasing and mix native-endian aligned loads with little-endian tail loads (big-endian hosts hash identical keys differently by alignment); `cy_hash_str(NULL)`/`map_eq_strkey` treat `NULL` and `""` as distinct, contradicting `03-strings.md:95,135`.
- **`CY_MEM_STATS` counter underflow:** `cy_obj_note_free` (`cyexc.h:735-739`) decrements `c2m__obj_live` even for untracked pointers (`-fno-exceptions` `new` or plain `malloc`), wrapping `size_t` to `SIZE_MAX`. Also `src/jitrunner/mir-bridge.c:19-21` includes `dict.h` before `cstring.h`, disabling `DICT__COUNTING`.
- **Refcount atomics:** `c2m__str_ref`/`c2m__str_unref` (`cstring.h:142,198`) do a plain non-atomic load of `h->rc != C2M__STR_IMMORTAL` alongside atomic RMWs (TSAN/C11 race), and `rc` wrapping to `0xffffffff` silently immortalizes a String.
- **Fibers:** `go f(f"req-{i}")` (`gen.c:14594-14621`, `check.c:11671-11683`) passes raw `String`/`dict` pointers to the spawned fiber without holding a reference, so the caller's loop release frees them under the fiber. And `cy_sched_shutdown` (`cyfiber-arena.h:55-59`, `cyfiber.h:447-448`) calls `cy__fiber_arena_hook(..., 2)` *before* swapping `f->arena` into TLS, sweeping the caller's arena instead of the unfinished fiber's.

> **Verification of §3 lower severity (all 🔍 code-only, all match the code):** `c2m__list_str` is `{char**, int, int}` (16 bytes) vs `List<T>`'s extra `_owns_ptrs` (24 bytes), and the OOM path at `cstring.h:1049` frees `lst` after bumping `c2m__obj_live`/`mt_put`. `cy_obj_note_free` decrements `c2m__obj_live` for untracked pointers ("track it even if it wasn't seen at alloc"). `mir-bridge.c:19-20` includes `dict.h` before `cstring.h`, so `DICT__COUNTING` is `0` there. `c2m__str_ref`/`unref` read `h->rc` non-atomically before the atomic RMW. `N_GO` (`gen.c:14595`) passes args as raw I64 with no share, and `check.c:11678` explicitly allows `TM_DICT`/String. `cy__fiber_arena_hook(op=2)` runs `c2m_obj_cleanup`/`c2m_str_cleanup` *before* `cy__fiber_arena_xchg`. `cy_hash.h` items not checked.

> **FIXED.** 24-byte `c2m__list_str_new` (+ OOM count fix); `c2m__obj_count`/`uncount` prevents `c2m__obj_live` underflow; `mir-bridge.c` includes `cstring.h` before `dict.h`; atomic `rc` loads; `go` String/`dict` args hold a reference via `rcmask`; `cy_sched_shutdown` swaps the fiber arena in before sweeping. On 2026-12-18, `cy_hash.h` also gained serialized key generation, aliasing-safe little-endian loads, and equal hashing of `NULL` / `""`; `Map` and `Set` key equality now follows the same rule (`bugs/077-hash-null-empty-and-threads.cy`).

---

## 4. `values.c`, `parser.c`, driver & MIR

- **`values.c` fixpoint cap can unsoundly elide copies** (`src/values.c:788-803`): the forward/backward loop is capped at 64 passes. If it hasn't converged, it still runs the `final_p` pass and marks `last_use_p` moves from under-approximated liveness → turning a needed deep copy into a bitwise move (double-free/UAF). If the cap is hit, bail out of move elision for that function. Also, functions with `try`/`goto` still bail out entirely (`:163`), as noted in `strict-memory-design.md`.
- **Generic mangling collision** (`src/parser.c:2836-2842`): `"_" + "owned" + type` has no separator, so `List<ownedWidget*>` and `List<owned Widget*>` both mangle to `__generic_List_ownedWidgetP` — whichever is instantiated first fixes `owned_spec_mask` for both. Use a distinct separator (e.g. `_Owned_`) or mangle from a structured type key.
- **`owned` lookahead misses primitive types** (`src/parser.c:3775`, `8574`): `parse_generic_type_arg` omits `T_INT`/`T_LONG`/etc. (`List<owned int*>` backtracks into a confusing error), and `param_type_list` omits `unsigned`/`signed`/`short`/`float`/`double` (`void f(owned unsigned char *p)` fails to parse).
- **Driver continues after ownership errors** (`src/classyc.c:1506-1533`): unlike `check`, `n_errors > n_error_before` after `ownership_run` still runs `midopt_run` and `gen_mir`. Skip codegen on ownership errors, and update the stale "Today: observation only" comment. Also, `-fno-ownership` (`ownership.c:6586-6598`) misses `move x` through function pointers (`fp(move x)`), nulling `x` even though `12-memory.md:148` says it stays readable.

> **Verification of §4:**
> - `values.c` 64-pass cap — **🔍 Code-only, confirmed** (`values.c:787-801`: after the loop, the `final_p` pass runs regardless of whether `v->changed` is still set).
> - Generic mangling collision — **✅ Confirmed, and worse than described.** With `class Widget` and `class ownedWidget` both declared, `List<owned Widget*> a; List<ownedWidget*> b; b.Add(w);` gives `incompatible argument type for pointer type parameter` *and* `` `w` is lent ... the parameter is `owned` `` — `b` is literally the `Widget` owning specialization.
> - `owned` lookahead — **✅ Confirmed.** `void f(owned unsigned char *p)` and `List<owned int*>` are both syntax errors.
> - Driver continues after ownership errors — **✅ Confirmed, lower impact.** `midopt_run`/`gen_mir` still run, but `-eg` doesn't execute and `-S`/`-c` don't write output when `n_errors > 0`, so the cost is wasted work (and a crash risk in gen on bad state), not wrong binaries. Stale "observation only" comment confirmed at `classyc.c:1506`.
> - `-fno-ownership` `fp(move x)` — **not verified.**
>
> **FIXED (driver items, third pass).** `src/classyc.c` now skips `gen_mir` when `ownership_run` emits errors (and its stale "observation only" comment is rewritten), while still running `midopt_run` so definite-trap safety diagnostics elsewhere in the file aren't masked. `ow_lite_note_moves` under `-fno-ownership` now reads `owned` parameter attributes from function-pointer types (`fp (move x)` leaves `x` readable). Regression: `bugs/073-fno-ownership-indirect-move.cy`.
>
> **FIXED (2026-12-18).** `values.c` runs its final move-elision pass only after convergence; hitting the 64-pass cap now conservatively keeps copies and gives a specific `-Wcopy` explanation. Generic ownership uses the distinct `Owned_` mangled prefix (including demangling and view conversion), and `owned` lookahead accepts the primitive types supported by the grammar (`bugs/076-owned-parser-and-mangling.cy`). The `try`/`goto` analysis bailout remains the conservative behavior specified for the future strict-memory work.

### MIR (`ext/mir`)
No machine-code miscompilations found in the diff. Minor items:
- `debug_note_dead_store` (`mir-gen.c:12367-12388`) marks frame variables `<optimized out>` even when a *later* live store overwrites the same slot, or when the dead store was to a compiler scratch slot in the `fp` area.
- `read_insn_code_compat` (`mir.c:5602-5605`, `7093-7100`) adds `2` and truncates `uint64_t` to the 32-bit enum before range-checking; validate `attr.u < MIR_INSN_BOUND` in `uint64_t` first and reject `version < 1`.
- `combine_rotate` (`mir-gen.c:8275`): `c1 + c2 != width` can signed-overflow on hostile constants; write `c2 != width - c1`.
- `debug_source_reg` (`mir-gen.c:12325-12340`) does O(debug_vars) `strlen`/`strncmp` per VAR operand across multiple full-function scans under `-g -O2`; cache the resolved source reg per `MIR_reg_t`.
- The new x86-64 `rotl64`/`rotl32` patterns (`mir-gen-x86_64.c:1711-1714`) look correct by inspection but still need a hardware/CI run on x86-64 (including `r8`–`r15`).

> **Verification (MIR):** spot-checked two items, both **🔍 confirmed**: `combine_rotate` has `c1 + c2 != width` (`mir-gen.c:8275`), and `read_insn_code_compat` (`mir.c:5603`) adds 2 and casts to the enum with no bounds or `version < 1` check. The other MIR items weren't verified. Note the host here is x86-64 and the full test suite runs on it, so the rotate patterns are getting exercised on hardware.
>
> **FIXED (2026-12-18).** Rotate validation uses `c2 != width - c1`; binary reads reject versions outside 1–3 and out-of-range instruction codes before conversion; source-register lookups are cached per function; dead-store debug handling respects later live stores and variable extents. The x86-64 C test suite and a `-g` AOT round trip pass.

---

## 5. Maintainability & docs hygiene

- **`src/ownership.c` has significant archaeological layers:**
  - The 150-line file header (`:58-151`) still describes a "planned" state machine and "first-stage implementation: walk the AST, count auto-defer candidates", and `ownership_run` (`:6468`) still claims "Returns the number of errors emitted (always 0 today)".
  - Dead types from the planning phase: `ownership_state_t`, `RP_*`, `ownership_resource_pair_t` (`:168-188`).
  - Dead structured-walker code now unreachable because `cfg_build_node` strips control flow out of effect lists: `analyze_if`, `analyze_loop_body`, `state_widen_owned_to_maybe`, and the `N_IF`/loop/`N_SWITCH`/`N_TRY` arms in `analyze` (`:1056-1061`, `3151-3214`, `3337-3377`).
  - `owstate_name` (`:733-745`) omits `OS_MAYBE_RELEASED` (prints `"?"` in `-v`/`-fownership-report`).
- **Analyzer performance / long-lived-process hazards:**
  - `cand_lookup` (`:1004-1013`) is an O(N) linear scan over all candidates (including holders) per AST node and CFG predecessor; a `decl → index` hash map (or stopping at `holders_start`) would remove the quadratic behavior.
  - `for_out_stores`/`ow_identity_call_arg`/`holder_callee_effect` re-walk callee bodies recursively on *every* dataflow pass and replay without caching.
  - Static 4096-entry tables `ow_warn_once_p` / `ow_alias_moves` (`:2386-2453`) are never reset across functions or TUs: stale `node_t*` keys can collide with new AST allocations in the LSP, and after 4,096 process-wide moves `ow_note_alias_move` silently stops recording (causing `gen.c:14926` to null pointers the analyzer treats as readable).
  - `summary_install` allocates `param_attrs` with `reg_malloc` (`:1668`) while `ownership_run` just truncates `func_summaries` (`:6487`), growing memory across recompilations.
  - Both `cfg_dataflow` (`:4394`, 100-pass cap) and the summary worklist (`:6517`, `4 * nfuncs + 16` cap) stop silently on non-convergence; at minimum log a warning under `-v` and degrade conservatively.
- **Docs drift:**
  - `newdocs/known-issues.md:3-7` still says "Rechecked on 2026-12-13 (`oop` branch...)" and "all 47 exit 0" vs README's 55/55, and lists as unimplemented several things this branch added.
  - `DOC/TYPE_KIND.md` still says `List<Owns>` with a releasing dtor is a compile error, predating `values.c`'s by-value deep-copy/move support.

> **Verification (§5, spot-checked):** `owstate_name` has no `OS_MAYBE_RELEASED` case (enum at `ownership.c:716`) → prints `?`. `ow_warn_once_p`'s `static node_t seen[4096]` and `ow_alias_moves[4096]` have no reset anywhere in the file. `known-issues.md:3-7` still has the 2026-12-13 `oop` branch / "all 47 exit 0" text. Performance items and `TYPE_KIND.md` weren't checked.
>
> **FIXED (`ownership.c` items, third pass).** Rewrote the top-of-file source documentation (architecture, powerset lattice proof, alias/`=`/`delete` semantics, and editor gotchas); removed planning-phase types (`ownership_state_t`, `RP_*`, `ownership_resource_pair_t`) and unreachable structured-walker code (`analyze_if`, `analyze_loop_body`, `state_snapshot`/`restore`/`merge_from`, `state_widen_owned_to_maybe`, dead control-flow arms in `analyze`); `owstate_name` covers all states; `cand_lookup` is O(1) via a per-function `decl → idx` hash table; `ow_warn_once_p` is per-function and `ow_alias_moves` is a dynamically sized per-TU VARR (no 4096 cap or stale cross-TU pointers); `ow_out_store_src` and `ow_identity_call_arg` (`ow_returns_only_p`) are memoized per TU; `cfg_dataflow` logs under `-v` if it ever hits its pass cap; `bb_new` zeroes all state pointers. `holder_callee_effect` retains its bounded depth-3 walks. The collection, known-issues, and `TYPE_KIND.md` prose was refreshed on 2026-12-18.

---

## Suggested order of attack

1. **Stop runtime memory corruption first (§1, §3):** `move` on RC handles, `c2m_str_detach` mark, `c2m_rc_delete` + returned-dict sharing, local struct field stores, `detach` on `dict`, `List<owned T*>::Set` self-overwrite, `Map::TryAdd`/`GetOrAdd`, `List<String>` allocation size, and `_Thread_local` on the `cy_exc_throw_obj` offset cache. Add targeted `cy-validate/diag/` tests for each (especially loops with `CY_MEM_STATS=check`).
2. **Make `ownership.c` sound before adding `-fstrict-memory` (§2):** replace `state_meet` with an associative bitset join; route alias-member operations through `alias_root` and stop treating `=` as `move`; block borrowed-param escapes and `Released`/`Detached` `owned` args; decouple nullness from `OS_OWNED` for `DEREF_GUARD_SAFE`; split `warned_p` by diagnostic kind; fix `func_might_return_owned_inline`, `defer {}`, and `N_DELETE` recursion.
3. **Close the unwind/pruning and concurrency gaps (§1.7–1.8, §3):** non-class `owned` throw cleanup, `midopt` global/array dtor seeding, global-ctor/dtor pre-pass, fiber argument ref-holding and shutdown hook order.
4. **Pay down the `ownership.c` structural debt (§5)** before building Tier 2/3 of `-fstrict-memory` on top of it — the planned `midopt` borrow checker will be much easier to keep sound once the underlying lattice and alias invariants are airtight.

> **Verification note on the order of attack:** the plan holds, with two adjustments from the checks above. In step 1, `detach` on `dict` can drop to a warning-level fix (no UAF found), and `c2m_rc_delete`/returned-dict sharing is a memory-pinning fix rather than a corruption fix. In step 3, "`midopt` global/array dtor seeding" should become "array-of-class destructors in gen", since they're missing at `-O0` too. Also add `Map::Set` self-overwrite, `List::AddRange`/`Concat`/`InsertRange`, and rethrow `msg`/`file`/`line` to step 1; each was reproduced as a runtime double-free or garbage output.

---

## Remaining after the 2026-12-18 fix pass

All concrete correctness findings in this review are fixed. The final pass covered the `values.c` convergence cap, owned generic parsing/mangling, `cy_hash.h`, all five MIR minor items, `Map::AddOrUpdate` self-replacement, ownership-transferring `Map::Merge`, the extra global `for-in` String share, and `go` argument-reference cleanup on spawn failure, normal completion, and scheduler shutdown (including parked fibers). Regressions: `bugs/074-map-owned-update-merge.cy`, `bugs/075-forin-global-single-share.cy`, `bugs/076-owned-parser-and-mangling.cy`, and `bugs/077-hash-null-empty-and-threads.cy`. Fiber exit paths were also exercised with allocator-failure injection under ASan/UBSan.

The conservative `values.c` bailout for functions with `try`/`goto` remains as specified in `strict-memory-design.md`; closing it is part of that future feature work. `holder_callee_effect` also retains its bounded depth-3 summary walks.
