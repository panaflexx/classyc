#ifndef _GNU_SOURCE
#define _GNU_SOURCE /* dladdr */
#endif
#include <stdint.h>

#define C2M_STR_API
#include "cstring.h"
#define C2M_OBJ_API
#include "cobjarena.h"
#define C2M_DICT_API
#define DICT_CLASSYC_INTERNAL
#include "dict.h"
#define C2M_EXC_API
#include "cyexc.h"
#define C2M_REFLECT_API
#include "cyreflect.h"

/* ------------------------------------------------------------------ */
/*  Fiber / channel runtime (go/await/Chan, -ffibers).                   */
/*                                                                      */
/*  classyc-aot.sh compiles this file with -DCHANFIBERS (and            */
/*  -I ext/ccchan) when the program is built with -ffibers, which pulls */
/*  in the same cyfiber implementation that the JIT driver binds via    */
/*  its import_resolver (see src/cyfiber.c).  Programs compiled without */
/*  -ffibers never reference cy_* symbols, so nothing is linked in.     */
/* ------------------------------------------------------------------ */
#ifdef CHANFIBERS
#define CYFIBER_IMPLEMENTATION
#include "cyfiber.h"
#include "cyfiber-arena.h" /* per-fiber String/object arenas */
#endif

/* ------------------------------------------------------------------ */
/*  Stack traces for AOT programs: crashes (SIGSEGV, ...) and uncaught  */
/*  exceptions print the program's frames, named through dladdr (the    */
/*  executable is linked -rdynamic).  No source lines: those live in    */
/*  the DWARF of -g builds, for gdb.  Frames are followed through the   */
/*  frame records MIR code keeps; the walk stops after main.            */
/* ------------------------------------------------------------------ */
#if (defined(__linux__) || defined(__APPLE__)) && !defined(CLASSYC_NO_AOT_TRACE)
#include <dlfcn.h>
#include <signal.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <sys/ucontext.h>
#else
#include <ucontext.h>
#endif
#include "cstktr-demangle.h"

static void aot_tr_writes (const char *s) {
  ssize_t r = write (STDERR_FILENO, s, strlen (s));
  (void) r;
}

/* Runtime-internal frames above the program's (the exception runtime). */
static int aot_tr_runtime_name_p (const char *n) {
  return n == NULL || strncmp (n, "cy_", 3) == 0 || strncmp (n, "cy__", 4) == 0
         || strcmp (n, "_safety_trap") == 0 || strncmp (n, "aot_tr_", 7) == 0;
}

static int aot_tr_run_len, aot_tr_printed;
static const char *aot_tr_run_name;

static void aot_tr_flush_run (void) {
  if (aot_tr_run_len > 1) {
    char buf[64];
    snprintf (buf, sizeof (buf), "  ... repeated %d more times\n", aot_tr_run_len - 1);
    aot_tr_writes (buf);
  }
  aot_tr_run_len = 0;
}

/* Print the frame at PC; returns 1 once main has been printed. */
static int aot_tr_frame (uintptr_t pc, int ret_addr_p) {
  Dl_info info;
  const char *name = NULL, *lib = NULL;
  if (dladdr ((void *) (ret_addr_p ? pc - 1 : pc), &info) != 0) {
    name = info.dli_sname;
    lib = info.dli_fname;
  }
  if (aot_tr_run_len > 0 && name != NULL && name == aot_tr_run_name) {
    aot_tr_run_len++;
    return 0;
  }
  aot_tr_flush_run ();
  aot_tr_writes ("  at ");
  if (name != NULL) {
    aot_tr_writes (cstktr_demangle (name));
    aot_tr_writes ("()");
    if (lib != NULL && strstr (lib, ".so") != NULL) { /* a library frame */
      const char *base = lib;
      for (const char *p = lib; *p; p++)
        if (*p == '/') base = p + 1;
      aot_tr_writes ("  [");
      aot_tr_writes (base);
      aot_tr_writes ("]");
    }
  } else {
    char buf[40];
    snprintf (buf, sizeof (buf), "<native 0x%lx>", (unsigned long) pc);
    aot_tr_writes (buf);
  }
  aot_tr_writes ("\n");
  aot_tr_run_name = name;
  aot_tr_run_len = 1;
  aot_tr_printed++;
  return name != NULL && strcmp (name, "main") == 0;
}

