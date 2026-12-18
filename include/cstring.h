/* Copyright 2025 Roger Davenport */
/* MIT Licensed */

/* ============================================================================
 * cstring.h — UTF-8 aware, bounds-safe, NULL-tolerant String runtime for c2mir.
 *
 * These functions back the built-in `String` method syntax understood by the
 * c2mir compiler:
 *

  *     String s   = "Hello, this is a test";
  *     String sub = s.Substr(0, 5);     ->  c2m_str_substr
  *     size_t len = s.Length();         ->  c2m_str_length
  *     int pos    = s.IndexOf("this");  ->  c2m_str_index_of   (or -1)
  *     s = s.Replace(pos, 4, "that");   ->  c2m_str_replace      (positional)
  *     s = s.Replace("this", "that");   ->  c2m_str_replace_all  (search-and-replace)
  *     if (s == null || s.Empty()) ...  ->  c2m_str_empty / NULL compare
  *     String up  = s.Upper();          ->  c2m_str_upper
  *     String low = s.Lower();          ->  c2m_str_lower
  *
  * Static (type) methods:
  *     String s = String.copy(raw, len);  ->  c2m_str_copy
  *
  * A `String` value is represented as a NUL-terminated, heap-owned UTF-8 byte
  * buffer (a `char *`).  All offsets/lengths exposed to the user are measured in
  * Unicode code points (not bytes), so the methods behave correctly on multibyte
  * text.  Every routine is:
  *
  *   - NULL-safe   : a NULL String behaves like the empty string.
  *   - bounds-safe : positions/lengths are clamped; no out-of-range reads.
  *   - allocating  : functions that return a new String malloc a fresh buffer
  *                   (never aliasing their input) and never return NULL for a
  *                   successful-but-empty result.
  *
  * These are deliberately self-contained (no <string.h> str* dependency) so the
  * UTF-8 semantics are explicit and auditable.
  * ========================================================================== */

#ifndef C2M_CSTRING_H
#define C2M_CSTRING_H

#ifndef C2M_STR_API
#define C2M_STR_API static
#endif

#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdio.h>
#include <stdarg.h>

/* pthread is used only to sweep a thread's registry at thread exit (TSD
   destructor).  Define C2M_STR_NO_PTHREAD to opt out (thread-exit leftovers
   then leak; atexit still sweeps the main thread). */
#ifndef C2M_STR_NO_PTHREAD
#include <pthread.h>
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* ============================================================================
 * Allocation tracking / lifetime management
 * ----------------------------------------------------------------------------
 * Methods that return a fresh String (substr/replace, and the empty-string
 * helper) allocate heap memory.  Until the language gains explicit ownership
 * (e.g. a `new` keyword distinguishing heap `String *new` from stack
 * `stackString`), we track every runtime allocation in a registry so it can be
 * reclaimed deterministically instead of leaking:
 *
 *   - c2m_str_cleanup()       frees everything; auto-registered with atexit() on
 *                             the first allocation, so a program is leak-free at
 *                             normal exit with zero user effort.
 *   - c2m_str_checkpoint()    returns an opaque mark of the current allocation
 *                             count.
 *   - c2m_str_release_to(m)   frees every String allocated since mark m.
 *
 * The checkpoint/release pair is the hook a future `new`/scope model can use:
 * the compiler can emit `mark = c2m_str_checkpoint()` at the start of a scope
 * and `c2m_str_release_to(mark)` when a *stack* String goes out of scope, while
 * heap (`new`) Strings are kept alive by re-registering them above the mark (or
 * by routing them through an allocator that does not track).  For now the
 * default behavior (atexit cleanup) is always safe; scope release is opt-in.
 *
 * NOTE: the registry is PER-THREAD (C11 _Thread_local).  The positional
 * checkpoint/release model is inherently single-threaded, so each OS thread
 * owns an independent registry stack and all operations are race-free by
 * construction (no locks).  Reference counts are atomic, so a String may be
 * shared by threads (a collection read takes its own reference); to hand one
 * across, c2m_str_detach it on thread A and c2m_str_drop it on thread B when
 * done.  Main-thread leftovers are swept at exit via
 * atexit(); spawned-thread leftovers are swept by a pthread TSD destructor
 * at thread exit.
 * ========================================================================== */

C2M_STR_API _Thread_local void **c2m__str_registry = NULL;
C2M_STR_API _Thread_local size_t c2m__str_reg_len = 0;
C2M_STR_API _Thread_local size_t c2m__str_reg_cap = 0;
C2M_STR_API int c2m__str_atexit_registered = 0;

/* ── Reference counts ──────────────────────────────────────────────────────
   Every String has an 8-byte header {magic, count} just before its bytes: a
   runtime String is malloc'd with one, and a String literal is emitted by the
   compiler as static data with one (count C2M__STR_IMMORTAL, never freed).
   A `char *` becomes a String only by a copy (c2m_str_from), so a String is
   never foreign memory and its header is found by arithmetic, not by looking
   at the bytes before it.  An arena entry, a collection slot, an object
   field, a global and a collection read each hold one reference.  Build with
   C2M_STR_CHECK to verify the magic on every use (it aborts on a String that
   has none: a char * that reached a String without the copy). */
#define C2M__STR_MAGIC 0x5c2a7e11u
#define C2M__STR_IMMORTAL 0xffffffffu
/* A dict node (include/dict.h) has the same header with this magic: the
   registry, own / drop and the collection helpers hold dict handles too, and
   the last unref frees the node through c2m__str_dict_free (set by dict.h). */
#define C2M__DICT_MAGIC 0xd1c7a110u
/* A closure environment: a String block whose words at the offsets listed in
   its handle table are counted handles (dicts) it holds a reference to. */
#define C2M__ENV_MAGIC 0xe1c105edu
/* An Event's handler block: entries {fn, target, env size, env bytes}. */
#define C2M__EVT_MAGIC 0xe7e47b1cu
typedef struct { unsigned int magic, rc; } c2m__str_hdr_t;
C2M_STR_API void (*c2m__str_dict_free) (void *) = NULL;
C2M_STR_API c2m__str_hdr_t *c2m__str_hdr (const void *s) {
  c2m__str_hdr_t *h;
  if (s == NULL) return NULL;
  h = (c2m__str_hdr_t *) s - 1;
#ifdef C2M_STR_CHECK
  if (((unsigned long) s & 7) != 0
      || (h->magic != C2M__STR_MAGIC && h->magic != C2M__DICT_MAGIC && h->magic != C2M__ENV_MAGIC
          && h->magic != C2M__EVT_MAGIC)) {
    fprintf (stderr, "ClassyC: String %p has no header (a char * that became a String "
             "without a copy?)\n", s);
    abort ();
  }
#endif
  return h;
}
/* (rc is read atomically too: another thread may be counting the same
   String.  A count that ever reached C2M__STR_IMMORTAL -- 4G references --
   stays there: the String then lives on, a leak rather than a free while
   still referenced.) */
C2M_STR_API void c2m__str_ref (const void *s) {
  c2m__str_hdr_t *h = c2m__str_hdr (s);
  if (h != NULL && __atomic_load_n (&h->rc, __ATOMIC_RELAXED) != C2M__STR_IMMORTAL)
    __atomic_fetch_add (&h->rc, 1, __ATOMIC_RELAXED);
}
/* Heap Strings (and String-headed blocks) alive: CY_MEM_STATS (cyexc.h). */
C2M_STR_API size_t c2m__str_live = 0;
/* `new` objects alive (and runtime-made ones `delete` frees, such as the
   List<String> Split returns): cy_safe_alloc / cy_safe_free count them. */
