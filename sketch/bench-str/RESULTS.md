# String arena prototypes, 2026-12-09

Release builds, median of 3.  Cells: time / peak MB / live MB at the end.
base = oop 2567885.  "bad" = Strings that no longer read back correctly.
These are the second run, after fixing the open-coded Get/First/Last/KeyAt/
ValAt path that skipped __share (the first run understated refcount's read
cost) and making refcounts atomic.

| bench | base | refcount | mark-and-sweep |
|---|---|---|---|
| b1 2M f-string temporaries | 514 / 12 / 6 | 528 / 12 / 7 | 532 / 12 / 7 |
| b2 List/Map/Set churn | 727 / 618 / 492 | 702 / 27 / 19 | 868 / 32 / 20 |
| b3 build 1M list + 200k map | 134 / 185 / 146 | 138 / 88 / 73 | 250 / 173 / 79 |
| b3 read 20 passes | 553 | 682 | 554 |
| b4 class value copies | 139 | 63 | 144 |
| b5 deep recursion churn | 109 / 158 / 121 | 136 / 26 / 18 | 191 / 52 / 24 |
| b6 helper stores | 46, 100000 bad | 59, 0 bad | 66, 0 bad |
| b7 JSON parse/bind/serialize | 2315, ~99,900 bad | 2571, 0 bad | 2595, 0 bad |
| t1 threads (8 readers, 4x4 handoff) | 213, 5k-36k bad | 311, 0 bad | 208, 65k-123k bad |
| t3 exceptions | 202 / 183 / 144, 33338 bad | 239 / 25 / 17, 0 bad | 297 / 27 / 18, 0 bad |
| t6 nested lists + closures | 1.3 | 1.7 | 2.1 |
| soak, 3M JSON requests | 14170 ms, live 3.2 GB | 12507 ms, live 19 MB flat | 14126 ms, live 19.6 MB flat |
| classy-customers example | same output, 28 MB | same, 27 MB | same, 28 MB |

Refcount costs: reads from a collection take a reference (b3 read +23%),
atomic counts (t1).  Mark-and-sweep cannot handle threads (per-thread pool,
own-stack scan) and is slower to build/churn.

## Chosen: refcount, every String headed ("option A")

Literals get static headers with an immortal count, a `char *` becomes a
String by a copy, closure/Event environments are headed blocks, so nothing
ever reads the bytes before a pointer to find out whether it is a String.
Same benches, Release, median of 3 (base and refcount columns from above):

| bench | base | refcount (peek) | refcount, A |
|---|---|---|---|
| b1 | 514 | 528 | 511 |
| b2 | 727 | 702 | 694 |
| b3 build / read | 134 / 553 | 138 / 682 | 134 / 693 |
| b4 | 139 | 63 | 63 |
| b5 | 109 | 136 | 135 |
| b6 | 46 | 59 | 59 |
| b7 | 2315 | 2571 | 2414 |
| t1 threads | 213, bad | 311, 0 bad | 342, 0 bad |
| t3 | 202 | 239 | 231 |
| soak, 3M requests | 14170, 3.2 GB | 12507, 19 MB flat | 12763, 19 MB flat |

ASan sweep (validate + t*.cy): no new reports; the header-peek reports are
gone, and so are the environment frees (val-064/065/073).  A compiler built
with `-DC2M_STR_CHECK` checks the magic on every use: no String without a
header across validate, examples, testhard and these benches.

Fixed along the way (committed to oop on their own, before the arena):
- a String read from a dict pointed into the dict (dangled after delete);
- `m[k] = v` for a class value owning Strings leaked one copy per store;
- `f (move x)` for such a class leaked x's Strings;
- a class temporary in an `if` condition was never destroyed.

Open (existing, not refcount): Map<K, List<..>> double-frees on
Remove/destroy; temporaries in loop conditions leak; mir-gen.c copy_prop heap
overflow; `t = t + x` in a loop keeps every intermediate (quadratic memory);
Any<I> frees (val-012/013/014/059-062, ASan "not malloc()-ed"); `__func__`
prints garbage.
