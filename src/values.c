/* src/values.c — class value flow (OOP 6b).
 *
 * Single-TU build model, like ownership.c / midopt.c: `#include`d from
 * src/classyc.c, which runs values_run right after check (its errors stop
 * the compile the same way check's do).
 *
 * Per function, over the class-value locals and by-value class parameters:
 *
 *   Use after move.  A forward pass keeps the set of values that may have
 *   been moved (`move x`).  Reading one is an error until it is assigned
 *   again; a `move` in one arm of an `if` / `?:` / `&&` counts too.  (Not
 *   for List / Map / Set: a moved-from collection is a valid empty one.)
 *
 *   Last-use moves.  A backward liveness pass finds each `__copy (x)` that
 *   check inserted (`P b = a;`, `b = a;`, `keep = a;` ...) where x is never
 *   read afterwards, on any path, and x appears nowhere else in the
 *   statement.  That copy becomes a move (expr->last_use_p): gen copies
 *   the bytes and doesn't deep-copy or destroy anything.
 *
 *   Drop flags.  Every value something moves out of is decl->moved_p; gen
 *   gives it a flag so its scope-exit destructor runs only if it still
 *   holds a value (a moved-from Handle no longer runs ~Handle on zeros).
 *
 * Loops: the whole function is walked repeatedly, keeping a set per loop
 * head, until no set changes; then a final walk reports errors and marks
 * moves.  If 64 passes don't converge, the final walk is skipped too.
 * Functions with goto, user labels or try/catch are left alone
 * (moved_p is still set, so they get drop flags), and so are templates
 * (List<T> etc. move and __adopt by hand).
 */

#define VAL_MAX 256

typedef struct {
  uint64_t w[VAL_MAX / 64];
} vset_t;

static void vs_clear (vset_t *s) { memset (s, 0, sizeof (*s)); }
static void vs_add (vset_t *s, int i) { s->w[i >> 6] |= (uint64_t) 1 << (i & 63); }
static void vs_del (vset_t *s, int i) { s->w[i >> 6] &= ~((uint64_t) 1 << (i & 63)); }
static int vs_has (const vset_t *s, int i) { return (s->w[i >> 6] >> (i & 63)) & 1; }
static void vs_or (vset_t *d, const vset_t *s) {
  for (int k = 0; k < VAL_MAX / 64; k++) d->w[k] |= s->w[k];
}
static int vs_eq (const vset_t *a, const vset_t *b) { return memcmp (a, b, sizeof (*a)) == 0; }

/* Forward state: may-be-moved set, and whether this point is reachable. */
typedef struct {
  vset_t m;
  int reach;
} vfs_t;

static void vfs_join (vfs_t *d, const vfs_t *s) {
  if (!s->reach) return;
  if (!d->reach) {
    *d = *s;
    return;
  }
  vs_or (&d->m, &s->m);
}

typedef struct vloop {
  node_t node;
  vset_t live; /* backward: live at the loop head */
  vfs_t fwd;   /* forward: state at the loop head */
} vloop_t;

typedef struct vjump { /* innermost break / continue targets */
  vset_t brk_live, cont_live;
  vfs_t *brk_fwd, *cont_fwd;
  vfs_t *case_entry; /* switch: state at its case labels */
  int loop_p;
} vjump_t;

typedef struct vctx {
  c2m_ctx_t c2m_ctx;
  int n;
  decl_t decls[VAL_MAX];
  node_t decl_nodes[VAL_MAX];
  const char *names[VAL_MAX];
  pos_t move_pos[VAL_MAX];
  unsigned char excluded[VAL_MAX], reported[VAL_MAX], movable[VAL_MAX], excluded_reads[VAL_MAX];
  vloop_t *loops;
  int n_loops, cap_loops;
  int changed, final_p, bail;
  vjump_t *jump;
} vctx_t;

static vloop_t *v_loop (vctx_t *v, node_t n) {
  for (int i = 0; i < v->n_loops; i++)
    if (v->loops[i].node == n) return &v->loops[i];
  if (v->n_loops == v->cap_loops) {
    v->cap_loops = v->cap_loops == 0 ? 8 : 2 * v->cap_loops;
    v->loops = realloc (v->loops, v->cap_loops * sizeof (vloop_t));
  }
  memset (&v->loops[v->n_loops], 0, sizeof (vloop_t));
  v->loops[v->n_loops].node = n;
  return &v->loops[v->n_loops++];
}

/* Index of the tracked value N_ID ID names, or -1. */
static int v_index (vctx_t *v, node_t id) {
  struct expr *e;
  node_t dn;
  if (id == NULL || id->code != N_ID || (e = id->attr) == NULL) return -1;
  dn = e->u.lvalue_node;
  if (dn == NULL) return -1;
  for (int i = 0; i < v->n; i++)
    if (v->decl_nodes[i] == dn) return i;
  return -1;
}

