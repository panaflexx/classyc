/* Copyright 2025 Roger Davenport */
/* MIT Licensed */

/* ============================================================================
 * cyexc.h — try/catch/throw runtime for ClassyC.
 *
 * This is a *compiler-internal* runtime (like cstring.h / dict.h): user `.cy`
 * programs never include it.  The code generator emits imports of these
 * functions by name, and they are resolved at JIT time through the driver's
 * import resolver and at AOT time by linking mir-aot-runtime.c.
 *
 * Model (setjmp/longjmp, single-threaded):
 *
 *     buf = cy_exc_push();           // push a frame, get its jmp_buf
 *     if (setjmp(buf) != 0) ...      // emitted inline in the try function
 *     ... protected body ...
 *     cy_exc_pop();                  // unwind one frame on normal exit
 *
 *     throw new E (msg)  ->  cy_exc_throw_obj (obj, typeinfo, free, file, line);
 *     runtime guards     ->  _safety_trap -> cy_exc_throw (id, msg, file, line),
 *                            which builds the class object through the
 *                            program's factory (__cy_exc_make) inside a try
 *
 * A handler takes ownership of the object (cy_exc_handler_enter) and the
 * catch variable is a pointer to it.  Uncaught: "Unhandled E: msg at
 * file:line", the stack from cy__exc_trace_hook when the driver (JIT) or
 * mir-aot-runtime.c (AOT) installed one, then exit(1).
 *
 * Limitations (v1): single global frame stack (not thread-safe); a `return`,
 * `break`, or `continue` that jumps out of a `try` body does not pop its frame,
 * so avoid those until frame unwinding is integrated with `defer`.
 * ========================================================================== */

#ifndef C2M_CYEXC_H
#define C2M_CYEXC_H

#ifndef C2M_EXC_API
#define C2M_EXC_API static
#endif

#include <setjmp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h> /* _exit: CY_MEM_STATS=check */

