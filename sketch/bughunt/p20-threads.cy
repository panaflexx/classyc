#include <pthread.h>
#include <stdint.h>
#include <stdatomic.h>
#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

static atomic_long okc;
static String shared;
static Map<int, String> *results;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static void *worker(void *arg) {
    int id = (int) (intptr_t) arg;
    for (int i = 0; i < 2000; i++) {
        String local = shared + id;
        String up = local.Upper();
        if (up.Length() == local.Length()) atomic_fetch_add(&okc, 1);
    }
    String mine = f"thread-{id}";
    pthread_mutex_lock(&mu);
    results.Set(id, mine);
    pthread_mutex_unlock(&mu);
    return 0;
}
int main() {
    shared = f"base-{42}-é";
    results = new Map<int, String>();
    pthread_t t[4];
    for (int i = 0; i < 4; i++) pthread_create(&t[i], 0, worker, (void *) (intptr_t) i);
    for (int i = 0; i < 4; i++) pthread_join(t[i], 0);
    check(atomic_load(&okc) == 8000, "Strings built and mapped on 4 threads");
    check(results.Count() == 4 && results[2] == "thread-2", "String made on a thread outlives it in a Map");
    delete results;
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