static node_t v_strip (node_t n) {
  while (n != NULL && n->code == N_CAST) n = NL_EL (n->u.ops, 1);
  return n;
}

/* `__copy (x)`: the call's argument when this is one, else NULL. */
static node_t v_copy_arg (node_t n) {
  node_t f, args;
  if (n == NULL || n->code != N_CALL || n->attr == NULL) return NULL;
  f = NL_HEAD (n->u.ops);
  if (f == NULL || f->code != N_ID || strcmp (f->u.s.s, "__copy") != 0
      || !((struct expr *) n->attr)->builtin_call_p)
    return NULL;
  args = NL_NEXT (f);
  return args != NULL ? NL_HEAD (args->u.ops) : NULL;
}

/* ── setup: which values, which are excluded ── */

static void v_add_decl (vctx_t *v, node_t dn, decl_t d) {
  node_t declr, id;
  if (v->n >= VAL_MAX || d == NULL || d->decl_spec.type == NULL) return;
  if (!class_value_type_p (d->decl_spec.type) || d->decl_spec.static_p) return;
  declr = SPEC_DECL_DECL (dn);
  id = declr != NULL && declr->code == N_DECL ? DECL_ID (declr) : NULL;
  if (id == NULL || id->code != N_ID) return;
  if (strncmp (id->u.s.s, "__", 2) == 0) return; /* the compiler's own temporaries */
  d->value_idx = v->n + 1;
  v->decls[v->n] = d;
  v->decl_nodes[v->n] = dn;
  v->names[v->n] = id->u.s.s;
  /* a parameter that still shares the caller's value can't be moved */
  v->movable[v->n] = !d->param_value_p || d->param_copy_p;
  /* a moved-from List / Map / Set is a valid empty collection: reading it
     is fine (README "Lists, maps, sets") */
  v->excluded_reads[v->n] = class_is_move_only_collection_p (v->c2m_ctx, d->decl_spec.type);
  v->n++;
}

/* Collect locals; mark exclusions (address escapes, used in a defer or a
   lambda) and moved_p; note goto / labels / try (bail). */
static void v_scan (vctx_t *v, node_t n, node_t parent, int in_defer) {
  c2m_ctx_t c2m_ctx = v->c2m_ctx;
  if (n == NULL) return;
  switch (n->code) {
  case N_FUNC_DEF:
  case N_CLASS:
  case N_STRUCT:
  case N_UNION: return;
  case N_GOTO:
  case N_LABEL:
  case N_TRY: v->bail = TRUE; break;
  case N_SPEC_DECL:
    if (n->attr != NULL && ((decl_t) n->attr)->scope != NULL && ((decl_t) n->attr)->scope != top_scope)
      v_add_decl (v, n, n->attr);
    v_scan (v, SPEC_DECL_INIT (n), n, in_defer);
    return;
  case N_ID: {
    int i = v_index (v, n);
    if (i >= 0 && in_defer) v->excluded[i] = TRUE;
    return;
  }
  case N_ADDR: {
    node_t x = v_strip (NL_HEAD (n->u.ops));
    int i;
    while (x != NULL && (x->code == N_FIELD || x->code == N_IND)) x = v_strip (NL_HEAD (x->u.ops));
    i = v_index (v, x);
    /* An address check made for one call (the `this` of `x.Method ()`, a
       Func field store) is only borrowed; any &x the program wrote may be
       kept (`poke (&x)` can store it), and so may a method bound into a
       Func (`Func<...> f = x.Method`). */
    if (i >= 0 && !(n->attr != NULL && ((struct expr *) n->attr)->borrow_p))
      v->excluded[i] = TRUE;
    break;
  }
  case N_MOVE: {
    int i = v_index (v, v_strip (NL_HEAD (n->u.ops)));
    if (i >= 0) v->decls[i]->moved_p = TRUE;
    break;
  }
  case N_DEFER: in_defer = TRUE; break;
  case N_LAMBDA: in_defer = TRUE; break;
  default: break;
  }
  if (!midopt_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) v_scan (v, c, n, in_defer);
}

/* ── expressions ── */

/* Tracked values read in expression N (any position but a plain
   assignment's target); COUNT[i] counts the occurrences. */