C2M_STR_API size_t c2m__obj_live = 0;
/* CY_MEM_STATS=2: also remember each live String and `new` object (an
   open-addressing map from the pointer to where it was made, spin-locked) so
   the exit report can list the ones still alive. */
C2M_STR_API int c2m__mem_trace = 0;
C2M_STR_API int c2m__mem_on = 0; /* CY_MEM_STATS set: keep the live counts */
typedef struct { void *p, *where; } c2m__mt_ent;
static c2m__mt_ent *c2m__mt_tab;
static size_t c2m__mt_cap, c2m__mt_n;
static char c2m__mt_lock;
#define C2M__MT_GONE ((void *) 1)
/* Returns, for a removal, whether P was in the map. */
static int c2m__mt_put (void *p, void *where, int add) {
  size_t i, mask;
  int found = 0;
  while (__atomic_test_and_set (&c2m__mt_lock, __ATOMIC_ACQUIRE)) ;
  if (add && (c2m__mt_n + 1) * 2 > c2m__mt_cap) {
    size_t ncap = c2m__mt_cap == 0 ? 1024 : c2m__mt_cap * 2, k;
    c2m__mt_ent *nt = (c2m__mt_ent *) calloc (ncap, sizeof (c2m__mt_ent));
    if (nt != NULL) {
      for (k = 0; k < c2m__mt_cap; k++)
        if (c2m__mt_tab[k].p != NULL && c2m__mt_tab[k].p != C2M__MT_GONE) {
          i = ((uintptr_t) c2m__mt_tab[k].p >> 4) & (ncap - 1);
          while (nt[i].p != NULL) i = (i + 1) & (ncap - 1);
          nt[i] = c2m__mt_tab[k];
        }
      free (c2m__mt_tab);
      c2m__mt_tab = nt;
      c2m__mt_cap = ncap;
    }
  }
  if (c2m__mt_cap != 0) {
    mask = c2m__mt_cap - 1;
    i = ((uintptr_t) p >> 4) & mask;
    if (add) {
      while (c2m__mt_tab[i].p != NULL && c2m__mt_tab[i].p != C2M__MT_GONE) i = (i + 1) & mask;
      c2m__mt_tab[i].p = p;
      c2m__mt_tab[i].where = where;
      c2m__mt_n++;
    } else {
      size_t probes = 0;
      while (c2m__mt_tab[i].p != NULL && c2m__mt_tab[i].p != p && probes++ < c2m__mt_cap)
        i = (i + 1) & mask;
      if (c2m__mt_tab[i].p == p) { c2m__mt_tab[i].p = C2M__MT_GONE; c2m__mt_n--; found = 1; }
    }
  }
  __atomic_clear (&c2m__mt_lock, __ATOMIC_RELEASE);
  return found;
}

/* CY_MEM_STATS: a `new` object (or a runtime-made one `delete` frees) came
   to life / goes away.  Objects are kept in the map in every CY_MEM_STATS
   mode, so a free counts only what was counted: `delete` of memory that
   didn't come from a counted `new` (malloc, -fno-exceptions `new`) would
   otherwise drive c2m__obj_live below zero. */
static void c2m__obj_count (void *p, void *where) {
  if (!c2m__mem_on || p == NULL) return;
  c2m__mt_put (p, where, 1);
  __atomic_fetch_add (&c2m__obj_live, 1, __ATOMIC_RELAXED);
}
static void c2m__obj_uncount (void *p) {
  if (!c2m__mem_on || p == NULL) return;
  if (c2m__mt_put (p, NULL, 0)) __atomic_fetch_sub (&c2m__obj_live, 1, __ATOMIC_RELAXED);
}
C2M_STR_API void c2m__env_each (void *e, int ref);
C2M_STR_API void c2m__evt_each (void *b, int ref);
C2M_STR_API void c2m__str_unref (void *p) {
  c2m__str_hdr_t *h = c2m__str_hdr (p);
  if (h == NULL || __atomic_load_n (&h->rc, __ATOMIC_RELAXED) == C2M__STR_IMMORTAL) return;
  if (__atomic_sub_fetch (&h->rc, 1, __ATOMIC_ACQ_REL) == 0) {
    if (h->magic == C2M__DICT_MAGIC) {
      if (c2m__str_dict_free != NULL) c2m__str_dict_free (p);
      return;
    }
    if (h->magic == C2M__ENV_MAGIC) c2m__env_each (p, 0); /* release its handles */
    if (h->magic == C2M__EVT_MAGIC) c2m__evt_each (p, 0);
    h->magic = 0;
    if (c2m__mem_trace) c2m__mt_put (p, NULL, 0);
    free (h);
    if (c2m__mem_on) __atomic_fetch_sub (&c2m__str_live, 1, __ATOMIC_RELAXED);
  }
}
C2M_STR_API void *c2m__str_raw (size_t n) { /* a headed block, count 1, untracked */
  c2m__str_hdr_t *h = (c2m__str_hdr_t *) malloc (n + sizeof (c2m__str_hdr_t));
  if (h == NULL) return NULL;
  if (c2m__mem_on) __atomic_fetch_add (&c2m__str_live, 1, __ATOMIC_RELAXED);
  h->magic = C2M__STR_MAGIC;
  h->rc = 1;
  if (c2m__mem_trace) c2m__mt_put (h + 1, NULL, 1);
  return h + 1;
}
#define c2m__str_release_entry(p) c2m__str_unref (p)

#ifndef C2M_STR_NO_PTHREAD
C2M_STR_API pthread_key_t c2m__str_tls_key;
C2M_STR_API pthread_once_t c2m__str_tls_once = PTHREAD_ONCE_INIT;
C2M_STR_API _Thread_local int c2m__str_tls_armed = 0;
C2M_STR_API void c2m_str_cleanup (void);
/* TSD destructor: sweep the exiting thread's registry.  __thread variables
   are still live while TSD destructors run, so this sees valid state. */
C2M_STR_API void c2m__str_tls_dtor (void *p) {
  (void) p;
  c2m_str_cleanup ();
  (void) pthread_setspecific (c2m__str_tls_key, NULL); /* disarm: no re-run */
  c2m__str_tls_armed = 0; /* a later String in this thread's last dtors re-arms */
}
C2M_STR_API void c2m__str_tls_init (void) {
  (void) pthread_key_create (&c2m__str_tls_key, c2m__str_tls_dtor);
}
#endif

/* Free every tracked String allocation and reset the registry. */
C2M_STR_API void c2m_str_cleanup (void) {
  size_t i;
  for (i = 0; i < c2m__str_reg_len; i++) c2m__str_release_entry (c2m__str_registry[i]);
  free (c2m__str_registry);
  c2m__str_registry = NULL;
  c2m__str_reg_len = c2m__str_reg_cap = 0;
}

/* Record a heap allocation so it can be reclaimed later.  Returns p. */
C2M_STR_API void *c2m__str_track (void *p) {
  if (p == NULL) return NULL;
  if (!c2m__str_atexit_registered) {
    c2m__str_atexit_registered = 1;
    atexit (c2m_str_cleanup); /* sweeps the calling (main) thread's registry */
  }
#ifndef C2M_STR_NO_PTHREAD
  /* Arm the per-thread exit sweep, once per thread (the TSD destructor
     disarms it, and a thread's registry is empty after its sweep). */
  if (!c2m__str_tls_armed) {
    (void) pthread_once (&c2m__str_tls_once, c2m__str_tls_init);
    (void) pthread_setspecific (c2m__str_tls_key, (void *) 1);
    c2m__str_tls_armed = 1;
  }
#endif
  if (c2m__str_reg_len == c2m__str_reg_cap) {
    size_t ncap = c2m__str_reg_cap == 0 ? 64 : c2m__str_reg_cap * 2;
    void **n = (void **) realloc (c2m__str_registry, ncap * sizeof (void *));
    if (n == NULL) return p; /* tracking failed; still return the live pointer */
    c2m__str_registry = n;
    c2m__str_reg_cap = ncap;
  }
  c2m__str_registry[c2m__str_reg_len++] = p;
  return p;
}

