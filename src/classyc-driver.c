/* This file is a part of MIR project.
   Copyright (C) 2020-2024 Vladimir Makarov <vmakarov.gcc@gmail.com>.
*/

#ifndef _GNU_SOURCE
#define _GNU_SOURCE /* dladdr (classyc-stacktrace.h) */
#endif
#include <string.h>
#include <stdlib.h>
#include <limits.h>
#include <stdint.h>

/* Include cstring.h to make the UTF-8 String runtime available to the resolver.
   Before dict.h: dict nodes share its reference counts and scope registry. */
#include "cstring.h"
/* Include dict.h to make dict runtime functions available to the import resolver */
#define DICT_CLASSYC_INTERNAL
#include "dict.h"
/* Include cobjarena.h for the scope-bound object arena (Any<I> handles) */
#include "cobjarena.h"
/* Include cyexc.h for the try/catch/throw exception runtime */
#include "cyexc.h"
/* TypeInfo-driven runtime (json(obj)) — after dict.h */
#include "cyreflect.h"
/* Include cyfiber.h for the fiber/channel runtime (go/await/Chan; -ffibers).
   The implementation is compiled from src/cyfiber.c into this binary. */
#include "cyfiber.h"
#include "cyfiber-arena.h" /* per-fiber String/object arenas */

#ifndef _WIN32
#include <dlfcn.h>
#if defined(__unix__) || defined(__APPLE__)
#include <sys/stat.h>
#endif
#else
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

#ifndef C2MIR_PARALLEL
#define C2MIR_PARALLEL 0
#endif

#ifndef PATH_MAX
#ifdef _WIN32
#define PATH_MAX 260
#else
#define PATH_MAX 4096
#endif
#endif

#if C2MIR_PARALLEL && defined(_WIN32) /* TODO: Win thread primitives ??? */
#undef C2MIR_PARALLEL
#define C2MIR_PARALLEL 0
#endif

#if C2MIR_PARALLEL
#include <pthread.h>
typedef pthread_mutex_t mir_mutex_t;
typedef pthread_cond_t mir_cond_t;
typedef pthread_attr_t mir_thread_attr_t;
#define mir_thread_create(m, attr, f, arg) pthread_create (m, attr, f, arg)
#define mir_thread_join(t, r) pthread_join (t, r)
#define mir_mutex_init(m, a) pthread_mutex_init (m, a)
#define mir_mutex_destroy(m) pthread_mutex_destroy (m)
#define mir_mutex_lock(m) pthread_mutex_lock (m)
#define mir_mutex_unlock(m) pthread_mutex_unlock (m)
#define mir_cond_init(m, a) pthread_cond_init (m, a)
#define mir_cond_destroy(m) pthread_cond_destroy (m)
#define mir_cond_wait(c, m) pthread_cond_wait (c, m)
#define mir_cond_signal(c) pthread_cond_signal (c)
#define mir_cond_broadcast(c) pthread_cond_broadcast (c)
#define mir_thread_attr_init(a) pthread_attr_init (a)
#define mir_thread_attr_setstacksize(a, s) pthread_attr_setstacksize (a, s)
#else
#define mir_mutex_init(m, a) 0
#define mir_mutex_destroy(m) 0
#define mir_mutex_lock(m) 0
#define mir_mutex_unlock(m) 0
#endif

#include "classyc.h"
#include "mir-gen.h"
#include "real-time.h"

#include "mir-alloc-default.c"
#include "classyc-stacktrace.h"

struct lib {
  char *name;
  void *handler;
};

typedef struct lib lib_t;

#if defined(__unix__)
#if UINTPTR_MAX == 0xffffffff
static lib_t std_libs[]
  = {{"/lib/libc.so", NULL},         {"/lib/libm.so", NULL},          {"/lib/libc.so.6", NULL},
     {"/lib32/libc.so.6", NULL},     {"/lib/libm.so.6", NULL},        {"/lib32/libm.so.6", NULL},
     {"/lib/libpthread.so.0", NULL}, {"/lib32/libpthread.so.0", NULL}};
static const char *std_lib_dirs[] = {"/lib", "/lib32"};
#elif UINTPTR_MAX == 0xffffffffffffffff
#if defined(__x86_64__)
static lib_t std_libs[] = {{"/lib64/libc.so", NULL},
                           {"/lib/libm.so.6", NULL},
                           {"/lib64/libc.so.6", NULL},
                           {"/lib/x86_64-linux-gnu/libc.so.6", NULL},
                           {"/lib64/libm.so.6", NULL},
                           {"/lib/x86_64-linux-gnu/libm.so.6", NULL},
                           {"/usr/lib64/libpthread.so.0", NULL},
                           {"/lib/x86_64-linux-gnu/libpthread.so.0", NULL},
                           {"/usr/lib/libc.so", NULL}};
static const char *std_lib_dirs[] = {"/lib64", "/lib/x86_64-linux-gnu"};
#elif (__aarch64__)
static lib_t std_libs[]
  = {{"/lib64/libc.so", NULL},         {"/lib64/libm.so", NULL},
     {"/lib64/libc.so.6", NULL},       {"/lib/aarch64-linux-gnu/libc.so.6", NULL},
     {"/lib64/libm.so.6", NULL},       {"/lib/aarch64-linux-gnu/libm.so.6", NULL},
     {"/lib64/libpthread.so.0", NULL}, {"/lib/aarch64-linux-gnu/libpthread.so.0", NULL},
     /* Arch Linux ARM / Omarchy: everything lives in /usr/lib */
     {"/usr/lib/libc.so.6", NULL},     {"/usr/lib/libm.so.6", NULL},
     {"/usr/lib/libpthread.so.0", NULL}};
static const char *std_lib_dirs[] = {"/lib64", "/lib/aarch64-linux-gnu", "/usr/lib"};
#elif (__PPC64__)
static lib_t std_libs[] = {
  {"/lib64/libc.so", NULL},
  {"/lib64/libm.so", NULL},
  {"/lib64/libc.so.6", NULL},
  {"/lib64/libm.so.6", NULL},
  {"/lib64/libpthread.so.0", NULL},
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
  {"/lib/powerpc64le-linux-gnu/libc.so.6", NULL},
  {"/lib/powerpc64le-linux-gnu/libm.so.6", NULL},
  {"/lib/powerpc64le-linux-gnu/libpthread.so.0", NULL},
#else
  {"/lib/powerpc64-linux-gnu/libc.so.6", NULL},
  {"/lib/powerpc64-linux-gnu/libm.so.6", NULL},
  {"/lib/powerpc64-linux-gnu/libpthread.so.0", NULL},
#endif
};
static const char *std_lib_dirs[] = {
  "/lib64",
#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
  "/lib/powerpc64le-linux-gnu",
#else
  "/lib/powerpc64-linux-gnu",
#endif
};
#elif (__s390x__)
static lib_t std_libs[]
  = {{"/lib64/libc.so", NULL},         {"/lib64/libm.so", NULL},
     {"/lib64/libc.so.6", NULL},       {"/lib/s390x-linux-gnu/libc.so.6", NULL},
     {"/lib64/libm.so.6", NULL},       {"/lib/s390x-linux-gnu/libm.so.6", NULL},
     {"/lib64/libpthread.so.0", NULL}, {"/lib/s390x-linux-gnu/libpthread.so.0", NULL}};
static const char *std_lib_dirs[] = {"/lib64", "/lib/s390x-linux-gnu"};
#elif (__riscv)
static lib_t std_libs[]
  = {{"/lib64/libc.so", NULL},         {"/lib64/libm.so", NULL},
     {"/lib64/libc.so.6", NULL},       {"/lib/riscv64-linux-gnu/libc.so.6", NULL},
     {"/lib64/libm.so.6", NULL},       {"/lib/riscv64-linux-gnu/libm.so.6", NULL},
     {"/lib64/libpthread.so.0", NULL}, {"/lib/riscv64-linux-gnu/libpthread.so.0", NULL}};
static const char *std_lib_dirs[] = {"/lib64", "/lib/riscv64-linux-gnu"};
#else
#error cannot recognize 32- or 64-bit target
#endif
#endif
static const char *lib_suffix = ".so";
#endif

#ifdef _WIN32
static const int slash = '\\';
#else
static const int slash = '/';
#endif

#if defined(__APPLE__)
static lib_t std_libs[] = {{"/usr/lib/libc.dylib", NULL}, {"/usr/lib/libm.dylib", NULL}};
static const char *std_lib_dirs[] = {"/usr/lib"};
static const char *lib_suffix = ".dylib";

/* Darwin JIT shims for glibc-only / macro-expanded symbols. */
static unsigned short cy_os_swap_int16 (unsigned short x) {
  return (unsigned short) ((x << 8) | (x >> 8));
}
static unsigned short cy_htons_jit (unsigned short x) {
  return (unsigned short) ((x << 8) | (x >> 8));
}
#endif

#ifdef _WIN32
static lib_t std_libs[] = {{"C:\\Windows\\System32\\msvcrt.dll", NULL},
                           {"C:\\Windows\\System32\\kernel32.dll", NULL},
                           {"C:\\Windows\\System32\\ucrtbase.dll", NULL}};
static const char *std_lib_dirs[] = {"C:\\Windows\\System32"};
static const char *lib_suffix = ".dll";
#define dlopen(n, f) LoadLibrary (n)
#define dlclose(h) FreeLibrary (h)
#define dlsym(h, s) GetProcAddress (h, s)
#endif

static struct c2mir_options options;
static int gen_debug_level;

typedef void *void_ptr_t;

DEF_VARR (void_ptr_t);
static VARR (void_ptr_t) * allocated;

static void *reg_malloc (size_t s) {
  void *res = MIR_malloc (&default_alloc, s);

  if (res == NULL) {
    fprintf (stderr, "c2m: no memory\n");
    exit (1);
  }
  VARR_PUSH (void_ptr_t, allocated, res);
  return res;
}

DEF_VARR (char);
static VARR (char) * temp_string;

typedef const char *char_ptr_t;

DEF_VARR (char_ptr_t);
static VARR (char_ptr_t) * headers;
static VARR (char_ptr_t) * system_include_dirs; /* -isystem */

static int interp_exec_p, gen_exec_p, lazy_gen_exec_p, lazy_bb_gen_exec_p;
static VARR (char_ptr_t) * exec_argv;
static VARR (char_ptr_t) * source_file_names;

typedef struct c2mir_macro_command macro_command_t;

DEF_VARR (macro_command_t);
static VARR (macro_command_t) * macro_commands;

static void close_std_libs (void) {
  for (size_t i = 0; i < sizeof (std_libs) / sizeof (lib_t); i++)
    if (std_libs[i].handler != NULL) dlclose (std_libs[i].handler);
}

static void open_std_libs (void) {
  for (size_t i = 0; i < sizeof (std_libs) / sizeof (struct lib); i++)
    std_libs[i].handler = dlopen (std_libs[i].name, RTLD_LAZY);
}

DEF_VARR (lib_t);
static VARR (lib_t) * cmdline_libs;
static VARR (char_ptr_t) * lib_dirs;
static VARR (char_ptr_t) * framework_dirs;

#if defined(__APPLE__)
static const char *darwin_framework_dirs[] = {
  "/System/Library/Frameworks",
  "/Library/Frameworks",
  "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/System/Library/Frameworks",
  "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/System/Library/Frameworks",
  NULL};
#endif

/* dlopen name.framework/{name,Versions/Current/name} under DIR. */
static void *try_dlopen_framework (const char *dir, const char *name) {
  static const char *const tails[] = {"/%s.framework/%s", "/%s.framework/Versions/Current/%s", NULL};
  size_t i;
  void *h;

  if (dir == NULL || dir[0] == '\0' || name == NULL || name[0] == '\0') return NULL;
  for (i = 0; tails[i] != NULL; i++) {
    char path[PATH_MAX];
    if (snprintf (path, sizeof path, "%s", dir) >= (int) sizeof path) continue;
    {
      size_t n = strlen (path);
      if (n > 0 && path[n - 1] == '/') path[n - 1] = '\0';
      if (snprintf (path + strlen (path), sizeof path - strlen (path), tails[i], name, name)
          >= (int) (sizeof path - strlen (path)))
        continue;
    }
    h = dlopen (path, RTLD_LAZY);
    if (h != NULL) return h;
  }
  return NULL;
}