static void v_uses (vctx_t *v, node_t n, vset_t *u, int *count) {
  if (n == NULL) return;
  switch (n->code) {
  case N_ID: {
    int i = v_index (v, n);
    if (i >= 0) {
      vs_add (u, i);
      if (count != NULL) count[i]++;
    }
    return;
  }
  case N_FIELD:
  case N_DEREF_FIELD: v_uses (v, NL_HEAD (n->u.ops), u, count); return;
  case N_CAST: v_uses (v, NL_EL (n->u.ops, 1), u, count); return;
  case N_SIZEOF:
  case N_ALIGNOF:
  case N_EXPR_SIZEOF:
  case N_FUNC_DEF:
  case N_CLASS:
  case N_LAMBDA: return;
  case N_ASSIGN: {
    node_t l = v_strip (NL_HEAD (n->u.ops));
    if (v_index (v, l) < 0) v_uses (v, l, u, count);
    v_uses (v, NL_NEXT (NL_HEAD (n->u.ops)), u, count);
    return;
  }
  default: break;
  }
  if (!midopt_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) v_uses (v, c, u, count);
}

static void v_fwd_stmt (vctx_t *v, node_t n, vfs_t *s);

/* Forward through expression N: report reads of moved values, record moves
   and re-assignments. */
static void v_fwd_expr (vctx_t *v, node_t n, vfs_t *s) {
  c2m_ctx_t c2m_ctx = v->c2m_ctx;
  if (n == NULL) return;
  switch (n->code) {
  case N_ID: {
    int i = v_index (v, n);
    if (i >= 0 && s->reach && vs_has (&s->m, i) && v->final_p && !v->reported[i]
        && !v->excluded[i] && !v->excluded_reads[i]) {
      v->reported[i] = TRUE;
      error (c2m_ctx, POS (n),
             "%s is used after `move %s` (line %d) took its value; assign it a new value first",
             v->names[i], v->names[i], v->move_pos[i].lno);
    }
    return;
  }
  case N_MOVE: {
    node_t x = v_strip (NL_HEAD (n->u.ops));
    int i = v_index (v, x);
    if (i >= 0 && s->reach && vs_has (&s->m, i) && v->final_p && !v->reported[i]
        && !v->excluded[i] && !v->excluded_reads[i] && v->move_pos[i].lno == POS (n).lno
        && v->move_pos[i].ln_pos == POS (n).ln_pos) {
      v->reported[i] = TRUE; /* the same move, on the loop's next pass */
      error (c2m_ctx, POS (n),
             "`move %s` runs again on the next pass of the loop, after %s lost its value; "
             "assign %s a new value in the loop, or leave the loop after the move",
             v->names[i], v->names[i], v->names[i]);
    }
    v_fwd_expr (v, NL_HEAD (n->u.ops), s);
    if (i >= 0 && s->reach) {
      if (v->move_pos[i].lno == 0) v->move_pos[i] = POS (n);
      vs_add (&s->m, i);
    }
    return;
  }
  case N_ASSIGN: {
    node_t l = v_strip (NL_HEAD (n->u.ops));
    int i = v_index (v, l);
    v_fwd_expr (v, NL_NEXT (NL_HEAD (n->u.ops)), s);
    if (i >= 0)
      vs_del (&s->m, i); /* holds a value again */
    else
      v_fwd_expr (v, NL_HEAD (n->u.ops), s);
    return;
  }
  case N_COND: {
    node_t c = NL_HEAD (n->u.ops), a = NL_NEXT (c), b = NL_NEXT (a);
    vfs_t s2;
    v_fwd_expr (v, c, s);
    s2 = *s;
    v_fwd_expr (v, a, s);
    v_fwd_expr (v, b, &s2);
    vfs_join (s, &s2);
    return;
  }
  case N_ANDAND:
  case N_OROR:
  case N_COALESCE: {
    node_t a = NL_HEAD (n->u.ops);
    vfs_t s2;
    v_fwd_expr (v, a, s);
    s2 = *s;
    v_fwd_expr (v, NL_NEXT (a), &s2);
    vfs_join (s, &s2);
    return;
  }
  case N_STMTEXPR:
    for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) v_fwd_stmt (v, c, s);
    return;
  case N_FIELD:
  case N_DEREF_FIELD: v_fwd_expr (v, NL_HEAD (n->u.ops), s); return;
  case N_CAST: v_fwd_expr (v, NL_EL (n->u.ops, 1), s); return;
  case N_SIZEOF:
  case N_ALIGNOF:
  case N_EXPR_SIZEOF:
  case N_FUNC_DEF:
  case N_CLASS:
  case N_LAMBDA: return;
  default: break;
  }
  if (!midopt_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) v_fwd_expr (v, c, s);
}

/* Final walk: copies in full expression E whose source is dead afterwards
   (not in LIVE_AFTER, not elsewhere in E) become moves.  Not inside a
   statement expression (it may loop). */
