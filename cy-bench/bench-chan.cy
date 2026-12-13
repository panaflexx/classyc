/* bench-chan.cy — Chan<T> ownership, fiber scheduling, and pthread throughput.
 *
 * Measures the cost of channel value-ownership transfers (__chan_hold /
 * __chan_take / __destroy) alongside cooperative fibers and OS threads:
 *   A. Chan<long>    TrySend+TryRecv (uncontended baseline)
 *   B. Chan<String>  TrySend+TryRecv (refcount hold + arena take)
 *   C. Chan<Msg>     TrySend+TryRecv (1 String field: copy + destroy old *out)
 *   D. Chan<PairMsg> TrySend+TryRecv (2 String fields: deep copy + destroy)
 *   E. Chan<Job>     TrySend+TryRecv (1 String + capturing Func closure)
 *   F. Chan<Handle>  TrySend+TryRecv (move-only class, dtor on overwrite)
 *   G. Fiber await   (2 fibers, 1 worker: coroutine switch + arena swap)
 *   H. Fibers 1w     Chan<long>   buf=64 (producer + consumer)
 *   I. Fibers 1w     Chan<String> buf=64 (per-fiber arenas + refcounts)
 *   J. Fibers 1w     Chan<Msg>    buf=64 (shared heap String: atomic rc)
 *   K. Fibers 1w     Chan<Msg>    buf=64 (fresh f-string per msg: alloc+free)
 *   L. Fibers 1w     Chan<Msg>    cap=0  (unbuffered rendezvous handoff)
 *   M. Fibers 2w     Chan<long>   buf=64 (2 OS worker threads)
 *   N. Fibers 2w     Chan<Msg>    buf=64 (2 OS worker threads, atomic rc)
 *   O. pthreads 2t   Chan<Msg>    buf=256 (direct pthread producer/consumer)
 *
 * Run: classyc -I include -O2 -ffibers cy-bench/bench-chan.cy -eg
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdatomic.h>
#include <pthread.h>
#include <time.h>
#include "chan.h"

#ifndef BENCH_N
#define BENCH_N 200000
#endif

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1.0e6;
}

int failures = 0;
void expect(long got, long want, const char *what) {
    if (got != want) {
        printf("  !! CHECK FAILED: %s (%ld != %ld)\n", what, got, want);
        failures++;
    }
}
void row(const char *name, double ms, long n) {
    double ns = ms * 1.0e6 / (double) n;
    double mops = (double) n / (ms * 1000.0);
    printf("  %-40s %7.1f ms  %7.1f ns/op  (%5.2f M/s)\n", name, ms, ns, mops);
}

class Msg     { long N; String Text; };
class PairMsg { long N; String Key; String Val; };
class Job     { long N; Func<long(long)> Fn; };

static atomic_long g_handles_closed;
class Handle {
    long Id;
    Handle(long id) { Id = id; }
    ~Handle() { if (Id != 0) atomic_fetch_add(&g_handles_closed, 1); }
};

/* ── Shared state for fiber & pthread runs ── */
static long g_fiber_n;
static atomic_long g_sum;

static Chan<long>   *g_lch;
static Chan<String> *g_sch;
static Chan<Msg>    *g_mch;

void yield_worker(void) {
    long half = g_fiber_n / 2;
    for (long i = 0; i < half; i++) await;
    atomic_fetch_add(&g_sum, half);
}

void prod_long(void) {
    for (long i = 1; i <= g_fiber_n; i++) g_lch.Send(i);
    g_lch.Close();
}
void cons_long(void) {
    long v = 0, acc = 0;
    while (g_lch.Recv(&v)) acc += v;
    atomic_fetch_add(&g_sum, acc);
}

void prod_str(void) {
    String base = String.Copy("payload-string-for-chan-bench", 29);
    for (long i = 0; i < g_fiber_n; i++) g_sch.Send(base);
    g_sch.Close();
}
void cons_str(void) {
    String s;
    long acc = 0;
    while (g_sch.Recv(&s)) acc += (long) strlen(s);
    atomic_fetch_add(&g_sum, acc);
}

void prod_msg(void) {
    Msg m;
    m.Text = String.Copy("payload-string-for-chan-bench", 29);
    for (long i = 1; i <= g_fiber_n; i++) {
        m.N = i;
        g_mch.Send(m);
    }
    g_mch.Close();
}
void prod_msg_fresh(void) {
    for (long i = 1; i <= g_fiber_n; i++) {
        Msg m;
        m.N = i;
        m.Text = f"msg-{i}-payload";
        g_mch.Send(m);
    }
    g_mch.Close();
}
void cons_msg(void) {
    Msg m;
    long acc = 0;
    while (g_mch.Recv(&m)) acc += m.N;
    atomic_fetch_add(&g_sum, acc);
}

