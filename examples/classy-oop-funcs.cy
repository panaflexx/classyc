/* classy-oop-funcs.cy — functions as values with Func<R(A...)>.
 *
 *   Func<double(double, double)> op = (a, b) => a + b;   types come from the Func
 *   Func<int(int)> f = square;                           a named function
 *   Func<String()> g = obj.Describe;                     a bound method
 *   x => x + k                                           a closure: k is copied in
 *   f (x) / f.Invoke (x)                                 call it; an empty Func throws
 *
 * Shown here: an operator table in a Map, composing functions, memoizing a
 * function through a closure, a retry policy taking callbacks, and a tiny
 * discrete-event simulation whose scheduled actions schedule more actions.
 *
 * Build & run (JIT):  classyc -I include examples/classy-oop-funcs.cy -eg
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "list.h"
#include "map.h"

typedef Func<double(double, double)> BinOp;
typedef Func<long(long)> Fn;
typedef Func<void()> Action;

/* ---- 1. an operator table ------------------------------------------- */
double power(double a, double b) { double r = 1; for (int i = 0; i < (int) b; i++) r *= a; return r; }

double eval_rpn(Map<String, BinOp> *ops, String expr) {
    double stack[16];
    int sp = 0;
    List<String> *toks = expr.Split(" ");
    defer delete toks;
    for (String t in toks) {
        if (ops.ContainsKey(t)) {
            double b = stack[--sp], a = stack[--sp];
            stack[sp++] = ops[t](a, b);
        } else {
            stack[sp++] = atof((char *) t);
        }
    }
    return stack[0];
}

/* ---- 2. composition -------------------------------------------------- */
Fn compose(Fn f, Fn g) { return x => g(f(x)); }        /* f, then g */
Fn times(long k) { return x => x * k; }
Fn plus(long k) { return x => x + k; }
long square(long x) { return x * x; }

/* ---- 3. memoization through a closure -------------------------------- */
class Memo {
    Map<long, long> *Cache;
    int Hits, Misses;
    Memo() { Cache = new Map<long, long>(); }
    ~Memo() { delete Cache; }
};

/* wrap a slow function: the closure captures the cache (a pointer) */
Fn memoize(Fn slow, Memo *m) {
    return x => {
        if (m.Cache.ContainsKey(x)) { m.Hits++; return m.Cache[x]; }
        m.Misses++;
        long v = slow(x);
        m.Cache[x] = v;
        return v;
    };
}

long collatz_steps(long n) {
    long steps = 0;
    while (n != 1) { n = n % 2 == 0 ? n / 2 : 3 * n + 1; steps++; }
    return steps;
}

/* ---- 4. a retry policy ----------------------------------------------- */
int retry(Func<int(int)> attempt, int tries, Func<void(int, String)> on_fail) {
    for (int i = 1; i <= tries; i++) {
        try {
            return attempt(i);
        } catch (Exception e) {
            on_fail(i, e.Message);
        }
    }
    throw new RuntimeException(f"gave up after {tries} tries");
}

class FlakyServer {
    int FailUntil;
    int Calls;
    int Fetch(int attempt) {
        Calls++;
        if (attempt < FailUntil) throw new IOException("timeout");
        return 200;
    }
};

/* ---- 5. a discrete-event simulation --------------------------------- */
class Job {
    double At;
    String What;
    Action Run;            /* a Func field keeps its own copy of the closure */
};
typedef Job *JobP;

class Sim {
    double Now;
    List<owned JobP> *Queue;               /* the queue owns the waiting jobs */
    Sim() { Queue = new List<owned JobP>(); }
    void At(double t, String what, Action run) {
        Job *j = new Job();
        j.At = t; j.What = what; j.Run = run;
        int i = 0;                                /* keep the queue sorted by time */
        while (i < Queue.Count() && Queue[i].At <= t) i++;
        Queue.Insert(i, move j);
    }
    void RunUntil(double end) {
        while (Queue.Count() > 0 && Queue[0].At <= end) {
            Job *j = Queue.TakeAt(0);             /* ours now: the queue lets go */
            Now = j.At;
            printf("    t=%4.1f  %s\n", Now, (char *) j.What);
            j.Run();                              /* may schedule more jobs */
            delete j;
        }
    }
    ~Sim() { delete Queue; }                  /* and the jobs still waiting */
};

