# New memory model: refcounted dict (branch `new-memmodel`)

Goal: `dict` stops being an owner you must `delete` and becomes a reference-
counted handle with Python semantics, sharing the String machinery instead of
having its own. One mechanism for String and dict; the ownership analyzer goes
back to linting raw pointers.

## Semantics (Python-esque)

| Code | Meaning |
|---|---|
| `dict cfg = {...}` / `json(text)` / `new dict(N)` | a new tree; the scope holds it |
| `dict t = cfg.tags;` | another reference to that subtree: it stays alive |
| `cfg.tags = 5;` | the slot drops its reference; `t` still sees the old array |
| `t["x"] = 1;` | mutates the shared subtree: `cfg.tags` sees it (if not replaced) |
| `dict b = a;` | the same tree, a second reference |
| `a["in"] = b;` | stores a **copy** of b (unchanged: keeps trees acyclic) |
| `delete d;` | unbinds d (null); frees now if that was the last reference |
| forgetting `delete` | not a leak: released at scope exit |
| field / global / `List<dict>` | holds its own reference, released with it |

## Mechanism

- Every dict node gets the String header `{magic, rc}` (dict magic). The
  String runtime's ref/unref, scope registry (checkpoint / release_to /
  release_keeping), own/drop, global_set and collection adopt/drop/share then
  work on dict handles unchanged. unref of a dict node frees its contents and
  unrefs its children (iterative).
- Fresh trees (literal, json, new dict, copy) are tracked by the current
  scope, like a fresh String.
- A dict value stored into a local that isn't fresh (a view, an alias, a
  parameter) gets its own scope reference (`c2m_str_coll_share`).
- `return d;` takes a reference and keeps it into the caller's scope.
- `delete d;` on a local: `c2m_rc_delete (mark, d)`: if d's only reference is
  an entry of this function's scope, drop it now; then d = null.
- Slot stores keep copy-on-store; the replaced value is unref'd (not freed).

## Steps

1. Runtime: headed nodes, ref/unref, cstring dispatch on magic, delete helper,
   `new dict(N)` without the arena; live-node counter for tests.
2. gen: track fresh, share on local store, keep on return, delete, scope
   gating (allocates / assigns-tracked-id predicates), fields, globals,
   collections, channels, class copy/destroy (check predicates too).
3. Analyzer: drop dict tracking from ownership.c / check.c (leaks, views).
4. Tests: runtime probes (views survive replace, alias delete, callee delete,
   loops bounded, fields, globals, lists, returns), live-node count = 0,
   MALLOC_PERTURB; suites; benchmarks vs master.
5. Samples: remove the dict `defer delete`s added on dict-ownership.
6. Docs.

## Status (2026-12-15): steps 1–6 done, uncommitted on `new-memmodel`

- Runtime: dict nodes carry the String header (magic 0xd1c7a110); cstring's
  unref dispatches to `dict__free_node` (iterative). `c2m_rc_delete` unbinds a
  local and frees it if the scope's reference was the last one.
- Raw C API from .cy code: `dict_create_*` / `dict_value_copy` /
  `dict_deserialize_json*` results are scope-tracked like literals;
  `dict_object_set` / `dict_array_append` import as `_keep` variants (the
  container takes its own ref); `dict_destroy` / `dict_value_free` import as
  `dict_release_noop`. That balanced list.h / map.h / sqlite.h without editing
  them.
- Analyzer: all dict tracking removed; one warning remains (`delete` of a dict
  call result does nothing).
- Samples: 67 dict `defer delete` lines (added on `dict-ownership`) removed;
  val-004's pre-reassign `delete m` removed.
- Docs: DOC/readme-ownership.md §3 + cheat sheet, newdocs 11, 12, known-issues.

Verification:
- validate 98/0, diag 11/0, bugs 48/0, snippets 38/0;
  MIR c-tests 1088 / 2176 (baseline 2174); midopt audit 1515 / 1 (= baseline).
- Examples: output identical to bf8faf2 except timing/address/RSS lines.
- `CY_DICT_STATS=1` (now `CY_MEM_STATS`): 0 nodes alive at exit everywhere except classy7 and
  classy-dict (globals, by design), classy-controller-like and
  test_proto_controller (user containers storing through raw pointers: leak by
  design), and test-routes (an `owned Request*` passed to a function counts as
  escaped, so the Request itself is never freed: same on baseline).
