/* Fibers and channels: go, await, Chan<T> (needs -ffibers). */
// FLAGS: -ffibers
#include <stdio.h>
#include <stdatomic.h>
#include "chan.h"

static Chan<long> *in;
static Chan<long> *out;
static atomic_long total;

void produce(long n) {
    for (long i = 1; i <= n; i++) in->send(i);    /* parks the fiber when full */
    in->close();
}

void square(void) {
    long v = 0;
    while (in->recv(&v)) { out->send(v * v); await; }   /* await: yield */
    out->close();
}

void sink(void) {
    long v = 0;
    while (out->recv(&v)) atomic_fetch_add(&total, v);
}

int main(void) {
    in = new Chan<long>(8);
    out = new Chan<long>(8);
    go produce(10);                /* go takes a plain function call */
    go square();
    go sink();
    add_scheduler(2);              /* run the fibers on 2 threads until they finish */
    printf("sum of squares 1..10 = %ld\n", atomic_load(&total));
    delete in;
    delete out;
    cy_sched_shutdown();

    auto ch = new Chan<int>(1);
    ch->close();
    try { ch->send(1); } catch (RuntimeException e) { printf("send after close: %s\n", e.Message); }
    delete ch;
    return 0;
}