static void *open_framework (const char *name) {
  void *h = NULL;
  size_t i;

  if (name == NULL || name[0] == '\0') return NULL;
  /* Allow "OpenGL.framework" on the command line. */
  {
    size_t n = strlen (name);
    const char *suf = ".framework";
    size_t sl = strlen (suf);
    if (n > sl && strcmp (name + n - sl, suf) == 0) {
      char *tmp = reg_malloc (n - sl + 1);
      memcpy (tmp, name, n - sl);
      tmp[n - sl] = '\0';
      name = tmp;
    }
  }
  if (framework_dirs != NULL) {
    for (i = 0; i < VARR_LENGTH (char_ptr_t, framework_dirs); i++) {
      h = try_dlopen_framework (VARR_GET (char_ptr_t, framework_dirs, i), name);
      if (h != NULL) return h;
    }
  }
#if defined(__APPLE__)
  for (i = 0; darwin_framework_dirs[i] != NULL; i++) {
    h = try_dlopen_framework (darwin_framework_dirs[i], name);
    if (h != NULL) return h;
  }
#else
  (void) i;
#endif
  return NULL;
}

static void process_cmdline_framework (char *fw_name) {
  lib_t lib;

  lib.name = fw_name;
  lib.handler = open_framework (fw_name);
  if (lib.handler == NULL) {
    fprintf (stderr, "cannot find framework %s -- good bye\n", fw_name);
    exit (1);
  }
  VARR_PUSH (lib_t, cmdline_libs, lib);
}

static void *open_lib (const char *dir, const char *name) {
  const char *last_slash = strrchr (dir, slash);
  void *res;

  VARR_TRUNC (char, temp_string, 0);
  VARR_PUSH_ARR (char, temp_string, dir, strlen (dir));
  if (last_slash == NULL || last_slash[1] != '\0') VARR_PUSH (char, temp_string, slash);
#ifndef _WIN32
  VARR_PUSH_ARR (char, temp_string, "lib", 3);
#endif
  VARR_PUSH_ARR (char, temp_string, name, strlen (name));
  VARR_PUSH_ARR (char, temp_string, lib_suffix, strlen (lib_suffix));
  VARR_PUSH (char, temp_string, 0);
  if ((res = dlopen (VARR_ADDR (char, temp_string), RTLD_LAZY)) == NULL) {
#ifndef _WIN32
    FILE *f;
    if ((f = fopen (VARR_ADDR (char, temp_string), "rb")) != NULL) {
      fclose (f);
      fprintf (stderr, "loading %s:%s\n", VARR_ADDR (char, temp_string), dlerror ());
    }
#endif
  }
  return res;
}

static size_t std_lib_dirs_num; /* lib_dirs starts with the built-in directories */

static void process_cmdline_lib (char *lib_name) {
  lib_t lib;
  size_t n = VARR_LENGTH (char_ptr_t, lib_dirs);

  lib.name = lib_name;
  lib.handler = NULL;
  if (strchr (lib_name, slash) != NULL) {
    /* -l/path/to/libfoo.so.1: that file (cyborg passes resolved paths) */
    if ((lib.handler = dlopen (lib_name, RTLD_LAZY)) == NULL) {
#ifndef _WIN32
      fprintf (stderr, "cannot load library %s: %s -- good bye\n", lib_name, dlerror ());
#else
      fprintf (stderr, "cannot load library %s -- good bye\n", lib_name);
#endif
      exit (1);
    }
    VARR_PUSH (lib_t, cmdline_libs, lib);
    return;
  }
  /* -L directories first, then the built-in ones */
  for (size_t i = std_lib_dirs_num; i < n && lib.handler == NULL; i++)
    lib.handler = open_lib (VARR_GET (char_ptr_t, lib_dirs, i), lib_name);
  for (size_t i = 0; i < std_lib_dirs_num && i < n && lib.handler == NULL; i++)
    lib.handler = open_lib (VARR_GET (char_ptr_t, lib_dirs, i), lib_name);
#ifndef _WIN32
  if (lib.handler == NULL) {
    /* the dynamic loader's own search (LD_LIBRARY_PATH, ld.so.cache,
       DYLD_* paths) */
    VARR_TRUNC (char, temp_string, 0);
    VARR_PUSH_ARR (char, temp_string, "lib", 3);
    VARR_PUSH_ARR (char, temp_string, lib_name, strlen (lib_name));
    VARR_PUSH_ARR (char, temp_string, lib_suffix, strlen (lib_suffix));
    VARR_PUSH (char, temp_string, 0);
    lib.handler = dlopen (VARR_ADDR (char, temp_string), RTLD_LAZY);
  }
#endif
#if defined(__APPLE__)
  /* Linux command lines keep working: -lGL is OpenGL.framework on Darwin. */
  if (lib.handler == NULL
      && (strcmp (lib_name, "GL") == 0 || strcmp (lib_name, "OpenGL") == 0
          || strcmp (lib_name, "GLU") == 0))
    lib.handler = open_framework ("OpenGL");
#endif
  if (lib.handler == NULL) {
    fprintf (stderr, "cannot find library lib%s -- good bye\n", lib_name);
    exit (1);
  }
  VARR_PUSH (lib_t, cmdline_libs, lib);
}

static void close_cmdline_libs (void) {
  void *handler;

  for (size_t i = 0; i < VARR_LENGTH (lib_t, cmdline_libs); i++)
    if ((handler = VARR_GET (lib_t, cmdline_libs, i).handler) != NULL) dlclose (handler);
}

static int optimize_level, threads_num;

DEF_VARR (uint8_t);
struct input {
  const char *input_name;
  size_t curr_char, code_len;
  const uint8_t *code;
  VARR (uint8_t) * code_container; /* NULL for cmd line input */
  struct c2mir_options options;
};
typedef struct input input_t;

static struct input curr_input;
DEF_VARR (input_t);
static VARR (input_t) * inputs_to_compile;

#define STRINGIFY(v) #v
#define STRING(v) STRINGIFY (v)

/* Expand @FILE arguments (before -eg/-el/...: the program's own arguments
   are left alone) into the options in FILE: words separated by blanks or
   newlines, "..." or '...' quoting, backslash escapes, # comments at the
   start of a word.  An @FILE inside FILE is expanded too. */
static void expand_response_file (VARR (char_ptr_t) * out, const char *path, int depth) {
  FILE *f;
  int c;

  if (depth > 8) {
    fprintf (stderr, "@%s: response files nest too deeply -- good bye\n", path);
    exit (1);
  }
  if ((f = fopen (path, "r")) == NULL) {
    fprintf (stderr, "cannot open response file %s -- good bye\n", path);
    exit (1);
  }
  c = getc (f);
  for (;;) {
    while (c == ' ' || c == '\t' || c == '\n' || c == '\r') c = getc (f);
    if (c == EOF) break;
    if (c == '#') {
      while (c != EOF && c != '\n') c = getc (f);
      continue;
    }
    VARR_TRUNC (char, temp_string, 0);
    while (c != EOF && c != ' ' && c != '\t' && c != '\n' && c != '\r') {
      if (c == '"' || c == '\'') {
        int q = c;
        for (c = getc (f); c != EOF && c != q; c = getc (f)) {
          if (c == '\\' && q == '"') {
            c = getc (f);
            if (c == EOF) break;
          }
          VARR_PUSH (char, temp_string, c);
        }
        if (c == q) c = getc (f);
        continue;
      }
      if (c == '\\') {
        c = getc (f);
        if (c == EOF) break;
      }
      VARR_PUSH (char, temp_string, c);
      c = getc (f);
    }
    VARR_PUSH (char, temp_string, 0);
    {
      const char *word = VARR_ADDR (char, temp_string);
      char *copy = reg_malloc (strlen (word) + 1);
      strcpy (copy, word);
      if (copy[0] == '@' && copy[1] != '\0')
        expand_response_file (out, copy + 1, depth + 1);
      else
        VARR_PUSH (char_ptr_t, out, copy);
    }
  }
  fclose (f);
}

/* ARGV with every @FILE before the first -eg/-el/-eb/-ei expanded. */
static void expand_response_files (int *argc, char ***argv) {
  VARR (char_ptr_t) * out;
  int i, any = FALSE, exec_p = FALSE;

  for (i = 1; i < *argc && !any; i++) {
    const char *a = (*argv)[i];
    if (strcmp (a, "-eg") == 0 || strcmp (a, "-el") == 0 || strcmp (a, "-eb") == 0
        || strcmp (a, "-ei") == 0)
      break;
    if (a[0] == '@' && a[1] != '\0') any = TRUE;
  }
  if (!any) return;
  VARR_CREATE (char_ptr_t, out, &default_alloc, *argc + 16);
  VARR_PUSH (char_ptr_t, out, (*argv)[0]);
  for (i = 1; i < *argc; i++) {
    char *a = (*argv)[i];
    if (!exec_p
        && (strcmp (a, "-eg") == 0 || strcmp (a, "-el") == 0 || strcmp (a, "-eb") == 0
            || strcmp (a, "-ei") == 0))
      exec_p = TRUE;
    if (!exec_p && a[0] == '@' && a[1] != '\0')
      expand_response_file (out, a + 1, 0);
    else
      VARR_PUSH (char_ptr_t, out, a);
  }
  VARR_PUSH (char_ptr_t, out, NULL);
  *argc = (int) VARR_LENGTH (char_ptr_t, out) - 1;
  /* the array lives until exit, like argv */
  {
    size_t n = VARR_LENGTH (char_ptr_t, out) * sizeof (char *);
    char **copy = reg_malloc (n);
    memcpy (copy, VARR_ADDR (char_ptr_t, out), n);
    *argv = copy;
  }
  VARR_DESTROY (char_ptr_t, out);
}