/* Walk frame records from FP (0: from this call); SKIP_RUNTIME_P drops
   the exception runtime's own frames at the top. */
__attribute__ ((noinline)) static void aot_tr_walk (uintptr_t fp, int skip_runtime_p) {
  if (fp == 0) fp = (uintptr_t) __builtin_frame_address (0); /* a live record */
  for (int i = 0; i < 100000 && fp >= 0x1000 && (fp & (sizeof (void *) - 1)) == 0; i++) {
    uintptr_t *frame = (uintptr_t *) fp;
    uintptr_t next_fp = frame[0], ret = frame[1];
    if (ret == 0) break;
    if (skip_runtime_p) {
      Dl_info info;
      if (dladdr ((void *) (ret - 1), &info) != 0 && aot_tr_runtime_name_p (info.dli_sname)) {
        fp = next_fp;
        continue;
      }
      skip_runtime_p = 0;
    }
    if (aot_tr_printed >= 64) {
      aot_tr_flush_run ();
      aot_tr_writes ("  ... (more frames not shown)\n");
      break;
    }
    if (aot_tr_frame (ret, 1)) break;
    if (next_fp <= fp) break;
    fp = next_fp;
  }
  aot_tr_flush_run ();
}

/* Return addresses at the most recent original throw: a cleanup frame that
   catches and rethrows would otherwise hide the frames below it (bugs/032). */
#define AOT_TR_EXC_MAX 256
static _Thread_local uintptr_t aot_tr_exc_pcs[AOT_TR_EXC_MAX];
static _Thread_local int aot_tr_exc_npcs;

__attribute__ ((noinline)) static void aot_tr_exc_capture (void) {
  uintptr_t fp = (uintptr_t) __builtin_frame_address (0);
  int n = 0;
  while (n < AOT_TR_EXC_MAX && fp >= 0x1000 && (fp & (sizeof (void *) - 1)) == 0) {
    uintptr_t *frame = (uintptr_t *) fp;
    if (frame[1] == 0) break;
    aot_tr_exc_pcs[n++] = frame[1];
    if (frame[0] <= fp) break;
    fp = frame[0];
  }
  aot_tr_exc_npcs = n;
}

static void aot_tr_exc_hook (void) {
  int n = aot_tr_exc_npcs, skip_runtime_p = 1;
  aot_tr_exc_npcs = 0;
  aot_tr_run_len = aot_tr_printed = 0;
  if (n == 0) {
    aot_tr_walk (0, 1);
    return;
  }
  for (int i = 0; i < n; i++) {
    uintptr_t ret = aot_tr_exc_pcs[i];
    if (skip_runtime_p) {
      Dl_info info;
      if (dladdr ((void *) (ret - 1), &info) != 0 && aot_tr_runtime_name_p (info.dli_sname))
        continue;
      skip_runtime_p = 0;
    }
    if (aot_tr_printed >= 64) {
      aot_tr_flush_run ();
      aot_tr_writes ("  ... (more frames not shown)\n");
      break;
    }
    if (aot_tr_frame (ret, 1)) break;
  }
  aot_tr_flush_run ();
}

