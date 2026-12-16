/* env-threads.cy — closure environments shared across OS threads: each
 * thread copies (refs) and drops (releases) one shared closure, and makes
 * its own capturing the shared dict.  Results must be exact and nothing
 * may be alive at exit (CY_MEM_STATS=check).  REQUIRES: -lpthread */
#include <stdio.h>
#include <pthread.h>

Func<long(long)> shared;
long totals[4];

void *work(void *arg) {
    long id = (long) arg, t = 0;
    for (int i = 0; i < 200000; i++) {
        Func<long(long)> f = shared;            /* ref the environment */
        t += f(1);
        dict mine = { "k": id };
        Func<long()> g = () => (long) mine["k"];   /* a fresh env per pass */
        t += g();
    }
    totals[id] = t;
    return NULL;
}

int main() {
    dict cfg = { "add": 2 };
    shared = (long x) => x + (long) cfg["add"];
    pthread_t th[4];
    for (long i = 0; i < 4; i++) pthread_create(&th[i], NULL, work, (void *) i);
    for (int i = 0; i < 4; i++) pthread_join(th[i], NULL);
    int ok = 1;
    for (long i = 0; i < 4; i++) ok = ok && totals[i] == 200000L * (3 + i);
    printf("%s\n", ok ? "PASS threads" : "FAIL threads");
    shared = null;
    return ok ? 0 : 1;
}