static void v_mark_moves (vctx_t *v, node_t n, const vset_t *live_after, const int *count) {
  node_t x;
  int i;
  if (n == NULL || n->code == N_STMTEXPR || n->code == N_LAMBDA || n->code == N_FUNC_DEF) return;
  if ((x = v_copy_arg (n)) != NULL && (i = v_index (v, v_strip (x))) >= 0 && v->movable[i]
      && !v->excluded[i] && !vs_has (live_after, i) && count[i] == 1) {
    ((struct expr *) n->attr)->last_use_p = TRUE;
    v->decls[i]->moved_p = TRUE;
    return;
  }
  if (!midopt_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c))
    v_mark_moves (v, c, live_after, count);
}

/* Backward through full expression E (a statement's): LIVE goes from
   after E to before it.  DEF, when >= 0, is the value E (re)initializes. */
static void v_bwd_full (vctx_t *v, node_t e, vset_t *live, int def) {
  vset_t u;
  int count[VAL_MAX];
  node_t t = v_strip (e);
  vs_clear (&u);
  memset (count, 0, sizeof (int) * (v->n > 0 ? v->n : 1));
  v_uses (v, e, &u, count);
  if (v->final_p) v_mark_moves (v, e, live, count);
  if (def < 0 && t != NULL && t->code == N_ASSIGN) def = v_index (v, v_strip (NL_HEAD (t->u.ops)));
  if (def >= 0 && !vs_has (&u, def)) vs_del (live, def);
  vs_or (live, &u);
}

/* ── statements ── */

static int v_case_labels_p (vctx_t *v, node_t labels) {
  int any = FALSE;
  if (labels == NULL || labels->code != N_LIST) return FALSE;
  for (node_t l = NL_HEAD (labels->u.ops); l != NULL; l = NL_NEXT (l)) {
    if (l->code == N_CASE || l->code == N_DEFAULT) any = TRUE;
    if (l->code == N_LABEL) v->bail = TRUE;
  }
  return any;
}

static node_t v_labels (node_t n) {
  switch (n->code) {
  case N_EXPR: case N_IF: case N_SWITCH: case N_WHILE: case N_DO: case N_FOR:
  case N_RETURN: case N_BREAK: case N_CONTINUE: case N_BLOCK: case N_FORIN:
    return NL_HEAD (n->u.ops);
  default: return NULL;
  }
}

static void v_fwd_loop (vctx_t *v, node_t n, vfs_t *s, node_t init, node_t cond, node_t iter,
                        node_t body, int do_p, int zero_trip_p) {
  vloop_t *lp;
  vfs_t brk, cont, head;
  vjump_t j, *saved = v->jump;

  if (init != NULL) {
    if (init->code == N_SPEC_DECL || init->code == N_LIST) v_fwd_stmt (v, init, s);
    else v_fwd_expr (v, init, s);
  }
  lp = v_loop (v, n);
  head = lp->fwd;
  vfs_join (&head, s);
  brk.reach = cont.reach = FALSE;
  vs_clear (&brk.m);
  vs_clear (&cont.m);
  memset (&j, 0, sizeof (j));
  j.brk_fwd = &brk;
  j.cont_fwd = &cont;
  j.loop_p = TRUE;
  *s = head;
  if (!do_p && cond != NULL) {
    v_fwd_expr (v, cond, s);
    vfs_join (&brk, s); /* condition false */
  }
  if (zero_trip_p) vfs_join (&brk, s);
  v->jump = &j;
  v_fwd_stmt (v, body, s);
  v->jump = saved;
  vfs_join (s, &cont);
  if (iter != NULL) v_fwd_expr (v, iter, s);
  if (do_p && cond != NULL) {
    v_fwd_expr (v, cond, s);
    vfs_join (&brk, s);
  }
  vfs_join (&head, s); /* back edge */
  if (!vs_eq (&head.m, &lp->fwd.m) || head.reach != lp->fwd.reach) {
    lp = v_loop (v, n); /* (realloc) */
    lp->fwd = head;
    v->changed = TRUE;
  }
  *s = brk;
}