- AOT build of rc/basics + rc/holders under MALLOC_CHECK_=3 / MALLOC_PERTURB_:
  clean, 0 alive. Fibers + Chan<dict> (rc/chan.cy): correct, 0 alive.
- Speed (rc/speed.cy vs speed-base.cy): build/parse/lookup/param within noise;
  `dict t = cfg.tags` view in a loop 18 → 31 ns.

Open:
- (done in round 2) Closures capturing a dict kept it to program exit.
- Optional: skip the share for a view local that is never stored or
  reassigned (would recover the 12 ns).

## Round 2 (2026-12-15): five changes for AI-written code, uncommitted

1. **Leaks at exit.** `CY_MEM_STATS` counts live Strings, dict nodes and `new`
   objects (cstring.h `c2m__str_live` / `c2m__obj_live`, dict.h
   `dict__live_nodes`; counted only when the variable is set). `1` prints
   the counts, `2` lists each allocation (JIT: `file:line (fn)` with `-g`),
   `check` is silent when clean and exits 70 otherwise. Globals are released
   and global class values destroyed first (gen `__cy_global_dtors` via
   atexit). Unhandled exception: not checked. All four runners use `check`;
   `MEM-ALIVE: reason` marks a deliberate leak (test-arena-keywords,
   test-new-delete, val-061, snippets/ownership).
2. **Lend by default.** A plain parameter borrows (`delete` of one is an
   error); `owned T *p` takes ownership and callers write `move x` (error
   without). `move x` of a plain pointer local into an `owned` parameter
   leaves `x` a readable, undeletable alias (gen doesn't null it:
   `ow_move_keeps_alias_p`); an `owned` local is still nulled. Warnings:
   `move x` / `new` into a borrowing parameter, a `new` used only as a call
   receiver (following fluent chains to the root). C memory keeps the body
   inference (`stream_destroy (os)`). `Split` / `ToList` results are
   acquisitions.
3. **`List<owned T*>`** (Set, `Map<K, owned V*>`, `Map<owned K*, V>`): parser
   `owned_targs` + per-specialization mask (mangled `__generic_List_ownedBoxP`),
   `__owns(i)` folds to a constant in the constructors, `owned_if(i)` element
   parameters become `owned`. `T` substitution never carries `owned`, so
   Filter/Slice/Copy views are plain lists; `List<owned T*>*` converts to
   `List<T*>*`. `List.TakeAt(i)`. `.Owns()` warns (deprecated).
4. **Raw stores**: a String or dict stored through a raw pointer is an error
   (a `move` right-hand side is exempt).
5. **Closures**: environments are `C2M__ENV_MAGIC` blocks with a handle table
   (`long size, htab; ...; count, offsets[]`); clone refs, last release unrefs,
   nested environments' handles are listed in the outer table. Event handler
   blocks (`C2M__EVT_MAGIC`) ref each inline environment on add / unshare and
   release on remove / free.

Also fixed: `is_pointer<T>` of a pointer typedef (List<ShapeP>.Owns() never
deleted); the throwing-constructor free path uncounted; ~40 samples' real
leaks.

Verification: validate 98/0, diag 11/0, bugs 48/0, snippets 38/0, examples
110 matched and 0 leaked, all with `CY_MEM_STATS=check`; MIR c-tests 2176;
midopt audit 1515 / 1 (= baseline); diagnostics vs base: no new errors, new
warnings only the three intended (val-028/060 `.Owns()`, val-061).
cchan-fibers throughput within noise once the counters were gated.

Probes: rc/owned-*.cy, rc/closure3.cy, rc/move-borrow.cy, rc/del-param.cy,
rc/qb-value.cy; sweep: memsweep.sh.

### Testing pass (2026-12-15)

New regression tests: cy-validate/diag/ownership-params.cy (lend / owned /
move, alias delete, fluent temp receiver, owning vs plain lists, `.Owns()`,
Split), diag/raw-store.cy, val-097-owned-collections (19 checks: removal,
replacement, TakeAt/Pop, views, Set/Map keys and values), val-098-closure-env-rc
(copies, nested envs, Event add/-=/Clear).

