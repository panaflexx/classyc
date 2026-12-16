#include <stdio.h>
#include <stdatomic.h>
static atomic_long bad, done;
void worker(int id) {
    for (int i = 0; i < 200; i++) {
        String mine = f"fiber{id}-iter{i}-payload";
        await;
        if (mine != f"fiber{id}-iter{i}-payload") atomic_fetch_add(&bad, 1);
    }
    atomic_fetch_add(&done, 1);
}
int main(void) {
    for (int i = 0; i < 4; i++) go worker(i);
    add_scheduler(1);
    printf("done %ld bad %ld\n", atomic_load(&done), atomic_load(&bad));
    cy_sched_shutdown();
    return 0;
}
