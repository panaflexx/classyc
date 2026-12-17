/* classyc-stacktrace.h — Decorated stack trace for ClassyC JIT crashes.
   Single-header library.  Include exactly once in the driver translation unit.

   Provides:
     classyc_stacktrace()           — walk + print trace (GDB-callable)
     classyc_install_crash_handlers — install SIGSEGV/SIGABRT/etc. handlers
     classyc_register_jit_funcs     — populate registry from MIR context

   Output format (Java / C#-style):

     === ClassyC Stack Trace ===
     Signal: Segmentation fault (SIGSEGV) at 0x0000000000000000

       at Point.Sum(Point* this, int x)  [point.cy:26]
       at main()  [point.cy:45]

     === End Stack Trace ===

   Each frame shows the line it is executing (MIR line map, -g); the walk
   stops where JIT code was entered from the driver.  Uncaught exceptions
   print the same frames through classyc_exc_stacktrace.

   Copyright (C) 2025 ClassyC project.  */

#ifndef CLASSYC_STACKTRACE_H
#define CLASSYC_STACKTRACE_H

/* ------------------------------------------------------------------ */
/*  Platform gate                                                      */
/* ------------------------------------------------------------------ */
#if defined(__unix__) || defined(__APPLE__)

#include <dlfcn.h> /* dladdr: the includer defines _GNU_SOURCE first */
#include <signal.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <unistd.h>

/* We need ucontext for extracting frame/instruction pointers from the
   signal context.  On macOS this is in <sys/ucontext.h>. */
#if defined(__APPLE__)
#include <sys/ucontext.h>
#else
#include <ucontext.h>
#endif

/* mir.h gives us MIR_context_t, MIR_module_t, MIR_func_t, etc. */
#include "mir.h"
#if !MIR_NO_DBINFO
#include "mir-dbinfo.h"
#endif

/* ------------------------------------------------------------------ */
/*  Configuration                                                      */
/* ------------------------------------------------------------------ */
#define CSTKTR_MAX_FRAMES   64      /* frames printed (runs count once) */
#define CSTKTR_MAX_WALK     100000  /* frame records followed */
#define CSTKTR_MAX_FUNCS    4096
#define CSTKTR_MAX_PARAMS   16
#define CSTKTR_NAME_BUF     512

/* ------------------------------------------------------------------ */
/*  Per-function registry entry                                        */
/* ------------------------------------------------------------------ */
typedef struct {
    const char *name;       /* parameter name (may be NULL) */
    const char *type_name;  /* type as string ("int", "Point*", …) */
} cstktr_param_t;

typedef struct {
    uintptr_t code_start;
    uintptr_t code_end;       /* exclusive */
    const char *display_name; /* "ClassName.Method" or plain "funcname" */
    const char *mir_name;     /* raw mangled MIR name */
    const char *source_file;  /* source file path, NULL = unknown */
    uint32_t first_line;      /* first source line in function body */
    uint32_t num_params;
    cstktr_param_t params[CSTKTR_MAX_PARAMS];
    MIR_module_t mod;         /* for the line map / source files at print time */
    MIR_func_t func;
} cstktr_func_t;

/* ------------------------------------------------------------------ */
/*  Global registry (populated before execution, read-only at runtime) */
/* ------------------------------------------------------------------ */
static cstktr_func_t *cstktr_table     = NULL;
static size_t          cstktr_count    = 0;
static size_t          cstktr_cap      = 0;

/* Stash the MIR context so the crash handler can re-scan for lazily
   generated functions that weren't present at registration time. */
static MIR_context_t   cstktr_mir_ctx  = NULL;

/* ------------------------------------------------------------------ */
/*  Async-signal-safe write helpers (write(2) to stderr only)          */
/* ------------------------------------------------------------------ */
/* Suppress warn_unused_result on write() inside a signal handler. */
static inline void cstktr_wr(const void *buf, size_t n) {
    ssize_t r = write(STDERR_FILENO, buf, n);
    (void)r;
}

static void cstktr_writes(const char *s) {
    if (s == NULL) return;
    size_t n = 0;
    while (s[n]) n++;
    cstktr_wr(s, n);
}

static void cstktr_writec(char c) { cstktr_wr(&c, 1); }

static void cstktr_write_uint(uint64_t v) {
    char buf[20];
    int i = 0;
    if (v == 0) { cstktr_writec('0'); return; }
    while (v) { buf[i++] = '0' + (char)(v % 10); v /= 10; }
    while (--i >= 0) cstktr_writec(buf[i]);
}