static void init_options (int argc, char *argv[]) {
  int incl_p, ldir_p = FALSE; /* to remove an uninitialized warning */

  options.message_file = stderr;
  options.output_file_name = NULL;
  options.debug_p = options.verbose_p = options.ignore_warnings_p = FALSE;
  options.asm_p = options.object_p = options.no_prepro_p = options.prepro_only_p = FALSE;
  options.syntax_only_p = options.pedantic_p = FALSE;
  options.no_gen_p = FALSE;
  options.debug_info_p = FALSE;
  options.exceptions_p = TRUE;   /* try/catch/throw enabled by default */
  options.auto_release_p = FALSE; /* -fauto-release: synthesize free for definite leaks */
  options.ownership_report_p = FALSE; /* -fownership-report: dump alloc/release map */
  options.check_whole_allocs_p = FALSE; /* -fcheck-whole-allocs: whole-program ownership analysis */
  options.no_ownership_p = FALSE; /* -fno-ownership: no ownership checking (ownership_run_lite keeps what codegen needs) */
  options.object_guards_p = FALSE; /* -fobject-guards: side-table UAF/double-free guards on `new` objects */
  options.no_midopt_p = FALSE; /* midopt on by default; -fno-midopt disables */
  options.no_devirt_p = FALSE; /* -fno-devirt: keep virtual calls indirect */
  options.warn_copy_p = FALSE; /* -Wcopy: report remaining deep copies */
  options.optimize_level = -1; /* -On: MIR + midopt; -1 means midopt default (=2) */
  options.safety_errors_p = FALSE; /* -fsafety-errors: definite null/OOB as errors */
  options.dump_mir_stats_p = FALSE; /* -fdump-mir-stats: MIR func/insn/call counts after gen */
  options.dump_midopt_p = FALSE; /* -fdump-midopt: timed midopt phase/func log */
  options.midopt_audit_p = FALSE; /* -fmidopt-audit: check midopt's facts at run time */
  options.fibers_p = FALSE; /* -ffibers: opt-in go/await fiber syntax */
  gen_debug_level = -1;
  VARR_CREATE (char_ptr_t, headers, &default_alloc, 0);
  VARR_CREATE (char_ptr_t, system_include_dirs, &default_alloc, 0);
  options.no_std_inc_p = FALSE;
  VARR_CREATE (char_ptr_t, framework_dirs, &default_alloc, 0);
  VARR_CREATE (macro_command_t, macro_commands, &default_alloc, 0);
  optimize_level = -1;
  threads_num = 1;
  curr_input.code = NULL;
  for (int i = 1; i < argc; i++) {
    if (strcmp (argv[i], "-d") == 0) {
      options.verbose_p = options.debug_p = TRUE;
    } else if (strncmp (argv[i], "-dg", 3) == 0) {
      gen_debug_level = argv[i][3] != '\0' ? atoi (&argv[i][3]) : INT_MAX;
    } else if (strcmp (argv[i], "-S") == 0) {
      options.asm_p = TRUE;
    } else if (strcmp (argv[i], "-c") == 0) {
      options.object_p = TRUE;
    } else if (strcmp (argv[i], "-w") == 0) {
      options.ignore_warnings_p = TRUE;
    } else if (strcmp (argv[i], "-v") == 0) {
      options.verbose_p = TRUE;
    } else if (strcmp (argv[i], "-E") == 0) {
      options.prepro_only_p = TRUE;
    } else if (strcmp (argv[i], "-fsyntax-only") == 0) {
      options.syntax_only_p = TRUE;
    } else if (strcmp (argv[i], "-fpedantic") == 0) {
      options.pedantic_p = TRUE;
    } else if (strcmp (argv[i], "-fpreprocessed") == 0) {
      options.no_prepro_p = TRUE;
    } else if (strcmp (argv[i], "-fexceptions") == 0) {
      options.exceptions_p = TRUE;
    } else if (strcmp (argv[i], "-fno-exceptions") == 0) {
      options.exceptions_p = FALSE;
    } else if (strcmp (argv[i], "-fauto-release") == 0) {
      options.auto_release_p = TRUE;
    } else if (strcmp (argv[i], "-fno-auto-release") == 0) {
      options.auto_release_p = FALSE;
    } else if (strcmp (argv[i], "-fownership-report") == 0) {
      options.ownership_report_p = TRUE;
    } else if (strcmp (argv[i], "-fno-ownership-report") == 0) {
      options.ownership_report_p = FALSE;
    } else if (strcmp (argv[i], "-fcheck-whole-allocs") == 0) {
      options.check_whole_allocs_p = TRUE;
    } else if (strcmp (argv[i], "-fno-check-whole-allocs") == 0) {
      options.check_whole_allocs_p = FALSE;
    } else if (strcmp (argv[i], "-fno-ownership") == 0) {
      options.no_ownership_p = TRUE;
    } else if (strcmp (argv[i], "-fownership") == 0) {
      options.no_ownership_p = FALSE;
    } else if (strcmp (argv[i], "-fobject-guards") == 0) {
      options.object_guards_p = TRUE;
    } else if (strcmp (argv[i], "-fno-object-guards") == 0) {
      options.object_guards_p = FALSE;
    } else if (strcmp (argv[i], "-fno-devirt") == 0) {
      options.no_devirt_p = TRUE;
    } else if (strcmp (argv[i], "-fdevirt") == 0) {
      options.no_devirt_p = FALSE;
    } else if (strcmp (argv[i], "-Wcopy") == 0) {
      options.warn_copy_p = TRUE;
    } else if (strcmp (argv[i], "-Wno-copy") == 0) {
      options.warn_copy_p = FALSE;
    } else if (strcmp (argv[i], "-fno-midopt") == 0) {
      options.no_midopt_p = TRUE;
    } else if (strcmp (argv[i], "-fmidopt") == 0) {
      options.no_midopt_p = FALSE;
    } else if (strcmp (argv[i], "-fsafety-errors") == 0) {
      options.safety_errors_p = TRUE;
    } else if (strcmp (argv[i], "-fno-safety-errors") == 0) {
      options.safety_errors_p = FALSE;
    } else if (strcmp (argv[i], "-fdump-mir-stats") == 0) {
      options.dump_mir_stats_p = TRUE;
    } else if (strcmp (argv[i], "-fdump-midopt") == 0) {
      options.dump_midopt_p = TRUE;
    } else if (strcmp (argv[i], "-fmidopt-audit") == 0) {
      options.midopt_audit_p = TRUE;
    } else if (strcmp (argv[i], "-ffibers") == 0) {
      options.fibers_p = TRUE;
    } else if (strcmp (argv[i], "-fno-fibers") == 0) {
      options.fibers_p = FALSE;
    } else if (strcmp (argv[i], "-pedantic") == 0) {
      options.pedantic_p = TRUE;
    } else if (strcmp (argv[i], "-g") == 0) {
      options.debug_info_p = TRUE;
    } else if (strncmp (argv[i], "-O", 2) == 0) {
      optimize_level = argv[i][2] != '\0' ? atoi (&argv[i][2]) : 2;
      options.optimize_level = optimize_level;
    } else if (strcmp (argv[i], "-o") == 0) {
      if (i + 1 >= argc)
        fprintf (stderr, "-o without argument\n");
      else
        options.output_file_name = argv[++i];
    } else if (strcmp (argv[i], "-framework") == 0) {
      char *arg;
      const char *name = (i + 1 < argc) ? argv[++i] : "";
      if (*name == '\0') {
        fprintf (stderr, "-framework without a name\n");
        exit (1);
      }
      arg = reg_malloc (strlen (name) + 1);
      strcpy (arg, name);
      process_cmdline_framework (arg);
    } else if (strncmp (argv[i], "-F", 2) == 0) {
      char *arg;
      const char *dir = strlen (argv[i]) == 2 && i + 1 < argc ? argv[++i] : argv[i] + 2;
      if (*dir == '\0') continue;
      arg = reg_malloc (strlen (dir) + 1);
      strcpy (arg, dir);
      VARR_PUSH (char_ptr_t, framework_dirs, arg);
    } else if (strcmp (argv[i], "-nostdinc") == 0) {
      options.no_std_inc_p = TRUE;
    } else if (strncmp (argv[i], "-isystem", 8) == 0) {
      char *arg;
      const char *dir = argv[i][8] == '\0' && i + 1 < argc ? argv[++i] : argv[i] + 8;
      if (*dir == '\0') continue;
      arg = reg_malloc (strlen (dir) + 1);
      strcpy (arg, dir);
      VARR_PUSH (char_ptr_t, system_include_dirs, arg);
    } else if ((incl_p = strncmp (argv[i], "-I", 2) == 0)
               || (ldir_p = strncmp (argv[i], "-L", 2) == 0) || strncmp (argv[i], "-l", 2) == 0) {
      char *arg;
      const char *dir = strlen (argv[i]) == 2 && i + 1 < argc ? argv[++i] : argv[i] + 2;

      if (*dir == '\0') continue;
      arg = reg_malloc (strlen (dir) + 1);
      strcpy (arg, dir);
      if (incl_p || ldir_p)
        VARR_PUSH (char_ptr_t, incl_p ? headers : lib_dirs, arg);
      else
        process_cmdline_lib (arg);
    } else if (strncmp (argv[i], "-U", 2) == 0 || strncmp (argv[i], "-D", 2) == 0) {
      char *str;
      const char *bound, *def = strlen (argv[i]) == 2 && i + 1 < argc ? argv[++i] : argv[i] + 2;
      struct c2mir_macro_command macro_command = {FALSE, NULL, NULL};

      if (argv[i][1] == 'U') {
        macro_command.name = def;
      } else {
        macro_command.def_p = TRUE;
        macro_command.name = str = reg_malloc (strlen (def) + 1);
        strcpy (str, def);
        if ((bound = strchr (def, '=')) == NULL) {
          macro_command.def = "1";
        } else {
          str[bound - def] = '\0';
          macro_command.def = &macro_command.name[bound - def + 1];
        }
      }
      VARR_PUSH (macro_command_t, macro_commands, macro_command);
    } else if (strcmp (argv[i], "-i") == 0) {
      VARR_PUSH (char_ptr_t, source_file_names, STDIN_SOURCE_NAME);
    } else if (strcmp (argv[i], "-ei") == 0 || strcmp (argv[i], "-eg") == 0
               || strcmp (argv[i], "-el") == 0 || strcmp (argv[i], "-eb") == 0) {
      VARR_TRUNC (char_ptr_t, exec_argv, 0);
      if (strcmp (argv[i], "-ei") == 0)
        interp_exec_p = TRUE;
      else if (strcmp (argv[i], "-eg") == 0)
        gen_exec_p = TRUE;
      else if (strcmp (argv[i], "-el") == 0)
        lazy_gen_exec_p = TRUE;
      else
        lazy_bb_gen_exec_p = TRUE;
      VARR_PUSH (char_ptr_t, exec_argv, "c2m");
      for (i++; i < argc; i++) VARR_PUSH (char_ptr_t, exec_argv, argv[i]);
    } else if (strcmp (argv[i], "-s") == 0 && i + 1 < argc) { /* C code from cmd line */
      curr_input.code = (uint8_t *) argv[++i];
      curr_input.code_len = strlen ((char *) curr_input.code);
    } else if (strncmp (argv[i], "-p", 2) == 0) {
      threads_num = argv[i][2] != '\0' ? atoi (&argv[i][2]) : 4;
      if (threads_num <= 0) threads_num = 1;
    } else if (*argv[i] != '-') {
      VARR_PUSH (char_ptr_t, source_file_names, argv[i]);
    } else if (strcmp (argv[i], "-h") == 0) {
      fprintf (stderr,
               "Usage: %s options (-i | -s \"program\" | source files); where options are:\n",
               argv[0]);
      fprintf (stderr, "\n");
      fprintf (stderr, "  -v, -d -- output work, parser debug info\n");
      fprintf (stderr, "  -dg[level] -- output given (or max) level MIR-generator debug info\n");
      fprintf (stderr, "  -E -- output C preprocessed code into stdout\n");
      fprintf (stderr, "  -Dname[=value], -Uname -- predefine or unpredefine macros\n");
      fprintf (stderr, "  -Idir, -Ldir -- add directories to search include headers or libraries\n");
      fprintf (stderr, "  -isystem dir, -nostdinc -- add a <...> header directory; drop the built-in ones\n");
      fprintf (stderr, "  -lname, -l/path/libname.so -- load a library by name or by path (JIT)\n");
      fprintf (stderr, "  @file -- read more options from FILE (one or more per line)\n");
      fprintf (stderr, "  -Fdir, -framework name -- clang-style framework include/search and JIT-load\n");
      fprintf (stderr, "                (<Foo/bar.h> → dir/Foo.framework/Headers/bar.h;\n");
      fprintf (stderr, "                 -lGL on Darwin aliases to OpenGL.framework)\n");
      fprintf (stderr, "  -fpreprocessed -- assume preprocessed input C\n");
      fprintf (stderr, "  -fsyntax-only -- check C code correctness only\n");
      fprintf (stderr, "  -fpedantic -- assume strict standard input C code\n");
      fprintf (stderr, "  -fexceptions, -fno-exceptions -- try/catch/throw (on by default)\n");
      fprintf (stderr, "  -fauto-release, -fno-auto-release -- synthesize free for definite leaks\n");
      fprintf (stderr, "  -fownership-report, -fno-ownership-report -- dump the alloc/release map\n");
      fprintf (stderr, "  -fcheck-whole-allocs, -fno-check-whole-allocs -- whole-program ownership analysis\n");
      fprintf (stderr, "  -fsafety-errors, -fno-safety-errors -- definite null/OOB findings are errors\n");
      fprintf (stderr, "  -fno-ownership -- no ownership checking (leak/UAF/double-free), for fast compiles; `owned` locals, `move` and -fobject-guards still work\n");
      fprintf (stderr, "  -fobject-guards, -fno-object-guards -- runtime use-after-free / double-free guards on `new` class objects (opt-in)\n");
      fprintf (stderr, "  -fno-devirt -- keep every virtual call indirect (by default a call to a method no\n"
                       "                 subclass overrides is a direct, inlinable call)\n");
      fprintf (stderr, "  -ffibers -- enable `go` / `await` fiber syntax (opt-in; runtime: cyfiber.h / chan.h)\n");
      fprintf (stderr, "  -Wcopy -- report each deep copy of a class value the compiler couldn't turn\n"
                       "            into a move (and parameters copied because the function changes them)\n");
      fprintf (stderr, "  -w -- do not print any warnings\n");
      fprintf (stderr, "  -g -- emit source-level debug info (source locations, types, variables)\n");
      fprintf (stderr, "  -S, -c -- generate corresponding textual or binary MIR files\n");
      fprintf (stderr, "  -o file -- put output code into given file\n");
      fprintf (stderr, "  -On -- optimization level for MIR-generator, midopt, and inliner\n");
      fprintf (stderr, "         (0=no midopt, no inlining, fast gen;\n");
      fprintf (stderr, "          1=midopt light, MIR RA, no MIR_INLINE;\n");
      fprintf (stderr, "          2=default: MIR_INLINE + SSA, budgeted inliner;\n");
      fprintf (stderr, "          3=larger midopt/MIR inline budget / more IV cases)\n");
      fprintf (stderr, "         MIR caps callee size, caller growth, and max func insns per -On.\n");
      fprintf (stderr, "  -fdump-midopt -- timed midopt phases and per-function safety walk\n");
      fprintf (stderr, "  -fmidopt-audit -- check midopt's null/range facts at run time (testing)\n");
      fprintf (stderr, "  -p[n] -- use given parallelism level in C2MIR and MIR-generator\n");
      fprintf (stderr, "  -ei -- execute code in the interpreter with given options\n");
      fprintf (stderr, "         (all trailing args are passed to the program)\n");
      fprintf (stderr, "  -eg -- execute code generated with given options\n");
      fprintf (stderr, "  -el -- execute code lazily generated code with given options\n");
      fprintf (stderr, "  -eb -- execute code lazily generated BB code with given options\n");
      fprintf (stderr, "%s version commit=%s\n", argv[0], STRING (GITCOMMIT));
      exit (0);
    } else {
      fprintf (stderr, "unknown command line option %s (use -h for usage) -- goodbye\n", argv[i]);
      exit (1);
    }
  }
  options.include_dirs_num = VARR_LENGTH (char_ptr_t, headers);
  options.include_dirs = VARR_ADDR (char_ptr_t, headers);
  options.system_include_dirs_num = VARR_LENGTH (char_ptr_t, system_include_dirs);
  options.system_include_dirs = VARR_ADDR (char_ptr_t, system_include_dirs);
  options.framework_dirs_num = VARR_LENGTH (char_ptr_t, framework_dirs);
  options.framework_dirs = VARR_ADDR (char_ptr_t, framework_dirs);
  options.macro_commands_num = VARR_LENGTH (macro_command_t, macro_commands);
  options.macro_commands = VARR_ADDR (macro_command_t, macro_commands);
  if (!C2MIR_PARALLEL || threads_num <= 1) threads_num = 0;
}

