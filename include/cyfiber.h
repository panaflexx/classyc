/* cyfiber.h — Cooperative fibers + channels runtime for ClassyC
 *
 * Go-style concurrency on top of minicoro (ext/ccchan/minicoro.h):
 *
 *   go worker(ch);            // compiler syntax (-ffibers) → cy_spawn8(...)
 *   await;                    // pure cooperative yield      → cy_yield()
 *   add_scheduler(4);         // explicit runtime: init 4 workers + run
 *
 * Scheduler model:
 *   - Stackful fibers (minicoro), cooperative: a fiber runs until it yields
 *     (await / cy_yield) or parks on a channel (cy_chan_*_park).
 *   - Per-worker ready queues with condition variables: blocked fibers park
 *     off the run queue (zero spin-polling) and are woken directly onto their
 *     owning worker's ready queue when a peer sends, receives, or closes.
 *   - cy_sched_init(n<=1): single-OS-thread scheduler pumped by cy_sched_run()
 *     on the calling thread (and by main-thread channel ops via cy_sched_step).
 *   - cy_sched_init(n>1):  pool of n pthread workers; every fiber is PINNED
 *     to one worker for its whole life (never resumed cross-thread).
 *   - Channels use a unified ring buffer + intrusive stack-allocated waiter
 *     queues (sendq/recvq) with direct handoff (sendDirect) for both
 *     unbuffered (cap=0) and buffered channels.  Raw OS pthreads block on
 *     stack condition variables with zero polling sleeps.
 *   - Shutdown order per program: producers stop → channels close →
 *     scheduler drains → cy_sched_run returns.
 *
 * Where the implementation lives (declarations below are always visible):
 *   JIT  (-eg): compiled into the `classyc` driver from src/cyfiber.c and
 *               bound by the driver's import_resolver.
 *   AOT:        src/mir-aot-runtime.c under #ifdef CHANFIBERS
 *               (classyc-aot.sh -ffibers compiles it with -DCHANFIBERS).
 *   Host tool:  #define CYFIBER_IMPLEMENTATION in exactly one C TU that
 *               includes this header (needs -I ext/ccchan).
 *
 * Caveats (v1):
 *   - await / channel parking is cooperative: a fiber that blocks in a raw
 *     syscall or spins forever without yielding stalls its whole worker.
 *   - The exception runtime (cyexc) keeps its frame stack per-thread
 *     (_Thread_local), so try/catch works independently on every worker.
 *     A throw still unwinds only the CURRENT thread's stack: always catch
 *     inside the same fiber (or the same worker) that throws.
 *   - Each fiber has its own String/object arenas (the arena hook below,
 *     installed by cyfiber-arena.h where the String runtime lives), swapped
 *     in while it runs.  Chan<String> holds a reference for a String in
 *     flight (chan.h); a raw cy_chan_* user moves bare pointers.
 */
#ifndef CLASSYC_CYFIBER_H
#define CLASSYC_CYFIBER_H

/* ── Opaque handles ─────────────────────────────────────────────────────── */
typedef struct cy_fiber cy_fiber;
typedef struct cy_chan_impl *cy_chan;

typedef void (*cy_fiber_fn)(void *arg);

/* ── Scheduler (explicit runtime) ───────────────────────────────────────── */
void      cy_sched_init(int n_workers); /* <=1: caller-thread; >1: worker pool */
void      cy_sched_run(void);           /* block until every fiber has finished */
void      cy_sched_shutdown(void);      /* destroy remaining fibers, reset */
void      add_scheduler(int threads);   /* { cy_sched_init(threads); cy_sched_run(); } */
void      add_schedular(int threads);   /* alias of add_scheduler */

/* ── Fibers ─────────────────────────────────────────────────────────────── */
cy_fiber *cy_spawn(cy_fiber_fn fn, void *arg);
/* Lowering target of `go f(a0,…,aN)` (N ≤ 8, GP-class args only).
   Packs the args on the heap and spawns a trampoline fiber. */
void      cy_spawn8(void *fn, long nargs,
                    long a0, long a1, long a2, long a3,
                    long a4, long a5, long a6, long a7);
void      cy_yield(void);               /* `await` target; safe to call outside fibers */
cy_fiber *cy_self(void);
long      cy_fiber_outstanding(void);   /* number of live fibers */
void      cy_sleep_ms(int ms);          /* fiber-friendly sleep (yields) */

/* Per-fiber arenas.  The String and object arenas are per-thread stacks
   released to a mark at scope exit, so fibers sharing a worker would free
   each other's Strings.  The arena owner (cyfiber-arena.h) installs a hook
   that swaps a fiber's own arena state in while it runs: op 0 when it is
   resumed, 1 when it yields, 2 when it has finished (sweep and free). */
typedef void (*cy_fiber_arena_fn)(void **state, int op);
void      cy_fiber_set_arena_hook(cy_fiber_arena_fn fn);
void      cy_fiber_set_rc_drop(void (*fn) (void *));

/* ── Channels (thin typed-by-size wrapper over cchan) ─────────────────────
   capacity 0 = unbuffered rendezvous (Go: make(chan T)), >0 = buffered.
   Park ops never block the OS thread: try → yield → retry. */