#ifdef __cplusplus
extern "C" {
#endif

/* The `Exception` typedef injected by the compiler prelude is a layout PREFIX
   of this record (a catch variable is filled by copying sizeof(Exception)
   bytes from it): id, msg, file, line, obj, type.  free_fn is runtime-only.
   For a class exception (`throw new E(...)`, OOP Stage 2b) obj is the thrown
   object, type its TypeInfo and free_fn deletes it; all three are NULL for
   the id form `throw(id, msg)`. */
typedef struct {
  unsigned int id;
  const char *msg;
  const char *file;
  int line;
  void *obj;
  const void *type;
  void (*free_fn) (void *);
} cy_exception_t;

/* Mirror of the prelude's class TypeInfo (only the members read here). */
typedef struct cy_typeinfo cy_typeinfo_t;
typedef struct { const char *Name; cy_typeinfo_t *Type; unsigned long Offset; } cy_fieldinfo_t;
struct cy_typeinfo {
  const char *Name;
  unsigned long Size;
  int Kind;
  cy_typeinfo_t *Elem;
  cy_fieldinfo_t *Fields;
  int NFields;
  cy_typeinfo_t *Base;
  void **VTable; /* polymorphic classes (OOP 3b): slot -> method */
  void *Free;    /* polymorphic classes: delete through any base pointer */
};

/* Exception id recorded for class exceptions (matched by type, not id). */
#define CY_EXC_OBJECT 0x7fffffffu

#ifndef CY_EXC_MAX_DEPTH
#define CY_EXC_MAX_DEPTH 256
#endif

/* Runtime-internal ids of the built-in exception classes (OOP 3d).  ClassyC
   code only sees the classes; C code (this file, generated guards, dict
   binders) raises by id and the program's factory (__cy_exc_make,
   synthesized by the compiler for programs with a try, and passed to
   cy_exc_push) turns the id into an object of the matching class. */
#define CY_EXC_ANY                0
#define CY_EXC_NULL               1
#define CY_EXC_OUT_OF_BOUNDS      2
#define CY_EXC_ARITHMETIC         3
#define CY_EXC_RUNTIME            4
#define CY_EXC_IO                 5
#define CY_EXC_VALUE              6
#define CY_EXC_TYPE               7
#define CY_EXC_KEY                8

static const char *cy__exc_id_name (unsigned int id) {
  static const char *const names[]
    = {"Exception",        "NullException",  "OutOfBoundsException",
       "ArithmeticException", "RuntimeException", "IOException",
       "ValueException",   "TypeException",  "KeyException"};
  return id < sizeof (names) / sizeof (names[0]) ? names[id] : "Exception";
}

typedef void *(*cy_exc_factory_t) (unsigned int id, const char *msg, const char *file, int line);

/* Per-thread exception state: each OS thread gets its own try/catch frame
   stack and current-exception cell, so throws on one thread never disturb
   handlers on another (no heap state, so no thread-exit sweep is needed). */
static _Thread_local jmp_buf        cy__exc_frames[CY_EXC_MAX_DEPTH];
static _Thread_local size_t         cy__exc_str_marks[CY_EXC_MAX_DEPTH];
static _Thread_local size_t         cy__exc_obj_marks[CY_EXC_MAX_DEPTH];
static _Thread_local size_t         cy__exc_defer_marks[CY_EXC_MAX_DEPTH];
static _Thread_local int            cy__exc_depth = 0;
static _Thread_local cy_exception_t cy__exc_current = {0, 0, 0, 0, 0, 0, 0};
static _Thread_local cy_exc_factory_t cy__exc_factory = NULL;

/* Class exception objects owned by running catch handlers (innermost last).
   A handler takes the object on entry and frees it on exit; a try frame
   banks the depth at entry, so a throw that escapes handlers releases the
   ones it skipped when the frame is popped (unless the escaping exception
   IS that object: a rethrow). */
#ifndef CY_EXC_MAX_HANDLERS
#define CY_EXC_MAX_HANDLERS 256
#endif
/* MSG / FILE / LINE / ID: the handled exception's, for `throw;` (a catch
   nested in the handler replaces cy__exc_current's, and frees the object
   its msg pointed into). */
typedef struct {
  void *obj;
  void (*free_fn) (void *);
  const char *msg, *file;
  int line;
  unsigned int id;
} cy__exc_handler_entry;
static _Thread_local cy__exc_handler_entry cy__exc_handlers[CY_EXC_MAX_HANDLERS];
static _Thread_local size_t cy__exc_handler_len = 0;
static _Thread_local size_t cy__exc_handler_marks[CY_EXC_MAX_DEPTH];

static void cy__exc_release_handlers_to (size_t mark) {
  while (cy__exc_handler_len > mark) {
    cy__exc_handler_entry *h = &cy__exc_handlers[--cy__exc_handler_len];
    if (h->obj != NULL && h->obj != cy__exc_current.obj && h->free_fn != NULL)
      h->free_fn (h->obj);
  }
}

/* ── defer/owned cleanup stack ────────────────────────────────────────────
 * A third arena alongside the String/object ones above, but its entries are
 * *thunks* (a function pointer + one captured pointer argument) rather than
 * passive buffers, because unwinding `defer`/`owned` cleanup means
 * actually *calling* something, not just rewinding a high-water mark.
 *
 * The compiler pushes one entry here, at runtime, at the exact point each
 * trackable cleanup is registered (`owned`'s auto-release or an explicit
 * `defer delete <class-ptr>;` — never a stack-object RAII destructor: the
 * arg is captured by value, and a stack address from an unwound frame is a
 * dead-frame pointer) -- in addition to,
 * not instead of, the existing compile-time defer_stmts replay that already
 * runs these correctly on a normal return/break/continue/fall-through. That
 * existing mechanism has no way to fire across a `throw`'s longjmp (it's
 * tied to syntactic exit points the jump skips entirely); this shadow stack
 * gives the exception-dispatch path something it can walk and invoke
 * instead, since -- like the String/object marks -- it's plain global
 * runtime state, reachable from any call depth, immune to the "value held
 * in a register across setjmp/longjmp isn't reliably preserved" hazard.
 *
 * Kept in sync with the compile-time list: gen_run_defers() (the normal-exit
 * path) discards (pops without calling) exactly the entries it replays via
 * AST, so a later unrelated throw never re-invokes an already-run cleanup. */
typedef void (*cy_defer_fn_t) (void *);
typedef struct { void *arg; cy_defer_fn_t fn; } cy__defer_entry;
#ifndef CY_DEFER_MAX_DEPTH
#define CY_DEFER_MAX_DEPTH 1024
#endif
static _Thread_local cy__defer_entry cy__defer_stack[CY_DEFER_MAX_DEPTH];
static _Thread_local size_t          cy__defer_len = 0;

/* Register a pending cleanup thunk.  Silently drops on overflow (matches the
   fixed-depth try-frame stack above) rather than aborting a running program
   over bookkeeping for a safety net. */
C2M_EXC_API void cy_defer_push (cy_defer_fn_t fn, void *arg) {
  if (cy__defer_len >= CY_DEFER_MAX_DEPTH) return;
  cy__defer_stack[cy__defer_len].fn = fn;
  cy__defer_stack[cy__defer_len].arg = arg;
  cy__defer_len++;
}

/* The scope-exit release of a local (an `owned` binding): like
   cy_defer_push, returning the entry's index (or (size_t) -1 when the stack
   is full) for cy_defer_set. */
C2M_EXC_API size_t cy_defer_push_ix (cy_defer_fn_t fn, void *arg) {
  if (cy__defer_len >= CY_DEFER_MAX_DEPTH) return (size_t) -1;
  cy__defer_stack[cy__defer_len].fn = fn;
  cy__defer_stack[cy__defer_len].arg = arg;
  return cy__defer_len++;
}

/* The variable entry IX releases was assigned ARG: `move` nulled it, `delete`
   released it, or it now holds another object.  The entry stays in step, so
   a throw unwinding the scope releases what the variable holds then, not
   what it held when it was declared (and nothing after a move). */
C2M_EXC_API void cy_defer_set (size_t ix, void *arg) {
  if (ix < cy__defer_len) cy__defer_stack[ix].arg = arg;
}

/* The unwind thunk of a `free (p);` / `delete p;` release of a non-class
   pointer. */
C2M_EXC_API void cy_defer_free (void *p) { free (p); }

/* Opaque checkpoint of the current entry count. */
C2M_EXC_API size_t cy_defer_checkpoint (void) { return cy__defer_len; }

/* Drop the single most-recent entry WITHOUT invoking it: used by the normal
   (non-exceptional) unwind path, which already ran the same cleanup via the
   compile-time defer_stmts replay and just needs to keep this shadow stack
   in sync. */
C2M_EXC_API void cy_defer_discard_one (void) {
  if (cy__defer_len > 0) cy__defer_len--;
}

/* Invoke and drop every entry above `mark`, LIFO: used on the exception-
   dispatch path, which the normal AST-replay path never reaches. */
C2M_EXC_API void cy_defer_release_to (size_t mark) {
  if (mark > cy__defer_len) return;
  while (cy__defer_len > mark) {
    cy__defer_len--;
    /* (null: nothing to release -- a moved-away `owned` local, cy_defer_set) */
    if (cy__defer_stack[cy__defer_len].arg != NULL)
      cy__defer_stack[cy__defer_len].fn (cy__defer_stack[cy__defer_len].arg);
  }
}

/* Push a new frame; return a pointer to its jmp_buf for the inline setjmp().
   FACTORY builds exception objects for throws raised by id (see above). */
C2M_EXC_API void *cy_exc_push (void *factory) {
  if (factory != NULL) cy__exc_factory = (cy_exc_factory_t) factory;
  if (cy__exc_depth >= CY_EXC_MAX_DEPTH) {
    fprintf (stderr, "cy_exc: try nesting too deep (> %d)\n", CY_EXC_MAX_DEPTH);
    abort ();
  }
  cy__exc_handler_marks[cy__exc_depth] = cy__exc_handler_len;
  return (void *) &cy__exc_frames[cy__exc_depth++];
}

/* Unwind one frame (on normal try completion, or after entering a handler).
   Handlers entered since the frame was pushed and not exited normally were
   left by a throw: release their objects. */
C2M_EXC_API void cy_exc_pop (void) {
  if (cy__exc_depth > 0) {
    cy__exc_depth--;
    cy__exc_release_handlers_to (cy__exc_handler_marks[cy__exc_depth]);
  }
}

/* A catch handler starts: it takes ownership of the current class exception
   object (if any), which stays valid until cy_exc_handler_exit. */
C2M_EXC_API void *cy_exc_handler_enter (void) {
  void *obj = cy__exc_current.obj;
  if (cy__exc_handler_len < CY_EXC_MAX_HANDLERS) {
    cy__exc_handlers[cy__exc_handler_len].obj = obj;
    cy__exc_handlers[cy__exc_handler_len].free_fn = cy__exc_current.free_fn;
    cy__exc_handlers[cy__exc_handler_len].msg = cy__exc_current.msg;
    cy__exc_handlers[cy__exc_handler_len].file = cy__exc_current.file;
    cy__exc_handlers[cy__exc_handler_len].line = cy__exc_current.line;
    cy__exc_handlers[cy__exc_handler_len].id = cy__exc_current.id;
    cy__exc_handler_len++;
  }
  cy__exc_current.obj = NULL;
  cy__exc_current.free_fn = NULL;
  return obj;
}

/* A catch handler ends normally (fall-through, return, break, continue). */
C2M_EXC_API void cy_exc_handler_exit (void) {
  if (cy__exc_handler_len > 0) cy__exc_release_handlers_to (cy__exc_handler_len - 1);
}

/* Is the thrown exception's TypeInfo WANT or derived from it? */
C2M_EXC_API int cy_exc_type_is (const void *want) {
  const cy_typeinfo_t *t = (const cy_typeinfo_t *) cy__exc_current.type;
  for (; t != NULL; t = t->Base)
    if (t == (const cy_typeinfo_t *) want) return 1;
  return 0;
}

/* Bank the String/object arena high-water marks captured at try-entry for the
   frame just pushed by cy_exc_push(), so an exception handler can release
   back to them without relying on any JIT-generated value surviving a
   longjmp (see the comment at the classyc.c call sites: values merely held
   in a register/temp across a setjmp/longjmp span are not reliably preserved
   by MIR-generated code, since MIR-gen has no model of longjmp as an
   implicit second entry point). This is plain C-compiled runtime state,
   addressed by depth, so it is immune to that hazard. Also banks the
   defer-thunk-stack checkpoint (see the cy__defer_stack block above) for
   the same reason and the same way. */
C2M_EXC_API void cy_exc_set_marks (size_t str_mark, size_t obj_mark, size_t defer_mark) {
  if (cy__exc_depth > 0) {
    cy__exc_str_marks[cy__exc_depth - 1] = str_mark;
    cy__exc_obj_marks[cy__exc_depth - 1] = obj_mark;
    cy__exc_defer_marks[cy__exc_depth - 1] = defer_mark;
  }
}

/* Read back the marks banked for the currently-topmost frame. Call on the
   exception-dispatch path BEFORE cy_exc_pop() (these read index
   cy__exc_depth - 1, i.e. the frame that's about to be popped). */
C2M_EXC_API size_t cy_exc_current_str_mark (void) {
  return cy__exc_depth > 0 ? cy__exc_str_marks[cy__exc_depth - 1] : 0;
}
C2M_EXC_API size_t cy_exc_current_obj_mark (void) {
  return cy__exc_depth > 0 ? cy__exc_obj_marks[cy__exc_depth - 1] : 0;
}
C2M_EXC_API size_t cy_exc_current_defer_mark (void) {
  return cy__exc_depth > 0 ? cy__exc_defer_marks[cy__exc_depth - 1] : 0;
}

/* Pointer to the current / last-thrown exception record. */
C2M_EXC_API void *cy_exc_current (void) {
  return (void *) &cy__exc_current;
}

/* Is there an active try frame?  (Used by safety traps: throw vs. abort.) */
C2M_EXC_API int cy_exc_active (void) {
  return cy__exc_depth > 0;
}

/* Prints the frames that led to an uncaught exception, under its
   "Unhandled" line.  The JIT driver installs one (classyc-stacktrace.h);
   NULL in AOT programs and under the interpreter. */
static void (*cy__exc_trace_hook) (void) = NULL;
/* Records the stack at an original throw (not a rethrow), for the trace
   hook: by the time an exception is reported uncaught, cleanup frames may
   have caught and rethrown it from shallower code. */
static void (*cy__exc_capture_hook) (void) = NULL;

/* The program ends through an uncaught exception: the CY_MEM_STATS report
   doesn't count what the unwound frames still held. */
C2M_EXC_API int cy__mem_abnormal = 0;
/* CY_MEM_STATS=check: silent when nothing is alive, else report and exit 70 */
C2M_EXC_API int cy__mem_check = 0;

static void cy__exc_report_uncaught (const char *name, const char *msg, const char *file,
                                     int line) {
  cy__mem_abnormal = 1;
  fflush (stdout); /* the program's output so far comes first */
  fprintf (stderr, "Unhandled %s: %s", name, msg ? msg : "(no message)");
  if (file != NULL) fprintf (stderr, " at %s:%d", file, line);
  fprintf (stderr, "\n");
  fflush (stderr);
  if (cy__exc_trace_hook != NULL) cy__exc_trace_hook ();
}

/* Record an exception and longjmp to the innermost frame.  Never returns: if no
   frame is active the exception is uncaught, so report and exit(1).
   Define CY_EXC_ABORT=1 to keep abort() (core dump) for debugger sessions. */
static void cy__exc_raise (void) {
  const char *msg = cy__exc_current.msg;
  const cy_typeinfo_t *t = (const cy_typeinfo_t *) cy__exc_current.type;
  if (cy__exc_depth > 0) longjmp (cy__exc_frames[cy__exc_depth - 1], 1);
  cy__exc_report_uncaught (t != NULL ? t->Name : cy__exc_id_name (cy__exc_current.id), msg,
                           cy__exc_current.file, cy__exc_current.line);
#if defined(CY_EXC_ABORT) && CY_EXC_ABORT
  abort ();
#else
  exit (1);
#endif
}

/* Re-raise the current exception unchanged (no catch clause matched). */
C2M_EXC_API void cy_exc_rethrow (void) { cy__exc_raise (); }

/* `throw;` inside a catch handler: raise the handler's exception object
   again.  Ownership moves back from the handler to the in-flight exception
   (the frame pop that releases handlers skips the in-flight object). */
C2M_EXC_API void cy_exc_rethrow_handler (void) {
  if (cy__exc_handler_len > 0) {
    cy__exc_handler_entry *h = &cy__exc_handlers[cy__exc_handler_len - 1];
    if (h->obj != NULL) {
      const cy_typeinfo_t *t = *(const cy_typeinfo_t *const *) h->obj; /* header */
      cy__exc_current.id = CY_EXC_OBJECT;
      cy__exc_current.obj = h->obj;
      cy__exc_current.type = t;
      cy__exc_current.free_fn = h->free_fn;
      cy__exc_current.msg = h->msg;
      cy__exc_current.file = h->file;
      cy__exc_current.line = h->line;
      h->obj = NULL; /* the handler no longer owns it */
      h->free_fn = NULL;
    }
  }
  cy__exc_raise ();
}

/* Throw class exception OBJ (TypeInfo TYPE, deleted by FREE_FN once handled).
   The message shown if it goes uncaught is its `msg` or `Message` field when
   that is a String / char*. */
C2M_EXC_API void cy_exc_throw_obj (void *obj, const void *type, void (*free_fn) (void *),
                                   const char *file, int line) {
  const cy_typeinfo_t *t = (const cy_typeinfo_t *) type;
  const char *msg = NULL;
  if (cy__exc_capture_hook != NULL) cy__exc_capture_hook ();
  /* Offsets of Message / File / Line / Inner (-1: absent), found by name
     once per type: the last type thrown is cached, since a program usually
     throws the same few types over and over. */
  static _Thread_local const cy_typeinfo_t *off_type; /* (per thread: no race) */
  static _Thread_local long off_msg, off_file, off_line, off_inner;
  if (obj != NULL && t != NULL && t != off_type) {
    off_msg = off_file = off_line = off_inner = -1;
    for (int i = 0; i < t->NFields; i++) {
      const cy_fieldinfo_t *f = &t->Fields[i];
      if (strcmp (f->Name, "Message") == 0) off_msg = (long) f->Offset;
      else if (strcmp (f->Name, "File") == 0) off_file = (long) f->Offset;
      else if (strcmp (f->Name, "Line") == 0) off_line = (long) f->Offset;
      else if (strcmp (f->Name, "Inner") == 0) off_inner = (long) f->Offset;
    }
    off_type = t;
  }
  if (obj != NULL && t != NULL) {
    char *o = (char *) obj;
    if (off_msg >= 0) msg = *(const char **) (o + off_msg);
    if (off_file >= 0) { /* const char *: throw site */
      if (*(const char **) (o + off_file) == NULL) *(const char **) (o + off_file) = file;
      else file = *(const char **) (o + off_file);
    }
    if (off_line >= 0) {
      if (*(int *) (o + off_line) == 0) *(int *) (o + off_line) = line;
      else line = *(int *) (o + off_line);
    }
    if (off_inner >= 0 && cy__exc_handler_len > 0)
      /* `throw new E (msg, e)` from a handler: the new object now owns the
         handled one through Inner (~Exception deletes it), so no handler
         may release it.  Inner sits at the same offset in every class
         derived from Exception. */
      for (void *in = *(void **) (o + off_inner); in != NULL;
           in = *(void **) ((char *) in + off_inner))
        for (size_t h = 0; h < cy__exc_handler_len; h++)
          if (cy__exc_handlers[h].obj == in) {
            cy__exc_handlers[h].obj = NULL;
            cy__exc_handlers[h].free_fn = NULL;
          }
  }
  if (cy__exc_current.obj != NULL && cy__exc_current.obj != obj && cy__exc_current.free_fn != NULL)
    cy__exc_current.free_fn (cy__exc_current.obj); /* replaced before any handler took it */
  cy__exc_current.id = CY_EXC_OBJECT;
  cy__exc_current.msg = msg;
  cy__exc_current.file = file;
  cy__exc_current.line = line;
  cy__exc_current.obj = obj;
  cy__exc_current.type = type;
  cy__exc_current.free_fn = free_fn;
  if (obj == NULL) {
    cy__exc_current.id = CY_EXC_NULL;
    cy__exc_current.msg = "throw of a null exception object";
    cy__exc_current.type = NULL;
    cy__exc_current.free_fn = NULL;
  }
  cy__exc_raise ();
}

C2M_EXC_API void cy_exc_throw (unsigned int id, const char *msg, const char *file, int line) {
  if (cy__exc_capture_hook != NULL) cy__exc_capture_hook ();
  /* Inside a try: raise an object of the built-in class for ID. */
  if (cy__exc_depth > 0 && cy__exc_factory != NULL) {
    void *obj = cy__exc_factory (id, msg, file, line);
    if (obj != NULL) {
      const cy_typeinfo_t *t = *(const cy_typeinfo_t *const *) obj; /* header */
      cy_exc_throw_obj (obj, t, (void (*) (void *)) t->Free, file, line);
    }
  }
  if (cy__exc_current.obj != NULL && cy__exc_current.free_fn != NULL)
    cy__exc_current.free_fn (cy__exc_current.obj); /* replaced before any handler took it */
  cy__exc_current.id = id;
  cy__exc_current.msg = msg;
  cy__exc_current.file = file;
  cy__exc_current.line = line;
  cy__exc_current.obj = NULL;
  cy__exc_current.type = NULL;
  cy__exc_current.free_fn = NULL;
  if (cy__exc_depth > 0) longjmp (cy__exc_frames[cy__exc_depth - 1], 1);
  cy__exc_report_uncaught (cy__exc_id_name (id), msg, file, line);
#if defined(CY_EXC_ABORT) && CY_EXC_ABORT
  abort ();
#else
  exit (1);
#endif
}

/* JIT safety trap (bounds/null/div-zero/shift guards, gated on -fexceptions).
   Converts a detected fault into a catchable exception when inside a try block,
   or exits with a diagnostic when uncaught.
   reason: 1=OOB, 2=null-ptr, 3=div-by-zero, 4=use-after-free, 5=shift-out-of-range. */
/* -fmidopt-audit: a fact midopt relied on was false at run time (gen.c
   gen_midopt_audit).  Reported once per site; the program goes on. */
C2M_EXC_API void _midopt_audit (long kind, long file, long line, long val, long lo, long hi) {
  static long seen[256][2];
  static int nseen;
  const char *f = file != 0 ? (const char *) file : "?";
  for (int i = 0; i < nseen; i++)
    if (seen[i][0] == file && seen[i][1] == line) return;
  if (nseen < 256) {
    seen[nseen][0] = file;
    seen[nseen][1] = line;
    nseen++;
  }
  if (kind == 1)
    fprintf (stderr, "MIDOPT-AUDIT %s:%ld: claimed non-null, is null\n", f, line);
  else if (kind == 2)
    fprintf (stderr, "MIDOPT-AUDIT %s:%ld: claimed null, is %#lx\n", f, line, (unsigned long) val);
  else
    fprintf (stderr, "MIDOPT-AUDIT %s:%ld: claimed [%ld,%ld], is %ld\n", f, line, lo, hi, val);
}

C2M_EXC_API void _safety_trap (long reason, long file, long line) {
  static const char *const reasons[]
    = {"unknown fault", "out-of-bounds index", "null-pointer dereference",
       "division by zero", "use-after-free", "shift out of range"};
  long n = (long) (sizeof (reasons) / sizeof (reasons[0]));
  const char *what = (reason >= 0 && reason < n) ? reasons[reason] : "unknown fault";
  unsigned int id = reason == 1 ? CY_EXC_OUT_OF_BOUNDS
                    : reason == 2 ? CY_EXC_NULL
                    : reason == 3 ? CY_EXC_ARITHMETIC
                    : reason == 5 ? CY_EXC_ARITHMETIC
                                  : CY_EXC_RUNTIME;
  /* FILE is the guard's source file name (a string literal), or 0. */
  cy_exc_throw (id, what, (const char *) (intptr_t) file, (int) line); /* reports if uncaught */
}

#ifdef __cplusplus
}
#endif