static int t_getc (void *data) {
  input_t *input = data;
  return input->curr_char >= input->code_len ? EOF : input->code[input->curr_char++];
}

static void fancy_abort (void) {
  fprintf (stderr, "Test failed\n");
  abort ();
}

#if defined(__APPLE__) && defined(__aarch64__)
float __nan (void) {
  union {
    uint32_t i;
    float f;
  } u = {0x7fc00000};
  return u.f;
}
#endif

/* Forward decl: the JIT context (defined below) is scanned by the registry
   resolver, which the linker invokes before that definition is reached. */
static MIR_context_t main_ctx;

/* ── [[registry("NAME")]] cross-module reflection (JIT linker set) ─────────
   classyc lowers each [[registry("NAME")]] record to an exported ref_data
   symbol `__cyreg_<NAME>__<var>` that points at the record.  Undefined anchors
   `__start_cyreg_<NAME>` / `__stop_cyreg_<NAME>` are resolved here by gathering
   every matching record's address into a contiguous void*[] and returning its
   bounds — the JIT analogue of GNU ld's `__start_/__stop_` linker set used in
   AOT, so the same source iterates the set identically in both modes. */
typedef struct { char *name; void **arr; size_t n; } cyreg_set_t;
static cyreg_set_t *cyreg_sets = NULL;
static size_t cyreg_nsets = 0, cyreg_cap = 0;

static cyreg_set_t *cyreg_get_set (const char *regname) {
  for (size_t i = 0; i < cyreg_nsets; i++)
    if (strcmp (cyreg_sets[i].name, regname) == 0) return &cyreg_sets[i];

  char prefix[512];
  int plen = snprintf (prefix, sizeof prefix, "__cyreg_%s__", regname);
  void **arr = NULL;
  size_t n = 0, cap = 0;
  DLIST (MIR_module_t) *mlist = MIR_get_module_list (main_ctx);
  for (MIR_module_t m = DLIST_HEAD (MIR_module_t, *mlist); m != NULL;
       m = DLIST_NEXT (MIR_module_t, m)) {
    for (MIR_item_t it = DLIST_HEAD (MIR_item_t, m->items); it != NULL;
         it = DLIST_NEXT (MIR_item_t, it)) {
      if (it->item_type != MIR_ref_data_item) continue;
      const char *nm = it->u.ref_data->name;
      if (nm == NULL || strncmp (nm, prefix, (size_t) plen) != 0) continue;
      void *rec = it->u.ref_data->ref_item != NULL ? it->u.ref_data->ref_item->addr : NULL;
      if (n >= cap) { cap = cap ? cap * 2 : 8; arr = realloc (arr, cap * sizeof (void *)); }
      arr[n++] = rec;
    }
  }
  /* Ensure a non-NULL, unique base even for an empty set (start==stop). */
  if (arr == NULL) arr = calloc (1, sizeof (void *));
  if (cyreg_nsets >= cyreg_cap) {
    cyreg_cap = cyreg_cap ? cyreg_cap * 2 : 8;
    cyreg_sets = realloc (cyreg_sets, cyreg_cap * sizeof (cyreg_set_t));
  }
  cyreg_sets[cyreg_nsets].name = strdup (regname);
  cyreg_sets[cyreg_nsets].arr = arr;
  cyreg_sets[cyreg_nsets].n = n;
  return &cyreg_sets[cyreg_nsets++];
}

static void *cyreg_anchor (const char *sym) {
  const char *reg;
  int stop;
  if (strncmp (sym, "__start_cyreg_", 14) == 0) { reg = sym + 14; stop = 0; }
  else if (strncmp (sym, "__stop_cyreg_", 13) == 0) { reg = sym + 13; stop = 1; }
  else return NULL;
  cyreg_set_t *s = cyreg_get_set (reg);
  return stop ? (void *) (s->arr + s->n) : (void *) s->arr;
}

/* JIT code must call the allocator the runtime compiled into this binary
   calls (cstring.h, cyexc.h, list.h ...): blocks cross between them both
   ways.  dlsym on a dlopen'd libc returns libc's own malloc, which skips
   an allocator that replaces it (an LD_PRELOAD'd jemalloc or tcmalloc,
   AddressSanitizer), so JIT code and the runtime would use two different
   heaps and free each other's blocks.  Hand JIT code ours instead.  */
static void *host_runtime_fn (const char *name) {
  if (strcmp (name, "malloc") == 0) return (void *) malloc;
  if (strcmp (name, "calloc") == 0) return (void *) calloc;
  if (strcmp (name, "realloc") == 0) return (void *) realloc;
  if (strcmp (name, "free") == 0) return (void *) free;
#ifndef _WIN32
  if (strcmp (name, "posix_memalign") == 0) return (void *) posix_memalign;
  /* likewise a thread JIT code starts must be one a sanitizer sees */
  if (strcmp (name, "pthread_create") == 0) return (void *) pthread_create;
#endif
  return NULL;
}