Found and fixed: functions holding no binding skipped the analysis, so
`show (new Box ())` and `new Q ().M ()` weren't reported (now any checked
`new` makes the function analysed; unchecked generic bodies stay skipped:
they crashed it); `delete x` after `take (move x)` wasn't an error (handed_p).

aot-valgrind.sh (AOT build + libasan preloaded: valgrind can't start on this
aarch64 without glibc debug symbols): every val-*, bugs/*, rc probe and 17
closure/collection examples clean, except the expected (val-019 RSS checks vs
the quarantine; compile-error probes; deliberate-leak probes; sqlite / route
section link errors, the latter the same on base). asan-canary.cy proves the
checker fires. env-threads.cy: 4 threads × 200k env copies, clean 5/5 runs.

Suites after: validate 100/0/0/0, diag 13/0, bugs 48/0, snippets 38/0,
examples 111/0/0 leaked, MIR c-tests 2176, audit 1517 / 1 (= baseline).
Diagnostics vs before: one new warning, correct (test-arena-keywords
caller_of_spawn, a MEM-ALIVE leak).

### Evasion round (2026-12-15): sketch/evade/

43 programs, one deliberate bug each (o* ownership, m* midopt); run.sh shows
what caught each (compile / runtime / leak-check / heap-only / ESCAPED).
Midopt held (audit never fired). Fixed from it:
- m01: ownership stamped `p.V` SAFE (null check dropped) though `&p` was
  taken; addr_taken_p now blocks it (val-099).
- `move p` of a borrowed parameter into an `owned` one: error.
- delete / move after a hand-off in one branch or a loop: warning (warning,
  not error: correlated conditions are correct code it can't relate).
- `owned` parameter never released: warning (also at a throw). Found a real
  leak: List.Set with a bad index dropped the owned item.
- Constant `if` conditions prune the dead arm (CFG + the syntactic checks):
  generic code branches on folded `__owns (0)` / `is_pointer<T>()`.
- Alias groups: `b = a` (casts, `void *` locals) joins a's group when every
  write to b copies the group or null, no `&`, b declared inside the root's
  scope; releasing a member releases the group (o01, m15, o05, o27).
- Holders: a call keeping a plain pointer arg in `this.F` or a global
  (callee body scan) makes `recv.F` / the global a group member; a read
  after the delete warns (o04, o16). diag/ownership-aliases.cy.
Result: compile 15, runtime 15, leak-check 1, heap-only 11, escaped 1 (o20,
a read through a Filter view: needs a run-time check, which the user
declined). Suites: validate 101, diag 14, bugs 48, snippets 38, examples
111/0 leaked, c-tests 2176, audit 1518 / 1.

### Evasion round 2 (2026-12-15): aliases and holders

23 new programs aimed at the alias groups and holders (a*), and 21 correct
programs that must compile silently and run clean (f*; run.sh verdict
quiet / FALSE-POSITIVE). The first run escaped 18 of 23 and had 2 false
positives (a method clearing or rebinding a held field). Fixed:
- **switch**: the CFG ran the body straight through and `break` had no
  target outside a loop, so nothing after a switch with a `break` was
  checked (a double `delete` after one went unreported). Now case blocks hang
  off a dispatch block, `break` leaves the switch, no `default` = skip edge.
- Alias copies through `?:` (null arms ok) and through functions whose every
  return is an unmodified pointer parameter (generic ones too); the
  same-scope rule dropped (a20: last iteration's object read via an outer
  variable).
- Holders from direct stores (`x.F = a`, `g = a`) and constructors
  (`new View (b)`); retention through another method on `this` (3 deep).
- A later call reaching the holding object (method on it, or passed on)
  ends the holder unless the callee is seen not to write the field; a
  callee that reads it after the delete warns at the call (a13). Assigning
  the holding variable, or re-running its declaration, ends it.
- `move a` into an `owned` parameter the callee always deletes releases
  a's other names (a's own state unchanged: its hand-over messages stay).
- Holders were matched by decl in delete / escape loops: `o.Next = n;
  delete n; delete o;` reported a double free (m03). Those loops skip
  holders now.
Result: a* compile 17, escaped 6 (out parameter, list owner deleted,
delete on some paths only, closure capture, delete laundered in a callee,
field alias deleted by the owner's method); o*/m* unchanged except o03,
now a compile error on the second delete; f* all quiet. Suites: validate
101, diag 14, bugs 48, snippets 38, examples 111/0 leaked, c-tests 2176,
audit 1518 / 1; corpus diagnostics unchanged outside ownership-aliases.cy.