/* ── Safe allocator / free wrapper ────────────────────────────────────────────
   cy_safe_alloc / cy_safe_free / cy_safe_deref are called by the compiler's
   gen stage when -fexceptions is active:

     cy_safe_alloc(size) — plain malloc; OOM is caught by the inline
                           gen_oom_check emitted right after the call.

     cy_safe_free(ptr, line) — throws RuntimeException on delete of null.
                           The codegen also nulls out the deleted pointer
                           variable so that same-variable double-free and
                           use-after-free become null-pointer dereferences
                           (caught by the null guard).

     cy_safe_deref(ptr, line) — available for manual use in user code;
                           not auto-emitted because, without intercepting
                           ALL malloc calls (including runtime-internal
                           ones like List<String>* from split()), a
                           per-deref registry check produces false positives
                           when non-tracked allocations reuse freed addresses.

   Alias double-free/UAF detection requires a full malloc intercept (ASAN
   or similar); the above covers the common same-variable cases reliably. */

/* Allocate size bytes.  Returns NULL on OOM (caller checks via gen_oom_check). */
C2M_EXC_API void *cy_safe_alloc (uint64_t size) {
  void *p = malloc ((size_t) size);
#ifdef C2M_CSTRING_H
  if (p != NULL) {
    c2m__obj_count (p, __builtin_return_address (0)); /* CY_MEM_STATS */
  }
#endif
  return p;
}