static void cstktr_write_hex(uint64_t v) {
    static const char hex[] = "0123456789abcdef";
    char buf[18];
    buf[0] = '0'; buf[1] = 'x';
    for (int i = 15; i >= 0; i--) { buf[2 + (15 - i)] = hex[(v >> (i * 4)) & 0xf]; }
    cstktr_wr(buf, 18);
}

#include "cstktr-demangle.h" /* cstktr_demangle: shared with the AOT runtime */

/* ------------------------------------------------------------------ */
/*  Registry management                                                */
/* ------------------------------------------------------------------ */
static void cstktr_ensure_cap(size_t need) {
    if (cstktr_count + need <= cstktr_cap) return;
    size_t nc = cstktr_cap ? cstktr_cap * 2 : 256;
    while (nc < cstktr_count + need) nc *= 2;
    cstktr_func_t *nb = (cstktr_func_t *)realloc(cstktr_table, nc * sizeof(cstktr_func_t));
    if (nb == NULL) return; /* best effort */
    cstktr_table = nb;
    cstktr_cap = nc;
}

/* Compare for qsort by code_start ascending. */
static int cstktr_cmp(const void *a, const void *b) {
    const cstktr_func_t *fa = (const cstktr_func_t *)a;
    const cstktr_func_t *fb = (const cstktr_func_t *)b;
    if (fa->code_start < fb->code_start) return -1;
    if (fa->code_start > fb->code_start) return 1;
    return 0;
}

/* Lookup: find the entry whose [code_start, code_end) contains `pc`. */
static const cstktr_func_t *cstktr_lookup_registered(uintptr_t pc) {
    if (cstktr_table == NULL || cstktr_count == 0) return NULL;
    /* Binary search for the last entry with code_start <= pc. */
    size_t lo = 0, hi = cstktr_count;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        if (cstktr_table[mid].code_start <= pc)
            lo = mid + 1;
        else
            hi = mid;
    }
    if (lo == 0) return NULL;
    const cstktr_func_t *e = &cstktr_table[lo - 1];
    if (pc >= e->code_start && pc < e->code_end) return e;
    return NULL;
}

/* Quick linear scan of MIR modules for a function containing `pc`.
   Used as a fallback when the sorted table has no match (lazy gen). */
static MIR_func_t cstktr_lazy_lookup(uintptr_t pc, MIR_module_t *mod_out) {
    if (cstktr_mir_ctx == NULL) return NULL;
    DLIST(MIR_module_t) *mlist = MIR_get_module_list(cstktr_mir_ctx);
    for (MIR_module_t mod = DLIST_HEAD(MIR_module_t, *mlist); mod != NULL;
         mod = DLIST_NEXT(MIR_module_t, mod)) {
        for (MIR_item_t item = DLIST_HEAD(MIR_item_t, mod->items); item != NULL;
             item = DLIST_NEXT(MIR_item_t, item)) {
            if (item->item_type != MIR_func_item) continue;
            MIR_func_t func = item->u.func;
            if (func->machine_code == NULL || func->machine_code_len == 0) continue;
            uintptr_t start = (uintptr_t)func->machine_code;
            uintptr_t end   = start + func->machine_code_len;
            if (pc >= start && pc < end) { *mod_out = mod; return func; }
        }
    }
    return NULL;
}

/* ------------------------------------------------------------------ */
/*  Type-name helper for dbinfo types                                  */
/* ------------------------------------------------------------------ */
#if !MIR_NO_DBINFO
/* Small buffer pool so we can return a few type-name strings without
   dynamic allocation (we only need up to CSTKTR_MAX_PARAMS at a time). */
static char cstktr_type_bufs[CSTKTR_MAX_PARAMS][128];
static int cstktr_type_buf_idx = 0;