void *pthread_prod_msg(void *arg) {
    (void) arg;
    Msg m;
    m.Text = String.Copy("payload-string-for-chan-bench", 29);
    for (long i = 1; i <= g_fiber_n; i++) {
        m.N = i;
        g_mch.Send(m);
    }
    g_mch.Close();
    return 0;
}
void *pthread_cons_msg(void *arg) {
    (void) arg;
    Msg m;
    long acc = 0;
    while (g_mch.Recv(&m)) acc += m.N;
    atomic_fetch_add(&g_sum, acc);
    return 0;
}

int main(void) {
    long n = BENCH_N;
    long expected_sum = n * (n + 1) / 2;
    double t0;
    printf("=== Chan<T> / fibers / threads bench  (N=%ld) ===\n", n);

    /* ── 1. Uncontended TrySend + TryRecv round-trips ── */
    {
        auto ch = new Chan<long>(4);
        long acc = 0, out = 0;
        t0 = now_ms();
        for (long i = 1; i <= n; i++) {
            ch.TrySend(i);
            ch.TryRecv(&out);
            acc += out;
        }
        row("A. Chan<long>    TrySend+TryRecv", now_ms() - t0, n);
        expect(acc, expected_sum, "A");
        delete ch;
    }

    {
        auto ch = new Chan<String>(4);
        String src = String.Copy("payload-string-for-chan-bench", 29);
        long len = (long) strlen(src);
        long acc = 0;
        t0 = now_ms();
        for (long i = 0; i < n; i++) {
            String out;
            ch.TrySend(src);
            ch.TryRecv(&out);
            acc += (long) strlen(out);
        }
        row("B. Chan<String>  TrySend+TryRecv", now_ms() - t0, n);
        expect(acc, len * n, "B");
        delete ch;
    }

    {
        auto ch = new Chan<Msg>(4);
        Msg src;
        src.Text = String.Copy("payload-string-for-chan-bench", 29);
        Msg out;
        long acc = 0;
        t0 = now_ms();
        for (long i = 1; i <= n; i++) {
            src.N = i;
            ch.TrySend(src);
            ch.TryRecv(&out);
            acc += out.N;
        }
        row("C. Chan<Msg>     TrySend+TryRecv (1 Str)", now_ms() - t0, n);
        expect(acc, expected_sum, "C");
        delete ch;
    }

    {
        auto ch = new Chan<PairMsg>(4);
        PairMsg src;
        src.Key = String.Copy("message-header-key", 18);
        src.Val = String.Copy("payload-string-for-chan-bench", 29);
        PairMsg out;
        long acc = 0;
        t0 = now_ms();
        for (long i = 1; i <= n; i++) {
            src.N = i;
            ch.TrySend(src);
            ch.TryRecv(&out);
            acc += out.N;
        }
        row("D. Chan<PairMsg> TrySend+TryRecv (2 Str)", now_ms() - t0, n);
        expect(acc, expected_sum, "D");
        delete ch;
    }

    {
        long nf = n / 4;
        auto ch = new Chan<Job>(4);
        Job src;
        long k = 7;
        src.Fn = x => x + k;
        Job out;
        long acc = 0;
        t0 = now_ms();
        for (long i = 0; i < nf; i++) {
            src.N = i;
            ch.TrySend(src);
            ch.TryRecv(&out);
            acc += out.Fn(1);
        }
        row("E. Chan<Job>     TrySend+TryRecv (Func)", now_ms() - t0, nf);
        expect(acc, 8 * nf, "E");
        delete ch;
    }

    {
        atomic_store(&g_handles_closed, 0);
        auto ch = new Chan<Handle>(4);
        Handle out;
        long acc = 0;
        t0 = now_ms();
        for (long i = 1; i <= n; i++) {
            ch.TrySend(Handle(i));
            ch.TryRecv(&out);
            acc += out.Id;
        }
        row("F. Chan<Handle>  TrySend+TryRecv (move)", now_ms() - t0, n);
        expect(acc, expected_sum, "F");
        delete ch;
    }
    expect(atomic_load(&g_handles_closed), n, "F handles closed");

    /* ── 2. Cooperative fibers (1 OS worker thread) ── */
    g_fiber_n = n;
    atomic_store(&g_sum, 0);
    t0 = now_ms();
    go yield_worker();
    go yield_worker();
    add_scheduler(1);
    row("G. Fiber await   (2 fibers, 1 worker)", now_ms() - t0, n);
    expect(atomic_load(&g_sum), n, "G");
    cy_sched_shutdown();

    g_fiber_n = n;
    atomic_store(&g_sum, 0);
    g_lch = new Chan<long>(64);
    t0 = now_ms();
    go prod_long();
    go cons_long();
    add_scheduler(1);
    row("H. Fibers 1w     Chan<long>   buf=64", now_ms() - t0, n);
    expect(atomic_load(&g_sum), expected_sum, "H");
    delete g_lch;
    cy_sched_shutdown();

    g_fiber_n = n;
    atomic_store(&g_sum, 0);
    g_sch = new Chan<String>(64);
    t0 = now_ms();
    go prod_str();
    go cons_str();
    add_scheduler(1);
    row("I. Fibers 1w     Chan<String> buf=64", now_ms() - t0, n);
    expect(atomic_load(&g_sum), 29 * n, "I");
    delete g_sch;
    cy_sched_shutdown();

    g_fiber_n = n;
    atomic_store(&g_sum, 0);
    g_mch = new Chan<Msg>(64);
    t0 = now_ms();
    go prod_msg();
    go cons_msg();
    add_scheduler(1);
    row("J. Fibers 1w     Chan<Msg>    buf=64", now_ms() - t0, n);
    expect(atomic_load(&g_sum), expected_sum, "J");
    delete g_mch;
    cy_sched_shutdown();

    {
        long nf = n / 4;
        g_fiber_n = nf;
        atomic_store(&g_sum, 0);
        g_mch = new Chan<Msg>(64);
        t0 = now_ms();
        go prod_msg_fresh();
        go cons_msg();
        add_scheduler(1);
        row("K. Fibers 1w     Chan<Msg>    fresh Str", now_ms() - t0, nf);
        expect(atomic_load(&g_sum), nf * (nf + 1) / 2, "K");
        delete g_mch;
        cy_sched_shutdown();
    }

    {
        long nr = n / 4;
        g_fiber_n = nr;
        atomic_store(&g_sum, 0);
        g_mch = new Chan<Msg>(); /* cap=0 rendezvous */
        t0 = now_ms();
        go prod_msg();
        go cons_msg();
        add_scheduler(1);
        row("L. Fibers 1w     Chan<Msg>    cap=0", now_ms() - t0, nr);
        expect(atomic_load(&g_sum), nr * (nr + 1) / 2, "L");
        delete g_mch;
        cy_sched_shutdown();
    }

    /* ── 3. Multi-threaded fibers (2 workers) and pthreads (2 threads) ── */
    g_fiber_n = n;
    atomic_store(&g_sum, 0);
    g_lch = new Chan<long>(64);
    t0 = now_ms();
    go prod_long();
    go cons_long();
    add_scheduler(2);
    row("M. Fibers 2w     Chan<long>   buf=64", now_ms() - t0, n);
    expect(atomic_load(&g_sum), expected_sum, "M");
    delete g_lch;
    cy_sched_shutdown();

    g_fiber_n = n;
    atomic_store(&g_sum, 0);
    g_mch = new Chan<Msg>(64);
    t0 = now_ms();
    go prod_msg();
    go cons_msg();
    add_scheduler(2);
    row("N. Fibers 2w     Chan<Msg>    buf=64", now_ms() - t0, n);
    expect(atomic_load(&g_sum), expected_sum, "N");
    delete g_mch;
    cy_sched_shutdown();

    {
        long np = n / 2;
        g_fiber_n = np;
        atomic_store(&g_sum, 0);
        g_mch = new Chan<Msg>(256);
        pthread_t tp, tc;
        t0 = now_ms();
        pthread_create(&tp, 0, pthread_prod_msg, 0);
        pthread_create(&tc, 0, pthread_cons_msg, 0);
        pthread_join(tp, 0);
        pthread_join(tc, 0);
        row("O. pthreads 2t   Chan<Msg>    buf=256", now_ms() - t0, np);
        expect(atomic_load(&g_sum), np * (np + 1) / 2, "O");
        delete g_mch;
    }

    if (failures > 0) { printf("FAILURES: %d\n", failures); return 1; }
    printf("OK\n");
    return 0;
}