/* Free ptr.  Throws on null (catches same-variable double-free after null-out). */
/* Free the object of a `new` whose constructor threw (gen pushes it on the
   exception-path defer stack): counted like a delete, no destructor. */
C2M_EXC_API void cy_new_unwind_free (void *ptr) {
  if (ptr == NULL) return;
#ifdef C2M_CSTRING_H
  c2m__obj_uncount (ptr);
#endif
  free (ptr);
}

C2M_EXC_API void cy_safe_free (void *ptr, long line) {
  if (ptr == NULL) {
    cy_exc_throw (CY_EXC_RUNTIME, "delete of null pointer (double-free?)", NULL, (int) line);
    return;
  }
#ifdef C2M_CSTRING_H
  c2m__obj_uncount (ptr); /* (before free: the address may be reused at once) */
#endif
  free (ptr);
}

/* CY_MEM_STATS=1: at exit, after sweeping the main thread's scope registry
   and dropping the references globals hold, print what is still alive:
     mem: S strings, D dict nodes, O objects alive at exit
   S counts heap Strings and String-headed blocks (closure environments,
   Event blocks); D dict nodes; O `new` objects (-fexceptions builds, the
   default: -fno-exceptions `new` is a bare malloc).  A correct program
   prints 0 0 0.  The test runners check it; a program that leaks on
   purpose says so with a `MEM-ALIVE: reason` comment.  Not checked when the
   program ends with an unhandled exception.  Build with -g for file:line in
   the CY_MEM_STATS=2 listing. */