static const char *cstktr_type_name(MIR_module_t mod, MIR_dbtype_id_t id) {
    if (mod == NULL || mod->dbtypes == NULL || id == 0) return "?";
    if (id >= mod->dbtypes->num_types) return "?";
    MIR_dbtype_t *dt = &mod->dbtypes->types[id];

    /* Chase qualifiers and unnamed typedefs to get a presentable name.  A
       named typedef is the name the programmer wrote (String is
       `typedef char *String`), so it stops the chase. */
    int depth = 0;
    int ptr_depth = 0;
    while (dt && depth++ < 8) {
        if (dt->kind == MIR_DBT_TYPEDEF && dt->name != NULL) break;
        if (dt->kind == MIR_DBT_CONST || dt->kind == MIR_DBT_VOLATILE
            || dt->kind == MIR_DBT_TYPEDEF || dt->kind == MIR_DBT_RESTRICT) {
            MIR_dbtype_id_t tid = dt->u.ref.target_id;
            if (tid == 0 || tid >= mod->dbtypes->num_types) break;
            dt = &mod->dbtypes->types[tid];
            continue;
        }
        if (dt->kind == MIR_DBT_PTR) {
            ptr_depth++;
            MIR_dbtype_id_t tid = dt->u.ref.target_id;
            if (tid == 0 || tid >= mod->dbtypes->num_types) break;
            dt = &mod->dbtypes->types[tid];
            continue;
        }
        break;
    }

    const char *base = "?";
    if (dt != NULL) {
        if (dt->name != NULL)
            base = dt->name;
        else if (dt->kind == MIR_DBT_BASE && dt->name != NULL)
            base = dt->name;
        else if (dt->kind == MIR_DBT_VOID || (dt->kind == MIR_DBT_BASE && dt->byte_size == 0))
            base = "void";
    }

    char *buf = cstktr_type_bufs[cstktr_type_buf_idx % CSTKTR_MAX_PARAMS];
    cstktr_type_buf_idx++;
    size_t off = 0;
    size_t blen = strlen(base);
    if (blen + (size_t)ptr_depth + 1 >= sizeof(cstktr_type_bufs[0]))
        return base; /* too long, just use base */
    memcpy(buf + off, base, blen); off += blen;
    for (int i = 0; i < ptr_depth; i++) buf[off++] = '*';
    buf[off] = '\0';
    return buf;
}
#endif /* !MIR_NO_DBINFO */

/* ------------------------------------------------------------------ */
/*  Populate registry from a MIR context (JIT path)                    */
/*                                                                     */
/*  Call this after MIR_link but before executing user code.            */
/* ------------------------------------------------------------------ */
/* Describe FUNC (of MOD) in E.  INTERN copies the reused name buffers
   (registry entries); the lazy single-frame lookup skips that. */
static void cstktr_fill(cstktr_func_t *e, MIR_module_t mod, MIR_func_t func, int intern) {
    memset(e, 0, sizeof(*e));

    e->code_start = (uintptr_t)func->machine_code;
    e->code_end   = (uintptr_t)func->machine_code + func->machine_code_len;
    e->mir_name   = func->name;
    e->display_name = cstktr_demangle(func->name);
    e->mod = mod;
    e->func = func;
    /* The demangle buffer is reused, so we need to intern the string. */
    if (intern && e->display_name == cstktr_demangle_buf) {
        size_t len = strlen(cstktr_demangle_buf);
        char *copy = (char *)malloc(len + 1);
        if (copy) { memcpy(copy, cstktr_demangle_buf, len + 1); e->display_name = copy; }
        else e->display_name = func->name;
    }

    /* Source file + first line: scan instructions for the first one
       that has source location info. */
    e->source_file = NULL;
    e->first_line = 0;
    for (MIR_insn_t insn = DLIST_HEAD(MIR_insn_t, func->insns);
         insn != NULL; insn = DLIST_NEXT(MIR_insn_t, insn)) {
        if (insn->source_line != 0) {
            e->first_line = insn->source_line;
            if (insn->source_file_id > 0
                && insn->source_file_id <= mod->num_source_files
                && mod->source_files != NULL) {
                e->source_file = mod->source_files[insn->source_file_id];
            }
            break;
        }
    }

    /* Parameter info from dbinfo when available. */
    e->num_params = 0;
#if !MIR_NO_DBINFO
    cstktr_type_buf_idx = 0;
    if (func->dbinfo != NULL && func->dbinfo->num_vars > 0) {
        for (uint32_t vi = 0; vi < func->dbinfo->num_vars && e->num_params < CSTKTR_MAX_PARAMS; vi++) {
            MIR_dbvar_t *dv = &func->dbinfo->vars[vi];
            if (!dv->is_param) continue;
            cstktr_param_t *pp = &e->params[e->num_params++];
            pp->name = dv->source_name;
            pp->type_name = cstktr_type_name(mod, dv->type_id);
            /* Intern type_name since buffer is reused */
            if (intern && pp->type_name >= cstktr_type_bufs[0]
                && pp->type_name < cstktr_type_bufs[CSTKTR_MAX_PARAMS] + 128) {
                size_t len = strlen(pp->type_name);
                char *copy = (char *)malloc(len + 1);
                if (copy) { memcpy(copy, pp->type_name, len + 1); pp->type_name = copy; }
                else pp->type_name = "?";
            }
        }
    }
#endif
}