/* A headed String block, tracked by the current scope. */
C2M_STR_API void *c2m__str_alloc (size_t n) { return c2m__str_track (c2m__str_raw (n)); }

/* Opaque checkpoint of the current allocation high-water mark. */
C2M_STR_API size_t c2m_str_checkpoint (void) { return c2m__str_reg_len; }

/* Free every String allocated after checkpoint `mark`.
   Shrinks the backing array when reg_len drops well below reg_cap so a
   long-running server does not permanently hold peak allocation memory. */
C2M_STR_API void c2m_str_release_to (size_t mark) {
  size_t i;
  if (mark > c2m__str_reg_len) return;
  for (i = mark; i < c2m__str_reg_len; i++) c2m__str_release_entry (c2m__str_registry[i]);
  c2m__str_reg_len = mark;
  /* Shrink the backing array when we are using < 25% of capacity. */
  if (c2m__str_reg_cap > 64 && c2m__str_reg_len < c2m__str_reg_cap / 4) {
    size_t newcap = c2m__str_reg_cap / 2;
    if (newcap < 64) newcap = 64;
    void **n = (void **) realloc (c2m__str_registry, newcap * sizeof (void *));
    if (n != NULL) { c2m__str_registry = n; c2m__str_reg_cap = newcap; }
  }
}

/* Free every String allocated after `mark` EXCEPT `keep`.  The kept pointer is
   retained and remains tracked, compacted to the front of the released range so
   that it now belongs to the enclosing scope (it survives this scope's release
   and will be reclaimed when an outer scope releases, by atexit, or by being
   kept again if returned further up).  This is what makes returning a String
   from a function safe under automatic scope reclamation.  Returns `keep`. */
C2M_STR_API void *c2m_str_release_keeping (size_t mark, void *keep) {
  size_t i, w;
  if (mark > c2m__str_reg_len) return keep;
  w = mark;
  for (i = mark; i < c2m__str_reg_len; i++) {
    if (keep != NULL && c2m__str_registry[i] == keep)
      c2m__str_registry[w++] = keep; /* retain, now owned by the enclosing scope */
    else
      c2m__str_release_entry (c2m__str_registry[i]);
  }
  c2m__str_reg_len = w;
  return keep;
}

/* `return d;` of a dict: free every entry after MARK except one entry for
   KEEP, which now belongs to the caller's scope.  KEEP leaves with exactly one
   scope reference however many the function held (`dict b = d;` adds one per
   name); when the function held none (a view, `return cfg.tags;`, or a
   borrowed parameter), one is added first, before anything is released,
   since the release may free the tree KEEP lives in. */
C2M_STR_API void *c2m_rc_return (size_t mark, void *keep) {
  size_t i, w;
  int have = 0, kept = 0;
  if (mark > c2m__str_reg_len) mark = c2m__str_reg_len;
  if (keep != NULL)
    for (i = mark; i < c2m__str_reg_len && !have; i++) have = c2m__str_registry[i] == keep;
  if (keep != NULL && !have) c2m__str_ref (keep);
  w = mark;
  for (i = mark; i < c2m__str_reg_len; i++) {
    if (keep != NULL && !kept && c2m__str_registry[i] == keep) {
      c2m__str_registry[w++] = keep;
      kept = 1;
    } else
      c2m__str_release_entry (c2m__str_registry[i]);
  }
  c2m__str_reg_len = w;
  if (keep != NULL && !have) c2m__str_track (keep);
  return keep;
}

/* `delete d;` of a dict local (or a String): the variable's reference -- an
   entry of the current function's scope (at or above MARK) -- goes away now,
   as with Python's `del`.  D itself is freed only if that was the last
   reference; anything else holding it (another variable's entry, a dict
   slot, a field, a collection) keeps it alive.  A borrowed parameter has no
   entry at or above MARK (its reference is the caller's), so nothing
   happens.  The caller sets the variable to null either way. */
C2M_STR_API void c2m_rc_delete (size_t mark, void *d) {
  c2m__str_hdr_t *h = c2m__str_hdr (d);
  size_t i;
  if (h == NULL || h->rc == C2M__STR_IMMORTAL || mark > c2m__str_reg_len) return;
  for (i = c2m__str_reg_len; i > mark; i--)
    if (c2m__str_registry[i - 1] == d) {
      /* Fill the hole with the newest entry: it moves to an older (outer)
         part of the registry, so it is released no earlier than before, and
         a loop that reassigns a dict doesn't grow the registry. */
      c2m__str_registry[i - 1] = c2m__str_registry[--c2m__str_reg_len];
      c2m__str_unref (d);
      return;
    }
}

/* ---- internal byte-level primitives (no libc str* used) ---- */

/* Number of bytes in the UTF-8 sequence whose lead byte is c.
   An invalid lead byte is treated as a 1-byte sequence so iteration always
   makes forward progress (safe degradation on malformed input). */
C2M_STR_API size_t c2m__u8_seqlen (unsigned char c) {
  if (c < 0x80) return 1;          /* 0xxxxxxx */
  if ((c & 0xE0) == 0xC0) return 2; /* 110xxxxx */
  if ((c & 0xF0) == 0xE0) return 3; /* 1110xxxx */
  if ((c & 0xF8) == 0xF0) return 4; /* 11110xxx */
  return 1;                         /* invalid lead */
}

/* Byte length of a NUL-terminated string (NULL -> 0).  libc strlen: this
   runtime is compiled natively (driver, AOT runtime), never by classyc. */
C2M_STR_API size_t c2m__bytelen (const char *s) { return s != NULL ? strlen (s) : 0; }

/* Advance from s by up to `cp` code points, stopping at the terminating NUL.
   Returns a pointer into s (never NULL when s != NULL). */
C2M_STR_API const char *c2m__u8_advance (const char *s, size_t cp) {
  const unsigned char *p = (const unsigned char *) s;
  size_t i;

  for (i = 0; i < cp && *p != '\0'; i++) {
    size_t n = c2m__u8_seqlen (*p);
    size_t k;
    /* Validate continuation bytes; if truncated/invalid, advance one byte. */
    if (n > 1) {
      size_t valid = 1;
      for (k = 1; k < n; k++) {
        if ((p[k] & 0xC0) != 0x80) { valid = 0; break; }
      }
      n = valid ? n : 1;
    }
    p += n;
  }
  return (const char *) p;
}

/* Allocate and return an empty (length-0) String; never returns NULL unless OOM. */
C2M_STR_API char *c2m__empty_string (void) {
  char *r = (char *) c2m__str_alloc (1);
  if (r != NULL) r[0] = '\0';
  return r;
}

/* Copy `n` bytes from src to dst (non-overlapping). */
C2M_STR_API void c2m__copy (char *dst, const char *src, size_t n) {
  if (n != 0) memcpy (dst, src, n);
}

/* ---- public String runtime API (imported by generated MIR code) ---- */

/* Number of Unicode code points in s (NULL -> 0). */
C2M_STR_API size_t c2m_str_length (const char *s) {
  const unsigned char *p = (const unsigned char *) s;
  size_t count = 0;

  if (s == NULL) return 0;
  while (*p != '\0') {
    size_t n = c2m__u8_seqlen (*p);
    size_t k;
    if (n > 1) {
      size_t valid = 1;
      for (k = 1; k < n; k++) {
        if ((p[k] & 0xC0) != 0x80) { valid = 0; break; }
      }
      n = valid ? n : 1;
    }
    p += n;
    count++;
  }
  return count;
}