### Evasion round 3 (2026-12-15): the last six

All six round-2 escapes are now compile-time reports (a* 23/23):
- a17 delete on some paths: new state OS_MAYBE_RELEASED, only for second
  names (alias members, holders, field borrows): Released meeting a live
  state at a join. Reads and deletes through it warn. Owning candidates
  keep the old meet (leak reporting unchanged).
- a18 closures: a lambda becomes `__closure_new_N (captured..)` (by value);
  the closure variable holds each captured object; using it after the
  delete warns.
- a19 `void *p = b; delete (Box *) p;` with b a borrowed parameter: the
  borrowed-delete error now follows locals that only copy the parameter.
- a14 out parameters: a callee whose `T **` parameter is only used as
  `*slot = <param>` makes `put (&x, a)` a write `x = a`; `&x` then isn't
  an address escape if x becomes an alias member (else it still is).
- a16 `l.Add (move a); delete l;`: an owned argument a method keeps links
  the object to the receiver; deleting the receiver releases it and its
  names. A pointer-returning method on the receiver (Pop, TakeAt) breaks
  the links.
- a22 `Box *b = o.Item; o.Reset ();`: field borrows (a local only ever
  copying the same x.F, x never reassigned); a method on x deleting
  this.F (3 calls deep) releases b (unconditionally) or makes it
  maybe-released (inside a condition); `delete o.Item` too.
Also: an `owned` parameter deleted through a local copy no longer warns
"still held" (param roots allowed for owned params).
31 f* probes quiet (two first-run reports were pre-existing: the
correlated-condition leak and the owned-param copy above). Suites:
validate 101, diag 14, bugs 48, snippets 38, examples 111/0 leaked,
c-tests 2176, audit 1518 / 1; corpus diagnostics unchanged from round 2.

### Benchmarks (2026-12-15): HEAD bf8faf2 vs the working tree

RelWithDebInfo builds in the scratchpad, JIT -O2, median of 5 alternating
runs. Runtime: sketch/bench-str b1–b7, t1, t3, t6 (scratch copies with the
`.Length()` / `.Json()` renames), classy-map-bench at N = 2M, the
dispatch bench. Every delta is inside run-to-run noise (median spread 8%):
-11% .. +3%; check values identical; peak / live memory identical. The
memory-model work changes what compiles, not the generated code's speed.
Compile time (266 test files, -c, best of 3): +4.2% total; ownership
analysis is 4.8% of compile time; worst file +21 ms. One generated function
with N objects, aliases, holders: N=800 260 ms (base 90), N=1600 941 ms
(base 328); both quadratic, the new one ~3x from the extra holder
candidates. Fixed on the way: per-delete and per-local whole-body scans
now reject cheaply, the callee scan is memoized per call, holder loops
start at the first holder.

### -fno-ownership split (2026-12-15)

Before: -fno-ownership skipped the pass, which also skipped what codegen
reads from it: `owned` locals leaked (no auto_release_call), `move` into an
`owned` parameter nulled the source (no ow_alias_moves entry: val-097
null deref), flexible-array bounds and -fobject-guards CHECK sites were
lost. 8 of 101 validate programs behaved differently.
Now -fno-ownership runs ownership_run_lite: flexible arrays everywhere, the
move rule by a syntactic call scan, the per-function analysis (final mode,
muted by the warning/error wrapper macros) only in functions with an
`owned` local, or in every function under -fobject-guards. No inference,
no diagnostics, no syntactic checks, -fauto-release / report off.
Verified: validate + bugs 149/149 same output and exit; examples 104 same,
the 7 others differ only in printed addresses or are @expect: fail
programs that now compile. Normal mode unchanged (suites, corpus
diagnostics). Speed (optimized): stress N=1600 934 ms default, 107 ms
-fno-ownership (HEAD 309); 266 files 6.7 s default, 5.9 s -fno-ownership.