static void classyc_register_jit_funcs(MIR_context_t ctx) {
    DLIST(MIR_module_t) *mlist = MIR_get_module_list(ctx);
    MIR_module_t mod;

    for (mod = DLIST_HEAD(MIR_module_t, *mlist); mod != NULL;
         mod = DLIST_NEXT(MIR_module_t, mod)) {
        MIR_item_t item;
        for (item = DLIST_HEAD(MIR_item_t, mod->items); item != NULL;
             item = DLIST_NEXT(MIR_item_t, item)) {
            if (item->item_type != MIR_func_item) continue;
            MIR_func_t func = item->u.func;
            if (func->machine_code == NULL || func->machine_code_len == 0) continue;

            cstktr_ensure_cap(1);
            cstktr_fill(&cstktr_table[cstktr_count], mod, func, 1);
            cstktr_count++;
        }
    }

    /* Sort by code_start for binary search. */
    if (cstktr_count > 1)
        qsort(cstktr_table, cstktr_count, sizeof(cstktr_func_t), cstktr_cmp);
}

/* Registered entry for PC, else one built on the fly for a function
   generated after registration (-el / lazy BB). */
static cstktr_func_t cstktr_scratch;
static const cstktr_func_t *cstktr_lookup(uintptr_t pc) {
    const cstktr_func_t *e = cstktr_lookup_registered(pc);
    if (e != NULL) return e;
    MIR_module_t mod = NULL;
    MIR_func_t func = cstktr_lazy_lookup(pc, &mod);
    if (func == NULL) return NULL;
    memset(&cstktr_scratch, 0, sizeof(cstktr_scratch));
    cstktr_fill(&cstktr_scratch, mod, func, 0);
    return &cstktr_scratch;
}

/* Source line (and file) executing at PC in E's function, from the MIR
   line map; 0 when the function has none (compiled without -g). */
static uint32_t cstktr_pc_line(const cstktr_func_t *e, uintptr_t pc, const char **file) {
#if !MIR_NO_DBINFO
    MIR_func_t f = e->func;
    if (f == NULL || f->dbinfo == NULL || f->dbinfo->line_map == NULL) return 0;
    const MIR_line_map_t *lm = f->dbinfo->line_map;
    uintptr_t off = pc - (uintptr_t)f->machine_code;
    const MIR_line_map_entry_t *best = NULL;
    for (uint32_t i = 0; i < lm->num_entries; i++) {
        if (lm->entries[i].pc_offset > off) break;
        best = &lm->entries[i];
    }
    if (best == NULL) return e->first_line; /* prologue: the function's own line */
    if (e->mod != NULL && best->source_file_id > 0
        && best->source_file_id <= e->mod->num_source_files && e->mod->source_files != NULL)
        *file = e->mod->source_files[best->source_file_id];
    return best->source_line;
#else
    (void)e; (void)pc; (void)file;
    return 0;
#endif
}

/* ------------------------------------------------------------------ */
/*  Print one stack frame                                              */
/*                                                                     */
/*  RET_ADDR_P: PC is a return address, so look up the call before it. */
/* ------------------------------------------------------------------ */
static void cstktr_print_frame(uintptr_t pc, int ret_addr_p) {
    cstktr_writes("  at ");

    const cstktr_func_t *e = cstktr_lookup(pc);
    if (e == NULL) {
        /* Native code (libc, the runtime): its exported symbol, if any. */
        Dl_info info;
        if (dladdr((void *)(ret_addr_p ? pc - 1 : pc), &info) != 0 && info.dli_sname != NULL) {
            cstktr_writes(info.dli_sname);
            if (info.dli_fname != NULL) {
                const char *base = info.dli_fname;
                for (const char *p = base; *p; p++) if (*p == '/') base = p + 1;
                cstktr_writes("  [");
                cstktr_writes(base);
                cstktr_writec(']');
            }
        } else {
            cstktr_writes("<native ");
            cstktr_write_hex(pc);
            cstktr_writec('>');
        }
        cstktr_writec('\n');
        return;
    }
    cstktr_writes(e->display_name);
    cstktr_writec('(');
    for (uint32_t i = 0; i < e->num_params; i++) {
        if (i > 0) cstktr_writes(", ");
        if (e->params[i].type_name) {
            cstktr_writes(e->params[i].type_name);
            cstktr_writec(' ');
        }
        cstktr_writes(e->params[i].name ? e->params[i].name : "?");
    }
    cstktr_writec(')');
    const char *file = e->source_file;
    uint32_t line = cstktr_pc_line(e, ret_addr_p ? pc - 1 : pc, &file);
    if (file != NULL) {
        /* Print only the basename for brevity. */
        const char *base = file;
        for (const char *p = file; *p; p++) if (*p == '/') base = p + 1;
        cstktr_writes("  [");
        cstktr_writes(base);
        if (line != 0) {
            cstktr_writec(':');
            cstktr_write_uint(line);
        }
        cstktr_writec(']');
    }
    cstktr_writec('\n');
}

