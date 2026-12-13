/* OS threads: pthreads, _Thread_local, <stdatomic.h>, and Strings shared across threads. */
#include <stdio.h>
#include <stdint.h>
#include <pthread.h>
#include <stdatomic.h>

class Config { String Name; };
static Config shared;                      /* its String is read by every thread */
static _Thread_local int calls;            /* one per thread */
static atomic_long total;

static void *worker(void *arg) {
    int id = (int) (intptr_t) arg;
    for (int i = 0; i < 1000; i++) {
        String n = shared.Name;            /* refcounts are atomic: safe to share */
        calls++;
        atomic_fetch_add(&total, n.Length());
    }
    return (void *) (intptr_t) calls;
}

int main() {
    shared.Name = f"server-{1}";
    pthread_t t[4];
    for (int i = 0; i < 4; i++) pthread_create(&t[i], 0, worker, (void *) (intptr_t) i);
    long sum_calls = 0;
    for (int i = 0; i < 4; i++) { void *r; pthread_join(t[i], &r); sum_calls += (long) (intptr_t) r; }
    printf("calls per thread summed: %ld, main's own: %d, total length: %ld\n",
           sum_calls, calls, atomic_load(&total));
    return 0;
}