static void v_fwd_stmt (vctx_t *v, node_t n, vfs_t *s) {
  node_t labels;
  if (n == NULL || n->code == N_IGNORE) return;
  labels = v_labels (n);
  /* a case label is also entered straight from its switch */
  if (v_case_labels_p (v, labels) && v->jump != NULL && v->jump->case_entry != NULL)
    vfs_join (s, v->jump->case_entry);
  switch (n->code) {
  case N_LIST:
    for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) v_fwd_stmt (v, c, s);
    break;
  case N_BLOCK: v_fwd_stmt (v, NL_EL (n->u.ops, 1), s); break;
  case N_SPEC_DECL: {
    decl_t d = n->attr;
    v_fwd_expr (v, SPEC_DECL_INIT (n), s);
    if (d != NULL && d->value_idx > 0 && v->decls[d->value_idx - 1] == d)
      vs_del (&s->m, d->value_idx - 1);
    break;
  }
  case N_OWNED:
  case N_UNOWNED: v_fwd_stmt (v, NL_HEAD (n->u.ops), s); break;
  case N_EXPR: v_fwd_expr (v, NL_EL (n->u.ops, 1), s); break;
  case N_IF: {
    node_t c = NL_EL (n->u.ops, 1), t = NL_NEXT (c), e = NL_NEXT (t);
    vfs_t s2;
    v_fwd_expr (v, c, s);
    s2 = *s;
    v_fwd_stmt (v, t, s);
    v_fwd_stmt (v, e, &s2);
    vfs_join (s, &s2);
    break;
  }
  case N_WHILE:
    v_fwd_loop (v, n, s, NULL, NL_EL (n->u.ops, 1), NULL, NL_EL (n->u.ops, 2), FALSE, FALSE);
    break;
  case N_DO:
    v_fwd_loop (v, n, s, NULL, NL_EL (n->u.ops, 2), NULL, NL_EL (n->u.ops, 1), TRUE, FALSE);
    break;
  case N_FOR: {
    node_t init = NL_EL (n->u.ops, 1), cond = NL_NEXT (init), iter = NL_NEXT (cond);
    v_fwd_loop (v, n, s, init, cond != NULL && cond->code != N_IGNORE ? cond : NULL,
                iter, NL_NEXT (iter), FALSE, FALSE);
    break;
  }
  case N_FORIN: /* labels, var_id, val_id, collection, body; may run zero times */
    v_fwd_expr (v, NL_EL (n->u.ops, 3), s);
    v_fwd_loop (v, n, s, NULL, NULL, NULL, NL_EL (n->u.ops, 4), FALSE, TRUE);
    break;
  case N_SWITCH: {
    vfs_t entry, brk;
    vjump_t j, *saved = v->jump;
    v_fwd_expr (v, NL_EL (n->u.ops, 1), s);
    entry = *s;
    brk.reach = FALSE;
    vs_clear (&brk.m);
    memset (&j, 0, sizeof (j));
    j.brk_fwd = &brk;
    j.cont_fwd = saved != NULL ? saved->cont_fwd : NULL;
    j.case_entry = &entry;
    v->jump = &j;
    s->reach = FALSE;
    v_fwd_stmt (v, NL_EL (n->u.ops, 2), s);
    v->jump = saved;
    vfs_join (s, &brk);
    vfs_join (s, &entry); /* no matching case */
    break;
  }
  case N_RETURN:
    v_fwd_expr (v, NL_EL (n->u.ops, 1), s);
    s->reach = FALSE;
    break;
  case N_THROW: s->reach = FALSE; break;
  case N_BREAK:
    if (v->jump != NULL && v->jump->brk_fwd != NULL) vfs_join (v->jump->brk_fwd, s);
    s->reach = FALSE;
    break;
  case N_CONTINUE: {
    vjump_t *j = v->jump;
    if (j != NULL && j->cont_fwd != NULL) vfs_join (j->cont_fwd, s);
    s->reach = FALSE;
    break;
  }
  default: break; /* defer, delete, ... */
  }
}

static void v_bwd_stmt (vctx_t *v, node_t n, vset_t *live);

static void v_bwd_loop (vctx_t *v, node_t n, vset_t *live, node_t init, node_t cond,
                        node_t iter, node_t body, int do_p) {
  vloop_t *lp = v_loop (v, n);
  vset_t exit = *live, head = lp->live, after_body, cu;
  vjump_t j, *saved = v->jump;

  /* head: live where the loop starts over (before the condition, or before
     the body of a do / for-in) */
  memset (&j, 0, sizeof (j));
  j.brk_live = exit;
  j.loop_p = TRUE;
  vs_clear (&cu);
  if (cond != NULL) v_uses (v, cond, &cu, NULL);
  if (do_p) {
    /* body, then cond, then back to the body */
    after_body = head;
    vs_or (&after_body, &exit);
    vs_or (&after_body, &cu);
    j.cont_live = after_body;
  } else {
    after_body = head;
    if (iter != NULL) v_uses (v, iter, &after_body, NULL);
    j.cont_live = after_body;
  }
  v->jump = &j;
  v_bwd_stmt (v, body, &after_body);
  v->jump = saved;
  if (!do_p) {
    vs_or (&after_body, &exit); /* condition false / zero iterations */
    vs_or (&after_body, &cu);
  }
  lp = v_loop (v, n);
  if (!vs_eq (&after_body, &lp->live)) {
    vs_or (&lp->live, &after_body);
    v->changed = TRUE;
  }
  *live = lp->live;
  if (init != NULL) {
    if (init->code == N_SPEC_DECL || init->code == N_LIST) v_bwd_stmt (v, init, live);
    else v_bwd_full (v, init, live, -1);
  }
}