/* 1 if s is NULL or has no bytes, else 0. */
C2M_STR_API int64_t c2m_str_empty (const char *s) {
  return (s == NULL || s[0] == '\0') ? 1 : 0;
}

/* Return a fresh String containing up to `len` code points starting at code
   point `pos`.  Out-of-range positions/lengths are clamped.  Never aliases s. */
C2M_STR_API char *c2m_str_substr (const char *s, int64_t pos, int64_t len) {
  const char *start, *end;
  size_t bytes;
  char *r;

  if (s == NULL || pos < 0 || len <= 0) return c2m__empty_string ();
  start = c2m__u8_advance (s, (size_t) pos);
  if (*start == '\0') return c2m__empty_string ();
  end = c2m__u8_advance (start, (size_t) len);
  bytes = (size_t) (end - start);
  r = (char *) c2m__str_alloc (bytes + 1);
  if (r == NULL) return NULL;
  c2m__copy (r, start, bytes);
  r[bytes] = '\0';
  return r;
}

/* Code-point index of byte offset `byte` in s.  `byte` is a boundary inside s. */
C2M_STR_API size_t c2m__cp_at (const char *s, size_t byte) {
  const unsigned char *p = (const unsigned char *) s;
  size_t idx = 0, b = 0;

  if (s == NULL) return 0;
  while (b < byte && *p != '\0') {
    size_t n = c2m__u8_seqlen (*p);
    size_t k;
    if (n > 1) {
      size_t valid = 1;
      for (k = 1; k < n; k++) {
        if ((p[k] & 0xC0) != 0x80) { valid = 0; break; }
      }
      n = valid ? n : 1;
    }
    p += n;
    b += n;
    idx++;
  }
  return idx;
}

/* Code-point index of the first occurrence of `needle` in s, or (size_t)-1 if
   not present.  Empty needle matches at index 0.  A NULL s or needle is absent.
   IndexOf normalizes NULL to "" before calling this. */
C2M_STR_API size_t c2m_str_find (const char *s, const char *needle) {
  size_t sl, nl, i, j;

  if (s == NULL || needle == NULL) return (size_t) -1;
  nl = c2m__bytelen (needle);
  if (nl == 0) return 0;
  sl = c2m__bytelen (s);
  if (nl > sl) return (size_t) -1;

  for (i = 0; i + nl <= sl; i++) {
    for (j = 0; j < nl; j++)
      if (s[i + j] != needle[j]) break;
    if (j == nl) return c2m__cp_at (s, i);
  }
  return (size_t) -1;
}

/* Code-point index of the first match, or -1.  A null String is empty text.
   An empty needle matches at 0. */
C2M_STR_API int64_t c2m_str_index_of (const char *s, const char *needle) {
  size_t i;
  if (s == NULL) s = "";
  if (needle == NULL) needle = "";
  i = c2m_str_find (s, needle);
  if (i == (size_t) -1) return (int64_t) -1;
  return (int64_t) i;
}

/* Code-point index of the last match, or -1.  An empty needle matches at
   Length().  A null String is empty text. */
C2M_STR_API int64_t c2m_str_last_index_of (const char *s, const char *needle) {
  size_t sl, nl, i, j, last;
  int found;

  if (s == NULL) s = "";
  if (needle == NULL) needle = "";
  nl = c2m__bytelen (needle);
  if (nl == 0) return (int64_t) c2m_str_length (s);
  sl = c2m__bytelen (s);
  if (nl > sl) return (int64_t) -1;
  found = 0;
  last = 0;
  for (i = 0; i + nl <= sl; i++) {
    for (j = 0; j < nl; j++)
      if (s[i + j] != needle[j]) break;
    if (j == nl) { last = i; found = 1; }
  }
  if (!found) return (int64_t) -1;
  return (int64_t) c2m__cp_at (s, last);
}

/* Return a fresh String equal to s with the `len` code points starting at code
   point `pos` replaced by `repl`.  Positions/lengths are clamped; a NULL repl
   acts as deletion.  Never aliases s. */
C2M_STR_API char *c2m_str_replace (const char *s, int64_t pos, int64_t len, const char *repl) {
  const char *region_start, *region_end;
  size_t pre, post, rl, total;
  char *r;

  if (s == NULL) {
    /* Treat as replacing within an empty string: result is just repl. */
    rl = c2m__bytelen (repl);
    r = (char *) c2m__str_alloc (rl + 1);
    if (r == NULL) return NULL;
    c2m__copy (r, repl == NULL ? "" : repl, rl);
    r[rl] = '\0';
    return r;
  }
  if (pos < 0) pos = 0;
  if (len < 0) len = 0;

  region_start = c2m__u8_advance (s, (size_t) pos);
  region_end = c2m__u8_advance (region_start, (size_t) len);
  pre = (size_t) (region_start - s);
  post = c2m__bytelen (region_end);
  rl = c2m__bytelen (repl);
  total = pre + rl + post;

  r = (char *) c2m__str_alloc (total + 1);
  if (r == NULL) return NULL;
  c2m__copy (r, s, pre);
  if (rl != 0) c2m__copy (r + pre, repl, rl);
  c2m__copy (r + pre + rl, region_end, post);
  r[total] = '\0';
  return r;
}

/* Return a fresh String equal to s with every non-overlapping occurrence of
   `needle` replaced by `repl`.  Byte-oriented search (UTF-8 safe for whole-
   sequence needles).  A NULL/empty needle yields a plain copy of s; a NULL repl
   acts as deletion.  Never aliases s.  Backs the 2-argument search-and-replace
   form String.replace(needle, repl). */
C2M_STR_API char *c2m_str_replace_all (const char *s, const char *needle, const char *repl) {
  size_t sl, nl, rl, count, i, total;
  char *r, *out;

  if (s == NULL) s = "";
  sl = c2m__bytelen (s);
  nl = c2m__bytelen (needle);
  rl = c2m__bytelen (repl);

  if (nl == 0 || nl > sl) {
    r = (char *) c2m__str_alloc (sl + 1);
    if (r == NULL) return NULL;
    c2m__copy (r, s, sl);
    r[sl] = '\0';
    return r;
  }

  /* First pass: count non-overlapping matches to size the result exactly. */
  count = 0;
  for (i = 0; i + nl <= sl;) {
    size_t j;
    for (j = 0; j < nl; j++)
      if (s[i + j] != needle[j]) break;
    if (j == nl) { count++; i += nl; } else i++;
  }

  /* total = sl - count*nl + count*rl, grouped to avoid size_t underflow. */
  total = (sl - count * nl) + count * rl;
  out = r = (char *) c2m__str_alloc (total + 1);
  if (r == NULL) return NULL;

  /* Second pass: emit, substituting repl for each match. */
  for (i = 0; i + nl <= sl;) {
    size_t j;
    for (j = 0; j < nl; j++)
      if (s[i + j] != needle[j]) break;
    if (j == nl) {
      if (rl != 0) { c2m__copy (out, repl, rl); out += rl; }
      i += nl;
    } else {
      *out++ = s[i++];
    }
  }
  while (i < sl) *out++ = s[i++];
  *out = '\0';
  return r;
}

/* ---- Unicode case mapping (Upper / Lower) ----
   The simple one-to-one mappings of UnicodeData.txt, the same as C#'s
   ToUpperInvariant / ToLowerInvariant: "é" <-> "É", but "ß" stays "ß" and no
   language rules apply.  The tables are in cstring-case.h, generated by
   src/gen-case-table.py. */
