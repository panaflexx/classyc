# 08 Exceptions

Exceptions are classes, on by default (`-fno-exceptions` turns them off).
Snippets: [`exceptions.cy`](snippets/exceptions.cy),
[`exceptions-cleanup.cy`](snippets/exceptions-cleanup.cy),
[`exceptions-uncaught.cy`](snippets/exceptions-uncaught.cy).

## Throwing and catching

```c
class Declined : Exception {
    long Short;
    Declined(long s) : base("declined") { Short = s; }
    override String ToString() { return f"declined, short by {Short}"; }
};

try {
    withdraw(10, 25);
} catch (Declined e) {                 // e is a Declined*
    printf("%s at line %d\n", e.ToString(), e.Line);
} catch (Exception e) {
    throw;                             // rethrow
} finally {
    printf("always\n");
}
```

- `throw new E(...)` or `throw p;` — `E` must derive from `Exception`.
- `Exception` has `String Message`, `const char *File`, `int Line` (set at
  the throw), `Exception *Inner`, `virtual String ToString()` (default
  `"Type: Message"`), and constructors `()`, `(msg)`, `(msg, inner)`.
- Built in: `NullException`, `OutOfBoundsException`, `ArithmeticException`,
  `RuntimeException`, `IOException`, `ValueException`, `TypeException`,
  `KeyException`, `InvalidOperationException`, `ArgumentException`.
- Clauses are tried in order; a clause after one that catches its base class
  is an error. `catch (v)` means `catch (Exception v)`.
- Wrap a cause: `throw new LedgerError("bad input", e);` makes `e` the
  `Inner`.
- The handler owns the exception object and deletes it when the handler
  exits. A String you read from it (`String m = e.Message;`) stays valid
  afterwards — no copy needed.
- No exception filters (`when`).

## Runtime guards

Run-time errors throw too:

| | |
|---|---|
| `10 / zero` | `ArithmeticException: division by zero` |
| `arr[5]` on `int arr[3]` | `OutOfBoundsException: out-of-bounds index` |
| `none.Message` on a null pointer | `NullException: null-pointer dereference` |
| `list.Get(3)` past the end | `OutOfBoundsException` |
| `map.Get(k)` missing | `KeyException: missing key in Map` |
| calling an empty `Func` | `NullException: call of an empty Func` |
| `new` out of memory | `RuntimeException: out of memory` |

The messages don't include the index, length or key. When midopt can prove
an error at compile time it also warns ("definite division by zero",
"definite out-of-bounds index (index in [5,5], length 3)"); with
`-fsafety-errors` those become errors.

## Uncaught

```
Unhandled IOException: no path at exceptions-uncaught.cy:6
  at Loader.Load(Loader* this, String path)  [exceptions-uncaught.cy:6]
  at run(Loader* l)  [exceptions-uncaught.cy:8]
  at main()  [exceptions-uncaught.cy:11]
```

The process exits with status 1. Parameters and lines need `-g`.

## What a throw cleans up

Exceptions are `setjmp` / `longjmp` underneath. While a throw unwinds
([`exceptions-cleanup.cy`](snippets/exceptions-cleanup.cy)):

| runs | doesn't run |
|---|---|
| every `defer` (`defer delete p;`, `defer fclose(f);`, `defer { ... }`) | anything in a function that contains a `goto` (the compiler warns once) |
| destructors of class values on the stack, fields included | the destructor of a value that was actually moved out (`x = move v` sets a flag; a throw then destroys `x` and skips `v`) |
| `owned` bindings | |
| String / `Any` arena cleanup | |

A value the compiler *may* move out is still destroyed on a throw when that
move did not happen (`throw-moveout.cy`).

Cleanups run in the throwing frames themselves, last registered first,
and only those registered before the throw. A `defer` or stack value
whose scope has something after it that may throw costs about as much as
an empty `try` (~18 ns) on entry; where nothing after it can throw, it
costs nothing extra. With `-fno-exceptions` there is no cost.

When a constructor throws, the object `new` allocated is freed (its memory
only: no destructor runs, and what the constructor allocated before the
throw is its own to clean up).

Also from `cy-validate/SHORTCOMINGS.md` (gotcha 9): `defer delete x;`
captures `x` when the defer is registered, so if `x` is reassigned before
a throw, the throw deletes the old object; and `owned` + `move` + a later
throw can double-free.

**Workaround:** clean up in the `catch`, or keep resources in `owned`
bindings / `defer delete`.

## Cost

From `cy-bench/bench-oop-exceptions.cy` (unoptimized classyc build):
`try` with nothing thrown ≈ 20 ns; throw + catch ≈ 120 ns (also three
frames down); typed catch + rethrow + finally ≈ 270 ns; a null dereference
turned into `NullException` ≈ 200 ns.
