# 05 Classes and values

Snippets: [`classes-basics.cy`](snippets/classes-basics.cy),
[`class-values.cy`](snippets/class-values.cy),
[`class-values-errors.cy`](snippets/class-values-errors.cy),
[`class-values-moved.cy`](snippets/class-values-moved.cy).

## Two kinds of class

| | plain class | polymorphic class |
|---|---|---|
| becomes one by | default | having a base class, a `virtual` / `abstract` method, or `[[reflect]]` |
| layout | a C struct | a hidden type pointer first, then the fields |
| held by value | yes: stack, field, `List<T>` element | yes, but never *as a base*: `Base b = derived;` is a slicing error |
| methods | direct calls | direct unless `virtual` (and then devirtualized when nothing overrides) |

Inheritance and dispatch are in [06](06-inheritance.md).

## Members

```c
class Point {
    double X, Y;                                         // fields
    Point(double x, double y) { X = x; Y = y; }          // constructor
    double Dot(Point o) { return X * o.X + Y * o.Y; }    // may take its own class by value
    Point Scaled(double k) { return Point(X * k, Y * k); }
    String ToString() { return f"({X}, {Y})"; }
    static Point Origin() { return Point(0, 0); }        // Point.Origin()
};
```

Inside a method, members are in scope bare, and `this` is the object
pointer. A class with no constructor gets `C()`, so `C c = C();` always
works. `~C()` is the destructor.

### Properties (C# syntax)

```c
double Fahrenheit {
    get { return celsius * 9 / 5 + 32; }
    set { celsius = (value - 32) * 5 / 9; }
}
int Samples { get; set; } = 0;        // auto-property with an initializer
String Site { get; }                  // assignable only in a constructor
double Kelvin => celsius + 273.15;    // read-only, expression-bodied
```

No access modifiers (`private set`). Field initializers (`= 0`) run in every
constructor. Properties can be `virtual` / `abstract` / `override`, and can
appear in interfaces. An assignment or `++` on a property has the C# value:
`int old = c.Count++;`, `x = (c.Total += 5) * 2`
([`static-fields.cy`](snippets/static-fields.cy)).

### Static fields

([`static-fields.cy`](snippets/static-fields.cy))

```c
class Counter {
    static int Made = 0;               // one per class, not per object
    static Counter *Last;
    int Id;
    Counter() { Id = ++Made; Last = this; }
};
Counter.Made                           // also c.Made, Box<int>.Made
```

A static field is a global (`__sf_Counter_Made`): read and written as
`C.F`, bare inside the class's methods and `Func` lambdas, and from derived
classes. Each specialization of a generic class has its own. A static field
can't hold a value of its own class (the class isn't complete yet): use a
pointer. Static properties aren't supported.

### Object initializers

Object initializers work on **both** heap (`new`) and value-type instances,
with or without constructor parentheses, using C11/C++23 designated `.Name = val`
syntax (matching C11 struct initializers) for own fields, inherited fields, and
writable properties (auto-properties and validating setters)
([`object-init.cy`](snippets/object-init.cy)):

```c
Point *z = new Point(0, 0) { .Y = 9 };                     // heap + ctor + field
Point *w = new Point { .X = 3, .Y = 4 };                   // heap, no parens
auto p   = Point() { .X = 3, .Y = 4 };                     // stack value
auto q   = Point { .X = 5, .Y = 6 };                       // stack value, no parens
auto cfg = ServerCfg("api") { .Port = 8443, .Label = "v2" }; // fields + properties
```

The leading `.` is required: `T { X = 1 }` is an error ("requires a leading
'.'"), and so is initializing a read-only (`get`-only) property
([`object-init-errors.cy`](snippets/object-init-errors.cy)). Collection
brace-init (`new List<int>{ 1, 2, 3 }`) continues to coexist cleanly alongside
`new List<Point>{ Point { .X = 1, .Y = 2 } }`.

## new, delete, defer

```c
Temperature *t = new Temperature("roof");   // zero-filled, then the constructor
defer delete t;                             // at scope exit
```

`new` throws `RuntimeException("out of memory")` on allocation failure.
`delete` of null does nothing, and `delete p;` sets `p` to null. When a
constructor throws, `new` frees the object ([08](08-exceptions.md)).

## Class values are values

A class held by value behaves like an `int`: assigning or passing it
copies it, and each copy owns its own Strings, closures and nested class
values. The compiler keeps this cheap:

| | |
|---|---|
| `Person b = a;` | a copy; its Strings are shared by reference count, not duplicated |
| `a` not used again afterwards | the compiler **moves** instead of copying |
| `return local;` | a move |
| `return field_or_global;` | a copy |
| `f(p)` where `f` only reads `p` | a borrow: no copy |
| `f(p)` where `f` assigns to `p` or calls a method on it | `f` gets its own copy on entry |
| scope exit, reassignment, a discarded call result | the old value is destroyed: destructor, then Strings / Funcs / Events, then nested class values |

A local `C c;` runs `C`'s default constructor. A by-value field with no
initializer (`class Holder { Base B; }`) is default-constructed when its class
has virtual methods (or contains such a field), so its virtual calls work.
That includes a constructor whose parameters all have defaults. If the field's
class needs that construction and has no such constructor, and the enclosing
constructor does not assign the field, the compiler errors ("field 'B'
requires a constructor call"). Other fields start zero-filled. A global or
`static` `Base g;` runs that same default constructor when it exists: file-scope
objects (in the translation unit defining `main`) run at the start of `main`, in
definition order and after global `dict` initializers, and a function-local
`static` runs the first time control reaches it. A polymorphic object with no
such constructor still gets its type header, so virtual calls work. Destructors
of globals and `static`s do not run at process exit. A local `C arr[N];` does
not construct its elements; a slot's destructor runs only after a value is
stored into it (and is skipped again after `move arr[i]`).

`-Wcopy` reports each copy that remains and why:

```
class-values.cy:19:16: warning -- copies a (a Person: 1 String): it is used again
afterwards; write `move a` if it doesn't need its value then
```

### Move-only classes

A class is **move-only** if it has a destructor, or contains a `List` /
`Map` / `Set`, an `Event`, or a move-only field. Copying one is an error;
hand it over with `move`:

```c
Handle h = Handle(3);
Handle k = move h;        // `Handle k = h;` is "cannot copy h: Handle is move-only"
consume(move k);          // the callee owns a by-value move-only parameter
```

Using a value after `move` is an error ("a is used after `move a` took its
value"). That check runs in a later pass, so it only appears once the file
has no other errors.

`[[copyable_no_release]]` on a class with a destructor keeps it copyable.

### Where values aren't destroyed yet

Still open (from `cy-validate/SHORTCOMINGS.md`, gotcha 10):

- a call result used in a `while` / `for` / `do` condition leaks what it owns
  (put it in a local);
- `move obj.Field` zeroes the field, and the destructor still runs on the
  zeroed field later;
- in a function with `goto`, a label or `try`, and in templates, copies
  aren't turned into moves and use-after-move isn't reported. A `goto`
  also skips throw-time cleanup for the whole function; the compiler warns
  once ([08](08-exceptions.md));
- a one-letter class name that generics use as a type parameter (`T`, `U`,
  `K`, `V`, `G`) can't be a type argument.

These two are fixed. `*p = v` and `arr[i] = v` destroy the old class value,
then store the new one. Across a `throw`, a stack value the compiler may
move out is destroyed when it was not moved, and skipped when it was
([08](08-exceptions.md)).