/* ------------------------------------------------------------------ */
/*  Signal name helper                                                 */
/* ------------------------------------------------------------------ */
/* CY_MEM_STATS=2 (include/cyexc.h): "file:line (function)" for the call
   that returned to PC, the site of a `new` still alive at exit. */
static void classyc_mem_where(void *pc, char *buf, size_t n) {
    uintptr_t at = (uintptr_t)pc - 1;
    const cstktr_func_t *e = cstktr_lookup(at);
    const char *file = NULL;
    uint32_t line;
    if (e == NULL) { buf[0] = '\0'; return; }
    line = cstktr_pc_line(e, at, &file);
    if (file == NULL) file = e->source_file;
    if (file == NULL || line == 0)
        snprintf(buf, n, "%s (build with -g for the line)",
                 e->display_name != NULL ? e->display_name : "?");
    else
        snprintf(buf, n, "%s:%u (%s)", file, (unsigned)line,
                 e->display_name != NULL ? e->display_name : "?");
}

static const char *cstktr_signame(int sig) {
    switch (sig) {
    case SIGSEGV: return "Segmentation fault (SIGSEGV)";
    case SIGABRT: return "Aborted (SIGABRT)";
    case SIGBUS:  return "Bus error (SIGBUS)";
    case SIGFPE:  return "Floating-point exception (SIGFPE)";
    case SIGILL:  return "Illegal instruction (SIGILL)";
    default:      return "Unknown signal";
    }
}

/* ------------------------------------------------------------------ */
/*  Frame-pointer walking (platform-specific)                          */
/* ------------------------------------------------------------------ */

/* Extract (frame_pointer, instruction_pointer) from a ucontext. */
static void cstktr_get_context_regs(void *uc_void, uintptr_t *out_fp, uintptr_t *out_ip) {
    *out_fp = 0; *out_ip = 0;
    if (uc_void == NULL) return;

#if defined(__APPLE__) && defined(__x86_64__)
    ucontext_t *uc = (ucontext_t *)uc_void;
    *out_ip = (uintptr_t)uc->uc_mcontext->__ss.__rip;
    *out_fp = (uintptr_t)uc->uc_mcontext->__ss.__rbp;
#elif defined(__APPLE__) && defined(__aarch64__)
    ucontext_t *uc = (ucontext_t *)uc_void;
    *out_ip = (uintptr_t)uc->uc_mcontext->__ss.__pc;
    *out_fp = (uintptr_t)uc->uc_mcontext->__ss.__fp;
#elif defined(__linux__) && defined(__x86_64__)
    ucontext_t *uc = (ucontext_t *)uc_void;
    /* REG_RIP=16, REG_RBP=10 — use numeric values to avoid _GNU_SOURCE dependency. */
    *out_ip = (uintptr_t)uc->uc_mcontext.gregs[16]; /* REG_RIP */
    *out_fp = (uintptr_t)uc->uc_mcontext.gregs[10]; /* REG_RBP */
#elif defined(__linux__) && defined(__aarch64__)
    ucontext_t *uc = (ucontext_t *)uc_void;
    *out_ip = (uintptr_t)uc->uc_mcontext.pc;
    *out_fp = (uintptr_t)uc->uc_mcontext.regs[29];   /* x29 = FP */
#else
    (void)uc_void;  /* unsupported architecture — no context extraction */
#endif
}

/* Check whether `addr` looks like it belongs to a JIT function. */
static int cstktr_is_jit_addr(uintptr_t addr) {
    MIR_module_t mod;
    if (cstktr_lookup_registered(addr) != NULL) return 1;
    return cstktr_lazy_lookup(addr, &mod) != NULL;
}

/* Scan the raw stack for return addresses that fall inside known JIT
   function ranges.  MIR-generated code does not maintain a frame-pointer
   chain, but every CALL instruction pushes a return address onto the
   stack.  We walk upward from RSP and collect words that look like
   return addresses into JIT code.

   This is a heuristic — it may include false positives (stale return
   addresses from completed calls), but in practice the signal fires at
   the point of the fault and the stack above it is intact. */
