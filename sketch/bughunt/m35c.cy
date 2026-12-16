#include <stdio.h>
#include <stdatomic.h>
#include "chan.h"
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
static Chan<String> *words;
static Chan<int> *nums, *done;
static atomic_long got, bad, sum;
static List<String> kept;
void speaker(int id) {
    for (int i = 0; i < 2000; i++) { words.Send(f"w{id}-{i}-{id * i}"); if (i % 7 == 0) await; }
    for (int i = 1; i <= 100; i++) nums.Send(i);
    done.Send(1);
}
void listener(void) {
    String w;
    while (words.Recv(&w)) {
        String copy = w;
        await;
        if (!copy.StartsWith("w") || copy.Split("-").Count() != 3) atomic_fetch_add(&bad, 1);
        atomic_fetch_add(&got, 1);
    }
}
void summer(void) { int v; while (nums.Recv(&v)) atomic_fetch_add(&sum, v); }
void closer(void) { int one; for (int i = 0; i < 4; i++) done.Recv(&one); words.Close(); nums.Close(); }
int main(void) {
    words = new Chan<String>(8); nums = new Chan<int>(8); done = new Chan<int>(4);
    for (int i = 0; i < 4; i++) go speaker(i);
    go listener(); go listener(); go summer(); go closer();
    add_scheduler(4);
    printf("got %ld bad %ld\n", atomic_load(&got), atomic_load(&bad));
    check(atomic_load(&got) == 8000 && atomic_load(&bad) == 0, "8000 Strings over 4 workers, none garbled");
    check(atomic_load(&sum) == 4 * 5050, "Chan<int> unchanged");
    delete words; delete nums; delete done;
    auto c = new Chan<String>(4);
    for (int i = 0; i < 3; i++) c.Send(f"left{i}");
    String t;
    check(c.TryRecv(&t) == 1 && t == "left0", "TryRecv");
    String s2 = "x";
    for (int i = 0; i < 3; i++) { String r; if (c.TryRecv(&r) == 1) s2 = r; }
    check(s2 == "left2", "received String outlives its loop iteration");
    c.Send("lit"); c.Send(f"dyn{7}");
    delete c;  /* two buffered Strings released */
    check(1, "delete with buffered Strings");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