/* Set by the JIT driver: write "file:line (function)" for code address PC
   into BUF.  NULL in AOT builds (the report prints the raw address). */
C2M_EXC_API void (*cy__mem_where_hook) (void *pc, char *buf, size_t n) = NULL;
C2M_EXC_API void cy__mem_report (void) {
  long s = 0, d = 0, o = 0;
  if (cy__mem_abnormal) {
    if (!cy__mem_check)
      fprintf (stderr, "mem: not checked (the program ended with an unhandled exception)\n");
    return;
  }
#ifdef C2M_CSTRING_H
  c2m_str_cleanup ();
  while (c2m__gowned_n > 0) c2m__str_unref ((void *) c2m__gowned[--c2m__gowned_n]);
  s = (long) c2m__str_live;
  o = (long) c2m__obj_live;
#endif
#ifdef DICT_H
  d = (long) dict__live_nodes;
#endif
  if (cy__mem_check && s == 0 && d == 0 && o == 0) return;
  fflush (stdout);
  fprintf (stderr, "mem: %ld strings, %ld dict nodes, %ld objects alive at exit\n", s, d, o);
#ifdef C2M_CSTRING_H
  if (c2m__mem_trace) { /* CY_MEM_STATS=2: the Strings still alive */
    size_t k, shown = 0;
    for (k = 0; k < c2m__mt_cap && shown < 40; k++) {
      void *p = c2m__mt_tab[k].p, *where = c2m__mt_tab[k].where;
      if (p == NULL || p == C2M__MT_GONE) continue;
      shown++;
      if (where != NULL) { /* a `new` object */
        char buf[256];
        buf[0] = '\0';
        if (cy__mem_where_hook != NULL) cy__mem_where_hook (where, buf, sizeof (buf));
        if (buf[0] != '\0') fprintf (stderr, "  live object from %s\n", buf);
        else fprintf (stderr, "  live object from %p\n", where);
        continue;
      }
      if (((c2m__str_hdr_t *) p - 1)->magic == C2M__DICT_MAGIC) continue;
      if (((c2m__str_hdr_t *) p - 1)->magic == C2M__ENV_MAGIC
          || ((c2m__str_hdr_t *) p - 1)->magic == C2M__EVT_MAGIC) {
        fprintf (stderr, "  live %s (count %u)\n",
                 ((c2m__str_hdr_t *) p - 1)->magic == C2M__ENV_MAGIC ? "closure environment"
                                                                    : "Event handler block",
                 (unsigned) ((c2m__str_hdr_t *) p - 1)->rc);
        continue;
      }
      fprintf (stderr, "  live String (count %u): \"%.60s\"\n",
               (unsigned) ((c2m__str_hdr_t *) p - 1)->rc, (const char *) p);
    }
  }
#endif
  if (cy__mem_check) {
    fprintf (stderr, "  hint: CY_MEM_STATS=2 lists them (build with -g for lines); a program "
                     "that leaks on purpose says so with a `MEM-ALIVE: reason` comment\n");
    fflush (stderr);
    _exit (70);
  }
}
#if (defined(__GNUC__) || defined(__clang__)) && !defined(__APPLE__)
__attribute__ ((constructor (101)))
#else
__attribute__ ((constructor))
#endif
static void cy__mem_arm (void) {
  const char *v = getenv ("CY_MEM_STATS");
  if (v == NULL || *v == '\0' || strcmp (v, "0") == 0) return;
#ifdef C2M_CSTRING_H
  c2m__mem_on = 1;
  if (strcmp (v, "2") == 0) c2m__mem_trace = 1;
  if (strcmp (v, "check") == 0) cy__mem_check = 1;
#endif
  atexit (cy__mem_report);
}