static void v_bwd_stmt (vctx_t *v, node_t n, vset_t *live) {
  if (n == NULL || n->code == N_IGNORE) return;
  switch (n->code) {
  case N_LIST:
    for (node_t c = NL_TAIL (n->u.ops); c != NULL; c = NL_PREV (c)) v_bwd_stmt (v, c, live);
    break;
  case N_BLOCK: v_bwd_stmt (v, NL_EL (n->u.ops, 1), live); break;
  case N_SPEC_DECL: {
    decl_t d = n->attr;
    int def = d != NULL && d->value_idx > 0 && v->decls[d->value_idx - 1] == d ? d->value_idx - 1 : -1;
    node_t init = SPEC_DECL_INIT (n);
    if (init != NULL && init->code != N_IGNORE) v_bwd_full (v, init, live, def);
    else if (def >= 0) vs_del (live, def);
    break;
  }
  case N_OWNED:
  case N_UNOWNED: v_bwd_stmt (v, NL_HEAD (n->u.ops), live); break;
  case N_EXPR: v_bwd_full (v, NL_EL (n->u.ops, 1), live, -1); break;
  case N_IF: {
    node_t c = NL_EL (n->u.ops, 1), t = NL_NEXT (c), e = NL_NEXT (t);
    vset_t l2 = *live;
    v_bwd_stmt (v, t, live);
    v_bwd_stmt (v, e, &l2);
    vs_or (live, &l2);
    v_uses (v, c, live, NULL);
    break;
  }
  case N_WHILE:
    v_bwd_loop (v, n, live, NULL, NL_EL (n->u.ops, 1), NULL, NL_EL (n->u.ops, 2), FALSE);
    break;
  case N_DO:
    v_bwd_loop (v, n, live, NULL, NL_EL (n->u.ops, 2), NULL, NL_EL (n->u.ops, 1), TRUE);
    break;
  case N_FOR: {
    node_t init = NL_EL (n->u.ops, 1), cond = NL_NEXT (init), iter = NL_NEXT (cond);
    v_bwd_loop (v, n, live, init, cond != NULL && cond->code != N_IGNORE ? cond : NULL, iter,
                NL_NEXT (iter), FALSE);
    break;
  }
  case N_FORIN:
    v_bwd_loop (v, n, live, NULL, NULL, NULL, NL_EL (n->u.ops, 4), FALSE);
    v_uses (v, NL_EL (n->u.ops, 3), live, NULL);
    break;
  case N_SWITCH: {
    vjump_t j, *saved = v->jump;
    vset_t exit = *live, all;
    node_t body = NL_EL (n->u.ops, 2);
    memset (&j, 0, sizeof (j));
    j.brk_live = exit;
    if (saved != NULL) j.cont_live = saved->cont_live;
    v->jump = &j;
    v_bwd_stmt (v, body, live);
    v->jump = saved;
    /* a case label can be entered from the switch: everything the body
       reads counts as live there (conservative) */
    vs_clear (&all);
    v_uses (v, body, &all, NULL);
    vs_or (live, &all);
    vs_or (live, &exit);
    v_uses (v, NL_EL (n->u.ops, 1), live, NULL);
    break;
  }
  case N_RETURN: {
    vset_t none;
    vs_clear (&none);
    *live = none;
    v_bwd_full (v, NL_EL (n->u.ops, 1), live, -1);
    break;
  }
  case N_THROW:
    vs_clear (live);
    v_uses (v, NL_EL (n->u.ops, 1), live, NULL);
    break;
  case N_BREAK:
    if (v->jump != NULL) *live = v->jump->brk_live;
    break;
  case N_CONTINUE: {
    vjump_t *j = v->jump;
    if (j != NULL) *live = j->cont_live;
    break;
  }
  default: { /* defer, delete, ...: whatever they read stays live */
    vset_t u;
    vs_clear (&u);
    v_uses (v, n, &u, NULL);
    vs_or (live, &u);
    break;
  }
  }
}

/* ── -Wcopy (OOP 6c) ── */

/* What copying a T duplicates: its Strings and Func environments,
   counted through by-value class fields. */
static void v_copy_cost (c2m_ctx_t c2m_ctx, struct type *t, int *strs, int *funcs, int depth) {
  decl_t md;
  struct type *mt;
  if (!class_value_type_p (t) || depth > 16) return;
  FOR_CLASS_FIELDS (t, m, md, mt) {
    if (builtin_string_type_p (mt)) (*strs)++;
    else if (func_class_type_p (mt)) (*funcs)++;
    else if (mt->mode == TM_CLASS) v_copy_cost (c2m_ctx, mt, strs, funcs, depth + 1);
  }
}