static void *import_resolver (const char *name) {
  void *handler, *sym = NULL;

  { void *a = cyreg_anchor (name); if (a != NULL) return a; }
  { void *a = host_runtime_fn (name); if (a != NULL) return a; }

  for (size_t i = 0; i < sizeof (std_libs) / sizeof (struct lib); i++)
    if ((handler = std_libs[i].handler) != NULL && (sym = dlsym (handler, name)) != NULL) break;
  if (sym == NULL)
    for (size_t i = 0; i < VARR_LENGTH (lib_t, cmdline_libs); i++)
      if ((handler = VARR_GET (lib_t, cmdline_libs, i).handler) != NULL
          && (sym = dlsym (handler, name)) != NULL)
        break;
  if (sym == NULL) {
#ifdef _WIN32
    if (strcmp (name, "LoadLibrary") == 0) return LoadLibrary;
    if (strcmp (name, "FreeLibrary") == 0) return FreeLibrary;
    if (strcmp (name, "GetProcAddress") == 0) return GetProcAddress;
#else
    if (strcmp (name, "dlopen") == 0) return dlopen;
    if (strcmp (name, "dlerror") == 0) return dlerror;
    if (strcmp (name, "dlclose") == 0) return dlclose;
    if (strcmp (name, "dlsym") == 0) return dlsym;
    if (strcmp (name, "stat") == 0) return stat;
    if (strcmp (name, "lstat") == 0) return lstat;
    if (strcmp (name, "fstat") == 0) return fstat;
#if defined(__APPLE__)
    /* glibc-only names used by some examples; Darwin equivalents. */
    if (strcmp (name, "__errno_location") == 0) {
      extern int *__error (void);
      return (void *) __error;
    }
    /* htons macros expand to OSSwapInt16; provide a real symbol for JIT. */
    if (strcmp (name, "OSSwapInt16") == 0 || strcmp (name, "_OSSwapInt16") == 0)
      return (void *) cy_os_swap_int16;
    if (strcmp (name, "htons") == 0 || strcmp (name, "ntohs") == 0)
      return (void *) cy_htons_jit;
#if defined(__aarch64__)
    if (strcmp (name, "__nan") == 0) return __nan;
    if (strcmp (name, "_MIR_set_code") == 0) return _MIR_set_code;
#endif
#endif
#endif
    /* Dict runtime functions (from dict.h, compiled statically) */
    if (strcmp (name, "dict_create_object") == 0) return (void *) dict_create_object;
    if (strcmp (name, "dict_create_null") == 0) return (void *) dict_create_null;
    if (strcmp (name, "dict_create_bool") == 0) return (void *) dict_create_bool;
    if (strcmp (name, "dict_create_number") == 0) return (void *) dict_create_number;
    if (strcmp (name, "dict_create_int64") == 0) return (void *) dict_create_int64;
    if (strcmp (name, "dict_create_string") == 0) return (void *) dict_create_string;
    if (strcmp (name, "dict_create_array") == 0) return (void *) dict_create_array;
    if (strcmp (name, "dict_object_set") == 0) return (void *) dict_object_set;
    if (strcmp (name, "atexit") == 0) return (void *) atexit; /* __cy_global_dtors (libc_nonshared) */
    if (strcmp (name, "dict_object_set_keep") == 0) return (void *) dict_object_set_keep;
    if (strcmp (name, "dict_array_append_keep") == 0) return (void *) dict_array_append_keep;
    if (strcmp (name, "dict_release_noop") == 0) return (void *) dict_release_noop;
    if (strcmp (name, "dict_ref") == 0) return (void *) dict_ref;
    if (strcmp (name, "dict_refcount") == 0) return (void *) dict_refcount;
    if (strcmp (name, "dict_object_get") == 0) return (void *) dict_object_get;
    if (strcmp (name, "dict_value_copy") == 0) return (void *) dict_value_copy;
    if (strcmp (name, "dict_object_remove") == 0) return (void *) dict_object_remove;
    if (strcmp (name, "dict_serialize_json") == 0) return (void *) dict_serialize_json;
    if (strcmp (name, "dict_serialize_json_heap") == 0) return (void *) dict_serialize_json_heap;
    if (strcmp (name, "dict_deserialize_json") == 0) return (void *) dict_deserialize_json;
    if (strcmp (name, "dict_destroy") == 0) return (void *) dict_destroy;
    if (strcmp (name, "dict_create_heap_arena") == 0) return (void *) dict_create_heap_arena;
    if (strcmp (name, "dict_find_path") == 0) return (void *) dict_find_path;
    if (strcmp (name, "dict_value_free") == 0) return (void *) dict_value_free;
    if (strcmp (name, "dict_array_append") == 0) return (void *) dict_array_append;
    if (strcmp (name, "dict_object_count") == 0) return (void *) dict_object_count;
    if (strcmp (name, "dict_object_key_at") == 0) return (void *) dict_object_key_at;
    if (strcmp (name, "dict_object_value_at") == 0) return (void *) dict_object_value_at;
    if (strcmp (name, "dict_value_at") == 0) return (void *) dict_value_at;
    if (strcmp (name, "dict_is_array") == 0) return (void *) dict_is_array;
    if (strcmp (name, "dict_iter_count") == 0) return (void *) dict_iter_count;
    /* String runtime functions (from cstring.h, compiled statically) */
    if (strcmp (name, "c2m_str_length") == 0) return (void *) c2m_str_length;
    if (strcmp (name, "c2m_str_empty") == 0) return (void *) c2m_str_empty;
    if (strcmp (name, "c2m_str_substr") == 0) return (void *) c2m_str_substr;
    if (strcmp (name, "c2m_str_find") == 0) return (void *) c2m_str_find;
    if (strcmp (name, "c2m_str_index_of") == 0) return (void *) c2m_str_index_of;
    if (strcmp (name, "c2m_str_last_index_of") == 0) return (void *) c2m_str_last_index_of;
    if (strcmp (name, "c2m_str_replace") == 0) return (void *) c2m_str_replace;
    if (strcmp (name, "c2m_str_replace_all") == 0) return (void *) c2m_str_replace_all;
    if (strcmp (name, "c2m_str_upper") == 0) return (void *) c2m_str_upper;
    if (strcmp (name, "c2m_str_lower") == 0) return (void *) c2m_str_lower;
    if (strcmp (name, "c2m_str_clone") == 0) return (void *) c2m_str_clone;
    if (strcmp (name, "c2m_str_global_set") == 0) return (void *) c2m_str_global_set;
    if (strcmp (name, "c2m_str_starts_with") == 0) return (void *) c2m_str_starts_with;
    if (strcmp (name, "c2m_str_ends_with") == 0) return (void *) c2m_str_ends_with;
    if (strcmp (name, "c2m_str_contains") == 0) return (void *) c2m_str_contains;
    if (strcmp (name, "c2m_str_trim") == 0) return (void *) c2m_str_trim;
    if (strcmp (name, "c2m_str_equals") == 0) return (void *) c2m_str_equals;
    if (strcmp (name, "c2m_str_compare") == 0) return (void *) c2m_str_compare;
    if (strcmp (name, "c2m_str_coll_take") == 0) return (void *) c2m_str_coll_take;
    if (strcmp (name, "c2m_str_split") == 0) return (void *) c2m_str_split;
    if (strcmp (name, "c2m_str_join") == 0) return (void *) c2m_str_join;
    if (strcmp (name, "c2m_str_detach") == 0) return (void *) c2m_str_detach;
    if (strcmp (name, "c2m_str_detach_at") == 0) return (void *) c2m_str_detach_at;
    if (strcmp (name, "c2m_str_attach") == 0) return (void *) c2m_str_attach;
    if (strcmp (name, "c2m_str_own") == 0) return (void *) c2m_str_own;
    if (strcmp (name, "c2m_str_drop") == 0) return (void *) c2m_str_drop;
    if (strcmp (name, "c2m_str_coll_adopt") == 0) return (void *) c2m_str_coll_adopt;
    if (strcmp (name, "c2m_str_coll_drop") == 0) return (void *) c2m_str_coll_drop;
    if (strcmp (name, "c2m_str_coll_share") == 0) return (void *) c2m_str_coll_share;
    if (strcmp (name, "c2m_str_from") == 0) return (void *) c2m_str_from;
    if (strcmp (name, "c2m_str_dup") == 0) return (void *) c2m_str_dup;
    if (strcmp (name, "c2m_str_block") == 0) return (void *) c2m_str_block;
    if (strcmp (name, "c2m_str_block_raw") == 0) return (void *) c2m_str_block_raw;
    if (strcmp (name, "c2m_str_block_resize") == 0) return (void *) c2m_str_block_resize;
    if (strcmp (name, "c2m_env_block") == 0) return (void *) c2m_env_block;
    if (strcmp (name, "cy_new_unwind_free") == 0) return (void *) cy_new_unwind_free;
    if (strcmp (name, "c2m_env_block_raw") == 0) return (void *) c2m_env_block_raw;
    if (strcmp (name, "c2m_env_adopt") == 0) return (void *) c2m_env_adopt;
    if (strcmp (name, "c2m_env_release") == 0) return (void *) c2m_env_release;
    if (strcmp (name, "c2m_env_hold") == 0) return (void *) c2m_env_hold;
    if (strcmp (name, "c2m_evt_block_raw") == 0) return (void *) c2m_evt_block_raw;
    if (strcmp (name, "c2m_evt_adopt") == 0) return (void *) c2m_evt_adopt;
    if (strcmp (name, "c2m_str_cleanup") == 0) return (void *) c2m_str_cleanup;
    if (strcmp (name, "c2m_str_checkpoint") == 0) return (void *) c2m_str_checkpoint;
    if (strcmp (name, "c2m_str_release_to") == 0) return (void *) c2m_str_release_to;
    if (strcmp (name, "c2m_str_release_keeping") == 0) return (void *) c2m_str_release_keeping;
    if (strcmp (name, "c2m_rc_delete") == 0) return (void *) c2m_rc_delete;
    if (strcmp (name, "c2m_rc_return") == 0) return (void *) c2m_rc_return;
    /* Object arena (Any<I> handles / arena-managed collections) */
    if (strcmp (name, "c2m_obj_track") == 0) return (void *) c2m_obj_track;
    if (strcmp (name, "c2m_obj_checkpoint") == 0) return (void *) c2m_obj_checkpoint;
    if (strcmp (name, "c2m_obj_release_to") == 0) return (void *) c2m_obj_release_to;
    if (strcmp (name, "c2m_obj_detach") == 0) return (void *) c2m_obj_detach;
    if (strcmp (name, "c2m_obj_cleanup") == 0) return (void *) c2m_obj_cleanup;
    /* try/catch/throw exception runtime (cyexc.h) */
    if (strcmp (name, "cy_exc_push") == 0) return (void *) cy_exc_push;
    if (strcmp (name, "cy_exc_pop") == 0) return (void *) cy_exc_pop;
    if (strcmp (name, "cy_exc_current") == 0) return (void *) cy_exc_current;
    if (strcmp (name, "cy_exc_throw") == 0) return (void *) cy_exc_throw;
    if (strcmp (name, "cy_exc_throw_obj") == 0) return (void *) cy_exc_throw_obj;
    if (strcmp (name, "cy_json_obj") == 0) return (void *) cy_json_obj;
    if (strcmp (name, "cy_exc_rethrow") == 0) return (void *) cy_exc_rethrow;
    if (strcmp (name, "cy_exc_rethrow_handler") == 0) return (void *) cy_exc_rethrow_handler;
    if (strcmp (name, "cy_exc_handler_enter") == 0) return (void *) cy_exc_handler_enter;
    if (strcmp (name, "cy_exc_handler_exit") == 0) return (void *) cy_exc_handler_exit;
    if (strcmp (name, "cy_exc_type_is") == 0) return (void *) cy_exc_type_is;
    if (strcmp (name, "cy_exc_active") == 0) return (void *) cy_exc_active;
    if (strcmp (name, "cy_exc_set_marks") == 0) return (void *) cy_exc_set_marks;
    if (strcmp (name, "cy_exc_current_str_mark") == 0) return (void *) cy_exc_current_str_mark;
    if (strcmp (name, "cy_exc_current_obj_mark") == 0) return (void *) cy_exc_current_obj_mark;
    if (strcmp (name, "cy_exc_current_defer_mark") == 0) return (void *) cy_exc_current_defer_mark;
    if (strcmp (name, "cy_defer_push") == 0) return (void *) cy_defer_push;
    if (strcmp (name, "cy_defer_push_ix") == 0) return (void *) cy_defer_push_ix;
    if (strcmp (name, "cy_defer_free") == 0) return (void *) cy_defer_free;
    if (strcmp (name, "cy_defer_set") == 0) return (void *) cy_defer_set;
    if (strcmp (name, "cy_defer_checkpoint") == 0) return (void *) cy_defer_checkpoint;
    if (strcmp (name, "cy_defer_discard_one") == 0) return (void *) cy_defer_discard_one;
    if (strcmp (name, "cy_defer_release_to") == 0) return (void *) cy_defer_release_to;
    if (strcmp (name, "_safety_trap") == 0) return (void *) _safety_trap;
    if (strcmp (name, "_midopt_audit") == 0) return (void *) _midopt_audit;
    if (strcmp (name, "cy_safe_alloc") == 0) return (void *) cy_safe_alloc;
    if (strcmp (name, "cy_safe_free") == 0) return (void *) cy_safe_free;
    if (strcmp (name, "cy_safe_deref") == 0) return (void *) cy_safe_deref;
    if (strcmp (name, "cy_obj_track") == 0) return (void *) cy_obj_track;
    if (strcmp (name, "cy_obj_note_free") == 0) return (void *) cy_obj_note_free;
    if (strcmp (name, "cy_obj_check") == 0) return (void *) cy_obj_check;
    /* Fiber / channel runtime (cyfiber.h, compiled from src/cyfiber.c) */
    if (strcmp (name, "cy_sched_init") == 0) return (void *) cy_sched_init;
    if (strcmp (name, "cy_sched_run") == 0) return (void *) cy_sched_run;
    if (strcmp (name, "cy_sched_shutdown") == 0) return (void *) cy_sched_shutdown;
    if (strcmp (name, "add_scheduler") == 0) return (void *) add_scheduler;
    if (strcmp (name, "add_schedular") == 0) return (void *) add_schedular;
    if (strcmp (name, "cy_spawn") == 0) return (void *) cy_spawn;
    if (strcmp (name, "cy_spawn8") == 0) return (void *) cy_spawn8;
    if (strcmp (name, "cy_yield") == 0) return (void *) cy_yield;
    if (strcmp (name, "cy_self") == 0) return (void *) cy_self;
    if (strcmp (name, "cy_fiber_outstanding") == 0) return (void *) cy_fiber_outstanding;
    if (strcmp (name, "cy_sleep_ms") == 0) return (void *) cy_sleep_ms;
    if (strcmp (name, "cy_chan_create") == 0) return (void *) cy_chan_create;
    if (strcmp (name, "cy_chan_send_park") == 0) return (void *) cy_chan_send_park;
    if (strcmp (name, "cy_chan_recv_park") == 0) return (void *) cy_chan_recv_park;
    if (strcmp (name, "cy_chan_try_send") == 0) return (void *) cy_chan_try_send;
    if (strcmp (name, "cy_chan_try_recv") == 0) return (void *) cy_chan_try_recv;
    if (strcmp (name, "cy_chan_send_timeout") == 0) return (void *) cy_chan_send_timeout;
    if (strcmp (name, "cy_chan_recv_timeout") == 0) return (void *) cy_chan_recv_timeout;
    if (strcmp (name, "cy_chan_close") == 0) return (void *) cy_chan_close;
    if (strcmp (name, "cy_chan_is_closed") == 0) return (void *) cy_chan_is_closed;
    if (strcmp (name, "cy_chan_size") == 0) return (void *) cy_chan_size;
    if (strcmp (name, "cy_chan_capacity") == 0) return (void *) cy_chan_capacity;
    if (strcmp (name, "cy_chan_dispose") == 0) return (void *) cy_chan_dispose;
    /* Emulated TLS runtime (also bound via _MIR_builtin_func as mir.tls_addr) */
    if (strcmp (name, "mir.tls_addr") == 0 || strcmp (name, "mir_tls_addr") == 0)
      return (void *) mir_tls_addr;
    if (strcmp (name, "mir.tls_base") == 0 || strcmp (name, "mir_tls_base") == 0)
      return (void *) mir_tls_base;
    /* String '+' concatenation / basic-type auto-cast helpers */
    if (strcmp (name, "c2m_str_concat") == 0) return (void *) c2m_str_concat;
    if (strcmp (name, "c2m_str_from_int") == 0) return (void *) c2m_str_from_int;
    if (strcmp (name, "c2m_str_from_uint") == 0) return (void *) c2m_str_from_uint;
    if (strcmp (name, "c2m_str_from_bool") == 0) return (void *) c2m_str_from_bool;
    if (strcmp (name, "c2m_str_from_char") == 0) return (void *) c2m_str_from_char;
    	if (strcmp (name, "c2m_str_from_double") == 0) return (void *) c2m_str_from_double;
    if (strcmp (name, "c2m_str_format_i") == 0) return (void *) c2m_str_format_i;
    if (strcmp (name, "c2m_str_format_u") == 0) return (void *) c2m_str_format_u;
    if (strcmp (name, "c2m_str_format_d") == 0) return (void *) c2m_str_format_d;
    if (strcmp (name, "c2m_str_format_c") == 0) return (void *) c2m_str_format_c;
    if (strcmp (name, "c2m_str_format_s") == 0) return (void *) c2m_str_format_s;
    	if (strcmp (name, "c2m_str_copy") == 0) return (void *) c2m_str_copy;
    	fprintf (stderr, "can not load symbol %s\n", name);
    close_std_libs ();
    exit (1);
  }
  return sym;
}

