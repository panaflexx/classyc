# 13 Concurrency

Snippets: [`fibers.cy`](snippets/fibers.cy),
[`threads.cy`](snippets/threads.cy).

## Fibers and channels (-ffibers)

```c
#include "chan.h"

void produce(long n) { for (long i = 1; i <= n; i++) in->send(i); in->close(); }
void square(void)    { long v; while (in->recv(&v)) { out->send(v * v); await; } out->close(); }

in = new Chan<long>(8);       // buffered; Chan<T>() is unbuffered (rendezvous)
go produce(10);               // spawn a fiber: a direct call of a plain function
go square();
add_scheduler(2);             // run fibers on 2 threads until they finish
cy_sched_shutdown();
```

- `go f(args)` takes a plain function call (wrap methods in a function),
  up to 8 arguments.
- `await;` yields. Channel operations park the fiber, not the thread.
- `recv(&v)` returns 0 once the channel is closed and drained.
- `send` on a closed channel throws `RuntimeException("send on closed
  channel")`; closing twice throws.
- Without `-ffibers`, `go` / `await` are errors ("use -ffibers to enable").
- The `Chan` methods are lowercase (`send`, `recv`, `close`).

The snippet ran 20 times without a difference.

`ext/ccchan/` has the C channel library underneath. Using it directly from
ClassyC with `minicoro.h` (`examples/classy-cchan-fibers.cy`) doesn't
compile on aarch64: classyc can't parse minicoro's top-level `__asm__`.

## Threads

pthreads work as in C (the JIT resolves them from the host process; no
`-l pthread`):

```c
static _Thread_local int calls;       // per thread
static atomic_long total;             // <stdatomic.h>, sequentially consistent
pthread_create(&t, 0, worker, arg);
```

String reference counts are atomic, so threads can read a shared String
(the snippet: 4 threads × 1000 reads of one field).

`include/` also has `cyfiber.h` (the fiber runtime) and
`DOC/FIBERS.md` / `DOC/TLS-IMPLEMENTATION.md` / `DOC/CLASSY-ATOMICS.md`
(design notes, not re-verified here).