/* a coffee shop with one barista */
class Shop { int Busy, Waiting, Served, NextUp; double ServiceTime; };

void start_order(Sim *sim, Shop *shop, int who);

void arrive(Sim *sim, Shop *shop, int who, int last) {
    if (shop.Busy) shop.Waiting++;
    else start_order(sim, shop, who);
    if (who < last)
        sim.At(sim.Now + 1.5, f"customer {who + 1} arrives", () => arrive(sim, shop, who + 1, last));
}

void start_order(Sim *sim, Shop *shop, int who) {
    shop.Busy = 1;
    sim.At(sim.Now + shop.ServiceTime, f"order {who} ready", () => {
        shop.Served++;
        shop.Busy = 0;
        if (shop.Waiting > 0) { shop.Waiting--; start_order(sim, shop, ++shop.NextUp); }
    });
}

int main() {
    printf("== 1. operator table ==\n");
    auto ops = Map<String, BinOp>();
    ops["+"] = (a, b) => a + b;
    ops["-"] = (a, b) => a - b;
    ops["*"] = (a, b) => a * b;
    ops["/"] = (a, b) => b == 0 ? 0 : a / b;
    ops["^"] = power;
    String progs[3] = { "3 4 + 2 *", "2 10 ^ 24 -", "1 2 3 * + 4 /" };
    for (int i = 0; i < 3; i++) printf("    %-14s = %g\n", (char *) progs[i], eval_rpn(&ops, progs[i]));

    printf("\n== 2. composition ==\n");
    Fn f = compose(compose(plus(1), times(3)), square);   /* ((x + 1) * 3)^2 */
    for (long x = 0; x < 4; x++) printf("    f(%ld) = %ld\n", x, f(x));
    Fn pipeline = plus(0);
    for (long k = 1; k <= 4; k++) pipeline = compose(pipeline, times(k));   /* x * 4! */
    printf("    x * 1 * 2 * 3 * 4 at 5 = %ld\n", pipeline(5));

    printf("\n== 3. memoized collatz ==\n");
    Memo *memo = new Memo();
    Fn steps = memoize(collatz_steps, memo);
    long best = 0, arg = 0;
    for (int round = 0; round < 3; round++)
        for (long n = 1; n <= 3000; n++) {
            long s = steps(n);
            if (s > best) { best = s; arg = n; }
        }
    printf("    longest chain below 3000: %ld (%ld steps); %d misses, %d hits\n",
           arg, best, memo.Misses, memo.Hits);

    printf("\n== 4. retry ==\n");
    FlakyServer *server = new FlakyServer();
    server.FailUntil = 3;
    int failures = 0;
    int *nfail = &failures;   /* captures are copies: count through a pointer */
    int status = retry(server.Fetch, 5, (n, why) => { (*nfail)++; printf("    attempt %d failed: %s\n", n, (char *) why); });
    printf("    status %d after %d calls (%d failures)\n", status, server.Calls, failures);
    server.FailUntil = 99;
    server.Calls = 0;
    try {
        retry(server.Fetch, 2, (n, why) => printf("    attempt %d failed: %s\n", n, (char *) why));
    } catch (RuntimeException e) {
        printf("    %s\n", (char *) e.Message);
    }

    printf("\n== 5. a coffee shop simulation ==\n");
    Sim *sim = new Sim();
    Shop *shop = new Shop();
    shop.ServiceTime = 2.0;
    shop.NextUp = 1;
    sim.At(0, "customer 1 arrives", () => arrive(sim, shop, 1, 5));
    sim.RunUntil(9);
    printf("    stopped at t=%.1f: %d served, %d waiting, %d job(s) still queued\n",
           sim.Now, shop.Served, shop.Waiting, sim.Queue.Count());

    delete memo; delete server; delete sim; delete shop;
    return 0;
}