#include "cstring-case.h"

C2M_STR_API uint32_t c2m__case_map (uint32_t cp, int upper_p) {
  if (upper_p)
    return cp < C2M__UPPER_LIMIT
             ? cp + (uint32_t) C2M__UPPER_blocks[C2M__UPPER_stage1[cp >> C2M__CASE_SHIFT]]
                                                [cp & C2M__CASE_MASK]
             : cp;
  return cp < C2M__LOWER_LIMIT
           ? cp + (uint32_t) C2M__LOWER_blocks[C2M__LOWER_stage1[cp >> C2M__CASE_SHIFT]]
                                              [cp & C2M__CASE_MASK]
           : cp;
}

/* Decode the well-formed UTF-8 sequence at P (at most AVAIL bytes) into *CP
   and return its length, or 0 if it is not one (a stray continuation byte,
   a truncated or overlong sequence, a surrogate, or past U+10FFFF). */
C2M_STR_API size_t c2m__u8_decode (const unsigned char *p, size_t avail, uint32_t *cp) {
  unsigned char c = p[0];
  uint32_t v, min;
  size_t k, i;
  if (c < 0x80) { *cp = c; return 1; }
  if ((c & 0xE0) == 0xC0) { k = 2; v = c & 0x1F; min = 0x80; }
  else if ((c & 0xF0) == 0xE0) { k = 3; v = c & 0x0F; min = 0x800; }
  else if ((c & 0xF8) == 0xF0) { k = 4; v = c & 0x07; min = 0x10000; }
  else return 0;
  if (k > avail) return 0;
  for (i = 1; i < k; i++) {
    if ((p[i] & 0xC0) != 0x80) return 0;
    v = (v << 6) | (p[i] & 0x3F);
  }
  if (v < min || v > 0x10FFFF || (v >= 0xD800 && v <= 0xDFFF)) return 0;
  *cp = v;
  return k;
}

/* Encode code point CP as UTF-8 at Q; returns the byte count. */
C2M_STR_API size_t c2m__u8_encode (uint32_t cp, unsigned char *q) {
  if (cp < 0x80) { q[0] = (unsigned char) cp; return 1; }
  if (cp < 0x800) {
    q[0] = (unsigned char) (0xC0 | (cp >> 6));
    q[1] = (unsigned char) (0x80 | (cp & 0x3F));
    return 2;
  }
  if (cp < 0x10000) {
    q[0] = (unsigned char) (0xE0 | (cp >> 12));
    q[1] = (unsigned char) (0x80 | ((cp >> 6) & 0x3F));
    q[2] = (unsigned char) (0x80 | (cp & 0x3F));
    return 3;
  }
  q[0] = (unsigned char) (0xF0 | (cp >> 18));
  q[1] = (unsigned char) (0x80 | ((cp >> 12) & 0x3F));
  q[2] = (unsigned char) (0x80 | ((cp >> 6) & 0x3F));
  q[3] = (unsigned char) (0x80 | (cp & 0x3F));
  return 4;
}

/* A fresh upper- (UPPER_P) or lower-cased copy of s.  ASCII text takes a
   byte loop; past the first non-ASCII byte each sequence is decoded and
   mapped, and bytes that aren't well-formed UTF-8 are copied unchanged.  A
   mapped character can be longer than the original (U+0250, 2 bytes,
   uppercases to U+2C6F, 3 bytes); the generator checks that none grows by
   more than half, so n + n / 2 bytes always suffice.  NULL s acts as the
   empty string.  Never aliases its input. */
C2M_STR_API char *c2m__str_case (const char *s, int upper_p) {
  const unsigned char *p = (const unsigned char *) s;
  size_t n = c2m__bytelen (s), i, ascii, w;
  unsigned char *r;
  for (ascii = 0; ascii < n && p[ascii] < 0x80; ascii++)
    ;
  r = (unsigned char *) c2m__str_alloc (ascii == n ? n + 1 : n + n / 2 + 1);
  if (r == NULL) return NULL;
  for (i = 0; i < ascii; i++) {
    unsigned char c = p[i];
    if (upper_p ? (c >= 'a' && c <= 'z') : (c >= 'A' && c <= 'Z')) c ^= 0x20;
    r[i] = c;
  }
  w = ascii;
  while (i < n) {
    uint32_t cp, m;
    size_t k = c2m__u8_decode (p + i, n - i, &cp);
    if (k == 0) { /* not UTF-8: keep the byte */
      r[w++] = p[i++];
      continue;
    }
    m = c2m__case_map (cp, upper_p);
    if (m == cp) {
      memcpy (r + w, p + i, k);
      w += k;
    } else {
      w += c2m__u8_encode (m, r + w);
    }
    i += k;
  }
  r[w] = '\0';
  return (char *) r;
}

/* Return a fresh upper-cased copy of s (see c2m__str_case). */
C2M_STR_API char *c2m_str_upper (const char *s) { return c2m__str_case (s, 1); }

/* Create a fresh String by copying exactly `len` bytes from `p` (byte-oriented,
   not code-point).  Clamps negative len to 0.  NULL p or len<=0 yields the
   empty string.  The result is always NUL-terminated and tracked for
   lifetime management.  This backs the static `String.copy(raw, len)`. */
C2M_STR_API char *c2m_str_copy (const char *p, int64_t len) {
  char *r;
  size_t n;
  if (p == NULL || len <= 0) return c2m__empty_string ();
  n = (size_t) len;
  r = (char *) c2m__str_alloc (n + 1);
  if (r == NULL) return NULL;
  c2m__copy (r, p, n);
  r[n] = '\0';
  return r;
}

/* c2m_str_detach(s): s itself, with a reference no scope releases, so it
   outlives the scope that made it (`return detach (a + b);`, a key kept in a
   C array).  The current scope's reference is taken over when it has one
   (the scope's mark doesn't move); otherwise one is added.  Release it with
   c2m_str_drop, on any thread, or let it live.  (A char * for C code that
   free ()s it is strdup ((char *) s).) */
C2M_STR_API char *c2m_str_detach (const char *s) {
  size_t i;
  if (s == NULL) return NULL;
  for (i = c2m__str_reg_len; i > 0; i--)
    if (c2m__str_registry[i - 1] == (void *) s) {
      c2m__str_registry[i - 1] = c2m__str_registry[--c2m__str_reg_len];
      return (char *) s;
    }
  c2m__str_ref (s);
  return (char *) s;
}

/* c2m_str_detach_at(mark, s): `detach s` / `s.Detach ()` in compiled code.
   Like c2m_str_detach, but only an entry of the calling function's scope (at
   or above MARK) is taken over: a String the function borrowed (a parameter,
   an outer scope's value) gets a reference of its own instead, so the owner's
   entry stays where it is. */
C2M_STR_API char *c2m_str_detach_at (size_t mark, const char *s) {
  size_t i;
  if (s == NULL) return NULL;
  if (mark <= c2m__str_reg_len)
    for (i = c2m__str_reg_len; i > mark; i--)
      if (c2m__str_registry[i - 1] == (void *) s) {
        c2m__str_registry[i - 1] = c2m__str_registry[--c2m__str_reg_len];
        return (char *) s;
      }
  c2m__str_ref (s);
  return (char *) s;
}

/* c2m_str_attach(p): give the current scope a String made from P, a
   malloc'd char * (strdup, a C library result, .json ()'s buffer) that it
   now owns: P grows by a header in place (realloc + move) instead of being
   copied. */
