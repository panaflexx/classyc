# 13 Concurrency

Snippets: [`fibers.cy`](snippets/fibers.cy),
[`threads.cy`](snippets/threads.cy).

## Fibers and channels (-ffibers)

```c
#include "chan.h"

void produce(long n) { for (long i = 1; i <= n; i++) in.Send(i); in.Close(); }
void square(void)    { long v; while (in.Recv(&v)) { out.Send(v * v); await; } out.Close(); }

in = new Chan<long>(8);       // buffered; Chan<T>() is unbuffered (rendezvous)
go produce(10);               // spawn a fiber: a direct call of a plain function
go square();
add_scheduler(2);             // run fibers on 2 threads until they finish
cy_sched_shutdown();
```

- `go f(args)` takes a plain function call (wrap methods in a function),
  up to 8 arguments.
- `await;` yields. Channel operations park the fiber, not the thread.
- `Recv(&v)` returns 0 once the channel is closed and drained.
- `Send` on a closed channel throws `RuntimeException("send on closed
  channel")`; closing twice throws.
- Strings, `Func` closures, and class values (including nested classes and
  move-only types such as `List<T>` or classes with destructors) go through
  `Chan<T>` safely: `Send` keeps an owned copy (or takes over a moved-in
  move-only value), `Recv(&v)` destroys `v`'s previous class value before
  overwriting it (and leaves `v` untouched if the receive fails or times out),
  and values still buffered when the channel is deleted are destroyed.
- Each fiber has its own String and object arena, so a fiber that parks
  inside a scope never frees another fiber's Strings.
- Without `-ffibers`, `go` / `await` are errors ("use -ffibers to enable").

The snippet ran 20 times without a difference.

`ext/ccchan/` has `minicoro.h` (used by `cyfiber.h`) and the standalone
`cchan.h` library. Examples that embed `minicoro.h` directly in ClassyC
(`examples/classy-cchan-fibers.cy`) define `MCO_USE_UCONTEXT` so they compile
portably without top-level `__asm__`.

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