cy_chan   cy_chan_create(int capacity, int msg_size);
int       cy_chan_send_park(cy_chan c, const void *msg); /* 1 sent, 0 closed */
int       cy_chan_recv_park(cy_chan c, void *msg);       /* 1 got, 0 closed+drained */
int       cy_chan_try_send(cy_chan c, const void *msg);  /* 1 sent, 0 full, -1 closed */
int       cy_chan_try_recv(cy_chan c, void *msg);        /* 1 got, 0 empty, -1 closed+drained */
int       cy_chan_send_timeout(cy_chan c, const void *msg, int ms); /* 1 / 0 timeout / -1 closed */
int       cy_chan_recv_timeout(cy_chan c, void *msg, int ms);
int       cy_chan_close(cy_chan c);                      /* 1 closed now, 0 already closed */
int       cy_chan_is_closed(cy_chan c);
int       cy_chan_size(cy_chan c);                       /* buffered depth */
int       cy_chan_capacity(cy_chan c);
void      cy_chan_dispose(cy_chan c);

#endif /* CLASSYC_CYFIBER_H */

/* ══════════════════════════ Implementation ═══════════════════════════════
   Host-compiled only (gcc).  ClassyC translation units never define
   CYFIBER_IMPLEMENTATION, so they only see the declarations above. */
#ifdef CYFIBER_IMPLEMENTATION
#ifndef CLASSYC_CYFIBER_IMPL
#define CLASSYC_CYFIBER_IMPL

/* Host-compiled with gcc/clang: real __thread / _Thread_local works. */
#define MINICORO_IMPL
#include "minicoro.h"

#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <sched.h>
#include <unistd.h>
#include <time.h>

#define CY_FIBER_STACK (64 * 1024)
#define CY_MAX_WORKERS 64
#define CY_GO_MAX_ARGS 8

enum {
    CY_F_READY   = 0,
    CY_F_RUNNING = 1,
    CY_F_PARKING = 2,
    CY_F_PARKED  = 3,
    CY_F_DEAD    = 4
};

struct cy_fiber {
    mco_coro        *co;
    int              worker;     /* pinned worker index (0 in single-thread mode) */
    void            *arena;      /* its String/object arena state (arena hook) */
    struct cy_fiber *next_ready; /* intrusive FIFO link in worker ready queue */
    struct cy_fiber *all_prev;   /* global live-fiber list (spawn/reap/shutdown only) */
    struct cy_fiber *all_next;
    int              state;      /* CY_F_* (atomic transitions for park/wake) */
};

typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t  cond;
    cy_fiber       *head;
    cy_fiber       *tail;
    int             sleeping;
    int             stop;
} cy_worker_t;

typedef struct cy_waiter {
    struct cy_waiter *next;
    cy_fiber         *fiber;     /* non-NULL if fiber, NULL if OS thread */
    void             *buf;       /* sender's src or receiver's dst */
    pthread_cond_t   *cond;      /* non-NULL if OS thread blocked on condvar */
    int               done;      /* 0 waiting, 1 transferred, -1 closed */
} cy_waiter;

struct cy_chan_impl {
    pthread_mutex_t lock;
    int             cap;         /* 0 = unbuffered rendezvous, >0 = buffered */
    int             msg_size;
    int             head;
    int             tail;
    int             count;
    int             closed;
    cy_waiter      *sendq_head;
    cy_waiter      *sendq_tail;
    cy_waiter      *recvq_head;
    cy_waiter      *recvq_tail;
    unsigned char  *ring;        /* cap * msg_size bytes (NULL when cap == 0) */
};

/* ── Global scheduler state ─────────────────────────────────────────────── */
static pthread_mutex_t  g_cy_lock        = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t   g_cy_done_cond   = PTHREAD_COND_INITIALIZER;
static cy_worker_t      g_cy_workers[CY_MAX_WORKERS];
static int              g_cy_workers_inited = 0;
static cy_fiber        *g_cy_all_head    = NULL;
static int              g_cy_mode        = 0; /* 0 uninit, 1 single-thread, 2 workers */
static int              g_cy_nworkers    = 0;
static pthread_t        g_cy_threads[CY_MAX_WORKERS];
static volatile long    g_cy_outstanding = 0; /* live fiber count */
static volatile int     g_cy_stop        = 0; /* workers may exit when drained */
static volatile long    g_cy_next_worker = 0; /* round-robin spawn assignment */
static int              g_cy_started     = 0; /* any fiber resumed (pins mode 1) */
static __thread cy_fiber *g_cy_current   = NULL;

static cy_fiber_arena_fn g_cy_arena_hook = NULL;
void cy_fiber_set_arena_hook (cy_fiber_arena_fn fn) { g_cy_arena_hook = fn; }

static void cy_workers_ensure_init_locked (void) {
    if (g_cy_workers_inited) return;
    for (int i = 0; i < CY_MAX_WORKERS; i++) {
        pthread_mutex_init (&g_cy_workers[i].lock, NULL);
        pthread_cond_init (&g_cy_workers[i].cond, NULL);
        g_cy_workers[i].head = g_cy_workers[i].tail = NULL;
        g_cy_workers[i].sleeping = 0;
        g_cy_workers[i].stop = 0;
    }
    g_cy_workers_inited = 1;
}