static int cstktr_scan_stack(uintptr_t sp, uintptr_t faulting_ip,
                              uintptr_t *out, int max_out) {
    int found = 0;
    /* We already printed the faulting IP; skip it in the scan. */
    uintptr_t skip = faulting_ip;
    /* Scan a reasonable range of the stack (512 slots ≈ 4 KB). */
    const int MAX_SCAN = 512;
    for (int i = 0; i < MAX_SCAN && found < max_out; i++) {
        uintptr_t *slot = (uintptr_t *)(sp + (uintptr_t)i * sizeof(uintptr_t));
        /* Cheap validity check: the address must be in a plausible code range. */
        uintptr_t val = *slot;
        if (val < 0x10000 || val == skip) continue;
        if (cstktr_is_jit_addr(val)) {
            /* Avoid duplicates from the same function (can happen with inlining). */
            int dup = 0;
            for (int j = 0; j < found; j++)
                if (out[j] == val) { dup = 1; break; }
            if (!dup) {
                out[found++] = val;
                skip = val; /* don't match the same word again */
            }
        }
    }
    return found;
}

/* Link register from a ucontext (0 where calls push the return address).
   A crash in a leaf function that keeps no frame record (strlen ...) has
   its caller only here. */
static uintptr_t cstktr_get_lr(void *uc_void) {
    if (uc_void == NULL) return 0;
#if defined(__APPLE__) && defined(__aarch64__)
    return (uintptr_t)((ucontext_t *)uc_void)->uc_mcontext->__ss.__lr;
#elif defined(__linux__) && defined(__aarch64__)
    return (uintptr_t)((ucontext_t *)uc_void)->uc_mcontext.regs[30];
#else
    return 0;
#endif
}

/* Get the stack pointer from a ucontext. */
static uintptr_t cstktr_get_sp(void *uc_void) {
    if (uc_void == NULL) return 0;
#if defined(__APPLE__) && defined(__x86_64__)
    return (uintptr_t)((ucontext_t *)uc_void)->uc_mcontext->__ss.__rsp;
#elif defined(__APPLE__) && defined(__aarch64__)
    return (uintptr_t)((ucontext_t *)uc_void)->uc_mcontext->__ss.__sp;
#elif defined(__linux__) && defined(__x86_64__)
    return (uintptr_t)((ucontext_t *)uc_void)->uc_mcontext.gregs[15]; /* REG_RSP */
#elif defined(__linux__) && defined(__aarch64__)
    return (uintptr_t)((ucontext_t *)uc_void)->uc_mcontext.sp;
#else
    return 0;
#endif
}

/* Frame output with runs of one return address (recursion) collapsed. */
static uintptr_t cstktr_run_pc;
static int cstktr_run_len, cstktr_printed;
static void cstktr_flush_run(void) {
    if (cstktr_run_len > 1) {
        cstktr_writes("  ... repeated ");
        cstktr_write_uint((uint64_t)(cstktr_run_len - 1));
        cstktr_writes(" more times\n");
    }
    cstktr_run_len = 0;
}
static void cstktr_emit(uintptr_t pc, int ret_addr_p) {
    if (cstktr_run_len > 0 && pc == cstktr_run_pc) { cstktr_run_len++; return; }
    cstktr_flush_run();
    cstktr_print_frame(pc, ret_addr_p);
    cstktr_printed++;
    cstktr_run_pc = pc;
    cstktr_run_len = 1;
}

/* Walk the frame-pointer chain starting from (fp, ip).
   If fp/ip are 0, start from the current call frame.
   uc_raw is the raw ucontext pointer (for stack scanning).
   Native frames above the first JIT frame (a crash inside libc, say) are
   printed unless SKIP_NATIVE_TOP_P (the exception runtime's own frames).
   The walk ends at the first native frame after JIT code: that is the
   driver's call into the program. */