### TEST/ (oggenc, sqlite3) — 2026-12-15

TEST/oggenc/Makefile and TEST/sqlite3/Makefile: `make check` builds and runs
jit, jit -fno-ownership, jit -O3 and AOT, and compares with the LLVM
test-suite reference output (gcc's). All 8 pass. `make diag` / `make time`.
The round-2 switch CFG made the definite-assignment check see that a case is
entered from the dispatch, not from the case above it: sqlite3VdbeExec's
`pOut`/`pIn1..3` (assigned before the switch under a condition) became
"possibly uninitialized" — correct, but once per use: 158 new warnings.
Now one uninitialized-use warning per binding (candidate da_warned_p):
sqlite 224 -> 68 warnings (HEAD: 66), oggenc 51 -> 47. No corpus change.
Test: sketch/evade/d01-switch-da.c.

### TEST/ warnings evaluated and fixed (2026-12-15)

oggenc + sqlite: 23 non-goto warnings; 5 real (oggenc error-path leaks), 18
false. Fixed: (1) midopt reported `1./16` as division by zero (integer-typed
constant converted to double in place): only integer division is checked.
(2) "goto disables cleanup" moved from check to gen_register_cleanup: only
where a cleanup loses its pad (92 -> 0 on TEST). (3) OS_LENT: a C allocation
passed to a function with no visible body was OS_DETACHED, so a later free
was an *error* (`atoi (s); free (s);`); now Lent = owned, maybe kept: no
leak report, free fine, double free still caught; meet Lent/Owned = Lent.
(4) goto: CFG edge to the labelled statement's block (was: to exit), which
also caught a missed double free after a label; free helpers that free a
cast local copy of the param (`T *p = (T *) i; free (p)`) now summarise as
((releases)) via local_copy_of_param. Left: 12 "possibly uninitialized"
from correlated conditions (gcc -Wmaybe-uninitialized class).
Result: oggenc 51 -> 7 warnings (the 5 real leaks + 2), sqlite 224 -> 10.
Baselines: TEST/*/diag.expected (`make diag`, `make diag-update`).
Diag test: cy-validate/diag/c-goto-and-calls.c (committed build: 2 missed,
11 false). Cost: none measurable for these changes; sqlite's analysis is
47 -> 149 ms vs HEAD, from evasion rounds 2 and 3 (+35 ms each).
Still open: a maybe-use-after-free on the primary name
(`if (c) free (s); h (s);`) is reported only as a potential leak.

### Open issues, round 2 (2026-12-15)

- Speed: field borrows were one body scan per candidate, twice
  (quadratic in sqlite3VdbeExec): now one walk with per-local facts.
  is_non_retaining_consumer was ~40 strcmp per call: sorted table + bsearch
  (and +38 read-only libc names: atoi, strtol, stat, mkdir, fopen, getenv,
  strdup ...; not strtok / putenv).  callee_def_of memoized per prototype;
  decl_has_param_attrs_p walked the list with param_at_pos(i) (quadratic).
  sqlite analysis 149 -> ~113 ms (HEAD 65); ownership self Ir 944M -> 812M
  (HEAD 399M).  Left: the round-2/3 pre-scans (holders, out stores,
  aliases, addr-taken) are full body walks each pass; caching them per
  function across passes is the next step if needed.
- OS_MAYBE_FREED: Owned meet Released (primary names; second names already
  had MaybeRelease).  Acts as MaybeOwned (ow_maybe_owned_p, 22 sites); a
  read or a call argument warns "use after free ... on some paths".
- `free (p); p = NULL;` -> Unowned (was: still Released, so `if (p)` /
  `free (p)` later warned).  Maybe-freed then nulled -> MaybeOwned.
- Bare conditions `if (p)`, `p && ..` are null tests.
- Null-check narrowing used Detached on the null edge, so `if (s) s[0] = 1;
  free (s);` (the commonest C there is) warned "double-free risk" (HEAD
  too).  Now Unowned, the meet identity.
- Test: cy-validate/diag/c-null-and-maybe-free.c (HEAD: 2 missed, 4 false).
- Not done: oggenc's `format` (assigned and read under the same test of
  opt.rawmode) needs path-sensitive DA.