static const char *v_cost_text (c2m_ctx_t c2m_ctx, struct type *t, char *buf, size_t n) {
  int strs = 0, funcs = 0;
  v_copy_cost (c2m_ctx, t, &strs, &funcs, 0);
  if (funcs == 0)
    snprintf (buf, n, "%d String%s", strs, strs == 1 ? "" : "s");
  else if (strs == 0)
    snprintf (buf, n, "%d closure%s", funcs, funcs == 1 ? "" : "s");
  else
    snprintf (buf, n, "%d String%s, %d closure%s", strs, strs == 1 ? "" : "s", funcs,
              funcs == 1 ? "" : "s");
  return buf;
}

/* The declaration of ID when it is a local of automatic storage the pass
   doesn't track (a for-in variable), else NULL. */
static decl_t v_untracked_local (c2m_ctx_t c2m_ctx, node_t id) {
  struct expr *e = id->attr;
  decl_t d;
  if (e == NULL || e->u.lvalue_node == NULL || (d = e->u.lvalue_node->attr) == NULL) return NULL;
  if (d->scope == NULL || d->scope == top_scope || d->decl_spec.static_p
      || d->decl_spec.extern_p || strncmp (id->u.s.s, "__", 2) == 0)
    return NULL;
  return d;
}

/* Report every deep copy left in N (a function's body). */
static void v_warn_copies (vctx_t *v, node_t n, int analyzed) {
  c2m_ctx_t c2m_ctx = v->c2m_ctx;
  node_t x;
  if (n == NULL || n->code == N_FUNC_DEF || n->code == N_CLASS || n->code == N_LAMBDA) return;
  if ((x = v_copy_arg (n)) != NULL && !((struct expr *) n->attr)->last_use_p) {
    struct type *t = ((struct expr *) n->attr)->type;
    node_t sx = v_strip (x);
    int i = v_index (v, sx);
    char cost[64];
    const char *tn = type_reflection_name (c2m_ctx, t, TRUE);
    v_cost_text (c2m_ctx, t, cost, sizeof (cost));
    if (i >= 0 && !v->movable[i])
      warning (c2m_ctx, POS (n),
               "copies %s (a %s: %s): a parameter shares the caller's value, so it can't be moved",
               v->names[i], tn, cost);
    else if (i >= 0 && v->excluded[i])
      warning (c2m_ctx, POS (n),
               "copies %s (a %s: %s): its address is taken or it is used in a defer / lambda, "
               "so the compiler doesn't move it; write `move %s` if it isn't needed afterwards",
               v->names[i], tn, cost, v->names[i]);
    else if (i >= 0 && analyzed > 0)
      warning (c2m_ctx, POS (n),
               "copies %s (a %s: %s): it is used again afterwards; write `move %s` if it doesn't need "
               "its value then",
               v->names[i], tn, cost, v->names[i]);
    else if (i >= 0 && analyzed < 0)
      warning (c2m_ctx, POS (n),
               "copies %s (a %s: %s): last-use analysis did not converge, so the compiler doesn't "
               "move it; write `move %s` if it isn't needed afterwards",
               v->names[i], tn, cost, v->names[i]);
    else if (i >= 0)
      warning (c2m_ctx, POS (n),
               "copies %s (a %s: %s): in a function with goto, labels or try the compiler doesn't "
               "look for last uses; write `move %s` if it isn't needed afterwards",
               v->names[i], tn, cost, v->names[i]);
    else if (sx->code == N_ID && v_untracked_local (c2m_ctx, sx) != NULL)
      warning (c2m_ctx, POS (n),
               "copies %s (a %s: %s): the compiler only moves plain locals and parameters; "
               "write `move %s` if it isn't needed afterwards",
               sx->u.s.s, tn, cost, sx->u.s.s);
    else if (sx->code == N_COMPOUND_LITERAL)
      warning (c2m_ctx, POS (n),
               "copies a %s (%s) out of a `(T) { ... }` literal; the compiler doesn't move "
               "out of literals yet",
               tn, cost);
    else
      warning (c2m_ctx, POS (n), "copies a %s (%s) out of %s; it keeps its own value", tn, cost,
               sx->code == N_ID     ? "a global or static"
               : sx->code == N_COND ? "a ?: that may pick a variable"
                                    : "a field or element");
  }
  if (!midopt_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) v_warn_copies (v, c, analyzed);
}

