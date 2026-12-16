# 09 Functions and events

Snippets: [`funcs-events.cy`](snippets/funcs-events.cy),
[`funcs-errors.cy`](snippets/funcs-errors.cy).

## Func<R(A...)>

A storable callable: a named function, a lambda, a closure, a C function
pointer or a bound method.

```c
typedef Func<long(long)> Fn;

Fn f = square;                              // a named function
Fn g = compose(adder(1), f);                // returned closures
Func<double(double, double)> op = (a, b) => a + b;   // parameter types from the Func
Func<int()> next = counter.Next;            // a bound method (virtual ones dispatch)
g(4);  g.Invoke(4);                         // call
Fn empty;  empty == 0                       // the default is empty; calling it throws NullException
```

It is a small value `{fn, target, env}`. Named functions, non-capturing
lambdas, function pointers and bound methods allocate nothing. A `Func` can
be a field, a `List<Func<...>>` element, a `Map` value, a parameter or a
return value. The body's type must match: a `double` lambda for a
`Func<int(int)>` is "function does not match".

## Closures

```c
Fn adder(long k) { return x => x + k; }     // k is copied into the closure
```

- **Captures are copies**, taken when the lambda is created. Changing the
  variable afterwards doesn't affect the closure, and **assigning to a
  captured variable inside the lambda is an error** ("cannot assign to
  captured variable 'count'"). To share state, capture a pointer.
- Strings are captured by reference count, Funcs are cloned, a `dict`
  holds a reference for as long as the closure (or an Event handler copy
  of it) lives, class pointers are copied (not owned: the object must
  outlive the closure).
- Capturing a by-value object whose class has a destructor is an error;
  capture a pointer.
- Inside a method, a lambda that names a member captures `this`.
- The environment is one heap block, freed with the Func that owns it: a
  local Func at the end of its function or loop iteration, a stored one by
  its owner (field, collection, Event).

## Event<void(A...)>

```c
class Counter {
    int N;
    Event<void(int)> Changed;
    void Inc() { N++; Changed(N); }          // fire: Changed(n) or Changed.Fire(n)
};

c.Changed += printer;                        // a Func, lambda, function or bound method
c.Changed += log.Write;
c.Changed -= printer;                        // removes the latest handler with the same
                                             // function and the same captured values
c.Changed.Count();  c.Changed.Clear();
```

- Handlers run in order; a throw from one propagates.
- `+=` / `-=` / `Clear` during a fire take effect from the next fire.
- An Event owns copies of its handlers. It can't be assigned, copied,
  captured or passed by value (pass a pointer); a class with an Event is
  move-only.

## Cost

From `cy-bench` (unoptimized classyc build): calling a Func ≈ 4.6 ns vs
1.7 ns for a C function pointer; making and calling a closure ≈ 46 ns;
storing one in a field ≈ 100 ns; firing an Event ≈ 6–10 ns per handler;
`+=` / `-=` pair ≈ 40 ns.