static void aot_tr_crash (int sig, siginfo_t *si, void *ucv) {
  static volatile sig_atomic_t busy = 0;
  uintptr_t pc = 0, fp = 0, lr = 0;
  char buf[96];
  if (busy) _exit (128 + sig);
  busy = 1;
#if defined(__linux__) && defined(__aarch64__)
  ucontext_t *uc = (ucontext_t *) ucv;
  pc = uc->uc_mcontext.pc;
  fp = uc->uc_mcontext.regs[29];
  lr = uc->uc_mcontext.regs[30];
#elif defined(__linux__) && defined(__x86_64__)
  ucontext_t *uc = (ucontext_t *) ucv;
  pc = uc->uc_mcontext.gregs[REG_RIP];
  fp = uc->uc_mcontext.gregs[REG_RBP];
#elif defined(__APPLE__) && defined(__aarch64__)
  ucontext_t *uc = (ucontext_t *) ucv;
  pc = uc->uc_mcontext->__ss.__pc;
  fp = uc->uc_mcontext->__ss.__fp;
  lr = uc->uc_mcontext->__ss.__lr;
#elif defined(__APPLE__) && defined(__x86_64__)
  ucontext_t *uc = (ucontext_t *) ucv;
  pc = uc->uc_mcontext->__ss.__rip;
  fp = uc->uc_mcontext->__ss.__rbp;
#endif
  fflush (stdout);
  snprintf (buf, sizeof (buf), "\n%s at 0x%lx\n",
            sig == SIGSEGV  ? "Segmentation fault (SIGSEGV)"
            : sig == SIGBUS ? "Bus error (SIGBUS)"
            : sig == SIGFPE ? "Floating-point exception (SIGFPE)"
            : sig == SIGILL ? "Illegal instruction (SIGILL)"
                            : "Aborted (SIGABRT)",
            (unsigned long) (si != NULL ? (uintptr_t) si->si_addr : 0));
  aot_tr_writes (buf);
  aot_tr_run_len = aot_tr_printed = 0;
  int done = pc != 0 && aot_tr_frame (pc, 0);
  if (!done && lr != 0 && fp >= 0x1000 && ((uintptr_t *) fp)[1] != lr) /* leaf callee */
    done = aot_tr_frame (lr, 1);
  if (!done) aot_tr_walk (fp, 0);
  else aot_tr_flush_run ();
  aot_tr_writes ("\n");
  signal (sig, SIG_DFL); /* re-raise: the usual exit status and core dump */
  raise (sig);
}

#if (defined(__GNUC__) || defined(__clang__)) && !defined(__APPLE__)
__attribute__ ((constructor (101)))
#else
__attribute__ ((constructor))
#endif
static void aot_tr_install (void) {
  static char altstack[64 * 1024]; /* a stack overflow still gets a trace */
  stack_t ss;
  struct sigaction sa;
  ss.ss_sp = altstack;
  ss.ss_size = sizeof (altstack);
  ss.ss_flags = 0;
  sigaltstack (&ss, NULL);
  memset (&sa, 0, sizeof (sa));
  sa.sa_sigaction = aot_tr_crash;
  sa.sa_flags = SA_SIGINFO | SA_RESETHAND | SA_ONSTACK;
  sigemptyset (&sa.sa_mask);
  sigaction (SIGSEGV, &sa, NULL);
  sigaction (SIGBUS, &sa, NULL);
  sigaction (SIGFPE, &sa, NULL);
  sigaction (SIGILL, &sa, NULL);
  sigaction (SIGABRT, &sa, NULL);
  cy__exc_trace_hook = aot_tr_exc_hook;
  cy__exc_capture_hook = aot_tr_exc_capture;
}
#endif

/* ------------------------------------------------------------------ */
/*  Stack-trace helpers for the self-hosted (ClassyC-compiled) build.   */
/*                                                                      */
/*  classyc-stacktrace.h normally bootstraps a manual stack walk with   */
/*  the GCC builtins __builtin_frame_address / __builtin_return_address. */
/*  ClassyC itself does not implement those builtins, so when the driver */
/*  is compiled by ClassyC it calls these host-compiled helpers instead. */
/*  Level 1 yields the frame / return address of the *caller*            */
/*  (cstktr_walk_frames), matching what the inline builtins produced.    */
/* ------------------------------------------------------------------ */
void *cstktr_caller_frame_address (void)  { return __builtin_frame_address (1); }
void *cstktr_caller_return_address (void) { return __builtin_return_address (1); }

float       mir_aot_ui2f  (uint64_t i)    { return (float) i; }
double      mir_aot_ui2d  (uint64_t i)    { return (double) i; }
long double mir_aot_ui2ld (uint64_t i)    { return (long double) i; }
int64_t     mir_aot_ld2i  (long double l) { return (int64_t) l; }
/* Remaining long-double helpers.  Only targets where long double is a
   distinct soft-float type (Linux aarch64: IEEE binary128) emit calls to
   these; GCC lowers the bodies to libgcc's __*tf* routines. */
