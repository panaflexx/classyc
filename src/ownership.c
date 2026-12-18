/* src/ownership.c — Ownership / lifetime analysis pass for ClassyC.
 *
 * Single-TU build model: this file is `#include`d from `src/classyc.c` near
 * the end, so it sees the full set of internal types (`c2m_ctx_t`, `node_t`,
 * `decl_t`, `struct decl`, the `N_*` enum, traversal macros, `c2m_options`,
 * etc.).  It MUST NOT be added to `CMakeLists.txt` as an independent source.
 *
 * type_kind integration (see classyc.c `type_kind` / `class_type_meta`):
 *   - POD / QUIET_VALUE / ARENA_VALUE by-value locals are not unique-resource
 *     candidates (their dtors may run many times safely, or not at all).
 *   - UNIQUE_RESOURCE and POINTER bindings remain the focus of leak/UAF/move
 *     analysis.
 *   - MOVE_ONLY collection shells use move transfer, not shallow assign.
 *   - Diagnostics and ownership reports mention type_kind so developers see
 *     the same vocabulary as the List element gate.
 *   - Optimization hook: when a candidate's type is quiet/POD, skip CFG
 *     tracking for that binding (cheaper pass, less noise).
 *
 * ──────────────────────────────────────────────────────────────────────
 * Architecture (language rules: newdocs/12-memory.md):
 *
 * Pipeline position:
 *     parse → check → values → [ownership] → midopt → gen → MIR
 *
 *   1. Candidates (`collect_candidates`, `collect_param_candidates`,
 *      `collect_holders`, `compute_field_borrows`): per function we track
 *      `new` / C-acquire locals, bindings returned by owned-returning
 *      wrappers, `owned` managed locals, pointer parameters (for summary
 *      inference), pure definite-assignment pointer locals (`da_only_p`),
 *      synthetic holders (fields, globals, captured closures), and field
 *      borrows (`b = x.F`).  POD / QUIET_VALUE / ARENA_VALUE by-value locals
 *      are skipped (see `type_kind` above).
 *   2. CFG (`build_function_cfg` / `cfg_build_node`): partitions the body
 *      into basic blocks with edges for `if`/`switch`/loops/`goto`/`try`/
 *      `catch`/`throw`, null-test edge narrowing (`narrow_decl`,
 *      `nonnull_decl`), pre-statement throw edges inside `try`, and
 *      block-end deferred releases.
 *   3. Dataflow (`cfg_dataflow`): a worklist fixed point over three
 *      orthogonal facts per candidate:
 *        - ownership state `owstate_t` (powerset lattice, see below),
 *        - definite assignment `da_state_t` (`UNINIT` / `INIT` / `MAYBE`,
 *          with `DA_UNREACHED` as loop-header top),
 *        - flow-sensitive alias root `cur_root` (index into `cands`, or -1).
 *      It runs quietly (`quiet_p = 1`) until stable, then replays each block
 *      once with diagnostics enabled (`cfg_emit_diagnostics`).
 *   4. Interprocedural summaries (`summary_install`, `ow_worklist`):
 *      per-parameter `PA_BORROWS` / `PA_RELEASES` / `PA_TAKES` and
 *      `returns_owned_p` (+ matching release fn), iterated over a call-graph
 *      dependency worklist so callers re-run when a callee's summary changes.
 *   5. Outputs consumed by `gen.c`:
 *        - `decl->auto_release_call`: scope-exit release synthesized for
 *          `owned` locals (always) and definite leaks (`-fauto-release`);
 *        - `ow_move_keeps_alias_p`: `move x` into an `owned` parameter of a
 *          plain local leaves `x` a readable borrow (gen doesn't null `x`);
 *        - `DEREF_GUARD_SAFE` / `DEREF_GUARD_CHECK` (`own_deref_class`):
 *          null-guard elision for proven non-null `new` bindings, and
 *          `-fobject-guards` liveness checks for maybe-freed ones;
 *        - `elide_oob_p` on trailing-FAM subscripts (`ow_fam_analyze_func`).
 *
 * `-fno-ownership` runs `ownership_run_lite`, which computes only what gen
 * needs (owned-local releases, alias-preserving moves including indirect
 * calls through `owned` function-pointer types, and FAM bounds) with all
 * diagnostics muted (`ow_mute_p`).
 *
 * ──────────────────────────────────────────────────────────────────────
 * The ownership lattice (CODEREVIEW-20261217 §2.1):
 *
 * On any single path, a binding's disposition is described by four
 * independent path facts:
 *
 *   OWN   — the binding still owns a resource it must release
 *   GONE  — ownership left without freeing (detach / return / throw /
 *           escape / a live non-owning alias view)
 *   FREED — the object was released (`delete`, `free`, releasing call)
 *   LENT  — an opaque C call (no visible body / no contract) received the
 *           pointer and may have kept it; suppresses leak reports only
 *
 * Each `owstate_t` (except `OS_MOVED`, see below) denotes a non-empty subset
 * of {OWN, GONE, FREED, LENT} with LENT ⇒ OWN:
 *
 *   bits                       owstate_t             may own?  may dangle?  leak report?
 *   -------------------------  -------------------  --------  -----------  ------------
 *   0 (identity)               OS_UNOWNED           no        no           no
 *   GONE                       OS_DETACHED          no        no           no
 *   FREED                      OS_RELEASED          no        yes (def.)   no
 *   GONE | FREED               OS_MAYBE_RELEASED    no        yes (maybe)  no
 *   OWN                        OS_OWNED             yes       no           yes
 *   OWN | GONE                 OS_MAYBE_OWNED       yes       no           potential
 *   OWN | FREED                OS_MAYBE_FREED       yes       yes (maybe)  potential
 *   OWN | GONE | FREED         OS_MAYBE_OWNED_FREED yes       yes (maybe)  potential
 *   OWN | LENT                 OS_LENT              yes       no           no
 *   OWN | GONE | LENT          OS_MAYBE_OWNED_LENT  yes       no           no
 *   OWN | FREED | LENT         OS_MAYBE_FREED_LENT  yes       yes (maybe)  no
 *   OWN | GONE | FREED | LENT  OS_MAYBE_ANY_LENT    yes       yes (maybe)  no
 *
 * Join (`state_meet`) is bitwise OR in bit-space followed by the canonical
 * decode above:  a ⊓ b = bits_state (state_bits (a) | state_bits (b)).
 *
 * Why this is sound and order-independent:
 *   - Canonical round-trip:  state_bits (bits_state (m)) == m  for every
 *     reachable bitmask m.  Nothing is silently dropped at a merge, so
 *     (a ⊓ b) ⊓ c == a ⊓ (b ⊓ c) for ALL states (associative), a ⊓ b == b ⊓ a
 *     (commutative), and a ⊓ a == a (idempotent).
 *   - Monotone partial order:  a ⊑ b iff state_bits (a) ⊆ state_bits (b).
 *     Join is the least upper bound, so a ⊓ b is monotone in both arguments.
 *     The old ad-hoc pairwise rules were neither associative
 *     (meet (meet (Lent, Owned), Released) != meet (Owned, meet (Lent,
 *     Released))) nor monotone, and collapsed `Lent + Released` to
 *     `Detached` — hiding later UAF reads and misreporting a first `free`
 *     on the lent path as a hard "already escaped" double-free error.
 *   - Finite height (≤ 4 per candidate): the worklist in `cfg_dataflow`
 *     converges to the unique least fixed point regardless of block order.
 *
 * Second names (alias-group members, holders, field borrows) use the SAME
 * join: a live borrowed view is GONE (owns nothing), a deleted view is
 * FREED, and live-on-one-path / deleted-on-another is MAYBE_RELEASED.
 *
 * `OS_MOVED` is a path-local refinement of GONE: when a non-alias `move`
 * consumes a binding, gen nulls the source and ANY later read is an error.
 * `state_meet` preserves `OS_MOVED` only when both paths are `OS_MOVED`
 * (`a == b` fast path); mixed with any other state it contributes GONE,
 * because reads are legal on the other path.
 *
 * ──────────────────────────────────────────────────────────────────────
 * Aliases, `=` vs `move`, and `delete` vs `free` (§2.2):
 *
 *   - Static pre-pass (`compute_alias_groups`) seeds `alias_root` for locals
 *     only ever copied from one owner (`Box *b = a;`, casts, `void *`,
 *     `c ? a : null`, identity wrappers).  `cur_root` then tracks the root
 *     dynamically over the CFG (`root_in` / `root_out`), so a repointed
 *     alias (`b = a; b = other;`) releases the object it names *here*.
 *     Every escape/release/hand-over through an alias acts on its root.
 *   - Plain `=` is NOT `move`: assigning into a non-owning (`da_only_p`)
 *     local borrows (`rhs` keeps ownership); `p = p;` is a no-op.  Between
 *     two C owners (`buf = tmp` after `realloc`), ownership moves to `buf`
 *     and `tmp` becomes a view of `buf`'s object.
 *   - `escaped_away_p` distinguishes leaving the program (`return` / `throw`
 *     / `detach`, where a later release is a double-free error) from plain
 *     C copies / field stores (`c.Last = b; delete b;`, which stay legal).
 *   - Single-write aliases (`alias_exact_p`, e.g. `T *info = (T *) i;`)
 *     propagate null-test narrowing to their root (`if (info) free (info);`
 *     infers `PA_RELEASES`).
 *
 * ──────────────────────────────────────────────────────────────────────
 * Gotchas & invariants for future editors:
 *
 *   1. `ow_maybe_owned_p (s)` means "in a Maybe* state that may still own"
 *      (OWN mixed with GONE and/or FREED) — NOT plain `OS_OWNED` or
 *      `OS_LENT`!  `else if` chains in transfer_call / transfer_delete /
 *      check_exit_state already handle `OS_OWNED` explicitly first.
 *      `os_may_dangle_p (s)` tests FREED (definite or maybe UAF);
 *      `ow_lent_only_p (s)` tests whether every owning path was lent.
 *   2. `delete p` nulls `p` at runtime; `free (p)` does NOT.  Therefore:
 *        - `if (c) delete p; delete p;` is a harmless null-delete on the c
 *          path, whereas `if (c) free (p); free (p);` is a double-free.
 *          `keeps_ptr_release_p` records releases that leave `p` dangling.
 *        - `if (p)` after a conditional `delete p` proves the non-null path
 *          is live ONLY when `ow_delete_nulls_p` holds (release_fn is
 *          `delete`, no aliases/holders, address not taken, never freed).
 *   3. `defer` releases run at BLOCK END, not at the `defer` statement:
 *      reads inside an inner block after `defer delete p;` are valid, and
 *      `p` becomes `OS_RELEASED` when the block exits (synthetic `N_DEFER`
 *      whose operand 1 is an `N_I` packing `(start << 20) | count` into
 *      `ctx->block_exits`).  `break`/`continue` emit the markers of the
 *      blocks they exit on their jump edge (`builder->defer_scopes`);
 *      `defer_pending_p` suppresses leak warnings on early `return`/`throw`
 *      through the block, except when `overwrite_p` already recorded a lost
 *      value.
 *   4. AST lists use intrusive `op_link`s: NEVER `op_append` an existing
 *      child node into a new list — it relinks the node out of its parent!
 *      Use side arrays (`ctx->block_exits`) or `copy_node`.
 *   5. `HTAB_DO (T, tab, EL, HTAB_INSERT, RES)` inserts its **3rd** macro
 *      argument (`EL`) and writes the stored entry back to `RES`.  Passing
 *      a lookup `key` as `EL` inserts uninitialized fields!
 *   6. Quiet passes vs. diagnostic replay: sticky flags (`escapes_p`,
 *      `handed_p`, `released_p`, `defer_pending_p`) accumulate across silent
 *      worklist passes; per-path diagnostics during replay must key off
 *      `c->state`.  Error-class `warned_p` is separate from `leak_warned_p`
 *      so an early leak warning never masks a later UAF / double-free error.
 *   7. `DEREF_GUARD_SAFE` requires `nonnull_p` (initializer is `new` and no
 *      non-`new` writes anywhere, `!addr_taken_p && !out_written_p`):
 *      `owned` alone does NOT imply non-null (`owned Box *p = NULL;`).
 *   8. Storage lifetimes:
 *        - `ow_alias_moves` is per-TU (reset in `ownership_run[_lite]`);
 *          `gen.c` queries it after `ownership_run` returns.
 *        - `ctx->cand_tab` (O(1) `cand_lookup`) and `ctx->warn_once` are
 *          per-function.
 *        - `ow_out_store_tab` and `ow_identity_tab` memoize pure callee-body
 *          queries per TU so dataflow passes don't re-walk callee ASTs.
 *        - `bb_new` zeroes all per-block state pointers so `cfg_destroy` is
 *          safe even when `cfg_dataflow` wasn't run (FAM-only CFG).
 *   9. `classyc.c` still runs `midopt_run` after ownership errors (the AST
 *      is typed, so definite-trap safety diagnostics aren't masked by an
 *      ownership error elsewhere in the file), but skips `gen_mir`.
 * ────────────────────────────────────────────────────────────────────── */

/* -fno-ownership runs a reduced pass (ownership_run_lite) that keeps what
   code generation depends on and reports nothing: every diagnostic this
   file emits goes through these wrappers.  (A function-like macro does not
   expand inside itself, so the inner names are the real functions.) */
static int ow_mute_p;
#define warning(...) (ow_mute_p ? (void) 0 : warning (__VA_ARGS__))
#define error(...) (ow_mute_p ? (void) 0 : error (__VA_ARGS__))

/* Extract the bound identifier's source string from a SPEC_DECL node, or
 * NULL if the declarator isn't a simple N_DECL with an N_ID.  Mirrors the
 * convention used by `dbinfo_walk_stmt`. */
static const char *ownership_spec_decl_name (node_t spec_decl) {
  node_t declr;
  node_t id;

  if (spec_decl == NULL || spec_decl->code != N_SPEC_DECL) return NULL;
  declr = NL_EL (spec_decl->u.ops, 1);
  if (declr == NULL || declr->code != N_DECL) return NULL;
  id = NL_HEAD (declr->u.ops);
  if (id == NULL || id->code != N_ID) return NULL;
  return id->u.s.s;
}

/* ────────────────────────────────────────────────────────────────────────
 * Resource pair table (malloc-family slice for v1).
 *
 * Keep in lockstep with `is_resource_acquire` in src/classyc.c — both will
 * be unified into one shared table once we add fopen/fclose, mmap/munmap,
 * open/close, and the rest of the planned seed list documented at the top
 * of this file.
 * ──────────────────────────────────────────────────────────────────────── */

/* Return the name of the release function that matches an acquire function
 * name, or NULL if `acquire` is not one we know about. */
static const char *release_fn_for_acquire (const char *acquire) {
  if (acquire == NULL) return NULL;
  if (strcmp (acquire, "malloc")  == 0) return "free";
  if (strcmp (acquire, "calloc")  == 0) return "free";
  if (strcmp (acquire, "realloc") == 0) return "free";
  if (strcmp (acquire, "strdup")  == 0) return "free";
  if (strcmp (acquire, "strndup") == 0) return "free";
  /* `new T(...)` is a language-level acquire whose paired release is the
     `delete` keyword (not a function call).  The release_fn string "delete"
     is a sentinel: transfer_call never matches it (delete isn't a call),
     transfer_delete handles the actual state transition, and the auto-
     release synthesizer builds an N_DELETE node rather than an N_CALL. */
  if (strcmp (acquire, "new")     == 0) return "delete";
  return NULL;
}

/* How a leak message names the acquire: `new T(...)` or the call `fn(...)`. */
static const char *acquire_desc (const char *acquire, char *buf, size_t n) {
  if (acquire != NULL && strcmp (acquire, "new") == 0) return "`new T(...)`";
  snprintf (buf, n, "`%s(...)`", acquire != NULL ? acquire : "?");
  return buf;
}

/* If `init` is a C-runtime acquire call (e.g. `malloc(n)` or the cast form
 * `(char *)malloc(n)`), return the callee identifier (`"malloc"`); else
 * NULL.  Single-call only — chained results like `wrap(malloc(n))` are
 * intentionally ignored for v1.  Mirrors the cast-peeling in classyc.c's
 * `is_resource_acquire` so the two stay in agreement on what counts as an
 * acquire. */
static const char *acquire_fn_name_of_init (node_t init) {
  node_t callee;
  /* Peel leading C casts — `(char *)malloc(n)` is the universal idiom. */
  while (init != NULL && init->code == N_CAST)
    init = NL_EL (init->u.ops, 1);
  if (init == NULL) return NULL;
  /* `new T(...)` is a first-class acquire form in ClassyC: the binding
     owns a fresh heap object that must be `delete`d.  We return the
     sentinel "new" so release_fn_for_acquire maps it to "delete". */
  if (init->code == N_NEW) return "new";
  if (init->code != N_CALL) return NULL;
  callee = NL_HEAD (init->u.ops);
  if (callee == NULL || callee->code != N_ID || callee->u.s.s == NULL) return NULL;
  return callee->u.s.s;
}



/* TRUE when this node's `u` union actively holds the operand DLIST (i.e.
 * we may walk its children); FALSE for scalar / string leaf nodes whose
 * constructors overwrite the union with `u.l`, `u.s`, `u.d`, etc.  Trying
 * to read `u.ops` on those is undefined and crashes immediately.
 *
 * Keeping the blacklist tight and explicit (rather than a permissive
 * walker that catches segfaults) makes it obvious which AST shapes the
 * ownership pass will eventually need transfer-function support for. */
static int ownership_node_has_ops (node_code_t code) {
  switch (code) {
  /* Integer / floating constants — store value in u.l / u.ll / u.f / u.d. */
  case N_I: case N_L: case N_LL: case N_U: case N_UL: case N_ULL:
  case N_F: case N_D: case N_LD:
  /* Character constants — u.ch / u.ull. */
  case N_CH: case N_CH16: case N_CH32:
  /* String constants and identifiers — u.s. */
  case N_STR: case N_STR16: case N_STR32: case N_ID:
  /* Placeholder / synthesised stand-ins with no children. */
  case N_IGNORE:
    return 0;
  default:
    return 1;
  }
}

/* ────────────────────────────────────────────────────────────────────────
 * Non-retaining consumer table (Step A).
 *
 * Standard library calls that *read* their pointer arguments but do not
 * retain or release ownership.  Treating these as escapes was the single
 * biggest false-negative source in v1; teaching the analyser they're
 * non-retaining means `strdup` -> `printf` correctly trips a leak warning.
 *
 * Conservative: this list is allow-listed.  An unknown call carrying a
 * tracked pointer is still treated as a possible escape — we'd rather miss
 * a leak than complain about a correct hand-off to a user destroyer.
 * ──────────────────────────────────────────────────────────────────────── */
static const char *const non_retaining_names[] = {
  "__str_from", "access", "atof", "atoi", "atol", "atoll", "bzero", "chdir",
  "chmod", "explicit_bzero", "fgetc", "fgets", "fopen", "fprintf", "fputc",
  "fputs", "fputws", "fread", "freopen", "fscanf", "fwrite", "getenv", "json",
  "lstat", "memchr", "memcmp", "memcpy", "memmove", "memset", "mkdir", "open",
  "opendir", "perror", "printf", "putchar", "puts", "qsort", "read",
  "realpath", "remove", "rename", "rmdir", "setenv", "snprintf", "sprintf",
  "sscanf", "stat", "strcasecmp", "strcat", "strchr", "strcmp", "strcoll",
  "strcpy", "strcspn", "strdup", "strftime", "strlen", "strncat", "strncmp",
  "strncpy", "strndup", "strnlen", "strpbrk", "strrchr", "strspn", "strstr",
  "strtod", "strtof", "strtoimax", "strtol", "strtold", "strtoll", "strtoul",
  "strtoull", "strtoumax", "unlink", "vfprintf", "vprintf", "vsnprintf",
  "vsprintf", "write",
};

static int ow_strp_cmp (const void *k, const void *e) {
  return strcmp ((const char *) k, *(const char *const *) e);
}

/* Read their pointer arguments and keep no reference to them (bsearch: this
   runs for every call).  Output and formatting (printf family, puts,
   fwrite, perror); string inspection, copy and conversion (strlen, strcmp,
   strchr, strdup, atoi, strtol ...); memory fill and copy (memset, memcpy:
   `memset (p, 0, sizeof *p); free (p);` in libvorbis and SQLite); buffered
   reads into the caller's buffer (fread, fgets, sscanf, read); paths that
   are only read (stat, mkdir, fopen, open, access ...); `__str_from` (a
   char * made a String copies the bytes); `json` (parses or serializes
   into fresh memory, so `dict d = json (text); free (text);` is fine).
   Not here: strtok and putenv, which keep the pointer. */
static int is_non_retaining_consumer (const char *fn) {
  if (fn == NULL) return 0;
  return bsearch (fn, non_retaining_names, sizeof (non_retaining_names) / sizeof (non_retaining_names[0]),
                  sizeof (non_retaining_names[0]), ow_strp_cmp) != NULL;
}

/* ────────────────────────────────────────────────────────────────────────
 * Decl-identity helpers (Step D).
 *
 * Track bindings by their declaring `N_SPEC_DECL` node, not by name string.
 * This survives shadowing inside nested scopes and gives us a stable key
 * for the per-decl state map below.  The check pass already populates
 * `((struct expr *) id_node->attr)->def_node` to point at the declaration
 * (see classyc.c N_ID case in `check`), so we just consume that link.
 * ──────────────────────────────────────────────────────────────────────── */

/* The SPEC_DECL an identifier-reference resolves to, or NULL if the
 * expression isn't an N_ID reference — directly, or after peeling leading
 * C casts.  The cast peeling matters at every call site that classifies an
 * arbitrary expression: in `free((void *)keys)`, transfer_call needs to
 * recognise `(void *)keys` as a direct reference to the `keys` binding to
 * fire the release transition.  Returning NULL on field accesses,
 * constants, function-pointer derefs, etc. keeps complex expressions in
 * the "not a direct identifier" bucket. */
static node_t id_resolves_to_decl (node_t n) {
  struct expr *e;
  while (n != NULL && n->code == N_CAST) n = NL_EL (n->u.ops, 1);
  if (n == NULL || n->code != N_ID) return NULL;
  e = (struct expr *) n->attr;
  if (e == NULL) return NULL;
  return e->def_node;
}

/* Resolve a call's callee expression to the function / method definition it
 * invokes.  Handles three callee shapes uniformly:
 *
 *   foo(...)        — callee is N_ID         (ordinary free function)
 *   obj->m(...)      — callee is N_DEREF_FIELD (pointer-receiver method)
 *   obj.m(...) /     — callee is N_FIELD       (value-receiver or static
 *   Class.m(...)                               method)
 *
 * In every case the check pass stashes the resolved declaration on the
 * callee node's `struct expr`->def_node: the N_ID handler points it at the
 * declaration, and the N_CALL method path assigns the *resolved overload's*
 * N_FUNC_DEF onto the field-access node (see classyc.c, `fe->def_node =
 * func_def`).  So consuming def_node here gives interprocedural reach into
 * `db->query(...)` and `Sqlite.open(...)` exactly like a plain call.
 * Returns NULL for indirect / unresolved calls. */
static node_t callee_def_node (node_t callee) {
  struct expr *ce;
  if (callee == NULL) return NULL;
  if (callee->code != N_ID && callee->code != N_DEREF_FIELD
      && callee->code != N_FIELD)
    return NULL;
  ce = (struct expr *) callee->attr;
  if (ce == NULL) return NULL;
  return ce->def_node;
}

/* The source-level name of a call's callee for diagnostics / acquire-tag
 * rendering.  For `foo(...)` that's "foo"; for `obj->query(...)` it's the
 * method name "query".  NULL for shapes we can't name. */
static const char *callee_name_of (node_t callee) {
  if (callee == NULL) return NULL;
  if (callee->code == N_ID) return callee->u.s.s;
  if (callee->code == N_DEREF_FIELD || callee->code == N_FIELD) {
    node_t mid = NL_EL (callee->u.ops, 1); /* operand 1 is the N_ID method name */
    if (mid != NULL && mid->code == N_ID) return mid->u.s.s;
  }
  return NULL;
}

/* TRUE iff the subtree at `n` references the binding declared at `target`.
 * Stable under shadowing because we compare AST identity, not strings. */
static int subtree_mentions_decl (node_t n, node_t target) {
  if (n == NULL || target == NULL) return 0;
  if (n->code == N_ID && id_resolves_to_decl (n) == target) return 1;
  if (!ownership_node_has_ops (n->code)) return 0;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_mentions_decl (c, target)) return 1;
  return 0;
}

/* ────────────────────────────────────────────────────────────────────────
 * Unowned pointer-collection reminder (SHORTCOMINGS.md: "Any<I>* handles
 * retained in a collection", and the parallel String case).
 *
 * `list->Add(new C(...))` / `list->Add(any<I>(...))` on a List<T*>/Set<T*>/
 * Map<K,T*> silently never frees those elements unless `.owns()` (or
 * `.ownsValues()`/`.ownsKeys()` for Map) is called somewhere on the same
 * collection -- exactly the shape that crashed examples/test-any-arena.cy
 * and examples/test-any-implicit.cy at process exit (the object arena no
 * longer auto-frees a handle retained in a collection; see
 * subtree_retains_object_in_collection_p in classyc.c). This is a compile-
 * time reminder for that pattern, not a proof of a leak: we can't tell an
 * intentionally-owning collection from an intentionally-*non-owning* view
 * (README's `library.Where(...)` idiom) purely from an argument's type.
 *
 * Deliberately narrow / syntactic, matching subtree_retains_*_in_collection_p:
 *   - only fires for declarations whose type resolves to a generic
 *     (`__generic_`-mangled) collection class that actually defines
 *     owns()/ownsValues()/ownsKeys() (so the suggested fix always applies --
 *     a user's own hand-rolled `class List<T>` without that protocol, like
 *     the pre-fix version of test-any-arena.cy, is correctly left alone);
 *   - only fires when an Add()/Set() call on that declaration passes a
 *     pointer-to-class argument (scalars/String/by-value elements don't
 *     need `.owns()`);
 *   - only fires when no owns()/ownsValues()/ownsKeys() call on that same
 *     declaration is seen anywhere in the function.
 * False negatives are possible (e.g. `.owns()` called by a different
 * function that received the collection, or elements deleted one at a time
 * without ever calling `.owns()`) -- this trades recall for zero required
 * new runtime/dataflow machinery, matching the existing helpers' philosophy. */

static const char *const ow_collection_owns_method_names[] = {
  "Owns", "OwnsValues", "OwnsKeys"
};

/* TRUE iff `n` calls one of owns()/ownsValues()/ownsKeys() on a receiver
 * that resolves to `target`. */
static int subtree_calls_owns_on_decl (node_t n, node_t target) {
  if (n == NULL || target == NULL) return 0;
  if (n->code == N_CALL) {
    node_t callee = NL_HEAD (n->u.ops);
    if (callee != NULL && (callee->code == N_FIELD || callee->code == N_DEREF_FIELD)) {
      node_t recv = NL_HEAD (callee->u.ops);
      const char *mname = callee_name_of (callee);
      if (recv != NULL && id_resolves_to_decl (recv) == target && mname != NULL) {
        for (size_t i = 0; i < sizeof (ow_collection_owns_method_names)
                                / sizeof (ow_collection_owns_method_names[0]); i++)
          if (strcmp (mname, ow_collection_owns_method_names[i]) == 0) return 1;
      }
    }
  }
  if (!ownership_node_has_ops (n->code)) return 0;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_calls_owns_on_decl (c, target)) return 1;
  return 0;
}

/* TRUE iff `n` contains a call to owns()/ownsValues()/ownsKeys() ANYWHERE,
 * regardless of receiver.  Used only on a declaration's own initializer
 * subtree, for the common chained-call idiom `new List<Item*>().owns()`:
 * `.owns()` there is called on the anonymous `new` prvalue before the
 * variable it's being assigned to even exists, so subtree_calls_owns_on_decl
 * (which requires the receiver to resolve to a *named* declaration) can
 * never see it. Chained calls return `this`, so any owns()-family call
 * inside the initializer necessarily applies to the object this declaration
 * ends up bound to -- safe to check name-only, without receiver resolution. */
static int subtree_calls_owns_chained (node_t n) {
  if (n == NULL) return 0;
  if (n->code == N_CALL) {
    node_t callee = NL_HEAD (n->u.ops);
    const char *mname = callee_name_of (callee);
    if (mname != NULL)
      for (size_t i = 0; i < sizeof (ow_collection_owns_method_names)
                              / sizeof (ow_collection_owns_method_names[0]); i++)
        if (strcmp (mname, ow_collection_owns_method_names[i]) == 0) return 1;
  }
  if (!ownership_node_has_ops (n->code)) return 0;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_calls_owns_chained (c)) return 1;
  return 0;
}

/* TRUE iff `a` (after peeling casts) is a fresh-acquisition expression --
 * `new C(...)` or `any<I>(...)`.  Deliberately does NOT accept "any pointer-
 * typed expression": a plain variable/parameter/loop-element being copied
 * into a *different* collection (exactly what List<T>'s own Filter/Map/Copy/
 * Take/etc. do internally -- see include/list.h) is a borrowed reference,
 * not a fresh owned pointer, and must NOT trigger this warning. Restricting
 * to the two literal acquire node shapes is what keeps this check from
 * firing on every one of those library-internal `result->Add(item)` calls. */
static int node_is_fresh_acquire_p (node_t a) {
  while (a != NULL && a->code == N_CAST) a = NL_EL (a->u.ops, 1);
  return a != NULL && (a->code == N_NEW || a->code == N_ANY);
}

/* TRUE iff `n` deletes an element read back out of `target` (`delete
 * target->Get(i);` / `delete target[i];`) -- the manual-cleanup idiom used
 * instead of `.owns()` (e.g. by a hand-rolled collection class, or by
 * choice). Suppresses the warning: the elements ARE being freed, just not
 * via the owns() protocol. */
static int subtree_manually_deletes_from_decl (node_t n, node_t target) {
  if (n == NULL || target == NULL) return 0;
  if (n->code == N_DELETE) {
    node_t expr = NL_EL (n->u.ops, 1);
    while (expr != NULL && expr->code == N_CAST) expr = NL_EL (expr->u.ops, 1);
    if (expr != NULL && expr->code == N_CALL) {
      node_t callee = NL_HEAD (expr->u.ops);
      if (callee != NULL && (callee->code == N_FIELD || callee->code == N_DEREF_FIELD)) {
        node_t recv = NL_HEAD (callee->u.ops);
        if (recv != NULL && id_resolves_to_decl (recv) == target) return 1;
      }
    } else if (expr != NULL && expr->code == N_IND) {
      node_t recv = NL_HEAD (expr->u.ops);
      if (recv != NULL && id_resolves_to_decl (recv) == target) return 1;
    }
  }
  if (!ownership_node_has_ops (n->code)) return 0;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_manually_deletes_from_decl (c, target)) return 1;
  return 0;
}

/* TRUE iff `n` deletes a plain identifier named `name` (`delete v;`).
 * Matches by name rather than resolved declaration: the for-in loop
 * variable checked by the caller is bound fresh per-iteration, and
 * comparing by name is sufficient for a warning-suppression heuristic (a
 * false negative here just means the warning still fires, which is the
 * safe direction). */
static int subtree_deletes_named_id (node_t n, const char *name) {
  if (n == NULL || name == NULL) return 0;
  if (n->code == N_DELETE) {
    node_t expr = NL_EL (n->u.ops, 1);
    while (expr != NULL && expr->code == N_CAST) expr = NL_EL (expr->u.ops, 1);
    if (expr != NULL && expr->code == N_ID && expr->u.s.s != NULL
        && strcmp (expr->u.s.s, name) == 0)
      return 1;
  }
  if (!ownership_node_has_ops (n->code)) return 0;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_deletes_named_id (c, name)) return 1;
  return 0;
}

/* TRUE iff `n` is (or contains) a for-in loop over `target` whose body
 * deletes the loop variable -- `for (auto v in target) delete v;` -- another
 * manual-cleanup idiom (see val-012-interfaces-any.cy) that must suppress
 * the warning same as subtree_manually_deletes_from_decl. AST shape:
 * N_FORIN(labels, var_id, val_id, collection, body). */
static int subtree_forin_deletes_element_of_decl (node_t n, node_t target) {
  if (n == NULL || target == NULL) return 0;
  if (n->code == N_FORIN) {
    node_t var_id = NL_EL (n->u.ops, 1);
    node_t val_id = NL_EL (n->u.ops, 2);
    node_t coll = NL_EL (n->u.ops, 3);
    node_t body = NL_EL (n->u.ops, 4);
    while (coll != NULL && coll->code == N_CAST) coll = NL_EL (coll->u.ops, 1);
    if (coll != NULL && id_resolves_to_decl (coll) == target) {
      if (var_id != NULL && var_id->code == N_ID && var_id->u.s.s != NULL
          && subtree_deletes_named_id (body, var_id->u.s.s))
        return 1;
      if (val_id != NULL && val_id->code == N_ID && val_id->u.s.s != NULL
          && subtree_deletes_named_id (body, val_id->u.s.s))
        return 1;
    }
  }
  if (!ownership_node_has_ops (n->code)) return 0;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_forin_deletes_element_of_decl (c, target)) return 1;
  return 0;
}

/* TRUE iff `n` calls Add()/Set() on a receiver resolving to `target` with a
 * fresh-acquisition argument (see node_is_fresh_acquire_p). */
static int subtree_adds_owned_ptr_to_decl (node_t n, node_t target) {
  if (n == NULL || target == NULL) return 0;
  if (n->code == N_CALL) {
    node_t callee = NL_HEAD (n->u.ops);
    if (callee != NULL && (callee->code == N_FIELD || callee->code == N_DEREF_FIELD)) {
      node_t recv = NL_HEAD (callee->u.ops);
      const char *mname = callee_name_of (callee);
      if (recv != NULL && id_resolves_to_decl (recv) == target && mname != NULL
          && (strcmp (mname, "Add") == 0 || strcmp (mname, "Set") == 0)) {
        node_t args = NL_NEXT (callee);
        if (args != NULL && args->code == N_LIST)
          for (node_t a = NL_HEAD (args->u.ops); a != NULL; a = NL_NEXT (a))
            if (node_is_fresh_acquire_p (a)) return 1;
      }
    }
  }
  if (!ownership_node_has_ops (n->code)) return 0;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_adds_owned_ptr_to_decl (c, target)) return 1;
  return 0;
}

int owned_spec_mask (c2m_ctx_t c2m_ctx, const char *name);

/* Per-function driver: find local/param declarations of an owns()-capable
 * generic collection, and warn if the function adds owned pointers to one
 * without ever calling owns()/ownsValues()/ownsKeys() on it. */
static void check_unowned_pointer_collection_decl (c2m_ctx_t c2m_ctx, node_t spec_decl,
                                                    node_t body) {
  decl_t d = (decl_t) spec_decl->attr;
  struct type *t;
  node_t class_tag;
  const char *cname, *name;

  if (d == NULL || d->decl_spec.type == NULL) return;
  t = d->decl_spec.type;
  if (t->mode == TM_PTR && t->u.ptr_type != NULL) t = t->u.ptr_type;
  if (t->mode != TM_CLASS) return;
  cname = class_type_name (t);
  if (cname == NULL || strncmp (cname, "__generic_", 10) != 0) return;
  class_tag = t->u.tag_type;
  if (find_class_protocol_method (c2m_ctx, class_tag, "Owns", 0, POS (spec_decl)) == NULL
      && find_class_protocol_method (c2m_ctx, class_tag, "OwnsValues", 0, POS (spec_decl)) == NULL
      && find_class_protocol_method (c2m_ctx, class_tag, "OwnsKeys", 0, POS (spec_decl)) == NULL)
    return; /* not an Owns()-capable collection (e.g. a hand-rolled class List<T>) */
  if (owned_spec_mask (c2m_ctx, cname) != 0) return; /* List<owned T*> */
  if (!subtree_adds_owned_ptr_to_decl (body, spec_decl)) return;
  if (subtree_calls_owns_on_decl (body, spec_decl)) return;
  if (subtree_calls_owns_chained (SPEC_DECL_INIT (spec_decl))) return;
  if (subtree_manually_deletes_from_decl (body, spec_decl)) return;
  if (subtree_forin_deletes_element_of_decl (body, spec_decl)) return;
  name = ownership_spec_decl_name (spec_decl);
  warning (c2m_ctx, POS (spec_decl),
           "collection `%s` holds new objects but doesn't own them: its "
           "pointer elements will never be freed\n"
           "  hint: declare it `List<owned T*>` (`Map<K, owned V*>`), or ignore if `%s` "
           "is a non-owning view",
           name != NULL ? name : "?", name != NULL ? name : "it");
}

/* `.Owns()` / `.OwnsValues()` / `.OwnsKeys()` on a library collection: the
   ownership belongs in the type, where calls can see it. */
static void check_owns_call (c2m_ctx_t c2m_ctx, node_t call) {
  node_t callee = NL_HEAD (call->u.ops), recv;
  const char *m = callee_name_of (callee), *cname;
  struct expr *e;
  struct type *t;
  if (m == NULL || (strcmp (m, "Owns") != 0 && strcmp (m, "OwnsValues") != 0
                    && strcmp (m, "OwnsKeys") != 0))
    return;
  if (callee->code != N_FIELD && callee->code != N_DEREF_FIELD) return;
  recv = NL_HEAD (callee->u.ops);
  if (recv == NULL || (e = (struct expr *) recv->attr) == NULL || (t = e->type) == NULL) return;
  if (t->mode == TM_PTR && t->u.ptr_type != NULL) t = t->u.ptr_type;
  if (t->mode != TM_CLASS || (cname = class_type_name (t)) == NULL
      || strncmp (cname, "__generic_", 10) != 0)
    return;
  warning (c2m_ctx, POS (call),
           "`.%s()` is deprecated: put the ownership in the type\n"
           "  hint: %s, so `Add` / `Set` take ownership and the analyzer sees it",
           m,
           strcmp (m, "OwnsKeys") == 0     ? "write `Map<owned K*, V>`"
           : strcmp (m, "OwnsValues") == 0 ? "write `Map<K, owned V*>`"
                                           : "write `List<owned T*>` (`Set<owned T*>`, "
                                             "`Map<K, owned V*>`)");
}

static void check_unowned_pointer_collections_walk (c2m_ctx_t c2m_ctx, node_t n, node_t body) {
  if (n == NULL) return;
  if (n->code == N_SPEC_DECL) check_unowned_pointer_collection_decl (c2m_ctx, n, body);
  if (n->code == N_CALL) check_owns_call (c2m_ctx, n);
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    check_unowned_pointer_collections_walk (c2m_ctx, c, body);
}

static void check_unowned_pointer_collections (c2m_ctx_t c2m_ctx, node_t func_def) {
  node_t block = FUNC_DEF_BLOCK (func_def);
  if (block == NULL) return;
  check_unowned_pointer_collections_walk (c2m_ctx, block, block);
}

/* ────────────────────────────────────────────────────────────────────────
 * State lattice + per-function analysis context (Step F).
 *
 * Per-binding state: a subset of path facts {OWN, GONE, FREED, LENT}
 * encoded as owstate_t (below), plus a parallel flow-sensitive alias root
 * (`candidate_t.cur_root`).  Stored inline on each `candidate_t` and in
 * per-block state_in/state_out arrays over the CFG.
 * ──────────────────────────────────────────────────────────────────────── */

typedef enum {
  OS_UNOWNED      = 0,   /* default — binding holds a value it does not own  */
  OS_OWNED,              /* binding owns the resource; must be released      */
  OS_DETACHED,           /* ownership transferred out (detach / return)      */
  OS_RELEASED,           /* explicitly released; any further use is UAF      */
  OS_MAYBE_OWNED,        /* join-point conflict between Owned and !Owned     */
  OS_MAYBE_FREED,        /* MaybeOwned whose other paths freed it: owned on
                            some paths, released on the rest.  Behaves as
                            MaybeOwned (ow_maybe_owned_p); a use warns. */
  OS_MOVED,              /* consumed by `move`: the binding is dead — ANY use
                            (read or write) is an error.  At runtime the source
                            pointer was nulled; the new owner holds the value. */
  OS_LENT,               /* still owned, but passed to a C function whose body
                            we can't see: it may have kept the pointer.  Used
                            and freed like Owned; never reported as a leak. */
  OS_MAYBE_RELEASED,     /* the object was deleted on some paths reaching
                            here and is still live (or escaped) on others;
                            not owned on any path, so no leak report */
  OS_MAYBE_OWNED_FREED,  /* OWNED on some paths, GONE on others, FREED on
                            the rest */
  OS_MAYBE_OWNED_LENT,   /* OWNED/GONE, with an opaque C call on an owning
                            path (lent): no leak report, release warns */
  OS_MAYBE_FREED_LENT,   /* OWNED/FREED, owning paths all Lent: may dangle
                            and may double-free, but no leak report */
  OS_MAYBE_ANY_LENT,     /* OWNED/GONE/FREED with an owning path Lent */
} owstate_t;

/* Definite-assignment lattice (added for compile-time uninit-read detection).
   Orthogonal to the ownership lattice; tracked only for scalar/pointer locals. */
typedef enum {
  DA_UNINIT = 0,   /* no write on any path reaching this point */
  DA_INIT,         /* definitely written on every path */
  DA_MAYBE,        /* written on some paths, not others (join) */
  DA_UNREACHED     /* fixpoint top: no path computed yet (a loop's back edge
                      on the first pass).  Without it the back edge met as
                      UNINIT and every local read in a loop was "possible
                      use of uninitialized value" (1,251 of them in SQLite). */
} da_state_t;

static const char *owstate_name (owstate_t s) {
  switch (s) {
  case OS_UNOWNED:     return "Unowned";
  case OS_OWNED:       return "Owned";
  case OS_DETACHED:    return "Detached";
  case OS_RELEASED:    return "Released";
  case OS_MAYBE_OWNED: return "MaybeOwned";
  case OS_MAYBE_FREED: return "MaybeFreed";
  case OS_MOVED:       return "Moved";
  case OS_LENT:        return "Lent";
  case OS_MAYBE_RELEASED: return "MaybeReleased";
  case OS_MAYBE_OWNED_FREED: return "MaybeOwnedFreed";
  case OS_MAYBE_OWNED_LENT: return "MaybeOwnedLent";
  case OS_MAYBE_FREED_LENT: return "MaybeFreedLent";
  case OS_MAYBE_ANY_LENT: return "MaybeAnyLent";
  default:             return "?";
  }
}

/* Lattice join: combine two states at a control-flow merge.
 *
 * Each state denotes a non-empty subset of path facts:
 *   OW_M_OWN  — some path still owns the resource here
 *   OW_M_GONE — some path left without freeing (detach / return / escape)
 *   OW_M_FREED— some path released the object
 *   OW_M_LENT — an opaque C call may have kept the pointer (suppresses leak
 *               reports; kept only while no path has gone without freeing)
 * OS_UNOWNED is the identity (0): before acquisition, or after `p = NULL`.
 *
 * Join is bitwise OR followed by a canonical decode for which
 * bits(state(bits(s))) == bits(s).  Because every state re-encodes to its
 * own bitset, the join is associative, commutative and idempotent — the
 * result never depends on predecessor order (CODEREVIEW-20261217 §2.1).
 *
 * Second names (aliases / holders) use the same join: a live view is GONE
 * (doesn't own), a deleted view is FREED, and live-on-one-path / deleted-
 * on-another is MAYBE_RELEASED. */
enum {
  OW_M_OWN   = 1u << 0,
  OW_M_GONE  = 1u << 1,
  OW_M_FREED = 1u << 2,
  OW_M_LENT  = 1u << 3,
};

static unsigned ow_state_bits (owstate_t s);
/* In a Maybe* state that may still own (OWN mixed with GONE and/or FREED;
   plain OS_OWNED and OS_LENT are definite owners, not Maybe* states). */
static int ow_maybe_owned_p (owstate_t s) {
  unsigned b = ow_state_bits (s);
  return (b & OW_M_OWN) != 0 && (b & (OW_M_GONE | OW_M_FREED)) != 0;
}
/* May the object have been freed on some path reaching here? */
static int os_may_dangle_p (owstate_t s) { return (ow_state_bits (s) & OW_M_FREED) != 0; }
/* Every owning path went through an opaque C call that may have kept the
   pointer (as with OS_LENT, suppresses leak warnings, not UAF warnings). */
static int ow_lent_only_p (owstate_t s) {
  return (ow_state_bits (s) & (OW_M_OWN | OW_M_LENT)) == (OW_M_OWN | OW_M_LENT);
}

static unsigned ow_state_bits (owstate_t s) {
  switch (s) {
  case OS_OWNED:             return OW_M_OWN;
  case OS_LENT:              return OW_M_OWN | OW_M_LENT;
  case OS_DETACHED:          return OW_M_GONE;
  case OS_MOVED:             return OW_M_GONE;
  case OS_RELEASED:          return OW_M_FREED;
  case OS_MAYBE_OWNED:       return OW_M_OWN | OW_M_GONE;
  case OS_MAYBE_FREED:       return OW_M_OWN | OW_M_FREED;
  case OS_MAYBE_OWNED_FREED: return OW_M_OWN | OW_M_GONE | OW_M_FREED;
  case OS_MAYBE_OWNED_LENT:  return OW_M_OWN | OW_M_GONE | OW_M_LENT;
  case OS_MAYBE_FREED_LENT:  return OW_M_OWN | OW_M_FREED | OW_M_LENT;
  case OS_MAYBE_ANY_LENT:    return OW_M_OWN | OW_M_GONE | OW_M_FREED | OW_M_LENT;
  case OS_MAYBE_RELEASED:    return OW_M_GONE | OW_M_FREED;
  case OS_UNOWNED:
  default:                   return 0;
  }
}

static owstate_t ow_bits_state (unsigned m) {
  if (m == 0) return OS_UNOWNED;
  if (!(m & OW_M_OWN)) {
    if ((m & OW_M_FREED) && (m & OW_M_GONE)) return OS_MAYBE_RELEASED;
    if (m & OW_M_FREED) return OS_RELEASED;
    return OS_DETACHED;
  }
  unsigned core = m & (OW_M_OWN | OW_M_GONE | OW_M_FREED);
  int lent = (m & OW_M_LENT) != 0;
  switch (core) {
  case OW_M_OWN:
    return lent ? OS_LENT : OS_OWNED;
  case OW_M_OWN | OW_M_GONE:
    return lent ? OS_MAYBE_OWNED_LENT : OS_MAYBE_OWNED;
  case OW_M_OWN | OW_M_FREED:
    return lent ? OS_MAYBE_FREED_LENT : OS_MAYBE_FREED;
  default: /* OW_M_OWN | OW_M_GONE | OW_M_FREED */
    return lent ? OS_MAYBE_ANY_LENT : OS_MAYBE_OWNED_FREED;
  }
}

static owstate_t state_meet (owstate_t a, owstate_t b) {
  if (a == b) return a; /* keeps OS_MOVED when moved on every path */
  return ow_bits_state (ow_state_bits (a) | ow_state_bits (b));
}

/* The state a non-owning name (alias, holder, out-param) takes when it
   copies a binding in state SS: it may read the object, never release it. */
static owstate_t ow_alias_state_from_source (owstate_t ss) {
  switch (ss) {
  case OS_RELEASED:                         return OS_RELEASED;
  case OS_MAYBE_RELEASED:
  case OS_MAYBE_FREED:
  case OS_MAYBE_OWNED_FREED:
  case OS_MAYBE_FREED_LENT:
  case OS_MAYBE_ANY_LENT:                   return OS_MAYBE_RELEASED;
  case OS_OWNED:
  case OS_LENT:
  case OS_MAYBE_OWNED:
  case OS_DETACHED:                         return OS_DETACHED;
  default:                                  return OS_UNOWNED;
  }
}

static da_state_t da_meet (da_state_t a, da_state_t b) {
  if (a == DA_UNREACHED) return b;
  if (b == DA_UNREACHED) return a;
  if (a == b) return a;
  return DA_MAYBE;   /* INIT ⊓ UNINIT = MAYBE */
}

/* A tracked binding being analysed.  One slot per candidate per function. */
typedef struct candidate {
  node_t      decl;          /* SPEC_DECL node (identity key) */
  const char *name;          /* for diagnostics */
  const char *acquire_fn;    /* e.g. "malloc" */
  const char *release_fn;    /* e.g. "free" */
  pos_t       acquire_pos;   /* position of the declaration */
  owstate_t   state;         /* current per-path state */
  int         warned_p;      /* TRUE once we've emitted an error-class diagnostic
                                (use-after-free, double free, ...) for it */
  int         leak_warned_p; /* a leak diagnostic was given (or the leak was
                                fixed by a synthesized release): kept apart
                                from warned_p so a leak warning reached first
                                on one path never hides a later error */
  int         da_warned_p;   /* an (possibly) uninitialized-use warning was given */
  int         has_cleanup_p; /* TRUE if marked __attribute__((cleanup(fn))) */
  /* Sticky flag: set whenever the candidate's ownership was observed to
     escape on some path (return p; store-into-other-loc; call detaches it).
     Read by the -fauto-release synthesis pass to refuse generating a
     scope-exit free(p) on candidates that may have already escaped — doing
     so would double-free on the escaping branch. */
  int         escapes_p;
  /* Sticky flag: set when this owned local was handed to the caller via
     `return <candidate>;` on *some* path.  Distinct from the merged exit
     state: a function can both `delete p;` on an error/throw path and
     `return p;` on the success path (the canonical "cleanup on failure,
     hand back on success" shape, e.g. Sqlite::query).  The merged exit
     state is then MaybeOwned, which would hide the fact that the function
     ships ownership on its normal return.  returns_owned_p inference reads
     this flag so such functions are correctly summarised as owned-returning. */
  int         returned_p;
  /* Handed to an `owned` parameter by `move` (still readable: an alias of
     the new owner's object); deleting it would free someone else's object. */
  int         handed_p;
  /* `&x` appears in the function: x can change behind the analysis
     (`*pp = null`), so its dereferences are never proven safe. */
  int         addr_taken_p;
  /* Every write to the binding (its initializer and each `x = ...`) is a
     `new`, whose OOM check guarantees non-null: only then may a
     dereference skip its null guard.  `owned` alone doesn't imply it
     (`owned Box *p = NULL;`, `Box *p = make_box ();` can be null). */
  int         nonnull_p;
  /* Released on some path by something other than `delete x` (a releasing
     call, an alias's delete, its owner's release): x itself still holds
     the dangling pointer, so a non-null test doesn't prove it live. */
  int         keeps_ptr_release_p;
  /* A parameter declared `owned`: the function must release it or hand it
     on, like a `new` it made. */
  int         owned_param_p;
  /* Alias group (`Box *b = a;`): the index of the candidate that acquired
     the object this one only ever copies (directly, through casts or other
     members), or -1.  Releasing any member releases the whole group. */
  int         alias_root;
  /* Single-write alias (`T *info = (T *) i;`, never reassigned): the alias
     is null iff its root is null, so a null test narrows both (§2.2). */
  int         alias_exact_p;
  /* Flow-sensitive alias root on the current path (an index into cands, or
     -1 when this binding owns its value / is null / has mixed roots).
     Seeded from alias_root and tracked through the CFG so a repointed alias
     (`b = a; b = other;`) releases the object it names *here* (§2.2). */
  int         cur_root;
  /* Ownership left the function / program (`return`, `throw`, `detach`),
     as opposed to a plain C copy or field store (`buf = tmp`, `g = p`)
     where the pointer is still valid to release through this name (§2.2). */
  int         escaped_away_p;
  /* A holder: a field of a local / a global that a call stored a borrowed
     pointer into (`c.Remember (b)` keeping b in c.Last).  It joins the
     source's alias group; a read after the group is released warns.
     Never found by cand_lookup: DECL is the holder's own declaration. */
  int         holder_p;
  const char *holder_field;   /* field name, or NULL for a global */
  node_t      holder_call;    /* the call that stores the pointer */
  const char *holder_fn;      /* its callee's name */
  int holder_closure_p;       /* a closure variable that captured the object */
  int out_written_p;          /* `&x` passed only as an out parameter (see ow_out_store_src) */
  int owned_by;               /* 1 + the candidate whose method took it (`l.Add (move x)`), or 0 */
  node_t fb_decl;             /* a field borrow `b = x.F`: x's declaration ... */
  const char *fb_field;       /* ... and F (every write to b copies x.F or null) */
  int         holder_src;     /* candidate passed to it */
  /* Sticky flag: set when the *user* explicitly released this binding on
     some path (`delete p;` / `free(p)` / a ((releases)) call).  Gates the
     -fauto-release MaybeOwned relaxation: a binding that the user already
     frees somewhere must NOT also get a synthesized scope-exit release
     (that would double-free).  When this is clear and the binding never
     escaped, a synthesized `defer delete p;` is always safe even at a
     MaybeOwned merge, because delete/free are null-safe and the only way
     to reach MaybeOwned without a release is a null-guard narrowing. */
  int         released_p;
  /* First-observed disposition site (`-fownership-report`).  Populated
     during the diagnostic replay (quiet_p == 0) so it reflects source
     order, not worklist iteration order.  `release_kind` is a short human
     string ("freed", "returned", "stored", ...); when NULL at end of
     analysis the binding leaked. */
  pos_t       release_pos;
  const char *release_kind;
  /* Interprocedural summary tracking.  When set, the candidate represents
     an incoming function parameter rather than a local heap binding.
     - leak warnings are suppressed (the caller still owns the pointer)
     - the final state at function-exit drives summary inference
       (RELEASED on every path  -> ((releases)),
        OWNED on every path     -> ((borrows)),
        anything else           -> conservative PA_DEFAULT) */
  unsigned    param_p : 1;
  size_t      param_pos;
  /* Managed-ownership layer (owned / move / readonly).  `managed_p` is set for
     bindings declared `owned` (or `move`-initialized from an owned value):
     they are single-owner and the compiler GUARANTEES a single scope-exit
     release unless ownership is moved out — their leak diagnostics are
     suppressed and a `delete` is synthesized unconditionally (no
     -fauto-release needed).  `moved_p` is set once ownership has been moved
     OUT of this binding via `move`; the binding then behaves as a read-only
     view and any further ownership operation on it is an error. */
  int         managed_p;
  int         moved_p;
  /* Set when the binding escaped via a mechanism we CANNOT neutralize at the
     source: `return`, store into a non-tracked location (global/field), an
     unknown/owning call, a plain `=` alias, `detach`, or a user `defer`
     release.  A `move` escape is deliberately NOT counted here, because
     `move` nulls the source pointer — so a synthesized null-safe `delete` on
     the moved-from binding is a no-op on the moved path.  Managed-binding
     auto-release synthesis is gated on this flag (not the broader escapes_p),
     which lets conditionally-moved owned locals still get cleaned up on the
     paths where they were NOT moved out. */
  int         unsafe_escape_p;
  /* Definite-assignment state (new).  Only meaningful for scalar/pointer
     locals.  DA_UNINIT means the binding is read before any write on every
     path; DA_MAYBE means some paths write, others do not.  Emitted as a
     compile-time error (UNINIT) or warning (MAYBE) at the read site. */
  da_state_t  da_state;
  /* If set, the definite-assignment diagnostic is suppressed for this
     candidate.  Set by the `__attribute__((classyc_da_ignore))` (or the
     shorter `__attribute__((da_ignore))`) on the declaration.
     Used by the collection headers (list.h, set.h, map.h) to silence
     the check for their internal temporaries without disabling it
     globally. */
  int         da_ignore_p;
  /* Pure definite-assignment candidate: a local pointer (or other
     tracked-for-DA binding) that is NOT an ownership / auto-defer
     candidate.  Leak diagnostics, auto-release synthesis, and ownership
     state transitions must leave these alone — they only participate in
     the DA lattice and the uninit-use warning. */
  int         da_only_p;
  /* A `defer delete x;` / `defer free (x);` that is a direct statement of
     the block declaring x has run: it releases whatever x holds when that
     block ends, which is the end of x's life.  A value assigned to x after
     x was released is therefore covered too (see transfer_assign). */
  int         deferred_release_p;
  /* A `defer` in an enclosing block releases this binding when that block
     exits (or on an early return/throw through it): no leak at exits, and
     reads inside the block before block-end stay valid (§2.6). */
  int         defer_pending_p;
  /* Where a value x still held was overwritten after such a defer (the
     defer frees only the last value): the leak is reported here. */
  int         overwrite_p;
  pos_t       overwrite_pos;
} candidate_t;

DEF_VARR (candidate_t);

/* Interprocedural state (summaries + iteration flags) is declared further
   down, just after `param_attr_t`.  Forward-declared here for the few
   transfer functions and helpers that need to consult it. */
static int   ownership_silent_pass_p;
static node_t func_node_of (node_t func_def_or_decl);
static const char *summary_release_for_init (node_t init);

typedef struct ow_fidx {
  node_t def;
  size_t idx;
} ow_fidx_t;
DEF_HTAB (ow_fidx_t);

/* Per-function analysis context.
 *
 *   dead_p     — control flow has terminated on the current path (return /
 *                throw); transfer functions then become no-ops, and meet
 *                operations skip dead branches.
 *   quiet_p    — set during the CFG worklist's fixpoint iteration so the
 *                transfer functions transition state without firing
 *                diagnostics.  The final diagnostic pass clears this flag
 *                and replays each block once with its stable in-state.
 *                Also gates the `warned_p` write so suppressed diagnostics
 *                don't poison the final pass. */
typedef struct flowctx {
  c2m_ctx_t           c2m_ctx;
  node_t              func_def;
  VARR (candidate_t) *cands;
  int                 dead_p;
  int                 quiet_p;
  int                 verbose_p;
  /* Set when the enclosing N_FUNC_DEF carries __attribute__((da_ignore))
     (decl->da_ignore_p).  Suppresses definite-assignment diagnostics for
     every local in the body — list.h/map.h/set.h methods are annotated. */
  int                 func_da_ignore_p;
  /* Set by transfer_return when the returned expression itself is an
     acquire form (`return new T(...)`, `return malloc(...)`, `return
     detach <acquire>`), even if no intermediate binding was tracked.
     Drives returns_owned_p inference for thin-wrapper functions. */
  int                 returns_owned_inline_p;
  const char         *returns_release_fn_inline;
  /* Set when the function body contains any goto / computed-goto: the
     structural DA state is then unreliable, so uninitialized-store
     diagnostics stay warnings instead of being escalated to errors. */
  int                 body_has_goto_p;
  /* Set while analyzing the operand of a null test (`p == 0`, `p != 0`,
     `!p`): `delete` and `move` null the variable, so testing it afterwards
     reads null, not freed memory (bugs/020). */
  int                 null_test_p;
  /* `throw` statements a `catch (Exception ...)` of an enclosing `try`
     always catches: they don't leave the function, so they aren't exits
     to check for leaks (the handler's path continues; see N_TRY). */
  VARR (node_t)      *caught_throws;
  /* Direct `defer` statements of each block, indexed by block-end markers. */
  VARR (node_t)      *block_exits;
  /* O(1) decl -> candidate index (non-holder candidates only), and the
     per-function set of expression nodes already warned about. */
  HTAB (ow_fidx_t)   *cand_tab;
  VARR (node_t)      *warn_once;
} flowctx_t;

/* Emit-or-suppress helpers used by the transfer functions below.
   diag_active_p returns FALSE during interprocedural inference iterations
   so the silent passes don't emit warnings the user would then see again
   on the final pass. */
static int diag_active_p (flowctx_t *ctx) {
  return !ctx->quiet_p && !ownership_silent_pass_p;
}
static void diag_mark_warned (flowctx_t *ctx, candidate_t *c) {
  if (!ctx->quiet_p && !ownership_silent_pass_p) c->warned_p = 1;
}
static void diag_mark_leak_warned (flowctx_t *ctx, candidate_t *c) {
  if (!ctx->quiet_p && !ownership_silent_pass_p) c->leak_warned_p = 1;
}

/* `-fownership-report`: record the first observed disposition of a tracked
   binding.  Called from every transfer function as it transitions the
   candidate to a terminal state.  First-writer-wins so the recorded site
   reflects source order during the diagnostic replay (quiet_p == 0). */
static void record_disposition (flowctx_t *ctx, candidate_t *c,
                                pos_t pos, const char *kind) {
  if (ctx->quiet_p) return;
  if (c->release_kind != NULL) return;
  c->release_kind = kind;
  c->release_pos  = pos;
}

/* Find a candidate by decl identity.  Returns -1 if not tracked.
   O(1) via ctx->cand_tab (built once per function before the dataflow). */
static int cand_lookup (flowctx_t *ctx, node_t decl) {
  ow_fidx_t key, el;
  if (decl == NULL || ctx->cand_tab == NULL) return -1;
  key.def = decl;
  return HTAB_DO (ow_fidx_t, ctx->cand_tab, key, HTAB_FIND, el) ? (int) el.idx : -1;
}

/* Save / restore / merge state across a branch split. */
static owstate_t state_meet_c (const candidate_t *c, owstate_t a, owstate_t b) {
  /* The bitset join in state_meet already models second names (a live view
     is GONE, a deleted view is FREED), so one associative join serves both. */
  (void) c;
  return state_meet (a, b);
}


/* ────────────────────────────────────────────────────────────────────────
 * Candidate collection: discover tracked bindings before analysis runs.
 * ──────────────────────────────────────────────────────────────────────── */

/* True when a SPEC_DECL initializer is a real rvalue (not missing / N_IGNORE).
   The parse always materialises a placeholder N_IGNORE for "no initializer",
   so a bare non-NULL test would treat every local as definitely assigned. */
static int decl_has_real_init_p (node_t init) {
  return init != NULL && init->code != N_IGNORE;
}

/* Scan declaration attributes for cleanup / da_ignore markers.
   da_ignore also comes from decl->da_ignore_p (set by create_decl from
   binding or function-level attrs); this path covers raw SPEC_DECL_ATTRS. */
static void candidate_scan_attrs (node_t n, int *has_cleanup_p, int *da_ignore_p) {
  *has_cleanup_p = 0;
  *da_ignore_p = 0;
  node_t attrs = SPEC_DECL_ATTRS (n);
  if (attrs != NULL && attr_list_has_da_ignore (attrs))
    *da_ignore_p = 1;
  /* Also honor the bit create_decl already set (covers edge cases). */
  if (n->attr != NULL && n->attr != (void *) ((intptr_t) -1)) {
    decl_t d = (decl_t) n->attr;
    if (d->da_ignore_p) *da_ignore_p = 1;
  }
  if (attrs == NULL || attrs->code != N_LIST) return;
  for (node_t aa = NL_HEAD (attrs->u.ops); aa != NULL; aa = NL_NEXT (aa)) {
    if (aa->code != N_ATTR) continue;
    node_t aname = NL_HEAD (aa->u.ops);
    if (aname != NULL && aname->code == N_ID && aname->u.s.s != NULL
        && strcmp (aname->u.s.s, "cleanup") == 0)
      *has_cleanup_p = 1;
  }
}

/* True if this decl's type is a quiet/POD by-value class (or arena value)
 * that should not participate in unique-resource ownership tracking.
 * Pointer types always may be tracked (TK_POINTER). */
static int ow_decl_is_quiet_byvalue_p (c2m_ctx_t c2m_ctx, decl_t d) {
  struct type *t;
  type_kind_t k;
  if (d == NULL || d->decl_spec.type == NULL) return 0;
  t = d->decl_spec.type;
  if (t->mode == TM_PTR) return 0; /* pointers: still track */
  k = type_kind (c2m_ctx, t);
  return type_kind_ok_byvalue_element_p (k);
}

static node_t peel_casts (node_t n);
static void collect_candidates (c2m_ctx_t c2m_ctx, node_t n, VARR (candidate_t) *out) {
  if (n == NULL) return;
  if (n->code == N_SPEC_DECL) {
    decl_t d = (decl_t) n->attr;
    int collected = 0;
    int skip_own = (d != NULL && ow_decl_is_quiet_byvalue_p (c2m_ctx, d)
                    && !(d->owned_p && !d->unowned_p));
    /* type_kind filter: by-value POD/QUIET/ARENA are not unique-resource
       ownership candidates (bug-detection focus stays on heap owners).
       Still allow definite-assignment path for pointers below. */
    /* Two acquire-discovery paths:
        (1) check-pass-marked `auto_defer_p` bindings whose init matches a
            known acquire form (malloc-family or `new T(...)`);
        (2) interprocedural: any SPEC_DECL whose call initializer resolves
            to a callee whose summary says it returns owned ownership.
       Path (2) lets us track local bindings hooked to user wrappers like
       `auto x = make_buf(...);` without anyone marking them auto_defer_p
       in the check pass.  We only consider locals (scope != top_scope). */
    int auto_defer_path = (!skip_own && d != NULL && d->auto_defer_p);
    const char *ip_release_fn = NULL;
    /* Managed-ownership opt-in: a binding declared `owned` (or `move`-
       initialized from an owned value) joins the GC-like layer.  When its
       initializer isn't already a recognized acquire (the `new`-init case
       sets auto_defer_p too), this flag is what gets it collected — e.g.
       `auto y = move x;`. */
    int owned_managed = (!skip_own && d != NULL && d->owned_p && !d->unowned_p);
    /* `unowned <decl>` opts the binding out of ALL ownership tracking: the
       user takes manual responsibility, so we neither leak-warn nor
       auto-release it, and the interprocedural call-returned-owner path
       below must also skip it (auto_defer_p alone wouldn't, since that
       flag is never set for call/method initializers). */
    if (d != NULL && d->unowned_p) { auto_defer_path = 0; }
    else if (!skip_own && !auto_defer_path && d != NULL && d->scope != NULL
        && d->decl_spec.type != NULL && d->decl_spec.type->mode == TM_PTR
        && !d->decl_spec.typedef_p && !d->decl_spec.static_p
        && !d->decl_spec.thread_local_p) {
      ip_release_fn = summary_release_for_init (SPEC_DECL_INIT (n));
    }
    if (auto_defer_path || ip_release_fn != NULL || owned_managed) {
      node_t init = SPEC_DECL_INIT (n);
      const char *acquire, *release, *name;
      if (auto_defer_path) {
        acquire = acquire_fn_name_of_init (init);
        release = release_fn_for_acquire (acquire);
      } else if (ip_release_fn == NULL && owned_managed) {
        /* Managed binding whose initializer is not a direct acquire — the
           canonical case is `auto y = move x;`.  Ownership of an existing
           owned object flows in; the paired release is `delete`. */
        node_t om_init = init;
        while (om_init != NULL && om_init->code == N_CAST)
          om_init = NL_EL (om_init->u.ops, 1);
        acquire = (om_init != NULL && om_init->code == N_MOVE) ? "move" : "owned";
        release = "delete";
      } else {
        /* IP path: use the callee's actual name as the acquire tag so the
           ownership report reads `x = make_buf(...)` not `x = <ip>(...)`.
           The release fn was captured in the callee's summary. */
        node_t ip_init = init;
        while (ip_init != NULL && ip_init->code == N_CAST)
          ip_init = NL_EL (ip_init->u.ops, 1);
        node_t ip_callee = (ip_init != NULL && ip_init->code == N_CALL)
                            ? NL_HEAD (ip_init->u.ops) : NULL;
        const char *ip_name = callee_name_of (ip_callee);
        acquire = ip_name != NULL ? ip_name : "<ip>";
        release = ip_release_fn;
      }
      name = ownership_spec_decl_name (n);
      if (acquire != NULL && release != NULL && name != NULL) {
        candidate_t c;
        memset (&c, 0, sizeof (c));
        c.decl         = n;
        c.name         = name;
        c.acquire_fn   = acquire;
        c.release_fn   = release;
        c.acquire_pos  = POS (n);
        c.state        = OS_UNOWNED; /* becomes OS_OWNED when its decl is hit */
        c.managed_p    = (d != NULL && d->owned_p) ? 1 : 0;
        /* Real initializer => DA_INIT; bare `T *p;` stays DA_UNINIT. */
        c.da_state     = decl_has_real_init_p (init) ? DA_INIT : DA_UNINIT;
        c.da_only_p    = 0;
        c.nonnull_p    = init != NULL && peel_casts (init) != NULL
                         && peel_casts (init)->code == N_NEW;
        candidate_scan_attrs (n, &c.has_cleanup_p, &c.da_ignore_p);
        VARR_PUSH (candidate_t, out, c);
        collected = 1;
      }
    }
    /* Definite-assignment path: track local pointer bindings that are not
       already ownership candidates.  This is how `int *p;` without an
       initializer is recognised so a later `*p` can warn (and gen can
       zero-init so the null guard traps the wild read at runtime). */
    if (!collected && d != NULL && !d->unowned_p
        && d->scope != NULL && d->scope != top_scope
        && d->scope->code == N_BLOCK
        && d->decl_spec.type != NULL && d->decl_spec.type->mode == TM_PTR
        && !d->decl_spec.typedef_p && !d->decl_spec.extern_p
        && !d->decl_spec.static_p && !d->decl_spec.thread_local_p) {
      const char *name = ownership_spec_decl_name (n);
      node_t init = SPEC_DECL_INIT (n);
      /* Skip the synthesized method receiver: create_decl stores `this` as a
         block-scoped pointer SPEC_DECL without an initializer, so without this
         gate it would look like an uninitialized local and later gen could
         interfere.  Real parameters live on the N_FUNC param list; we only
         walk the function body for DA candidates (see analyze_function). */
      if (name != NULL && strcmp (name, "this") != 0) {
        candidate_t c;
        memset (&c, 0, sizeof (c));
        c.decl         = n;
        c.name         = name;
        c.acquire_fn   = "<da>";
        c.release_fn   = NULL; /* no ownership / release semantics */
        c.acquire_pos  = POS (n);
        c.state        = OS_UNOWNED;
        c.da_state     = decl_has_real_init_p (init) ? DA_INIT : DA_UNINIT;
        c.da_only_p    = 1;
        candidate_scan_attrs (n, &c.has_cleanup_p, &c.da_ignore_p);
        VARR_PUSH (candidate_t, out, c);
      }
    }
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    collect_candidates (c2m_ctx, c, out);
  if (n->code == N_CATCH) {
    /* catch (C e): the parser declares `e` first in the handler block with no
       initializer; the exception dispatch assigns it before the handler
       runs, so it starts definitely assigned. */
    node_t handler = NL_EL (n->u.ops, 2);
    node_t items = handler != NULL && handler->code == N_BLOCK ? NL_EL (handler->u.ops, 1) : NULL;
    node_t first = items != NULL ? NL_HEAD (items->u.ops) : NULL;
    if (first != NULL && first->code == N_SPEC_DECL)
      for (size_t i = 0; i < VARR_LENGTH (candidate_t, out); i++)
        if (VARR_ADDR (candidate_t, out)[i].decl == first)
          VARR_ADDR (candidate_t, out)[i].da_state = DA_INIT;
  }
}

/* Seed param-typed candidates so the analyzer can infer summaries.
   Walks the function's declarator-N_FUNC param list, and for each
   pointer-typed N_SPEC_DECL adds a candidate with `param_p=1` and an
   initial conceptual state of OS_OWNED (assume caller passes ownership).
   `this` is skipped.  Non-pointer params are skipped (we can't track
   ownership of an int).

   These candidates serve two purposes:
   1. Their final dataflow state drives summary inference (RELEASES /
      BORROWS / DEFAULT) at the end of the pass.
   2. They participate in transfer_call / transfer_assign exactly like
      heap-acquire candidates, so `free(p)` on a parameter is recognized
      as a release and the function gets ((releases)) inferred. */
/* TRUE when PARAM is declared `owned` (__attribute__((owned))). */
static int param_declared_owned_p (node_t param) {
  node_t attrs = param != NULL && param->code == N_SPEC_DECL ? SPEC_DECL_ATTRS (param) : NULL;
  if (attrs == NULL || attrs->code != N_LIST) return FALSE;
  for (node_t a = NL_HEAD (attrs->u.ops); a != NULL; a = NL_NEXT (a)) {
    node_t name = a->code == N_ATTR ? NL_HEAD (a->u.ops) : NULL;
    if (name != NULL && name->code == N_ID && name->u.s.s != NULL
        && strcmp (name->u.s.s, "owned") == 0)
      return TRUE;
  }
  return FALSE;
}

static void collect_param_candidates (c2m_ctx_t c2m_ctx, node_t func_def,
                                      VARR (candidate_t) *out) {
  (void) c2m_ctx;
  node_t fn = func_node_of (func_def);
  if (fn == NULL) return;
  node_t params = NL_HEAD (fn->u.ops);
  if (params == NULL || params->code != N_LIST) return;
  size_t pos = 0;
  for (node_t p = NL_HEAD (params->u.ops); p != NULL; p = NL_NEXT (p), pos++) {
    if (p->code == N_DOTS) break;
    if (p->code != N_SPEC_DECL) continue;
    decl_t pd = (decl_t) p->attr;
    if (pd == NULL) continue;
    if (pd->decl_spec.type == NULL || pd->decl_spec.type->mode != TM_PTR) continue;
    /* Skip the implicit `this` receiver of class methods. */
    node_t declr = SPEC_DECL_DECL (p);
    if (declr == NULL || declr->code != N_DECL) continue;
    node_t id = DECL_ID (declr);
    if (id == NULL || id->code != N_ID) continue;
    if (id->u.s.s != NULL && strcmp (id->u.s.s, "this") == 0) continue;

    candidate_t c;
    memset (&c, 0, sizeof (c));
    c.decl         = p;
    c.name         = id->u.s.s != NULL ? id->u.s.s : "<param>";
    c.acquire_fn   = "<param>";
    c.release_fn   = "free";   /* assume free for diag strings; actual release
                                  is inferred from how the body treats it */
    c.acquire_pos  = POS (p);
    c.state        = OS_OWNED; /* assume caller passed ownership */
    c.param_p      = 1;
    c.param_pos    = pos;
    c.owned_param_p = param_declared_owned_p (p);
    c.da_state     = DA_INIT; /* parameters are inputs, considered defined */
    c.da_only_p    = 0;
    VARR_PUSH (candidate_t, out, c);
  }
}

/* ────────────────────────────────────────────────────────────────────────
 * Diagnostics.
 *
 * Emit at every exit point we reach (function-end, N_RETURN, throw), but
 * only once per candidate — the `warned_p` flag guards re-firing if a
 * function has multiple return paths.
 * ──────────────────────────────────────────────────────────────────────── */

static void check_exit_state (flowctx_t *ctx, pos_t exit_pos, const char *exit_kind) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() macro hygiene */
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  (void) exit_pos;
  (void) c2m_ctx;
  if (!diag_active_p (ctx)) return; /* worklist mode: state-only, no emit */
  for (size_t i = 0; i < n; i++) {
    candidate_t *c = &a[i];
    if (c->warned_p || c->leak_warned_p) continue;
    /* __attribute__((cleanup(fn))) on the declaration means the user has
       arranged automatic release via GCC's RAII attribute.  Skip our leak
       diagnostics for these bindings. */
    if (c->has_cleanup_p) continue;
    /* A `defer` in an enclosing block releases it on this exit path (except
       a local whose earlier value was already overwritten: overwrite_p). */
    if (c->defer_pending_p && (c->param_p || c->managed_p || !c->overwrite_p)) continue;
    /* An `owned` parameter is the function's to release or hand on. */
    if (c->param_p && c->owned_param_p
        && (c->state == OS_OWNED || ow_maybe_owned_p (c->state))) {
      warning (ctx->c2m_ctx, c->acquire_pos,
               "leak: the `owned` parameter `%s` is %sstill held at %s: this function "
               "took ownership, so it must release it\n"
               "  hint: `delete %s;`, hand it on with `move %s`, or store it in a field "
               "(or make the parameter plain if the function only reads it)",
               c->name, ow_maybe_owned_p (c->state) ? "on some paths " : "", exit_kind,
               c->name, c->name);
      diag_mark_leak_warned (ctx, c);
      continue;
    }
    /* Other parameters are tracked only to infer summaries; the caller still
       owns them, so it's not a leak if they stay Owned at function exit. */
    if (c->param_p) continue;
    /* Pure DA candidates have no ownership / release responsibility. */
    if (c->da_only_p || c->release_fn == NULL) continue;
    /* Managed (`owned` / `move`) bindings never leak: the compiler
       guarantees a scope-exit release (synthesized in cfg_emit_diagnostics)
       unless ownership was moved out (escapes_p).  Suppress all leak
       diagnostics for them. */
    if (c->managed_p) continue;
    /* `delete` is a statement keyword (`delete p;`), not a function call,
       so don't render it with the function-call parens that suit `free(p)`. */
    int delete_p = (c->release_fn != NULL && strcmp (c->release_fn, "delete") == 0);
    /* Name the acquire as the user wrote it: `new T(...)`, a dict literal,
       `json(...)`, or an IP-discovered wrapper's call (`spawn(...)`). */
    char acq_buf[128];
    const char *acq_desc = acquire_desc (c->acquire_fn, acq_buf, sizeof (acq_buf));
    if (c->overwrite_p) {
      char rel[160];
      if (delete_p) snprintf (rel, sizeof (rel), "delete %s;", c->name);
      else snprintf (rel, sizeof (rel), "%s(%s);", c->release_fn, c->name);
      warning (ctx->c2m_ctx, c->overwrite_pos,
               "leak: this assignment replaces the value `%s` still holds, and "
               "the deferred release frees only the last one\n"
               "  hint: add `%s` before the assignment, or use another variable",
               c->name, rel);
      diag_mark_leak_warned (ctx, c);
    } else if (c->state == OS_OWNED) {
      if (delete_p)
        warning (ctx->c2m_ctx, c->acquire_pos,
                 "leak: `%s` allocated by %s is still owned at %s "
                 "but never `delete`d, returned, or stored elsewhere\n"
                 "  hint: add `defer delete %s;` right after this declaration, "
                 "or mark the binding `unowned` to silence this check",
                 c->name, acq_desc, exit_kind, c->name);
      else
        warning (ctx->c2m_ctx, c->acquire_pos,
                 "leak: `%s` allocated by `%s()` is still owned at %s but "
                 "never `%s()`d, returned, or stored elsewhere\n"
                 "  hint: add `defer %s(%s);` right after this declaration, "
                 "or mark the binding `unowned` to silence this check",
                 c->name, c->acquire_fn, exit_kind, c->release_fn,
                 c->release_fn, c->name);
      diag_mark_leak_warned (ctx, c);
    } else if (ow_maybe_owned_p (c->state) && !ow_lent_only_p (c->state)) {
      /* (Lent-only states: every owning path was lent to an opaque C call
         that may have kept it, so — as with OS_LENT — no leak report.) */
      if (delete_p)
        warning (ctx->c2m_ctx, c->acquire_pos,
                 "potential leak: `%s` allocated by %s may be owned on "
                 "some path reaching %s (some branches `delete` or escape it, "
                 "others do not)\n"
                 "  hint: declare it `owned` (freed automatically until `move`d), "
                 "add `defer delete %s;` after the allocation, or `delete %s;` on "
                 "every path that does not hand it off",
                 c->name, acq_desc, exit_kind, c->name, c->name);
      else
        warning (ctx->c2m_ctx, c->acquire_pos,
                 "potential leak: `%s` allocated by `%s()` may be owned on "
                 "some path reaching %s (some branches `%s()` or escape it, "
                 "others do not)\n"
                 "  hint: declare it `owned` (freed automatically until `move`d), "
                 "add `defer %s(%s);` after the allocation, or `%s(%s);` on "
                 "every path that does not hand it off",
                 c->name, c->acquire_fn, exit_kind, c->release_fn,
                 c->release_fn, c->name, c->release_fn, c->name);
      diag_mark_leak_warned (ctx, c);
    }
  }
}

/* ────────────────────────────────────────────────────────────────────────
 * Function-parameter attribute handling (Step H).
 *
 * Walks the callee's declarator to find its N_FUNC node and per-position
 * parameter SPEC_DECLs, then classifies each parameter by the attributes
 * the user attached to it.  Recognises three names today, all standard C
 * extension syntax that GCC/Clang accept (they emit a -Wattributes warning
 * for the unknown ones but still compile):
 *
 *   __attribute__((borrows))   The function reads the pointer but does not
 *                              retain or release it.  Equivalent to adding
 *                              the callee to the non-retaining table on a
 *                              per-arg basis.
 *   __attribute__((releases))  The function takes ownership of the pointer
 *                              and frees it.  Caller's binding goes Released.
 *   __attribute__((acquires))  (Reserved.  Future: function returns a
 *                              freshly-acquired pointer.)
 *
 * Direct function calls only — the callee N_ID must resolve to an N_FUNC_DEF
 * or to an N_SPEC_DECL prototype.  Indirect calls via function-pointer
 * parameters / locals are not yet annotated; those still fall through to
 * the conservative-escape default.  Annotating function-pointer parameter
 * types is the natural extension and the obvious next step. */

typedef enum {
  PA_DEFAULT  = 0,   /* unannotated: the callee borrows (the caller keeps ownership) */
  PA_BORROWS,        /* explicitly borrows (the default, spelled out) */
  PA_RELEASES,       /* ((releases)): the callee frees the argument */
  PA_TAKES,          /* `owned T *p`: the callee takes ownership; the caller writes `move x` */
} param_attr_t;

/* ────────────────────────────────────────────────────────────────────────
 * Interprocedural function summaries.
 *
 * One entry per analyzed function definition in this TU.  The summary is
 * computed at the end of each per-function dataflow pass by inspecting
 * the final state of param-typed candidates: a parameter that's
 * RELEASED on every reachable path infers ((releases)); one that stays
 * OWNED everywhere infers ((borrows)); anything else stays PA_DEFAULT.
 *
 * Summaries are consumed by transfer_call when a call's matching
 * parameter has no explicit attribute, giving us free-equivalent
 * recognition of user-written wrappers without annotation.
 *
 * Iteration: ownership_run() walks the module repeatedly, capping at
 * OWNERSHIP_MAX_PASSES.  We stop early when no summary changes between
 * passes; only the final pass emits diagnostics.
 */
#define OWNERSHIP_MAX_PASSES 4

typedef struct func_summary {
  node_t        func_def;        /* identity key */
  size_t        param_count;
  param_attr_t *param_attrs;     /* owned; reg_malloc'd per slot */
  int           returns_owned_p; /* function returns ownership of a fresh resource */
  /* When returns_owned_p, the matching release_fn name ("free" or
     "delete") so caller-side acquisition picks the right diagnostic and
     auto-release synthesis form. */
  const char   *returns_release_fn;
} func_summary_t;
DEF_VARR (func_summary_t);

/* Module-scope summary storage.  Owned by ownership_run() across iterations
   so transfer_call can consult summaries built on previous passes.  Reset
   at the start of each TU. */
static VARR (func_summary_t) *func_summaries = NULL;
static int   summaries_dirty_p   = 0;   /* set when any summary changed this pass */
static int   summaries_pass_idx  = 0;   /* current iteration (0 = first pass) */

/* ──────────────────────────────────────────────────────────────────────
 * Call-graph worklist registry.
 *
 * One record per function definition (plus records for any prototype whose
 * summary was queried).  While `analyze_function` runs for a function F,
 * `ow_curr_idx` points at F's record and every interprocedural summary
 * query records a dependency edge "F reads G's summary".  summary_lookup
 * is the single funnel for those queries (summary_param_attr,
 * return_expr_is_acquire_p and summary_release_for_init all go through
 * it), so the recorded edges are exactly the dynamic dependency frontier.
 *
 * When G's summary later changes, precisely the recorded dependents are
 * pushed on a worklist and re-analyzed — replacing the old fixed-count
 * whole-module re-walks with a classic fixpoint iteration.  The registry
 * also caches each function's "trivial" verdict (the no-candidate early
 * exit in analyze_function) so the final diagnostics pass can skip
 * functions that provably emit nothing.
 * ────────────────────────────────────────────────────────────────────── */
typedef struct ow_funcinfo {
  node_t func_def;        /* key: N_FUNC_DEF (or a queried N_SPEC_DECL proto) */
  VARR (int) *dependents; /* ow_funcs indices of funcs that queried our summary */
  size_t summary_idx_p1;  /* 1-based index into func_summaries; 0 = none yet */
  unsigned char on_worklist_p;
  unsigned char trivial_p; /* last analysis took the no-candidate early exit */
  unsigned char analyzed_p;
} ow_funcinfo_t;
DEF_VARR (ow_funcinfo_t);

/* Per-TU memoization of pure callee-body queries (out-store parameters and
   identity wrappers), so dataflow passes don't re-walk callee ASTs (§5). */
typedef struct ow_param_query {
  node_t def;
  size_t pos;
  int result; /* out-store src index, or 1/0 for identity return */
} ow_param_query_t;
DEF_HTAB (ow_param_query_t);

static htab_hash_t ow_pq_hash (ow_param_query_t e, void *arg MIR_UNUSED) {
  return (htab_hash_t) mir_hash_finish (
    mir_hash_step (mir_hash_step (mir_hash_init (0x53), (uint64_t) e.def), (uint64_t) e.pos));
}
static int ow_pq_eq (ow_param_query_t a, ow_param_query_t b, void *arg MIR_UNUSED) {
  return a.def == b.def && a.pos == b.pos;
}

static HTAB (ow_param_query_t) *ow_out_store_tab = NULL;
static HTAB (ow_param_query_t) *ow_identity_tab = NULL;

static int ow_pq_lookup (HTAB (ow_param_query_t) *tab, node_t def, size_t pos, int *found_p) {
  ow_param_query_t key, el;
  key.def = def;
  key.pos = pos;
  if (tab != NULL && HTAB_DO (ow_param_query_t, tab, key, HTAB_FIND, el)) {
    *found_p = 1;
    return el.result;
  }
  *found_p = 0;
  return 0;
}

static void ow_pq_insert (HTAB (ow_param_query_t) *tab, node_t def, size_t pos, int result) {
  ow_param_query_t el;
  if (tab == NULL) return;
  el.def = def;
  el.pos = pos;
  el.result = result;
  HTAB_DO (ow_param_query_t, tab, el, HTAB_INSERT, el);
}

static VARR (ow_funcinfo_t) *ow_funcs = NULL;
static VARR (int) *ow_worklist = NULL;
static HTAB (ow_fidx_t) *ow_fidx_tab = NULL;
static MIR_alloc_t ow_alloc;               /* captured by ownership_run */
static node_t ow_module;                   /* current TU root (catch-all check) */
static size_t ow_curr_idx = (size_t) -1;   /* record of the func being analyzed */
static int ow_inference_p = 0;             /* 1 = silent inference (track + enqueue) */
static int ow_last_install_changed_p = 0;  /* summary changed during curr analysis */
static int ow_last_trivial_p = 0;          /* curr analysis took the trivial exit */

/* Function name -> its N_FUNC_DEF.  A call resolves to the first declaration
   the check pass saw, which is the prototype when there is one, but
   summaries belong to the definition: without this, `clear (p); free (p);`
   with clear prototyped earlier (libogg) found no summary, treated `p` as
   handed off, and reported the free as a double-free risk.  Filled before
   inference so a call reaching a definition further down still finds it. */
typedef struct ow_fname {
  const char *name;
  node_t def;
} ow_fname_t;
DEF_HTAB (ow_fname_t);
static HTAB (ow_fname_t) *ow_fname_tab = NULL;

static htab_hash_t ow_fname_hash (ow_fname_t e, void *arg MIR_UNUSED) {
  return (htab_hash_t) mir_hash (e.name, strlen (e.name), 0x52);
}
static int ow_fname_eq (ow_fname_t e1, ow_fname_t e2, void *arg MIR_UNUSED) {
  return strcmp (e1.name, e2.name) == 0;
}

/* The N_ID naming a N_FUNC_DEF or a N_SPEC_DECL: op 1 is the declarator. */
static const char *ow_decl_name (node_t n) {
  node_t declarator, id;

  if (n == NULL || (n->code != N_FUNC_DEF && n->code != N_SPEC_DECL)) return NULL;
  declarator = NL_EL (n->u.ops, 1);
  if (declarator == NULL || declarator->code != N_DECL) return NULL;
  id = NL_HEAD (declarator->u.ops);
  return id != NULL && id->code == N_ID ? id->u.s.s : NULL;
}

static void ow_collect_func_defs (node_t n) {
  if (n == NULL) return;
  if (n->code == N_FUNC_DEF) {
    ow_fname_t el, key;
    if ((key.name = ow_decl_name (n)) != NULL
        && !HTAB_DO (ow_fname_t, ow_fname_tab, key, HTAB_FIND, el)) {
      key.def = n;
      HTAB_DO (ow_fname_t, ow_fname_tab, key, HTAB_INSERT, el);
    }
    return; /* no function definitions nested in a body */
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) ow_collect_func_defs (c);
}

static htab_hash_t ow_fidx_hash (ow_fidx_t e, void *arg MIR_UNUSED) {
  return (htab_hash_t) mir_hash_finish (mir_hash_step (mir_hash_init (0x51), (uint64_t) e.def));
}
static int ow_fidx_eq (ow_fidx_t e1, ow_fidx_t e2, void *arg MIR_UNUSED) {
  return e1.def == e2.def;
}

/* Get-or-create the registry record for DEF; returns its ow_funcs index. */
static size_t ow_func_idx (node_t def) {
  ow_fidx_t el, key;

  key.def = def;
  if (HTAB_DO (ow_fidx_t, ow_fidx_tab, key, HTAB_FIND, el)) return el.idx;
  {
    ow_funcinfo_t fi;

    memset (&fi, 0, sizeof (fi));
    fi.func_def = def;
    VARR_CREATE (int, fi.dependents, ow_alloc, 4);
    key.idx = VARR_LENGTH (ow_funcinfo_t, ow_funcs);
    VARR_PUSH (ow_funcinfo_t, ow_funcs, fi);
    HTAB_DO (ow_fidx_t, ow_fidx_tab, key, HTAB_INSERT, el);
    return key.idx;
  }
}

/* Record "the function currently being analyzed reads DEF_IDX's summary".
   Deduped linearly — dependent lists are short in practice. */
static void ow_record_dep (size_t def_idx) {
  ow_funcinfo_t *fi;
  int me;

  if (ow_curr_idx == (size_t) -1) return;
  fi = &VARR_ADDR (ow_funcinfo_t, ow_funcs)[def_idx];
  me = (int) ow_curr_idx;
  for (size_t i = VARR_LENGTH (int, fi->dependents); i-- > 0;)
    if (VARR_GET (int, fi->dependents, i) == me) return;
  VARR_PUSH (int, fi->dependents, me);
}

/* IDX's summary changed: queue every already-analyzed dependent for
   re-analysis (unanalyzed ones will be reached by the ongoing walk). */
static void ow_enqueue_dependents (size_t idx) {
  VARR (int) *deps = VARR_ADDR (ow_funcinfo_t, ow_funcs)[idx].dependents;

  for (size_t i = 0; i < VARR_LENGTH (int, deps); i++) {
    int d = VARR_GET (int, deps, i);
    ow_funcinfo_t *dep = &VARR_ADDR (ow_funcinfo_t, ow_funcs)[d];

    if (dep->on_worklist_p || !dep->analyzed_p) continue;
    if (dep->func_def == NULL || dep->func_def->code != N_FUNC_DEF) continue;
    dep->on_worklist_p = 1;
    VARR_PUSH (int, ow_worklist, d);
  }
}

/* Find a summary by function-def identity (O(1) via the registry).
   Returns NULL if not yet computed.  No dependency recording — used by
   summary_install itself; analysis-side queries go through summary_lookup
   below. */
static func_summary_t *summary_lookup_raw (node_t func_def) {
  ow_fidx_t el, key;
  size_t sidx;

  if (func_summaries == NULL || func_def == NULL || ow_fidx_tab == NULL) return NULL;
  key.def = func_def;
  if (!HTAB_DO (ow_fidx_t, ow_fidx_tab, key, HTAB_FIND, el)) return NULL;
  sidx = VARR_GET (ow_funcinfo_t, ow_funcs, el.idx).summary_idx_p1;
  if (sidx == 0) return NULL;
  return &VARR_ADDR (func_summary_t, func_summaries)[sidx - 1];
}

/* Analysis-side summary query: also records the call-graph dependency so a
   later change to FUNC_DEF's summary re-queues exactly the affected
   callers (including queries that return NULL now but gain a summary
   later, and self-queries of recursive functions). */
static func_summary_t *summary_lookup (node_t func_def) {
  if (func_summaries == NULL || func_def == NULL || ow_fidx_tab == NULL) return NULL;
  if (ow_curr_idx != (size_t) -1) ow_record_dep (ow_func_idx (func_def));
  return summary_lookup_raw (func_def);
}

/* Install (or update in place) a summary for func_def.  Marks
   summaries_dirty_p when the stored value differs from the previous one
   so ownership_run knows to keep iterating. */
static void summary_install (c2m_ctx_t c2m_ctx, node_t func_def,
                             size_t param_count,
                             const param_attr_t *param_attrs,
                             int returns_owned_p,
                             const char *returns_release_fn) {
  func_summary_t *s = summary_lookup_raw (func_def);
  int changed_p = 0;
  if (s == NULL) {
    func_summary_t fresh;
    fresh.func_def           = func_def;
    fresh.param_count        = param_count;
    fresh.param_attrs        = param_count == 0 ? NULL
      : reg_malloc (c2m_ctx, param_count * sizeof (param_attr_t));
    for (size_t i = 0; i < param_count; i++) fresh.param_attrs[i] = param_attrs[i];
    fresh.returns_owned_p    = returns_owned_p;
    fresh.returns_release_fn = returns_release_fn;
    VARR_PUSH (func_summary_t, func_summaries, fresh);
    VARR_ADDR (ow_funcinfo_t, ow_funcs)[ow_func_idx (func_def)].summary_idx_p1
      = VARR_LENGTH (func_summary_t, func_summaries);
    changed_p = 1;
  } else {
    if (s->returns_owned_p != returns_owned_p) changed_p = 1;
    s->returns_owned_p = returns_owned_p;
    if (s->returns_release_fn != returns_release_fn) {
      if (s->returns_release_fn == NULL || returns_release_fn == NULL
          || strcmp (s->returns_release_fn, returns_release_fn) != 0)
        changed_p = 1;
      s->returns_release_fn = returns_release_fn;
    }
    for (size_t i = 0; i < param_count && i < s->param_count; i++) {
      if (s->param_attrs[i] != param_attrs[i]) {
        changed_p = 1; s->param_attrs[i] = param_attrs[i];
      }
    }
  }
  if (changed_p) {
    summaries_dirty_p = 1;
    ow_last_install_changed_p = 1;
  }
}

/* Read inferred attribute for a callee parameter; PA_DEFAULT if no summary. */
static param_attr_t summary_param_attr (node_t callee_def, size_t pos) {
  func_summary_t *s = summary_lookup (callee_def);
  if (s == NULL || pos >= s->param_count) return PA_DEFAULT;
  return s->param_attrs[pos];
}

/* Return TRUE and (via out_release_fn) the matching release form if `expr`
   is an acquire shape:  N_NEW (anywhere), an N_CALL to a known acquire fn,
   or an N_CALL to a function with returns_owned_p summary.  Peels
   `(T)<expr>` casts and `detach <expr>` wrappers.  Used by transfer_return
   so thin wrappers like  `Box* spawn(int v) { return detach new Box(v); }`
   get returns_owned_p inferred even though there's no intermediate
   binding to drive the candidate-based path. */
static int return_expr_is_acquire_p (node_t expr, const char **out_release_fn) {
  if (out_release_fn != NULL) *out_release_fn = NULL;
  /* Peel any number of casts and a leading detach. */
  for (;;) {
    if (expr == NULL) return 0;
    if (expr->code == N_CAST) { expr = NL_EL (expr->u.ops, 1); continue; }
    if (expr->code == N_DETACH) { expr = NL_HEAD (expr->u.ops); continue; }
    break;
  }
  if (expr->code == N_NEW) {
    if (out_release_fn != NULL) *out_release_fn = "delete";
    return 1;
  }
  if (expr->code == N_CALL) {
    node_t callee = NL_HEAD (expr->u.ops);
    const char *cname = callee_name_of (callee);
    if (cname != NULL && callee != NULL && callee->code == N_ID) {
      /* Hard-coded acquire table mirror.  Keep in sync with
         release_fn_for_acquire.  Only meaningful for free-function names. */
      const char *r = NULL;
      if (strcmp (cname, "malloc")  == 0) r = "free";
      else if (strcmp (cname, "calloc")  == 0) r = "free";
      else if (strcmp (cname, "realloc") == 0) r = "free";
      else if (strcmp (cname, "strdup")  == 0) r = "free";
      else if (strcmp (cname, "strndup") == 0) r = "free";
      if (r != NULL) { if (out_release_fn != NULL) *out_release_fn = r; return 1; }
    }
    /* IP-summary lookup — works for both `wrap(...)` and `obj->method(...)`. */
    node_t def = callee_def_node (callee);
    if (def != NULL) {
      func_summary_t *s = summary_lookup (def);
      if (s != NULL && s->returns_owned_p) {
        if (out_release_fn != NULL)
          *out_release_fn = s->returns_release_fn != NULL ? s->returns_release_fn : "free";
        return 1;
      }
    }
  }
  return 0;
}

/* IP variant of acquire detection: resolve an N_CALL init through summary
   lookup.  Returns the release_fn name ("free" / "delete") when the
   callee's summary says it returns owned, or NULL otherwise.  Used by
   collect_candidates and transfer_assign to recognize wrapper-style
   acquires like
     auto p = make_buf(64);   // make_buf has summary.returns_owned_p
   without needing the callee in the hard-coded acquire table. */
static const char *summary_release_for_init (node_t init) {
  while (init != NULL && init->code == N_CAST)
    init = NL_EL (init->u.ops, 1);
  if (init == NULL || init->code != N_CALL) return NULL;
  node_t callee = NL_HEAD (init->u.ops);
  /* Builtins documented to return a fresh heap collection the caller
     deletes: `s.Split (",")` (List<String>*), `arr.ToList ()` (List<T>*). */
  {
    const char *bn = callee_name_of (callee);
    struct expr *ie = (struct expr *) init->attr;
    if (bn != NULL && ie != NULL && ie->type != NULL && ie->type->mode == TM_PTR
        && ie->type->u.ptr_type != NULL && ie->type->u.ptr_type->mode == TM_CLASS
        && (strcmp (bn, "Split") == 0 || strcmp (bn, "ToList") == 0
            || strcmp (bn, "c2m_str_split") == 0))
      return "delete";
  }
  /* Resolve free-function *and* method callees (`obj->query(...)`,
     `Class.open(...)`) to their def so the IP summary applies to both. */
  node_t def = callee_def_node (callee);
  if (def == NULL) return NULL;
  func_summary_t *s = summary_lookup (def);
  if (s == NULL || !s->returns_owned_p) return NULL;
  /* Default to "free" if we somehow lost the release fn (shouldn't happen). */
  return s->returns_release_fn != NULL ? s->returns_release_fn : "free";
}

/* Locate the N_FUNC node inside a function definition's or prototype's
 * declarator.  Returns NULL if the input isn't a function declaration. */
static node_t func_node_of (node_t func_def_or_decl) {
  node_t decl_node = NULL;
  node_t decl_list;
  if (func_def_or_decl == NULL) return NULL;
  if (func_def_or_decl->code == N_FUNC_DEF)
    decl_node = FUNC_DEF_DECL (func_def_or_decl);
  else if (func_def_or_decl->code == N_SPEC_DECL)
    decl_node = SPEC_DECL_DECL (func_def_or_decl);
  else
    return NULL;
  if (decl_node == NULL || decl_node->code != N_DECL) return NULL;
  /* The declarator's operand 1 is an N_LIST of type modifiers (N_POINTER,
     N_FUNC, N_ARR).  Find the N_FUNC. */
  decl_list = NL_NEXT (NL_HEAD (decl_node->u.ops));
  if (decl_list == NULL || decl_list->code != N_LIST) return NULL;
  for (node_t n = NL_HEAD (decl_list->u.ops); n != NULL; n = NL_NEXT (n))
    if (n->code == N_FUNC) return n;
  return NULL;
}

/* Get the parameter at position i (0-based) in a function's parameter
 * list.  Returns the parameter's SPEC_DECL (or N_TYPE for unnamed-type-only
 * params), or NULL if the callee has no such position or hits varargs. */
static node_t param_at_pos (node_t func_def_or_decl, size_t i) {
  node_t fn = func_node_of (func_def_or_decl);
  node_t params;
  size_t idx = 0;
  if (fn == NULL) return NULL;
  params = NL_HEAD (fn->u.ops);
  if (params == NULL || params->code != N_LIST) return NULL;
  for (node_t p = NL_HEAD (params->u.ops); p != NULL; p = NL_NEXT (p)) {
    if (p->code == N_DOTS) return NULL; /* varargs region; no per-position attr */
    if (idx == i) return p;
    idx++;
  }
  return NULL;
}

/* Classify a parameter node by its recognised attribute, if any. */
static param_attr_t classify_param_attr (node_t param) {
  node_t attrs;
  if (param == NULL || param->code != N_SPEC_DECL) return PA_DEFAULT;
  attrs = SPEC_DECL_ATTRS (param);
  if (attrs == NULL || attrs->code != N_LIST) return PA_DEFAULT;
  for (node_t a = NL_HEAD (attrs->u.ops); a != NULL; a = NL_NEXT (a)) {
    node_t name;
    if (a->code != N_ATTR) continue;
    name = NL_HEAD (a->u.ops);
    if (name == NULL || name->code != N_ID || name->u.s.s == NULL) continue;
    if (strcmp (name->u.s.s, "borrows")  == 0) return PA_BORROWS;
    if (strcmp (name->u.s.s, "releases") == 0) return PA_RELEASES;
    if (strcmp (name->u.s.s, "owned") == 0) return PA_TAKES;
  }
  return PA_DEFAULT;
}

/* TRUE when some parameter of a prototype carries ((borrows)) / ((releases)). */
static int decl_has_param_attrs_p (node_t decl) {
  node_t fn = func_node_of (decl), params;
  if (fn == NULL || (params = NL_HEAD (fn->u.ops)) == NULL || params->code != N_LIST) return FALSE;
  for (node_t p = NL_HEAD (params->u.ops); p != NULL && p->code != N_DOTS; p = NL_NEXT (p))
    if (classify_param_attr (p) != PA_DEFAULT) return TRUE;
  return FALSE;
}

/* callee_def_of's answer for a prototype is fixed once ow_collect_func_defs
   has run, and it is asked for every call by several scans: memoized per
   prototype node (open addressing; ow_callee_memo_clear at each run). */
#define OW_CALLEE_MEMO_SIZE 4096
static struct { node_t proto, def; } ow_callee_memo[OW_CALLEE_MEMO_SIZE];
static void ow_callee_memo_clear (void) { memset (ow_callee_memo, 0, sizeof (ow_callee_memo)); }

/* Resolve a call's callee N_ID to its declaring N_FUNC_DEF or N_SPEC_DECL
 * prototype.  Returns NULL for indirect calls (function-pointer expressions)
 * and for anything we can't statically resolve. */
static node_t callee_def_of (node_t callee) {
  node_t def = callee_def_node (callee);
  if (def == NULL) return NULL;
  if (def->code == N_FUNC_DEF) return def;
  if (def->code == N_SPEC_DECL) {
    ow_fname_t el, key;
    node_t res = def;
    size_t h = ((uintptr_t) def >> 4) & (OW_CALLEE_MEMO_SIZE - 1), probes;
    for (probes = 0; probes < 8; probes++, h = (h + 1) & (OW_CALLEE_MEMO_SIZE - 1)) {
      if (ow_callee_memo[h].proto == def) return ow_callee_memo[h].def;
      if (ow_callee_memo[h].proto == NULL) break;
    }
    /* A prototype: use the definition, which owns the summary -- unless the
       prototype's own parameters carry explicit attributes, which win. */
    if (ow_fname_tab != NULL && (key.name = ow_decl_name (def)) != NULL
        && HTAB_DO (ow_fname_t, ow_fname_tab, key, HTAB_FIND, el)
        && !decl_has_param_attrs_p (def))
      res = el.def;
    if (probes < 8) { ow_callee_memo[h].proto = def; ow_callee_memo[h].def = res; }
    return res;
  }
  return NULL;
}

/* ────────────────────────────────────────────────────────────────────────
 * Transfer functions and the structured-flow analyser.
 *
 * We do structured flow over the AST rather than a fully-flattened CFG.
 * c2mir's source language doesn't use `goto` heavily and the structured
 * approach keeps the implementation small.  Each control construct splits
 * the state, recurses with `analyze`, and meets results.  Loops are
 * handled with a conservative single-iteration widening (see
 * `state_widen_owned_to_maybe`) until the worklist-style fixpoint lands.
 * ──────────────────────────────────────────────────────────────────────── */

static void analyze (flowctx_t *ctx, node_t n);
static int is_zero_constant (node_t n);

/* Strip leading C casts from an expression.  Used to recognise idioms like
 * `(char *) tf` as still being a direct identifier reference to `tf`. */
static node_t peel_casts (node_t n) {
  while (n != NULL && n->code == N_CAST) n = NL_EL (n->u.ops, 1);
  return n;
}

/* Transfer: an assignment `lhs = rhs`.
 *
 * Two distinct ownership effects to consider:
 *
 * 1. RHS-side escape.  The RHS escapes a candidate's POINTER only when the
 *    RHS expression *evaluates to* that pointer — i.e. it's a direct N_ID
 *    reference (possibly wrapped in casts).  A subscript `tf[i]` reads an
 *    int through `tf`; arithmetic `p + 1` reads a derived pointer; neither
 *    of those is an ownership transfer of the original pointer, so we must
 *    NOT trip the escape transition just because the candidate's name
 *    *appears* somewhere in the RHS.  The previous version of this check
 *    used `subtree_mentions_decl` and falsely flagged read-modify-write
 *    patterns like `tf[docId] = tf[docId] + 1` as escapes.
 *
 * 2. LHS-side acquisition.  If the LHS is a tracked binding and the RHS is
 *    a recognised acquire call (malloc/calloc/strdup/...), this is a
 *    re-acquisition: state becomes Owned.  Otherwise, if the binding was
 *    already Owned, it's been overwritten without an intervening release
 *    — widen to MaybeOwned so a later release in either direction is
 *    flagged. */
/* Use of C, released on this path. */
static int ow_n_holders; /* holders in the function being analysed */
/* Holders are the last candidates: where they start among N. */
static size_t holders_start (size_t n) {
  return ow_n_holders > 0 && (size_t) ow_n_holders <= n ? n - (size_t) ow_n_holders : 0;
}

/* The declaration a holder expression is based on: `c` in `c.Last`,
   `&c`, `(T *) cp`. */
static node_t holder_base_decl (node_t e) {
  while (e != NULL && (e->code == N_CAST || e->code == N_ADDR))
    e = e->code == N_CAST ? NL_EL (e->u.ops, 1) : NL_HEAD (e->u.ops);
  return e != NULL && e->code == N_ID ? id_resolves_to_decl (e) : NULL;
}

static const char *field_name_of (node_t f) {
  node_t id = (f->code == N_FIELD || f->code == N_DEREF_FIELD) ? NL_EL (f->u.ops, 1) : NULL;
  return id != NULL && id->code == N_ID ? id->u.s.s : NULL;
}

static int this_id_p (node_t e) {
  while (e != NULL && e->code == N_CAST) e = NL_EL (e->u.ops, 1);
  return e != NULL && e->code == N_ID && strcmp (e->u.s.s, "this") == 0;
}

/* What the body N of a callee does with `this.FIELD` (FIELD != NULL) or
   with the global GDECL: *W set if it may write it (or hands `this` on
   where it can't be followed), *R set if it reads it.  Calls to methods
   on `this` (or, for a global, to any defined function) are followed
   DEPTH levels deep. */
static void holder_callee_effect (node_t n, const char *field, node_t gdecl, int depth, int *w, int *r) {
  if (n == NULL) return;
  if (n->code == N_ASSIGN) {
    node_t lhs = NL_HEAD (n->u.ops);
    if (lhs != NULL
        && (field != NULL ? (lhs->code == N_FIELD || lhs->code == N_DEREF_FIELD)
                              && this_id_p (NL_HEAD (lhs->u.ops)) && field_name_of (lhs) != NULL
                              && strcmp (field_name_of (lhs), field) == 0
                          : lhs->code == N_ID && id_resolves_to_decl (lhs) == gdecl)) {
      *w = 1;
      holder_callee_effect (NL_EL (n->u.ops, 1), field, gdecl, depth, w, r);
      return;
    }
  } else if (field != NULL && (n->code == N_FIELD || n->code == N_DEREF_FIELD)) {
    if (this_id_p (NL_HEAD (n->u.ops)) && field_name_of (n) != NULL
        && strcmp (field_name_of (n), field) == 0)
      *r = 1;
  } else if (field == NULL && n->code == N_ID) {
    if (id_resolves_to_decl (n) == gdecl) *r = 1;
  } else if (n->code == N_CALL) {
    node_t callee = NL_HEAD (n->u.ops), args = NL_EL (n->u.ops, 1);
    int method_p = callee != NULL && (callee->code == N_FIELD || callee->code == N_DEREF_FIELD);
    node_t def = callee_def_of (callee);
    if (field != NULL) {
      /* `this` passed on as a plain argument: can't follow, assume written. */
      if (args != NULL && args->code == N_LIST)
        for (node_t a = NL_HEAD (args->u.ops); a != NULL; a = NL_NEXT (a))
          if ((!method_p || a != NL_HEAD (args->u.ops)) && this_id_p (a)) *w = 1;
      if (method_p && args != NULL && args->code == N_LIST && this_id_p (NL_HEAD (args->u.ops))) {
        if (def == NULL || def->code != N_FUNC_DEF) *w = 1;
        else if (depth > 0) holder_callee_effect (FUNC_DEF_BLOCK (def), field, gdecl, depth - 1, w, r);
      }
    } else if (def != NULL && def->code == N_FUNC_DEF && depth > 0) {
      holder_callee_effect (FUNC_DEF_BLOCK (def), field, gdecl, depth - 1, w, r);
    }
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    holder_callee_effect (c, field, gdecl, depth, w, r);
}

/* Report a use of holder H after its object was deleted: at POS, by a
   read inside the callee READER (NULL: a read right here). */
static void holder_warn (flowctx_t *ctx, candidate_t *h, pos_t pos, const char *reader) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx;
  candidate_t *src = &VARR_ADDR (candidate_t, ctx->cands)[h->holder_src];
  char what[256], how[256], fix[256], lead[256];
  if (h->holder_closure_p) {
    warning (c2m_ctx, pos,
             "use after free: the closure `%s` captured `%s` (line %d), whose object was "
             "deleted on %s\n  hint: don't use `%s` after deleting `%s`",
             h->name, src->name, h->acquire_pos.lno,
             h->state == OS_MAYBE_RELEASED ? "some paths reaching here" : "this path",
             h->name, src->name);
    return;
  }
  if (h->holder_field != NULL) snprintf (what, sizeof (what), "`%s.%s`", h->name, h->holder_field);
  else snprintf (what, sizeof (what), "the global `%s`", h->name);
  if (h->holder_fn != NULL) snprintf (how, sizeof (how), "`%s` stored it there", h->holder_fn);
  else snprintf (how, sizeof (how), "assigned at line %d", h->acquire_pos.lno);
  if (h->holder_fn != NULL)
    snprintf (fix, sizeof (fix), ", or make `%s` the owner (an `owned` parameter)", h->holder_fn);
  else fix[0] = 0;
  if (reader != NULL) snprintf (lead, sizeof (lead), "`%s` reads %s; it still points", reader, what);
  else snprintf (lead, sizeof (lead), "%s still points", what);
  warning (c2m_ctx, pos,
           "use after free: %s to `%s`'s object (%s), which was deleted on %s\n"
           "  hint: clear %s before deleting `%s`%s",
           lead, src->name, how, h->state == OS_MAYBE_RELEASED ? "some paths reaching here" : "this path",
           what, src->name, fix);
}

typedef void (*out_store_fn) (node_t xdecl, node_t src_arg, void *data);
static void for_out_stores (node_t call, out_store_fn fn, void *data);
/* `put (&x, a)` just stored a into x: an alias member takes a's state. */
static void out_store_transfer (node_t xdecl, node_t src_arg, void *data) {
  flowctx_t *ctx = data;
  int x = cand_lookup (ctx, xdecl);
  node_t r = peel_casts (src_arg);
  int s = r != NULL && r->code == N_ID ? cand_lookup (ctx, id_resolves_to_decl (r)) : -1;
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  if (x < 0 || s < 0 || (a[x].alias_root < 0 && a[x].cur_root < 0)) return;
  a[x].state = ow_alias_state_from_source (a[s].state);
  a[x].cur_root = a[s].cur_root >= 0 ? a[s].cur_root : s;
  a[x].da_state = DA_INIT;
}

/* The call CALL just ran: its holders now hold the source's object.
   Any other call that reaches a holder may have changed it: a method
   on the holding object, or the holding object passed as an argument,
   clears it unless the callee is seen to leave the field alone; a
   function that assigns a held global clears that holder.  A callee
   that reads a holder whose object is gone is a use after free. */
static void holder_on_call (flowctx_t *ctx, node_t call) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  node_t callee = NL_HEAD (call->u.ops), args = NL_EL (call->u.ops, 1);
  int method_p = callee != NULL && (callee->code == N_FIELD || callee->code == N_DEREF_FIELD);
  node_t def = callee_def_of (callee);
  const char *fn = callee_name_of (callee) != NULL ? callee_name_of (callee) : "the call";
  const char *memo_field = NULL; /* last (holding variable, field) scanned for this call */
  node_t memo_decl = NULL;
  int memo_w = 0, memo_r = 0;
  for (size_t i = holders_start (n); i < n; i++) {
    if (!a[i].holder_p) continue;
    if (a[i].holder_call == call) {
      a[i].state = ow_alias_state_from_source (a[a[i].holder_src].state);
      continue;
    }
    if (a[i].state == OS_UNOWNED) continue;
    int w = 0, r = 0;
    if (a[i].holder_field != NULL && memo_field != NULL && strcmp (memo_field, a[i].holder_field) == 0
        && memo_decl == a[i].decl) {
      w = memo_w; r = memo_r;
    } else if (a[i].holder_field != NULL) {
      int recv_p = 0, passed_p = 0;
      if (args != NULL && args->code == N_LIST)
        for (node_t arg = NL_HEAD (args->u.ops); arg != NULL; arg = NL_NEXT (arg))
          if (holder_base_decl (arg) == a[i].decl) {
            if (method_p && arg == NL_HEAD (args->u.ops)) recv_p = 1;
            else passed_p = 1;
          }
      if (!recv_p && !passed_p) continue;
      if (passed_p || def == NULL || def->code != N_FUNC_DEF) w = 1;
      else holder_callee_effect (FUNC_DEF_BLOCK (def), a[i].holder_field, NULL, 3, &w, &r);
      memo_field = a[i].holder_field; memo_decl = a[i].decl; memo_w = w; memo_r = r;
    } else {
      if (def == NULL || def->code != N_FUNC_DEF) continue;
      holder_callee_effect (FUNC_DEF_BLOCK (def), NULL, a[i].decl, 3, &w, &r);
    }
    if (r && (a[i].state == OS_RELEASED || a[i].state == OS_MAYBE_RELEASED) && !a[i].warned_p
        && diag_active_p (ctx)) {
      holder_warn (ctx, &a[i], POS (call), fn);
      diag_mark_warned (ctx, &a[i]);
    }
    if (w) a[i].state = OS_UNOWNED;
  }
}

static int ow_null_const_p (node_t n);
/* The candidate a `c ? x : null` (or `c ? x : x`) right-hand side copies,
   or -1. */
static node_t ow_identity_call_arg (node_t call);
static int alias_cond_src (flowctx_t *ctx, node_t r) {
  int j = -1;
  r = peel_casts (r);
  if (r != NULL && ow_identity_call_arg (r) != NULL) {
    node_t arg = peel_casts (ow_identity_call_arg (r));
    if (arg != NULL && arg->code == N_ID) return cand_lookup (ctx, id_resolves_to_decl (arg));
    return alias_cond_src (ctx, arg);
  }
  if (r == NULL || r->code != N_COND) return -1;
  for (int k = 1; k <= 2; k++) {
    node_t arm = NL_EL (r->u.ops, k);
    if (ow_null_const_p (arm)) continue;
    arm = peel_casts (arm);
    int s = arm != NULL && arm->code == N_ID ? cand_lookup (ctx, id_resolves_to_decl (arm)) : -1;
    if (s < 0 || (j >= 0 && s != j)) return -1;
    j = s;
  }
  return j;
}

/* The assignment ASSIGN just ran: holders it creates hold the source's
   object (same rule as holder_on_call). */
static void holder_on_store (flowctx_t *ctx, node_t assign) {
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  for (size_t i = holders_start (n); i < n; i++) {
    if (!a[i].holder_p) continue;
    if (a[i].holder_call != assign) {
      /* the holding variable declared afresh (a loop's next iteration) */
      if (assign->code == N_SPEC_DECL && a[i].decl == assign) a[i].state = OS_UNOWNED;
      continue;
    }
    a[i].state = ow_alias_state_from_source (a[a[i].holder_src].state);
  }
}

/* LHS is assigned: a holder it names no longer holds the object. */
static void holder_overwrite (flowctx_t *ctx, node_t lhs) {
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  if (lhs == NULL) return;
  for (size_t i = holders_start (n); i < n; i++) {
    if (!a[i].holder_p) continue;
    if (lhs->code == N_ID && id_resolves_to_decl (lhs) == a[i].decl) {
      /* the global itself, or the whole holding variable (a struct
         assigned, a pointer pointed elsewhere) */
      a[i].state = OS_UNOWNED;
    } else if (a[i].holder_field != NULL
               && (lhs->code == N_FIELD || lhs->code == N_DEREF_FIELD)
               && holder_base_decl (NL_HEAD (lhs->u.ops)) == a[i].decl
               && field_name_of (lhs) != NULL
               && strcmp (field_name_of (lhs), a[i].holder_field) == 0) {
      a[i].state = OS_UNOWNED;
    }
  }
}

/* N reads a holder whose object was released on this path. */
static void holder_read (flowctx_t *ctx, node_t n) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t cn = VARR_LENGTH (candidate_t, ctx->cands);
  node_t decl = n->code == N_ID ? id_resolves_to_decl (n) : holder_base_decl (NL_HEAD (n->u.ops));
  const char *field = n->code == N_ID ? NULL : field_name_of (n);
  if (decl == NULL) return;
  for (size_t i = holders_start (cn); i < cn; i++) {
    candidate_t *h = &a[i];
    if (!h->holder_p || h->decl != decl || h->warned_p
        || (h->state != OS_RELEASED && h->state != OS_MAYBE_RELEASED))
      continue;
    if ((h->holder_field == NULL) != (field == NULL)) continue;
    if (field != NULL && strcmp (field, h->holder_field) != 0) continue;
    holder_warn (ctx, h, POS (n), NULL);
    diag_mark_warned (ctx, h);
  }
}

static int ow_null_const_p (node_t n);
static void ow_release_aliases (flowctx_t *ctx, int idx, pos_t pos);

static void ow_report_uaf (flowctx_t *ctx, pos_t pos, candidate_t *c) {
  if (c->fb_decl != NULL && c->alias_root < 0) {
    error (ctx->c2m_ctx, pos,
           "use-after-free: `%s` is a copy of `%s.%s`, whose object was deleted on this path\n"
           "  hint: read `%s.%s` again after the call that replaces it",
           c->name, ownership_spec_decl_name (c->fb_decl), c->fb_field,
           ownership_spec_decl_name (c->fb_decl), c->fb_field);
    return;
  }
  error (ctx->c2m_ctx, pos, "use-after-free: `%s` was released earlier on this path", c->name);
}


/* C names an object that was deleted on some paths reaching POS. */
static void ow_report_maybe_uaf (flowctx_t *ctx, pos_t pos, candidate_t *c) {
  int ri = c->cur_root >= 0 ? c->cur_root : c->alias_root;
  candidate_t *root = ri >= 0 ? &VARR_ADDR (candidate_t, ctx->cands)[ri] : NULL;
  if (c->fb_decl != NULL && root == NULL)
    warning (ctx->c2m_ctx, pos,
             "use after free: `%s` is a copy of `%s.%s`, whose object may have been deleted "
             "on some paths reaching here\n  hint: read `%s.%s` again after the call that may "
             "replace it", c->name, ownership_spec_decl_name (c->fb_decl), c->fb_field,
             ownership_spec_decl_name (c->fb_decl), c->fb_field);
  else if (root != NULL && root != c)
    warning (ctx->c2m_ctx, pos,
             "use after free: `%s` names `%s`'s object, which is deleted on some paths "
             "reaching here\n  hint: don't use `%s` after a conditional delete, or set it "
             "to null on that path", c->name, root->name, c->name);
  else if (c->release_fn != NULL && strcmp (c->release_fn, "delete") != 0)
    warning (ctx->c2m_ctx, pos,
             "use after free: `%s` is `%s()`d on some paths reaching here", c->name, c->release_fn);
  else
    warning (ctx->c2m_ctx, pos,
             "use after free: `%s`'s object is deleted on some paths reaching here",
             c->name);
}

static void transfer_assign (flowctx_t *ctx, node_t assign) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  (void) c2m_ctx;
  node_t lhs = NL_HEAD (assign->u.ops);
  node_t rhs = lhs != NULL ? NL_NEXT (lhs) : NULL;
  int lhs_idx = cand_lookup (ctx, id_resolves_to_decl (lhs));
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);

  /* Compute the RHS's direct candidate (if any) once for use below.  We
     peel leading C casts so `(char *) tmp` and `tmp` are treated alike. */
  node_t rhs_peeled = (rhs != NULL) ? peel_casts (rhs) : NULL;
  int rhs_idx = -1;
  if (rhs_peeled != NULL && rhs_peeled->code == N_ID)
    rhs_idx = cand_lookup (ctx, id_resolves_to_decl (rhs_peeled));

  /* `p = p;` changes neither ownership nor aliasing (§2.2). */
  if (lhs_idx >= 0 && lhs_idx == rhs_idx) {
    a[lhs_idx].da_state = DA_INIT;
    return;
  }
  int rhs_is_move_p = rhs_peeled != NULL && rhs_peeled->code == N_MOVE;

  /* An alias-group member set to null no longer names the object. */
  if (lhs_idx >= 0 && (a[lhs_idx].alias_root >= 0 || a[lhs_idx].cur_root >= 0)
      && !a[lhs_idx].managed_p && rhs != NULL && ow_null_const_p (rhs)) {
    a[lhs_idx].state = OS_UNOWNED;
    a[lhs_idx].cur_root = -1;
    a[lhs_idx].handed_p = 0;
    a[lhs_idx].da_state = DA_INIT;
    return;
  }

  /* An alias-group member assigned `c ? x : null`: it may name x's object. */
  if (lhs_idx >= 0 && (a[lhs_idx].alias_root >= 0 || a[lhs_idx].cur_root >= 0)
      && !a[lhs_idx].managed_p && rhs != NULL) {
    int s = alias_cond_src (ctx, rhs);
    if (s >= 0) {
      a[lhs_idx].state = ow_alias_state_from_source (a[s].state);
      a[lhs_idx].cur_root = a[s].cur_root >= 0 ? a[s].cur_root : s;
      a[lhs_idx].da_state = DA_INIT;
      return;
    }
  }

  /* --- Case A: LHS is tracked, RHS is a recognised acquire call ---
     Re-acquisition: lhs becomes Owned.  Whatever it was before is
     overwritten; if it was still Owned that's a real leak the user
     should see at scope-end (but we don't double-warn here). */
  if (lhs_idx >= 0) {
    const char *acq = acquire_fn_name_of_init (rhs);
    if (acq != NULL && release_fn_for_acquire (acq) != NULL) {
      /* `defer delete x;` in x's own block will release this value at the
         end of x's life; when the old value was already released, nothing
         is lost.  (Overwriting a value still held is a leak: fall through
         to OWNED so the exit check reports it.) */
      if (a[lhs_idx].deferred_release_p
          && (a[lhs_idx].state == OS_RELEASED || a[lhs_idx].state == OS_UNOWNED)) {
        a[lhs_idx].state = OS_DETACHED;
        a[lhs_idx].da_state = DA_INIT;
        return;
      }
      if (a[lhs_idx].deferred_release_p && !a[lhs_idx].overwrite_p) {
        a[lhs_idx].overwrite_p = 1;
        a[lhs_idx].overwrite_pos = POS (assign);
      }
      a[lhs_idx].state = OS_OWNED;
      a[lhs_idx].cur_root = -1;
      a[lhs_idx].da_state = DA_INIT; /* writing a freshly acquired value */
      return;
    }
    /* IP path: x = make_buf(...) where make_buf has summary.returns_owned_p. */
    if (summary_release_for_init (rhs) != NULL) {
      a[lhs_idx].state = OS_OWNED;
      a[lhs_idx].cur_root = -1;
      a[lhs_idx].da_state = DA_INIT;
      return;
    }
    /* Any other write to a tracked binding establishes definite assignment. */
    a[lhs_idx].da_state = DA_INIT;
  }

  /* --- Case B: Both sides are tracked candidates and RHS is a direct
     N_ID copy (`lhs = rhs;` with rhs another tracked binding) ---
     This is the canonical ownership-transfer pattern — e.g.
         char *tmp = realloc(buf, cap);
         if (tmp) buf = tmp;
     The `buf = tmp` assignment moves Owned from tmp to buf so we know
     the new buffer is the live one and the old name (tmp) is gone. */
  if (lhs_idx >= 0 && rhs_idx >= 0 && !rhs_is_move_p) {
    owstate_t rs = a[rhs_idx].state;
    if (a[lhs_idx].da_only_p || (a[lhs_idx].alias_root >= 0 && !a[lhs_idx].managed_p)) {
      /* A non-owning local (`Box *b = 0; ... b = a;`) borrows rhs's object:
         rhs keeps ownership (and its scope-exit release if `owned`), while
         lhs becomes another name for the same root (§2.2). */
      a[lhs_idx].state = ow_alias_state_from_source (rs);
      a[lhs_idx].cur_root = a[rhs_idx].cur_root >= 0 ? a[rhs_idx].cur_root : rhs_idx;
      a[lhs_idx].da_state = DA_INIT;
      return;
    }
    if (rs == OS_OWNED || rs == OS_LENT || ow_maybe_owned_p (rs)) {
      a[lhs_idx].state = rs;
      a[lhs_idx].cur_root = -1;
      a[rhs_idx].state = OS_DETACHED;
      a[rhs_idx].cur_root = lhs_idx; /* rhs is now a view of lhs's object */
      a[rhs_idx].escapes_p = 1;
      a[rhs_idx].unsafe_escape_p = 1;
      record_disposition (ctx, &a[rhs_idx], POS (assign), "moved to another binding");
    } else if (rs == OS_DETACHED) {
      a[lhs_idx].state = OS_DETACHED;
      a[lhs_idx].cur_root = a[rhs_idx].cur_root;
    } else if (rs == OS_RELEASED) {
      a[lhs_idx].state = OS_RELEASED;
      a[lhs_idx].cur_root = -1;
      a[lhs_idx].keeps_ptr_release_p = 1;
    } else if (rs == OS_MAYBE_RELEASED) {
      a[lhs_idx].state = OS_MAYBE_RELEASED;
      a[lhs_idx].cur_root = a[rhs_idx].cur_root;
    } else {
      if (a[lhs_idx].state == OS_OWNED) a[lhs_idx].state = OS_MAYBE_OWNED;
      a[lhs_idx].cur_root = -1;
    }
    return;
  }

  /* --- Case C: RHS is a direct tracked N_ID being stored into something
     non-tracked (e.g. a global, a struct field, a non-candidate local) ---
     The pointer's escaped into a wider scope; treat as Detached. */
  if (rhs_idx >= 0 && !rhs_is_move_p) {
    int src = a[rhs_idx].cur_root >= 0 ? a[rhs_idx].cur_root : rhs_idx;
    if (a[rhs_idx].state != OS_UNOWNED
        && (a[src].state == OS_OWNED || a[src].state == OS_LENT || ow_maybe_owned_p (a[src].state))) {
      a[src].state = OS_DETACHED;
      a[src].cur_root = -1;
      a[src].escapes_p = 1;
      a[src].unsafe_escape_p = 1;
      if (src != rhs_idx) {
        a[rhs_idx].state = OS_DETACHED;
        a[rhs_idx].cur_root = src;
      }
      record_disposition (ctx, &a[src], POS (assign), "stored into non-tracked location");
      return;
    }
  }

  /* `free (p); p = NULL;` (or `take (move p); p = NULL;`): p holds nothing
     now (a later `if (p)`, `free (p)`, `delete p` is fine).  Freed on some
     paths only: the others leak or stay escaped (§2.2). */
  if (lhs_idx >= 0 && rhs != NULL && ow_null_const_p (rhs)) {
    if (a[lhs_idx].state == OS_RELEASED
        || (a[lhs_idx].state == OS_DETACHED && a[lhs_idx].handed_p)) {
      a[lhs_idx].state = OS_UNOWNED;
      a[lhs_idx].handed_p = 0;
      a[lhs_idx].cur_root = -1;
      a[lhs_idx].da_state = DA_INIT;
      return;
    }
    if (os_may_dangle_p (a[lhs_idx].state) || ow_maybe_owned_p (a[lhs_idx].state)) {
      a[lhs_idx].state = a[lhs_idx].state == OS_MAYBE_RELEASED ? OS_DETACHED : OS_MAYBE_OWNED;
      a[lhs_idx].handed_p = 0;
      a[lhs_idx].cur_root = -1;
      a[lhs_idx].da_state = DA_INIT;
      return;
    }
    if (a[lhs_idx].state == OS_OWNED) a[lhs_idx].handed_p = 0;
  }

  /* --- Case D: LHS is tracked, RHS is some other expression
     (function call we don't recognise, arithmetic, etc.) ---
     The previous Owned value is overwritten by an unknown one.  Widen to
     MaybeOwned so a subsequent release picks it up either way. */
  if (lhs_idx >= 0 && !rhs_is_move_p) {
    if (a[lhs_idx].state == OS_OWNED) a[lhs_idx].state = OS_MAYBE_OWNED;
    a[lhs_idx].cur_root = -1;
  }
}

/* Transfer: a function call.
 *
 * Applies the call's *direct-arg* effects on each tracked candidate:
 *   - direct N_ID arg == candidate, callee == candidate's release_fn
 *       -> Released  (double-free / double-free-risk diagnostic if state was
 *                     already Released or Detached)
 *   - direct N_ID arg == candidate, callee is non-retaining
 *       -> state unchanged (just a use)  (UAF if state was Released)
 *   - direct N_ID arg == candidate, any other callee
 *       -> Owned becomes Detached        (UAF if state was Released)
 *   - candidate appears DEEP in a complex arg (cast, subscript, nested call)
 *       -> conservative escape: Owned becomes Detached.
 *          UAF and other diagnostics for the deep N_ID are emitted by the
 *          general N_ID transfer once `analyze` recurses into the arg.
 *
 * The N_CALL case in `analyze` invokes this BEFORE recursing into operands,
 * so the call's release / double-free diagnostic always fires before any
 * generic N_ID UAF emission for the same identifier. */
/* TRUE the first time it is asked about node N in this function: a
   diagnostic tied to an expression is reported once during the replay.
   Per-function storage avoids stale node pointers across TUs / LSP runs. */
static int ow_warn_once_p (flowctx_t *ctx, node_t n) {
  size_t i, len = VARR_LENGTH (node_t, ctx->warn_once);
  for (i = 0; i < len; i++)
    if (VARR_GET (node_t, ctx->warn_once, i) == n) return FALSE;
  VARR_PUSH (node_t, ctx->warn_once, n);
  return TRUE;
}

/* `move x` arguments to an `owned` parameter where `x` is a plain pointer
   local: ownership leaves, but `x` stays a readable borrowed alias (the new
   owner keeps the object alive), so gen doesn't null it.  An `owned` local
   (deleted at scope exit) is still nulled and dead after the move.
   Reset per translation unit by ownership_run / ownership_run_lite. */
static VARR (node_t) *ow_alias_moves = NULL;

int ow_move_keeps_alias_p (node_t mov) {
  if (ow_alias_moves == NULL) return FALSE;
  for (size_t i = 0; i < VARR_LENGTH (node_t, ow_alias_moves); i++)
    if (VARR_GET (node_t, ow_alias_moves, i) == mov) return TRUE;
  return FALSE;
}

/* `move p` into an `owned` parameter, where P is a plain parameter of the
   function being analysed: it gives away an object the function only
   borrowed, so the caller and the new owner would both release it. */
static void check_borrowed_param_given (flowctx_t *ctx, node_t arg) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  node_t m = arg, e, d;
  struct expr *pe;
  while (m != NULL && m->code == N_CAST) m = NL_EL (m->u.ops, 1);
  if (m == NULL || m->code != N_MOVE) return;
  e = NL_HEAD (m->u.ops);
  while (e != NULL && e->code == N_CAST) e = NL_EL (e->u.ops, 1);
  if (e == NULL || e->code != N_ID || strcmp (e->u.s.s, "this") == 0
      || strncmp (e->u.s.s, "__", 2) == 0)
    return;
  d = id_resolves_to_decl (e);
  pe = e->attr;
  if (d == NULL || pe == NULL || pe->type == NULL || pe->type->mode != TM_PTR) return;
  for (size_t i = 0; ; i++) {
    node_t p = param_at_pos (ctx->func_def, i);
    if (p == NULL) return;
    if (p != d) continue;
    param_attr_t pa = classify_param_attr (p);
    if (pa == PA_TAKES || pa == PA_RELEASES) return;
    error (c2m_ctx, POS (m),
           "`move %s`: the parameter `%s` is borrowed, so this function can't give it "
           "away: its caller still owns the object\n"
           "  hint: declare it `owned` (`owned T *%s`) to take ownership; callers then "
           "write `move x`",
           e->u.s.s, e->u.s.s, e->u.s.s);
    return;
  }
}

/* `throw p;` / `throw move p;` / `detach p;` where P is a plain (borrowed)
   parameter of the enclosing function: the handler (or C code) takes
   ownership of an object the caller still owns (§2.3). */
static void check_borrowed_param_handoff (flowctx_t *ctx, node_t expr, const char *what) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx;
  node_t e = peel_casts (expr);
  if (e != NULL && e->code == N_MOVE) {
    check_borrowed_param_given (ctx, e);
    return;
  }
  if (e == NULL || e->code != N_ID || strcmp (e->u.s.s, "this") == 0
      || strncmp (e->u.s.s, "__", 2) == 0)
    return;
  node_t d = id_resolves_to_decl (e);
  struct expr *pe = e->attr;
  if (d == NULL || pe == NULL || pe->type == NULL || pe->type->mode != TM_PTR) return;
  for (size_t i = 0; ; i++) {
    node_t p = param_at_pos (ctx->func_def, i);
    if (p == NULL) return;
    if (p != d) continue;
    param_attr_t pa = classify_param_attr (p);
    if (pa == PA_TAKES || pa == PA_RELEASES) return;
    error (c2m_ctx, POS (expr),
           "`%s %s`: the parameter `%s` is borrowed, so this function can't give it "
           "away: its caller still owns the object\n"
           "  hint: declare it `owned` (`owned T *%s`) to take ownership",
           what, e->u.s.s, e->u.s.s, e->u.s.s);
    return;
  }
}

static void ow_note_alias_move (node_t arg) {
  node_t m = arg, inner, d;
  decl_t dd;
  while (m != NULL && m->code == N_CAST) m = NL_EL (m->u.ops, 1);
  if (m == NULL || m->code != N_MOVE || ow_move_keeps_alias_p (m)) return;
  inner = NL_HEAD (m->u.ops);
  while (inner != NULL && inner->code == N_CAST) inner = NL_EL (inner->u.ops, 1);
  if (inner == NULL || inner->code != N_ID || (d = id_resolves_to_decl (inner)) == NULL
      || d->code != N_SPEC_DECL || (dd = (decl_t) d->attr) == NULL || dd->owned_p
      || dd->decl_spec.type == NULL || dd->decl_spec.type->mode != TM_PTR)
    return;
  VARR_PUSH (node_t, ow_alias_moves, m);
}

/* A method call whose result is a pointer to its receiver's class: a
   fluent setter returning `this` (`q.Where (..)`). */
static int fluent_call_p (node_t call, node_t recv) {
  struct expr *re = recv != NULL ? recv->attr : NULL, *ce = call->attr;
  struct type *rt = re != NULL && re->type != NULL && re->type->mode == TM_PTR
                      ? re->type->u.ptr_type : NULL;
  struct type *ct = ce != NULL && ce->type != NULL && ce->type->mode == TM_PTR
                      ? ce->type->u.ptr_type : NULL;
  return rt != NULL && ct != NULL
         && (rt == ct || (rt->mode == ct->mode && rt->mode == TM_CLASS
                          && rt->u.tag_type == ct->u.tag_type));
}

/* The receiver of a method call, casts peeled. */
static node_t method_recv (node_t call) {
  node_t callee = call != NULL && call->code == N_CALL ? NL_HEAD (call->u.ops) : NULL, r;
  if (callee == NULL || (callee->code != N_DEREF_FIELD && callee->code != N_FIELD)) return NULL;
  r = NL_HEAD (callee->u.ops);
  while (r != NULL && r->code == N_CAST) r = NL_EL (r->u.ops, 1);
  return r;
}

static node_t local_copy_of_param (node_t func_def, node_t decl, int depth);
static void transfer_call (flowctx_t *ctx, node_t call) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() macro hygiene */
  (void) c2m_ctx;
  node_t callee = NL_HEAD (call->u.ops);
  node_t arg_list = callee != NULL ? NL_NEXT (callee) : NULL;
  const char *callee_name = NULL;

  if (callee != NULL && callee->code == N_ID) callee_name = callee->u.s.s;

  /* Compiler ownership/channel intrinsics don't escape managed pointer bindings. */
  if (callee_name != NULL
      && (strcmp (callee_name, "__take") == 0 || strcmp (callee_name, "__share") == 0
          || strcmp (callee_name, "__adopt") == 0 || strcmp (callee_name, "__destroy") == 0
          || strcmp (callee_name, "__copy") == 0 || strcmp (callee_name, "__chan_hold") == 0
          || strcmp (callee_name, "__chan_take") == 0))
    return;

  if (arg_list == NULL || arg_list->code != N_LIST) return;

  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  int non_retaining = is_non_retaining_consumer (callee_name);
  /* Resolve the callee's declaration (if any) so we can look up per-arg
     attribute annotations.  Indirect calls and unresolved identifiers
     return NULL and fall back to the default conservative behaviour. */
  node_t callee_def = callee_def_of (callee);
  size_t arg_pos = 0;
  int method_call_p = callee != NULL && (callee->code == N_DEREF_FIELD || callee->code == N_FIELD);

  /* `new T(...).M()`: nothing holds the object, so nothing deletes it --
     unless M returns T* (a fluent setter returning `this`), whose result
     may be the same object and is someone else's to delete. */
  if (method_call_p && diag_active_p (ctx)) {
    node_t recv = method_recv (call);
    /* Follow a fluent chain back to its root: `new Q().Where(..).ToList()`
       loses the Q when the chain ends in a non-fluent call. */
    while (recv != NULL && recv->code == N_CALL && method_recv (recv) != NULL
           && fluent_call_p (recv, method_recv (recv)))
      recv = method_recv (recv);
    if (recv != NULL && recv->code == N_NEW) {
      int fluent_p = fluent_call_p (call, method_recv (call));
      if (!fluent_p && ow_warn_once_p (ctx, recv))
        warning (ctx->c2m_ctx, POS (recv),
                 "leak: this `new` object is only used for one call and never deleted\n"
                 "  hint: bind it (`owned auto x = new T(...);`) or use a value (`T(...)`)");
    }
  }

  for (node_t arg = NL_HEAD (arg_list->u.ops); arg != NULL; arg = NL_NEXT (arg), arg_pos++) {
    node_t direct_decl = id_resolves_to_decl (arg);
    int direct_idx = cand_lookup (ctx, direct_decl);
    /* `T *p = (T *) param; ... free (p);` (libvorbis's *_free_info): freeing
       a local that only ever holds a copy of a parameter frees the parameter.
       (Such a local is tracked for definite assignment only, if at all.) */
    if ((direct_idx < 0 || a[direct_idx].da_only_p) && direct_decl != NULL && callee_name != NULL
        && strcmp (callee_name, "free") == 0 && ctx->func_def != NULL) {
      node_t prm = local_copy_of_param (ctx->func_def, direct_decl, 4);
      int pi = prm != NULL ? cand_lookup (ctx, prm) : -1;
      if (pi >= 0 && a[pi].param_p) direct_idx = pi;
    }
    /* Look up the matching parameter's attribute (PA_BORROWS / PA_RELEASES
       / PA_DEFAULT) so direct-arg transitions can be refined per position.
       Explicit user attribute wins; otherwise fall back to the inferred
       summary from the interprocedural pass (PA_DEFAULT if neither). */
    /* What the callee does with the argument is what its signature says:
       `owned T *p` takes it, ((releases)) frees it, anything else borrows.
       Nothing is inferred from the callee's body. */
    param_attr_t pa = PA_DEFAULT, pa_inferred = PA_DEFAULT;
    if (callee_def != NULL) {
      pa = classify_param_attr (param_at_pos (callee_def, arg_pos));
      if (pa == PA_TAKES) {
        ow_note_alias_move (arg);
        if (diag_active_p (ctx)) check_borrowed_param_given (ctx, arg);
      }
      else if (pa != PA_RELEASES && diag_active_p (ctx)) {
        /* `move x` to a parameter that borrows: the callee never takes the
           object, and the move nulled `x`, so nothing can delete it. */
        node_t m = arg, mi, md;
        int mci;
        while (m != NULL && m->code == N_CAST) m = NL_EL (m->u.ops, 1);
        if (m != NULL && m->code == N_MOVE && (mi = NL_HEAD (m->u.ops)) != NULL) {
          while (mi != NULL && mi->code == N_CAST) mi = NL_EL (mi->u.ops, 1);
          if (mi != NULL && mi->code == N_ID && (md = id_resolves_to_decl (mi)) != NULL
              && (mci = cand_lookup (ctx, md)) >= 0
              && pa_inferred != PA_RELEASES && ow_warn_once_p (ctx, m)) {
            candidate_t *mc = &VARR_ADDR (candidate_t, ctx->cands)[mci];
            if (mc->release_fn != NULL && strcmp (mc->release_fn, "delete") == 0)
              warning (ctx->c2m_ctx, POS (m),
                       "leak: `move %s` to a parameter that borrows: nothing takes the object "
                       "and `%s` is nulled\n  hint: declare the parameter `owned` (a List: "
                       "`List<owned T*>`), or pass `%s` without `move` and delete it",
                       mc->name, mc->name, mc->name);
          }
        }
      }
      /* Plain C can't annotate, so for C memory (malloc / strdup ...) the
         callee's body still decides (libogg's `stream_destroy (os)` frees
         `os`; `stream_clear (os)` borrows it).  A `new` object goes by the
         signature alone (below). */
      pa_inferred = summary_param_attr (callee_def, arg_pos);
    }
    /* Runtime functions documented to consume their argument. */
    if (pa == PA_DEFAULT && arg_pos == 0 && callee_name != NULL
        && strcmp (callee_name, "c2m_str_attach") == 0)
      pa = PA_RELEASES;
    /* Method-call special case: the implicit `this` receiver of a class
       method is borrowed by default — methods don't free their receiver
       (Foo::bar(this, ...) is a use, not a transfer).  Detect by looking
       at the callee shape: an N_DEREF_FIELD callee with `this` as the
       first arg is the method-call form.  Without this carve-out every
       `obj->method()` would mark `obj` as escaped, giving false-positive
       leaks and double-free errors at the eventual `delete obj`. */
    if (arg_pos == 0 && pa == PA_DEFAULT && callee != NULL
        && (callee->code == N_DEREF_FIELD || callee->code == N_FIELD)) {
      node_t recv_id = NL_HEAD (callee->u.ops);
      /* The check pass generates two distinct N_ID nodes for the receiver
         and the implicit-this arg, so direct node identity won't match.
         Compare via id_resolves_to_decl, which looks up each id's symbol
         and returns the SPEC_DECL it references. */
      node_t recv_decl = id_resolves_to_decl (recv_id);
      node_t arg_decl  = id_resolves_to_decl (arg);
      if (recv_decl != NULL && recv_decl == arg_decl)
        pa = PA_BORROWS;
    }

    if (direct_idx >= 0) {
      /* Direct N_ID argument referring to a tracked candidate.
         Authoritative path for release / double-free / direct UAF.
         An alias member (`Box *b = a;`) acts on the root that owns the
         object, unless the alias itself was nulled or already released. */
      candidate_t *c = &a[direct_idx];
      if (c->cur_root >= 0 && c->state != OS_UNOWNED) {
        if (a[c->cur_root].state == OS_RELEASED) c->state = OS_RELEASED;
        else direct_idx = c->cur_root, c = &a[direct_idx];
      }
      if (pa == PA_DEFAULT && !(c->release_fn != NULL && strcmp (c->release_fn, "delete") == 0))
        pa = pa_inferred;
      int is_release_call = (callee_name != NULL
                             && c->release_fn != NULL
                             && strcmp (callee_name, c->release_fn) == 0)
                            || pa == PA_RELEASES;

      /* realloc(p, n) is the universal "ambiguous" call: it either frees
         p and returns a new pointer, or leaves p valid and returns NULL.
         Without per-branch flow refinement the safest behaviour is to
         leave p's state alone here — the user's null-check on the return
         value drives correctness, and our Case B in transfer_assign moves
         ownership when they do `buf = tmp;` after realloc.
         This special case has to come *before* the `is_release_call`
         branch (release_fn for `buf` is `free`, and we don't want to
         mistakenly transition Owned -> Detached on the realloc call). */
      if (callee_name != NULL && strcmp (callee_name, "realloc") == 0
          && (c->state == OS_OWNED || c->state == OS_LENT)) {
        continue;
      }
      if (pa == PA_TAKES) {
        /* `take (x)` to an `owned` parameter: ownership moves only when the
           call says so.  Already-released / moved / handed-over pointers
           can't be handed to an `owned` parameter (§2.3). */
        if (c->state == OS_OWNED && !c->warned_p && diag_active_p (ctx)) {
          error (ctx->c2m_ctx, POS (arg),
                 "`%s` is lent to this call, but the parameter is `owned`: it takes "
                 "ownership\n  hint: write `move %s` to hand it over",
                 c->name, c->name);
          diag_mark_warned (ctx, c);
        } else if (c->state == OS_RELEASED && !c->warned_p && diag_active_p (ctx)) {
          ow_report_uaf (ctx, POS (arg), c);
          diag_mark_warned (ctx, c);
        } else if (os_may_dangle_p (c->state) && !c->warned_p && diag_active_p (ctx)) {
          ow_report_maybe_uaf (ctx, POS (arg), c);
          diag_mark_warned (ctx, c);
        } else if (c->state == OS_MOVED && !c->warned_p && diag_active_p (ctx)) {
          error (ctx->c2m_ctx, POS (arg),
                 "use of moved value: `%s` was consumed by `move` on this path "
                 "and is dead; use the new owner instead", c->name);
          diag_mark_warned (ctx, c);
        } else if (c->state == OS_DETACHED && !c->warned_p && diag_active_p (ctx)) {
          if (c->escaped_away_p)
            error (ctx->c2m_ctx, POS (arg),
                   "double-free risk: `%s` already had its ownership transferred out "
                   "on this path; handing it to an `owned` parameter releases it twice",
                   c->name);
          else
            error (ctx->c2m_ctx, POS (arg),
                   "`%s` is lent to this call, but the parameter is `owned`: it takes "
                   "ownership\n  hint: write `move %s` to hand it over",
                   c->name, c->name);
          diag_mark_warned (ctx, c);
        }
        if (c->state == OS_OWNED || c->state == OS_LENT || ow_maybe_owned_p (c->state)) {
          c->state = OS_MOVED;
          c->cur_root = -1;
          record_disposition (ctx, c, POS (call), "handed to an owned parameter");
        }
        continue;
      }
      if (is_release_call) {
        if (c->state == OS_RELEASED && !c->warned_p && diag_active_p (ctx)) {
          error (ctx->c2m_ctx, POS (call),
                 "double-free: `%s` was already `%s()`d on this path",
                 c->name, c->release_fn);
          diag_mark_warned (ctx, c);
        } else if (c->state == OS_DETACHED && c->escaped_away_p
                   && !c->warned_p && diag_active_p (ctx)) {
          error (ctx->c2m_ctx, POS (call),
                 "double-free risk: `%s` was already escaped (detach/return/"
                 "throw) on this path; freeing it again is undefined",
                 c->name);
          diag_mark_warned (ctx, c);
        } else if (ow_maybe_owned_p (c->state) && !c->warned_p && diag_active_p (ctx)) {
          /* Path-sensitive double-free: some incoming control-flow path
             already released this binding (loop second iteration, an
             earlier `if (cond) free(p);` etc.).  Releasing here may
             double-free.  Warning rather than error since the user might
             know the paths are mutually exclusive in a way the analyser
             can't model yet (Step G: path-condition narrowing). */
          warning (ctx->c2m_ctx, POS (call),
                   "double-free risk: `%s` may already be `%s()`d on some "
                   "path reaching this call (loop back-edge or earlier "
                   "branch); mark `unowned` if the paths are mutually exclusive",
                   c->name, c->release_fn);
          diag_mark_warned (ctx, c);
        }
        c->state = OS_RELEASED;
        c->keeps_ptr_release_p = 1;
        c->released_p = 1; /* user released it here (sticky) */
        record_disposition (ctx, c, POS (call), "freed by release fn");
        ow_release_aliases (ctx, (int) (c - VARR_ADDR (candidate_t, ctx->cands)), POS (call));
        c->cur_root = -1;
      } else {
        /* Non-release call carrying the candidate by N_ID. */
        if (c->state == OS_RELEASED && !c->warned_p && diag_active_p (ctx)) {
          ow_report_uaf (ctx, POS (arg), c);
          diag_mark_warned (ctx, c);
        } else if (os_may_dangle_p (c->state) && !c->warned_p && diag_active_p (ctx)) {
          ow_report_maybe_uaf (ctx, POS (arg), c);
          diag_mark_warned (ctx, c);
        } else if (c->state == OS_MOVED && !c->warned_p && diag_active_p (ctx)) {
          error (ctx->c2m_ctx, POS (arg),
                 "use of moved value: `%s` was consumed by `move` on this path "
                 "and is dead; use the new owner instead", c->name);
          diag_mark_warned (ctx, c);
        }
        /* `__attribute__((borrows))` on the matching parameter is the
           per-arg form of the non-retaining-consumer table.  When it's
           set we skip the conservative-escape transition. */
        /* A `new` object: every other parameter borrows, so the caller
           keeps ownership (and the duty to delete it), whatever the callee
           is.  Only `move x` or an `owned` parameter hands it over.
           C memory (malloc / strdup / fopen ...) follows C's convention
           instead: an unannotated C function may take it, so the binding
           conservatively escapes, as before. */
        int new_object_p = c->release_fn != NULL && strcmp (c->release_fn, "delete") == 0;
        /* The callee may keep the pointer (no leak report from here on)
           or only read it (the caller's later free is fine): Lent. */
        if (!new_object_p && !non_retaining && pa != PA_BORROWS && c->state == OS_OWNED) {
          c->state = OS_LENT;
          c->escapes_p = 1;
          c->unsafe_escape_p = 1;
          record_disposition (ctx, c, POS (call), "escaped via call");
        }
      }
    } else {
      /* Complex expression argument (cast peeled to non-id, subscript,
         deref, nested call, etc.).

         We deliberately do NOT escape candidates just because they appear
         somewhere in the arg subtree.  That over-approximation caused
         false-positive double-free / leak warnings on idiomatic code like
             hits->Add(new Hit(d, tf[d]));            // reads tf[d] (int)
             cb(p->next);                              // passes p->next
             memcpy(dst, src, n);                      // reads through src
         where the pointer being passed is something *derived* from the
         candidate (an int element, a field, an address-of-sub-expression)
         rather than the candidate's pointer itself.

         Nested calls inside the arg (`free(get(p))`, `f(g(p))`) are still
         analysed correctly: `analyze` recurses into the arg below, and
         each inner N_CALL applies its own direct-arg effects.  Direct
         pointer args (with optional casts) are caught by the `direct_idx`
         branch above. */
      node_t e = arg;
      (void) a;
      (void) n;
      while (e != NULL && e->code == N_CAST) e = NL_EL (e->u.ops, 1);
      if (e != NULL && !(method_call_p && arg_pos == 0) && pa != PA_TAKES && pa != PA_RELEASES
          && diag_active_p (ctx)) {
        if (e->code == N_NEW && !ow_warn_once_p (ctx, e))
          ;
        else if (e->code == N_NEW && callee_name != NULL
                 && strncmp (callee_name, "__", 2) != 0)
          warning (ctx->c2m_ctx, POS (e),
                   "leak: this `new` object is lent to `%s`, which doesn't take ownership, "
                   "and nothing deletes it\n  hint: declare the parameter `owned`, or bind "
                   "the object and delete it",
                   callee_name);
        else if (e->code == N_NEW && callee_name == NULL && callee_def != NULL)
          warning (ctx->c2m_ctx, POS (e),
                   "leak: this `new` object is lent to a method that doesn't take ownership, "
                   "and nothing deletes it\n  hint: declare the parameter `owned` (a List: "
                   "`List<owned T*>`), or bind the object and delete it");
      }
    }
  }
}

/* Mark the candidate(s) a `return <expr>;` actually ships to the caller.
 * Only the expression's *value* escapes: a direct binding reference (seen
 * through casts, a leading `detach`, or either arm of a ?:), NOT a binding
 * that merely appears as a method receiver or call argument somewhere in
 * the expression — its pointer isn't what's returned.  This is the same
 * value-vs-mention distinction transfer_assign / transfer_call already
 * make; using it here avoids falsely escaping `return resp_ok(rows->Get(0))`
 * (where `rows` is just the receiver and must stay owned so the function's
 * other return paths get their leak fixed / auto-released). */
static void mark_return_value_escape (flowctx_t *ctx, node_t expr) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  (void) c2m_ctx;
  /* Peel value-preserving wrappers: casts and a leading `detach`. */
  while (expr != NULL && (expr->code == N_CAST || expr->code == N_DETACH))
    expr = (expr->code == N_CAST) ? NL_EL (expr->u.ops, 1) : NL_HEAD (expr->u.ops);
  if (expr == NULL) return;
  if (expr->code == N_COND) {
    /* `c ? t : f` ships whichever arm is taken; both are value positions. */
    mark_return_value_escape (ctx, NL_EL (expr->u.ops, 1));
    mark_return_value_escape (ctx, NL_EL (expr->u.ops, 2));
    return;
  }
  if (expr->code != N_ID) return;
  node_t decl = id_resolves_to_decl (expr);
  for (size_t i = 0; i < n; i++)
    if (a[i].decl == decl && !a[i].holder_p) {
      int r = (a[i].cur_root >= 0 && a[i].state != OS_UNOWNED) ? a[i].cur_root : (int) i;
      if (a[r].state == OS_OWNED || a[r].state == OS_LENT || ow_maybe_owned_p (a[r].state)) {
        a[r].state = OS_DETACHED;
        a[r].cur_root = -1;
        a[r].escaped_away_p = 1;
        a[r].escapes_p = 1;
        a[r].unsafe_escape_p = 1; /* returned value escapes; delete would UAF */
        a[r].returned_p = 1; /* shipped to caller on this path (sticky) */
        record_disposition (ctx, &a[r], POS (expr), "returned to caller");
        if (r != (int) i) a[i].state = OS_DETACHED, a[i].cur_root = r;
      }
    }
}

/* `throw X;` hands the exception object X to the runtime, which the catch
   handler (or the uncaught-exception path) releases: X's binding escapes
   here.  Unlike a return this says nothing about the function's result. */
static void mark_throw_value_escape (flowctx_t *ctx, node_t expr) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  (void) c2m_ctx;
  while (expr != NULL
         && (expr->code == N_CAST || expr->code == N_DETACH || expr->code == N_MOVE))
    expr = (expr->code == N_CAST) ? NL_EL (expr->u.ops, 1) : NL_HEAD (expr->u.ops);
  if (expr == NULL || expr->code != N_ID) return;
  node_t decl = id_resolves_to_decl (expr);
  for (size_t i = 0; i < n; i++)
    if (a[i].decl == decl && !a[i].holder_p) {
      int r = (a[i].cur_root >= 0 && a[i].state != OS_UNOWNED) ? a[i].cur_root : (int) i;
      if (a[r].state == OS_OWNED || ow_maybe_owned_p (a[r].state)) {
        a[r].state = OS_DETACHED;
        a[r].cur_root = -1;
        a[r].escaped_away_p = 1;
        a[r].escapes_p = 1;
        a[r].unsafe_escape_p = 1; /* the handler owns it now */
        record_disposition (ctx, &a[r], POS (expr), "thrown");
        if (r != (int) i) a[i].state = OS_DETACHED, a[i].cur_root = r;
      }
    }
}

/* Transfer: a `return <expr>;`. */
static void transfer_return (flowctx_t *ctx, node_t ret) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() macro hygiene */
  (void) c2m_ctx;
  node_t expr = NL_EL (ret->u.ops, 1);

  if (expr != NULL && expr->code != N_IGNORE) {
    /* First, recurse into the return expression so any call effects /
       use-after-frees inside it fire properly. */
    analyze (ctx, expr);
    if (diag_active_p (ctx)) check_borrowed_param_given (ctx, expr);
    /* Then mark only the binding whose *value* is returned as escaped. */
    mark_return_value_escape (ctx, expr);
    /* Inline acquire-shape detection: even when there's no candidate to
       track, `return new T(...)` / `return detach new T(...)` / `return
       malloc(n)` / `return some_acquire_wrapper(...)` ships ownership
       to the caller, so the function's summary should reflect that.
       Record on the flowctx for summary derivation at function-end. */
    const char *inline_release = NULL;
    if (return_expr_is_acquire_p (expr, &inline_release) && inline_release != NULL) {
      ctx->returns_owned_inline_p = 1;
      if (ctx->returns_release_fn_inline == NULL)
        ctx->returns_release_fn_inline = inline_release;
    }
  }

  /* Check what's still Owned/MaybeOwned at this exit point. */
  check_exit_state (ctx, POS (ret), "this return");
  ctx->dead_p = 1;
}

/* Transfer: `delete <expr>;` — a release for `new`-allocated bindings.
 * Currently we don't track `new` in v1's candidate set; the call exists so
 * the analysis is symmetric and ready when we add it.  Recurses for UAF
 * checks. */
/* Does N (a function body subtree) assign to the binding DECL? */
static int subtree_assigns_decl_p (node_t n, node_t decl) {
  if (n == NULL || !ownership_node_has_ops (n->code)) return 0;
  if (n->code == N_ASSIGN && id_resolves_to_decl (NL_HEAD (n->u.ops)) == decl) return 1;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_assigns_decl_p (c, decl)) return 1;
  return 0;
}

/* `delete` operand that is a readonly view: `readonly x` itself, or a local
   declared `= readonly x` and never assigned afterwards.  Its owner releases
   the object, so deleting the view double-frees (bugs/015).  Returns the
   viewed expression's binding name, or "" when it has none; NULL when EXPR
   is not a view. */
static const char *readonly_view_owner (flowctx_t *ctx, node_t expr) {
  node_t init = NULL, decl;
  while (expr != NULL && expr->code == N_CAST) expr = NL_EL (expr->u.ops, 1);
  if (expr == NULL) return NULL;
  if (expr->code == N_READONLY) {
    init = expr;
  } else if ((decl = id_resolves_to_decl (expr)) != NULL && decl->code == N_SPEC_DECL) {
    init = NL_EL (decl->u.ops, 4);
    while (init != NULL && init->code == N_CAST) init = NL_EL (init->u.ops, 1);
    if (init == NULL || init->code != N_READONLY) return NULL;
    if (subtree_assigns_decl_p (FUNC_DEF_BLOCK (ctx->func_def), decl)) return NULL;
  } else {
    return NULL;
  }
  {
    node_t owner = NL_HEAD (init->u.ops);
    while (owner != NULL && owner->code == N_CAST) owner = NL_EL (owner->u.ops, 1);
    return owner != NULL && owner->code == N_ID ? owner->u.s.s : "";
  }
}

/* TRUE when DEFER_STMT is a direct statement of the block that declares
   DECL_NODE (an N_SPEC_DECL): the deferred release then runs at the end of
   the variable's life, after every later assignment to it. */
static int defer_in_decl_block_p (node_t decl_node, node_t defer_stmt) {
  decl_t d = decl_node != NULL ? (decl_t) decl_node->attr : NULL;
  node_t block = d != NULL ? d->scope : NULL, list;
  if (block == NULL || block->code != N_BLOCK) return 0;
  list = NL_EL (block->u.ops, 1);
  if (list == NULL) return 0;
  for (node_t c = NL_HEAD (list->u.ops); c != NULL; c = NL_NEXT (c))
    if (c == defer_stmt) return 1;
  return 0;
}

static void ow_release_owned_by (flowctx_t *ctx, int r, pos_t pos);
static int ow_any_field_borrow_p; /* field borrows in the function being analysed */
static int fb_field_of (node_t r, node_t *fdecl, const char **field);
static void fb_release (flowctx_t *ctx, node_t xdecl, const char *field, int definite);
static void fb_on_call (flowctx_t *ctx, node_t call);
static void fb_on_write (flowctx_t *ctx, int idx, node_t rhs);
static void transfer_delete (flowctx_t *ctx, node_t del) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() macro hygiene */
  (void) c2m_ctx;
  node_t expr = NL_EL (del->u.ops, 1);
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  if (expr == NULL) return;
  {
    const char *owner = readonly_view_owner (ctx, expr);
    if (owner != NULL && diag_active_p (ctx)) {
      if (*owner != '\0')
        error (ctx->c2m_ctx, POS (del),
               "`delete` of a `readonly` view: `%s` owns the object and releases it", owner);
      else
        error (ctx->c2m_ctx, POS (del),
               "`delete` of a `readonly` view: its owner releases the object");
      return;
    }
  }
  /* Only release a candidate whose decl is the *direct* operand of delete
     (after peeling casts).  Sub-expression mentions don't count: writing
     `delete cont->head;` releases the `head` field, NOT `cont` itself,
     even though `cont` appears in the expression's subtree.  Use
     id_resolves_to_decl so cast/lvalue forms still resolve correctly. */
  node_t target_decl = id_resolves_to_decl (expr);
  if (target_decl == NULL && ow_any_field_borrow_p) {
    node_t fd;
    const char *fl;
    if (fb_field_of (expr, &fd, &fl)) fb_release (ctx, fd, fl, 1);
  }
  if (target_decl == NULL) {
    /* Couldn't reduce to a direct binding (`delete arr[i]`, `delete
       p->next`): the operand still reads its bindings, so check those for
       use after free, but release nothing. */
    analyze (ctx, expr);
    return;
  }
  for (size_t i = 0; i < n; i++)
    if (a[i].decl == target_decl && !a[i].holder_p) {
      /* `Node *p; delete p;` frees an indeterminate address */
      if (!a[i].da_ignore_p && !ctx->func_da_ignore_p && !a[i].param_p
          && diag_active_p (ctx) && !a[i].warned_p && !a[i].da_warned_p
          && (a[i].da_state == DA_UNINIT || a[i].da_state == DA_MAYBE)) {
        a[i].da_warned_p = 1;
        warning (ctx->c2m_ctx, POS (del),
                 a[i].da_state == DA_UNINIT
                   ? "`delete` of uninitialized pointer `%s`"
                   : "`delete` of `%s`, which may be uninitialized on some paths",
                 a[i].name);
      }
      if (a[i].state == OS_RELEASED && !a[i].warned_p && diag_active_p (ctx)) {
        error (ctx->c2m_ctx, POS (del),
               "double-free: `%s` was already released on this path",
               a[i].name);
        diag_mark_warned (ctx, &a[i]);
      } else if (a[i].state == OS_MOVED
                 && !a[i].warned_p && diag_active_p (ctx)) {
        error (ctx->c2m_ctx, POS (del),
               "use of moved value: `%s` was consumed by `move` on this path "
               "and is dead; the new owner releases the object", a[i].name);
        diag_mark_warned (ctx, &a[i]);
      } else if (a[i].cur_root >= 0 && a[i].state != OS_UNOWNED
                 && a[a[i].cur_root].state == OS_RELEASED && !a[i].warned_p && diag_active_p (ctx)) {
        error (ctx->c2m_ctx, POS (del),
               "double-free: `%s`'s object was already deleted on this path",
               a[i].name);
        diag_mark_warned (ctx, &a[i]);
      } else if (a[i].state == OS_MAYBE_RELEASED && !a[i].warned_p && diag_active_p (ctx)) {
        warning (ctx->c2m_ctx, POS (del),
                 "double-free risk: `%s` names an object that is deleted on some paths "
                 "reaching here", a[i].name);
        diag_mark_warned (ctx, &a[i]);
      } else if (os_may_dangle_p (a[i].state) && a[i].state != OS_MAYBE_RELEASED
                 && a[i].keeps_ptr_release_p && !a[i].warned_p && diag_active_p (ctx)) {
        warning (ctx->c2m_ctx, POS (del),
                 "double-free risk: `%s` may already have been freed on some paths "
                 "reaching here", a[i].name);
        diag_mark_warned (ctx, &a[i]);
      } else if (ow_maybe_owned_p (a[i].state) && a[i].handed_p
                 && !a[i].warned_p && diag_active_p (ctx)) {
        warning (ctx->c2m_ctx, POS (del),
               "double-free risk: `%s` may have been handed to an `owned` parameter "
               "(on another path, or an earlier loop iteration), which releases it",
               a[i].name);
        diag_mark_warned (ctx, &a[i]);
      } else if (a[i].state == OS_DETACHED && a[i].handed_p
                 && !a[i].warned_p && diag_active_p (ctx)) {
        error (ctx->c2m_ctx, POS (del),
               "double-free risk: `%s` was handed to an `owned` parameter, which "
               "releases it; `%s` is only a view now", a[i].name, a[i].name);
        diag_mark_warned (ctx, &a[i]);
      } else if (a[i].managed_p && a[i].state == OS_OWNED
                 && !a[i].warned_p && diag_active_p (ctx)) {
        /* Managed bindings are released automatically at scope exit; an
           explicit `delete` would double-free. */
        warning (ctx->c2m_ctx, POS (del),
                 "redundant `delete` of managed (`owned`) binding `%s`: the "
                 "compiler already releases it at the end of its scope",
                 a[i].name);
        diag_mark_warned (ctx, &a[i]);
      }
      a[i].state = OS_RELEASED;
      a[i].released_p = 1; /* user released it here (sticky) */
      record_disposition (ctx, &a[i], POS (del), "deleted");
      ow_release_aliases (ctx, (int) i, POS (del));
      a[i].cur_root = -1;
      ow_release_owned_by (ctx, (int) i, POS (del));
    }
}

/* Transfer: `detach <expr>` — explicit ownership escape. */
static void transfer_detach (flowctx_t *ctx, node_t det) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  (void) c2m_ctx;
  node_t inner = NL_HEAD (det->u.ops);
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  if (inner == NULL) return;
  /* Recurse first so nested effects (like a use inside the expression) fire. */
  analyze (ctx, inner);
  /* `detach <expr>` escapes the *value* of <expr>, not every binding that
     appears anywhere inside it.  Only act if the inner expression directly
     names a tracked binding (after cast peeling); patterns like
     `detach m.trim().upper()` produce a fresh value derived from `m` and
     do NOT transfer m's ownership.  Patterns like `detach new Box(v)` or
     `detach (String)"x#" + i` have no binding to transfer at all (the
     value flows through transfer_return's return-owned detection). */
  if (diag_active_p (ctx)) check_borrowed_param_handoff (ctx, inner, "detach");
  node_t direct = id_resolves_to_decl (inner);
  if (direct == NULL) return;
  for (size_t i = 0; i < n; i++)
    if (a[i].decl == direct && !a[i].holder_p) {
      int r = (a[i].cur_root >= 0 && a[i].state != OS_UNOWNED) ? a[i].cur_root : (int) i;
      a[r].state = OS_DETACHED;
      a[r].cur_root = -1;
      a[r].escaped_away_p = 1;
      a[r].escapes_p = 1;
      a[r].unsafe_escape_p = 1;
      record_disposition (ctx, &a[r], POS (det), "detached");
      if (r != (int) i) a[i].state = OS_DETACHED, a[i].cur_root = r;
    }
}

/* Transfer: `move <expr>` — transfer single ownership OUT of a managed
 * binding into the receiver.  The source binding becomes a read-only view:
 * ownership has left it, so it must not be released or moved again, but reads
 * through it remain legal (the receiver keeps the object alive).
 *
 * The receiver's acquisition (it becomes Owned) is handled at the enclosing
 * N_SPEC_DECL / N_ASSIGN; this function only neutralizes the *source*. */
/* After CALL: an argument `move x` given to an `owned` parameter that the
   callee deletes on every path leaves every other name for x's object
   dangling. */
static void ow_moved_into_releaser (flowctx_t *ctx, node_t call) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  node_t callee = NL_HEAD (call->u.ops), args = callee != NULL ? NL_NEXT (callee) : NULL;
  node_t def = callee_def_of (callee);
  size_t pos = 0;
  if (def == NULL || args == NULL || args->code != N_LIST) return;
  for (node_t arg = NL_HEAD (args->u.ops); arg != NULL; arg = NL_NEXT (arg), pos++) {
    node_t m = peel_casts (arg), inner;
    if (m == NULL || m->code != N_MOVE || (inner = peel_casts (NL_HEAD (m->u.ops))) == NULL
        || inner->code != N_ID)
      continue;
    if (classify_param_attr (param_at_pos (def, pos)) != PA_TAKES
        || summary_param_attr (def, pos) != PA_RELEASES)
      continue;
    int idx = cand_lookup (ctx, id_resolves_to_decl (inner));
    if (idx < 0) continue;
    candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
    if (c->state != OS_DETACHED && c->state != OS_MOVED) continue;
    /* x keeps its own state: its hand-over messages say more than a
       plain use-after-free would */
    ow_release_aliases (ctx, idx, POS (call));
  }
}

/* Does body N give an element away: a `__take (x)` call or `return move x`? */
static int ow_hands_out_p (node_t n) {
  if (n == NULL || !ownership_node_has_ops (n->code)) return 0;
  if (n->code == N_CALL) {
    node_t f = NL_HEAD (n->u.ops);
    if (f != NULL && f->code == N_ID && f->u.s.s != NULL && strcmp (f->u.s.s, "__take") == 0)
      return 1;
  }
  if (n->code == N_RETURN) {
    node_t e = peel_casts (NL_EL (n->u.ops, 1));
    if (e != NULL && e->code == N_MOVE) return 1;
  }
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (ow_hands_out_p (c)) return 1;
  return 0;
}

/* After CALL `r.M (.., move x, ..)` with an `owned` parameter that M keeps:
   r owns x's object now (x.owned_by).  A method on r that returns a
   pointer may hand an object back out (Pop, TakeAt): it ends r's links. */
static void ow_moved_into_receiver (flowctx_t *ctx, node_t call) {
  node_t callee = NL_HEAD (call->u.ops), args = callee != NULL ? NL_NEXT (callee) : NULL;
  node_t def = callee_def_of (callee);
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands), pos = 0;
  if (callee == NULL || (callee->code != N_FIELD && callee->code != N_DEREF_FIELD)
      || args == NULL || args->code != N_LIST || NL_HEAD (args->u.ops) == NULL)
    return;
  node_t recv = peel_casts (NL_HEAD (args->u.ops));
  int r = recv != NULL && recv->code == N_ID ? cand_lookup (ctx, id_resolves_to_decl (recv)) : -1;
  if (r < 0) return;
  struct expr *ce = call->attr;
  /* A method that hands an element out (`Pop`, `TakeAt`: `__take` /
     `return move`) ends the receiver's hold on it; a reader (`Get`,
     `First`, `Filter`) doesn't, so elements still die with the receiver. */
  if (def == NULL
      || (ce != NULL && ce->type != NULL && ce->type->mode == TM_PTR
          && ow_hands_out_p (FUNC_DEF_BLOCK (def)))) {
    for (size_t i = 0; i < n; i++)
      if (a[i].owned_by == r + 1) a[i].owned_by = 0;
    return;
  }
  for (node_t arg = NL_HEAD (args->u.ops); arg != NULL; arg = NL_NEXT (arg), pos++) {
    node_t m = peel_casts (arg), inner;
    if (m == NULL || m->code != N_MOVE || (inner = peel_casts (NL_HEAD (m->u.ops))) == NULL
        || inner->code != N_ID)
      continue;
    if (classify_param_attr (param_at_pos (def, pos)) != PA_TAKES
        || summary_param_attr (def, pos) == PA_RELEASES)
      continue;
    int x = cand_lookup (ctx, id_resolves_to_decl (inner));
    if (x >= 0 && x != r) a[x].owned_by = r + 1;
  }
}

/* Candidate R was just released: what it owned (and every other name for
   those objects) is gone too. */
static void ow_release_owned_by (flowctx_t *ctx, int r, pos_t pos) {
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  for (size_t i = 0; i < n; i++) {
    if (a[i].owned_by != r + 1) continue;
    if (a[i].state != OS_DETACHED && a[i].state != OS_MOVED) continue;
    a[i].state = OS_RELEASED;
    a[i].keeps_ptr_release_p = 1;
    ow_release_aliases (ctx, (int) i, pos);
  }
}

static void transfer_move (flowctx_t *ctx, node_t mov) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  (void) c2m_ctx;
  node_t inner = NL_HEAD (mov->u.ops);
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  if (inner == NULL) return;
  /* `move <expr>` transfers the value of <expr>.  Only a direct binding
     reference (after cast peeling) names a source whose ownership moves;
     `move new Box(v)` or `move f()` produce a fresh value with no source to
     neutralize (the receiver simply owns it). */
  node_t direct = id_resolves_to_decl (inner);
  if (direct == NULL) return;
  int idx = cand_lookup (ctx, direct);
  if (idx < 0) return;
  candidate_t *c = &a[idx];
  /* An alias member (`Box *b = a;`) moves the root owner's object, not its
     own (it owns nothing): check and transition the root (§2.2). */
  int is_alias = c->cur_root >= 0 && c->state != OS_UNOWNED && c->state != OS_RELEASED;
  candidate_t *rc = is_alias ? &a[c->cur_root] : c;
  /* Use-after-move / move-after-release diagnostics, keyed off the per-path
     STATE (not the sticky moved_p flag, which is set during the silent
     fixpoint and would otherwise mis-fire on the first move during replay). */
  if (diag_active_p (ctx) && !rc->warned_p) {
    if (rc->state == OS_MOVED) {
      error (ctx->c2m_ctx, POS (mov),
             "use of moved value: `%s` was already consumed by `move` on this "
             "path; it is dead (use the new owner, or take a fresh `readonly`)",
             rc->name);
      diag_mark_warned (ctx, rc);
    } else if (!is_alias && rc->state == OS_DETACHED) {
      error (ctx->c2m_ctx, POS (mov),
             "use of escaped value: `%s` already had its ownership transferred "
             "out on this path and cannot be moved again", rc->name);
      diag_mark_warned (ctx, rc);
    } else if (rc->state == OS_RELEASED) {
      ow_report_uaf (ctx, POS (mov), rc);
      diag_mark_warned (ctx, rc);
    } else if (rc->state == OS_MAYBE_RELEASED
               || (os_may_dangle_p (rc->state) && rc->keeps_ptr_release_p)) {
      ow_report_maybe_uaf (ctx, POS (mov), rc);
      diag_mark_warned (ctx, rc);
    } else if (ow_maybe_owned_p (rc->state) && rc->handed_p) {
      warning (ctx->c2m_ctx, POS (mov),
             "double-free risk: `%s` may already have been handed over (on another "
             "path, or an earlier loop iteration); it can be handed over only once",
             rc->name);
      diag_mark_warned (ctx, rc);
    }
  }
  if (ow_move_keeps_alias_p (mov)) {
    /* Handed to an `owned` parameter: no longer ours to delete, still
       readable (a borrow of the new owner's object). */
    rc->state = OS_DETACHED;
    rc->cur_root = -1;
    rc->escapes_p = 1;
    rc->handed_p = 1;
    record_disposition (ctx, rc, POS (mov), "handed to an owned parameter");
    if (is_alias) c->state = OS_DETACHED, c->handed_p = 1;
    return;
  }
  /* Consumed move: the source binding is now dead (OS_MOVED).  gen nulls the
     source pointer, so the synthesized scope-exit delete is a safe no-op. */
  rc->state = OS_MOVED;
  rc->cur_root = -1;
  rc->escapes_p = 1;
  rc->moved_p = 1;
  record_disposition (ctx, rc, POS (mov), "moved out");
  if (is_alias) c->state = OS_MOVED, c->cur_root = -1;
}


/* `defer` STMT: find each release STMT performs (a `delete x` or a call of
   x's release function, at any depth of a block body) and mark x as handed
   to that deferred release, without firing the release itself. */
static void defer_mark_target (flowctx_t *ctx, node_t defer_n, node_t target_decl,
                               const char *release_kind_str) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t cn = VARR_LENGTH (candidate_t, ctx->cands);
  if (target_decl == NULL) return;
  for (size_t i = 0; i < cn; i++)
    if (a[i].decl == target_decl && !a[i].holder_p) {
      if (defer_in_decl_block_p (target_decl, defer_n)) a[i].deferred_release_p = 1;
      /* The release runs when the enclosing block exits (see the synthetic
         block-end N_DEFER in cfg_build_node), NOT at the `defer` statement:
         reads later in the block are still valid, and reads after an inner
         block's `defer delete p;` see OS_RELEASED (§2.6). */
      a[i].defer_pending_p = 1;
      a[i].unsafe_escape_p = 1; /* user wired a release; don't synthesize another */
      record_disposition (ctx, &a[i], POS (defer_n), release_kind_str);
    }
}

/* Block-end transfer for a deferred release STMT (`delete x` or a call of
   x's release function): the release has now run. */
static void defer_apply_target (flowctx_t *ctx, node_t defer_n, node_t target_decl,
                                int nulls_ptr) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t cn = VARR_LENGTH (candidate_t, ctx->cands);
  if (target_decl == NULL) return;
  for (size_t i = 0; i < cn; i++)
    if (a[i].decl == target_decl && !a[i].holder_p) {
      a[i].state = OS_RELEASED;
      a[i].released_p = 1;
      a[i].keeps_ptr_release_p = !nulls_ptr;
      /* Do NOT clear defer_pending_p here: it is a sticky per-function flag,
         and clearing it on one path (e.g. a loop `break` or normal iteration
         end) would clobber a sibling path still unwinding through the `defer`
         into a `catch` handler's `throw;`.  The release itself is already
         flow-sensitive in `state` (OS_RELEASED). */
      ow_release_aliases (ctx, (int) i, POS (defer_n));
      a[i].cur_root = -1;
    }
}

static void defer_apply_releases (flowctx_t *ctx, node_t defer_n, node_t s) {
  if (s == NULL) return;
  if (s->code == N_DELETE) {
    defer_apply_target (ctx, defer_n, id_resolves_to_decl (NL_EL (s->u.ops, 1)), 1);
    return;
  }
  if (s->code == N_CALL) {
    node_t callee_n = NL_HEAD (s->u.ops);
    node_t args = callee_n != NULL ? NL_NEXT (callee_n) : NULL;
    if (callee_n != NULL && callee_n->code == N_ID && args != NULL && args->code == N_LIST) {
      node_t a0 = NL_HEAD (args->u.ops);
      node_t cand_decl = a0 != NULL ? id_resolves_to_decl (a0) : NULL;
      int idx = cand_decl != NULL ? cand_lookup (ctx, cand_decl) : -1;
      if (idx >= 0) {
        candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
        if (c->release_fn != NULL && callee_n->u.s.s != NULL
            && strcmp (callee_n->u.s.s, c->release_fn) == 0)
          defer_apply_target (ctx, defer_n, cand_decl, 0);
      }
    }
    return;
  }
  if (s->code == N_FUNC_DEF || s->code == N_LAMBDA || !ownership_node_has_ops (s->code)) return;
  for (node_t c = NL_HEAD (s->u.ops); c != NULL; c = NL_NEXT (c))
    defer_apply_releases (ctx, defer_n, c);
}

static void defer_mark_releases (flowctx_t *ctx, node_t defer_n, node_t s) {
  if (s == NULL) return;
  if (s->code == N_DELETE) {
    defer_mark_target (ctx, defer_n, id_resolves_to_decl (NL_EL (s->u.ops, 1)), "deferred delete");
    return;
  }
  if (s->code == N_CALL) {
    node_t callee_n = NL_HEAD (s->u.ops);
    node_t args = callee_n != NULL ? NL_NEXT (callee_n) : NULL;
    if (callee_n != NULL && callee_n->code == N_ID && args != NULL && args->code == N_LIST) {
      node_t a0 = NL_HEAD (args->u.ops);
      node_t cand_decl = a0 != NULL ? id_resolves_to_decl (a0) : NULL;
      int idx = cand_decl != NULL ? cand_lookup (ctx, cand_decl) : -1;
      if (idx >= 0) {
        candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
        if (c->release_fn != NULL && callee_n->u.s.s != NULL
            && strcmp (callee_n->u.s.s, c->release_fn) == 0)
          defer_mark_target (ctx, defer_n, cand_decl, "deferred release");
      }
    }
    return;
  }
  if (s->code == N_FUNC_DEF || s->code == N_LAMBDA || !ownership_node_has_ops (s->code)) return;
  for (node_t c = NL_HEAD (s->u.ops); c != NULL; c = NL_NEXT (c)) defer_mark_releases (ctx, defer_n, c);
}

/* The core analyser.  Walks the AST in source order, applying transfer
 * functions where node kinds have semantic effect on ownership, and
 * recursing into children otherwise.  Honours `ctx->dead_p` to short-
 * circuit unreachable code after returns / throws. */
static void analyze (flowctx_t *ctx, node_t n) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() macro hygiene */
  (void) c2m_ctx;
  if (n == NULL || ctx->dead_p) return;
  if (ow_n_holders > 0 && diag_active_p (ctx)
      && (n->code == N_FIELD || n->code == N_DEREF_FIELD || n->code == N_ID))
    holder_read (ctx, n);

  switch (n->code) {
  case N_LAMBDA:
    /* A lambda's body is its own function (analyzed as such): its `return`
       is not this function's. */
    return;
  case N_ANDAND: case N_OROR:
    /* `p && ..`, `p || ..`: a bare operand is a null test */
    for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) {
      node_t pc = c;
      while (pc != NULL && pc->code == N_CAST) pc = NL_EL (pc->u.ops, 1);
      if (pc != NULL && pc->code == N_ID) {
        int saved = ctx->null_test_p;
        ctx->null_test_p = 1;
        analyze (ctx, pc);
        ctx->null_test_p = saved;
      } else {
        analyze (ctx, c);
      }
    }
    return;
  case N_EQ: case N_NE: case N_NOT: {
    /* `p == 0`, `0 != p`, `!p`: p only compared with null (bugs/020). */
    node_t a = NL_HEAD (n->u.ops), b = a != NULL ? NL_NEXT (a) : NULL, id = NULL;
    while (a != NULL && a->code == N_CAST) a = NL_EL (a->u.ops, 1);
    while (b != NULL && b->code == N_CAST) b = NL_EL (b->u.ops, 1);
    if (n->code == N_NOT) id = a;
    else if (a != NULL && b != NULL && is_zero_constant (b)) id = a;
    else if (a != NULL && b != NULL && is_zero_constant (a)) id = b;
    if (id != NULL && id->code == N_ID) {
      int saved = ctx->null_test_p;
      ctx->null_test_p = 1;
      analyze (ctx, id);
      ctx->null_test_p = saved;
      return;
    }
    for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) analyze (ctx, c);
    return;
  }
  case N_SIZEOF: case N_EXPR_SIZEOF: case N_ALIGNOF:
    /* Not evaluated: `sizeof (*p)` before `p = malloc (...)` reads nothing
       (SQLite's KeyInfo and Bitvec allocations). */
    return;
  case N_ADDR: {
    /* `&x` hands out x's address, usually for a callee to fill in
       (`rc = sqlite3PagerGet (pPager, pgno, &pPg);`).  Whatever writes
       through it is out of sight, so x counts as initialized from here on,
       as gcc's -Wuninitialized treats an address-taken variable.  Only a
       bare `&x`: `&p->f` reads p. */
    node_t op = NL_HEAD (n->u.ops);
    if (op != NULL && op->code == N_ID) {
      int idx = cand_lookup (ctx, id_resolves_to_decl (op));
      if (idx >= 0) VARR_ADDR (candidate_t, ctx->cands)[idx].da_state = DA_INIT;
    }
    for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) analyze (ctx, c);
    return;
  }
  case N_SPEC_DECL: {
    /* Ownership candidates become Owned at the declaration if they have a
       real initializer (or are managed/auto-defer acquires).  Definite
       assignment only flips to INIT when there is a real initializer;
       bare `T *p;` stays DA_UNINIT until a later write. */
    int idx = cand_lookup (ctx, n);
    /* Recurse into all operands so nested expressions (initializer) fire. */
    for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
      analyze (ctx, c);
    if (idx >= 0) {
      candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
      int has_init = decl_has_real_init_p (SPEC_DECL_INIT (n));
      if (has_init && diag_active_p (ctx))
        check_borrowed_param_given (ctx, SPEC_DECL_INIT (n));
      if (!c->da_only_p) {
        /* Ownership tracking: declaration-with-init (or managed empty slot
           later assigned via move/acquire) is treated as Owned once the
           declarator is reached.  Bare `owned T *p;` stays UNOWNED until a
           real write — the `has_init` gate keeps uninit from looking live. */
        if (has_init || c->managed_p)
          c->state = OS_OWNED;
      } else if (has_init && (c->state == OS_RELEASED || c->state == OS_MOVED)) {
        /* Reached again (a loop's next iteration): the declaration binds a
           fresh value, so last iteration's delete / move no longer applies. */
        c->state = OS_UNOWNED;
      }
      if (has_init) c->da_state = DA_INIT;
      /* else leave c->da_state as seeded at candidate creation (typically
         DA_UNINIT for bare declarators). */
      if (has_init && c->alias_root >= 0) {
        /* A second name for the group's object: it may read it, not release
           it (unless the source was already released). */
        node_t r = SPEC_DECL_INIT (n);
        while (r != NULL && r->code == N_CAST) r = NL_EL (r->u.ops, 1);
        int s = (r != NULL && r->code == N_ID) ? cand_lookup (ctx, id_resolves_to_decl (r))
                : alias_cond_src (ctx, r);
        owstate_t ss = s >= 0 ? VARR_ADDR (candidate_t, ctx->cands)[s].state : OS_UNOWNED;
        c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
        c->state = ow_alias_state_from_source (ss);
        c->cur_root = s >= 0 ? (VARR_ADDR (candidate_t, ctx->cands)[s].cur_root >= 0
                                ? VARR_ADDR (candidate_t, ctx->cands)[s].cur_root : s)
                             : -1;
      }
    }
    if (ow_n_holders > 0) holder_on_store (ctx, n);
    if (ow_any_field_borrow_p && idx >= 0 && decl_has_real_init_p (SPEC_DECL_INIT (n)))
      fb_on_write (ctx, idx, SPEC_DECL_INIT (n));
    return;
  }
  case N_BLOCK: {
    /* The block body is operand 1 (an N_LIST of statements). */
    node_t list = NL_EL (n->u.ops, 1);
    if (list != NULL) analyze (ctx, list);
    return;
  }
  /* Control-flow nodes never appear in CFG effect lists: cfg_build_node
     splits them into basic blocks and edges before cfg_apply_block runs. */
  case N_IF: case N_WHILE: case N_DO: case N_FOR: case N_FORIN:
  case N_SWITCH: case N_TRY:
    return;
  case N_RETURN:
    transfer_return (ctx, n);
    return;
  case N_THROW:
  case N_BREAK:
  case N_CONTINUE:
  case N_GOTO:
    /* Control-flow exits / jumps.  v1: emit exit diagnostics at throw the
       same as a return; for break/continue just terminate this path so the
       loop walker takes over.  Goto we conservatively treat as throw-like. */
    if (n->code == N_THROW) {
      node_t thrown = NL_EL (n->u.ops, 1);
      int caught_p = 0;
      if (ctx->caught_throws != NULL)
        for (size_t k = 0; k < VARR_LENGTH (node_t, ctx->caught_throws); k++)
          if (VARR_GET (node_t, ctx->caught_throws, k) == n) caught_p = 1;
      if (thrown != NULL && thrown->code != N_IGNORE) {
        analyze (ctx, thrown);
        if (diag_active_p (ctx)) check_borrowed_param_handoff (ctx, thrown, "throw");
        /* caught here or not, the exception machinery owns the object
           now (a handler's variable is released after the handler) */
        mark_throw_value_escape (ctx, thrown);
      }
      if (!caught_p) check_exit_state (ctx, POS (n), "this throw");
    }
    ctx->dead_p = 1;
    return;
  case N_DELETE:
    transfer_delete (ctx, n);
    return;
  case N_DEFER: {
    /* `defer <stmt>` postpones execution to scope exit (see gen's
       defer_stmts machinery).  From the ownership analyzer's point of
       view this means:
         - the deferred release IS reliable cleanup, so the candidate is
           NOT a leak at function exit;
         - the candidate is still valid for use up to scope exit, so
           subsequent reads must NOT trip use-after-free.
       The cleanest single-pass approximation is to transition the
       targeted candidate to OS_DETACHED here — it won't fire the leak
       warning, won't fire UAF on later reads, but WILL flag a
       subsequent explicit `free`/`delete` as double-free (correct: the
       defer is going to run too).  Recurse into the body for nested
       effects (UAF on the operand expression) but skip the actual
       release transfer. */
    node_t body = NL_EL (n->u.ops, 1);
    if (body != NULL && body->code == N_I) {
      /* Synthetic block-end marker (cfg_build_node N_BLOCK, operand 1 is the
         packed (start << 20) | count into ctx->block_exits): apply now. */
      size_t start = (size_t) body->u.l >> 20, count = (size_t) body->u.l & 0xfffffu;
      for (size_t k = 0; k < count; k++)
        defer_apply_releases (ctx, n, VARR_GET (node_t, ctx->block_exits, start + k));
      return;
    }
    if (body == NULL) return;
    /* Every release in the body counts: `defer delete p;`, `defer free(p);`
       and the block form `defer { free(p); fclose(f); }`. */
    defer_mark_releases (ctx, n, body);
    return;
  }
  case N_DETACH:
    transfer_detach (ctx, n);
    return;
  case N_MOVE:
    transfer_move (ctx, n);
    return;
  case N_READONLY: {
    /* `readonly <expr>` borrows a non-owning view.  It confers no ownership
       and leaves the viewed binding's state untouched; we only recurse into
       the inner expression so a use-after-free on a released view still
       fires. */
    node_t inner = NL_HEAD (n->u.ops);
    if (inner != NULL) analyze (ctx, inner);
    return;
  }
  case N_ASSIGN: {
    if (ow_n_holders > 0) holder_overwrite (ctx, NL_HEAD (n->u.ops));
    /* Recurse into the RHS for nested effects (calls, reads).  For the
       LHS, recurse only if it's a complex expression (subscript, deref,
       field access) where reading the addressed value IS a real use; a
       bare N_ID lhs is a write target and must NOT trip the generic N_ID
       UAF check.  Without this guard, `p = malloc(...)` after `free(p)`
       would falsely report use-after-free on the LHS rather than treat
       it as a re-acquisition. */
    node_t lhs = NL_HEAD (n->u.ops);
    node_t rhs = lhs != NULL ? NL_NEXT (lhs) : NULL;
    /* Store through a *definitely* uninitialized pointer (`int *p; *p = 42;`).
       Unlike an explicit NULL, an uninitialized pointer holds an indeterminate
       value, so the runtime null-deref guard is not a reliable backstop — the
       store lands at a garbage address and can corrupt arbitrary memory.  When
       the flow analysis proves the receiver is uninitialized on *every* path
       (DA_UNINIT, not the merge-uncertain DA_MAYBE), this is unambiguous UB, so
       escalate it to a compile-time error.  A *read* through such a pointer
       (bugs/010) intentionally stays a warning below so -fexceptions can catch
       it at runtime.  Honors the same da_ignore / param suppressions. */
    if (diag_active_p (ctx) && !ctx->body_has_goto_p && lhs != NULL
        && (lhs->code == N_DEREF || lhs->code == N_IND || lhs->code == N_DEREF_FIELD)) {
      node_t recv = NL_HEAD (lhs->u.ops);
      int ridx = cand_lookup (ctx, id_resolves_to_decl (recv));
      if (ridx >= 0) {
        candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[ridx];
        if (c->da_state == DA_UNINIT && !c->da_ignore_p && !ctx->func_da_ignore_p
            && !c->param_p && !c->warned_p) {
          error (ctx->c2m_ctx, POS (lhs),
                 "store through uninitialized pointer `%s`: its address is "
                 "indeterminate — assign a valid target before dereferencing",
                 c->name);
          diag_mark_warned (ctx, c); /* suppress the weaker uninit warning below */
        }
      }
    }
    if (rhs != NULL) analyze (ctx, rhs);
    if (lhs != NULL && lhs->code != N_ID) analyze (ctx, lhs);
    transfer_assign (ctx, n);
    if (ow_n_holders > 0) holder_on_store (ctx, n);
    if (ow_any_field_borrow_p && NL_HEAD (n->u.ops) != NULL && NL_HEAD (n->u.ops)->code == N_ID) {
      int bi = cand_lookup (ctx, id_resolves_to_decl (NL_HEAD (n->u.ops)));
      if (bi >= 0) fb_on_write (ctx, bi, NL_EL (n->u.ops, 1));
    }
    return;
  }
  case N_CALL: {
    /* Apply the call's direct-arg effects first.  This emits the
       authoritative double-free / release / direct-UAF diagnostics
       *before* the generic N_ID handler would fire a less specific UAF
       during recursive descent into the arg list. */
    transfer_call (ctx, n);
    if (ow_n_holders > 0) holder_on_call (ctx, n);
    for_out_stores (n, out_store_transfer, ctx);
    if (ow_any_field_borrow_p) fb_on_call (ctx, n);
    /* Then recurse into nested expressions for their own effects.  Skip
       any arg that resolves to a direct binding reference — transfer_call
       already transitioned it and a recursive visit would re-fire the
       generic N_ID UAF check against the freshly-set state.  This guard
       uses `id_resolves_to_decl` (which peels casts), so cast-wrapped
       direct args like `free((void *)p)` are correctly skipped too;
       genuinely complex args (subscripts, derefs, nested calls) still
       get walked so their deep effects fire. */
    node_t callee = NL_HEAD (n->u.ops);
    node_t args   = callee != NULL ? NL_NEXT (callee) : NULL;
    if (callee != NULL) analyze (ctx, callee);
    if (args != NULL && args->code == N_LIST) {
      /* Stamp the prepended instance-method receiver (`this` arg) so gen can
         elide the single call-site null check when the receiver is a proven
         live `new` binding.  The arg node shares its expr attr with the
         original ID; reusing own_deref_class as a non-null proof is fine
         because bare-ID reads never consult that field. */
      if (diag_active_p (ctx)) {
        node_t first = NL_HEAD (args->u.ops);
        node_t peel = first;
        if (peel != NULL && peel->code == N_ADDR) peel = NL_HEAD (peel->u.ops);
        node_t target = id_resolves_to_decl (peel);
        int idx = cand_lookup (ctx, target);
        if (first != NULL && first->attr != NULL) {
          if (first->code == N_ADDR) {
            ((struct expr *) first->attr)->own_deref_class = DEREF_GUARD_SAFE;
          } else if (idx >= 0) {
            candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
            int new_binding
              = c->managed_p
                || (c->release_fn != NULL && strcmp (c->release_fn, "delete") == 0);
            if (new_binding && c->state == OS_OWNED && !c->addr_taken_p && !c->out_written_p
                && c->nonnull_p)
              ((struct expr *) first->attr)->own_deref_class = DEREF_GUARD_SAFE;
          }
        }
      }
      for (node_t a = NL_HEAD (args->u.ops); a != NULL; a = NL_NEXT (a))
        if (id_resolves_to_decl (a) == NULL) analyze (ctx, a);
      ow_moved_into_releaser (ctx, n);
      ow_moved_into_receiver (ctx, n);
    }
    return;
  }
  case N_DEREF:
  case N_DEREF_FIELD:
  case N_IND: {
    /* Ownership-directed dereference classification.  The gen phase emits a
       null guard before *p / p->f / p[i] when -fexceptions is on.  We refine
       that per site (see enum deref_guard_class):

         SAFE  — receiver is a tracked binding in state OS_OWNED (never
                 released/detached/moved and not widened to MaybeOwned at a
                 join) AND acquired via `new` (whose OOM check guarantees
                 non-null).  gen elides the redundant guard.
         CHECK — receiver is a `new` heap binding that is live-but-uncertain
                 (OS_MAYBE_OWNED: owned on some paths, gone on others).  It is
                 the natural home for the future object generation-tag
                 use-after-free check; for now gen still emits the null guard.

       Only classify on the final diagnostic pass (authoritative, converged
       state); silent inference passes never stamp. */
    if (diag_active_p (ctx) && n->attr != NULL) {
      node_t recv   = NL_HEAD (n->u.ops);
      node_t target = id_resolves_to_decl (recv);
      int idx = cand_lookup (ctx, target);
      /* Method / constructor / destructor bodies: the language always passes a
         non-null receiver into `this` (call sites emit one null trap before the
         call under -fexceptions).  Classify every `this->f` / `*this` / `this[i]`
         as SAFE so gen does not re-emit per-field traps inside the body. */
      if (recv != NULL && recv->code == N_ID && recv->u.s.s != NULL
          && strcmp (recv->u.s.s, "this") == 0) {
        ((struct expr *) n->attr)->own_deref_class = DEREF_GUARD_SAFE;
      } else if (idx >= 0) {
        candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
        int new_binding
          = c->managed_p
            || (c->release_fn != NULL && strcmp (c->release_fn, "delete") == 0);
        if (new_binding && c->state == OS_OWNED && !c->addr_taken_p && !c->out_written_p
            && c->nonnull_p) {
          ((struct expr *) n->attr)->own_deref_class = DEREF_GUARD_SAFE;
        } else if (new_binding && ow_maybe_owned_p (c->state)) {
          ((struct expr *) n->attr)->own_deref_class = DEREF_GUARD_CHECK;
          if (ctx->verbose_p) {
            pos_t p = POS (n);
            fprintf (stderr,
                     "  [ownership] deref of `%s` needs liveness check "
                     "(MaybeOwned) at %s:%d — future generation-tag site\n",
                     c->name, p.fname != NULL ? p.fname : "?", p.lno);
          }
        }
      }
    }
    /* Recurse for nested effects (the receiver's own N_ID UAF check, etc.). */
    for (node_t ch = NL_HEAD (n->u.ops); ch != NULL; ch = NL_NEXT (ch))
      analyze (ctx, ch);
    return;
  }
  case N_ID: {
    /* Bare use: check for use-after-release.  We don't fire on an N_ID
       directly inside an N_CALL arg list (transfer_call already fires);
       this path catches reads via subscript, deref, field-access, etc. */
    node_t target = id_resolves_to_decl (n);
    int idx = cand_lookup (ctx, target);
    if (idx >= 0) {
      candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
      if (ctx->null_test_p) {
        /* a null test of a deleted / moved-from variable: it is null */
      } else if (c->state == OS_RELEASED && !c->warned_p && diag_active_p (ctx)) {
        ow_report_uaf (ctx, POS (n), c);
        diag_mark_warned (ctx, c);
      } else if (os_may_dangle_p (c->state) && !c->warned_p && diag_active_p (ctx)) {
        ow_report_maybe_uaf (ctx, POS (n), c);
        diag_mark_warned (ctx, c);
      } else if (c->state == OS_MOVED && !c->warned_p && diag_active_p (ctx)) {
        /* Consumed-move: the moved-from binding is dead, so reading it is an
           error.  Use the new owner, or take a fresh `readonly` before moving. */
        error (ctx->c2m_ctx, POS (n),
               "use of moved value: `%s` was consumed by `move` on this path "
               "and is dead; use the new owner instead", c->name);
        diag_mark_warned (ctx, c);
      }
      /* Definite-assignment (da) checks: UNINIT / MAYBE -> warning.
         Only emit on the final diagnostic pass (diag_active_p).
         Covers both ownership-tracked heap bindings (`new`/`malloc`) and
         pure-DA local pointers (`int *p;`).  Suppressed by:
           - binding-level `__attribute__((da_ignore))` (c->da_ignore_p)
           - function-level `__attribute__((da_ignore))` on the method/fn
             (ctx->func_da_ignore_p) — list/set/map annotate methods this way
         Softened to warning (not error) so runtime safety guards can still
         catch the wild use under -fexceptions (bugs/010-uninit-read.cy).
         No blanket ".h" silence: the attribute is the intentional contract. */
      /* once per binding: in an interpreter loop (sqlite's VDBE) one
         register is read by dozens of cases */
      if (!c->da_ignore_p && !ctx->func_da_ignore_p && !c->param_p
          && diag_active_p (ctx) && !c->warned_p && !c->da_warned_p
          && (c->da_state == DA_UNINIT || c->da_state == DA_MAYBE)) {
        c->da_warned_p = 1;
        if (c->da_state == DA_UNINIT) {
          warning (ctx->c2m_ctx, POS (n),
                   "use of uninitialized value `%s`",
                   c->name);
          /* Do not mark warned_p for DA: a later ownership diagnostic
             (UAF/leak) can still fire.  Suppress only re-emitting the
             same uninit note by reusing warned for da_only. */
          if (c->da_only_p) diag_mark_warned (ctx, c);
        } else if (c->da_state == DA_MAYBE) {
          warning (ctx->c2m_ctx, POS (n),
                   "possible use of uninitialized value `%s`",
                   c->name);
        }
      }
    }
    return;
  }
  default:
    /* Generic recursion in source order. */
    if (!ownership_node_has_ops (n->code)) return;
    for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
      analyze (ctx, c);
    return;
  }
}

/* ────────────────────────────────────────────────────────────────────────
 * Control-Flow Graph (Step E + F).
 *
 * Per-function CFG built once from the AST, then iterated to fixpoint by a
 * forward dataflow worklist.  Replaces the structured AST analyser; the
 * worklist correctly converges on loops instead of conservatively widening
 * a single iteration, and `break` / `continue` become real edges instead
 * of dead paths.
 *
 * Basic-block model:
 *   - Each BB holds a flat list of "effect" AST nodes — statements that
 *     carry ownership semantics (acquires, calls, assigns, returns, ...).
 *   - The recursive AST walker `cfg_build_node` partitions the function
 *     body: control-flow constructs (N_IF / N_WHILE / N_FOR / N_BREAK /
 *     N_RETURN / ...) create new blocks and edges; everything else is
 *     pushed as an effect on the current block.
 *   - A synthetic `exit_bb` is the unique join point for return/throw and
 *     for fall-through off the end of the body.
 *
 * Dataflow:
 *   - Per-BB `state_in` and `state_out` arrays sized by candidate count.
 *   - The worklist iterates: pop a dirty BB, recompute its in_state as the
 *     meet over all predecessors' out_states, apply transfers to compute
 *     a new out_state, and if it changed, push successors back on the
 *     worklist.
 *   - Transfers run with `quiet_p = 1` during the worklist (no diagnostics).
 *   - A final pass walks each reachable BB once with `quiet_p = 0`, with
 *     `state` reset to that BB's fixpoint in_state, replaying the effects
 *     to emit the real diagnostics in source order.
 * ──────────────────────────────────────────────────────────────────────── */

typedef enum {
  EDGE_FALL,   /* sequential fall-through */
  EDGE_TRUE,   /* condition true branch */
  EDGE_FALSE,  /* condition false branch */
  EDGE_BACK,   /* loop back-edge (header) */
} edge_kind_t;

typedef struct cfg_edge {
  int         dst;
  edge_kind_t kind;
  /* Path-condition narrowing (Step G).
   *
   * When the source block's branch is a null-check on a tracked candidate
   * (`if (p == NULL)`, `if (!p)`, `if (p)`), one of the two outgoing edges
   * carries an assertion that p is null on that path.  The dataflow meet
   * applies this assertion to the predecessor's out_state before combining
   * — effectively saying "on this edge, treat `p` as if it had been
   * disposed of, since NULL doesn't need release".
   *
   * `narrow_decl == NULL` means no narrowing on this edge.
   * `narrow_state` is the value to overwrite `narrow_decl`'s state with;
   * for null narrowing we use OS_DETACHED (ownership effectively gone,
   * and — unlike OS_RELEASED — a subsequent N_ID use doesn't trip the
   * use-after-free check, which would be wrong since p is null, not
   * freed). */
  node_t      narrow_decl;
  owstate_t   narrow_state;
  /* The other arm of a null check: `p` is non-null on this edge.  `delete p`
     nulls p, so a binding only `delete`d on some paths is live here
     (`if (c) delete p; if (p) use (p);`). */
  node_t      nonnull_decl;
} cfg_edge_t;
DEF_VARR (cfg_edge_t);

typedef struct basic_block {
  VARR (node_t)      *effects;
  VARR (cfg_edge_t)  *succs;
  VARR (int)         *preds;
  /* Per-candidate state arrays, sized = candidate count.  Allocated by
     the dataflow runner once it knows ncands; freed in cfg_destroy. */
  owstate_t          *state_in;
  owstate_t          *state_out;
  /* Flow-sensitive alias root (candidate_t.cur_root) — parallel arrays. */
  int                *root_in;
  int                *root_out;
  /* Definite-assignment (da) state — parallel arrays to the owstate ones. */
  da_state_t         *da_state_in;
  da_state_t         *da_state_out;
} basic_block_t;
DEF_VARR (basic_block_t);

typedef struct cfg {
  VARR (basic_block_t) *blocks;
  int                   entry_bb;
  int                   exit_bb;
} cfg_t;

typedef struct cfg_builder {
  c2m_ctx_t       c2m_ctx;
  cfg_t          *cfg;
  /* curr_bb == -1 means "unreachable" (we just emitted a return / break /
     continue and haven't started a new live block yet).  All emit / link
     operations are no-ops in this state until a control-flow construct
     opens a fresh block. */
  int             curr_bb;
  VARR (int)     *loop_continues; /* stack of continue-target BB ids */
  VARR (int)     *loop_breaks;    /* stack of break-target BB ids */
  VARR (int)     *switch_heads;   /* stack of switch dispatch BB ids */
  VARR (int)     *switch_dflts;   /* parallel: saw a `default:` label */
  /* `goto`: a labelled statement's block, and gotos whose label comes later
     (pairs: target statement, goto's block), linked once all are built */
  VARR (node_t)  *label_stmts;
  VARR (int)     *label_bbs;
  VARR (node_t)  *goto_targets;
  VARR (int)     *goto_bbs;
  /* Enclosing `try` bodies, innermost last: per try, three ints (first
     index into try_handlers, handler count, catches-everything flag). */
  VARR (int)     *try_frames;
  VARR (int)     *try_handlers;  /* handler entry BB ids */
  VARR (node_t)  *try_handler_sels; /* each handler's class selector (N_ID), or NULL */
  VARR (node_t)  *caught_throws; /* see flowctx_t */
  VARR (node_t)  *block_exits;   /* see flowctx_t */
  /* Enclosing blocks that own `defer`s, innermost last (each entry is that
     block's `start` index into block_exits).  `break` / `continue` leave
     every block opened since their loop/switch entry, so they record the
     defer_scopes depth at entry and emit the block-end release markers on
     their exit edge (otherwise the fall-through-only marker misses `break`
     and reports a false leak after the loop). */
  VARR (int)     *defer_scopes;
  VARR (int)     *break_defer_depth; /* parallel to loop_breaks */
  VARR (int)     *cont_defer_depth;  /* parallel to loop_continues */
} cfg_builder_t;

/* Allocate a fresh BB.  All internal VARRs are created here; state arrays
 * are allocated lazily by the dataflow runner. */
static int bb_new (cfg_builder_t *b) {
  c2m_ctx_t c2m_ctx = b->c2m_ctx;
  MIR_alloc_t alloc = c2m_alloc (c2m_ctx);
  basic_block_t bb;
  memset (&bb, 0, sizeof (bb)); /* all state/root/da arrays start NULL */
  VARR_CREATE (node_t, bb.effects, alloc, 4);
  VARR_CREATE (cfg_edge_t, bb.succs, alloc, 2);
  VARR_CREATE (int, bb.preds, alloc, 2);
  int id = (int) VARR_LENGTH (basic_block_t, b->cfg->blocks);
  VARR_PUSH (basic_block_t, b->cfg->blocks, bb);
  return id;
}

/* Link src -> dst with the given edge kind, also recording the reverse
 * link on dst's predecessor list.  No-op if either endpoint is -1.
 * Narrowing fields default to none; call `bb_narrow_last_edge` to attach
 * a path-condition refinement after the link. */
static void bb_link (cfg_builder_t *b, int src, int dst, edge_kind_t kind) {
  cfg_edge_t e;
  basic_block_t *bbs;
  if (src < 0 || dst < 0) return;
  bbs = VARR_ADDR (basic_block_t, b->cfg->blocks);
  e.dst = dst;
  e.kind = kind;
  e.narrow_decl = NULL;
  e.narrow_state = OS_UNOWNED;
  e.nonnull_decl = NULL;
  VARR_PUSH (cfg_edge_t, bbs[src].succs, e);
  VARR_PUSH (int, bbs[dst].preds, src);
}

/* Locate the (just-added) edge from `src` whose kind is `kind` and attach
 * a path-condition refinement to it.  Used by the N_IF builder once it has
 * recognised a null-check shape on a tracked candidate. */
static void bb_narrow_edge (cfg_builder_t *b, int src, edge_kind_t kind,
                            node_t narrow_decl, owstate_t narrow_state) {
  basic_block_t *bbs;
  cfg_edge_t *es;
  size_t ns;
  if (src < 0 || narrow_decl == NULL) return;
  bbs = VARR_ADDR (basic_block_t, b->cfg->blocks);
  es = VARR_ADDR (cfg_edge_t, bbs[src].succs);
  ns = VARR_LENGTH (cfg_edge_t, bbs[src].succs);
  for (size_t i = 0; i < ns; i++)
    if (es[i].kind == kind) {
      es[i].narrow_decl  = narrow_decl;
      es[i].narrow_state = narrow_state;
      return;
    }
}

/* Recognise the small set of null-check expression shapes the analyser
 * narrows.  Returns the SPEC_DECL of the tracked binding the check is
 * about (or NULL if the cond isn't a recognised null-check), and writes
 * the edge-kind to refine via `*out_kind` — EDGE_TRUE when the "narrowed"
 * branch is the then-arm (p is null when cond is true), EDGE_FALSE when
 * it's the else-arm.
 *
 * Recognised shapes:
 *      p == NULL    p == 0    (void*)p == 0    —  narrow on TRUE
 *      !p                                       —  narrow on TRUE
 *      p != NULL    p != 0                      —  narrow on FALSE
 *      p           (bare truthy check)          —  narrow on FALSE
 *
 * Any cast wrapping either side of an equality is peeled, so the analyser
 * sees `((void *)p == NULL)` as `p == 0`. */
static int is_zero_constant (node_t n) {
  if (n == NULL) return 0;
  while (n->code == N_CAST) n = NL_EL (n->u.ops, 1);
  if (n == NULL) return 0;
  switch (n->code) {
  case N_I:   return n->u.l   == 0;
  case N_L:   return n->u.l   == 0;
  case N_LL:  return n->u.ll  == 0;
  case N_U:   return n->u.ul  == 0;
  case N_UL:  return n->u.ul  == 0;
  case N_ULL: return n->u.ull == 0;
  default:    return 0;
  }
}

static node_t cond_null_check (node_t cond, edge_kind_t *out_kind) {
  if (cond == NULL) return NULL;
  /* `!p` — narrow on TRUE arm */
  if (cond->code == N_NOT) {
    node_t inner = NL_HEAD (cond->u.ops);
    while (inner != NULL && inner->code == N_CAST) inner = NL_EL (inner->u.ops, 1);
    if (inner != NULL && inner->code == N_ID) {
      *out_kind = EDGE_TRUE;
      return id_resolves_to_decl (inner);
    }
    return NULL;
  }
  /* `p == 0` / `p == NULL` — narrow on TRUE; `p != 0` — narrow on FALSE. */
  if (cond->code == N_EQ || cond->code == N_NE) {
    node_t lhs = NL_HEAD (cond->u.ops);
    node_t rhs = lhs != NULL ? NL_NEXT (lhs) : NULL;
    node_t maybe_p = NULL;
    if (lhs == NULL || rhs == NULL) return NULL;
    while (lhs != NULL && lhs->code == N_CAST) lhs = NL_EL (lhs->u.ops, 1);
    while (rhs != NULL && rhs->code == N_CAST) rhs = NL_EL (rhs->u.ops, 1);
    if (lhs != NULL && lhs->code == N_ID && is_zero_constant (rhs)) maybe_p = lhs;
    else if (rhs != NULL && rhs->code == N_ID && is_zero_constant (lhs)) maybe_p = rhs;
    if (maybe_p == NULL) return NULL;
    *out_kind = (cond->code == N_EQ) ? EDGE_TRUE : EDGE_FALSE;
    return id_resolves_to_decl (maybe_p);
  }
  /* Bare `p` as a truthy check (after casts) — narrow on FALSE arm. */
  {
    node_t inner = cond;
    while (inner != NULL && inner->code == N_CAST) inner = NL_EL (inner->u.ops, 1);
    if (inner != NULL && inner->code == N_ID) {
      *out_kind = EDGE_FALSE;
      return id_resolves_to_decl (inner);
    }
  }
  return NULL;
}

/* The class of a thrown `new T (...)` (its tag node), or NULL when not
   statically known. */
static node_t ow_thrown_class (node_t thrown) {
  thrown = peel_casts (thrown);
  if (thrown == NULL || thrown->code != N_NEW || thrown->attr == NULL) return NULL;
  struct type *t = ((struct expr *) thrown->attr)->type;
  if (t != NULL && t->mode == TM_PTR) t = t->u.ptr_type;
  return t != NULL && t->mode == TM_CLASS ? t->u.tag_type : NULL;
}

/* Does `catch (SEL ...)` catch a throw of class TAG?  0 no, 1 maybe (TAG or
   SEL unknown), 2 yes. */
static int ow_catch_matches (c2m_ctx_t c2m_ctx, node_t sel, node_t tag) {
  if (sel == NULL || sel->code == N_IGNORE) return 2; /* catch (...) */
  if (tag == NULL || sel->code != N_ID) return 1;
  for (node_t c = tag; c != NULL; c = class_base_of (c2m_ctx, c)) {
    node_t id = TAG_ID (c);
    if (id != NULL && id->code == N_ID && strcmp (id->u.s.s, sel->u.s.s) == 0) return 2;
  }
  return 0;
}

/* May statement N throw: a call (any callee may), `new`, a dereference
   or subscript (their null / bounds guards)? */
static int ow_may_throw_p (node_t n) {
  if (n == NULL || !ownership_node_has_ops (n->code)) return 0;
  if (n->code == N_CALL) {
    /* the C allocator's release can't throw: look only at its argument */
    node_t f = NL_HEAD (n->u.ops);
    if (!(f != NULL && f->code == N_ID && f->u.s.s != NULL && strcmp (f->u.s.s, "free") == 0))
      return 1;
  }
  switch (n->code) {
  case N_NEW: case N_DEREF: case N_DEREF_FIELD: case N_IND: return 1;
  case N_LAMBDA: case N_FUNC_DEF: return 0;
  default: break;
  }
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (ow_may_throw_p (c)) return 1;
  return 0;
}

/* Does every exception class in this TU derive from SEL_TAG?  If so,
   `catch (SEL_TAG e)` catches every exception this TU can throw (just like
   `catch (Exception e)`), including exceptions from calls whose body throws
   an unknown subclass (§2.6). */
static void ow_find_nonderived_exc (c2m_ctx_t c2m_ctx, node_t n, node_t sel_tag, int *other_p) {
  if (n == NULL || *other_p) return;
  if (n->code == N_CLASS) {
    if (exc_class_p (c2m_ctx, n) && !class_derives_from_p (c2m_ctx, n, sel_tag))
      *other_p = 1;
    return;
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    ow_find_nonderived_exc (c2m_ctx, c, sel_tag, other_p);
}

static int ow_catch_all_selector_p (c2m_ctx_t c2m_ctx, node_t sel) {
  if (sel == NULL || sel->code == N_IGNORE) return 1;
  if (sel->code != N_ID || sel->u.s.s == NULL) return 0;
  if (strcmp (sel->u.s.s, "Exception") == 0) return 1;
  node_t tag = id_resolves_to_decl (sel);
  if (tag == NULL) tag = callee_def_of (sel);
  if (tag == NULL || tag->code != N_CLASS || !exc_class_p (c2m_ctx, tag) || ow_module == NULL)
    return 0;
  int other_p = 0;
  ow_find_nonderived_exc (c2m_ctx, ow_module, tag, &other_p);
  return !other_p;
}

/* Edges from block SRC to every handler of the enclosing `try`s, innermost
   first, up to one that catches everything. */
static void ow_link_try_handlers (cfg_builder_t *b, int src) {
  for (size_t f = VARR_LENGTH (int, b->try_frames); f >= 3; f -= 3) {
    int first = VARR_GET (int, b->try_frames, f - 3);
    int count = VARR_GET (int, b->try_frames, f - 2);
    for (int h = 0; h < count; h++)
      bb_link (b, src, VARR_GET (int, b->try_handlers, first + h), EDGE_FALL);
    if (VARR_GET (int, b->try_frames, f - 1)) break;
  }
}

/* Push an effect onto a specific BB's effect list. */
static void bb_emit_to (cfg_builder_t *b, int bb_id, node_t n) {
  if (bb_id < 0 || n == NULL) return;
  VARR_PUSH (node_t, VARR_ADDR (basic_block_t, b->cfg->blocks)[bb_id].effects, n);
}

/* Push an effect onto the builder's current BB (no-op when unreachable). */
static void bb_emit (cfg_builder_t *b, node_t n) {
  if (b->curr_bb < 0) return;
  bb_emit_to (b, b->curr_bb, n);
}

/* Emit the block-end release markers for every `defer` scope opened since
   DEFER_SCOPES[DEPTH] (one contiguous range in block_exits).  Used on
   `break` / `continue` edges, which jump past the block's fall-through end. */
static void cfg_emit_defers_from (cfg_builder_t *b, size_t depth, node_t at) {
  c2m_ctx_t c2m_ctx = b->c2m_ctx; /* for POS() */
  if (VARR_LENGTH (int, b->defer_scopes) <= depth) return;
  size_t start = (size_t) VARR_GET (int, b->defer_scopes, depth);
  size_t count = VARR_LENGTH (node_t, b->block_exits) - start;
  if (count == 0 || count > 0xfffffu) return;
  bb_emit (b, new_pos_node2 (c2m_ctx, N_DEFER, POS (at),
                             new_node (c2m_ctx, N_LIST),
                             new_i_node (c2m_ctx, (long) ((start << 20) | count), POS (at))));
}

static int ow_const_ull (node_t n, mir_ullong *out) {
  struct expr *e;
  if (n == NULL || n->attr == NULL) return 0;
  e = (struct expr *) n->attr;
  if (!e->const_p || e->type == NULL) return 0;
  if (signed_integer_type_p (e->type)) {
    if (e->c.i_val < 0) return 0;
    *out = (mir_ullong) e->c.i_val;
    return 1;
  }
  if (integer_type_p (e->type) || e->type->mode == TM_PTR) {
    *out = e->c.u_val;
    return 1;
  }
  return 0;
}

/* Forward gotos: their labels exist now.  A label never found (it is in a
   nested lambda, or the code is malformed) goes to the exit, as before. */
static void cfg_link_gotos (cfg_builder_t *b) {
  for (size_t g = 0; g < VARR_LENGTH (node_t, b->goto_targets); g++) {
    node_t target = VARR_GET (node_t, b->goto_targets, g);
    int from = VARR_GET (int, b->goto_bbs, g), to = b->cfg->exit_bb;
    for (size_t i = 0; i < VARR_LENGTH (node_t, b->label_stmts); i++)
      if (VARR_GET (node_t, b->label_stmts, i) == target) to = VARR_GET (int, b->label_bbs, i);
    bb_link (b, from, to, EDGE_FALL);
  }
}

/* Recursive CFG builder.  Partitions the AST into basic blocks and edges. */
static void cfg_build_node (cfg_builder_t *b, node_t n) {
  c2m_ctx_t c2m_ctx = b->c2m_ctx; /* for POS() */
  if (n == NULL) return;

  /* A statement labelled `case` / `default` inside a switch starts a
     block reached from the dispatch (and by fall-through from the case
     before it).  Only statement label lists hold N_CASE / N_DEFAULT. */
  if (VARR_LENGTH (int, b->switch_heads) > 0 && ownership_node_has_ops (n->code)
      && n->code != N_LIST && NL_HEAD (n->u.ops) != NULL && NL_HEAD (n->u.ops)->code == N_LIST) {
    int case_p = 0, dflt_p = 0;
    for (node_t l = NL_HEAD (NL_HEAD (n->u.ops)->u.ops); l != NULL; l = NL_NEXT (l))
      if (l->code == N_CASE) case_p = 1;
      else if (l->code == N_DEFAULT) dflt_p = case_p = 1;
    if (case_p) {
      size_t top = VARR_LENGTH (int, b->switch_heads) - 1;
      int case_bb = bb_new (b);
      if (b->curr_bb >= 0) bb_link (b, b->curr_bb, case_bb, EDGE_FALL);
      bb_link (b, VARR_GET (int, b->switch_heads, top), case_bb, EDGE_FALL);
      if (dflt_p) VARR_SET (int, b->switch_dflts, top, 1);
      b->curr_bb = case_bb;
    }
  }

  /* A statement with a `name:` label starts a block that its gotos jump to
     (and the statement before it falls into). */
  if (ownership_node_has_ops (n->code) && n->code != N_LIST && NL_HEAD (n->u.ops) != NULL
      && NL_HEAD (n->u.ops)->code == N_LIST) {
    int label_p = 0;
    for (node_t l = NL_HEAD (NL_HEAD (n->u.ops)->u.ops); l != NULL; l = NL_NEXT (l))
      if (l->code == N_LABEL) label_p = 1;
    if (label_p) {
      int lbb = bb_new (b);
      if (b->curr_bb >= 0) bb_link (b, b->curr_bb, lbb, EDGE_FALL);
      VARR_PUSH (node_t, b->label_stmts, n);
      VARR_PUSH (int, b->label_bbs, lbb);
      b->curr_bb = lbb;
    }
  }

  switch (n->code) {
  case N_LAMBDA: return; /* its own function, see analyze () */
  case N_BLOCK: {
    /* Record the block's direct `defer`s in a side array (never relink the
       AST's intrusive op_link!), and emit a block-end marker effect so the
       deferred releases apply when control leaves the block (§2.6). */
    node_t items = NL_EL (n->u.ops, 1);
    size_t start = VARR_LENGTH (node_t, b->block_exits);
    if (items != NULL && items->code == N_LIST)
      for (node_t c = NL_HEAD (items->u.ops); c != NULL; c = NL_NEXT (c))
        if (c != NULL && c->code == N_DEFER)
          VARR_PUSH (node_t, b->block_exits, c);
    size_t count = VARR_LENGTH (node_t, b->block_exits) - start;
    if (count > 0) VARR_PUSH (int, b->defer_scopes, (int) start);
    cfg_build_node (b, items);
    if (count > 0) {
      VARR_POP (int, b->defer_scopes);
      if (b->curr_bb >= 0) {
        node_t marker = new_pos_node2 (b->c2m_ctx, N_DEFER, POS (n),
                                       new_node (b->c2m_ctx, N_LIST),
                                       new_i_node (b->c2m_ctx,
                                                   (long) ((start << 20) | count), POS (n)));
        bb_emit (b, marker);
      }
    }
    return;
  }
  case N_LIST:
    for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
      cfg_build_node (b, c);
    return;
  case N_IF: {
    /* labels(0), cond(1), then(2), else(3) */
    if (b->curr_bb < 0) return;
    int branch_bb = b->curr_bb;
    int then_bb   = bb_new (b);
    int else_bb   = bb_new (b);
    int merge_bb  = bb_new (b);
    /* The condition expression is evaluated in the branch BB (its side
       effects are part of the predecessor's transfer trace). */
    node_t cond = NL_EL (n->u.ops, 1);
    bb_emit_to (b, branch_bb, cond);
    /* A constant condition (`if (0)`, a folded `__owns (0)` /
       `is_pointer<T>()` in a generic body) has one live arm: link only that
       edge, so the dead arm adds no path (it stays unreached: no
       predecessors, so it contributes Unowned, the meet's identity). */
    {
      mir_ullong cv;
      int const_p = ow_const_ull (cond, &cv);
      if (!const_p || cv != 0) bb_link (b, branch_bb, then_bb, EDGE_TRUE);
      if (!const_p || cv == 0) bb_link (b, branch_bb, else_bb, EDGE_FALSE);
    }
    /* Path-condition narrowing: if the branch condition is a null check on
       a tracked binding, mark the corresponding outgoing edge so the
       dataflow meet narrows the binding's state on that path.  A null
       pointer holds nothing: OS_UNOWNED, the meet's identity, so the paths
       merge to the non-null path's state (`if (p) use (p); free (p);` is
       fine; with Detached the merge was MaybeOwned and the free a
       "double-free risk").  NULL needs no free, and a use isn't a UAF. */
    {
      edge_kind_t narrow_kind;
      node_t narrow_decl = cond_null_check (cond, &narrow_kind);
      if (narrow_decl != NULL) {
        basic_block_t *bbs = VARR_ADDR (basic_block_t, b->cfg->blocks);
        cfg_edge_t *es = VARR_ADDR (cfg_edge_t, bbs[branch_bb].succs);
        size_t ns = VARR_LENGTH (cfg_edge_t, bbs[branch_bb].succs);
        bb_narrow_edge (b, branch_bb, narrow_kind, narrow_decl, OS_UNOWNED);
        for (size_t ei = 0; ei < ns; ei++)
          if (es[ei].kind != narrow_kind
              && (es[ei].kind == EDGE_TRUE || es[ei].kind == EDGE_FALSE))
            es[ei].nonnull_decl = narrow_decl;
      }
    }
    /* then arm */
    b->curr_bb = then_bb;
    cfg_build_node (b, NL_EL (n->u.ops, 2));
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, merge_bb, EDGE_FALL);
    /* else arm */
    b->curr_bb = else_bb;
    node_t else_arm = NL_EL (n->u.ops, 3);
    if (else_arm != NULL && else_arm->code != N_IGNORE)
      cfg_build_node (b, else_arm);
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, merge_bb, EDGE_FALL);
    b->curr_bb = merge_bb;
    return;
  }
  case N_WHILE: {
    /* labels(0), cond(1), body(2) */
    int header_bb = bb_new (b);
    int body_bb   = bb_new (b);
    int exit_bb   = bb_new (b);
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, header_bb, EDGE_FALL);
    bb_emit_to (b, header_bb, NL_EL (n->u.ops, 1)); /* cond */
    bb_link (b, header_bb, body_bb, EDGE_TRUE);
    bb_link (b, header_bb, exit_bb, EDGE_FALSE);
    VARR_PUSH (int, b->loop_continues, header_bb);
    VARR_PUSH (int, b->loop_breaks, exit_bb);
    VARR_PUSH (int, b->cont_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    VARR_PUSH (int, b->break_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    b->curr_bb = body_bb;
    cfg_build_node (b, NL_EL (n->u.ops, 2));
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, header_bb, EDGE_BACK);
    VARR_POP (int, b->loop_continues);
    VARR_POP (int, b->loop_breaks);
    VARR_POP (int, b->cont_defer_depth);
    VARR_POP (int, b->break_defer_depth);
    b->curr_bb = exit_bb;
    return;
  }
  case N_DO: {
    /* labels(0), body(1), cond(2) */
    int body_bb  = bb_new (b);
    int cond_bb  = bb_new (b);
    int exit_bb  = bb_new (b);
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, body_bb, EDGE_FALL);
    VARR_PUSH (int, b->loop_continues, cond_bb);
    VARR_PUSH (int, b->loop_breaks, exit_bb);
    VARR_PUSH (int, b->cont_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    VARR_PUSH (int, b->break_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    b->curr_bb = body_bb;
    cfg_build_node (b, NL_EL (n->u.ops, 1));
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, cond_bb, EDGE_FALL);
    bb_emit_to (b, cond_bb, NL_EL (n->u.ops, 2));
    bb_link (b, cond_bb, body_bb, EDGE_BACK);
    bb_link (b, cond_bb, exit_bb, EDGE_FALSE);
    VARR_POP (int, b->loop_continues);
    VARR_POP (int, b->loop_breaks);
    VARR_POP (int, b->cont_defer_depth);
    VARR_POP (int, b->break_defer_depth);
    b->curr_bb = exit_bb;
    return;
  }
  case N_FOR: {
    /* labels(0), init(1), cond(2), iter(3), body(4) */
    if (b->curr_bb >= 0) bb_emit (b, NL_EL (n->u.ops, 1)); /* init */
    int header_bb = bb_new (b);
    int body_bb   = bb_new (b);
    int iter_bb   = bb_new (b);
    int exit_bb   = bb_new (b);
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, header_bb, EDGE_FALL);
    node_t cond = NL_EL (n->u.ops, 2);
    if (cond != NULL && cond->code != N_IGNORE) bb_emit_to (b, header_bb, cond);
    bb_link (b, header_bb, body_bb, EDGE_TRUE);
    bb_link (b, header_bb, exit_bb, EDGE_FALSE);
    VARR_PUSH (int, b->loop_continues, iter_bb);
    VARR_PUSH (int, b->loop_breaks, exit_bb);
    VARR_PUSH (int, b->cont_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    VARR_PUSH (int, b->break_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    b->curr_bb = body_bb;
    cfg_build_node (b, NL_EL (n->u.ops, 4));
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, iter_bb, EDGE_FALL);
    node_t iter = NL_EL (n->u.ops, 3);
    if (iter != NULL && iter->code != N_IGNORE) bb_emit_to (b, iter_bb, iter);
    bb_link (b, iter_bb, header_bb, EDGE_BACK);
    VARR_POP (int, b->loop_continues);
    VARR_POP (int, b->loop_breaks);
    VARR_POP (int, b->cont_defer_depth);
    VARR_POP (int, b->break_defer_depth);
    b->curr_bb = exit_bb;
    return;
  }
  case N_FORIN: {
    /* labels(0), var_id(1), val_id(2), collection(3), body(4) */
    int header_bb = bb_new (b);
    int body_bb   = bb_new (b);
    int exit_bb   = bb_new (b);
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, header_bb, EDGE_FALL);
    bb_emit_to (b, header_bb, NL_EL (n->u.ops, 3));
    bb_link (b, header_bb, body_bb, EDGE_TRUE);
    bb_link (b, header_bb, exit_bb, EDGE_FALSE);
    VARR_PUSH (int, b->loop_continues, header_bb);
    VARR_PUSH (int, b->loop_breaks, exit_bb);
    VARR_PUSH (int, b->cont_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    VARR_PUSH (int, b->break_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    b->curr_bb = body_bb;
    cfg_build_node (b, NL_EL (n->u.ops, 4));
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, header_bb, EDGE_BACK);
    VARR_POP (int, b->loop_continues);
    VARR_POP (int, b->loop_breaks);
    VARR_POP (int, b->cont_defer_depth);
    VARR_POP (int, b->break_defer_depth);
    b->curr_bb = exit_bb;
    return;
  }
  case N_BREAK:
    if (b->curr_bb >= 0 && VARR_LENGTH (int, b->loop_breaks) > 0) {
      int target = VARR_GET (int, b->loop_breaks,
                             VARR_LENGTH (int, b->loop_breaks) - 1);
      cfg_emit_defers_from (b, (size_t) VARR_LAST (int, b->break_defer_depth), n);
      bb_link (b, b->curr_bb, target, EDGE_FALL);
    }
    b->curr_bb = -1;
    return;
  case N_CONTINUE:
    if (b->curr_bb >= 0 && VARR_LENGTH (int, b->loop_continues) > 0) {
      int target = VARR_GET (int, b->loop_continues,
                             VARR_LENGTH (int, b->loop_continues) - 1);
      cfg_emit_defers_from (b, (size_t) VARR_LAST (int, b->cont_defer_depth), n);
      bb_link (b, b->curr_bb, target, EDGE_BACK);
    }
    b->curr_bb = -1;
    return;
  case N_RETURN:
    if (b->curr_bb >= 0) {
      bb_emit (b, n);
      bb_link (b, b->curr_bb, b->cfg->exit_bb, EDGE_FALL);
    }
    b->curr_bb = -1;
    return;
  case N_GOTO:
    /* An edge to the label's block (attr: the labelled statement); a label
       not built yet is linked at the end (cfg_link_gotos). */
    if (b->curr_bb >= 0) {
      node_t target = n->attr;
      bb_emit (b, n);
      if (target == NULL) {
        bb_link (b, b->curr_bb, b->cfg->exit_bb, EDGE_FALL);
      } else {
        int found = -1;
        for (size_t i = 0; i < VARR_LENGTH (node_t, b->label_stmts); i++)
          if (VARR_GET (node_t, b->label_stmts, i) == target) found = VARR_GET (int, b->label_bbs, i);
        if (found >= 0) {
          bb_link (b, b->curr_bb, found, EDGE_FALL);
        } else {
          VARR_PUSH (node_t, b->goto_targets, target);
          VARR_PUSH (int, b->goto_bbs, b->curr_bb);
        }
      }
    }
    b->curr_bb = -1;
    return;
  case N_THROW:
    /* A throw inside `try` bodies goes to their handlers, innermost first,
       and leaves the function only when none of them catches everything.
       (A `throw;` rethrow is in a handler, outside its own try body.) */
    if (b->curr_bb >= 0) {
      int caught_p = 0;
      node_t thrown_tag = ow_thrown_class (NL_EL (n->u.ops, 1));
      bb_emit (b, n);
      for (size_t f = VARR_LENGTH (int, b->try_frames); f >= 3 && !caught_p; f -= 3) {
        int first = VARR_GET (int, b->try_frames, f - 3);
        int count = VARR_GET (int, b->try_frames, f - 2);
        for (int h = 0; h < count; h++) {
          /* a `new T` throw reaches only the handlers of T or a base of T;
             the first of those catches it */
          int m = ow_catch_matches (b->c2m_ctx, VARR_GET (node_t, b->try_handler_sels, first + h),
                                    thrown_tag);
          if (m == 0) continue;
          bb_link (b, b->curr_bb, VARR_GET (int, b->try_handlers, first + h), EDGE_FALL);
          if (m == 2) { caught_p = 1; break; }
        }
        if (VARR_GET (int, b->try_frames, f - 1)) caught_p = 1;
      }
      if (caught_p) VARR_PUSH (node_t, b->caught_throws, n);
      else bb_link (b, b->curr_bb, b->cfg->exit_bb, EDGE_FALL);
    }
    b->curr_bb = -1;
    return;
  case N_TRY: {
    /* labels(0), body(1), catch_list(2) = N_LIST of N_CATCH(sel, var, handler).
       The body falls through to a merge block after the try.  A throw can
       leave the body at any point, so each handler starts from the state at
       the try's entry (coarse: the body's effects before the throw aren't
       seen) and also flows to the merge.  Without the handler paths, a body
       that always throws made everything after the try unreachable, and an
       `owned` binding there was never released (bugs/013). */
    node_t catch_list = NL_EL (n->u.ops, 2);
    if (b->curr_bb < 0) return;
    int entry_bb = b->curr_bb;
    int body_bb  = bb_new (b);
    int merge_bb = bb_new (b);
    /* The handler blocks exist before the body so a `throw` in the body
       can branch to them. */
    int first_handler = (int) VARR_LENGTH (int, b->try_handlers), nhandlers = 0, catch_all_p = 0;
    if (catch_list != NULL && catch_list->code == N_LIST)
      for (node_t cat = NL_HEAD (catch_list->u.ops); cat != NULL; cat = NL_NEXT (cat)) {
        int handler_bb = bb_new (b);
        VARR_PUSH (int, b->try_handlers, handler_bb);
        nhandlers++;
        node_t sel = cat->code == N_CATCH ? NL_HEAD (cat->u.ops) : NULL;
        VARR_PUSH (node_t, b->try_handler_sels, sel);
        if (ow_catch_all_selector_p (b->c2m_ctx, sel)) catch_all_p = 1;
      }
    bb_link (b, entry_bb, body_bb, EDGE_FALL);
    VARR_PUSH (int, b->try_frames, first_handler);
    VARR_PUSH (int, b->try_frames, nhandlers);
    VARR_PUSH (int, b->try_frames, catch_all_p);
    b->curr_bb = body_bb;
    cfg_build_node (b, NL_EL (n->u.ops, 1));
    VARR_POP (int, b->try_frames);
    VARR_POP (int, b->try_frames);
    VARR_POP (int, b->try_frames);
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, merge_bb, EDGE_FALL);
    if (catch_list != NULL && catch_list->code == N_LIST) {
      int h = 0;
      for (node_t cat = NL_HEAD (catch_list->u.ops); cat != NULL; cat = NL_NEXT (cat), h++) {
        b->curr_bb = VARR_GET (int, b->try_handlers, first_handler + h);
        /* nothing in the body could throw to it (no call, `new`,
           dereference ...): still analyze the handler, from the entry */
        if (VARR_LENGTH (int, VARR_ADDR (basic_block_t, b->cfg->blocks)[b->curr_bb].preds) == 0)
          bb_link (b, entry_bb, b->curr_bb, EDGE_FALL);
        if (cat->code == N_CATCH) cfg_build_node (b, NL_EL (cat->u.ops, 2));
        if (b->curr_bb >= 0) bb_link (b, b->curr_bb, merge_bb, EDGE_FALL);
      }
    }
    VARR_TRUNC (int, b->try_handlers, first_handler);
    VARR_TRUNC (node_t, b->try_handler_sels, first_handler);
    b->curr_bb = merge_bb;
    return;
  }
  case N_SWITCH: {
    /* labels(0), expr(1), body(2).  The dispatch block evaluates the
       expression and branches to every `case` / `default` block; without
       a `default` it may also skip the body.  `break` leaves the switch
       (not an enclosing loop); `continue` still targets the loop. */
    int head_bb = b->curr_bb >= 0 ? b->curr_bb : bb_new (b);
    int exit_bb = bb_new (b);
    bb_emit_to (b, head_bb, NL_EL (n->u.ops, 1));
    VARR_PUSH (int, b->loop_breaks, exit_bb);
    VARR_PUSH (int, b->break_defer_depth, (int) VARR_LENGTH (int, b->defer_scopes));
    VARR_PUSH (int, b->switch_heads, head_bb);
    VARR_PUSH (int, b->switch_dflts, 0);
    b->curr_bb = -1; /* code before the first label is unreachable */
    cfg_build_node (b, NL_EL (n->u.ops, 2));
    if (b->curr_bb >= 0) bb_link (b, b->curr_bb, exit_bb, EDGE_FALL);
    if (!VARR_LAST (int, b->switch_dflts)) bb_link (b, head_bb, exit_bb, EDGE_FALL);
    VARR_POP (int, b->switch_dflts);
    VARR_POP (int, b->switch_heads);
    VARR_POP (int, b->loop_breaks);
    VARR_POP (int, b->break_defer_depth);
    b->curr_bb = exit_bb;
    return;
  }
  case N_FUNC_DEF:
    /* Entry into the function: walk its body block (specs / decl / decls
       are operands 0-2; the block is operand 3.  Use the FUNC_DEF_BLOCK
       macro to stay in lockstep with the rest of c2mir if the structure
       ever changes). */
    cfg_build_node (b, FUNC_DEF_BLOCK (n));
    return;
  default:
    /* Linear effect (declaration / expression / assignment / call / ...)
       — add to current block in source order.  Inside a `try`, a statement
       that may throw (a call, `new`, a dereference's null guard) first
       branches to the handlers with the state before it. */
    if (b->curr_bb >= 0 && VARR_LENGTH (int, b->try_frames) >= 3 && ow_may_throw_p (n)) {
      int next = bb_new (b);
      ow_link_try_handlers (b, b->curr_bb);
      bb_link (b, b->curr_bb, next, EDGE_FALL);
      b->curr_bb = next;
    }
    bb_emit (b, n);
    return;
  }
}

/* ────────────────────────────────────────────────────────────────────────
 * Worklist dataflow over the CFG.
 *
 * Iterates until every BB's out_state is stable under the meet-then-
 * transfer-functions rule.  Transfers run with `quiet_p = 1` so they
 * only mutate the candidate states; no diagnostics are emitted yet.
 * Terminates because the lattice has finite height and `state_meet` is
 * monotone.  A safety cap of 100 outer passes keeps a pathological
 * configuration from hanging.
 * ──────────────────────────────────────────────────────────────────────── */

static void cfg_apply_block (flowctx_t *ctx, basic_block_t *bb) {
  candidate_t *cands = VARR_ADDR (candidate_t, ctx->cands);
  size_t ncands = VARR_LENGTH (candidate_t, ctx->cands);
  /* Load in_state into the candidate scratch slots. */
  for (size_t k = 0; k < ncands; k++) cands[k].state = bb->state_in[k];
  for (size_t k = 0; k < ncands; k++) cands[k].cur_root = bb->root_in[k];
  for (size_t k = 0; k < ncands; k++) cands[k].da_state = bb->da_state_in[k];
  ctx->dead_p = 0;
  /* Run each effect's transfer.  The existing `analyze` dispatcher does the
     per-AST-node transitions; control-flow nodes never appear inside a
     block's effect list (the builder stripped them out). */
  node_t *effects = VARR_ADDR (node_t, bb->effects);
  size_t ne = VARR_LENGTH (node_t, bb->effects);
  for (size_t e = 0; e < ne; e++) {
    node_t ef = effects[e];
    if (ctx->dead_p) break;
    while (ef != NULL && ef->code == N_CAST) ef = NL_EL (ef->u.ops, 1);
    if (ef != NULL && ef->code == N_ID) {
      /* a bare variable is a condition (`if (p)`, `while (p)`): a null test */
      int saved = ctx->null_test_p;
      ctx->null_test_p = 1;
      analyze (ctx, ef);
      ctx->null_test_p = saved;
      continue;
    }
    analyze (ctx, effects[e]);
  }
  /* Snapshot out_state for propagation to successors. */
  for (size_t k = 0; k < ncands; k++) bb->state_out[k] = cands[k].state;
  for (size_t k = 0; k < ncands; k++) bb->root_out[k] = cands[k].cur_root;
  for (size_t k = 0; k < ncands; k++) bb->da_state_out[k] = cands[k].da_state;
}

/* Does a non-null test on candidate IDX prove it wasn't released?  Only
   when the one way it is ever released is `delete x`, which nulls x. */
static int ow_delete_nulls_p (flowctx_t *ctx, int idx) {
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  candidate_t *c = &a[idx];
  if (c->release_fn == NULL || strcmp (c->release_fn, "delete") != 0 || c->holder_p
      || c->alias_root >= 0 || c->cur_root >= 0 || c->addr_taken_p || c->keeps_ptr_release_p)
    return 0;
  for (size_t i = 0; i < n; i++)
    if ((int) i != idx && (a[i].alias_root == idx || a[i].cur_root == idx
                           || (a[i].holder_p && a[i].holder_src == idx)))
      return 0;
  return 1;
}

static void cfg_dataflow (flowctx_t *ctx, cfg_t *cfg) {
  size_t ncands = VARR_LENGTH (candidate_t, ctx->cands);
  size_t nblocks = VARR_LENGTH (basic_block_t, cfg->blocks);
  basic_block_t *bbs = VARR_ADDR (basic_block_t, cfg->blocks);

  /* Allocate state arrays.  Initial state is all-Unowned for every BB. */
  for (size_t i = 0; i < nblocks; i++) {
    bbs[i].state_in  = (owstate_t *) calloc (ncands, sizeof (owstate_t));
    bbs[i].state_out = (owstate_t *) calloc (ncands, sizeof (owstate_t));
    bbs[i].root_in   = (int *) malloc ((ncands > 0 ? ncands : 1) * sizeof (int));
    bbs[i].root_out  = (int *) malloc ((ncands > 0 ? ncands : 1) * sizeof (int));
    bbs[i].da_state_in  = (da_state_t *) calloc (ncands, sizeof (da_state_t));
    bbs[i].da_state_out = (da_state_t *) calloc (ncands, sizeof (da_state_t));
    for (size_t k = 0; k < ncands; k++) {
      bbs[i].da_state_in[k] = bbs[i].da_state_out[k] = DA_UNREACHED;
      bbs[i].root_in[k] = bbs[i].root_out[k] = -1;
    }
  }

  ctx->quiet_p = 1;

  /* The entry block's definite-assignment input: each candidate's state at
     creation (params INIT, locals per initializer).  Snapshot it now:
     cfg_apply_block reuses the candidates' da_state as scratch, so reading
     it later gives whatever the previously applied block left there, and the
     fixpoint never settles (it hit the 100-pass cap on 28 sqlite3 functions). */
  da_state_t *entry_da = (da_state_t *) malloc ((ncands > 0 ? ncands : 1) * sizeof (da_state_t));
  int *entry_root = (int *) malloc ((ncands > 0 ? ncands : 1) * sizeof (int));
  {
    candidate_t *ca0 = VARR_ADDR (candidate_t, ctx->cands);
    for (size_t k = 0; k < ncands; k++) {
      entry_da[k] = ca0[k].da_state;
      entry_root[k] = ca0[k].alias_root;
    }
  }

  /* Scratch buffers for one block, allocated once per function. */
  size_t nalloc = ncands > 0 ? ncands : 1;
  owstate_t *in_buf = (owstate_t *) malloc (nalloc * sizeof (owstate_t));
  owstate_t *r_buf = (owstate_t *) malloc (nalloc * sizeof (owstate_t));
  owstate_t *prev_buf = (owstate_t *) malloc (nalloc * sizeof (owstate_t));
  int *in_root = (int *) malloc (nalloc * sizeof (int));
  int *r_root = (int *) malloc (nalloc * sizeof (int));
  int *prev_root = (int *) malloc (nalloc * sizeof (int));
  da_state_t *da_in_buf = (da_state_t *) malloc (nalloc * sizeof (da_state_t));
  da_state_t *prev_da_buf = (da_state_t *) malloc (nalloc * sizeof (da_state_t));
  /* Candidates declared with a *real* initializer (new / malloc / ... — not
     the placeholder N_IGNORE the parser leaves for a bare `T *p;`) are
     DA_INIT from the first use onward, overriding any conservative MAYBE
     the lattice produces at a merge (e.g. a loop header). */
  char *real_init = (char *) malloc (nalloc);
  {
    candidate_t *ca = VARR_ADDR (candidate_t, ctx->cands);
    for (size_t k = 0; k < ncands; k++)
      real_init[k] = ca[k].decl != NULL && ca[k].decl->code == N_SPEC_DECL
                     && decl_has_real_init_p (SPEC_DECL_INIT (ca[k].decl));
  }
  /* A block is re-applied only when a predecessor's out-state changed
     (dirty).  Its transfer is not a pure function of its in-state, though:
     analyze also sets candidate flags (escapes_p, moved_p, ...) that other
     blocks read.  So when no block is dirty, one full pass re-applies every
     block, as the old round-robin's final pass did, and the fixpoint ends
     only when that pass changes nothing. */
  char *dirty = (char *) malloc (nblocks > 0 ? nblocks : 1);
  memset (dirty, 1, nblocks);

  int max_passes = 100;
  int changed = 1, full_pass_p = 1;
  while (changed && max_passes-- > 0) {
    changed = 0;
    for (size_t i = 0; i < nblocks; i++) {
      basic_block_t *bb = &bbs[i];
      if (!dirty[i] && !full_pass_p) continue;
      dirty[i] = 0;
      /* Initial in-state: Unowned everywhere, EXCEPT that the function
         entry block conceptually receives each pointer parameter already
         Owned (the caller hands ownership in).  Without this seed every
         param starts Unowned and stays Unowned, so the borrow inference
         (Owned && !escapes -> ((borrows))) could never fire — only the
         release inference worked, because free(p) forces RELEASED from any
         prior state.  The entry block has no predecessors, so the
         pred-merge below leaves this seed intact.
         Definite assignment: the entry block gets each candidate's state at
         creation (params INIT, locals per initializer); others start
         unreached. */
      {
        candidate_t *ca = VARR_ADDR (candidate_t, ctx->cands);
        int entry_p = (i == (size_t) cfg->entry_bb);
        for (size_t k = 0; k < ncands; k++) {
          in_buf[k] = (entry_p && ca[k].param_p) ? OS_OWNED : OS_UNOWNED;
          in_root[k] = entry_p ? entry_root[k] : -1;
          da_in_buf[k] = entry_p ? entry_da[k] : DA_UNREACHED;
        }
      }
      /* Recompute in_state from predecessors (meet over their out_states). */
      size_t npreds = VARR_LENGTH (int, bb->preds);
      if (npreds > 0) {
        int *preds = VARR_ADDR (int, bb->preds);
        for (size_t pi = 0; pi < npreds; pi++) {
          basic_block_t *pred = &bbs[preds[pi]];
          memcpy (r_buf, pred->state_out, ncands * sizeof (owstate_t));
          memcpy (r_root, pred->root_out, ncands * sizeof (int));
          /* Find the edge from pred -> bb and apply its narrowing. */
          cfg_edge_t *pred_succs = VARR_ADDR (cfg_edge_t, pred->succs);
          size_t npred_succs = VARR_LENGTH (cfg_edge_t, pred->succs);
          for (size_t s = 0; s < npred_succs; s++)
            if (pred_succs[s].dst == (int) i
                && pred_succs[s].narrow_decl != NULL) {
              int nidx = cand_lookup (ctx, pred_succs[s].narrow_decl);
              /* Apply narrowing whenever the pre-narrow state asserts the
                 binding *might* own a resource (Owned or MaybeOwned).  The
                 narrowed value (Unowned) says "on this path the binding
                 is null and there's nothing to clean up".  Released and
                 Detached are left alone — they're already "disposed" so
                 narrowing is redundant. */
              if (nidx >= 0
                  && (r_buf[nidx] == OS_OWNED || r_buf[nidx] == OS_LENT
                      || ow_maybe_owned_p (r_buf[nidx]))) {
                /* Keep r_root[nidx]: a conditional null (`if (tmp) buf = tmp;`)
                   is still an alias of its root on the non-null paths. */
                r_buf[nidx] = pred_succs[s].narrow_state;
                /* `T *info = (T *) i;` (never reassigned): `!info` implies
                   `!i`, so narrow the root too (`if (info) free (info);`). */
                candidate_t *nc = &VARR_ADDR (candidate_t, ctx->cands)[nidx];
                if (nc->alias_exact_p && nc->cur_root >= 0) {
                  int ri = nc->cur_root;
                  if (r_buf[ri] == OS_OWNED || r_buf[ri] == OS_LENT
                      || ow_maybe_owned_p (r_buf[ri]))
                    r_buf[ri] = pred_succs[s].narrow_state;
                }
              }
              break;
            } else if (pred_succs[s].dst == (int) i && pred_succs[s].nonnull_decl != NULL) {
              int nidx = cand_lookup (ctx, pred_succs[s].nonnull_decl);
              if (nidx >= 0 && ow_delete_nulls_p (ctx, nidx)) {
                /* freed only by `delete p`, which nulls p: non-null p is live */
                if (os_may_dangle_p (r_buf[nidx]))
                  r_buf[nidx] = OS_OWNED;
                else if (r_buf[nidx] == OS_RELEASED)
                  r_buf[nidx] = OS_UNOWNED; /* p is null: this edge is never taken */
              }
              break;
            }
          if (pi == 0) {
            memcpy (in_buf, r_buf, ncands * sizeof (owstate_t));
            memcpy (in_root, r_root, ncands * sizeof (int));
          } else
            for (size_t k = 0; k < ncands; k++) {
              in_buf[k] = state_meet_c (&VARR_ADDR (candidate_t, ctx->cands)[k], in_buf[k], r_buf[k]);
              if (in_root[k] != r_root[k]) in_root[k] = -1;
            }
          /* Definite assignment has no edge narrowing. */
          da_state_t *po = pred->da_state_out;
          if (pi == 0) memcpy (da_in_buf, po, ncands * sizeof (da_state_t));
          else
            for (size_t k = 0; k < ncands; k++)
              da_in_buf[k] = da_meet (da_in_buf[k], po[k]);
        }
      }
      memcpy (bb->state_in, in_buf, ncands * sizeof (owstate_t));
      memcpy (bb->root_in, in_root, ncands * sizeof (int));
      for (size_t k = 0; k < ncands; k++)
        bb->da_state_in[k] = real_init[k] ? DA_INIT : da_in_buf[k];

      /* Apply transfers to compute new out_state. */
      memcpy (prev_buf, bb->state_out, ncands * sizeof (owstate_t));
      memcpy (prev_root, bb->root_out, ncands * sizeof (int));
      memcpy (prev_da_buf, bb->da_state_out, ncands * sizeof (da_state_t));
      cfg_apply_block (ctx, bb);
      int out_diff = memcmp (prev_buf, bb->state_out, ncands * sizeof (owstate_t)) != 0
                     || memcmp (prev_root, bb->root_out, ncands * sizeof (int)) != 0;
      /* DA converges on its own lattice: an ownership-quiet pass may still
         be lowering a DA state.  DA only feeds diagnostics, so the silent
         inference passes (several per function) don't wait for it. */
      if (!out_diff && !ownership_silent_pass_p)
        out_diff = memcmp (prev_da_buf, bb->da_state_out, ncands * sizeof (da_state_t)) != 0;
      if (out_diff) {
        cfg_edge_t *succs = VARR_ADDR (cfg_edge_t, bb->succs);
        size_t nsuccs = VARR_LENGTH (cfg_edge_t, bb->succs);
        changed = 1;
        for (size_t s = 0; s < nsuccs; s++)
          if (succs[s].dst >= 0 && (size_t) succs[s].dst < nblocks) dirty[succs[s].dst] = 1;
      }
    }
    if (changed) {
      full_pass_p = 0;
    } else if (!full_pass_p) {
      /* The worklist ran dry: verify with a full pass. */
      full_pass_p = changed = 1;
    }
  }

  if (changed && ctx->verbose_p) {
    pos_t fp = get_node_pos (ctx->c2m_ctx, ctx->func_def);
    fprintf (stderr, "  [ownership] dataflow hit 100-pass cap at %s:%d\n",
             fp.fname, fp.lno);
  }
  free (dirty);
  free (real_init);
  free (in_buf);
  free (r_buf);
  free (prev_buf);
  free (in_root);
  free (r_root);
  free (prev_root);
  free (da_in_buf);
  free (prev_da_buf);
  free (entry_da);
  free (entry_root);
  ctx->quiet_p = 0;
}

/* ────────────────────────────────────────────────────────────────────────
 * Step I: auto-defer-release synthesis.
 *
 * Under `-fauto-release` the analyzer is allowed to *fix* a definite-leak
 * binding by synthesizing a `defer release_fn(p);` immediately after its
 * declaration.  Gated tightly because over-synthesis would double-free:
 *
 *   - candidate's state at the synthetic exit BB must be OS_OWNED
 *     (a leak that the analyzer is certain about; not MaybeOwned).
 *   - `escapes_p` must be 0 — the candidate was never seen to escape via
 *     return, store, or detaching call on any path.  An escape on even
 *     one path means the synthesized scope-exit free would double-free
 *     (the defer machinery unwinds through `return` too).
 *   - !has_cleanup_p — `__attribute__((cleanup(fn)))` already handles it.
 *   - the release_fn (`free`, `fclose`, ...) must resolve as an in-scope
 *     symbol at the declaration's scope; otherwise check() on our
 *     synthesized node would emit errors.
 *
 * The synthesized node is type-checked here; on success it's stored on the
 * decl as `auto_release_call`, and the leak warning is suppressed (the
 * fix is silent at the source level; `-v` reports it).  The gen pass picks
 * up `auto_release_call` exactly like `dtor_call` and pushes it onto
 * defer_stmts, so it unwinds at scope exit and through return/break/continue.
 */
static int try_synthesize_auto_release (flowctx_t *ctx, candidate_t *c) {
  c2m_ctx_t  c2m_ctx = ctx->c2m_ctx;
  check_ctx_t check_ctx = c2m_ctx->check_ctx;
  node_t     spec_decl = c->decl;
  decl_t     d;
  node_t     declr, id, callee_id, callee_def, args, arg, call;
  node_t     saved_scope;
  size_t     saved_errs;
  int        verbose_p = c2m_options != NULL && c2m_options->verbose_p;

  if (spec_decl == NULL || spec_decl->code != N_SPEC_DECL) return 0;
  d = (decl_t) spec_decl->attr;
  if (d == NULL || d->auto_release_call != NULL) return 0;

  declr = NL_EL (spec_decl->u.ops, 1);
  if (declr == NULL || declr->code != N_DECL) return 0;
  id = NL_HEAD (declr->u.ops);
  if (id == NULL || id->code != N_ID) return 0;

  /* `delete` is the release sentinel for `new T(...)` bindings.  It's a
     language statement, not a function call, so synthesize N_DELETE
     rather than N_CALL.  Skip the find_def visibility check (delete is
     always available) and the callee_id construction. */
  if (strcmp (c->release_fn, "delete") == 0) {
    node_t labels  = new_node (c2m_ctx, N_LIST);
    node_t target  = copy_node (c2m_ctx, id);
    node_t del     = new_pos_node2 (c2m_ctx, N_DELETE, POS (id), labels, target);
    saved_scope = curr_scope;
    curr_scope  = d->scope;
    saved_errs  = n_errors;
    check (c2m_ctx, del, spec_decl);
    curr_scope  = saved_scope;
    if (n_errors != saved_errs) {
      if (verbose_p)
        fprintf (stderr,
                 "  [ownership] auto-release: check() rejected synthesized "
                 "`delete %s;` — falling back to leak warning\n", c->name);
      return 0;
    }
    d->auto_release_call = del;
    /* -fexceptions: also make this cleanup reachable via a runtime-callable
       thunk, so a `throw` that skips this scope's normal exit can still run
       it (see cyexc.h's cy__defer_stack and gen_defer_shadow_push). Only for
       class-typed pointers -- ensure_defer_thunk needs a concrete class name
       to synthesize `delete (C*)p;`; a bare `owned` pointer with no class
       (release_fn would be "free", not "delete", so it never reaches this
       branch) isn't affected. */
    if (c2m_options != NULL && c2m_options->exceptions_p) {
      struct type *pt = d->decl_spec.type;
      if (pt != NULL && pt->mode == TM_PTR && pt->u.ptr_type != NULL
          && pt->u.ptr_type->mode == TM_CLASS && pt->u.ptr_type->u.tag_type != NULL) {
        node_t tag_id = TAG_ID (pt->u.ptr_type->u.tag_type);
        if (tag_id != NULL && tag_id->code == N_ID && tag_id->u.s.s != NULL)
          ensure_defer_thunk (c2m_ctx, tag_id->u.s.s, POS (id));
      }
    }
    c->release_kind = c->managed_p ? "auto-deleted at scope exit (owned)"
                                   : "auto-released (-fauto-release)";
    c->release_pos  = POS (id);
    if (verbose_p) {
      pos_t p = c->acquire_pos;
      fprintf (stderr,
               "  [ownership] auto-release: synthesized `defer delete %s;` at %s:%d\n",
               c->name, p.fname != NULL ? p.fname : "?", p.lno);
    }
    return 1;
  }

  /* Verify release_fn is visible at the declaration's scope.  Without this
     guard the synthesized N_CALL would emit "unknown identifier" errors
     during check() and pollute the build. */
  callee_id  = build_id (c2m_ctx, c->release_fn, POS (id));
  callee_def = find_def (c2m_ctx, S_REGULARS, callee_id, d->scope, NULL);
  if (callee_def == NULL) {
    if (verbose_p)
      fprintf (stderr,
               "  [ownership] auto-release: skipping `%s` — release fn `%s` "
               "not in scope (no <stdlib.h> in this TU?)\n",
               c->name, c->release_fn);
    return 0;
  }

  /* Build `release_fn(id)` as a freshly checkable expression statement. */
  args = new_node (c2m_ctx, N_LIST);
  arg  = copy_node (c2m_ctx, id);
  op_append (c2m_ctx, args, arg);
  call = new_pos_node2 (c2m_ctx, N_CALL, POS (id), callee_id, args);

  /* Temporarily install the declaration's scope so check() resolves the
     callee and the argument identifier through the right symbol chain. */
  saved_scope = curr_scope;
  curr_scope  = d->scope;
  saved_errs  = n_errors;
  check (c2m_ctx, call, spec_decl);
  curr_scope  = saved_scope;

  if (n_errors != saved_errs) {
    if (verbose_p)
      fprintf (stderr,
               "  [ownership] auto-release: check() rejected synthesized `%s(%s)` "
               "— falling back to leak warning\n",
               c->release_fn, c->name);
    return 0;
  }
  d->auto_release_call = call;
  /* Mark disposition for -fownership-report.  Reuse the decl pos so the
     report says "auto-released at scope exit" at the same line as the alloc. */
  c->release_kind = c->managed_p ? "auto-released at scope exit (owned)"
                                 : "auto-released (-fauto-release)";
  c->release_pos  = POS (id);
  if (verbose_p) {
    pos_t p = c->acquire_pos;
    fprintf (stderr,
             "  [ownership] auto-release: synthesized `defer %s(%s);` at %s:%d\n",
             c->release_fn, c->name, p.fname != NULL ? p.fname : "?", p.lno);
  }
  return 1;
}

/* Diagnostic pass: replay each reachable block once with its stable
 * in_state and `quiet_p == 0`, so transfer functions emit real warnings
 * and errors at the correct source positions. */
static void cfg_emit_diagnostics (flowctx_t *ctx, cfg_t *cfg) {
  c2m_ctx_t c2m_ctx = ctx->c2m_ctx; /* for POS() */
  size_t nblocks = VARR_LENGTH (basic_block_t, cfg->blocks);
  basic_block_t *bbs = VARR_ADDR (basic_block_t, cfg->blocks);
  (void) c2m_ctx;
  basic_block_t *exit_bb = &bbs[cfg->exit_bb];
  candidate_t *cands = VARR_ADDR (candidate_t, ctx->cands);
  size_t ncands = VARR_LENGTH (candidate_t, ctx->cands);

  /* Step I (FIRST): -fauto-release silently fixes definite leaks by
     synthesizing `defer release_fn(p);` on the binding.  This MUST run
     before the diagnostic replay below.  Rationale: a synthesized
     `defer delete p;` is placed at the *declaration*, so it covers every
     scope exit — including early returns.  If we instead let the replay
     run first, check_exit_state would fire the leak warning (and set
     warned_p) at the first `return` it reaches, defeating synthesis on any
     function that returns.  By deciding here, off the *aggregated* exit
     state (`exit_bb->state_in`, the meet over all paths) plus the sticky
     `escapes_p` flag, we get the multi-exit-safe gate: a binding that is
     OS_OWNED on every path and never escaped is genuinely leaked and a
     scope-bound delete is always correct.  Once synthesized, there's no
     leak left to report — so we set warned_p to keep the replay silent. */
  for (size_t k = 0; k < ncands; k++) cands[k].state = exit_bb->state_in[k];
  if (!ownership_silent_pass_p) {
    int global_auto = (c2m_options != NULL && c2m_options->auto_release_p);
    for (size_t k = 0; k < ncands; k++) {
      candidate_t *c = &cands[k];
      /* Managed (`owned`/`move`) bindings ALWAYS get their release
         synthesized — that is the whole point of the GC-like layer.  Other
         bindings only get the silent fix under -fauto-release. */
      if (!c->managed_p && !global_auto) continue;
      if (c->warned_p || c->leak_warned_p) continue;
      if (c->has_cleanup_p) continue;
      if (c->param_p) continue;  /* never synthesize free on incoming params */
      if (c->da_only_p || c->release_fn == NULL) continue;
      /* Escape gate.  A binding that escaped UNSAFELY (returned, stored into a
         non-tracked location, handed to an unknown/owning call, aliased by a
         plain `=`, detached, or already covered by a user `defer`) must not
         get a synthesized scope-exit delete — that would double-free / UAF.
         For managed (`owned`/`move`) bindings a `move` escape is SAFE: `move`
         nulls the source pointer, so the synthesized null-safe `delete` is a
         no-op on the moved path while the NON-moved paths still get correct
         cleanup (the conditional-move case).  Non-managed (-fauto-release)
         bindings keep the stricter any-escape gate. */
      if (c->managed_p) { if (c->unsafe_escape_p) continue; }
      else              { if (c->escapes_p)        continue; }
      /* Eligible states:
           OS_OWNED       — owned on every path; classic definite leak.
           OS_MAYBE_OWNED — owned on some paths, "gone" (null) on others,
                            but never user-released (released_p) and never
                            escaped.  The only non-release way to reach
                            MaybeOwned is a null-guard narrowing
                            (`if (!p) return; ... use p ...`), and since
                            delete/free are null-safe a scope-exit release
                            is correct on every path.  Requiring
                            !released_p keeps us from double-freeing a
                            binding the user already frees on one branch. */
      int eligible = (c->state == OS_OWNED)
                     || (ow_maybe_owned_p (c->state) && !c->released_p);
      if (!eligible) continue;
      if (try_synthesize_auto_release (ctx, c)) c->leak_warned_p = 1;
    }
  }

  /* Diagnostic replay: walk each reachable block once with quiet_p == 0 so
     transfer functions emit real warnings / errors at the right positions.
     Auto-released bindings already carry warned_p, so their (now-fixed)
     leaks stay silent. */
  ctx->quiet_p = 0;
  for (size_t i = 0; i < nblocks; i++) {
    /* Unreachable blocks: no predecessors and not the entry.  Skip. */
    if (i != (size_t) cfg->entry_bb && VARR_LENGTH (int, bbs[i].preds) == 0)
      continue;
    cfg_apply_block (ctx, &bbs[i]);
  }
  /* Fall-through exit at the synthetic exit block: any candidate still in
     Owned/MaybeOwned at this point has escaped neither via return (which
     would have transitioned to Detached) nor via release (Released).
     check_exit_state guards itself with `warned_p` so we never duplicate
     a diagnostic that already fired at an explicit return. */
  for (size_t k = 0; k < ncands; k++) cands[k].state = exit_bb->state_in[k];

  check_exit_state (ctx, POS (ctx->func_def), "the end of this function");

  /* Interprocedural summary derivation.  Walk the param-candidate roster
     and infer each parameter's effective attribute from its final state.
     Conservative: any uncertainty (escape, MaybeOwned) keeps PA_DEFAULT.
     We also collect a `returns_owned_p` signal: TRUE if any local heap
     candidate (non-param) ended Detached via return AND we observed an
     escapes_p flag from a return on its path — i.e. this function is in
     the business of allocating-then-returning. */
  {
    c2m_ctx_t c2m_ctx = ctx->c2m_ctx;
    node_t fn = func_node_of (ctx->func_def);
    size_t param_count = 0;
    if (fn != NULL) {
      node_t params = NL_HEAD (fn->u.ops);
      if (params != NULL && params->code == N_LIST)
        for (node_t p = NL_HEAD (params->u.ops); p != NULL; p = NL_NEXT (p)) {
          if (p->code == N_DOTS) break;
          param_count++;
        }
    }
    /* Pre-fill with PA_DEFAULT; positions we never saw stay default. */
    param_attr_t stack_attrs[64];
    param_attr_t *attrs = stack_attrs;
    if (param_count > sizeof (stack_attrs) / sizeof (stack_attrs[0]))
      attrs = reg_malloc (c2m_ctx, param_count * sizeof (param_attr_t));
    for (size_t i = 0; i < param_count; i++) attrs[i] = PA_DEFAULT;

    int returns_owned_p = 0;
    const char *returns_release_fn = NULL;
    for (size_t k = 0; k < ncands; k++) {
      candidate_t *c = &cands[k];
      if (c->param_p) {
        param_attr_t inferred = PA_DEFAULT;
        if (c->state == OS_RELEASED && !c->escapes_p) {
          inferred = PA_RELEASES;
        } else if ((c->state == OS_OWNED
                    || (ow_maybe_owned_p (c->state) && !c->released_p))
                   && !c->escapes_p) {
          /* Param wasn't released, never escaped, never had its state
             clobbered — the function read it (possibly) and that's it.
             MaybeOwned without a release on any path comes only from a
             null-guard (`if (os) { ... }`): still a borrow.  Without this,
             C's `clear (p); free (p);` (libogg's ogg_stream_destroy) was a
             "double-free risk" error. */
          inferred = PA_BORROWS;
        }
        if (c->param_pos < param_count) attrs[c->param_pos] = inferred;
      } else {
        /* Local heap candidate that was handed to the caller via `return`
           on some path ships ownership.  We key off the sticky returned_p
           flag rather than the merged exit state: a function that both
           `delete`s the binding on an error/throw path and `return`s it on
           success (Sqlite::query, List::Slice with a guard, ...) has a
           merged exit state of MaybeOwned, but it still returns owned on
           its normal path.  Record the candidate's release_fn so callers
           know which release form to expect ("free" vs. "delete"). */
        if (c->returned_p) {
          returns_owned_p = 1;
          if (returns_release_fn == NULL) returns_release_fn = c->release_fn;
        }
      }
    }
    /* Fold in the inline acquire-shape signal recorded by transfer_return:
       a wrapper like  `Box* spawn(int) { return detach new Box(v); }`
       has no intermediate candidate, so we'd otherwise miss returns_owned. */
    if (!returns_owned_p && ctx->returns_owned_inline_p
        && ctx->returns_release_fn_inline != NULL) {
      returns_owned_p     = 1;
      returns_release_fn = ctx->returns_release_fn_inline;
    }
    summary_install (c2m_ctx, ctx->func_def, param_count, attrs,
                     returns_owned_p, returns_release_fn);
  }
}

/* Free CFG state arrays and the internal per-block VARRs. */
static void cfg_destroy (cfg_t *cfg) {
  size_t nblocks = VARR_LENGTH (basic_block_t, cfg->blocks);
  basic_block_t *bbs = VARR_ADDR (basic_block_t, cfg->blocks);
  for (size_t i = 0; i < nblocks; i++) {
    if (bbs[i].state_in  != NULL) free (bbs[i].state_in);
    if (bbs[i].state_out != NULL) free (bbs[i].state_out);
    if (bbs[i].root_in   != NULL) free (bbs[i].root_in);
    if (bbs[i].root_out  != NULL) free (bbs[i].root_out);
    if (bbs[i].da_state_in  != NULL) free (bbs[i].da_state_in);
    if (bbs[i].da_state_out != NULL) free (bbs[i].da_state_out);
    VARR_DESTROY (node_t, bbs[i].effects);
    VARR_DESTROY (cfg_edge_t, bbs[i].succs);
    VARR_DESTROY (int, bbs[i].preds);
  }
  VARR_DESTROY (basic_block_t, cfg->blocks);
}

/* Verbose-mode helper: print the CFG shape and per-block effect counts. */
static void cfg_dump (cfg_t *cfg) {
  size_t nblocks = VARR_LENGTH (basic_block_t, cfg->blocks);
  basic_block_t *bbs = VARR_ADDR (basic_block_t, cfg->blocks);
  fprintf (stderr, "  [ownership]   CFG: %lu blocks (entry=%d exit=%d)\n",
           (unsigned long) nblocks, cfg->entry_bb, cfg->exit_bb);
  for (size_t i = 0; i < nblocks; i++) {
    fprintf (stderr, "  [ownership]     bb%lu: %lu effect%s -> [",
             (unsigned long) i,
             (unsigned long) VARR_LENGTH (node_t, bbs[i].effects),
             VARR_LENGTH (node_t, bbs[i].effects) == 1 ? "" : "s");
    size_t ns = VARR_LENGTH (cfg_edge_t, bbs[i].succs);
    cfg_edge_t *es = VARR_ADDR (cfg_edge_t, bbs[i].succs);
    for (size_t s = 0; s < ns; s++) {
      const char *kn = (es[s].kind == EDGE_FALL  ? "fall"
                       : es[s].kind == EDGE_TRUE  ? "true"
                       : es[s].kind == EDGE_FALSE ? "false"
                                                  : "back");
      fprintf (stderr, "%s%d/%s", s == 0 ? "" : ", ", es[s].dst, kn);
    }
    fprintf (stderr, "]\n");
  }
}

/* ────────────────────────────────────────────────────────────────────────
 * `-fownership-report`: human-readable per-function dump of every tracked
 * binding and the first observed disposition of its ownership.
 *
 * One block per function (grouped under its class when the function is a
 * class method).  For each candidate we print:
 *
 *   class Track  (src/foo.cy:10)
 *     fn Track::ctor  (src/foo.cy:15)
 *       char* name = strdup(...)  at src/foo.cy:17
 *         → stored into non-tracked location  at src/foo.cy:17
 *     fn ~Track  (src/foo.cy:22)
 *       (no tracked allocations)
 *   fn main  (src/foo.cy:50)
 *     char* a = malloc(...)       at src/foo.cy:52
 *       → auto-released (-fauto-release)  at src/foo.cy:52
 *     char* q = malloc(...)       at src/foo.cy:60
 *       → returned to caller  at src/foo.cy:62
 *
 * Bindings with no recorded disposition print as `→ LEAKED`.
 */

/* Module-scope cursor so we emit the `class <Name>` header exactly once
   per contiguous run of methods.  Reset by ownership_run() per TU. */
static const char *report_curr_class_name = NULL;
static int         report_header_emitted_p = 0;

static const char *func_name_of (node_t func_def) {
  node_t decl, id;
  if (func_def == NULL || func_def->code != N_FUNC_DEF) return "<anon>";
  decl = FUNC_DEF_DECL (func_def);
  if (decl == NULL || decl->code != N_DECL) return "<anon>";
  id = DECL_ID (decl);
  if (id == NULL || id->code != N_ID) return "<anon>";
  return id->u.s.s != NULL ? id->u.s.s : "<anon>";
}

/* If this function is a class method, return the owning class's name;
   otherwise NULL.  Class methods are registered with their decl's `scope`
   pointing at the N_CLASS / N_STRUCT node. */
static const char *class_name_of_func (node_t func_def) {
  decl_t d;
  node_t scope, cid;
  if (func_def == NULL || func_def->code != N_FUNC_DEF) return NULL;
  d = (decl_t) func_def->attr;
  if (d == NULL) return NULL;
  scope = d->scope;
  if (scope == NULL) return NULL;
  if (scope->code != N_CLASS && scope->code != N_STRUCT) return NULL;
  cid = NL_HEAD (scope->u.ops);
  if (cid == NULL || cid->code != N_ID) return NULL;
  return cid->u.s.s;
}

static void emit_ownership_report (flowctx_t *ctx, node_t func_def,
                                   VARR (candidate_t) *cands) {
  c2m_ctx_t   c2m_ctx = ctx->c2m_ctx;
  candidate_t *a       = VARR_ADDR (candidate_t, cands);
  size_t       n       = VARR_LENGTH (candidate_t, cands);
  FILE        *out     = c2m_options != NULL && c2m_options->message_file != NULL
                          ? c2m_options->message_file : stderr;
  const char  *fname   = func_name_of (func_def);
  const char  *cname   = class_name_of_func (func_def);
  pos_t        fp      = POS (func_def);
  (void) c2m_ctx;

  /* Quiet for functions with nothing tracked AND no interesting summary.
     A summary with returns_owned_p or any non-default param attr is worth
     reporting ("this wrapper returns ownership" is information the user
     wants).  param-only candidates without an interesting summary are
     skipped: incoming params alone aren't an interesting report row. */
  {
    func_summary_t *s = summary_lookup (func_def);
    int summary_has_info = 0;
    if (s != NULL) {
      if (s->returns_owned_p) summary_has_info = 1;
      for (size_t p = 0; !summary_has_info && p < s->param_count; p++)
        if (s->param_attrs[p] != PA_DEFAULT) summary_has_info = 1;
    }
    int has_non_param_candidate = 0;
    for (size_t k = 0; !has_non_param_candidate && k < n; k++)
      if (!a[k].param_p && !a[k].holder_p) has_non_param_candidate = 1;
    if (!has_non_param_candidate && !summary_has_info) return;
  }

  if (!report_header_emitted_p) {
    fprintf (out, "\n[ownership report]\n");
    report_header_emitted_p = 1;
  }
  if (cname != NULL
      && (report_curr_class_name == NULL
          || strcmp (report_curr_class_name, cname) != 0)) {
    fprintf (out, "class %s\n", cname);
    report_curr_class_name = cname;
  } else if (cname == NULL && report_curr_class_name != NULL) {
    report_curr_class_name = NULL;
  }

  if (cname != NULL)
    fprintf (out, "  fn %s::%s  (%s:%d)\n",
             cname, fname,
             fp.fname != NULL ? fp.fname : "?", fp.lno);
  else
    fprintf (out, "fn %s  (%s:%d)\n",
             fname, fp.fname != NULL ? fp.fname : "?", fp.lno);

  /* Render the function's inferred summary (if any) first, then the
     allocation roster.  We only show summary lines when there's something
     interesting to say. */
  {
    func_summary_t *s = summary_lookup (func_def);
    if (s != NULL) {
      const char *base_indent = cname != NULL ? "    " : "  ";
      for (size_t p = 0; p < s->param_count; p++) {
        const char *attr = NULL;
        if (s->param_attrs[p] == PA_RELEASES) attr = "((releases))  inferred";
        else if (s->param_attrs[p] == PA_BORROWS) attr = "((borrows))  inferred";
        if (attr != NULL)
          fprintf (out, "%s[summary] param %zu: %s\n", base_indent, p, attr);
      }
      if (s->returns_owned_p)
        fprintf (out, "%s[summary] returns owned pointer (inferred)\n", base_indent);
    }
  }

  for (size_t i = 0; i < n; i++) {
    candidate_t *c = &a[i];
    if (c->param_p || c->holder_p) continue;  /* not user-facing allocations */
    const char *indent = cname != NULL ? "    " : "  ";
    const char *kname = NULL;
    if (c->decl != NULL && c->decl->attr != NULL) {
      decl_t cd = (decl_t) c->decl->attr;
      if (cd != NULL && cd->decl_spec.type != NULL)
        kname = type_kind_name (type_kind (c2m_ctx, cd->decl_spec.type));
    }
    if (kname != NULL)
      fprintf (out, "%s%s = %s(...)  [%s]  at %s:%d\n",
               indent, c->name, c->acquire_fn, kname,
               c->acquire_pos.fname != NULL ? c->acquire_pos.fname : "?",
               c->acquire_pos.lno);
    else
      fprintf (out, "%s%s = %s(...)  at %s:%d\n",
               indent, c->name, c->acquire_fn,
               c->acquire_pos.fname != NULL ? c->acquire_pos.fname : "?",
               c->acquire_pos.lno);
    if (c->has_cleanup_p) {
      fprintf (out, "%s  → cleanup attribute handles release\n", indent);
    } else if (c->release_kind != NULL) {
      fprintf (out, "%s  → %s  at %s:%d\n",
               indent, c->release_kind,
               c->release_pos.fname != NULL ? c->release_pos.fname : "?",
               c->release_pos.lno);
    } else if (ow_maybe_owned_p (c->state)) {
      fprintf (out, "%s  → POTENTIAL LEAK (owned on some paths)\n", indent);
    } else if (c->state == OS_OWNED) {
      fprintf (out, "%s  → LEAKED (still owned at function exit)\n", indent);
    } else if (c->state == OS_LENT) {
      fprintf (out, "%s  → passed to a function that may keep it\n", indent);
    } else {
      fprintf (out, "%s  → disposed (state=%s)\n",
               indent, owstate_name (c->state));
    }
  }
}

/* Cheap predicate used by the pre-filter below.
 * Returns TRUE if the function body (or its single return) contains an
 * obvious acquire form that would set returns_owned_inline_p even when
 * there are no tracked candidates.  We only need a shallow scan; we stop
 * as soon as we see a return whose peeled expression is N_NEW, N_DETACH
 * or an N_CALL.  This is O(1) in practice for the common case.
 */
/* True if the subtree contains any goto / computed-goto / label-address.
   In such functions the structural (tree-walk) definite-assignment state is
   not a sound under-approximation — a label can be reached by a jump that
   bypasses an initializing assignment (e.g. SQLite's VDBE interpreter, one
   ~10k-line function saturated with `goto`), so a binding that is really
   assigned before use can look DA_UNINIT.  We therefore refuse to *escalate*
   an uninitialized-store to a hard error when the enclosing function contains
   any goto; the weaker advisory warning still fires. */
static int subtree_has_goto_p (node_t n) {
  if (n == NULL) return 0;
  if (n->code == N_GOTO || n->code == N_INDIRECT_GOTO || n->code == N_LABEL_ADDR) return 1;
  if (!ownership_node_has_ops (n->code)) return 0;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_has_goto_p (c)) return 1;
  return 0;
}

/* Does any `return` under N return a fresh acquire (`new`, `detach`, a call
   such as `malloc`)?  N_BLOCK and N_RETURN are [labels, ...]: the items and
   the returned expression are operand 1. */
static int subtree_returns_acquire_p (node_t n) {
  if (n == NULL || !ownership_node_has_ops (n->code)) return 0;
  if (n->code == N_RETURN) {
    node_t expr = NL_EL (n->u.ops, 1);
    if (expr == NULL || expr->code == N_IGNORE) return 0;
    expr = peel_casts (expr);
    return expr != NULL
           && (expr->code == N_NEW || expr->code == N_DETACH || expr->code == N_CALL);
  }
  /* statements only: declarations carry type subtrees */
  switch (n->code) {
  case N_BLOCK: case N_LIST: case N_IF: case N_WHILE: case N_DO: case N_FOR:
  case N_SWITCH: case N_CASE: case N_DEFAULT: case N_TRY: case N_CATCH: break;
  default: return 0;
  }
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_returns_acquire_p (c)) return 1;
  return 0;
}

static int func_might_return_owned_inline (node_t func_def) {
  if (func_def == NULL || func_def->code != N_FUNC_DEF) return 0;
  node_t block = FUNC_DEF_BLOCK (func_def);
  if (block == NULL || block->code != N_BLOCK) return 0;
  return subtree_returns_acquire_p (NL_EL (block->u.ops, 1));
}

/* Per-function entry point.  Collects candidates, builds the CFG, runs the
 * worklist to fixpoint, then a single diagnostic pass that emits the real
 * warnings and errors. */
/* ── Alias groups ───────────────────────────────────────────────────────
   `Box *b = a;` makes b a second name for a's object.  b joins a's group
   when every write to b copies a group member (through casts, `void *`
   locals included) or null, b's address is never taken, and b is declared
   inside the root's scope (so it can't carry an object from an earlier
   loop iteration).  The root is the candidate that acquired the object:
   written exactly once (its initializer), address never taken. */

static int cand_index_of_decl (VARR (candidate_t) *cands, node_t decl) {
  candidate_t *a = VARR_ADDR (candidate_t, cands);
  if (decl == NULL) return -1;
  for (size_t i = 0; i < VARR_LENGTH (candidate_t, cands); i++)
    if (a[i].decl == decl && !a[i].holder_p) return (int) i;
  return -1;
}

static int subtree_contains_p (node_t n, node_t target) {
  if (n == NULL) return FALSE;
  if (n == target) return TRUE;
  if (!ownership_node_has_ops (n->code)) return FALSE;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_contains_p (c, target)) return TRUE;
  return FALSE;
}

/* A null pointer constant (`null`, `0`, `(T *) 0`). */
static int ow_null_const_p (node_t n) {
  mir_ullong v;
  while (n != NULL && n->code == N_CAST) n = NL_EL (n->u.ops, 1);
  return n != NULL && ow_const_ull (n, &v) && v == 0;
}

typedef struct { int n_writes, src, bad; } alias_scan_t;

/* Does every `return` in N return PRM (casts aside), and nothing assign
   PRM?  *SEEN counts the returns. */
static int ow_returns_only_p (node_t n, node_t prm, int *seen) {
  if (n == NULL) return TRUE;
  if (n->code == N_LAMBDA) return TRUE;
  if (n->code == N_RETURN) {
    node_t e = peel_casts (NL_EL (n->u.ops, 1));
    (*seen)++;
    return e != NULL && e->code == N_ID && id_resolves_to_decl (e) == prm;
  }
  if (n->code == N_ASSIGN || n->code == N_ADDR) {
    node_t l = NL_HEAD (n->u.ops);
    if (l != NULL && l->code == N_ID && id_resolves_to_decl (l) == prm) return FALSE;
  }
  if (!ownership_node_has_ops (n->code)) return TRUE;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (!ow_returns_only_p (c, prm, seen)) return FALSE;
  return TRUE;
}

/* For a call to a function that just returns one of its pointer
   parameters (`T *same(T *x) { return x; }`), the argument it returns;
   else NULL. */
static node_t ow_identity_call_arg (node_t call) {
  node_t callee, args, def;
  size_t pos = 0;
  call = peel_casts (call);
  if (call == NULL || call->code != N_CALL) return NULL;
  callee = NL_HEAD (call->u.ops);
  args = NL_EL (call->u.ops, 1);
  def = callee_def_of (callee);
  if (def == NULL || def->code != N_FUNC_DEF || args == NULL || args->code != N_LIST) return NULL;
  for (node_t arg = NL_HEAD (args->u.ops); arg != NULL; arg = NL_NEXT (arg), pos++) {
    node_t prm = param_at_pos (def, pos);
    int seen = 0, found = 0, is_id;
    if (prm == NULL || prm->code != N_SPEC_DECL || prm->attr == NULL) continue;
    struct type *t = ((decl_t) prm->attr)->decl_spec.type;
    if (t == NULL || t->mode != TM_PTR) continue;
    is_id = ow_pq_lookup (ow_identity_tab, def, pos, &found);
    if (!found) {
      is_id = ow_returns_only_p (FUNC_DEF_BLOCK (def), prm, &seen) && seen > 0;
      ow_pq_insert (ow_identity_tab, def, pos, is_id);
    }
    if (is_id) return arg;
  }
  return NULL;
}

static void alias_note_src (VARR (candidate_t) *cands, alias_scan_t *sc, int idx, node_t r) {
  if (ow_null_const_p (r)) return;
  while (r != NULL && r->code == N_CAST) r = NL_EL (r->u.ops, 1);
  if (r != NULL && r->code == N_COND) { /* `c ? a : null` */
    alias_note_src (cands, sc, idx, NL_EL (r->u.ops, 1));
    alias_note_src (cands, sc, idx, NL_EL (r->u.ops, 2));
    return;
  }
  if (ow_identity_call_arg (r) != NULL) { /* `same (a)` */
    alias_note_src (cands, sc, idx, ow_identity_call_arg (r));
    return;
  }
  int j = (r != NULL && r->code == N_ID) ? cand_index_of_decl (cands, id_resolves_to_decl (r)) : -1;
  if (j < 0 || j == idx) { sc[idx].bad = 1; return; }
  if (sc[idx].src < 0) sc[idx].src = j;
  else if (sc[idx].src != j) sc[idx].bad = 1;
}

static void alias_note_write (VARR (candidate_t) *cands, alias_scan_t *sc, int idx, node_t rhs) {
  if (idx < 0) return;
  sc[idx].n_writes++;
  alias_note_src (cands, sc, idx, rhs);
}

typedef struct { VARR (candidate_t) *cands; alias_scan_t *sc; } alias_out_t;
static void alias_out_write (node_t xdecl, node_t src_arg, void *data) {
  alias_out_t *ao = data;
  alias_note_write (ao->cands, ao->sc, cand_index_of_decl (ao->cands, xdecl), src_arg);
}

static void alias_scan (node_t n, VARR (candidate_t) *cands, alias_scan_t *sc) {
  if (n == NULL) return;
  if (n->code == N_CALL) {
    alias_out_t ao = {cands, sc};
    for_out_stores (n, alias_out_write, &ao);
  }
  switch (n->code) {
  case N_SPEC_DECL: {
    int idx = cand_index_of_decl (cands, n);
    if (idx >= 0 && decl_has_real_init_p (SPEC_DECL_INIT (n)))
      alias_note_write (cands, sc, idx, SPEC_DECL_INIT (n));
    break;
  }
  case N_ASSIGN:
    alias_note_write (cands, sc, cand_index_of_decl (cands, id_resolves_to_decl (NL_HEAD (n->u.ops))),
                      NL_EL (n->u.ops, 1));
    break;
  case N_ADD_ASSIGN: case N_SUB_ASSIGN: case N_MUL_ASSIGN: case N_DIV_ASSIGN:
  case N_MOD_ASSIGN: case N_AND_ASSIGN: case N_OR_ASSIGN: case N_XOR_ASSIGN:
  case N_LSH_ASSIGN: case N_RSH_ASSIGN:
  case N_INC: case N_DEC: case N_POST_INC: case N_POST_DEC: {
    int idx = cand_index_of_decl (cands, id_resolves_to_decl (NL_HEAD (n->u.ops)));
    if (idx >= 0) { sc[idx].n_writes++; sc[idx].bad = 1; }
    break;
  }
  default: break;
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) alias_scan (c, cands, sc);
}

static void compute_alias_groups (node_t body, VARR (candidate_t) *cands) {
  size_t n = VARR_LENGTH (candidate_t, cands);
  candidate_t *a = VARR_ADDR (candidate_t, cands);
  alias_scan_t *sc;
  for (size_t i = 0; i < n; i++) a[i].alias_root = -1;
  if (n < 2 || (sc = calloc (n, sizeof (alias_scan_t))) == NULL) return;
  for (size_t i = 0; i < n; i++) sc[i].src = -1;
  alias_scan (body, cands, sc);
  for (size_t i = 0; i < n; i++) {
    int r = (int) i, steps = 0;
    /* follow the copy chain to the acquiring candidate */
    while (r >= 0 && steps <= (int) n) {
      candidate_t *c = &a[r];
      int member_ok = !sc[r].bad && sc[r].src >= 0 && !c->param_p && !c->addr_taken_p;
      if (!member_ok) break;
      r = sc[r].src;
      steps++;
    }
    if (steps == 0 || steps > (int) n || r < 0) continue;
    candidate_t *root = &a[r];
    decl_t rd = root->decl != NULL ? (decl_t) root->decl->attr : NULL;
    if (root->da_only_p || root->release_fn == NULL
        || (root->param_p && !param_declared_owned_p (root->decl)) || root->addr_taken_p
        || sc[r].n_writes != (root->param_p ? 0 : 1) || rd == NULL || rd->scope == NULL)
      continue;
    a[i].alias_root = r;
    a[i].alias_exact_p = !sc[i].bad && sc[i].n_writes == 1;
  }
  free (sc);
  for (size_t i = 0; i < n; i++)
    if (a[i].out_written_p && a[i].alias_root < 0) a[i].addr_taken_p = 1;
}

/* Does CALLEE_DEF keep its plain pointer parameter POS: store it into a
   field of `this` (*FIELD) or into a global (*GDECL)?  `owned` parameters
   are excluded: keeping those is taking ownership. */
static int ow_retains_param_d (c2m_ctx_t c2m_ctx, node_t callee_def, size_t pos, const char **field, node_t *gdecl, int depth);

static int ow_find_retaining_store (c2m_ctx_t c2m_ctx, node_t n, node_t prm, const char **field, node_t *gdecl, int depth) {
  if (n == NULL) return FALSE;
  if (n->code == N_CALL && depth > 0) {
    /* PRM handed to a method on `this`, or to a function, that keeps it. */
    node_t callee = NL_HEAD (n->u.ops), args = NL_EL (n->u.ops, 1);
    int method_p = callee != NULL && (callee->code == N_FIELD || callee->code == N_DEREF_FIELD);
    node_t def = callee_def_of (callee);
    size_t pos = 0;
    if (def != NULL && args != NULL && args->code == N_LIST
        && (!method_p || this_id_p (NL_HEAD (args->u.ops))))
      for (node_t a = NL_HEAD (args->u.ops); a != NULL; a = NL_NEXT (a), pos++) {
        node_t r = a;
        while (r != NULL && r->code == N_CAST) r = NL_EL (r->u.ops, 1);
        if (r == NULL || r->code != N_ID || id_resolves_to_decl (r) != prm) continue;
        if (ow_retains_param_d (c2m_ctx, def, pos, field, gdecl, depth - 1)
            && (*field == NULL || method_p))
          return TRUE;
        *field = NULL; *gdecl = NULL;
      }
  }
  if (n->code == N_ASSIGN) {
    node_t lhs = NL_HEAD (n->u.ops), rhs = NL_EL (n->u.ops, 1);
    while (rhs != NULL && rhs->code == N_CAST) rhs = NL_EL (rhs->u.ops, 1);
    if (rhs != NULL && rhs->code == N_ID && id_resolves_to_decl (rhs) == prm && lhs != NULL) {
      if (lhs->code == N_FIELD || lhs->code == N_DEREF_FIELD) {
        node_t b = NL_HEAD (lhs->u.ops);
        while (b != NULL && b->code == N_CAST) b = NL_EL (b->u.ops, 1);
        if (b != NULL && b->code == N_ID && strcmp (b->u.s.s, "this") == 0
            && field_name_of (lhs) != NULL) {
          *field = field_name_of (lhs);
          return TRUE;
        }
      } else if (lhs->code == N_ID) {
        node_t d = id_resolves_to_decl (lhs);
        decl_t dd = d != NULL && d->code == N_SPEC_DECL ? (decl_t) d->attr : NULL;
        if (dd != NULL && dd->scope == top_scope) { *gdecl = d; return TRUE; }
      }
    }
  }
  if (!ownership_node_has_ops (n->code)) return FALSE;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (ow_find_retaining_store (c2m_ctx, c, prm, field, gdecl, depth)) return TRUE;
  return FALSE;
}

static int ow_retains_param_d (c2m_ctx_t c2m_ctx, node_t callee_def, size_t pos, const char **field, node_t *gdecl, int depth) {
  node_t prm;
  struct type *t;
  *field = NULL; *gdecl = NULL;
  if (callee_def == NULL || callee_def->code != N_FUNC_DEF) return FALSE;
  prm = param_at_pos (callee_def, pos);
  if (prm == NULL || prm->code != N_SPEC_DECL || prm->attr == NULL || param_declared_owned_p (prm))
    return FALSE;
  t = ((decl_t) prm->attr)->decl_spec.type;
  if (t == NULL || t->mode != TM_PTR) return FALSE;
  return ow_find_retaining_store (c2m_ctx, FUNC_DEF_BLOCK (callee_def), prm, field, gdecl, depth);
}

static int ow_retains_param (c2m_ctx_t c2m_ctx, node_t callee_def, size_t pos, const char **field, node_t *gdecl) {
  return ow_retains_param_d (c2m_ctx, callee_def, pos, field, gdecl, 3);
}

/* Add a holder candidate for each call in N that keeps a tracked object. */
static void push_holder (c2m_ctx_t c2m_ctx, VARR (candidate_t) *cands, node_t hdecl, const char *field,
                         node_t key, const char *fn, int idx, int g) {
  candidate_t h;
  memset (&h, 0, sizeof (h));
  h.decl = hdecl;
  h.name = ownership_spec_decl_name (hdecl);
  if (h.name == NULL) return;
  h.acquire_fn = "<holder>";
  h.acquire_pos = POS (key);
  h.state = OS_UNOWNED;
  h.da_state = DA_INIT;
  h.da_only_p = 1;
  h.da_ignore_p = 1;
  h.alias_root = g;
  h.holder_p = 1;
  h.holder_field = field;
  h.holder_call = key;
  h.holder_fn = fn;
  h.holder_src = idx;
  VARR_PUSH (candidate_t, cands, h);
}

/* `T *v = new T (.., b, ..)` (KEY: the declaration or assignment, HDECL: v)
   where T's constructor keeps b in a field: v.F is a holder of b. */
static void collect_ctor_holders (c2m_ctx_t c2m_ctx, node_t key, node_t hdecl, node_t nw,
                                  VARR (candidate_t) *cands) {
  nw = peel_casts (nw);
  if (hdecl == NULL || nw == NULL || nw->code != N_NEW || nw->attr == NULL) return;
  node_t def = ((struct expr *) nw->attr)->def_node, args = NL_EL (nw->u.ops, 1);
  if (def == NULL || def->code != N_FUNC_DEF || args == NULL || args->code != N_LIST) return;
  node_t tid = NL_HEAD (nw->u.ops);
  const char *cls = tid != NULL && tid->code == N_ID ? tid->u.s.s : "the constructor";
  node_t p0 = param_at_pos (def, 0);
  const char *p0n = p0 != NULL && p0->code == N_SPEC_DECL ? ownership_spec_decl_name (p0) : NULL;
  size_t pos = p0n != NULL && strcmp (p0n, "this") == 0 ? 1 : 0;
  for (node_t arg = NL_HEAD (args->u.ops); arg != NULL; arg = NL_NEXT (arg), pos++) {
    node_t r = peel_casts (arg), gdecl;
    const char *field;
    int idx = r != NULL && r->code == N_ID ? cand_index_of_decl (cands, id_resolves_to_decl (r)) : -1;
    if (idx < 0) continue;
    candidate_t *a = VARR_ADDR (candidate_t, cands);
    int g = a[idx].alias_root >= 0 ? a[idx].alias_root : idx;
    if (a[g].da_only_p || a[g].release_fn == NULL || a[g].param_p) continue;
    if (!ow_retains_param (c2m_ctx, def, pos, &field, &gdecl)) continue;
    if (field != NULL) push_holder (c2m_ctx, cands, hdecl, field, key, cls, idx, g);
    else push_holder (c2m_ctx, cands, gdecl, NULL, key, cls, idx, g);
  }
}

/* The objects a closure body BODY names (captured by value): each makes
   the closure variable HDECL a holder.  SEEN avoids duplicates. */
static void collect_capture_holders (c2m_ctx_t c2m_ctx, node_t key, node_t hdecl, node_t body,
                                     VARR (candidate_t) *cands, size_t n0) {
  if (body == NULL) return;
  if (body->code == N_ID) {
    int idx = cand_index_of_decl (cands, id_resolves_to_decl (body));
    if (idx >= 0 && (size_t) idx < n0) {
      candidate_t *a = VARR_ADDR (candidate_t, cands);
      int g = a[idx].alias_root >= 0 ? a[idx].alias_root : idx;
      if (a[g].da_only_p || a[g].release_fn == NULL || a[g].param_p) return;
      for (size_t i = n0; i < VARR_LENGTH (candidate_t, cands); i++)
        if (a[i].holder_call == key && a[i].holder_src == idx) return;
      push_holder (c2m_ctx, cands, hdecl, NULL, key, NULL, idx, g);
      a = VARR_ADDR (candidate_t, cands);
      a[VARR_LENGTH (candidate_t, cands) - 1].holder_closure_p = 1;
    }
    return;
  }
  if (!ownership_node_has_ops (body->code)) return;
  for (node_t c = NL_HEAD (body->u.ops); c != NULL; c = NL_NEXT (c))
    collect_capture_holders (c2m_ctx, key, hdecl, c, cands, n0);
}

/* `f = __closure_new_N (b, ..)` (what a lambda becomes: its captured
   values, by value): f is a holder of each captured object. */
static void collect_closure_holders (c2m_ctx_t c2m_ctx, node_t key, node_t hdecl, node_t init,
                                     VARR (candidate_t) *cands) {
  init = peel_casts (init);
  if (hdecl == NULL || init == NULL || init->code != N_CALL) return;
  node_t callee = NL_HEAD (init->u.ops), args = NL_EL (init->u.ops, 1);
  if (callee == NULL || callee->code != N_ID || strncmp (callee->u.s.s, "__closure_new", 13) != 0
      || args == NULL || args->code != N_LIST)
    return;
  size_t n0 = VARR_LENGTH (candidate_t, cands);
  /* only real candidates (not holders) may be captured sources */
  while (n0 > 0 && VARR_ADDR (candidate_t, cands)[n0 - 1].holder_p) n0--;
  for (node_t arg = NL_HEAD (args->u.ops); arg != NULL; arg = NL_NEXT (arg)) {
    node_t r = peel_casts (arg);
    if (r != NULL && r->code == N_ID) collect_capture_holders (c2m_ctx, key, hdecl, r, cands, n0);
  }
}

static void collect_holders_walk (c2m_ctx_t c2m_ctx, node_t n, VARR (candidate_t) *cands) {
  if (n == NULL) return;
  if (n->code == N_SPEC_DECL && SPEC_DECL_INIT (n) != NULL)
    collect_closure_holders (c2m_ctx, n, n, SPEC_DECL_INIT (n), cands);
  if (n->code == N_ASSIGN && NL_HEAD (n->u.ops) != NULL && NL_HEAD (n->u.ops)->code == N_ID)
    collect_closure_holders (c2m_ctx, n, id_resolves_to_decl (NL_HEAD (n->u.ops)),
                             NL_EL (n->u.ops, 1), cands);
  if (n->code == N_SPEC_DECL && SPEC_DECL_INIT (n) != NULL)
    collect_ctor_holders (c2m_ctx, n, n, SPEC_DECL_INIT (n), cands);
  if (n->code == N_ASSIGN && NL_HEAD (n->u.ops) != NULL && NL_HEAD (n->u.ops)->code == N_ID)
    collect_ctor_holders (c2m_ctx, n, id_resolves_to_decl (NL_HEAD (n->u.ops)),
                          NL_EL (n->u.ops, 1), cands);
  if (n->code == N_ASSIGN) {
    /* A direct store `x.F = a` / `g = a` of a tracked object. */
    node_t lhs = NL_HEAD (n->u.ops), r = peel_casts (NL_EL (n->u.ops, 1));
    int idx = r != NULL && r->code == N_ID ? cand_index_of_decl (cands, id_resolves_to_decl (r)) : -1;
    node_t hdecl = NULL;
    const char *field = NULL;
    if (idx >= 0 && lhs != NULL) {
      if (lhs->code == N_FIELD || lhs->code == N_DEREF_FIELD) {
        hdecl = holder_base_decl (NL_HEAD (lhs->u.ops));
        field = field_name_of (lhs);
        if (field == NULL) hdecl = NULL;
      } else if (lhs->code == N_ID) {
        node_t d = id_resolves_to_decl (lhs);
        decl_t dd = d != NULL && d->code == N_SPEC_DECL ? (decl_t) d->attr : NULL;
        if (dd != NULL && dd->scope == top_scope) hdecl = d;
      }
    }
    candidate_t *a = VARR_ADDR (candidate_t, cands);
    int g = idx >= 0 ? (a[idx].alias_root >= 0 ? a[idx].alias_root : idx) : -1;
    if (hdecl != NULL && !a[g].da_only_p && a[g].release_fn != NULL && !a[g].param_p) {
      candidate_t h;
      memset (&h, 0, sizeof (h));
      h.decl = hdecl;
      h.name = ownership_spec_decl_name (hdecl);
      if (h.name != NULL) {
        h.acquire_fn = "<holder>";
        h.acquire_pos = POS (n);
        h.state = OS_UNOWNED;
        h.da_state = DA_INIT;
        h.da_only_p = 1;
        h.da_ignore_p = 1;
        h.alias_root = g;
        h.holder_p = 1;
        h.holder_field = field;
        h.holder_call = n;
        h.holder_fn = NULL;
        h.holder_src = idx;
        VARR_PUSH (candidate_t, cands, h);
      }
    }
  }
  if (n->code == N_CALL) {
    node_t callee = NL_HEAD (n->u.ops), args = NL_EL (n->u.ops, 1);
    node_t def = callee_def_of (callee);
    size_t pos = 0;
    if (def != NULL && args != NULL && args->code == N_LIST) {
      node_t recv = NL_HEAD (args->u.ops);
      for (node_t arg = recv; arg != NULL; arg = NL_NEXT (arg), pos++) {
        node_t r = arg;
        const char *field;
        node_t gdecl, hdecl;
        while (r != NULL && r->code == N_CAST) r = NL_EL (r->u.ops, 1);
        if (r == NULL || r->code != N_ID) continue;
        int idx = cand_index_of_decl (cands, id_resolves_to_decl (r));
        if (idx < 0) continue;
        candidate_t *a = VARR_ADDR (candidate_t, cands);
        int g = a[idx].alias_root >= 0 ? a[idx].alias_root : idx;
        if (a[g].da_only_p || a[g].release_fn == NULL || a[g].param_p) continue;
        if (!ow_retains_param (c2m_ctx, def, pos, &field, &gdecl)) continue;
        if (field != NULL) {
          int method_p = callee != NULL && (callee->code == N_FIELD || callee->code == N_DEREF_FIELD);
          if (!method_p || pos == 0) continue;
          hdecl = holder_base_decl (recv);
        } else {
          hdecl = gdecl;
        }
        if (hdecl == NULL) continue;
        candidate_t h;
        memset (&h, 0, sizeof (h));
        h.decl = hdecl;
        h.name = ownership_spec_decl_name (hdecl);
        if (h.name == NULL) continue;
        h.acquire_fn = "<holder>";
        h.acquire_pos = POS (n);
        h.state = OS_UNOWNED;
        h.da_state = DA_INIT;
        h.da_only_p = 1;
        h.da_ignore_p = 1;
        h.alias_root = g;
        h.holder_p = 1;
        h.holder_field = field;
        h.holder_call = n;
        h.holder_fn = callee_name_of (callee) != NULL ? callee_name_of (callee) : "the call";
        h.holder_src = idx;
        VARR_PUSH (candidate_t, cands, h);
      }
    }
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) collect_holders_walk (c2m_ctx, c, cands);
}

static void collect_holders (c2m_ctx_t c2m_ctx, node_t body, VARR (candidate_t) *cands) {
  size_t n0 = VARR_LENGTH (candidate_t, cands);
  collect_holders_walk (c2m_ctx, body, cands);
  ow_n_holders = (int) (VARR_LENGTH (candidate_t, cands) - n0);
}

/* Candidate IDX was just released: release every other member of its
   alias group that still holds the object, so a later read or `delete`
   through any name is reported. */
static void ow_release_aliases (flowctx_t *ctx, int idx, pos_t pos) {
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  size_t n = VARR_LENGTH (candidate_t, ctx->cands);
  int g = a[idx].cur_root >= 0 ? a[idx].cur_root : idx;
  for (size_t j = 0; j < n; j++) {
    if ((int) j == idx || ((int) j != g && a[j].alias_root != g && a[j].cur_root != g))
      continue;
    if (a[j].state != OS_OWNED && a[j].state != OS_LENT && !ow_maybe_owned_p (a[j].state)
        && a[j].state != OS_DETACHED
        && a[j].state != OS_MAYBE_RELEASED)
      continue;
    a[j].state = OS_RELEASED;
    a[j].keeps_ptr_release_p = 1;
    if ((int) j == g) {
      a[j].released_p = 1;
      record_disposition (ctx, &a[j], pos, "deleted through an alias");
    }
  }
}

/* Field borrows: a local whose every write copies the same `x.F` (casts
   aside; null allowed), where x is a variable never reassigned.  A method
   on x that deletes this.F, or `delete x.F`, leaves the local dangling. */

static int fb_field_of (node_t r, node_t *fdecl, const char **field) {
  r = peel_casts (r);
  if (r == NULL || (r->code != N_FIELD && r->code != N_DEREF_FIELD)) return FALSE;
  node_t base = peel_casts (NL_HEAD (r->u.ops));
  if (base == NULL || base->code != N_ID || strcmp (base->u.s.s, "this") == 0) return FALSE;
  *fdecl = id_resolves_to_decl (base);
  *field = field_name_of (r);
  return *fdecl != NULL && *field != NULL;
}

/* compute_field_borrows walks the body once (it was once per candidate:
   quadratic in sqlite's interpreter loop).  Per eligible local: its writes
   (all `x.F` of one x and F, or null) and whether its address is taken;
   and the set of variables assigned anywhere (x must not be). */
typedef struct { node_t decl, fdecl; const char *field; int bad, n; } fb_fact_t;
typedef struct { fb_fact_t *facts; size_t nfacts; node_t *assigned; size_t nassigned, cap; } fb_walk_t;

static int fb_ptr_cmp (const void *a, const void *b) {
  uintptr_t x = (uintptr_t) ((const fb_fact_t *) a)->decl, y = (uintptr_t) ((const fb_fact_t *) b)->decl;
  return x < y ? -1 : x > y;
}
static int fb_node_cmp (const void *a, const void *b) {
  uintptr_t x = (uintptr_t) *(const node_t *) a, y = (uintptr_t) *(const node_t *) b;
  return x < y ? -1 : x > y;
}
static fb_fact_t *fb_fact (fb_walk_t *w, node_t decl) {
  fb_fact_t key;
  if (decl == NULL || w->nfacts == 0) return NULL;
  key.decl = decl;
  return bsearch (&key, w->facts, w->nfacts, sizeof (fb_fact_t), fb_ptr_cmp);
}
static void fb_note_write (fb_fact_t *f, node_t rhs) {
  node_t fd;
  const char *fl;
  if (f == NULL || f->bad || ow_null_const_p (rhs)) return;
  if (!fb_field_of (rhs, &fd, &fl)) f->bad = 1;
  else if (f->fdecl == NULL) { f->fdecl = fd; f->field = fl; }
  else if (f->fdecl != fd || strcmp (f->field, fl) != 0) f->bad = 1;
  f->n++;
}
static void fb_walk (node_t n, fb_walk_t *w, MIR_alloc_t alloc) {
  if (n == NULL) return;
  if (n->code == N_SPEC_DECL) {
    fb_fact_t *f = fb_fact (w, n);
    if (f != NULL && decl_has_real_init_p (SPEC_DECL_INIT (n))) fb_note_write (f, SPEC_DECL_INIT (n));
  } else if (n->code == N_ASSIGN && NL_HEAD (n->u.ops) != NULL) {
    node_t l = NL_HEAD (n->u.ops);
    node_t ld = l->code == N_ID ? id_resolves_to_decl (l) : NULL;
    if (ld != NULL) {
      fb_note_write (fb_fact (w, ld), NL_EL (n->u.ops, 1));
      if (w->nassigned == w->cap) {
        size_t old = w->cap;
        w->cap = old == 0 ? 64 : 2 * old;
        w->assigned = w->assigned == NULL
                        ? MIR_malloc (alloc, w->cap * sizeof (node_t))
                        : MIR_realloc (alloc, w->assigned, old * sizeof (node_t),
                                       w->cap * sizeof (node_t));
      }
      w->assigned[w->nassigned++] = ld;
    }
  } else if (n->code == N_ADDR && NL_HEAD (n->u.ops) != NULL) {
    fb_fact_t *f = fb_fact (w, id_resolves_to_decl (NL_HEAD (n->u.ops)));
    if (f != NULL) f->bad = 1;
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) fb_walk (c, w, alloc);
}

static void compute_field_borrows (MIR_alloc_t alloc, node_t body, VARR (candidate_t) *cands) {
  candidate_t *a = VARR_ADDR (candidate_t, cands);
  size_t n = VARR_LENGTH (candidate_t, cands), k = 0;
  fb_walk_t w = {NULL, 0, NULL, 0, 0};
  if (n == 0) return;
  w.facts = MIR_malloc (alloc, n * sizeof (fb_fact_t));
  for (size_t i = 0; i < n; i++) {
    candidate_t *c = &a[i];
    if (c->holder_p || c->alias_root >= 0 || c->param_p || c->addr_taken_p || !c->da_only_p
        || c->decl == NULL || c->decl->code != N_SPEC_DECL || c->decl->attr == NULL)
      continue;
    struct type *t = ((decl_t) c->decl->attr)->decl_spec.type;
    if (t == NULL || t->mode != TM_PTR) continue;
    if (decl_has_real_init_p (SPEC_DECL_INIT (c->decl))) {
      node_t fd;
      const char *fl;
      if (!ow_null_const_p (SPEC_DECL_INIT (c->decl))
          && !fb_field_of (SPEC_DECL_INIT (c->decl), &fd, &fl))
        continue; /* cheap rejection before the body walk */
    }
    w.facts[k].decl = c->decl;
    w.facts[k].fdecl = NULL;
    w.facts[k].field = NULL;
    w.facts[k].bad = w.facts[k].n = 0;
    k++;
  }
  w.nfacts = k;
  if (k > 0) {
    qsort (w.facts, k, sizeof (fb_fact_t), fb_ptr_cmp);
    fb_walk (body, &w, alloc);
    if (w.nassigned > 0) qsort (w.assigned, w.nassigned, sizeof (node_t), fb_node_cmp);
    for (size_t i = 0; i < n; i++) {
      fb_fact_t *f = fb_fact (&w, a[i].decl);
      if (f == NULL || f->bad || f->fdecl == NULL || f->n == 0) continue;
      if (w.nassigned > 0
          && bsearch (&f->fdecl, w.assigned, w.nassigned, sizeof (node_t), fb_node_cmp) != NULL)
        continue; /* x reassigned */
      a[i].fb_decl = f->fdecl;
      a[i].fb_field = f->field;
    }
  }
  MIR_free (alloc, w.facts);
  if (w.assigned != NULL) MIR_free (alloc, w.assigned);
}

/* Does the body N (of a method) delete this.FIELD?  *DEF set when it does
   so outside any condition or loop, *MAYBE when only inside one.  Calls
   to other methods on `this` are followed DEPTH deep. */
static void fb_callee_deletes (node_t n, const char *field, int cond, int depth, int *def, int *maybe) {
  if (n == NULL) return;
  if (n->code == N_LAMBDA) return;
  if (n->code == N_DELETE) {
    node_t e = peel_casts (NL_EL (n->u.ops, 1));
    if (e != NULL && (e->code == N_FIELD || e->code == N_DEREF_FIELD) && this_id_p (NL_HEAD (e->u.ops))
        && field_name_of (e) != NULL && strcmp (field_name_of (e), field) == 0) {
      if (cond) *maybe = 1; else *def = 1;
    }
  } else if (n->code == N_CALL && depth > 0) {
    node_t callee = NL_HEAD (n->u.ops), args = NL_EL (n->u.ops, 1);
    node_t cd = callee_def_of (callee);
    if (callee != NULL && (callee->code == N_FIELD || callee->code == N_DEREF_FIELD)
        && args != NULL && args->code == N_LIST && this_id_p (NL_HEAD (args->u.ops))
        && cd != NULL && cd->code == N_FUNC_DEF)
      fb_callee_deletes (FUNC_DEF_BLOCK (cd), field, cond, depth - 1, def, maybe);
  }
  int c2 = cond || n->code == N_IF || n->code == N_WHILE || n->code == N_DO || n->code == N_FOR
           || n->code == N_FORIN || n->code == N_SWITCH || n->code == N_TRY || n->code == N_COND
           || n->code == N_ANDAND || n->code == N_OROR;
  if (!ownership_node_has_ops (n->code)) return;
  int first = 1;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) {
    /* an `if`'s condition runs unconditionally; its arms don't */
    int cc = n->code == N_IF && first ? cond : c2;
    if (n->code == N_IF && c == NL_EL (n->u.ops, 1)) cc = cond;
    fb_callee_deletes (c, field, cc, depth, def, maybe);
    first = 0;
  }
}

/* CALL ran: a method on x that deletes x.F (or `delete x.F`, via
   fb_on_delete) leaves each field borrow of x.F dangling. */
static void fb_release (flowctx_t *ctx, node_t xdecl, const char *field, int definite) {
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  for (size_t i = 0; i < VARR_LENGTH (candidate_t, ctx->cands); i++) {
    if (a[i].fb_decl != xdecl || strcmp (a[i].fb_field, field) != 0) continue;
    a[i].keeps_ptr_release_p = 1; /* a field borrow: released through its owner */
    if (a[i].state == OS_DETACHED)
      a[i].state = definite ? OS_RELEASED : OS_MAYBE_RELEASED;
    else if (a[i].state == OS_MAYBE_RELEASED && definite)
      a[i].state = OS_RELEASED;
  }
}


static void fb_on_call (flowctx_t *ctx, node_t call) {
  node_t callee = NL_HEAD (call->u.ops), args = NL_EL (call->u.ops, 1);
  node_t def = callee_def_of (callee);
  if (callee == NULL || (callee->code != N_FIELD && callee->code != N_DEREF_FIELD)
      || args == NULL || args->code != N_LIST || def == NULL || def->code != N_FUNC_DEF)
    return;
  node_t xd = holder_base_decl (NL_HEAD (args->u.ops));
  if (xd == NULL) return;
  candidate_t *a = VARR_ADDR (candidate_t, ctx->cands);
  for (size_t i = 0; i < VARR_LENGTH (candidate_t, ctx->cands); i++) {
    if (a[i].fb_decl != xd) continue;
    int d = 0, m = 0;
    fb_callee_deletes (FUNC_DEF_BLOCK (def), a[i].fb_field, 0, 3, &d, &m);
    if (d || m) fb_release (ctx, xd, a[i].fb_field, d);
  }
}

/* A write to a field borrow: `b = x.F` names a live object again. */
static void fb_on_write (flowctx_t *ctx, int idx, node_t rhs) {
  candidate_t *c = &VARR_ADDR (candidate_t, ctx->cands)[idx];
  if (c->fb_decl == NULL || rhs == NULL) return;
  c->state = ow_null_const_p (rhs) ? OS_UNOWNED : OS_DETACHED;
}

/* Set addr_taken_p on each candidate whose address (`&x`) N takes. */
/* Count the uses of PRM in N, and those of the form `*PRM = <param>`
   (*GOOD), noting the stored parameter in *SRC (-2: differing ones). */
static void out_store_scan (node_t n, node_t def, node_t prm, int *uses, int *good, int *src) {
  if (n == NULL) return;
  if (n->code == N_ID && id_resolves_to_decl (n) == prm) { (*uses)++; return; }
  if (n->code == N_ASSIGN) {
    node_t lhs = NL_HEAD (n->u.ops), in = lhs != NULL && lhs->code == N_DEREF ? peel_casts (NL_HEAD (lhs->u.ops)) : NULL;
    if (in != NULL && in->code == N_ID && id_resolves_to_decl (in) == prm) {
      node_t r = peel_casts (NL_EL (n->u.ops, 1)), q;
      int k = -1;
      if (r != NULL && r->code == N_ID)
        for (size_t i = 0; (q = param_at_pos (def, i)) != NULL; i++)
          if (q == id_resolves_to_decl (r) && q != prm) k = (int) i;
      (*uses)++;
      if (k >= 0) {
        (*good)++;
        *src = *src == -1 || *src == k ? k : -2;
      }
      out_store_scan (NL_EL (n->u.ops, 1), def, prm, uses, good, src);
      return;
    }
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) out_store_scan (c, def, prm, uses, good, src);
}

/* For DEF's parameter J (a `T **`) used only as `*J = K` with K another
   parameter, K's position; else -1: `put (&x, a)` is then `x = a`. */
static int ow_out_store_src (node_t def, size_t j) {
  node_t prm;
  int uses = 0, good = 0, src = -1;
  if (def == NULL || def->code != N_FUNC_DEF || (prm = param_at_pos (def, j)) == NULL
      || prm->code != N_SPEC_DECL || prm->attr == NULL)
    return -1;
  struct type *t = ((decl_t) prm->attr)->decl_spec.type;
  if (t == NULL || t->mode != TM_PTR || t->u.ptr_type == NULL || t->u.ptr_type->mode != TM_PTR)
    return -1;
  int found = 0;
  int cached = ow_pq_lookup (ow_out_store_tab, def, j, &found);
  if (found) return cached;
  out_store_scan (FUNC_DEF_BLOCK (def), def, prm, &uses, &good, &src);
  int r = uses > 0 && uses == good && src >= 0 ? src : -1;
  ow_pq_insert (ow_out_store_tab, def, j, r);
  return r;
}

/* Call CALL: for each argument `&x` in an out-store position, x's decl
   and the argument stored into it (via FN). */
static void for_out_stores (node_t call, out_store_fn fn, void *data) {
  node_t callee = NL_HEAD (call->u.ops), args = NL_EL (call->u.ops, 1);
  node_t def = callee_def_of (callee);
  size_t j = 0;
  if (def == NULL || args == NULL || args->code != N_LIST) return;
  for (node_t arg = NL_HEAD (args->u.ops); arg != NULL; arg = NL_NEXT (arg), j++) {
    node_t ad = peel_casts (arg);
    if (ad == NULL || ad->code != N_ADDR) continue;
    node_t x = peel_casts (NL_HEAD (ad->u.ops));
    if (x == NULL || x->code != N_ID) continue;
    int k = ow_out_store_src (def, j);
    if (k < 0) continue;
    node_t src = NL_EL (args->u.ops, k);
    if (src == NULL) continue;
    fn (id_resolves_to_decl (x), src, data);
  }
}

static void mark_out_written (node_t xdecl, node_t src_arg, void *data) {
  VARR (candidate_t) *cands = data;
  node_t r = peel_casts (src_arg);
  candidate_t *a = VARR_ADDR (candidate_t, cands);
  (void) r;
  for (size_t i = 0; i < VARR_LENGTH (candidate_t, cands); i++)
    if (a[i].decl == xdecl) a[i].out_written_p = 1;
}

/* Clear nonnull_p on a candidate assigned anything but `new`. */
static void mark_nullable_writes (node_t n, VARR (candidate_t) *cands) {
  if (n == NULL || !ownership_node_has_ops (n->code)) return;
  if (n->code == N_ASSIGN) {
    node_t target = id_resolves_to_decl (NL_HEAD (n->u.ops));
    node_t rhs = peel_casts (NL_EL (n->u.ops, 1));
    if (target != NULL && (rhs == NULL || rhs->code != N_NEW)) {
      candidate_t *a = VARR_ADDR (candidate_t, cands);
      for (size_t i = 0; i < VARR_LENGTH (candidate_t, cands); i++)
        if (a[i].decl == target) a[i].nonnull_p = 0;
    }
  }
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) mark_nullable_writes (c, cands);
}

static void mark_addr_taken (node_t n, VARR (candidate_t) *cands) {
  if (n == NULL) return;
  if (n->code == N_CALL) {
    /* `&x` given to an out-store parameter: a write to x, not an escape
       (unless x doesn't become an alias, see compute_alias_groups) */
    for_out_stores (n, mark_out_written, cands);
    node_t callee = NL_HEAD (n->u.ops), args = NL_EL (n->u.ops, 1);
    node_t def = callee_def_of (callee);
    size_t j = 0;
    mark_addr_taken (callee, cands);
    if (args != NULL && args->code == N_LIST)
      for (node_t arg = NL_HEAD (args->u.ops); arg != NULL; arg = NL_NEXT (arg), j++) {
        node_t ad = peel_casts (arg);
        if (ad != NULL && ad->code == N_ADDR && def != NULL && ow_out_store_src (def, j) >= 0
            && peel_casts (NL_HEAD (ad->u.ops)) != NULL
            && peel_casts (NL_HEAD (ad->u.ops))->code == N_ID)
          continue;
        mark_addr_taken (arg, cands);
      }
    return;
  }
  if (n->code == N_ADDR) {
    node_t target = id_resolves_to_decl (NL_HEAD (n->u.ops));
    if (target != NULL) {
      candidate_t *a = VARR_ADDR (candidate_t, cands);
      for (size_t i = 0; i < VARR_LENGTH (candidate_t, cands); i++)
        if (a[i].decl == target) a[i].addr_taken_p = 1;
    }
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) mark_addr_taken (c, cands);
}

/* TRUE when N contains a type-checked `new` expression.  (Bodies of
   generic methods nothing calls are never checked: their nodes carry no
   attributes, and the analysis must not walk them.) */
static int subtree_has_new_p (node_t n) {
  if (n == NULL) return FALSE;
  if (n->code == N_NEW) return n->attr != NULL;
  if (!ownership_node_has_ops (n->code)) return FALSE;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (subtree_has_new_p (c)) return TRUE;
  return FALSE;
}

/* Build the per-function CFG (shared by ownership analysis and FAM bounds). */
static void build_function_cfg (c2m_ctx_t c2m_ctx, node_t func_def, MIR_alloc_t alloc,
                                cfg_t *cfg, cfg_builder_t *builder) {
  VARR_CREATE (basic_block_t, cfg->blocks, alloc, 8);
  cfg->entry_bb = -1;
  cfg->exit_bb  = -1;
  builder->c2m_ctx = c2m_ctx;
  builder->cfg     = cfg;
  builder->curr_bb = -1;
  VARR_CREATE (int, builder->loop_continues, alloc, 4);
  VARR_CREATE (int, builder->loop_breaks,    alloc, 4);
  VARR_CREATE (int, builder->switch_heads,   alloc, 4);
  VARR_CREATE (int, builder->switch_dflts,   alloc, 4);
  VARR_CREATE (node_t, builder->label_stmts, alloc, 4);
  VARR_CREATE (int, builder->label_bbs,      alloc, 4);
  VARR_CREATE (node_t, builder->goto_targets, alloc, 4);
  VARR_CREATE (int, builder->goto_bbs,       alloc, 4);
  VARR_CREATE (int, builder->try_frames,     alloc, 6);
  VARR_CREATE (int, builder->try_handlers,   alloc, 4);
  VARR_CREATE (node_t, builder->try_handler_sels, alloc, 4);
  VARR_CREATE (node_t, builder->caught_throws, alloc, 4);
  VARR_CREATE (node_t, builder->block_exits, alloc, 4);
  VARR_CREATE (int, builder->defer_scopes, alloc, 8);
  VARR_CREATE (int, builder->break_defer_depth, alloc, 4);
  VARR_CREATE (int, builder->cont_defer_depth, alloc, 4);
  /* Entry first, then exit (so exit_bb id is stable for early returns). */
  cfg->entry_bb = bb_new (builder);
  cfg->exit_bb  = bb_new (builder);
  builder->curr_bb = cfg->entry_bb;
  cfg_build_node (builder, func_def);
  if (builder->curr_bb >= 0 && builder->curr_bb != cfg->exit_bb)
    bb_link (builder, builder->curr_bb, cfg->exit_bb, EDGE_FALL);
  cfg_link_gotos (builder);
  VARR_DESTROY (node_t, builder->label_stmts);
  VARR_DESTROY (int, builder->label_bbs);
  VARR_DESTROY (node_t, builder->goto_targets);
  VARR_DESTROY (int, builder->goto_bbs);
  VARR_DESTROY (int, builder->loop_continues);
  VARR_DESTROY (int, builder->loop_breaks);
  VARR_DESTROY (int, builder->switch_heads);
  VARR_DESTROY (int, builder->switch_dflts);
  VARR_DESTROY (int, builder->try_frames);
  VARR_DESTROY (int, builder->try_handlers);
  VARR_DESTROY (node_t, builder->try_handler_sels);
}

static void analyze_function (c2m_ctx_t c2m_ctx, node_t func_def) {
  /* c2m_ctx parameter named so the POS()/check_decl_pos() macros expand. */
  VARR (candidate_t) *cands;
  flowctx_t ctx;
  cfg_t cfg;
  cfg_builder_t builder;
  MIR_alloc_t alloc = c2m_alloc (c2m_ctx);
  int verbose_p = c2m_options != NULL && c2m_options->verbose_p;

  VARR_CREATE (candidate_t, cands, alloc, 8);
  /* Ownership acquire/IP candidates: walk the whole function def so a
     top-level `auto x = new T();` style binding is found.  Pure DA
     candidates (uninitialized local pointers) only come from the body
     block — that avoids treating parameter SPEC_DECLs / the synthetic
     `this` receiver as uninitialized locals. */
  collect_candidates (c2m_ctx, FUNC_DEF_BLOCK (func_def), cands);
  /* Seed param candidates so interprocedural summary inference can fire. */
  collect_param_candidates (c2m_ctx, func_def, cands);
  mark_addr_taken (FUNC_DEF_BLOCK (func_def), cands);
  mark_nullable_writes (FUNC_DEF_BLOCK (func_def), cands);
  compute_alias_groups (FUNC_DEF_BLOCK (func_def), cands);
  collect_holders (c2m_ctx, FUNC_DEF_BLOCK (func_def), cands);
  compute_field_borrows (alloc, FUNC_DEF_BLOCK (func_def), cands);
  ow_any_field_borrow_p = 0;
  for (size_t i = 0; i < VARR_LENGTH (candidate_t, cands); i++)
    if (VARR_ADDR (candidate_t, cands)[i].fb_decl != NULL) ow_any_field_borrow_p = 1;

  /* Cheap pre-filter: if no candidates at all and the function cannot
     possibly set returns_owned_inline_p via a direct return-acquire shape,
     install a trivial summary (returns_owned_p=0) and skip the expensive
     CFG build + dataflow.  This preserves correctness for wrappers because
     we still let the inline detection run when it might fire. */
  /* An unchecked generic template keeps parser markers in attr (2, -1),
     not a decl, and its body has no types: nothing to analyze. */
  int unchecked_p = func_def->attr != NULL
                    && (func_def->attr == (void *) ((intptr_t) -1)
                        || (uintptr_t) func_def->attr < 4096);
  if (unchecked_p
      || (VARR_LENGTH (candidate_t, cands) == 0 &&
      !func_might_return_owned_inline (func_def)
      /* a `new` that no binding holds (`show (new Box ())`,
         `new Q ().M ()`) is checked by the walk */
      && !subtree_has_new_p (FUNC_DEF_BLOCK (func_def)))) {
    /* No ownership state to track and no inline acquire return → trivial summary. */
    ow_last_trivial_p = 1;
    summary_install (c2m_ctx, func_def, 0, NULL, 0, NULL);
    VARR_DESTROY (candidate_t, cands);
    return;
  }
  /* Index non-holder candidates for O(1) cand_lookup during the dataflow. */
  HTAB_CREATE (ow_fidx_t, ctx.cand_tab, alloc, 64, ow_fidx_hash, ow_fidx_eq, NULL);
  VARR_CREATE (node_t, ctx.warn_once, alloc, 8);
  for (size_t i = 0; i < VARR_LENGTH (candidate_t, cands); i++) {
    ow_fidx_t el, res;
    if (VARR_ADDR (candidate_t, cands)[i].holder_p) continue;
    el.def = VARR_ADDR (candidate_t, cands)[i].decl;
    el.idx = i;
    /* HTAB_INSERT inserts its 3rd argument (EL) and writes back to RES. */
    if (el.def != NULL) HTAB_DO (ow_fidx_t, ctx.cand_tab, el, HTAB_INSERT, res);
  }

  /* Note: we used to early-exit when cands was empty, but the
     interprocedural summary pass needs to run on every function so that
     wrappers with no candidates (e.g. `Box* spawn(int v) { return new
     Box(v); }`) still get returns_owned_p recorded.  The pre-filter above
     restores most of that saving while still handling the wrapper case. */

  if (verbose_p) {
    pos_t fp = POS (func_def);
    fprintf (stderr,
             "  [ownership] analysing %s (%lu candidate%s)\n",
             fp.fname != NULL ? fp.fname : "?",
             (unsigned long) VARR_LENGTH (candidate_t, cands),
             VARR_LENGTH (candidate_t, cands) == 1 ? "" : "s");
  }

  /* ---- Build CFG ---- */
  build_function_cfg (c2m_ctx, func_def, alloc, &cfg, &builder);

  /* ---- Run analysis ---- */
  ctx.c2m_ctx   = c2m_ctx;
  ctx.func_def  = func_def;
  ctx.cands     = cands;
  ctx.dead_p    = 0;
  ctx.quiet_p   = 0;
  ctx.verbose_p = verbose_p;
  ctx.func_da_ignore_p = 0;
  if (func_def != NULL && func_def->attr != NULL
      && func_def->attr != (void *) ((intptr_t) -1) && (uintptr_t) func_def->attr >= 4096) {
    decl_t fdecl = (decl_t) func_def->attr;
    if (fdecl->da_ignore_p) ctx.func_da_ignore_p = 1;
  }
  ctx.returns_owned_inline_p   = 0;
  ctx.returns_release_fn_inline = NULL;
  ctx.body_has_goto_p = subtree_has_goto_p (FUNC_DEF_BLOCK (func_def));
  ctx.null_test_p = 0;
  ctx.caught_throws = builder.caught_throws;
  ctx.block_exits = builder.block_exits;

  if (verbose_p) cfg_dump (&cfg);
  cfg_dataflow (&ctx, &cfg);
  cfg_emit_diagnostics (&ctx, &cfg);

  if (verbose_p) {
    candidate_t *a = VARR_ADDR (candidate_t, cands);
    size_t n = VARR_LENGTH (candidate_t, cands);
    for (size_t i = 0; i < n; i++)
      fprintf (stderr, "  [ownership]   %-12s final state = %s%s\n",
               a[i].name, owstate_name (a[i].state),
               a[i].warned_p ? " (warned)" : "");
  }

  if (c2m_options != NULL && c2m_options->ownership_report_p && !ownership_silent_pass_p)
    emit_ownership_report (&ctx, func_def, cands);

  cfg_destroy (&cfg);
  VARR_DESTROY (node_t, builder.caught_throws);
  VARR_DESTROY (node_t, builder.block_exits);
  VARR_DESTROY (int, builder.defer_scopes);
  VARR_DESTROY (int, builder.break_defer_depth);
  VARR_DESTROY (int, builder.cont_defer_depth);
  VARR_DESTROY (node_t, ctx.warn_once);
  HTAB_DESTROY (ow_fidx_t, ctx.cand_tab);
  VARR_DESTROY (candidate_t, cands);
}

/* Tracked analysis wrapper.  Sets up dependency recording for the duration
   of one analyze_function run, caches the trivial verdict, and — during
   silent inference — queues dependents when this function's summary
   changed.  In the final (diagnostic) pass, a function whose last analysis
   was trivial is skipped outright: it built no CFG, can emit no
   diagnostics, and its summary is already stable (any callee-summary
   change would have re-queued it during the worklist drain, refreshing the
   verdict). */
static void ow_analyze_function (c2m_ctx_t c2m_ctx, node_t func_def) {
  size_t idx = ow_func_idx (func_def);
  size_t saved_idx;
  ow_funcinfo_t *fi;

  if (!ow_inference_p) {
    fi = &VARR_ADDR (ow_funcinfo_t, ow_funcs)[idx];
    if (fi->analyzed_p && fi->trivial_p) return;
  }
  saved_idx = ow_curr_idx;
  ow_curr_idx = idx;
  ow_last_install_changed_p = 0;
  ow_last_trivial_p = 0;
  analyze_function (c2m_ctx, func_def);
  ow_curr_idx = saved_idx;
  /* Re-fetch: the registry may have grown (and moved) during analysis. */
  fi = &VARR_ADDR (ow_funcinfo_t, ow_funcs)[idx];
  fi->analyzed_p = 1;
  fi->trivial_p = (unsigned char) ow_last_trivial_p;
  if (ow_inference_p && ow_last_install_changed_p) ow_enqueue_dependents (idx);
}

/* ────────────────────────────────────────────────────────────────────────
 * Trailing FAM (`T a[1]`) — live-bound recovery.
 *
 * Type-level flex_p / name-based sibling attach happens in check
 * (set_type_layout).  Here we refine from usage and from malloc size, and
 * stamp elide_oob_p when a constant index is proven in range.
 * ──────────────────────────────────────────────────────────────────────── */

typedef struct {
  node_t decl;
} ow_fam_alloc_t;
DEF_VARR (ow_fam_alloc_t);

static struct type *ow_ptr_struct_type (struct type *t);

static int ow_fam_decl_index (VARR (ow_fam_alloc_t) * allocs, node_t decl) {
  if (decl == NULL || allocs == NULL) return -1;
  for (size_t i = 0; i < VARR_LENGTH (ow_fam_alloc_t, allocs); i++)
    if (VARR_GET (ow_fam_alloc_t, allocs, i).decl == decl) return (int) i;
  return -1;
}

static void ow_fam_add_decl (VARR (ow_fam_alloc_t) * allocs, node_t decl, struct type *t) {
  ow_fam_alloc_t rec;
  if (ow_fam_decl_index (allocs, decl) >= 0) return;
  struct type *st = ow_ptr_struct_type (t);
  if (st == NULL || type_trailing_flex_member (st) == NULL) return;
  rec.decl = decl;
  VARR_PUSH (ow_fam_alloc_t, allocs, rec);
}


/* Constant byte count of malloc / calloc / realloc, or 0 if unknown. */
static int ow_call_const_alloc_size (node_t call, mir_ullong *sz_out) {
  node_t callee, args, a0, a1;
  const char *nm;
  mir_ullong x, y;

  if (call == NULL || call->code != N_CALL) return 0;
  callee = NL_HEAD (call->u.ops);
  args = callee != NULL ? NL_NEXT (callee) : NULL;
  if (callee == NULL || callee->code != N_ID || args == NULL || args->code != N_LIST)
    return 0;
  nm = callee->u.s.s;
  if (nm == NULL) return 0;
  a0 = NL_HEAD (args->u.ops);
  a1 = a0 != NULL ? NL_NEXT (a0) : NULL;
  if (strcmp (nm, "calloc") == 0) {
    if (!ow_const_ull (a0, &x) || !ow_const_ull (a1, &y)) return 0;
    *sz_out = x * y;
    return 1;
  }
  if (strcmp (nm, "malloc") == 0) return ow_const_ull (a0, sz_out);
  if (strcmp (nm, "realloc") == 0) return ow_const_ull (a1, sz_out);
  return 0;
}

static int ow_fam_nelem_from_bytes (c2m_ctx_t c2m_ctx, node_t fam_mem, mir_ullong bytes,
                                    mir_llong *n_out) {
  decl_t fd;
  struct arr_type *at;
  mir_size_t elsz;

  if (fam_mem == NULL || fam_mem->attr == NULL) return 0;
  fd = (decl_t) fam_mem->attr;
  if (fd->decl_spec.type == NULL) return 0;
  at = type_arr_info (fd->decl_spec.type);
  if (at == NULL || at->el_type == NULL) return 0;
  elsz = type_size (c2m_ctx, at->el_type);
  if (elsz == 0 || bytes < fd->offset) return 0;
  *n_out = (mir_llong) ((bytes - (mir_ullong) fd->offset) / elsz);
  return 1;
}

static struct type *ow_ptr_struct_type (struct type *t) {
  if (t == NULL) return NULL;
  if (t->mode == TM_PTR) t = t->u.ptr_type;
  if (t != NULL && (t->mode == TM_STRUCT || t->mode == TM_CLASS)) return t;
  return NULL;
}

static void ow_fam_try_attach_usage (node_t field_expr) {
  struct expr *e;
  node_t mem, fam;
  struct type *st, *mt;
  struct arr_type *at;
  int sc;

  if (field_expr == NULL
      || (field_expr->code != N_FIELD && field_expr->code != N_DEREF_FIELD))
    return;
  e = (struct expr *) field_expr->attr;
  if (e == NULL || e->u.lvalue_node == NULL || e->u.lvalue_node->code != N_MEMBER)
    return;
  mem = e->u.lvalue_node;
  if (mem->attr == NULL) return;
  mt = ((decl_t) mem->attr)->decl_spec.type;
  if (mt == NULL || !integer_type_p (mt)) return;
  {
    node_t obj = NL_HEAD (field_expr->u.ops);
    struct expr *oe;
    if (obj == NULL || obj->attr == NULL) return;
    oe = (struct expr *) obj->attr;
    st = ow_ptr_struct_type (oe->type);
  }
  if (st == NULL) return;
  fam = type_trailing_flex_member (st);
  if (fam == NULL || fam->attr == NULL) return;
  at = type_arr_info (((decl_t) fam->attr)->decl_spec.type);
  if (at == NULL || at->flex_bound_member != NULL) return;
  sc = fam_bound_name_score (member_decl_name (mem));
  if (sc >= 40) at->flex_bound_member = mem;
}

static void ow_fam_note_relop (node_t n) {
  node_t a, b;
  if (n == NULL) return;
  if (n->code != N_LT && n->code != N_LE && n->code != N_GT && n->code != N_GE)
    return;
  a = NL_HEAD (n->u.ops);
  b = a != NULL ? NL_NEXT (a) : NULL;
  ow_fam_try_attach_usage (a);
  ow_fam_try_attach_usage (b);
}

/* Flow-sensitive transfer of `p = malloc/calloc/realloc(...)` (or any other
   write to p, which makes p's element count unknown: -1). */
static void ow_fam_note_write (c2m_ctx_t c2m_ctx, node_t n, VARR (ow_fam_alloc_t) * allocs,
                               mir_llong *cur) {
  node_t lhs, rhs, decl, fam;
  struct expr *le;
  struct type *st;
  mir_ullong bytes;
  mir_llong nels = -1;
  int k;

  if (n == NULL) return;
  if (n->code == N_SPEC_DECL) {
    decl_t d = (decl_t) n->attr;
    decl = n;
    if (d == NULL || (k = ow_fam_decl_index (allocs, decl)) < 0) return;
    rhs = SPEC_DECL_INIT (n);
    st = d->decl_spec.type;
  } else if (n->code == N_ASSIGN) {
    lhs = NL_HEAD (n->u.ops);
    rhs = lhs != NULL ? NL_NEXT (lhs) : NULL;
    decl = id_resolves_to_decl (lhs);
    if ((k = ow_fam_decl_index (allocs, decl)) < 0) return;
    le = (struct expr *) lhs->attr;
    st = le != NULL ? le->type : NULL;
  } else {
    return;
  }
  cur[k] = -1;
  while (rhs != NULL && rhs->code == N_CAST) rhs = NL_EL (rhs->u.ops, 1);
  if (rhs == NULL || rhs->code != N_CALL) return;
  if (!ow_call_const_alloc_size (rhs, &bytes)) return;
  if ((st = ow_ptr_struct_type (st)) == NULL) return;
  fam = type_trailing_flex_member (st);
  if (fam == NULL) return;
  if (!ow_fam_nelem_from_bytes (c2m_ctx, fam, bytes, &nels)) return;
  cur[k] = nels;
}

static void ow_fam_collect (c2m_ctx_t c2m_ctx, node_t n, VARR (ow_fam_alloc_t) * allocs,
                            int *has_ind_p) {
  if (n == NULL) return;
  if (n->code == N_SPEC_DECL && n->attr != NULL) {
    ow_fam_add_decl (allocs, n, ((decl_t) n->attr)->decl_spec.type);
  } else if (n->code == N_ASSIGN) {
    node_t lhs = NL_HEAD (n->u.ops);
    struct expr *le = lhs != NULL ? (struct expr *) lhs->attr : NULL;
    if (le != NULL) ow_fam_add_decl (allocs, id_resolves_to_decl (lhs), le->type);
  } else if (n->code == N_IND && n->attr != NULL) {
    node_t arr = NL_HEAD (n->u.ops);
    struct expr *ae = arr != NULL ? (struct expr *) arr->attr : NULL;
    if (ae != NULL && type_flex_arr_p (ae->type)) *has_ind_p = 1;
  } else if (n->code == N_LT || n->code == N_LE || n->code == N_GT || n->code == N_GE) {
    ow_fam_note_relop (n);
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    ow_fam_collect (c2m_ctx, c, allocs, has_ind_p);
}

static void ow_fam_note_ind (c2m_ctx_t c2m_ctx, node_t n, VARR (ow_fam_alloc_t) * allocs,
                             const mir_llong *cur) {
  node_t arr, idx, abase, recv, d;
  struct expr *e, *ie, *ae;
  struct arr_type *ai;
  mir_llong nels, ival;

  if (n == NULL || n->code != N_IND || n->attr == NULL) return;
  e = (struct expr *) n->attr;
  if (e->type == NULL) return;
  arr = NL_HEAD (n->u.ops);
  idx = arr != NULL ? NL_NEXT (arr) : NULL;
  if (arr == NULL || idx == NULL || arr->attr == NULL || idx->attr == NULL) return;
  ae = (struct expr *) arr->attr;
  if (!type_flex_arr_p (ae->type)) return;
  ie = (struct expr *) idx->attr;
  ai = type_arr_info (ae->type);
  abase = arr;
  while (abase != NULL && abase->code == N_CAST) abase = NL_EL (abase->u.ops, 1);

  /* `a[0]` on a C89 `T a[1]` FAM is always inside the declared object. */
  if (ie->const_p && ie->c.i_val == 0 && ai != NULL && ai->size != NULL
      && ai->size->code != N_IGNORE && ai->size->attr != NULL) {
    struct expr *se = (struct expr *) ai->size->attr;
    if (se->const_p && se->c.i_val >= 1) {
      if (!ownership_silent_pass_p) e->elide_oob_p = 1;
      return;
    }
  }

  if (abase == NULL || abase->code != N_DEREF_FIELD) return;
  recv = NL_HEAD (abase->u.ops);
  d = id_resolves_to_decl (recv);
  int k = ow_fam_decl_index (allocs, d);
  if (k < 0) return;
  nels = cur[k];
  if (nels < 0 || !ie->const_p) return;
  ival = ie->c.i_val;
  if (ival >= 0 && ival < nels) {
    if (!ownership_silent_pass_p) e->elide_oob_p = 1;
  } else if (!ownership_silent_pass_p && (ival < 0 || ival >= nels)) {
    warning (c2m_ctx, POS (n),
             "index %lld is outside the allocated flexible array "
             "(%lld element%s)",
             (long long) ival, (long long) nels, nels == 1 ? "" : "s");
  }
}

/* Visit N_IND subscripts anywhere inside a block effect (`p->a[4] = 1;`,
   `return p->a[4];`, `f (p->a[4])`, ...). */
static void ow_fam_walk_inds (c2m_ctx_t c2m_ctx, node_t n, VARR (ow_fam_alloc_t) * allocs,
                              const mir_llong *cur) {
  if (n == NULL || !ownership_node_has_ops (n->code)) return;
  if (n->code == N_FUNC_DEF || n->code == N_LAMBDA) return;
  if (n->code == N_IND) ow_fam_note_ind (c2m_ctx, n, allocs, cur);
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    ow_fam_walk_inds (c2m_ctx, c, allocs, cur);
}

/* Flow-sensitive FAM bound recovery over the function CFG (§2.6): a bound
   holds at a subscript only when every path reaching it agrees on the same
   constant allocation size.  A conditionally executed larger or smaller
   malloc therefore never licenses an out-of-bounds elision. */
static void ow_fam_analyze_func (c2m_ctx_t c2m_ctx, node_t func_def) {
  VARR (ow_fam_alloc_t) *allocs;
  MIR_alloc_t alloc = c2m_alloc (c2m_ctx);
  int has_ind_p = 0;
  if (func_def == NULL || func_def->code != N_FUNC_DEF) return;
  VARR_CREATE (ow_fam_alloc_t, allocs, alloc, 4);
  ow_fam_collect (c2m_ctx, FUNC_DEF_DECLS (func_def), allocs, &has_ind_p);
  ow_fam_collect (c2m_ctx, FUNC_DEF_BLOCK (func_def), allocs, &has_ind_p);
  size_t nd = VARR_LENGTH (ow_fam_alloc_t, allocs);
  if (nd == 0 || !has_ind_p) {
    VARR_DESTROY (ow_fam_alloc_t, allocs);
    return;
  }

  cfg_t cfg;
  cfg_builder_t builder;
  build_function_cfg (c2m_ctx, func_def, alloc, &cfg, &builder);
  size_t nb = VARR_LENGTH (basic_block_t, cfg.blocks);
  basic_block_t *bbs = VARR_ADDR (basic_block_t, cfg.blocks);
  mir_llong **out = (mir_llong **) calloc (nb > 0 ? nb : 1, sizeof (mir_llong *));
  mir_llong *cur = (mir_llong *) malloc (nd * sizeof (mir_llong));
  for (size_t i = 0; i < nb; i++) {
    out[i] = (mir_llong *) malloc (nd * sizeof (mir_llong));
    for (size_t d = 0; d < nd; d++) out[i][d] = -1;
  }

  int changed = 1, passes = 64;
  while (changed && passes-- > 0) {
    changed = 0;
    for (size_t i = 0; i < nb; i++) {
      basic_block_t *bb = &bbs[i];
      size_t np = VARR_LENGTH (int, bb->preds);
      for (size_t d = 0; d < nd; d++) cur[d] = -1;
      for (size_t pi = 0; pi < np; pi++) {
        mir_llong *po = out[VARR_GET (int, bb->preds, pi)];
        if (pi == 0) memcpy (cur, po, nd * sizeof (mir_llong));
        else
          for (size_t d = 0; d < nd; d++)
            if (cur[d] != po[d]) cur[d] = -1;
      }
      for (size_t e = 0; e < VARR_LENGTH (node_t, bb->effects); e++) {
        node_t ef = VARR_GET (node_t, bb->effects, e);
        ow_fam_note_write (c2m_ctx, ef, allocs, cur);
        ow_fam_walk_inds (c2m_ctx, ef, allocs, cur);
      }
      if (memcmp (cur, out[i], nd * sizeof (mir_llong)) != 0) {
        memcpy (out[i], cur, nd * sizeof (mir_llong));
        changed = 1;
      }
    }
  }
  if (passes <= 0 && c2m_options != NULL && c2m_options->verbose_p)
    fprintf (stderr, "  [ownership] FAM dataflow hit pass cap\n");

  for (size_t i = 0; i < nb; i++) free (out[i]);
  free (out);
  free (cur);
  VARR_DESTROY (node_t, builder.caught_throws);
  VARR_DESTROY (node_t, builder.block_exits);
  VARR_DESTROY (int, builder.defer_scopes);
  VARR_DESTROY (int, builder.break_defer_depth);
  VARR_DESTROY (int, builder.cont_defer_depth);
  cfg_destroy (&cfg);
  VARR_DESTROY (ow_fam_alloc_t, allocs);
}

/* Recursively walk an AST subtree, accounting for any SPEC_DECLs the check
 * pass marked as auto-defer candidates, and kicking off the per-function
 * leak check at each N_FUNC_DEF.  When `verbose_p` is set, prints one line
 * per candidate.  Never mutates the AST. */
/* `x.Detach()` / `detach x` takes a String out of its scope's hands: the
   caller then owns one reference and must c2m_str_drop it.  Passed to a
   call or stored in a field, a global or through a pointer, it leaks: the
   callee or the holder takes a reference of its own, and nothing drops the
   detached one.  Only a local (released by hand) or a return wants it. */
/* `detach s` / `s.Detach ()` of a String or a dict: "String" / "dict",
   else NULL. */
static const char *detach_expr_p (node_t e) {
  while (e != NULL && e->code == N_CAST) e = NL_EL (e->u.ops, 1);
  if (e == NULL) return NULL;
  if (e->code == N_DETACH) { /* `detach new T` hands an object on: not a String */
    struct expr *de = e->attr;
    if (de == NULL || de->type == NULL) return NULL;
    return builtin_string_type_p (de->type) ? "String" : de->type->mode == TM_DICT ? "dict" : NULL;
  }
  if (e->code == N_CALL) {
    node_t f = NL_HEAD (e->u.ops);
    if (f != NULL && (f->code == N_FIELD || f->code == N_DEREF_FIELD)) {
      node_t m = NL_EL (f->u.ops, 1);
      return m != NULL && m->code == N_ID && strcmp (m->u.s.s, "Detach") == 0 ? "String" : NULL;
    }
  }
  return NULL;
}
static int local_var_lvalue_p (c2m_ctx_t c2m_ctx, node_t lv) {
  node_t def = id_resolves_to_decl (lv);
  decl_t d;
  if (def == NULL || def->code != N_SPEC_DECL || def->attr == NULL) return FALSE;
  d = (decl_t) def->attr;
  return d->scope != NULL && d->scope != top_scope && !d->decl_spec.static_p
         && !d->decl_spec.extern_p && !d->decl_spec.thread_local_p;
}
/* The parameter of FUNC_DEF that ID names, or NULL. */
static node_t param_named_by (node_t func_def, node_t id) {
  node_t def = id_resolves_to_decl (id), p;
  if (def == NULL) return NULL;
  for (size_t i = 0; (p = param_at_pos (func_def, i)) != NULL; i++)
    if (p == def) return p;
  return NULL;
}

typedef struct { node_t decl, src; int bad, writes; } copy_scan_t;

static void copy_scan (node_t n, copy_scan_t *sc_) {
  if (n == NULL || sc_->bad) return;
  node_t rhs = NULL;
  int hit = 0;
  if (n->code == N_SPEC_DECL && n == sc_->decl) {
    rhs = SPEC_DECL_INIT (n);
    hit = rhs != NULL && decl_has_real_init_p (rhs);
  } else if (n->code == N_ASSIGN && NL_HEAD (n->u.ops) != NULL
             && id_resolves_to_decl (NL_HEAD (n->u.ops)) == sc_->decl) {
    rhs = NL_EL (n->u.ops, 1);
    hit = 1;
  } else if (n->code == N_ADDR && NL_HEAD (n->u.ops) != NULL
             && id_resolves_to_decl (NL_HEAD (n->u.ops)) == sc_->decl) {
    sc_->bad = 1;
    return;
  } else if ((n->code == N_ADD_ASSIGN || n->code == N_SUB_ASSIGN || n->code == N_INC
              || n->code == N_DEC || n->code == N_POST_INC || n->code == N_POST_DEC)
             && NL_HEAD (n->u.ops) != NULL && id_resolves_to_decl (NL_HEAD (n->u.ops)) == sc_->decl) {
    sc_->bad = 1;
    return;
  }
  if (hit) {
    sc_->writes++;
    if (!ow_null_const_p (rhs)) {
      node_t r = peel_casts (rhs);
      node_t d = r != NULL && r->code == N_ID ? id_resolves_to_decl (r) : NULL;
      if (d == NULL || (sc_->src != NULL && sc_->src != d)) sc_->bad = 1;
      else sc_->src = d;
    }
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) copy_scan (c, sc_);
}

/* If the local DECL of FUNC_DEF only ever holds copies (casts aside) of one
   parameter, directly or through other such locals, that parameter. */
static node_t local_copy_of_param (node_t func_def, node_t decl, int depth) {
  node_t p;
  copy_scan_t sc_ = {decl, NULL, 0, 0};
  if (decl == NULL || depth <= 0) return NULL;
  for (size_t i = 0; (p = param_at_pos (func_def, i)) != NULL; i++)
    if (p == decl) return NULL; /* the parameter itself */
  if (decl->code == N_SPEC_DECL && decl_has_real_init_p (SPEC_DECL_INIT (decl))) {
    /* cheap rejection before the body scan: `T *p = new T`, `= f ()` */
    node_t r = peel_casts (SPEC_DECL_INIT (decl));
    if (!ow_null_const_p (SPEC_DECL_INIT (decl)) && (r == NULL || r->code != N_ID)) return NULL;
  }
  copy_scan (FUNC_DEF_BLOCK (func_def), &sc_);
  if (sc_.bad || sc_.src == NULL) return NULL;
  for (size_t i = 0; (p = param_at_pos (func_def, i)) != NULL; i++)
    if (p == sc_.src) return p;
  return local_copy_of_param (func_def, sc_.src, depth - 1);
}

static node_t detach_func_def; /* the function check_detach_stores walks */

static void check_detach_stores (c2m_ctx_t c2m_ctx, node_t n) {
  if (n == NULL || !ownership_node_has_ops (n->code)) return;
  if (n->code == N_IF) {
    /* A constant condition (`if (__owns (0))` in a non-owning specialization)
       has a dead arm: don't check code that can't run. */
    mir_ullong cv;
    if (ow_const_ull (NL_EL (n->u.ops, 1), &cv)) {
      check_detach_stores (c2m_ctx, NL_EL (n->u.ops, cv != 0 ? 2 : 3));
      return;
    }
  }
  if (n->code == N_DELETE && detach_func_def != NULL) {
    /* `delete p` of a parameter: the function must own it, which only its
       signature can say (`owned T *p`); a plain parameter is borrowed. */
    node_t e = NL_EL (n->u.ops, 1), prm;
    while (e != NULL && e->code == N_CAST) e = NL_EL (e->u.ops, 1);
    if (e != NULL && e->code == N_ID && strcmp (e->u.s.s, "this") != 0
        && strncmp (e->u.s.s, "__", 2) != 0 /* compiler thunks */
        && (prm = param_named_by (detach_func_def, e)) != NULL) {
      param_attr_t pa = classify_param_attr (prm);
      struct expr *pe = e->attr;
      if (pa != PA_TAKES && pa != PA_RELEASES && pe != NULL && pe->type != NULL
          && pe->type->mode == TM_PTR)
        error (c2m_ctx, POS (n),
               "`delete %s`: the parameter `%s` is borrowed, so this function doesn't own "
               "it\n  hint: declare it `owned` (`owned T *%s`) to take ownership; callers then "
               "write `move x`",
               e->u.s.s, e->u.s.s, e->u.s.s);
    } else if (e != NULL && e->code == N_ID
               && (prm = local_copy_of_param (detach_func_def, id_resolves_to_decl (e), 4)) != NULL) {
      /* `void *p = b; delete (Box *) p;`: the same, through a copy */
      param_attr_t pa = classify_param_attr (prm);
      decl_t pd = prm->attr != NULL ? (decl_t) prm->attr : NULL;
      const char *pn = ownership_spec_decl_name (prm);
      if (pa != PA_TAKES && pa != PA_RELEASES && pd != NULL && pd->decl_spec.type != NULL
          && pd->decl_spec.type->mode == TM_PTR && pn != NULL && strcmp (pn, "this") != 0)
        error (c2m_ctx, POS (n),
               "`delete %s`: `%s` is a copy of the parameter `%s`, which is borrowed, so this "
               "function doesn't own it\n  hint: declare it `owned` (`owned T *%s`) to take "
               "ownership; callers then write `move x`",
               e->u.s.s, e->u.s.s, pn, pn);
    }
  }
  const char *what;
  if (n->code == N_CALL) {
    node_t args = NL_EL (n->u.ops, 1);
    for (node_t a = args != NULL ? NL_HEAD (args->u.ops) : NULL; a != NULL; a = NL_NEXT (a))
      if ((what = detach_expr_p (a)) != NULL)
        warning (c2m_ctx, POS (a),
                 "a detached %s passed to a call is never released: the callee takes its own "
                 "reference\n  hint: pass the %s itself (drop `Detach()` / `detach`)",
                 what, what);
  } else if (n->code == N_ASSIGN && (what = detach_expr_p (NL_EL (n->u.ops, 1))) != NULL
             && !local_var_lvalue_p (c2m_ctx, NL_HEAD (n->u.ops))) {
    warning (c2m_ctx, POS (n),
             "a detached %s stored here is never released: a field, global or collection "
             "takes its own reference\n  hint: store the %s itself (drop `Detach()` / `detach`)",
             what, what);
  } else if (n->code == N_RETURN && (what = detach_expr_p (NL_EL (n->u.ops, 1))) != NULL) {
    warning (c2m_ctx, POS (n),
             "a detached %s returned is never released: a returned %s already passes "
             "to the caller\n  hint: return the %s itself (drop `Detach()` / `detach`)",
             what, what, what);
  }
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (c->code != N_FUNC_DEF) check_detach_stores (c2m_ctx, c);
}

static void ownership_walk (c2m_ctx_t c2m_ctx, node_t n, int *count, int verbose_p) {
  if (n == NULL) return;

  /* Function-level dataflow analysis: scoped to this FUNC_DEF's subtree so
     a candidate in `foo()` doesn't see a `free()` call in `bar()`.  We
     still continue recursion below so nested defs (class methods are
     hoisted to module top, but other future nesting patterns may appear)
     are visited and the auto-defer candidate count stays correct. */
  if (n->code == N_FUNC_DEF) {
    ow_analyze_function (c2m_ctx, n);
    ow_fam_analyze_func (c2m_ctx, n);
    /* Diagnostics-only, single-function syntactic check -- run once, on the
       final pass, same as every other diagnostic emitted from this walk. */
    if (!ownership_silent_pass_p) {
      check_unowned_pointer_collections (c2m_ctx, n);
      detach_func_def = n;
      check_detach_stores (c2m_ctx, FUNC_DEF_BLOCK (n));
      detach_func_def = NULL;
    }
  }

  if (n->code == N_SPEC_DECL) {
    decl_t d = (decl_t) n->attr;
    if (d != NULL && d->auto_defer_p) {
      (*count)++;
      if (verbose_p) {
        const char *name = ownership_spec_decl_name (n);
        pos_t p = POS (n);
        fprintf (stderr,
                 "  [ownership] auto-defer candidate: %s  (%s:%d)\n",
                 name != NULL ? name : "<anonymous>",
                 p.fname != NULL ? p.fname : "?",
                 p.lno);
      }
    }
  }

  /* Recurse only when the node's union actively holds an op list. */
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    ownership_walk (c2m_ctx, c, count, verbose_p);
}

/* Entry point: run the ownership analysis over an entire module's AST.
 *
 * Interprocedural iteration: one silent walk analyzes every function with
 * empty summaries (unannotated calls default to conservative escapes),
 * recording which callee summaries each analysis consulted.  Whenever a
 * summary changes, exactly the recorded dependents are pushed on a
 * worklist and re-analyzed — a call-graph fixpoint instead of the old
 * fixed-count whole-module re-walks.  Diagnostics are suppressed during
 * inference via `ownership_silent_pass_p`; a final walk with diagnostics
 * enabled replays the analysis under the stable summaries, skipping
 * functions whose cached verdict is trivial (no candidates, no inline
 * acquire-return — they can't emit anything).
 *
 * The drain is bounded by OWNERSHIP_MAX_PASSES * nfuncs as a termination
 * safety net; pathological mutual-recursion cases hit the cap and we
 * accept whatever summaries we have (as before).
 *
 * Returns the number of errors emitted (always 0 today — ownership pass
 * doesn't fail the compile yet). */
static int ownership_run (c2m_ctx_t c2m_ctx, node_t module) {
  int count = 0;
  int verbose_p = c2m_options != NULL && c2m_options->verbose_p;
  MIR_alloc_t alloc = c2m_alloc (c2m_ctx);

  if (verbose_p)
    fprintf (stderr, "  [ownership] pass: scanning AST for auto-defer candidates...\n");

  /* Reset per-TU ownership-report state so each compile starts fresh. */
  report_curr_class_name  = NULL;
  report_header_emitted_p = 0;

  /* Reset interprocedural state for this TU. */
  ow_alloc = alloc;
  ow_module = module;
  if (ow_alias_moves == NULL)
    VARR_CREATE (node_t, ow_alias_moves, alloc, 64);
  else
    VARR_TRUNC (node_t, ow_alias_moves, 0);
  if (func_summaries == NULL)
    VARR_CREATE (func_summary_t, func_summaries, alloc, 64);
  else
    VARR_TRUNC (func_summary_t, func_summaries, 0);
  if (ow_funcs == NULL) {
    VARR_CREATE (ow_funcinfo_t, ow_funcs, alloc, 128);
    VARR_CREATE (int, ow_worklist, alloc, 64);
    HTAB_CREATE (ow_fidx_t, ow_fidx_tab, alloc, 512, ow_fidx_hash, ow_fidx_eq, NULL);
    HTAB_CREATE (ow_fname_t, ow_fname_tab, alloc, 512, ow_fname_hash, ow_fname_eq, NULL);
    HTAB_CREATE (ow_param_query_t, ow_out_store_tab, alloc, 128, ow_pq_hash, ow_pq_eq, NULL);
    HTAB_CREATE (ow_param_query_t, ow_identity_tab, alloc, 128, ow_pq_hash, ow_pq_eq, NULL);
  } else {
    for (size_t i = 0; i < VARR_LENGTH (ow_funcinfo_t, ow_funcs); i++)
      VARR_DESTROY (int, VARR_ADDR (ow_funcinfo_t, ow_funcs)[i].dependents);
    VARR_TRUNC (ow_funcinfo_t, ow_funcs, 0);
    VARR_TRUNC (int, ow_worklist, 0);
    HTAB_CLEAR (ow_fidx_t, ow_fidx_tab);
    HTAB_CLEAR (ow_fname_t, ow_fname_tab);
    HTAB_CLEAR (ow_param_query_t, ow_out_store_tab);
    HTAB_CLEAR (ow_param_query_t, ow_identity_tab);
  }
  ow_collect_func_defs (module);
  ow_callee_memo_clear ();

  /* ---- Inference (silent): one full walk + call-graph worklist drain ---- */
  ownership_silent_pass_p = 1;
  ow_inference_p = 1;
  summaries_dirty_p = 0;
  summaries_pass_idx = 0;
  if (verbose_p) fprintf (stderr, "  [ownership] inference pass (silent)\n");
  {
    int local_count = 0;
    ownership_walk (c2m_ctx, module, &local_count, verbose_p);
    count = local_count;
  }
  {
    size_t nfuncs = VARR_LENGTH (ow_funcinfo_t, ow_funcs);
    size_t cap = (size_t) OWNERSHIP_MAX_PASSES * nfuncs + 16; /* termination safety net */
    size_t reanalyzed = 0;

    summaries_pass_idx = 1;
    while (VARR_LENGTH (int, ow_worklist) > 0 && reanalyzed < cap) {
      int idx = VARR_POP (int, ow_worklist);

      VARR_ADDR (ow_funcinfo_t, ow_funcs)[idx].on_worklist_p = 0;
      ow_analyze_function (c2m_ctx, VARR_GET (ow_funcinfo_t, ow_funcs, idx).func_def);
      reanalyzed++;
    }
    if (verbose_p)
      fprintf (stderr,
               "  [ownership] worklist drained: %lu targeted re-analyses (%lu functions)%s\n",
               (unsigned long) reanalyzed, (unsigned long) nfuncs,
               VARR_LENGTH (int, ow_worklist) > 0 ? " — hit safety cap" : "");
  }

  /* ---- Final pass: emit diagnostics with stable summaries.  Cached-trivial
     functions are skipped (see ow_analyze_function). ---- */
  ownership_silent_pass_p = 0;
  ow_inference_p = 0;
  summaries_pass_idx = OWNERSHIP_MAX_PASSES;
  if (verbose_p)
    fprintf (stderr, "  [ownership] final pass (diagnostics enabled)\n");
  int final_count = 0;
  ownership_walk (c2m_ctx, module, &final_count, verbose_p);
  count = final_count;

  if (verbose_p)
    fprintf (stderr,
             "  [ownership] pass: %d auto-defer candidate%s found, "
             "%zu function summar%s computed\n",
             count, count == 1 ? "" : "s",
             func_summaries == NULL ? 0 : VARR_LENGTH (func_summary_t, func_summaries),
             (func_summaries == NULL || VARR_LENGTH (func_summary_t, func_summaries) == 1)
               ? "y" : "ies");

  return 0;
}

/* ── -fno-ownership: the reduced pass ────────────────────────────────────
 * The analysis also decides things the generated code relies on:
 *   - the scope-exit `delete` of an `owned` local (auto_release_call);
 *   - which `move x` arguments leave x readable (an `owned` parameter);
 *   - flexible-array bounds (ow_fam_analyze_func).
 * This pass computes just those, silently: flexible arrays everywhere, the
 * move rule by a syntactic scan of the calls, and the full per-function
 * analysis only in functions that declare an `owned` local (in every
 * function under -fobject-guards, whose checks it places).  No inference
 * across functions (summaries stay empty: an `owned` C allocation passed to
 * a C function the body of which would show it borrows is then not
 * auto-freed), no diagnostics, no syntactic checks, no report.  Null checks
 * the analysis would have removed stay in. */

static int ow_has_owned_local_p (node_t n) {
  if (n == NULL) return FALSE;
  if (n->code == N_LAMBDA) return FALSE;
  if (n->code == N_SPEC_DECL && n->attr != NULL) {
    decl_t d = (decl_t) n->attr;
    if (d->owned_p && !d->unowned_p) return TRUE;
  }
  if (!ownership_node_has_ops (n->code)) return FALSE;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    if (ow_has_owned_local_p (c)) return TRUE;
  return FALSE;
}

/* `f (.., move x, ..)` with an `owned` parameter: x stays readable. */
static void ow_lite_note_moves (node_t n) {
  if (n == NULL) return;
  if (n->code == N_CALL && n->attr != NULL) {
    node_t callee = NL_HEAD (n->u.ops), args = NL_EL (n->u.ops, 1);
    node_t def = callee_def_of (callee);
    size_t pos = 0;
    if (def != NULL && args != NULL && args->code == N_LIST) {
      for (node_t a = NL_HEAD (args->u.ops); a != NULL; a = NL_NEXT (a), pos++)
        if (classify_param_attr (param_at_pos (def, pos)) == PA_TAKES) ow_note_alias_move (a);
    } else if (callee != NULL && callee->attr != NULL && args != NULL && args->code == N_LIST) {
      /* Indirect call `fp (move x)` through `void (*fp) (owned T *)`: read
         the `owned` attribute from the function-pointer type (§4). */
      struct type *t = ((struct expr *) callee->attr)->type;
      if (t != NULL && t->mode == TM_PTR) t = t->u.ptr_type;
      if (t != NULL && t->mode == TM_FUNC && t->u.func_type != NULL
          && t->u.func_type->param_list != NULL) {
        node_t pl = t->u.func_type->param_list;
        node_t p = pl->code == N_LIST ? NL_HEAD (pl->u.ops) : NULL;
        for (node_t a = NL_HEAD (args->u.ops); a != NULL && p != NULL; a = NL_NEXT (a), p = NL_NEXT (p))
          if (classify_param_attr (p) == PA_TAKES) ow_note_alias_move (a);
      }
    }
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) ow_lite_note_moves (c);
}

static void ow_lite_walk (c2m_ctx_t c2m_ctx, node_t n) {
  if (n == NULL) return;
  if (n->code == N_FUNC_DEF) {
    node_t body = FUNC_DEF_BLOCK (n);
    ow_lite_note_moves (body);
    /* -fobject-guards places its liveness checks where the analysis finds a
       maybe-freed object: with guards on, every function is analysed. */
    if (n->attr != NULL
        && ((c2m_options != NULL && c2m_options->object_guards_p) || ow_has_owned_local_p (body)))
      ow_analyze_function (c2m_ctx, n);
    ow_fam_analyze_func (c2m_ctx, n);
  }
  if (!ownership_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) ow_lite_walk (c2m_ctx, c);
}

static int ownership_run_lite (c2m_ctx_t c2m_ctx, node_t module) {
  MIR_alloc_t alloc = c2m_alloc (c2m_ctx);
  int saved_auto = 0, saved_report = 0;
  report_curr_class_name = NULL;
  report_header_emitted_p = 0;
  ow_alloc = alloc;
  ow_module = module;
  if (ow_alias_moves == NULL)
    VARR_CREATE (node_t, ow_alias_moves, alloc, 64);
  else
    VARR_TRUNC (node_t, ow_alias_moves, 0);
  if (func_summaries == NULL)
    VARR_CREATE (func_summary_t, func_summaries, alloc, 64);
  else
    VARR_TRUNC (func_summary_t, func_summaries, 0);
  if (ow_funcs == NULL) {
    VARR_CREATE (ow_funcinfo_t, ow_funcs, alloc, 128);
    VARR_CREATE (int, ow_worklist, alloc, 64);
    HTAB_CREATE (ow_fidx_t, ow_fidx_tab, alloc, 512, ow_fidx_hash, ow_fidx_eq, NULL);
    HTAB_CREATE (ow_fname_t, ow_fname_tab, alloc, 512, ow_fname_hash, ow_fname_eq, NULL);
    HTAB_CREATE (ow_param_query_t, ow_out_store_tab, alloc, 128, ow_pq_hash, ow_pq_eq, NULL);
    HTAB_CREATE (ow_param_query_t, ow_identity_tab, alloc, 128, ow_pq_hash, ow_pq_eq, NULL);
  } else {
    for (size_t i = 0; i < VARR_LENGTH (ow_funcinfo_t, ow_funcs); i++)
      VARR_DESTROY (int, VARR_ADDR (ow_funcinfo_t, ow_funcs)[i].dependents);
    VARR_TRUNC (ow_funcinfo_t, ow_funcs, 0);
    VARR_TRUNC (int, ow_worklist, 0);
    HTAB_CLEAR (ow_fidx_t, ow_fidx_tab);
    HTAB_CLEAR (ow_fname_t, ow_fname_tab);
    HTAB_CLEAR (ow_param_query_t, ow_out_store_tab);
    HTAB_CLEAR (ow_param_query_t, ow_identity_tab);
  }
  ow_collect_func_defs (module);
  ow_callee_memo_clear ();
  /* final-pass mode (so `owned` locals get their scope-exit delete), muted;
     -fauto-release needs the full analysis: off here */
  if (c2m_options != NULL) {
    saved_auto = c2m_options->auto_release_p;
    saved_report = c2m_options->ownership_report_p;
    c2m_options->auto_release_p = 0;
    c2m_options->ownership_report_p = 0;
  }
  ownership_silent_pass_p = 0;
  ow_inference_p = 0;
  summaries_pass_idx = OWNERSHIP_MAX_PASSES;
  ow_mute_p = 1;
  ow_lite_walk (c2m_ctx, module);
  ow_mute_p = 0;
  if (c2m_options != NULL) {
    c2m_options->auto_release_p = saved_auto;
    c2m_options->ownership_report_p = saved_report;
  }
  return 0;
}

#undef warning
#undef error