static void cy_worker_enqueue (cy_fiber *f) {
    cy_worker_t *w = &g_cy_workers[f->worker];
    int wake;
    f->next_ready = NULL;
    pthread_mutex_lock (&w->lock);
    if (w->tail != NULL) w->tail->next_ready = f;
    else                 w->head = f;
    w->tail = f;
    wake = w->sleeping;
    pthread_mutex_unlock (&w->lock);
    if (wake) pthread_cond_signal (&w->cond);
}

/* Wake a fiber that parked (or is in the middle of parking) on a channel. */
static void cy_fiber_wake (cy_fiber *f) {
    int st = __atomic_load_n (&f->state, __ATOMIC_ACQUIRE);
    for (;;) {
        if (st == CY_F_PARKING) {
            /* Still inside mco_yield on its worker: flip PARKING -> READY so
               cy_fiber_run re-enqueues it as soon as mco_yield returns. */
            if (__atomic_compare_exchange_n (&f->state, &st, CY_F_READY, 0,
                                             __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
                return;
        } else if (st == CY_F_PARKED) {
            /* Fully suspended and off the ready queue: claim and enqueue. */
            if (__atomic_compare_exchange_n (&f->state, &st, CY_F_READY, 0,
                                             __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
                cy_worker_enqueue (f);
                return;
            }
        } else {
            return;
        }
    }
}

static void cy_fiber_destroy (cy_fiber *f) {
    long rem;
    pthread_mutex_lock (&g_cy_lock);
    if (f->all_prev != NULL) f->all_prev->all_next = f->all_next;
    else                     g_cy_all_head = f->all_next;
    if (f->all_next != NULL) f->all_next->all_prev = f->all_prev;
    rem = __atomic_sub_fetch (&g_cy_outstanding, 1, __ATOMIC_SEQ_CST);
    if (rem == 0) pthread_cond_broadcast (&g_cy_done_cond);
    pthread_mutex_unlock (&g_cy_lock);
    mco_destroy (f->co);
    free (f);
}

/* Resume F on its owning worker with its own arenas installed. */
static void cy_fiber_run (cy_fiber *f) {
    __atomic_store_n (&f->state, CY_F_RUNNING, __ATOMIC_RELEASE);
    g_cy_current = f;
    if (g_cy_arena_hook != NULL) g_cy_arena_hook (&f->arena, 0);
    mco_resume (f->co);
    if (g_cy_arena_hook != NULL)
        g_cy_arena_hook (&f->arena, mco_status (f->co) == MCO_DEAD ? 2 : 1);
    g_cy_current = NULL;

    if (mco_status (f->co) == MCO_DEAD) {
        __atomic_store_n (&f->state, CY_F_DEAD, __ATOMIC_RELEASE);
        cy_fiber_destroy (f);
    } else {
        int expected = CY_F_PARKING;
        if (__atomic_compare_exchange_n (&f->state, &expected, CY_F_PARKED, 0,
                                         __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
            /* Parked cleanly: stays off the ready queue until cy_fiber_wake(). */
        } else {
            /* Either normal await (RUNNING) or woken mid-yield (READY). */
            __atomic_store_n (&f->state, CY_F_READY, __ATOMIC_RELEASE);
            cy_worker_enqueue (f);
        }
    }
}

/* ── Fiber entry ────────────────────────────────────────────────────────── */
typedef struct {
    cy_fiber_fn fn;
    void       *arg;
    void      (*drop) (void *arg);
} cy_entry_ctx;

static void cy_fiber_entry (mco_coro *co) {
    cy_entry_ctx *cx = (cy_entry_ctx *) mco_get_user_data (co);
    cx->fn (cx->arg);
    if (cx->drop != NULL) cx->drop (cx->arg);
    free (cx);
    co->user_data = NULL;
}

/* ── Worker loop (pthread mode): per-worker ready queue + condvar sleep ─── */
static void *cy_worker_main (void *arg) {
    long idx = (long) arg;
    cy_worker_t *w = &g_cy_workers[idx];
    for (;;) {
        cy_fiber *rf = NULL;
        pthread_mutex_lock (&w->lock);
        while (w->head == NULL && !w->stop) {
            w->sleeping = 1;
            pthread_cond_wait (&w->cond, &w->lock);
            w->sleeping = 0;
        }
        if (w->head != NULL) {
            rf = w->head;
            w->head = rf->next_ready;
            if (w->head == NULL) w->tail = NULL;
            rf->next_ready = NULL;
        }
        int done = (rf == NULL && w->stop);
        pthread_mutex_unlock (&w->lock);
        if (done) break;
        if (rf != NULL) cy_fiber_run (rf);
    }
    return NULL;
}

/* ── Single-thread scheduler step: pop one ready fiber from worker 0 ───── */
static int cy_sched_step (void) {
    cy_worker_t *w0 = &g_cy_workers[0];
    cy_fiber *rf = NULL;
    pthread_mutex_lock (&w0->lock);
    if (w0->head != NULL) {
        rf = w0->head;
        w0->head = rf->next_ready;
        if (w0->head == NULL) w0->tail = NULL;
        rf->next_ready = NULL;
    }
    pthread_mutex_unlock (&w0->lock);
    if (rf != NULL) {
        g_cy_started = 1;
        cy_fiber_run (rf);
        return 1;
    }
    return 0;
}

/* ── Scheduler public API ───────────────────────────────────────────────── */
void cy_sched_init (int n_workers) {
    int start_workers = 0;
    pthread_mutex_lock (&g_cy_lock);
    cy_workers_ensure_init_locked ();
    if (g_cy_mode == 1 && n_workers > 1 && !g_cy_started) {
        /* Upgrade lazy single-thread mode before any fiber ran on the
           caller thread (minicoro forbids cross-thread resume afterwards). */
        g_cy_mode = 0;
    }
    if (g_cy_mode != 0) { pthread_mutex_unlock (&g_cy_lock); return; }
    if (n_workers <= 1) {
        g_cy_mode = 1;
        g_cy_nworkers = 1;
        g_cy_workers[0].stop = 0;
        pthread_mutex_unlock (&g_cy_lock);
        return;
    }
    if (n_workers > CY_MAX_WORKERS) n_workers = CY_MAX_WORKERS;
    g_cy_mode = 2;
    g_cy_nworkers = n_workers;
    g_cy_stop = 0;
    for (int i = 0; i < n_workers; i++) g_cy_workers[i].stop = 0;

    /* Redistribute any fibers already spawned before add_scheduler(n) round-robin. */
    {
        cy_worker_t *w0 = &g_cy_workers[0];
        cy_fiber *pending;
        pthread_mutex_lock (&w0->lock);
        pending = w0->head;
        w0->head = w0->tail = NULL;
        pthread_mutex_unlock (&w0->lock);
        int idx = 0;
        while (pending != NULL) {
            cy_fiber *next = pending->next_ready;
            pending->next_ready = NULL;
            pending->worker = idx % n_workers;
            idx++;
            cy_worker_enqueue (pending);
            pending = next;
        }
        __atomic_store_n (&g_cy_next_worker, (long) idx, __ATOMIC_SEQ_CST);
    }
    start_workers = 1;
    pthread_mutex_unlock (&g_cy_lock);
    if (start_workers)
        for (long w = 0; w < n_workers; w++)
            pthread_create (&g_cy_threads[w], NULL, cy_worker_main, (void *) w);
}

static void cy_workers_signal_stop (void) {
    g_cy_stop = 1;
    for (int i = 0; i < g_cy_nworkers; i++) {
        cy_worker_t *w = &g_cy_workers[i];
        pthread_mutex_lock (&w->lock);
        w->stop = 1;
        pthread_cond_broadcast (&w->cond);
        pthread_mutex_unlock (&w->lock);
    }
}

void cy_sched_run (void) {
    if (g_cy_mode == 0) cy_sched_init (1);
    if (g_cy_mode == 1) {
        while (__atomic_load_n (&g_cy_outstanding, __ATOMIC_SEQ_CST) != 0) {
            if (!cy_sched_step ()) {
                cy_worker_t *w0 = &g_cy_workers[0];
                pthread_mutex_lock (&w0->lock);
                if (w0->head == NULL
                    && __atomic_load_n (&g_cy_outstanding, __ATOMIC_SEQ_CST) != 0) {
                    w0->sleeping = 1;
                    pthread_cond_wait (&w0->cond, &w0->lock);
                    w0->sleeping = 0;
                }
                pthread_mutex_unlock (&w0->lock);
            }
        }
        return;
    }
    pthread_mutex_lock (&g_cy_lock);
    while (__atomic_load_n (&g_cy_outstanding, __ATOMIC_SEQ_CST) != 0)
        pthread_cond_wait (&g_cy_done_cond, &g_cy_lock);
    pthread_mutex_unlock (&g_cy_lock);
    cy_workers_signal_stop ();
    for (int w = 0; w < g_cy_nworkers; w++)
        pthread_join (g_cy_threads[w], NULL);
}

void cy_sched_shutdown (void) {
    if (g_cy_mode == 2 && !g_cy_stop) {
        cy_workers_signal_stop ();
        for (int w = 0; w < g_cy_nworkers; w++)
            pthread_join (g_cy_threads[w], NULL);
    }
    pthread_mutex_lock (&g_cy_lock);
    if (g_cy_workers_inited) {
        for (int i = 0; i < CY_MAX_WORKERS; i++) {
            cy_worker_t *w = &g_cy_workers[i];
            pthread_mutex_lock (&w->lock);
            w->head = w->tail = NULL;
            w->sleeping = 0;
            w->stop = 0;
            pthread_mutex_unlock (&w->lock);
        }
    }
    while (g_cy_all_head != NULL) {
        cy_fiber *f = g_cy_all_head;
        g_cy_all_head = f->all_next;
        cy_entry_ctx *cx = (cy_entry_ctx *) mco_get_user_data (f->co);
        if (cx != NULL) {
            if (cx->drop != NULL) cx->drop (cx->arg);
            free (cx);
            f->co->user_data = NULL;
        }
        if (g_cy_arena_hook != NULL && f->arena != NULL) {
            /* A parked fiber's registries are swapped out (the thread's are
               in): swap them in first, so the sweep releases the fiber's
               leftovers and not the caller's. */
            g_cy_arena_hook (&f->arena, 0);
            g_cy_arena_hook (&f->arena, 2);
        }
        mco_destroy (f->co);
        free (f);
    }
    g_cy_mode = g_cy_nworkers = 0;
    g_cy_outstanding = 0;
    g_cy_stop = 0;
    g_cy_next_worker = 0;
    g_cy_started = 0;
    pthread_mutex_unlock (&g_cy_lock);
}

void add_scheduler (int threads) {
    cy_sched_init (threads);
    cy_sched_run ();
}

void add_schedular (int threads) { add_scheduler (threads); }

/* ── Fibers ─────────────────────────────────────────────────────────────── */
static cy_fiber *cy_spawn_entry (cy_fiber_fn fn, void *arg, void (*drop) (void *)) {
    cy_entry_ctx *cx;
    cy_fiber *f;
    mco_desc desc;

    if (g_cy_mode == 0) cy_sched_init (1);   /* lazy single-thread mode */
    cx = (cy_entry_ctx *) malloc (sizeof (cy_entry_ctx));
    f = (cy_fiber *) calloc (1, sizeof (cy_fiber));
    if (cx == NULL || f == NULL) { free (cx); free (f); return NULL; }
    cx->fn = fn;
    cx->arg = arg;
    cx->drop = drop;
    desc = mco_desc_init (cy_fiber_entry, CY_FIBER_STACK);
    desc.user_data = cx;
    if (mco_create (&f->co, &desc) != MCO_SUCCESS) {
        free (cx);
        free (f);
        return NULL;
    }
    pthread_mutex_lock (&g_cy_lock);
    cy_workers_ensure_init_locked ();
    if (g_cy_mode == 2)
        f->worker
          = (int) (__atomic_fetch_add (&g_cy_next_worker, 1, __ATOMIC_SEQ_CST) % g_cy_nworkers);
    else
        f->worker = 0;
    f->state = CY_F_READY;
    f->all_next = g_cy_all_head;
    if (g_cy_all_head != NULL) g_cy_all_head->all_prev = f;
    g_cy_all_head = f;
    __atomic_fetch_add (&g_cy_outstanding, 1, __ATOMIC_SEQ_CST);
    pthread_mutex_unlock (&g_cy_lock);
    cy_worker_enqueue (f);
    return f;
}

cy_fiber *cy_spawn (cy_fiber_fn fn, void *arg) { return cy_spawn_entry (fn, arg, NULL); }

void cy_yield (void) {
    mco_coro *co = mco_running ();
    if (co != NULL) {
        mco_yield (co);
        return;
    }
    if (g_cy_mode == 1)
        cy_sched_step ();
    else
        sched_yield ();
}

cy_fiber *cy_self (void) {
    return g_cy_current;
}

long cy_fiber_outstanding (void) {
    return __atomic_load_n (&g_cy_outstanding, __ATOMIC_SEQ_CST);
}

static long cy_now_ms (void) {
    struct timespec ts;
    clock_gettime (CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

void cy_sleep_ms (int ms) {
    if (mco_running () != NULL) {
        long deadline = cy_now_ms () + ms;
        while (cy_now_ms () < deadline)
            cy_yield ();
    } else {
        usleep ((unsigned int) ms * 1000u);
    }
}

/* ── `go` trampoline: fixed-arity value pack ────────────────────────────── */
typedef struct {
    void *fn;
    long  nargs;
    unsigned rcmask; /* args that are a String / dict reference the fiber holds */
    long  a[CY_GO_MAX_ARGS];
} cy_go_pack;

/* Drops a String / dict reference (c2m_str_coll_drop); installed by
   cyfiber-arena.h with the String runtime. */
static void (*g_cy_rc_drop) (void *) = NULL;
void cy_fiber_set_rc_drop (void (*fn) (void *)) { g_cy_rc_drop = fn; }

static void cy_go_release_refs (unsigned rcmask, const long *args) {
    for (int i = 0; i < CY_GO_MAX_ARGS && rcmask != 0; i++)
        if ((rcmask >> i) & 1u && g_cy_rc_drop != NULL) g_cy_rc_drop ((void *) args[i]);
}

static void cy_go_pack_destroy (void *vp) {
    cy_go_pack *pk = (cy_go_pack *) vp;
    cy_go_release_refs (pk->rcmask, pk->a);
    free (pk);
}

static void cy_go_tramp (void *vp) {
    cy_go_pack *pk = (cy_go_pack *) vp;
    switch (pk->nargs) {
    case 0: ((void (*) (void)) pk->fn) (); break;
    case 1: ((void (*) (long)) pk->fn) (pk->a[0]); break;
    case 2: ((void (*) (long, long)) pk->fn) (pk->a[0], pk->a[1]); break;
    case 3: ((void (*) (long, long, long)) pk->fn) (pk->a[0], pk->a[1], pk->a[2]); break;
    case 4: ((void (*) (long, long, long, long)) pk->fn) (pk->a[0], pk->a[1], pk->a[2], pk->a[3]); break;
    case 5: ((void (*) (long, long, long, long, long)) pk->fn)
        (pk->a[0], pk->a[1], pk->a[2], pk->a[3], pk->a[4]); break;
    case 6: ((void (*) (long, long, long, long, long, long)) pk->fn)
        (pk->a[0], pk->a[1], pk->a[2], pk->a[3], pk->a[4], pk->a[5]); break;
    case 7: ((void (*) (long, long, long, long, long, long, long)) pk->fn)
        (pk->a[0], pk->a[1], pk->a[2], pk->a[3], pk->a[4], pk->a[5], pk->a[6]); break;
    default: ((void (*) (long, long, long, long, long, long, long, long)) pk->fn)
        (pk->a[0], pk->a[1], pk->a[2], pk->a[3], pk->a[4], pk->a[5], pk->a[6], pk->a[7]); break;
    }
}

void cy_spawn8 (void *fn, long nargs,
                long a0, long a1, long a2, long a3,
                long a4, long a5, long a6, long a7) {
    cy_go_pack *pk = (cy_go_pack *) malloc (sizeof (cy_go_pack));
    unsigned rcmask = (unsigned) ((nargs >> 8) & 0xff);
    long args[CY_GO_MAX_ARGS] = {a0, a1, a2, a3, a4, a5, a6, a7};
    if (pk == NULL) {
        cy_go_release_refs (rcmask, args);
        return;
    }
    pk->fn = fn;
    /* NARGS bits 8..15: which arguments carry a reference to drop (`go`
       with String / dict arguments, gen.c N_GO). */
    pk->rcmask = rcmask;
    nargs &= 0xff;
    pk->nargs = nargs > CY_GO_MAX_ARGS ? CY_GO_MAX_ARGS : nargs;
    pk->a[0] = a0; pk->a[1] = a1; pk->a[2] = a2; pk->a[3] = a3;
    pk->a[4] = a4; pk->a[5] = a5; pk->a[6] = a6; pk->a[7] = a7;
    if (cy_spawn_entry (cy_go_tramp, pk, cy_go_pack_destroy) == NULL) cy_go_pack_destroy (pk);
}

/* ── Channels: unified ring buffer + intrusive waiter queues ─────────────── */
static inline void cy_wq_push (cy_waiter **head, cy_waiter **tail, cy_waiter *w) {
    w->next = NULL;
    if (*tail != NULL) (*tail)->next = w;
    else               *head = w;
    *tail = w;
}

static inline cy_waiter *cy_wq_pop (cy_waiter **head, cy_waiter **tail) {
    cy_waiter *w = *head;
    if (w == NULL) return NULL;
    *head = w->next;
    if (*head == NULL) *tail = NULL;
    w->next = NULL;
    return w;
}

cy_chan cy_chan_create (int capacity, int msg_size) {
    cy_chan ch;
    if (capacity < 0) capacity = 0;
    if (msg_size <= 0) msg_size = 1;
    ch = (cy_chan) calloc (1, sizeof (struct cy_chan_impl));
    if (ch == NULL) return NULL;
    pthread_mutex_init (&ch->lock, NULL);
    ch->cap = capacity;
    ch->msg_size = msg_size;
    if (capacity > 0) {
        ch->ring = (unsigned char *) malloc ((size_t) capacity * (size_t) msg_size);
        if (ch->ring == NULL) {
            pthread_mutex_destroy (&ch->lock);
            free (ch);
            return NULL;
        }
    }
    return ch;
}

/* Park the caller (fiber, mode-1 main thread, or raw OS thread) after
   enqueuing W onto sendq/recvq.  Caller holds ch->lock; this releases it. */
static int cy_chan_park_wait (cy_chan ch, cy_waiter *w) {
    cy_fiber *self = g_cy_current;
    if (self != NULL) {
        __atomic_store_n (&self->state, CY_F_PARKING, __ATOMIC_RELEASE);
        pthread_mutex_unlock (&ch->lock);
        mco_yield (self->co);
        return __atomic_load_n (&w->done, __ATOMIC_ACQUIRE) == 1 ? 1 : 0;
    }
    if (g_cy_mode == 1) {
        pthread_mutex_unlock (&ch->lock);
        while (__atomic_load_n (&w->done, __ATOMIC_ACQUIRE) == 0) {
            if (!cy_sched_step ()) sched_yield ();
        }
        return w->done == 1 ? 1 : 0;
    }
    {
        pthread_cond_t cond = PTHREAD_COND_INITIALIZER;
        w->cond = &cond;
        while (w->done == 0)
            pthread_cond_wait (&cond, &ch->lock);
        int ok = (w->done == 1);
        pthread_mutex_unlock (&ch->lock);
        pthread_cond_destroy (&cond);
        return ok ? 1 : 0;
    }
}

int cy_chan_send_park (cy_chan ch, const void *msg) {
    cy_waiter *rw;
    if (ch == NULL) return 0;
    pthread_mutex_lock (&ch->lock);
    if (ch->closed) { pthread_mutex_unlock (&ch->lock); return 0; }
    /* Direct handoff to a waiting receiver (both cap == 0 and cap > 0). */
    rw = cy_wq_pop (&ch->recvq_head, &ch->recvq_tail);
    if (rw != NULL) {
        cy_fiber *wf = rw->fiber;
        memcpy (rw->buf, msg, (size_t) ch->msg_size);
        __atomic_store_n (&rw->done, 1, __ATOMIC_RELEASE);
        if (rw->cond != NULL) pthread_cond_signal (rw->cond);
        pthread_mutex_unlock (&ch->lock);
        if (wf != NULL) cy_fiber_wake (wf);
        return 1;
    }
    /* Buffer space available. */
    if (ch->count < ch->cap) {
        memcpy (ch->ring + (size_t) ch->tail * (size_t) ch->msg_size,
                msg, (size_t) ch->msg_size);
        if (++ch->tail == ch->cap) ch->tail = 0;
        ch->count++;
        pthread_mutex_unlock (&ch->lock);
        return 1;
    }
    /* Full (or cap == 0 with no receiver): park on sendq. */
    {
        cy_waiter w;
        w.next = NULL;
        w.fiber = g_cy_current;
        w.buf = (void *) msg;
        w.cond = NULL;
        w.done = 0;
        cy_wq_push (&ch->sendq_head, &ch->sendq_tail, &w);
        return cy_chan_park_wait (ch, &w);
    }
}

int cy_chan_recv_park (cy_chan ch, void *msg) {
    cy_waiter *sw;
    if (ch == NULL) return 0;
    pthread_mutex_lock (&ch->lock);
    /* Buffered item available. */
    if (ch->count > 0) {
        memcpy (msg, ch->ring + (size_t) ch->head * (size_t) ch->msg_size,
                (size_t) ch->msg_size);
        if (++ch->head == ch->cap) ch->head = 0;
        sw = cy_wq_pop (&ch->sendq_head, &ch->sendq_tail);
        if (sw != NULL) {
            cy_fiber *wf = sw->fiber;
            memcpy (ch->ring + (size_t) ch->tail * (size_t) ch->msg_size,
                    sw->buf, (size_t) ch->msg_size);
            if (++ch->tail == ch->cap) ch->tail = 0;
            __atomic_store_n (&sw->done, 1, __ATOMIC_RELEASE);
            if (sw->cond != NULL) pthread_cond_signal (sw->cond);
            pthread_mutex_unlock (&ch->lock);
            if (wf != NULL) cy_fiber_wake (wf);
            return 1;
        }
        ch->count--;
        pthread_mutex_unlock (&ch->lock);
        return 1;
    }
    /* Empty buffer, direct handoff from a waiting sender (cap == 0). */
    sw = cy_wq_pop (&ch->sendq_head, &ch->sendq_tail);
    if (sw != NULL) {
        cy_fiber *wf = sw->fiber;
        memcpy (msg, sw->buf, (size_t) ch->msg_size);
        __atomic_store_n (&sw->done, 1, __ATOMIC_RELEASE);
        if (sw->cond != NULL) pthread_cond_signal (sw->cond);
        pthread_mutex_unlock (&ch->lock);
        if (wf != NULL) cy_fiber_wake (wf);
        return 1;
    }
    if (ch->closed) { pthread_mutex_unlock (&ch->lock); return 0; }
    /* Empty and open: park on recvq. */
    {
        cy_waiter w;
        w.next = NULL;
        w.fiber = g_cy_current;
        w.buf = msg;
        w.cond = NULL;
        w.done = 0;
        cy_wq_push (&ch->recvq_head, &ch->recvq_tail, &w);
        return cy_chan_park_wait (ch, &w);
    }
}

int cy_chan_try_send (cy_chan ch, const void *msg) {
    cy_waiter *rw;
    if (ch == NULL) return -1;
    pthread_mutex_lock (&ch->lock);
    if (ch->closed) { pthread_mutex_unlock (&ch->lock); return -1; }
    rw = cy_wq_pop (&ch->recvq_head, &ch->recvq_tail);
    if (rw != NULL) {
        cy_fiber *wf = rw->fiber;
        memcpy (rw->buf, msg, (size_t) ch->msg_size);
        __atomic_store_n (&rw->done, 1, __ATOMIC_RELEASE);
        if (rw->cond != NULL) pthread_cond_signal (rw->cond);
        pthread_mutex_unlock (&ch->lock);
        if (wf != NULL) cy_fiber_wake (wf);
        return 1;
    }
    if (ch->count < ch->cap) {
        memcpy (ch->ring + (size_t) ch->tail * (size_t) ch->msg_size,
                msg, (size_t) ch->msg_size);
        if (++ch->tail == ch->cap) ch->tail = 0;
        ch->count++;
        pthread_mutex_unlock (&ch->lock);
        return 1;
    }
    pthread_mutex_unlock (&ch->lock);
    return 0;
}

int cy_chan_try_recv (cy_chan ch, void *msg) {
    cy_waiter *sw;
    if (ch == NULL) return -1;
    pthread_mutex_lock (&ch->lock);
    if (ch->count > 0) {
        memcpy (msg, ch->ring + (size_t) ch->head * (size_t) ch->msg_size,
                (size_t) ch->msg_size);
        if (++ch->head == ch->cap) ch->head = 0;
        sw = cy_wq_pop (&ch->sendq_head, &ch->sendq_tail);
        if (sw != NULL) {
            cy_fiber *wf = sw->fiber;
            memcpy (ch->ring + (size_t) ch->tail * (size_t) ch->msg_size,
                    sw->buf, (size_t) ch->msg_size);
            if (++ch->tail == ch->cap) ch->tail = 0;
            __atomic_store_n (&sw->done, 1, __ATOMIC_RELEASE);
            if (sw->cond != NULL) pthread_cond_signal (sw->cond);
            pthread_mutex_unlock (&ch->lock);
            if (wf != NULL) cy_fiber_wake (wf);
            return 1;
        }
        ch->count--;
        pthread_mutex_unlock (&ch->lock);
        return 1;
    }
    sw = cy_wq_pop (&ch->sendq_head, &ch->sendq_tail);
    if (sw != NULL) {
        cy_fiber *wf = sw->fiber;
        memcpy (msg, sw->buf, (size_t) ch->msg_size);
        __atomic_store_n (&sw->done, 1, __ATOMIC_RELEASE);
        if (sw->cond != NULL) pthread_cond_signal (sw->cond);
        pthread_mutex_unlock (&ch->lock);
        if (wf != NULL) cy_fiber_wake (wf);
        return 1;
    }
    int rc = ch->closed ? -1 : 0;
    pthread_mutex_unlock (&ch->lock);
    return rc;
}

int cy_chan_send_timeout (cy_chan ch, const void *msg, int ms) {
    long deadline;
    int rc = cy_chan_try_send (ch, msg);
    if (rc != 0 || ms <= 0) return rc;
    deadline = cy_now_ms () + ms;
    for (;;) {
        rc = cy_chan_try_send (ch, msg);
        if (rc != 0) return rc;
        if (cy_now_ms () >= deadline) return 0;
        if (g_cy_current != NULL) cy_yield ();
        else if (g_cy_mode == 1) { if (!cy_sched_step ()) usleep (100); }
        else usleep (100);
    }
}

int cy_chan_recv_timeout (cy_chan ch, void *msg, int ms) {
    long deadline;
    int rc = cy_chan_try_recv (ch, msg);
    if (rc != 0 || ms <= 0) return rc;
    deadline = cy_now_ms () + ms;
    for (;;) {
        rc = cy_chan_try_recv (ch, msg);
        if (rc != 0) return rc;
        if (cy_now_ms () >= deadline) return 0;
        if (g_cy_current != NULL) cy_yield ();
        else if (g_cy_mode == 1) { if (!cy_sched_step ()) usleep (100); }
        else usleep (100);
    }
}

int cy_chan_close (cy_chan ch) {
    cy_waiter *w;
    if (ch == NULL) return 0;
    pthread_mutex_lock (&ch->lock);
    if (ch->closed) { pthread_mutex_unlock (&ch->lock); return 0; }
    ch->closed = 1;
    /* Lock order is strictly ch->lock -> worker->lock everywhere, so waking
       waiters here is deadlock-free and keeps w alive until signaled. */
    while ((w = cy_wq_pop (&ch->recvq_head, &ch->recvq_tail)) != NULL) {
        cy_fiber *wf = w->fiber;
        __atomic_store_n (&w->done, -1, __ATOMIC_RELEASE);
        if (w->cond != NULL) pthread_cond_signal (w->cond);
        if (wf != NULL) cy_fiber_wake (wf);
    }
    while ((w = cy_wq_pop (&ch->sendq_head, &ch->sendq_tail)) != NULL) {
        cy_fiber *wf = w->fiber;
        __atomic_store_n (&w->done, -1, __ATOMIC_RELEASE);
        if (w->cond != NULL) pthread_cond_signal (w->cond);
        if (wf != NULL) cy_fiber_wake (wf);
    }
    pthread_mutex_unlock (&ch->lock);
    return 1;
}

int cy_chan_is_closed (cy_chan ch) {
    int cl;
    if (ch == NULL) return 1;
    pthread_mutex_lock (&ch->lock);
    cl = ch->closed;
    pthread_mutex_unlock (&ch->lock);
    return cl;
}

int cy_chan_size (cy_chan ch) {
    int n;
    if (ch == NULL) return 0;
    pthread_mutex_lock (&ch->lock);
    n = ch->count;
    pthread_mutex_unlock (&ch->lock);
    return n;
}

int cy_chan_capacity (cy_chan ch) {
    return ch == NULL ? 0 : ch->cap;
}

void cy_chan_dispose (cy_chan ch) {
    if (ch == NULL) return;
    free (ch->ring);
    pthread_mutex_destroy (&ch->lock);
    free (ch);
}

#endif /* CLASSYC_CYFIBER_IMPL */
#endif /* CYFIBER_IMPLEMENTATION */
