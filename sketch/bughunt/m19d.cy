// FLAGS: -ffibers
#include <stdatomic.h>
#include "chan.h"
#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

static Chan<String> *words;
static Chan<int> *done;
static atomic_long letters; static atomic_long nwords; static atomic_long bad;
void speaker(int id) {
    for (int i = 0; i < 50; i++) words.Send(detach f"w{id}-{i}");
    done.Send(1);
}
void listener(void) {
    String w;
    while (words.Recv(&w)) { atomic_fetch_add(&nwords, 1); if (w.Length() < 4 || ((char *) w)[0] != (char) 119) atomic_fetch_add(&bad, 1); atomic_fetch_add(&letters, w.Length()); }
}
void closer(void) {
    int one;
    for (int i = 0; i < 4; i++) done.Recv(&one);
    words.Close();
}
void thrower(void) {
    try { throw new Exception("in fiber"); } catch (Exception e) { atomic_fetch_add(&letters, 1000000); }
}
int main(void) {
    words = new Chan<String>(4);
    done = new Chan<int>(4);
    for (int i = 0; i < 4; i++) go speaker(i);
    go listener();
    go closer();
    go thrower();
    add_scheduler(2);
    long expect = 0;
    for (int id = 0; id < 4; id++) for (int i = 0; i < 50; i++) { String s = f"w{id}-{i}"; expect += s.Length(); }
    long got = atomic_load(&letters); long nw = atomic_load(&nwords), nb = atomic_load(&bad); printf("words %ld bad %ld\n", nw, nb);
    check(got == expect + 1000000, f"Strings through a channel across fibers ({got} vs {expect + 1000000})");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