C2M_STR_API char *c2m_str_attach (const char *p) {
  size_t n;
  c2m__str_hdr_t *h;
  if (p == NULL) return NULL;
  n = c2m__bytelen (p) + 1;
  h = (c2m__str_hdr_t *) realloc ((void *) p, n + sizeof (c2m__str_hdr_t));
  if (h == NULL) return NULL;
  memmove (h + 1, h, n);
  h->magic = C2M__STR_MAGIC;
  h->rc = 1;
  if (c2m__mem_on) __atomic_fetch_add (&c2m__str_live, 1, __ATOMIC_RELAXED);
  if (c2m__mem_trace) c2m__mt_put (h + 1, NULL, 1);
  return (char *) c2m__str_track (h + 1);
}

/* c2m_str_from(p): the String a char * becomes (`String s = buf;`, a char *
   argument for a String parameter): a copy, tracked by the current scope.
   c2m_str_dup(p): the same copy, untracked, owned by whoever stores it (a
   field bound from JSON).  NULL stays NULL. */
C2M_STR_API char *c2m__str_copy_of (const char *p, int tracked) {
  size_t n;
  char *r;
  if (p == NULL) return NULL;
  n = c2m__bytelen (p);
  r = (char *) (tracked ? c2m__str_alloc (n + 1) : c2m__str_raw (n + 1));
  if (r == NULL) return NULL;
  if (n != 0) c2m__copy (r, p, n);
  r[n] = '\0';
  return r;
}
C2M_STR_API char *c2m_str_from (const char *p) { return c2m__str_copy_of (p, 1); }
C2M_STR_API char *c2m_str_dup (const char *p) { return c2m__str_copy_of (p, 0); }

/* A zeroed block with a String header, for runtime data that rides the
   String lifetimes (closure environments, Event handler blocks): tracked by
   the current scope (c2m_str_block), or owned by its holder
   (c2m_str_block_raw, released with c2m_str_drop). */
C2M_STR_API void *c2m_str_block_raw (long n) {
  void *r = c2m__str_raw ((size_t) n);
  if (r != NULL) memset (r, 0, (size_t) n);
  return r;
}
C2M_STR_API void *c2m_str_block (long n) { return c2m__str_track (c2m_str_block_raw (n)); }

/* Closure environments (check.c build_closure).  Layout:
     long size;   bytes, handle table included
     long htab;   offset of the handle table, 0 when it holds no handles
     ...captures...
     long count; long offset[count];   the handle table
   Nested Func environments are copied inline, their handles listed again
   (shifted) in the outer table. */
C2M_STR_API void c2m__env_each (void *e, int ref) {
  long ht, cnt, *offs;
  if (e == NULL || (ht = ((long *) e)[1]) <= 0) return;
  cnt = *(long *) ((char *) e + ht);
  offs = (long *) ((char *) e + ht) + 1;
  for (long i = 0; i < cnt; i++) {
    void *h = *(void **) ((char *) e + offs[i]);
    if (h == NULL) continue;
    if (ref) c2m__str_ref (h);
    else c2m__str_unref (h);
  }
}
C2M_STR_API void *c2m_env_block_raw (long n) {
  void *r = c2m_str_block_raw (n);
  if (r != NULL) c2m__str_hdr (r)->magic = C2M__ENV_MAGIC;
  return r;
}
C2M_STR_API void *c2m_env_block (long n) { return c2m__str_track (c2m_env_block_raw (n)); }
/* A copy of environment E's bytes now holds its own references. */
C2M_STR_API void c2m_env_adopt (void *e) { c2m__env_each (e, 1); }
C2M_STR_API void c2m_env_release (void *e) { c2m__env_each (e, 0); }
/* Event blocks (parser.c __event_*): {long used, count, cap} then entries
   {long fn, target, env_size; env bytes}; each inline env holds references. */
C2M_STR_API void c2m__evt_each (void *b, int ref) {
  long off = 24, n;
  if (b == NULL) return;
  n = ((long *) b)[1];
  for (long i = 0; i < n; i++) {
    long *h = (long *) ((char *) b + off);
    if (h[2] != 0) c2m__env_each (h + 3, ref);
    off += 24 + h[2];
  }
}
C2M_STR_API void *c2m_evt_block_raw (long n) {
  void *r = c2m_str_block_raw (n);
  if (r != NULL) c2m__str_hdr (r)->magic = C2M__EVT_MAGIC;
  return r;
}
C2M_STR_API void c2m_evt_adopt (void *b) { c2m__evt_each (b, 1); }
/* Copy the handle at SRC into environment slot DST, taking a reference. */
C2M_STR_API void c2m_env_hold (void *dst, void *src) {
  void *h = *(void **) src;
  if (h != NULL) c2m__str_ref (h);
  *(void **) dst = h;
}
/* Grow an owned (untracked, count 1) block to N bytes; the new bytes are
   not cleared. */
C2M_STR_API void *c2m_str_block_resize (void *p, long n) {
  c2m__str_hdr_t *h;
  if (p == NULL) return c2m_str_block_raw (n);
  if (c2m__mem_trace) c2m__mt_put (p, NULL, 0);
  h = (c2m__str_hdr_t *) realloc (c2m__str_hdr (p), (size_t) n + sizeof (c2m__str_hdr_t));
  if (h != NULL && c2m__mem_trace) c2m__mt_put (h + 1, NULL, 1);
  return h == NULL ? NULL : (void *) (h + 1);
}

/* ── Object-owned String value semantics ──────────────────────────────────
   A String stored in a class field, a global or a collection slot is one
   more reference to the same bytes (Strings are immutable, so sharing is a
   copy as far as anyone can tell); the owner releases it with c2m_str_drop.

   c2m_str_own(s): s with one more, untracked, reference (NULL stays NULL). */
C2M_STR_API char *c2m_str_own (const char *s) {
  c2m__str_ref (s);
  return (char *) s;
}

/* c2m_str_clone(s): s with one more reference held by the current scope.
   The compiler reads a String field or global into a local through this,
   so the local keeps its value when the field is reassigned. */
C2M_STR_API char *c2m_str_clone (const char *s) {
  if (s == NULL) return NULL;
  c2m__str_ref (s);
  return (char *) c2m__str_track ((void *) s);
}

/* c2m_str_global_set(old, v): the new value of a String global: v with one
   more reference.  OLD's reference is released if an earlier store made it
   (a global's initial value, a literal, is immortal anyway).  The set of
   references globals hold is small: at most one per String global. */
static const char **c2m__gowned;
static size_t c2m__gowned_n, c2m__gowned_cap;
C2M_STR_API char *c2m_str_global_set (const char *old, const char *v) {
  char *r;
  if (old != NULL && old == v) return (char *) v;
  for (size_t i = 0; old != NULL && i < c2m__gowned_n; i++)
    if (c2m__gowned[i] == old) {
      c2m__gowned[i] = c2m__gowned[--c2m__gowned_n];
      c2m__str_unref ((void *) old);
      break;
    }
  r = c2m_str_own (v);
  if (r == NULL) return NULL;
  if (c2m__gowned_n == c2m__gowned_cap) {
    size_t cap = c2m__gowned_cap == 0 ? 16 : c2m__gowned_cap * 2;
    const char **a = (const char **) realloc ((void *) c2m__gowned, cap * sizeof (*a));
    if (a == NULL) return r; /* untracked: never released, still correct */
    c2m__gowned = a;
    c2m__gowned_cap = cap;
  }
  c2m__gowned[c2m__gowned_n++] = r;
  return r;
}

/* Release an owner's reference (a field, a collection slot, an environment
   block).  Null-safe. */
C2M_STR_API void c2m_str_drop (const char *s) { c2m__str_unref ((void *) s); }