/* Manual use-after-free guard (not auto-emitted; see note above). */
C2M_EXC_API void cy_safe_deref (void *ptr, long line) {
  (void) ptr; (void) line; /* no-op without a global malloc intercept */
}

/* ── Object guards: side-table + quarantine (opt-in via -fobject-guards) ──────
 *
 * A layout-preserving use-after-free / double-free detector for `new` class
 * objects.  Unlike a header-prefix "tagged allocator" (which changes the
 * pointer the program holds and breaks every free path / C interop), this
 * keeps `new` a plain malloc and tracks liveness in a SIDE TABLE keyed by the
 * object address.  The compiler emits, under -fobject-guards:
 *
 *     new C(...)        ->  ...malloc..., cy_obj_track(p)
 *     delete p          ->  ...dtor..., cy_obj_note_free(p, line)   (no free!)
 *     p->field  (CHECK) ->  cy_obj_check(p, line); ...access...
 *
 * where CHECK sites are exactly the derefs the ownership pass could not prove
 * live (state MaybeOwned).  Proven-live (OWNED) derefs are never instrumented.
 *
 * Freed blocks are QUARANTINED, not returned to malloc, so their addresses are
 * never reused while still tracked -- this is what makes the check free of the
 * false positives the cy_safe_deref note above describes (a reused address can
 * never masquerade as a live-then-dead tracked object).  When the quarantine
 * ring is full the oldest block is really free()d AND its table entry removed,
 * so a much-later deref of that stale pointer finds no entry and is treated
 * leniently (no throw) rather than a false positive.
 *
 * Single-threaded (like the rest of cyexc); wrap the table in a mutex or make
 * it _Thread_local before using guards in threaded code. */