static int mir_read_func (MIR_context_t ctx MIR_UNUSED) { return t_getc (&curr_input); }

static const char *get_file_name (const char *name, const char *suffix) {
  const char *res = strrchr (name, slash);

  if (res != NULL) name = res + 1;
  VARR_TRUNC (char, temp_string, 0);
  VARR_PUSH_ARR (char, temp_string, name,
                 (res = strrchr (name, '.')) == NULL ? strlen (name) : (size_t) (res - name));
  VARR_PUSH_ARR (char, temp_string, suffix, strlen (suffix) + 1); /* including zero byte */
  return VARR_ADDR (char, temp_string);
}

static FILE *get_output_file (const char *file_name) {
  FILE *f;
  if ((f = fopen (file_name, "wb")) != NULL) return f;
  fprintf (stderr, "cannot create file %s\n", file_name);
  exit (1);  // ???
}

static FILE *get_output_file_from_parts (const char **result_file_name, const char *out_file_name,
                                         const char *source_name, const char *suffix) {
  *result_file_name = out_file_name != NULL ? out_file_name : get_file_name (source_name, suffix);
  return get_output_file (*result_file_name);
}

#if C2MIR_PARALLEL
static void parallel_error (const char *message) {
  fprintf (stderr, "%s -- good bye\n", message);
  exit (1);
}
#endif

static MIR_context_t main_ctx;

struct compiler {
  MIR_context_t ctx;
  int num, busy_p;
  struct input input;
#if C2MIR_PARALLEL
  pthread_t compile_thread;
#endif
};
typedef struct compiler *compiler_t;

static struct compiler *compilers;

static int result_code;

#if C2MIR_PARALLEL

static mir_mutex_t queue_mutex;
static mir_cond_t compile_signal, done_signal;
static size_t inputs_start;

static void *compile (void *arg) {
  compiler_t compiler = arg;
  const char *result_file_name;
  MIR_context_t ctx = compiler->ctx;
  int error_p;
  size_t len;

  for (;;) {
    if (mir_mutex_lock (&queue_mutex)) parallel_error ("error in mutex lock");
    while (VARR_LENGTH (input_t, inputs_to_compile) <= inputs_start)
      if (mir_cond_wait (&compile_signal, &queue_mutex)) parallel_error ("error in cond wait");
    compiler->input = VARR_GET (input_t, inputs_to_compile, inputs_start);
    if (compiler->input.input_name == NULL) {
      if (mir_mutex_unlock (&queue_mutex)) parallel_error ("error in mutex unlock");
      break;
    }
    inputs_start++;
    if (inputs_start > 64 && VARR_LENGTH (input_t, inputs_to_compile) < 2 * inputs_start) {
      len = VARR_LENGTH (input_t, inputs_to_compile) - inputs_start;
      memmove (VARR_ADDR (input_t, inputs_to_compile), /* compact */
               VARR_ADDR (input_t, inputs_to_compile) + inputs_start, len * sizeof (input_t));
      VARR_TRUNC (input_t, inputs_to_compile, len);
      inputs_start = 0;
    }
    compiler->busy_p = TRUE;
    if (mir_mutex_unlock (&queue_mutex)) parallel_error ("error in mutex unlock");
    FILE *f = (!options.asm_p && !options.object_p
                 ? NULL
                 : get_output_file_from_parts (&result_file_name, options.output_file_name,
                                               compiler->input.input_name,
                                               options.asm_p ? ".mir" : ".bmir"));
    error_p = !c2mir_compile (ctx, &compiler->input.options, t_getc, &compiler->input,
                              compiler->input.input_name, f);
    if (mir_mutex_lock (&queue_mutex)) parallel_error ("error in mutex lock");
    compiler->busy_p = FALSE;
    if (compiler->input.code_container != NULL) {
      VARR_DESTROY (uint8_t, compiler->input.code_container);
      compiler->input.code_container = NULL;
    }
    if (error_p) result_code = 1;
    if (mir_cond_signal (&done_signal)) parallel_error ("error in cond signal");
    if (mir_mutex_unlock (&queue_mutex)) parallel_error ("error in mutex unlock");
  }
  return NULL;
}

#endif

static void init_compilers (void) {
  if (threads_num == 0) return;
#if C2MIR_PARALLEL
  if (mir_mutex_init (&queue_mutex, NULL) != 0) {
    fprintf (stderr, "can not create a c2m thread lock -- bye!\n");
    exit (1);
  } else if (mir_cond_init (&compile_signal, NULL) != 0) {
    fprintf (stderr, "can not create a c2m thread signal -- bye!\n");
    exit (1);
  } else if (mir_cond_init (&done_signal, NULL) != 0) {
    fprintf (stderr, "can not create a c2m thread signal -- bye!\n");
    exit (1);
  }
#endif
  compilers = reg_malloc (sizeof (struct compiler) * threads_num);
  for (int i = 0; i < threads_num; i++) {
    compiler_t compiler = &compilers[i];
    compiler->busy_p = FALSE;
    compiler->num = i;
    compiler->ctx = MIR_init ();
    c2mir_init (compiler->ctx);
#if C2MIR_PARALLEL
    mir_thread_attr_t attr;
    if (mir_thread_attr_init (&attr) != 0
        || mir_thread_attr_setstacksize (&attr, 2 * 1024 * 1024) != 0) {
      fprintf (stderr, "can not increase c2m thread stack size -- bye!\n");
      exit (1);
    }
    if (mir_thread_create (&compiler->compile_thread, &attr, compile, compiler) != 0) {
      fprintf (stderr, "can not create a c2m thread -- bye!\n");
      exit (1);
    }
#endif
  }
}

static void finish_compilers (void) {
  if (threads_num == 0) return;
#if C2MIR_PARALLEL
  if (mir_mutex_destroy (&queue_mutex) != 0 || mir_cond_destroy (&compile_signal) != 0
      || mir_cond_destroy (&done_signal) != 0) {  // ???
    parallel_error ("can not destroy compiler mutex or signals");
    exit (1);
  }
#endif
  for (int i = 0; i < threads_num; i++) {
    compiler_t compiler = &compilers[i];
    c2mir_finish (compiler->ctx);
    MIR_finish (compiler->ctx);
  }
}

#if C2MIR_PARALLEL
static void signal_compilers_to_finish (int cancel_p) {
  if (mir_mutex_lock (&queue_mutex)) parallel_error ("error in mutex lock");
  if (cancel_p) {
    inputs_start = 0;
    VARR_TRUNC (input_t, inputs_to_compile, 0);
  }
  curr_input.input_name = NULL; /* flag to finish threads */
  VARR_PUSH (input_t, inputs_to_compile, curr_input);
  if (mir_cond_broadcast (&compile_signal)) parallel_error ("error in cond broadcast");
  if (mir_mutex_unlock (&queue_mutex)) parallel_error ("error in mutex unlock");
}
#endif

static void send_to_compile (input_t *input) {
  if (input == NULL) { /* finish compilation */
#if C2MIR_PARALLEL
    if (threads_num >= 1) {
      signal_compilers_to_finish (FALSE);
      for (int i = 0; i < threads_num; i++) mir_thread_join (compilers[i].compile_thread, NULL);
    }
#endif
    return;
  }
  if (!C2MIR_PARALLEL || threads_num == 0) {
    const char *result_file_name;
    FILE *f;

    f = (!options.asm_p && !options.object_p
           ? NULL
           : get_output_file_from_parts (&result_file_name, options.output_file_name,
                                         input->input_name, options.asm_p ? ".mir" : ".bmir"));
    if (!c2mir_compile (main_ctx, &input->options, t_getc, input, input->input_name, f))
      result_code = 1;
    if (input->code_container != NULL) VARR_DESTROY (uint8_t, input->code_container);
    return;
  }
#if C2MIR_PARALLEL
  if (mir_mutex_lock (&queue_mutex)) parallel_error ("error in c2m mutex lock");
  VARR_PUSH (input_t, inputs_to_compile, *input);
  if (mir_cond_broadcast (&compile_signal)) parallel_error ("error in c2m cond broadcast");
  if (mir_mutex_unlock (&queue_mutex)) parallel_error ("error in c2m mutex unlock");
#endif
}

#if C2MIR_PARALLEL

static void move_modules_main_context (MIR_context_t ctx) {
  MIR_module_t module, next_module;

  for (module = DLIST_HEAD (MIR_module_t, *MIR_get_module_list (ctx)); module != NULL;
       module = next_module) {
    next_module = DLIST_NEXT (MIR_module_t, module);
    MIR_change_module_ctx (ctx, module, main_ctx);
  }
}

static int module_cmp (const void *a1, const void *a2) {
  MIR_module_t m1 = *(MIR_module_t *) a1, m2 = *(MIR_module_t *) a2;
  return strcmp (m1->name, m2->name);
}

DEF_VARR (MIR_module_t);

static void sort_modules (MIR_context_t ctx) {
  MIR_module_t module;
  DLIST (MIR_module_t) *list = MIR_get_module_list (ctx);
  VARR (MIR_module_t) * modules;

  VARR_CREATE (MIR_module_t, modules, &default_alloc, 16);
  while ((module = DLIST_HEAD (MIR_module_t, *list)) != NULL) {
    DLIST_REMOVE (MIR_module_t, *list, module);
    VARR_PUSH (MIR_module_t, modules, module);
  }
  qsort (VARR_ADDR (MIR_module_t, modules), VARR_LENGTH (MIR_module_t, modules),
         sizeof (MIR_module_t), module_cmp);
  for (size_t i = 0; i < VARR_LENGTH (MIR_module_t, modules); i++)
    DLIST_APPEND (MIR_module_t, *list, VARR_GET (MIR_module_t, modules, i));
  VARR_DESTROY (MIR_module_t, modules);
}
#endif

/* -fcheck-whole-allocs: assemble every source file in source_file_names into
   one virtual TU buffer separated by `#line` directives so the preprocessor,
   parser, check, and ownership passes all see a single combined module.

   Returns 1 on success (combined buffer placed in `out`, populated by
   VARR_PUSH), 0 otherwise (mixed inputs / stdin / .bmir present).  Caller
   keeps ownership of `out` and is responsible for VARR_DESTROY.

   Each file is preceded by `#line 1 "<name>"` so diagnostics report the
   original filename and line number even though the parser is reading a
   stitched buffer. */
/* Append the rest of F to OUT.  Reads in blocks: one getc and one VARR_PUSH
   per byte was slow on large sources, and quadratic under callgrind, which
   lost track of the push's return on aarch64. */
static void read_file_into (FILE *f, VARR (uint8_t) * out) {
  uint8_t buf[65536];
  size_t n;

  while ((n = fread (buf, 1, sizeof (buf), f)) > 0) VARR_PUSH_ARR (uint8_t, out, buf, n);
}