/* ── Collections' String elements ─────────────────────────────────────────
   A collection storing S takes a reference; removing it releases it; a read
   (Get, First, a Map value) gives the caller's scope its own reference, so
   the String outlives a later removal. */
C2M_STR_API void c2m_str_coll_adopt (const char *s) { c2m__str_ref (s); }
C2M_STR_API void c2m_str_coll_drop (const char *s) { c2m__str_unref ((void *) s); }
/* The current scope takes over a reference its holder had (no new count):
   a String received from a channel. */
C2M_STR_API void c2m_str_coll_take (const char *s) {
  if (s != NULL) c2m__str_track ((void *) s);
}
C2M_STR_API char *c2m_str_coll_share (const char *s) {
  if (s == NULL) return NULL;
  c2m__str_ref (s);
  return (char *) c2m__str_track ((void *) s);
}

/* Return a fresh lower-cased copy of s (see c2m__str_case). */
C2M_STR_API char *c2m_str_lower (const char *s) { return c2m__str_case (s, 0); }

/* ============================================================================
 * Predicate helpers — backs starts_with / ends_with / contains / trim methods
 * ========================================================================== */

/* Return 1 if s starts with the given prefix (byte-exact, not code-point),
   0 otherwise.  NULL or empty prefix always returns 1.  NULL s returns 0
   (unless prefix is also NULL/empty). */
C2M_STR_API int64_t c2m_str_starts_with (const char *s, const char *prefix) {
  size_t i, pl;
  if (prefix == NULL || prefix[0] == '\0') return 1;
  if (s == NULL) return 0;
  pl = c2m__bytelen (prefix);
  if (pl > c2m__bytelen (s)) return 0;
  for (i = 0; i < pl; i++)
    if (s[i] != prefix[i]) return 0;
  return 1;
}

/* Return 1 if s ends with the given suffix (byte-exact), 0 otherwise. */
C2M_STR_API int64_t c2m_str_ends_with (const char *s, const char *suffix) {
  size_t sl, sfl, i;
  const char *tail;
  if (suffix == NULL || suffix[0] == '\0') return 1;
  if (s == NULL) return 0;
  sl  = c2m__bytelen (s);
  sfl = c2m__bytelen (suffix);
  if (sfl > sl) return 0;
  tail = s + (sl - sfl);
  for (i = 0; i < sfl; i++)
    if (tail[i] != suffix[i]) return 0;
  return 1;
}

/* 1 when IndexOf would be >= 0, else 0.  An empty needle is present. */
C2M_STR_API int64_t c2m_str_contains (const char *s, const char *needle) {
  return c2m_str_index_of (s, needle) >= 0;
}

/* Whitespace for Trim, as C#'s ASCII range: space, \t \n \v \f \r.  Other
   control bytes are text: an ANSI escape (ESC, 0x1B) that starts a String
   must survive Trim. */
static int c2m__trim_space_p (unsigned char c) {
  return c == ' ' || (c >= '\t' && c <= '\r');
}

/* Return a fresh tracked String with leading and trailing ASCII whitespace
   stripped.  NULL input yields the empty string. */
C2M_STR_API char *c2m_str_trim (const char *s) {
  size_t n, start, end;
  char *r;
  if (s == NULL) return c2m__empty_string ();
  n = c2m__bytelen (s);
  start = 0;
  end   = n;
  while (start < end && c2m__trim_space_p ((unsigned char) s[start])) start++;
  while (end > start && c2m__trim_space_p ((unsigned char) s[end - 1])) end--;
  if (start == end) return c2m__empty_string ();
  r = (char *) c2m__str_alloc (end - start + 1);
  if (r == NULL) return NULL;
  c2m__copy (r, s + start, end - start);
  r[end - start] = '\0';
  return r;
}

/* Content equality: 1 if both Strings hold the same bytes, 0 otherwise.
   NULL is treated as the empty string, so equals(NULL, "") == 1. */
C2M_STR_API int64_t c2m_str_equals (const char *s, const char *other) {
  size_t i;
  if (s == NULL) s = "";
  if (other == NULL) other = "";
  for (i = 0; s[i] != '\0' && other[i] != '\0'; i++)
    if (s[i] != other[i]) return 0;
  return s[i] == other[i]; /* both terminated at the same point */
}

/* Ordering for < <= > >=: -1, 0 or 1 as s sorts before, with or after
   other.  Bytes compare unsigned, so UTF-8 text sorts by code point.  NULL is
   the empty string, as for c2m_str_equals.  (int64_t: the compiler reads the
   whole return register.) */
C2M_STR_API int64_t c2m_str_compare (const char *s, const char *other) {
  const unsigned char *a = (const unsigned char *) (s != NULL ? s : "");
  const unsigned char *b = (const unsigned char *) (other != NULL ? other : "");
  while (*a != '\0' && *a == *b) a++, b++;
  return *a < *b ? -1 : *a > *b ? 1 : 0;
}

/* ============================================================================
 * String <-> List<String> bridge (split / join)
 * ----------------------------------------------------------------------------
 * `s.split(delim)` returns a heap `List<String>*` and `list.join(delim)`
 * collapses one back to a String.  The runtime has to materialise / read the
 * very `List<String>` object that the bundled `include/list.h` generates, so it
 * relies on that class's stable in-memory layout:
 *
 *     class List<T> { T* data; int length; int capacity; };
 *
 * For T = String (a char*) this is exactly the struct below.  The object and
 * its backing `data` array are allocated with malloc so the generated
 * `~List()` destructor (which does `free(this->data)`) and `delete` (which
 * frees the object) reclaim them normally.  The element Strings themselves are
 * tracked allocations, reclaimed by release_to / atexit like every other
 * String result.  Keep this in sync with include/list.h.
 * ========================================================================== */

typedef struct c2m__list_str {
  char **data;
  int length;
  int capacity;
  int _owns_ptrs; /* (List<T>'s flag: 0 -- a String isn't a pointer element) */
} c2m__list_str;

/* Build an empty List<String> with room for `cap` (>=1) elements. */
C2M_STR_API c2m__list_str *c2m__list_str_new (int cap) {
  c2m__list_str *lst = (c2m__list_str *) malloc (sizeof *lst);
  if (lst == NULL) return NULL;
  if (cap < 1) cap = 1;
  lst->data = (char **) malloc (sizeof (char *) * (size_t) cap);
  lst->length = 0;
  lst->capacity = cap;
  lst->_owns_ptrs = 0;
  if (lst->data == NULL) { free (lst); return NULL; }
  /* counted once it exists (`delete` frees it) */
  c2m__obj_count (lst, __builtin_return_address (0));
  return lst;
}

/* Split `s` on every (non-overlapping) occurrence of `delim`, returning a heap
   List<String>* whose elements are fresh tracked Strings.  An empty or NULL
   delimiter yields a single-element list containing a copy of the whole input;
   a NULL input yields an empty list. */