#ifndef CY_OBJ_TAB_BITS
#define CY_OBJ_TAB_BITS 16               /* 65536 slots (open addressing) */
#endif
#define CY_OBJ_TAB_SIZE (1u << CY_OBJ_TAB_BITS)
#define CY_OBJ_TAB_MASK (CY_OBJ_TAB_SIZE - 1u)

#ifndef CY_OBJ_QUARANTINE
#define CY_OBJ_QUARANTINE 4096           /* freed blocks held before real free() */
#endif

#define CY_OBJ_EMPTY 0                   /* slot unused                          */
#define CY_OBJ_LIVE  1                   /* address currently owns a live object */
#define CY_OBJ_DEAD  2                   /* address freed (quarantined)          */

typedef struct { uintptr_t addr; unsigned char state; } cy_obj_slot_t;
static cy_obj_slot_t cy__obj_tab[CY_OBJ_TAB_SIZE];
static void         *cy__obj_quar[CY_OBJ_QUARANTINE];
static size_t        cy__obj_quar_head = 0;
static size_t        cy__obj_quar_count = 0;

static size_t cy__obj_hash (uintptr_t a) {
  /* Fibonacci hash of the address (drop the low zero bits from alignment). */
  a >>= 4;
  return (size_t) ((a * 11400714819323198485ull) >> (64 - CY_OBJ_TAB_BITS)) & CY_OBJ_TAB_MASK;
}

