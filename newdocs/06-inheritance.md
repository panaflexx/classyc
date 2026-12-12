# 06 Inheritance

Single inheritance, C#-style keywords. Snippets:
[`inheritance.cy`](snippets/inheritance.cy),
[`inheritance-errors.cy`](snippets/inheritance-errors.cy).

```c
class Shape {
    String Name;
    Shape(String name) { Name = name; }
    abstract double Area();                       // subclasses must supply it
    virtual String Kind() { return "shape"; }
    virtual String Describe() { return Name + " (" + Kind() + ")"; }
    virtual ~Shape() { }
};

class Rect : Shape {
    double W, H;
    Rect(String name, double w, double h) : base(name) { W = w; H = h; }
    override double Area() { return W * H; }
    override String Kind() { return "rect"; }
};

class Square : Rect {
    Square(String name, double s) : base(name, s, s) { }
    sealed override String Kind() { return "square"; }        // no further overrides
    override String Describe() { return "[" + base.Describe() + "]"; }
};
```

| | |
|---|---|
| `class C : Base` | one base class; `: base(args)` chains the constructor |
| `virtual` / `override` | dynamic dispatch through a base pointer |
| `abstract R M();` | no body; the class can't be instantiated |
| `sealed override` | subclasses may not override this method |
| `base.M()` | call the overridden version |
| `x is C` | 1 if `x`'s dynamic type is `C` or derives from it |
| `x as C` | `x` as a `C*`, or null |
| `x.GetType()` | the dynamic `TypeInfo` (`.Name`, `.Is(t)`, `.Fields`, ...) |

The compiler rejects ([`inheritance-errors.cy`](snippets/inheritance-errors.cy)):

```
Kind: cannot override a sealed method
Kind hides virtual method Kind; declare it override
cannot create an instance of abstract class Shape (Area is abstract)
```

and slicing: `Shape s = circle;` is "cannot copy a Circle into a Shape value
(slicing); use a Shape* pointer". A polymorphic object can live on the
stack as its own type (`Circle c = Circle(...);`).

## Construction and destruction

- `new` zero-fills, then constructors run **base first**.
- **A virtual call inside a base constructor reaches the override** (C#'s
  rule): the type header is set to the final type before any constructor
  body runs. In the snippet, `Shape()` calling `Kind()` prints `rect`,
  `square` and `circle`. Fields the derived constructor sets aren't set yet
  (they are zero).
- Destructors run **derived first**: `delete` through a base pointer uses the
  virtual destructor (`~Rect`, then `~Shape`). Then by-value class fields
  are destroyed and Strings released.

## Dispatch cost

From `cy-bench/bench-oop-dispatch.cy` (this machine, unoptimized classyc
build — compare the ratios, not the times):

| call | ns/call |
|---|---|
| C function | 0.62 |
| non-virtual method | 0.54 |
| virtual, never overridden (devirtualized) | 0.54 |
| `sealed override`, leaf type (devirtualized) | 0.54 |
| virtual, overridden, one type | 1.67 |
| virtual, 4 types mixed | 4.19 |
| interface through `Ref<I>` | 2.14 |
| bound method through `Func` | 4.59 |

A virtual call whose slot has one body in the receiver's class and all its
subclasses becomes a direct, inlinable call. `-fno-devirt` turns that off
(the never-overridden and sealed rows become 1.68).