C2M_STR_API void *c2m_str_split (const char *s, const char *delim) {
  size_t sl, dl, start, i, count;
  c2m__list_str *lst;

  if (s == NULL) return c2m__list_str_new (1);
  sl = c2m__bytelen (s);
  dl = c2m__bytelen (delim);

  if (dl == 0) {
    char *whole = (char *) c2m__str_alloc (sl + 1);
    lst = c2m__list_str_new (1);
    if (lst == NULL || whole == NULL) return lst;
    c2m__copy (whole, s, sl);
    whole[sl] = '\0';
    lst->data[0] = whole;
    c2m_str_coll_adopt (whole); /* the list holds it too */
    lst->length = 1;
    return lst;
  }

  /* First pass: count the pieces so the backing array is sized exactly once. */
  count = 1;
  for (i = 0; i + dl <= sl;) {
    size_t j = 0;
    while (j < dl && s[i + j] == delim[j]) j++;
    if (j == dl) { count++; i += dl; } else i++;
  }

  lst = c2m__list_str_new ((int) count);
  if (lst == NULL) return NULL;

  /* Second pass: emit each [start, i) slice as a tracked String. */
  start = 0;
  for (i = 0; i + dl <= sl;) {
    size_t j = 0;
    while (j < dl && s[i + j] == delim[j]) j++;
    if (j == dl) {
      char *piece = (char *) c2m__str_alloc (i - start + 1);
      if (piece == NULL) return lst;
      c2m__copy (piece, s + start, i - start);
      piece[i - start] = '\0';
      lst->data[lst->length++] = piece;
      c2m_str_coll_adopt (piece); /* the list holds it too */
      i += dl;
      start = i;
    } else {
      i++;
    }
  }
  {
    char *piece = (char *) c2m__str_alloc (sl - start + 1);
    if (piece == NULL) return lst;
    c2m__copy (piece, s + start, sl - start);
    piece[sl - start] = '\0';
    lst->data[lst->length++] = piece;
    c2m_str_coll_adopt (piece); /* the list holds it too */
  }
  return lst;
}

/* Concatenate every element of List<String>* `listv`, separated by `delim`,
   into a fresh tracked String.  A NULL list / delimiter is tolerated. */
C2M_STR_API char *c2m_str_join (void *listv, const char *delim) {
  c2m__list_str *lst = (c2m__list_str *) listv;
  size_t dl, total, off;
  int i;
  char *r;

  if (lst == NULL || lst->length <= 0) return c2m__empty_string ();
  dl = c2m__bytelen (delim);
  total = 0;
  for (i = 0; i < lst->length; i++) total += c2m__bytelen (lst->data[i]);
  total += dl * (size_t) (lst->length - 1);

  r = (char *) c2m__str_alloc (total + 1);
  if (r == NULL) return NULL;
  off = 0;
  for (i = 0; i < lst->length; i++) {
    size_t el = c2m__bytelen (lst->data[i]);
    if (i != 0 && dl != 0) { c2m__copy (r + off, delim, dl); off += dl; }
    if (el != 0) { c2m__copy (r + off, lst->data[i], el); off += el; }
  }
  r[off] = '\0';
  return r;
}

/* ============================================================================
 * basic-type -> String auto-cast helpers (String `+` concatenation extension)
 * ----------------------------------------------------------------------------
 * These back the c2mir compiler extension that lets a `String` be built with
 * the `+` operator, auto-casting basic (arithmetic) operands to text, e.g.
 *
 *     String s = "hello " + myInt + " is " + myBool;
 *
 * Every helper that returns a fresh String allocates a tracked buffer (so it is
 * reclaimed by c2m_str_release_to / atexit just like substr/replace results).
 * ========================================================================== */

/* Concatenate two Strings into a fresh tracked buffer.  A NULL operand is
   treated as the empty string.  Never aliases its inputs. */
C2M_STR_API char *c2m_str_concat (const char *a, const char *b) {
  size_t la = c2m__bytelen (a), lb = c2m__bytelen (b);
  char *r = (char *) c2m__str_alloc (la + lb + 1);
  if (r == NULL) return NULL;
  if (la != 0) c2m__copy (r, a, la);
  if (lb != 0) c2m__copy (r + la, b, lb);
  r[la + lb] = '\0';
  return r;
}

/* Render a signed 64-bit integer as a decimal String. */
C2M_STR_API char *c2m_str_from_int (int64_t v) {
  char tmp[24];
  int i = 0, neg = 0;
  uint64_t u;
  char *r;
  size_t n, k;

  if (v < 0) { neg = 1; u = (uint64_t) (-(v + 1)) + 1u; } else u = (uint64_t) v;
  do { tmp[i++] = (char) ('0' + (int) (u % 10u)); u /= 10u; } while (u != 0);
  if (neg) tmp[i++] = '-';
  n = (size_t) i;
  r = (char *) c2m__str_alloc (n + 1);
  if (r == NULL) return NULL;
  for (k = 0; k < n; k++) r[k] = tmp[i - 1 - (int) k];
  r[n] = '\0';
  return r;
}

/* Render an unsigned 64-bit integer as a decimal String. */
C2M_STR_API char *c2m_str_from_uint (uint64_t u) {
  char tmp[24];
  int i = 0;
  char *r;
  size_t n, k;

  do { tmp[i++] = (char) ('0' + (int) (u % 10u)); u /= 10u; } while (u != 0);
  n = (size_t) i;
  r = (char *) c2m__str_alloc (n + 1);
  if (r == NULL) return NULL;
  for (k = 0; k < n; k++) r[k] = tmp[i - 1 - (int) k];
  r[n] = '\0';
  return r;
}

/* Render a bool as "true"/"false". */
C2M_STR_API char *c2m_str_from_bool (int64_t v) {
  const char *s = v ? "true" : "false";
  size_t n = c2m__bytelen (s);
  char *r = (char *) c2m__str_alloc (n + 1);
  if (r == NULL) return NULL;
  c2m__copy (r, s, n);
  r[n] = '\0';
  return r;
}

/* Render a single character (low byte of c) as a 1-character String. */
C2M_STR_API char *c2m_str_from_char (int64_t c) {
  char *r = (char *) c2m__str_alloc (2);
  if (r == NULL) return NULL;
  r[0] = (char) (c & 0xff);
  r[1] = '\0';
  return r;
}

/* printf-style formatting into a new String: what an f-string's
   {expr:spec} becomes (the preprocessor builds FMT and casts the argument
   to match it). */
C2M_STR_API char *c2m_str_format (const char *fmt, ...) {
  va_list ap;
  int n;
  char *r;

  va_start (ap, fmt);
  n = vsnprintf (NULL, 0, fmt, ap);
  va_end (ap);
  if (n < 0) n = 0;
  r = (char *) c2m__str_alloc ((size_t) n + 1);
  if (r == NULL) return NULL;
  va_start (ap, fmt);
  vsnprintf (r, (size_t) n + 1, fmt, ap);
  va_end (ap);
  return r;
}

/* One per argument kind, so the argument converts like any call argument
   (an int where %s is asked for is a compile error, not a crash). */
C2M_STR_API char *c2m_str_format_i (const char *fmt, long long v) { return c2m_str_format (fmt, v); }
C2M_STR_API char *c2m_str_format_u (const char *fmt, unsigned long long v) {
  return c2m_str_format (fmt, v);
}
C2M_STR_API char *c2m_str_format_d (const char *fmt, double v) { return c2m_str_format (fmt, v); }
C2M_STR_API char *c2m_str_format_c (const char *fmt, int v) { return c2m_str_format (fmt, v); }
C2M_STR_API char *c2m_str_format_s (const char *fmt, const char *v) {
  return c2m_str_format (fmt, v != NULL ? v : "(null)");
}

/* Render a floating-point value as a String ("%g"). */
C2M_STR_API char *c2m_str_from_double (double v) {
  char tmp[64];
  int n = snprintf (tmp, sizeof tmp, "%g", v);
  size_t len;
  char *r;

  if (n < 0) n = 0;
  len = (size_t) n < sizeof tmp ? (size_t) n : sizeof tmp - 1;
  r = (char *) c2m__str_alloc (len + 1);
  if (r == NULL) return NULL;
  c2m__copy (r, tmp, len);
  r[len] = '\0';
  return r;
}

#ifdef __cplusplus
}
#endif

#endif /* C2M_CSTRING_H */
