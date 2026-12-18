/* Null and empty String keys are equal and must have the same hash.  Concurrent
 * table creation also exercises the serialized per-file hash-key generator. */
#include <stdio.h>
#include <stdint.h>
#include <pthread.h>
#include <stdatomic.h>
#include "map.h"
#include "set.h"

static atomic_int failures;

static void *make_tables(void *arg) {
    (void)arg;
    for (int i = 0; i < 500; i++) {
        auto m = Map<int, int>();
        auto s = Set<int>();
        for (int j = 0; j < 20; j++) {
            m.Set(j, i + j);
            s.Add(j);
        }
        if (m.Count() != 20 || s.Count() != 20 || m.Get(19) != i + 19)
            atomic_fetch_add(&failures, 1);
    }
    return NULL;
}

int main() {
    auto m = Map<String, int>();
    m.Set(NULL, 1);
    m.Set("", 2);
    if (m.Count() != 1 || m.Get(NULL) != 2 || m.Get("") != 2) return 1;
    auto s = Set<String>();
    s.Add(NULL);
    s.Add("");
    if (s.Count() != 1 || !s.Contains(NULL) || !s.Contains("")) return 1;

    pthread_t threads[4];
    for (int i = 0; i < 4; i++)
        if (pthread_create(&threads[i], NULL, make_tables, NULL) != 0) return 1;
    for (int i = 0; i < 4; i++) pthread_join(threads[i], NULL);
    int failed = atomic_load(&failures);
    printf("%s\n", failed == 0 ? "hash null/empty and threads ok" : "FAILED");
    return failed != 0;
}