long double mir_aot_i2ld  (int64_t i)     { return (long double) i; }
long double mir_aot_f2ld  (float f)       { return (long double) f; }
long double mir_aot_d2ld  (double d)      { return (long double) d; }
float       mir_aot_ld2f  (long double l) { return (float) l; }
double      mir_aot_ld2d  (long double l) { return (double) l; }
long double mir_aot_ldadd (long double a, long double b) { return a + b; }
long double mir_aot_ldsub (long double a, long double b) { return a - b; }
long double mir_aot_ldmul (long double a, long double b) { return a * b; }
long double mir_aot_lddiv (long double a, long double b) { return a / b; }
long double mir_aot_ldneg (long double a) { return -a; }
int64_t     mir_aot_ldeq  (long double a, long double b) { return a == b; }
int64_t     mir_aot_ldne  (long double a, long double b) { return a != b; }
int64_t     mir_aot_ldlt  (long double a, long double b) { return a < b; }
int64_t     mir_aot_ldge  (long double a, long double b) { return a >= b; }
int64_t     mir_aot_ldgt  (long double a, long double b) { return a > b; }
int64_t     mir_aot_ldle  (long double a, long double b) { return a <= b; }

/* ------------------------------------------------------------------ */
/*  seq_cst atomic builtins (mir-gen-atomic.c emits calls to these via  */
/*  the "mir.atomic_*" names, which b2obj maps to mir_aot_atomic_*).    */
/*  Same semantics as the JIT-side helpers: width-aware, seq_cst.       */
/* ------------------------------------------------------------------ */
uint64_t mir_aot_atomic_load (void *p, uint64_t size) {
    switch ((int) size) {
    case 1: return (uint64_t) __atomic_load_n ((uint8_t *) p, __ATOMIC_SEQ_CST);
    case 2: return (uint64_t) __atomic_load_n ((uint16_t *) p, __ATOMIC_SEQ_CST);
    case 4: return (uint64_t) __atomic_load_n ((uint32_t *) p, __ATOMIC_SEQ_CST);
    default: return __atomic_load_n ((uint64_t *) p, __ATOMIC_SEQ_CST);
    }
}

void mir_aot_atomic_store (void *p, uint64_t v, uint64_t size) {
    switch ((int) size) {
    case 1: __atomic_store_n ((uint8_t *) p, (uint8_t) v, __ATOMIC_SEQ_CST); break;
    case 2: __atomic_store_n ((uint16_t *) p, (uint16_t) v, __ATOMIC_SEQ_CST); break;
    case 4: __atomic_store_n ((uint32_t *) p, (uint32_t) v, __ATOMIC_SEQ_CST); break;
    default: __atomic_store_n ((uint64_t *) p, v, __ATOMIC_SEQ_CST); break;
    }
}

void mir_aot_atomic_fence (void) { __atomic_thread_fence (__ATOMIC_SEQ_CST); }

uint64_t mir_aot_atomic_xchg (void *p, uint64_t v, uint64_t size) {
    switch ((int) size) {
    case 1: return (uint64_t) __atomic_exchange_n ((uint8_t *) p, (uint8_t) v, __ATOMIC_SEQ_CST);
    case 2: return (uint64_t) __atomic_exchange_n ((uint16_t *) p, (uint16_t) v, __ATOMIC_SEQ_CST);
    case 4: return (uint64_t) __atomic_exchange_n ((uint32_t *) p, (uint32_t) v, __ATOMIC_SEQ_CST);
    default: return __atomic_exchange_n ((uint64_t *) p, v, __ATOMIC_SEQ_CST);
    }
}

#define MIR_AOT_ATOMIC_RMW(name, op)                                                     \
  uint64_t name (void *p, uint64_t v, uint64_t size) {                                   \
      switch ((int) size) {                                                              \
      case 1: return (uint64_t) op ((uint8_t *) p, (uint8_t) v, __ATOMIC_SEQ_CST);       \
      case 2: return (uint64_t) op ((uint16_t *) p, (uint16_t) v, __ATOMIC_SEQ_CST);     \
      case 4: return (uint64_t) op ((uint32_t *) p, (uint32_t) v, __ATOMIC_SEQ_CST);     \
      default: return op ((uint64_t *) p, v, __ATOMIC_SEQ_CST);                          \
      }                                                                                  \
  }