/* Find the slot for `a`: returns index of its entry or of the first EMPTY slot
   on the probe chain (insertion point).  Table is sized generously and never
   grows; if it fills, we degrade to lenient (treat as untracked). */
static size_t cy__obj_find (uintptr_t a) {
  size_t i = cy__obj_hash (a);
  for (size_t n = 0; n < CY_OBJ_TAB_SIZE; n++) {
    if (cy__obj_tab[i].state == CY_OBJ_EMPTY || cy__obj_tab[i].addr == a) return i;
    i = (i + 1) & CY_OBJ_TAB_MASK;
  }
  return cy__obj_hash (a); /* full: caller overwrites, worst case a stale entry */
}

/* Register a freshly `new`-allocated object as live. */
C2M_EXC_API void cy_obj_track (void *ptr) {
  if (ptr == NULL) return;
  uintptr_t a = (uintptr_t) ptr;
  size_t i = cy__obj_find (a);
  cy__obj_tab[i].addr = a;
  cy__obj_tab[i].state = CY_OBJ_LIVE;
}

/* Record that `ptr` is being deleted.  Throws on double-free.  Does NOT free
   the block: it is quarantined so its address can't be reused while tracked.
   The oldest quarantined block is really free()d (and untracked) when the ring
   overflows. */
C2M_EXC_API void cy_obj_note_free (void *ptr, long line) {
  if (ptr == NULL) return; /* delete of null is a no-op elsewhere */
  uintptr_t a = (uintptr_t) ptr;
  size_t i = cy__obj_find (a);
  if (cy__obj_tab[i].state == CY_OBJ_DEAD && cy__obj_tab[i].addr == a) {
    cy_exc_throw (CY_EXC_RUNTIME, "double free of object", NULL, (int) line);
    return;
  }
  /* Mark dead (track it even if it wasn't seen at alloc: still catches a later
     double free). */
  cy__obj_tab[i].addr = a;
  cy__obj_tab[i].state = CY_OBJ_DEAD;
#ifdef C2M_CSTRING_H
  /* CY_MEM_STATS: deleted as far as the program is concerned (quarantined). */
  c2m__obj_uncount (ptr);
#endif

  /* Quarantine ring: evict + really free the oldest when full. */
  if (cy__obj_quar_count == CY_OBJ_QUARANTINE) {
    void *old = cy__obj_quar[cy__obj_quar_head];
    size_t j = cy__obj_find ((uintptr_t) old);
    if (cy__obj_tab[j].addr == (uintptr_t) old) cy__obj_tab[j].state = CY_OBJ_EMPTY;
    free (old);
    cy__obj_quar[cy__obj_quar_head] = ptr;
    cy__obj_quar_head = (cy__obj_quar_head + 1) % CY_OBJ_QUARANTINE;
  } else {
    cy__obj_quar[(cy__obj_quar_head + cy__obj_quar_count) % CY_OBJ_QUARANTINE] = ptr;
    cy__obj_quar_count++;
  }
}

/* Liveness check before a dereference the compiler couldn't prove live.
   Throws use-after-free if the address is a known-dead (quarantined) object.
   A live or untracked address passes (untracked => lenient, no false positive). */
C2M_EXC_API void cy_obj_check (void *ptr, long line) {
  if (ptr == NULL) return; /* null is handled by the separate null guard */
  uintptr_t a = (uintptr_t) ptr;
  size_t i = cy__obj_find (a);
  if (cy__obj_tab[i].state == CY_OBJ_DEAD && cy__obj_tab[i].addr == a)
    cy_exc_throw (CY_EXC_RUNTIME, "use-after-free", NULL, (int) line);
}

#endif /* C2M_CYEXC_H */
