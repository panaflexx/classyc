/* cyfiber-arena.h — per-fiber String and object arenas.
 *
 * Include after cstring.h, cobjarena.h and cyfiber.h in the host translation
 * unit that owns the String runtime (the JIT driver, jitrunner, the AOT
 * runtime).  It installs cyfiber's arena hook at load time.
 *
 * Both arenas are per-thread stacks: a scope takes a mark and releases back
 * to it on exit.  Fibers on one worker interleave, so a fiber that parks
 * inside a scope would release the Strings and objects another fiber
 * tracked above its mark.  The hook gives every fiber its own registries:
 * they are swapped into the thread-locals while the fiber runs, and a
 * finished fiber's leftovers are swept as a thread's are at exit.
 */
#ifndef CLASSYC_CYFIBER_ARENA_H
#define CLASSYC_CYFIBER_ARENA_H

#include <stdlib.h>

typedef struct {
  void **sreg;
  size_t slen, scap;
  c2m__obj_entry *oreg;
  size_t olen, ocap;
} cy__fiber_arena;

static void cy__fiber_arena_xchg (cy__fiber_arena *a) {
  void **sreg = c2m__str_registry;
  size_t slen = c2m__str_reg_len, scap = c2m__str_reg_cap;
  c2m__obj_entry *oreg = c2m__obj_registry;
  size_t olen = c2m__obj_reg_len, ocap = c2m__obj_reg_cap;
  c2m__str_registry = a->sreg;
  c2m__str_reg_len = a->slen;
  c2m__str_reg_cap = a->scap;
  c2m__obj_registry = a->oreg;
  c2m__obj_reg_len = a->olen;
  c2m__obj_reg_cap = a->ocap;
  a->sreg = sreg;
  a->slen = slen;
  a->scap = scap;
  a->oreg = oreg;
  a->olen = olen;
  a->ocap = ocap;
}

/* OP 0: the fiber resumes (its arenas in, the thread's saved); 1: it
   yielded (swap back); 2: it finished (sweep its arenas, swap back, free). */
static void cy__fiber_arena_hook (void **state, int op) {
  cy__fiber_arena *a = (cy__fiber_arena *) *state;
  if (a == NULL) {
    if (op != 0) return;
    a = (cy__fiber_arena *) calloc (1, sizeof (cy__fiber_arena));
    if (a == NULL) return; /* the fiber shares the thread's arenas */
    *state = a;
  }
  if (op == 2) {
    c2m_obj_cleanup (); /* objects first: a destructor may release Strings */
    c2m_str_cleanup ();
  }
  cy__fiber_arena_xchg (a);
  if (op == 2) {
    free (a);
    *state = NULL;
  }
}

#if defined(__GNUC__) || defined(__clang__)
static void cy__fiber_rc_drop (void *p) { c2m_str_coll_drop ((const char *) p); }
#if !defined(__APPLE__)
__attribute__ ((constructor (101)))
#else
__attribute__ ((constructor))
#endif
static void cy__fiber_arena_install (void) {
  cy_fiber_set_arena_hook (cy__fiber_arena_hook);
  cy_fiber_set_rc_drop (cy__fiber_rc_drop);
}
#endif

#endif /* CLASSYC_CYFIBER_ARENA_H */