MIR_AOT_ATOMIC_RMW (mir_aot_atomic_fetch_add, __atomic_fetch_add)
MIR_AOT_ATOMIC_RMW (mir_aot_atomic_fetch_sub, __atomic_fetch_sub)
MIR_AOT_ATOMIC_RMW (mir_aot_atomic_fetch_and, __atomic_fetch_and)
MIR_AOT_ATOMIC_RMW (mir_aot_atomic_fetch_or,  __atomic_fetch_or)
MIR_AOT_ATOMIC_RMW (mir_aot_atomic_fetch_xor, __atomic_fetch_xor)

/* Returns previous *p.  Strong CAS, seq_cst. */
uint64_t mir_aot_atomic_cas (void *p, uint64_t expected, uint64_t desired, uint64_t size) {
    switch ((int) size) {
    case 1: {
        uint8_t e = (uint8_t) expected;
        __atomic_compare_exchange_n ((uint8_t *) p, &e, (uint8_t) desired, 0,
                                     __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        return (uint64_t) e;
    }
    case 2: {
        uint16_t e = (uint16_t) expected;
        __atomic_compare_exchange_n ((uint16_t *) p, &e, (uint16_t) desired, 0,
                                     __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        return (uint64_t) e;
    }
    case 4: {
        uint32_t e = (uint32_t) expected;
        __atomic_compare_exchange_n ((uint32_t *) p, &e, (uint32_t) desired, 0,
                                     __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        return (uint64_t) e;
    }
    default: {
        uint64_t e = expected;
        __atomic_compare_exchange_n ((uint64_t *) p, &e, desired, 0,
                                     __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
        return e;
    }
    }
}

#ifdef __APPLE__
#include <stdio.h>

FILE *__mir_stderr_ptr(void) { return stderr; }
FILE *__mir_stdout_ptr(void) { return stdout; }
FILE *__mir_stdin_ptr(void) { return stdin; }
#endif

/* ------------------------------------------------------------------ */
/*  Minimal va_arg / va_block_arg builtins for AOT binaries.          */
/*                                                                      */
/*  b2obj rewrites the internal MIR symbols mir.va_arg / mir.va_block_arg */
/*  to these external names.  The implementations below are the only    */
/*  pieces of the MIR core that most AOT programs actually need.        */
/*                                                                      */
/*  They are declared weak so that:                                     */
/*    • when you link ONLY the AOT runtime (the common case) you get    */
/*      the tiny definitions and a small binary;                        */
/*    • when you ALSO link libmir.a / mir.o the strong definitions from */
/*      the MIR library silently override these and there is no         */
/*      duplicate-symbol error.                                         */
/* ------------------------------------------------------------------ */

#if !defined(_WIN32)

#if defined(__aarch64__)

/* aarch64 va_list layout differs entirely from x86_64's — Apple's is a bare
   stack-pointer cursor (all varargs are passed on the stack), while Linux
   aarch64 (AAPCS64) uses the 5-field {__stack,__gr_top,__vr_top,__gr_offs,
   __vr_offs} struct.  Mirrors ext/mir/mir-aarch64.c's va_arg_builtin, which
   is only linked in via --with-mir; AOT binaries built without --with-mir
   need this weak fallback to match the real layout MIR's aarch64 codegen
   sets up in VA_START, or va_arg reads garbage stack offsets. */
#if defined(__APPLE__)
struct aarch64_va_list {
    uint64_t *arg_area;
};
#else
struct aarch64_va_list {
    void *__stack, *__gr_top, *__vr_top;
    int __gr_offs, __vr_offs;
};
#endif

__attribute__((weak))
void *va_arg_builtin (void *p, uint64_t t) {
    struct aarch64_va_list *va = p;
    int type = (int)t;                 /* MIR_type_t is a small enum */
    void *a;
#if defined(__APPLE__)
    a = va->arg_area;
    va->arg_area += (type == 10 /* MIR_T_LD */ && __SIZEOF_LONG_DOUBLE__ == 16) ? 2 : 1;
#else
    int fp_p = (type == 8 /* MIR_T_F */ || type == 9 /* MIR_T_D */ || type == 10 /* MIR_T_LD */);

    if (fp_p && va->__vr_offs < 0) {
        a = (char *) va->__vr_top + va->__vr_offs;
        va->__vr_offs += 16;
    } else if (!fp_p && va->__gr_offs < 0) {
        a = (char *) va->__gr_top + va->__gr_offs;
        va->__gr_offs += 8;
    } else {
        if (type == 10 /* MIR_T_LD */ && __SIZEOF_LONG_DOUBLE__ == 16)
            va->__stack = (void *) (((uint64_t) va->__stack + 15) / 16 * 16);
        a = va->__stack;
        va->__stack = (char *) va->__stack + (type == 10 && __SIZEOF_LONG_DOUBLE__ == 16 ? 16 : 8);
    }
#endif
    return a;
}

__attribute__((weak))
void va_block_arg_builtin (void *res, void *p, size_t s, uint64_t ncase) {
    struct aarch64_va_list *va = p;
    (void) ncase;
#if defined(__APPLE__)
    void *a = (void *) va->arg_area;
    if (s <= 2 * 8) {
        va->arg_area += (s + sizeof (uint64_t) - 1) / sizeof (uint64_t);
    } else {
        a = *(void **) a;
        va->arg_area++;
    }
    if (res != NULL) memcpy (res, a, s);
#else
    void *a;
    long size = (long) ((s + 7) / 8 * 8);

    if (size <= 2 * 8 && va->__gr_offs + size > 0) { /* not enough regs to pass: */
        a = va->__stack;
        va->__stack = (char *) va->__stack + size;
        va->__gr_offs += (int) size;
        if (res != NULL) memcpy (res, a, s);
        return;
    }
    if (size > 2 * 8) size = 8;
    if (va->__gr_offs < 0) {
        a = (char *) va->__gr_top + va->__gr_offs;
        va->__gr_offs += (int) size;
    } else {
        a = va->__stack;
        va->__stack = (char *) va->__stack + size;
    }
    if (s > 2 * 8) a = *(void **) a; /* address */
    if (res != NULL) memcpy (res, a, s);
#endif
}

#else /* !__aarch64__: x86_64 System V */

struct x86_64_va_list {
    uint32_t gp_offset, fp_offset;
    uint64_t *overflow_arg_area, *reg_save_area;
};

__attribute__((weak))
void *va_arg_builtin (void *p, uint64_t t) {
    struct x86_64_va_list *va = p;
    int type = (int)t;                 /* MIR_type_t is a small enum */
    int fp_p = (type == 8 /* MIR_T_F */ || type == 9 /* MIR_T_D */);
    void *a;

    if (fp_p && va->fp_offset <= 160) {
        a = (char *) va->reg_save_area + va->fp_offset;
        va->fp_offset += 16;
    } else if (!fp_p && type != 10 /* MIR_T_LD */ && va->gp_offset <= 40) {
        a = (char *) va->reg_save_area + va->gp_offset;
        va->gp_offset += 8;
    } else {
        a = va->overflow_arg_area;
        va->overflow_arg_area += (type == 10 /* MIR_T_LD */ ? 2 : 1);
    }
    return a;
}

__attribute__((weak))
void va_block_arg_builtin (void *res, void *p, size_t s, uint64_t ncase) {
    /* For the vast majority of AOT-generated vararg calls (printf etc.)
       the simple overflow path is sufficient.  We still do the correct
       size rounding so that va_arg continues to work after a block arg. */
    struct x86_64_va_list *va = p;
    size_t size = ((s + 7) / 8) * 8;
    void *a = va->overflow_arg_area;
    if (res != NULL) memcpy (res, a, s);
    va->overflow_arg_area += size / 8;
}

#endif /* __aarch64__ */

#else
/* Win32 / MinGW – provide the _WIN32 versions if you ever need AOT on Windows */
struct x86_64_va_list {
    uint64_t *arg_area;
};

__attribute__((weak))
void *va_arg_builtin (void *p, uint64_t t) {
    struct x86_64_va_list *va = p;
    void *a = va->arg_area;
    va->arg_area++;
    return a;
}

__attribute__((weak))
void va_block_arg_builtin (void *res, void *p, size_t s, uint64_t ncase MIR_UNUSED) {
    struct x86_64_va_list *va = p;
    void *a = s <= 8 ? va->arg_area : *(void **) va->arg_area;
    if (res != NULL) memcpy (res, a, s);
    va->arg_area++;
}
#endif