static int build_whole_program_buffer (VARR (uint8_t) *out, const char **virt_name) {
  size_t nfiles = VARR_LENGTH (char_ptr_t, source_file_names);
  if (nfiles < 2) return 0;
  for (size_t k = 0; k < nfiles; k++) {
    const char *nm = VARR_GET (char_ptr_t, source_file_names, k);
    size_t ln = strlen (nm);
    if (strcmp (nm, STDIN_SOURCE_NAME) == 0) return 0;
    if ((ln >= 5 && strcmp (nm + ln - 5, ".bmir") == 0)
        || (ln >= 4 && strcmp (nm + ln - 4, ".mir") == 0))
      return 0;
  }
  for (size_t k = 0; k < nfiles; k++) {
    const char *nm = VARR_GET (char_ptr_t, source_file_names, k);
    char header[2048];
    /* IMPORTANT: no leading newline before the #line directive.  The c2mir
       preprocessor counts a leading `\n` against the *previous* file's
       line tally instead of resetting cleanly, which causes the file
       content to be reported at the previous file's exit line + offset.
       Putting `#line` at column 0 of its own buffer line avoids it. */
    int hn = snprintf (header, sizeof (header), "#line 1 \"%s\"\n", nm);
    if (hn < 0) return 0;
    /* Ensure the #line directive starts on its own line (the first file
       prepends nothing because the buffer is empty; subsequent files need
       a separating newline to start a fresh source line). */
    if (VARR_LENGTH (uint8_t, out) > 0) VARR_PUSH (uint8_t, out, (uint8_t) '\n');
    for (int j = 0; j < hn; j++) VARR_PUSH (uint8_t, out, (uint8_t) header[j]);
    FILE *f = fopen (nm, "rb");
    if (f == NULL) {
      fprintf (stderr, "can not open %s -- goodbye\n", nm);
      exit (1);
    }
    read_file_into (f, out);
    fclose (f);
  }
  VARR_PUSH (uint8_t, out, 0); /* NUL terminator like the per-file path does */
  *virt_name = VARR_GET (char_ptr_t, source_file_names, 0); /* attribute diagnostics to first file by default; #line overrides */
  return 1;
}

/* JIT-generated code is not a well-behaved C callee: GNU
   `register ... asm("r13")` (and other hard-assigned globals) are
   omitted from the MIR prologue save set, so -eg `main` can clobber
   SysV callee-saved GPRs.  Isolate that from the driver's frame. */
#if defined(__GNUC__) || defined(__clang__)
#define CLASSYC_NOINLINE __attribute__ ((noinline))
#else
#define CLASSYC_NOINLINE
#endif

static CLASSYC_NOINLINE int
call_jit_main (uint64_t (*fn) (int, void *, char **), int argc, void *argv, char **env) {
#if defined(__x86_64__) && !defined(_WIN32)
  long result, argc_l = (long) argc;

  /* Copy inputs into call-clobbered regs first so later pushes can
     reuse rbx/rbp/r12-r15.  SysV: rsp ≡ 0 immediately before call. */
  __asm__ volatile (
      "movq %1, %%rdi\n\t"
      "movq %2, %%rsi\n\t"
      "movq %3, %%rdx\n\t"
      "movq %4, %%r11\n\t"
      "pushq %%rbx\n\t"
      "pushq %%rbp\n\t"
      "pushq %%r12\n\t"
      "pushq %%r13\n\t"
      "pushq %%r14\n\t"
      "pushq %%r15\n\t"
      "movq %%rsp, %%rbp\n\t"
      "andq $-16, %%rsp\n\t"
      "callq *%%r11\n\t"
      "movq %%rbp, %%rsp\n\t"
      "popq %%r15\n\t"
      "popq %%r14\n\t"
      "popq %%r13\n\t"
      "popq %%r12\n\t"
      "popq %%rbp\n\t"
      "popq %%rbx\n\t"
      : "=a"(result)
      : "r"(argc_l), "r"(argv), "r"(env), "r"(fn)
      : "rcx", "rdi", "rsi", "rdx", "r8", "r9", "r10", "r11", "cc", "memory");
  return (int) result;
#else
  int result = (int) fn (argc, argv, env);
#if defined(__GNUC__) || defined(__clang__)
  __asm__ volatile ("" : "+r"(result) : : "memory");
#endif
  return result;
#endif
}

