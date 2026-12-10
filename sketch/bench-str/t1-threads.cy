/* t1: Strings shared across threads.  (a) 8 threads read one List<String>
   without a lock (reads only, as any language allows); (b) producers hand
   Strings to consumers through a locked queue.  Prints bad counts and the
   live heap at the end (a race on counts shows as bad > 0, a crash, or
   leaked memory). */
#include <stdio.h>
#include <string.h>
#include <pthread.h>
#include "bench.h"
#include "list.h"
List<String> *shared;
pthread_mutex_t qlock;
List<String> *queue;
long bad_a = 0, bad_b = 0, got_b = 0;
pthread_mutex_t clock_;
void *reader(void *arg) {
    long bad = 0;
    for (int round = 0; round < 200; round++)
        for (int i = 0; i < shared->Count(); i++) {
            String s = shared->Get(i);
            char buf[32]; snprintf(buf, sizeof buf, "s%d", i);
            if (strcmp((char *) s, buf) != 0) bad++;
        }
    pthread_mutex_lock(&clock_); bad_a += bad; pthread_mutex_unlock(&clock_);
    return 0;
}
void *producer(void *arg) {
    long base = (long) arg;
    for (int i = 0; i < 50000; i++) {
        String s = f"p{base + i}";
        pthread_mutex_lock(&qlock);
        queue->Add(s);
        pthread_mutex_unlock(&qlock);
    }
    return 0;
}
void *consumer(void *arg) {
    auto mine = List<String>();
    long bad = 0, n = 0;
    while (n < 50000) {
        String s = 0;
        pthread_mutex_lock(&qlock);
        if (queue->Count() > 0) { s = queue->Last(); queue->RemoveAt(queue->Count() - 1); }
        pthread_mutex_unlock(&qlock);
        if (s == 0) continue;
        mine.Add(s);
        n++;
    }
    for (int i = 0; i < mine.Count(); i++) if (((char *) mine.Get(i))[0] != 'p') bad++;
    pthread_mutex_lock(&clock_); bad_b += bad; got_b += n; pthread_mutex_unlock(&clock_);
    return 0;
}
int main() {
    double t0 = now_ms();
    long live0 = live_kb();
    pthread_mutex_init(&qlock, 0); pthread_mutex_init(&clock_, 0);
    shared = new List<String>();
    for (int i = 0; i < 2000; i++) shared->Add(f"s{i}");
    pthread_t r[8];
    for (int k = 0; k < 8; k++) pthread_create(&r[k], 0, reader, 0);
    for (int k = 0; k < 8; k++) pthread_join(r[k], 0);
    queue = new List<String>();
    pthread_t p[4], c[4];
    for (int k = 0; k < 4; k++) pthread_create(&p[k], 0, producer, (void *) (long) (k * 1000000));
    for (int k = 0; k < 4; k++) pthread_create(&c[k], 0, consumer, 0);
    for (int k = 0; k < 4; k++) { pthread_join(p[k], 0); pthread_join(c[k], 0); }
    int bad_shared = 0;
    for (int i = 0; i < shared->Count(); i++) {
        char buf[32]; snprintf(buf, sizeof buf, "s%d", i);
        if (strcmp((char *) shared->Get(i), buf) != 0) bad_shared++;
    }
    delete shared; delete queue;
    printf("reads bad %ld, shared after %d, handoff got %ld bad %ld, live delta %ld KB\n",
           bad_a, bad_shared, got_b, bad_b, live_kb() - live0);
    report("t1 threads", now_ms() - t0, bad_a + bad_shared + bad_b);
    return 0;
}