static void cstktr_walk_frames(uintptr_t start_fp, uintptr_t start_ip,
                                void *uc_raw, int skip_native_top_p) {
    uintptr_t fp, ip;

    if (start_fp != 0) {
        fp = start_fp;
        ip = start_ip;
    } else {
        /* Called from GDB or user code — start from here. */
#if defined(__GNUC__) || defined(__clang__)
        fp = (uintptr_t)__builtin_frame_address(0);
        ip = (uintptr_t)__builtin_return_address(0);
#else
        /* Self-hosted build: ClassyC does not implement
           __builtin_frame_address / __builtin_return_address.  Use the
           host-compiled runtime helpers (src/mir-aot-runtime.c) instead.
           They read the frame/return address of *this* caller. */
        extern void *cstktr_caller_frame_address(void);
        extern void *cstktr_caller_return_address(void);
        fp = (uintptr_t)cstktr_caller_frame_address();
        ip = (uintptr_t)cstktr_caller_return_address();
#endif
    }

    int nframes = 0, seen_jit = 0;
    cstktr_run_len = 0;
    cstktr_printed = 0;
    uintptr_t lr_frame = 0;

    /* The faulting IP (from signal context) is the first frame. */
    if (start_ip != 0) {
        seen_jit = cstktr_is_jit_addr(ip);
        cstktr_emit(ip, 0);
        nframes++;
        /* Fault in native code called from JIT code: if the callee kept
           no frame record its JIT caller is only in the link register. */
        uintptr_t lr = cstktr_get_lr(uc_raw);
        if (!seen_jit && lr != 0 && cstktr_is_jit_addr(lr)) {
            uintptr_t *frame = (fp >= 0x1000 && (fp & (sizeof(void *) - 1)) == 0)
                                 ? (uintptr_t *)fp : NULL;
            if (frame == NULL || frame[1] != lr) {
                seen_jit = 1;
                lr_frame = lr;
                cstktr_emit(lr, 1);
                nframes++;
            }
        }
    }

    /* Try 1: frame-pointer chain (MIR code keeps frame records). */
    for (int i = 0; i < CSTKTR_MAX_WALK && fp != 0; i++) {
        if (cstktr_printed >= CSTKTR_MAX_FRAMES) {
            cstktr_flush_run();
            cstktr_writes("  ... (more frames not shown)\n");
            break;
        }
        if (fp < 0x1000 || (fp & (sizeof(void *) - 1)) != 0) break;

        uintptr_t *frame = (uintptr_t *)fp;
        uintptr_t next_fp  = frame[0];
        uintptr_t ret_addr = frame[1];

        if (ret_addr == 0) break;
        if (ret_addr == lr_frame) {
            /* already printed from the link register */
        } else if (cstktr_is_jit_addr(ret_addr)) {
            seen_jit = 1;
            cstktr_emit(ret_addr, 1);
            nframes++;
        } else if (seen_jit) {
            break; /* back in the driver: the program's frames are done */
        } else if (!skip_native_top_p) {
            cstktr_emit(ret_addr, 1);
            nframes++;
        }

        if (next_fp <= fp) break;
        fp = next_fp;
    }

    /* Try 2: no frame chain into JIT code (frame pointers omitted): scan
       the raw stack for return addresses inside JIT functions. */
    if (!seen_jit && (cstktr_count > 0 || cstktr_mir_ctx != NULL)) {
        uintptr_t sp = uc_raw ? cstktr_get_sp(uc_raw) : 0;
        if (sp == 0 && start_fp != 0) sp = start_fp;  /* rough estimate */
        if (sp == 0) sp = (uintptr_t)__builtin_frame_address(0);
        if (sp != 0) {
            uintptr_t addrs[CSTKTR_MAX_FRAMES];
            int nfound = cstktr_scan_stack(sp, start_ip, addrs, CSTKTR_MAX_FRAMES);
            if (nfound > 0) {
                cstktr_writes("  --- call chain (recovered from stack) ---\n");
                for (int i = 0; i < nfound; i++) {
                    cstktr_emit(addrs[i], 1);
                    nframes++;
                }
            }
        }
    }

    cstktr_flush_run();
    if (nframes == 0) {
        cstktr_writes("  <no frames recovered>\n");
    }
}

/* ------------------------------------------------------------------ */
/*  Public: print a decorated stack trace — callable from GDB          */
/*                                                                     */
/*  Usage in GDB:  call classyc_stacktrace()                           */
/* ------------------------------------------------------------------ */
__attribute__((used, visibility("default")))
void classyc_stacktrace(void) {
    cstktr_writes("\n\033[1;31m=== ClassyC Stack Trace ===\033[0m\n");
    cstktr_walk_frames(0, 0, NULL, 0);
    cstktr_writes("\033[1;31m=== End Stack Trace ===\033[0m\n\n");
}

/* The stack at the most recent original throw (cyexc.h capture hook): raw
   return addresses up the frame-pointer chain, filtered when printed.  An
   exception that passes through a cleanup frame (a destructor runs, then
   it is rethrown) is reported from a shallower stack whose line is the
   cleanup's; this keeps the throw's (bugs/032).  Capture is a few loads a
   frame, so a program that throws and catches often pays little. */
#define CSTKTR_EXC_MAX 256
static _Thread_local uintptr_t cstktr_exc_pcs[CSTKTR_EXC_MAX];
static _Thread_local int cstktr_exc_npcs;

static void classyc_exc_capture(void) {
    uintptr_t fp;
#if defined(__GNUC__) || defined(__clang__)
    fp = (uintptr_t)__builtin_frame_address(0);
#else
    extern void *cstktr_caller_frame_address(void);
    fp = (uintptr_t)cstktr_caller_frame_address();
#endif
    int n = 0;
    while (n < CSTKTR_EXC_MAX && fp >= 0x1000 && (fp & (sizeof(void *) - 1)) == 0) {
        uintptr_t *frame = (uintptr_t *)fp;
        if (frame[1] == 0) break;
        cstktr_exc_pcs[n++] = frame[1];
        if (frame[0] <= fp) break;
        fp = frame[0];
    }
    cstktr_exc_npcs = n;
}