int main (int argc, char *argv[], char *env[]) {
  int i, bin_p;
  size_t len;

  interp_exec_p = gen_exec_p = lazy_gen_exec_p = lazy_bb_gen_exec_p = FALSE;
  VARR_CREATE (void_ptr_t, allocated, &default_alloc, 100);
  VARR_CREATE (char_ptr_t, source_file_names, &default_alloc, 32);
  VARR_CREATE (char_ptr_t, exec_argv, &default_alloc, 32);
  VARR_CREATE (lib_t, cmdline_libs, &default_alloc, 16);
  VARR_CREATE (char_ptr_t, lib_dirs, &default_alloc, 16);
  for (size_t n = 0; n < sizeof (std_lib_dirs) / sizeof (char_ptr_t); n++)
    VARR_PUSH (char_ptr_t, lib_dirs, std_lib_dirs[n]);
  std_lib_dirs_num = VARR_LENGTH (char_ptr_t, lib_dirs);
  VARR_CREATE (input_t, inputs_to_compile, &default_alloc, 32);
  options.prepro_output_file = NULL;
  VARR_CREATE (char, temp_string, &default_alloc, 0);
  expand_response_files (&argc, &argv);
	  init_options (argc, argv);

	  /* Darwin compiler identity lives in include/mirc.h (the environment
	     stream `add_standard_includes` actually preprocesses).  A previous
	     attempt to `-D__GNUC__` here never reached the preprocessor:
	     `init_options()` had already snapshotted `macro_commands`. */

	  main_ctx = MIR_init ();
	  if (!C2MIR_PARALLEL || threads_num <= 0) c2mir_init (main_ctx);
	  init_compilers ();
	  result_code = 0;

	  /* -fcheck-whole-allocs (whole-program ownership analysis).  Stitch every
	     source file in source_file_names into one combined buffer separated by
	     `#line` directives, then drop it into curr_input.code so the existing
	     main loop runs it as a single virtual TU.  Threading is forced off so
	     all of check + ownership + gen happens in one context; the MIR module
	     comes out as one unit and `-o foo.bmir` writes a unified output.  */
	  static VARR (uint8_t) *whole_buf;  /* outlives main loop */
	  if (options.check_whole_allocs_p && curr_input.code == NULL
	      && VARR_LENGTH (char_ptr_t, source_file_names) >= 2) {
	    const char *vname = NULL;
	    VARR_CREATE (uint8_t, whole_buf, &default_alloc, 16384);
	    if (build_whole_program_buffer (whole_buf, &vname)) {
	      curr_input.code     = VARR_ADDR (uint8_t, whole_buf);
	      curr_input.code_len = VARR_LENGTH (uint8_t, whole_buf) - 1; /* exclude NUL */
	      /* Synthetic input name: not COMMAND_LINE_SOURCE_NAME, so c2mir_compile
	         writes the bmir to the -o file rather than diverting to stderr. */
	      curr_input.input_name = vname != NULL ? vname : "<whole-program>";
	      /* Empty the source_file_names list so the per-file loop does not
	         then try to re-open each file; downstream code checks code != NULL
	         and routes through the command-line-script path with input_name
	         = our synthetic name + #line directives restoring real names. */
	      VARR_TRUNC (char_ptr_t, source_file_names, 0);
	      if (options.verbose_p)
	        fprintf (stderr,
	                 "[whole-allocs] stitched %zu source files into a single TU\n",
	                 (size_t) (VARR_LENGTH (uint8_t, whole_buf) - 1));
	      (void) vname;
	    } else {
	      VARR_DESTROY (uint8_t, whole_buf);
	      whole_buf = NULL;
	      fprintf (stderr,
	               "-fcheck-whole-allocs: needs >=2 source files, all .cy/.c "
	               "(no .bmir/.mir, no stdin) -- ignoring flag\n");
	    }
	  }
  /* The main loop normally resets curr_input.input_name at the top of each
     iteration, but the whole-allocs path needs to preserve the synthetic
     name across the first iteration.  Save it now and re-stamp it before
     the reset below. */
  const char *preserved_input_name = curr_input.input_name;
  for (i = 0, options.module_num = 0;; i++, options.module_num++) {
    curr_input.input_name = (i == 0 ? preserved_input_name : NULL);
    if (i == 0) { /* check and modify options */
      if (curr_input.code == NULL && VARR_LENGTH (char_ptr_t, source_file_names) == 0) {
        fprintf (stderr, "No source file is given -- good bye.\n");
        exit (1);
      }
      if (curr_input.code != NULL && VARR_LENGTH (char_ptr_t, source_file_names) > 0) {
        fprintf (stderr, "-s and other sources on the command line -- good bye.\n");
        exit (1);
      }
      for (size_t j = 0; j < VARR_LENGTH (char_ptr_t, source_file_names); j++)
        if (strcmp (VARR_GET (char_ptr_t, source_file_names, j), STDIN_SOURCE_NAME) == 0
            && VARR_LENGTH (char_ptr_t, source_file_names) > 1) {
          fprintf (stderr, "-i and sources on the command line -- good bye.\n");
          exit (1);
        }
      if (options.output_file_name == NULL && options.prepro_only_p) {
        options.prepro_output_file = stdout;
      } else if (options.output_file_name != NULL) {
#if defined(__unix__) || defined(__APPLE__)
        if (VARR_LENGTH (char_ptr_t, source_file_names) == 1) {
          const char *source_name = VARR_GET (char_ptr_t, source_file_names, 0);

          if (strcmp (source_name, STDIN_SOURCE_NAME) != 0) {
            struct stat stat1, stat2;

            stat (source_name, &stat1);
            stat (options.output_file_name, &stat2);
            if (stat1.st_dev == stat2.st_dev && stat1.st_ino == stat2.st_ino) {
              fprintf (stderr, "-o %s will rewrite input source file %s -- good bye.\n",
                       options.output_file_name, source_name);
              exit (1);
            }
          }
        }
#endif
        if (options.prepro_only_p) {
          if (options.output_file_name != NULL
              && (options.prepro_output_file = fopen (options.output_file_name, "wb")) == NULL) {
            fprintf (stderr, "cannot create file %s -- good bye.\n", options.output_file_name);
            exit (1);
          }
        } else if ((options.asm_p || options.object_p)
                   && VARR_LENGTH (char_ptr_t, source_file_names) > 1) {
          fprintf (stderr, "-S or -c with -o for multiple files -- good bye.\n");
          exit (1);
        }
      }
    }
    curr_input.curr_char = 0;
    curr_input.code_container = NULL;
    if (curr_input.code != NULL) { /* command line script or whole-program stitched TU */
      if (i > 0) break;
      /* If the whole-allocs path stashed a virtual input name on curr_input,
         keep it so c2mir_compile writes its bmir to the requested -o file
         instead of dumping textual MIR (the COMMAND_LINE_SOURCE_NAME branch
         inside c2mir_compile diverts output to message_file). */
      if (curr_input.input_name == NULL)
        curr_input.input_name = COMMAND_LINE_SOURCE_NAME;
    } else { /* stdin input or files given on the command line: */
      FILE *f;

      if (i >= (int) VARR_LENGTH (char_ptr_t, source_file_names)) break;
      curr_input.input_name = VARR_GET (char_ptr_t, source_file_names, i);
      if (strcmp (curr_input.input_name, STDIN_SOURCE_NAME) == 0) {
        f = stdin;
      } else if ((f = fopen (curr_input.input_name, "rb")) == NULL) {
        fprintf (stderr, "can not open %s -- goodbye\n", curr_input.input_name);
        exit (1);
      }
      VARR_CREATE (uint8_t, curr_input.code_container, &default_alloc, 1000);
      read_file_into (f, curr_input.code_container);
      curr_input.code_len = VARR_LENGTH (uint8_t, curr_input.code_container);
      VARR_PUSH (uint8_t, curr_input.code_container, 0);
      curr_input.code = VARR_ADDR (uint8_t, curr_input.code_container);
      fclose (f);
    }
    assert (curr_input.input_name != NULL);
    len = strlen (curr_input.input_name);
    if ((bin_p = len >= 5 && strcmp (curr_input.input_name + len - 5, ".bmir") == 0)
        || (len >= 4 && strcmp (curr_input.input_name + len - 4, ".mir") == 0)) {
      DLIST (MIR_module_t) *mlist = MIR_get_module_list (main_ctx);
      MIR_module_t m, last_m = DLIST_TAIL (MIR_module_t, *mlist);
      const char *result_file_name;
      FILE *f;

      if (bin_p) {
        MIR_read_with_func (main_ctx, mir_read_func);
      } else {
        curr_input.code_len++; /* include zero byte */
        MIR_scan_string (main_ctx, (char *) curr_input.code);
      }
      if (curr_input.code_container != NULL) VARR_DESTROY (uint8_t, curr_input.code_container);
      if (!options.prepro_only_p && !options.syntax_only_p
          && ((bin_p && !options.object_p && options.asm_p)
              || (!bin_p && !options.asm_p && options.object_p))) {
        f = get_output_file_from_parts (&result_file_name, options.output_file_name,
                                        curr_input.input_name, bin_p ? ".mir" : ".bmir");
        for (m = last_m == NULL ? DLIST_HEAD (MIR_module_t, *mlist)
                                : DLIST_NEXT (MIR_module_t, last_m);
             m != NULL; m = DLIST_NEXT (MIR_module_t, m))
          (bin_p ? MIR_output_module : MIR_write_module) (main_ctx, f, m);
        if (ferror (f) || fclose (f)) {
          fprintf (stderr, "error in writing file %s\n", result_file_name);
          result_code = 1;
        }
      }
    } else {
      curr_input.options = options;
      send_to_compile (&curr_input);
    }
    curr_input.code = NULL; /* no cmd line input anymore */
  }
  send_to_compile (NULL);
  if (options.prepro_output_file != NULL
      && (ferror (options.prepro_output_file)
          || (options.prepro_output_file != stdout && fclose (options.prepro_output_file)))) {
    fprintf (stderr, "error in writing to file %s\n", options.output_file_name);
    result_code = 1;
  }
  if (result_code == 0 && !options.prepro_only_p && !options.syntax_only_p && !options.asm_p
      && !options.object_p) {
    MIR_val_t val;
    MIR_module_t module;
    MIR_item_t func, main_func = NULL;
    uint64_t (*fun_addr) (int, void *argv, char *env[]);
    double start_time;

#if C2MIR_PARALLEL
    if (threads_num > 0) {
      for (i = 0; i < threads_num; i++) move_modules_main_context (compilers[i].ctx);
      sort_modules (main_ctx);
    }
#endif
    /* Permit identical function definitions to appear in more than one loaded
       module.  Compiling several source files together produces one MIR module
       per file (per TU); a class (or any inline helper) defined in a shared
       header is therefore emitted by every TU that includes it, yielding
       duplicate `Class_method__...` symbols.  Without this, MIR_load_module
       aborts with "func ... is prohibited for redefinition".  Enabling redef
       permission gives C++-inline / ODR semantics: the definitions are
       identical, so linking to any one of them is correct.  (For a single TU
       there are no cross-module duplicates, so this is a no-op there.) */
    MIR_set_func_redef_permission (main_ctx, TRUE);
    for (module = DLIST_HEAD (MIR_module_t, *MIR_get_module_list (main_ctx)); module != NULL;
         module = DLIST_NEXT (MIR_module_t, module)) {
      for (func = DLIST_HEAD (MIR_item_t, module->items); func != NULL;
           func = DLIST_NEXT (MIR_item_t, func))
        if (func->item_type == MIR_func_item && strcmp (func->u.func->name, "main") == 0)
          main_func = func;
      MIR_load_module (main_ctx, module);
    }
    if (main_func == NULL) {
      fprintf (stderr, "cannot link program w/o main function\n");
      result_code = 1;
    } else if (!interp_exec_p && !gen_exec_p && !lazy_gen_exec_p && !lazy_bb_gen_exec_p) {
      const char *file_name
        = options.output_file_name == NULL ? "a.bmir" : options.output_file_name;
      FILE *f = fopen (file_name, "wb");

      if (f == NULL) {
        fprintf (stderr, "cannot open file %s\n", file_name);
        result_code = 1;
      } else {
        start_time = real_usec_time ();
        MIR_write (main_ctx, f);
        if (ferror (f) || fclose (f)) {
          fprintf (stderr, "error in writing file %s\n", file_name);
          result_code = 1;
        } else if (options.verbose_p) {
          fprintf (stderr, "binary output      -- %.0f msec\n",
                   (real_usec_time () - start_time) / 1000.0);
        }
      }
    } else {
      open_std_libs ();
      MIR_load_external (main_ctx, "abort", fancy_abort);
      MIR_load_external (main_ctx, "_MIR_flush_code_cache", _MIR_flush_code_cache);
      start_time = real_usec_time ();
      if (interp_exec_p) {
        MIR_set_inline_level (optimize_level >= 0 ? optimize_level : 2);
        if (options.verbose_p)
          fprintf (stderr, "MIR link interp start  -- %.0f usec\n", real_usec_time () - start_time);
        MIR_link (main_ctx, MIR_set_interp_interface, import_resolver);
        if (options.verbose_p) {
          const MIR_link_stats_t *st = MIR_get_link_stats ();
          fprintf (stderr, "MIR inlines            -- %.0f msec (calls=%lu)\n", st->inline_ms,
                   st->n_inlined);
          fprintf (stderr, "MIR Link finish        -- %.0f msec\n",
                   (real_usec_time () - start_time) / 1000.0);
        }
        start_time = real_usec_time ();
        for (MIR_module_t m = DLIST_HEAD (MIR_module_t, *MIR_get_module_list (main_ctx));
             m != NULL; m = DLIST_NEXT (MIR_module_t, m)) {
          for (MIR_item_t it = DLIST_HEAD (MIR_item_t, m->items); it != NULL;
               it = DLIST_NEXT (MIR_item_t, it)) {
            if (it->item_type == MIR_func_item && it->u.func != NULL && it->u.func->name != NULL
                && strncmp (it->u.func->name, "__classyc_static_init_", 22) == 0) {
              MIR_val_t init_val;
              MIR_interp (main_ctx, it, &init_val, 0);
            }
          }
        }
        MIR_interp (main_ctx, main_func, &val, 3,
                    (MIR_val_t){.i = VARR_LENGTH (char_ptr_t, exec_argv)},
                    (MIR_val_t){.a = (void *) VARR_ADDR (char_ptr_t, exec_argv)},
                    (MIR_val_t){.a = (void *) env});
        /* void main() leaves the return register unset; treat as 0 (C99 §5.1.2.2.3) */
        result_code = (main_func->u.func->nres == 0) ? 0 : (int) val.i;
        if (options.verbose_p) {
          fprintf (stderr, "  execution       -- %.0f usec\n", real_usec_time () - start_time);
          fprintf (stderr, "exit code: %lu\n", (long unsigned) result_code);
        }
        /* Real exit here, not a fall-through return from this main(): any
           atexit() the .cy program registered (e.g. cobjarena.h's leak
           sweep) holds a function pointer into MIR-interpreted code that
           MIR_finish() below tears down. libc only runs atexit callbacks
           when the process actually terminates, so if we let control fall
           through to MIR_finish() first, the callback fires against freed
           state. Exiting now runs them while everything is still live. */
        fflush (NULL);
        exit (result_code);
      } else {
        int fun_argc = (int) VARR_LENGTH (char_ptr_t, exec_argv);
        const char **fun_argv = VARR_ADDR (char_ptr_t, exec_argv);

        if (options.verbose_p)
          fprintf (stderr, "MIR gen init start         -- %.0f usec\n",
                   real_usec_time () - start_time);
        MIR_gen_init (main_ctx);
        if (options.verbose_p)
          fprintf (stderr, "MIR gen init finish         -- %.0f usec\n",
                   real_usec_time () - start_time);
        if (optimize_level >= 0)
          MIR_gen_set_optimize_level (main_ctx, (unsigned) optimize_level);
        /* Match MIR_gen -On.  Unspecified (-1) is MIR default 2.  -g keeps
           every call as a frame (stack traces, debugger). */
        MIR_set_inline_level (options.debug_info_p ? 0 : optimize_level >= 0 ? optimize_level : 2);
        if (gen_debug_level >= 0) {
          MIR_gen_set_debug_file (main_ctx, stderr);
          MIR_gen_set_debug_level (main_ctx, gen_debug_level);
        }
        MIR_link (main_ctx,
                  gen_exec_p        ? MIR_set_gen_interface
                  : lazy_gen_exec_p ? MIR_set_lazy_gen_interface
                                    : MIR_set_lazy_bb_gen_interface,
                  import_resolver);
        if (options.verbose_p) {
          const MIR_link_stats_t *st = MIR_get_link_stats ();
          fprintf (stderr, "MIR simplify           -- %.0f msec\n", st->simplify_ms);
          fprintf (stderr,
                   "MIR inlines            -- %.0f msec (calls=%lu, insns %lu -> %lu, "
                   "skip callee=%lu growth=%lu cap=%lu level=%lu)\n",
                   st->inline_ms, st->n_inlined, st->n_insns_before, st->n_insns_after,
                   st->skipped_callee, st->skipped_growth, st->skipped_cap, st->skipped_level);
          if (st->max_func_name[0] != '\0')
            fprintf (stderr, "MIR largest after inline: %s (%lu insns)\n", st->max_func_name,
                     st->max_func_insns);
          fprintf (stderr, "MIR gen                -- %.0f msec\n", st->interface_ms);
          MIR_gen_dump_timing (stderr);
          fprintf (stderr, "MIR link finish        -- %.0f msec\n",
                   (real_usec_time () - start_time) / 1000.0);
        }
        /* Stack traces for crashes and uncaught exceptions: function names
           always; parameters and source lines with -g. */
        classyc_register_jit_funcs (main_ctx);
        cstktr_mir_ctx = main_ctx; /* enable lazy lookup for -el/-eb */
        classyc_install_crash_handlers ();
        cy__exc_trace_hook = classyc_exc_stacktrace;
        cy__mem_where_hook = classyc_mem_where; /* CY_MEM_STATS=2 object sites */
        cy__exc_capture_hook = classyc_exc_capture;
        if (options.verbose_p)
          fprintf (stderr, "stack-trace handlers installed (%zu funcs registered)\n",
                   cstktr_count);
        fun_addr = main_func->addr;
        start_time = real_usec_time ();
        for (MIR_module_t m = DLIST_HEAD (MIR_module_t, *MIR_get_module_list (main_ctx));
             m != NULL; m = DLIST_NEXT (MIR_module_t, m)) {
          for (MIR_item_t it = DLIST_HEAD (MIR_item_t, m->items); it != NULL;
               it = DLIST_NEXT (MIR_item_t, it)) {
            if (it->item_type == MIR_func_item && it->u.func != NULL && it->u.func->name != NULL
                && strncmp (it->u.func->name, "__classyc_static_init_", 22) == 0
                && it->addr != NULL) {
              ((void (*) (void)) it->addr) ();
            }
          }
        }
        result_code = call_jit_main (fun_addr, fun_argc, (void *) fun_argv, env);
        /* void main() has no return register — treat as exit 0 */
        if (main_func->u.func->nres == 0) result_code = 0;
        if (options.verbose_p) {
          fprintf (stderr, "  execution       -- %.0f msec\n",
                   (real_usec_time () - start_time) / 1000.0);
          fprintf (stderr, "exit code: %d\n", result_code);
        }
        /* Real exit here, not a fall-through return from this main(): any
           atexit() the .cy program registered (e.g. cobjarena.h's leak
           sweep) holds a JIT-compiled function pointer. MIR_gen_finish()
           below unmaps that generated code, and libc only runs atexit
           callbacks when the process actually terminates -- so falling
           through first means the callback fires into unmapped memory.
           Exiting now runs it while the code is still live. */
        fflush (NULL);
        exit (result_code);
      }
    }
  }
  close_cmdline_libs ();
  close_std_libs ();
  finish_compilers ();
  if (!C2MIR_PARALLEL || threads_num <= 0) c2mir_finish (main_ctx);
  MIR_finish (main_ctx);
  VARR_DESTROY (char, temp_string);
  VARR_DESTROY (char_ptr_t, headers);
  VARR_DESTROY (char_ptr_t, system_include_dirs);
  VARR_DESTROY (macro_command_t, macro_commands);
  VARR_DESTROY (char_ptr_t, lib_dirs);
  VARR_DESTROY (lib_t, cmdline_libs);
  VARR_DESTROY (char_ptr_t, source_file_names);
  VARR_DESTROY (char_ptr_t, exec_argv);
  VARR_DESTROY (input_t, inputs_to_compile);
  for (size_t n = 0; n < VARR_LENGTH (void_ptr_t, allocated); n++)
    MIR_free (&default_alloc, VARR_GET (void_ptr_t, allocated, n));
  VARR_DESTROY (void_ptr_t, allocated);
  return result_code;
}