static void v_warn_param_copies (vctx_t *v) {
  c2m_ctx_t c2m_ctx = v->c2m_ctx;
  static const char *const why[] = {
    [PCW_ASSIGN] = "the function assigns to it (or to one of its fields)",
    [PCW_ADDR] = "the function takes its address",
    [PCW_METHOD] = "the function calls a method on it, which may change it",
    [PCW_MOVE] = "the function moves it, and it isn't the function's to give",
  };
  char cost[64];
  for (int i = 0; i < v->n; i++) {
    decl_t d = v->decls[i];
    if (!d->param_value_p || !d->borrowed_p || !d->param_copy_p || d->ctor_call == NULL) continue;
    warning (c2m_ctx, POS (d->ctor_call), "parameter %s is copied on entry (a %s: %s): %s; %s",
             v->names[i], type_reflection_name (c2m_ctx, d->decl_spec.type, TRUE),
             v_cost_text (c2m_ctx, d->decl_spec.type, cost, sizeof (cost)), why[d->param_copy_why],
             d->param_copy_why == PCW_METHOD
               ? "take a pointer parameter to avoid the copy"
               : "take a pointer to change the caller's value, or copy only what you need");
  }
}

/* ── driver ── */

static int v_generic_func_p (node_t f) {
  const char *nm = midopt_func_name (f);
  decl_t d = f->attr;
  struct func_type *ft;
  if (nm != NULL && strstr (nm, "__generic_") != NULL) return TRUE;
  if (d == NULL || d->decl_spec.type == NULL || d->decl_spec.type->mode != TM_FUNC) return FALSE;
  ft = d->decl_spec.type->u.func_type;
  if (ft->class_scope != NULL && ft->class_scope->code == N_CLASS) {
    node_t cid = TAG_ID (ft->class_scope);
    if (cid != NULL && cid->code == N_ID && strncmp (cid->u.s.s, "__generic_", 10) == 0)
      return TRUE;
  }
  return FALSE;
}

static void v_func (c2m_ctx_t c2m_ctx, node_t f) {
  vctx_t *v;
  decl_t fd = f->attr;
  struct type *ft = fd->decl_spec.type;
  node_t body = FUNC_DEF_BLOCK (f);
  int generic_p = v_generic_func_p (f);
  int analyzed = FALSE;

  if (body == NULL || ft == NULL || ft->mode != TM_FUNC) return;
  v = calloc (1, sizeof (vctx_t));
  v->c2m_ctx = c2m_ctx;
  if (ft->u.func_type->param_list != NULL)
    for (node_t p = NL_HEAD (ft->u.func_type->param_list->u.ops); p != NULL; p = NL_NEXT (p))
      if (p->code == N_SPEC_DECL && p->attr != NULL && ((decl_t) p->attr)->param_value_p)
        v_add_decl (v, p, p->attr);
  v_scan (v, NL_EL (body->u.ops, 1), body, FALSE);
  if (v->n > 0 && !v->bail && !generic_p) {
    int converged = FALSE;
    for (int pass = 0; pass < 64; pass++) {
      vfs_t s;
      vset_t live;
      v->changed = FALSE;
      v->final_p = FALSE;
      memset (&s, 0, sizeof (s));
      s.reach = TRUE;
      v->jump = NULL;
      v_fwd_stmt (v, body, &s);
      vs_clear (&live);
      v->jump = NULL;
      v_bwd_stmt (v, body, &live);
      if (!v->changed) {
        converged = TRUE;
        break;
      }
    }
    if (converged) {
      vfs_t s;
      vset_t live;
      v->final_p = TRUE;
      analyzed = TRUE;
      memset (&s, 0, sizeof (s));
      s.reach = TRUE;
      v->jump = NULL;
      v_fwd_stmt (v, body, &s);
      vs_clear (&live);
      v->jump = NULL;
      v_bwd_stmt (v, body, &live);
    } else {
      analyzed = -1;
    }
  }
  if (c2m_options->warn_copy_p && !generic_p) {
    v_warn_copies (v, NL_EL (body->u.ops, 1), analyzed);
    v_warn_param_copies (v);
  }
  for (int i = 0; i < v->n; i++) v->decls[i]->value_idx = 0;
  free (v->loops);
  free (v);
}

static void v_find_funcs (c2m_ctx_t c2m_ctx, node_t n) {
  if (n == NULL) return;
  if (n->code == N_FUNC_DEF && midopt_decl_ready_p (n) && ((decl_t) n->attr)->value_idx == 0) {
    v_func (c2m_ctx, n);
    ((decl_t) n->attr)->value_idx = -1; /* done (a shared node can be reached twice) */
  }
  if (!midopt_node_has_ops (n->code)) return;
  for (node_t c = NL_HEAD (n->u.ops); c != NULL; c = NL_NEXT (c)) v_find_funcs (c2m_ctx, c);
}

static void values_run (c2m_ctx_t c2m_ctx, node_t module) { v_find_funcs (c2m_ctx, module); }