/* Frames of an uncaught exception, printed under its "Unhandled ..." line
   (installed as the cyexc.h trace hook).  The exception runtime's own
   frames are skipped, so the first line is the throw.  From the capture
   when it reached JIT code, else from the stack as it is now. */
static void classyc_exc_stacktrace(void) {
    int n = cstktr_exc_npcs, seen_jit = 0, nframes = 0;
    cstktr_exc_npcs = 0;
    for (int i = 0; i < n && !seen_jit; i++) seen_jit = cstktr_is_jit_addr(cstktr_exc_pcs[i]);
    if (!seen_jit) {
        cstktr_walk_frames(0, 0, NULL, 1);
        return;
    }
    cstktr_run_len = 0;
    cstktr_printed = 0;
    seen_jit = 0;
    for (int i = 0; i < n; i++) {
        uintptr_t pc = cstktr_exc_pcs[i];
        if (cstktr_printed >= CSTKTR_MAX_FRAMES) {
            cstktr_flush_run();
            cstktr_writes("  ... (more frames not shown)\n");
            break;
        }
        if (cstktr_is_jit_addr(pc)) {
            seen_jit = 1;
            cstktr_emit(pc, 1);
            nframes++;
        } else if (seen_jit) {
            break; /* back in the driver */
        }
    }
    cstktr_flush_run();
    if (nframes == 0) cstktr_writes("  <no frames recovered>\n");
}

/* ------------------------------------------------------------------ */
/*  Signal handler                                                     */
/* ------------------------------------------------------------------ */
static volatile sig_atomic_t cstktr_handling = 0;

static void cstktr_crash_handler(int sig, siginfo_t *si, void *uc) {
    /* Prevent re-entrant crashes while we print. */
    if (cstktr_handling) _exit(128 + sig);
    cstktr_handling = 1;

    cstktr_writes("\n\033[1;31m=== ClassyC Stack Trace ===\033[0m\n");
    cstktr_writes("Signal: ");
    cstktr_writes(cstktr_signame(sig));
    if (si != NULL) {
        cstktr_writes(" at ");
        cstktr_write_hex((uintptr_t)si->si_addr);
    }
    cstktr_writec('\n');
    cstktr_writec('\n');

    uintptr_t fp = 0, ip = 0;
    cstktr_get_context_regs(uc, &fp, &ip);
    cstktr_walk_frames(fp, ip, uc, 0);

    cstktr_writes("\033[1;31m=== End Stack Trace ===\033[0m\n\n");

    /* Re-raise with default handler so the process exits with the right
       status and core-dumps if enabled. */
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = SIG_DFL;
    sigaction(sig, &sa, NULL);
    raise(sig);
}

/* ------------------------------------------------------------------ */
/*  Install crash handlers (call before executing JIT code)             */
/* ------------------------------------------------------------------ */
static void classyc_install_crash_handlers(void) {
    struct sigaction sa;
    /* An alternate signal stack, so a stack overflow still gets a trace. */
    static char *altstack = NULL;
    if (altstack == NULL && (altstack = (char *)malloc(64 * 1024)) != NULL) {
        stack_t ss;
        ss.ss_sp = altstack;
        ss.ss_size = 64 * 1024;
        ss.ss_flags = 0;
        sigaltstack(&ss, NULL);
    }
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = cstktr_crash_handler;
    sa.sa_flags = SA_SIGINFO | SA_RESETHAND | SA_ONSTACK; /* one-shot to allow core dump */
    sigemptyset(&sa.sa_mask);

    sigaction(SIGSEGV, &sa, NULL);
    sigaction(SIGABRT, &sa, NULL);
    sigaction(SIGBUS,  &sa, NULL);
    sigaction(SIGFPE,  &sa, NULL);
    sigaction(SIGILL,  &sa, NULL);
}

#else /* _WIN32 or unsupported */

/* Stubs so the driver compiles on all platforms. */
static void classyc_register_jit_funcs(void *ctx) { (void)ctx; }
static void classyc_install_crash_handlers(void) {}
static void classyc_exc_stacktrace(void) {}
static void classyc_exc_capture(void) {}
__attribute__((used))
void classyc_stacktrace(void) {}

#endif /* platform gate */

#endif /* CLASSYC_STACKTRACE_H */
