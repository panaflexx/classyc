#include <stdio.h>
#include <stdatomic.h>
#include "chan.h"
class Msg { int N; String Text; };
static Chan<Msg> *ch;
static atomic_long bad, got;
void sender(void) { for (int i = 0; i < 300; i++) { Msg m; m.N = i; m.Text = f"msg-{i}-body"; ch.Send(m); } ch.Close(); }
void receiver(void) { Msg m; while (ch.Recv(&m)) { await; if (m.Text != f"msg-{m.N}-body") atomic_fetch_add(&bad, 1); atomic_fetch_add(&got, 1); } }
int main(void) { ch = new Chan<Msg>(4); go sender(); go receiver(); add_scheduler(1); printf("got %ld bad %ld\n", atomic_load(&got), atomic_load(&bad)); delete ch; return 0; }
