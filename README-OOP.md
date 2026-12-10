# ClassyC OOP

Design and roadmap for object-oriented ClassyC: single inheritance,
virtual dispatch, value-shaped interfaces, runtime type information,
exceptions as classes, storable closures, and opt-in reflection.

This is the working document for the `oop` branch (top level and
`ext/mir`). Everything in the code samples below is **proposed**
unless the roadmap marks it done.

---

## Principle: two kinds of class

ClassyC follows C#'s split, not C++'s.

| | **Plain class** (today) | **Polymorphic class** (new) |
|---|---|---|
| Becomes one by | default | a base class, `virtual`, `abstract`, or `[[reflect]]` |
| Layout | C struct, no header | one hidden `const TypeInfo *` at offset 0 |
| Held by value | yes (stack, field, `List<T>`) | no: by pointer, or viewed as `Ref<I>` |
| Methods | static dispatch | static by default; `virtual` uses the vtable |
| C compatible | yes | layout yes, header extra |

Code that works today keeps working: `class Track`, `class Point`, and
every collection stay headerless C structs. A class pays for the header
only when it asks for polymorphism.

In `type_kind` terms, polymorphic classes are a new **POLYMORPHIC** kind.
The by-value gate that already rejects `UNIQUE_RESOURCE` elements also
rejects these, which stops slicing at compile time.

---

## Tour

### Inheritance, `virtual`, `abstract`, `sealed`

```c
abstract class Shape {
    String name;

    Shape (String name) { this.name = name; }
    virtual ~Shape () { printf ("~Shape(%s)\n", name); }   // implied for any polymorphic class

    abstract double Area ();
    virtual String Describe () { return f"{name}: area {Area ()}"; }
};

class Circle : Shape {
    double r;

    Circle (double r) : base ("circle") { this.r = r; }
    override double Area () { return M_PI * r * r; }
};

class Rect : Shape {
    double w, h;

    Rect (double w, double h) : base ("rect") { this.w = w; this.h = h; }
    override double Area () { return w * h; }
    override String Describe () { return "▭ " + base.Describe (); }
};

sealed class Square : Rect {
    Square (double s) : base (s, s) { name = "square"; }
};
```

- The base class comes after `:`. Interfaces keep the existing `impl`
  keyword: `class Button : Widget impl Drawable, Clickable`.
- Single implementation inheritance only. The base is a layout prefix,
  so `Circle *` converts to `Shape *` for free.
- `override` is required to replace a virtual; `new` hides one
  deliberately. A misspelled override is an error, not a new method.
- `base (...)` chains to the base constructor; `base.M ()` is a static
  call to the base version.

### Polymorphic use

```c
auto shapes = List<Shape*> ().owns ();
shapes.Add (new Circle (1.5));
shapes.Add (new Rect (2, 3));
shapes.Add (new Square (4));

for (auto s in shapes)
    printf ("%s\n", s.Describe ());

for (auto s in shapes) {
    if (s is Rect r)  printf ("rect %gx%g\n", r.w, r.h);   // test + bind
    Circle *c = s as Circle;                               // NULL if not a Circle
    if (c) printf ("radius %g\n", c.r);
}
```

### Interfaces: owning `Any<I>*` and viewing `Ref<I>`

```c
interface Drawable  { void Draw (int x, int y); }

void render (Ref<Drawable> d) { d.Draw (10, 20); }   // { obj*, itable* }, no heap

Button b = Button ("OK");
render (&b);                         // implicit C* -> Ref<I>, static itable for (Button, Drawable)
Ref<Drawable> v = ref<Drawable> (&b);  // explicit form

Any<Drawable>* h = any<Drawable> (new Button ("Go"));   // owning handle, as before
render (h);                          // a handle views as Ref<I> too (also *h)
auto all = List<Ref<Drawable>> ();   // views are plain data: by value in collections

Widget *w = &b;
if (w is Clickable c) c.Click (1, 1);               // run-time itable lookup: c is a Ref<Clickable>
```

- `Any<I>*` **owns** its object: arena-tracked, `delete` destroys the
  wrapped object. It cannot be held by value (`Any<I> x;` is an error).
- `Ref<I>` **views** an object it does not own: two words, no
  allocation, never destroys anything. Its target must outlive it, like
  any borrowed pointer.
- Both share one static itable per (interface, class). Plain classes
  still satisfy interfaces structurally; the itable is chosen at compile
  time.
- `Ref` and `ref` are only special when followed by `<Interface>`, so
  existing identifiers and a user `class Ref<T>` keep working.

### Exceptions as classes

```c
class ParseException : Exception {
    int Col;
    ParseException (String msg, int col) : base (msg) { Col = col; }
};

try {
    throw new ParseException ("unexpected '}'", 42);
} catch (ParseException e) {                       // e is ParseException*
    printf ("%s at col %d (%s:%d)\n", e.Message, e.Col, e.File, e.Line);
} catch (Exception e) {
    printf ("%s\n", e.ToString ());                // "KeyException: msg"
} finally {
    cleanup ();
}
```

- The prelude has `class Exception { String Message; const char *File;
  int Line; Exception *Inner; virtual String ToString (); }` and nine
  subclasses: `NullException`, `OutOfBoundsException`,
  `ArithmeticException`, `RuntimeException`, `IOException`,
  `ValueException`, `TypeException`, `KeyException`,
  `InvalidOperationException`. Each has `()`, `(msg)` and
  `(msg, inner)` constructors.
- `throw` takes an object derived from `Exception`: `throw new E (...)`
  or `throw p;`. `throw;` rethrows inside a handler. File / Line are
  set at the throw site unless the constructor set them.
- Runtime guards (null, bounds, division, ...) raise the matching class
  through a factory (`__cy_exc_make`) synthesized for programs that
  have a `try`; without a try they print and exit as before.
- Clauses are tried in order; a clause after one that catches a base
  class is an error. `catch (v)` means `catch (Exception v)`.
- The handler owns the object and deletes it when it exits
  (fall-through, `return`, `break`, `continue`, or another throw).
  Copy `e.Message` (`e.Message + ""`) to keep it. `throw e;` / `throw;`
  keep it alive for the next handler; passing it as `Inner` of a new
  exception hands it to that object.
- `finally` desugars to `defer` plus a catch-all that rethrows.
- Uncaught: `Unhandled ParseException: <Message> at file:line`, then
  the stack (`at Loader.Load(...)  [app.cy:9]` per frame; lines and
  parameters with `-g`, which also turns off inlining). Crashes print
  the same frames. Runtime guards outside any try report the same way.
- Removed: `throw (Id, "msg")`, integer exception ids, and the
  `msg` / `line` / `file` / `id` / `obj` / `type` fields (each old
  field name gives an error naming its replacement).
- Not yet: exception filters (`catch (E e) when (...)`).

### Reflection (opt-in)

```c
[[reflect]]
class User {
    String name;
    int    age;
    String Greet (String who) { return f"hi {who}, I'm {name}"; }
};

TypeInfo *t = typeinfo<User> ();               // static, any type (done, 2a)
for (int i = 0; i < t.NFields; i++)
    printf ("%s : %s @%lu\n", t.Fields[i].Name, t.Fields[i].Type.Name, t.Fields[i].Offset);
t.Field ("age").Offset;

TypeInfo *d = u.GetType ();                     // dynamic, polymorphic classes (Stage 3)
for (int i = 0; i < t.NMethods; i++)            // [[reflect]] only (5c)
    printf ("%s/%d -> %s\n", t.Methods[i].Name, t.Methods[i].NParams,
            t.Methods[i].Return.Name);
String s = (String) t.Method ("Greet").Invoke (u, "Grace");   // 5c

String js = json (u);                           // any class/struct (done, 2c)
User   u2 = (User) json (js);                   // existing typed binding
```

`typeinfo<T> ()` follows the existing `nameof<T> ()` / `typeof<T> ()`
intrinsics (`typeof<T> ()` already returns T's name as a string, so it
is not reused). Field tables exist for every type that asks for one. Method tables (and
`Invoke`) need `[[reflect]]`, because they keep methods alive that
midopt would otherwise prune.

`MethodInfo` has `Name`, `DeclaringType`, `Return`, `Params` / `NParams`
(TypeInfos, `this` not counted) and `Static`. `t.Method ("N")` looks in
`t`, then its bases. Constructors, destructors and property accessors
aren't listed.

`Invoke` is typed at the call site: the compiler passes each argument
with the TypeInfo of its static type, and the cast around the call picks
the result type (`(int) m.Invoke (...)`; with no cast the result is
ignored, and using it is an error). At run time the arguments are
converted to the parameter types: integers to any integer or floating
type, floats to floating types, String / `char *` to String, a pointer to
the same type, `void *`, a base, or a derived class when the object's
dynamic type is one (null converts to any class pointer). The object
must be of the method's class: polymorphic objects are checked by their
dynamic type. Failures throw `ArgumentException` ("Account.Deposit:
argument 1 is String, expected long"); a null object throws
`NullException`. Structs, unions and class values by value, arrays and
`long double` can't cross `Invoke`: such arguments and casts are compile
errors, and such methods are listed but throw when invoked. A dict-based
`InvokeJson` may come later.

### Storable closures

```c
class Counter {
    int N;
    Event<void(int)> Changed;
    void Inc () { N++; Changed (N); }
};

Counter *c = new Counter ();
String label = "count";
c.Changed += (int v) => printf ("%s=%d\n", label, v);   // capture is stored
Func<int(int)> twice = x => x * 2;                      // types from the Func
Func<void(String)> log = Log;                           // a named function
Func<int()> next = counter.Next;                        // a bound method
```

`Func<R(A...)>` is a small value `{ fn, target, env }`, one class per
signature (void returns are `Func<void(...)>`; there is no separate
`Action`). Named functions, non-capturing lambdas, function pointers and
bound methods (`obj.M`, virtual ones dispatch) allocate nothing. Call with
`f (x)` or `f.Invoke (x)`; an empty Func (the default, or `= 0`) compares
equal to 0, and calling it throws `NullException`.

Captures are by value, taken when the lambda is created (assigning to a
captured variable inside it is an error). Strings are copied, Funcs are
cloned, class pointers are copied but not owned, and capturing a by-value
object whose class has a destructor is an error. Methods capture `this`
(also when a lambda names a member bare), which must outlive the closure.

The environment is one position-independent block: its size, then the
captured values, with captured Strings and captured Funcs' environments
copied in after the slots and referred to by offset. So cloning is
one allocation + copy, freeing is one release, and `-=` compares bytes.
The block carries a String header (`c2m_str_block` / `c2m_str_block_raw`,
released by `c2m_str_drop`) and follows String lifetime rules: a new
environment is tracked by the String arena, so a local Func is freed when its function (or loop
iteration) ends and a returned one passes to the caller; storing one in a
class field, global, `List` / `Map` element (or Event) stores a private
clone, freed by the owner (destructor, `__destroy`, reassignment).

`Event<void(...)>`: `+=` adds a handler (anything that converts to the
matching `Func<void(...)>`; an empty Func is ignored), `-=` removes the most
recent handler with the same function and the same captured values (for a
bound method, the same object), `Clear ()`, `Count ()`, and `Changed (n)` /
`Changed.Fire (n)` run the handlers in order (a throw propagates). Inside a
method a bare method name is bound to `this` (`Tick -= OnTick`). The Event
keeps its handlers in one block, each closure environment copied in after
its entry, so it owns them and dropping it is one `free`. While it fires,
`+=` / `-=` / `Clear` work on a copy: they take effect from the next Fire.
An Event can't be assigned, copied, captured by value or passed by value
(pass a pointer). Lambdas passed straight to `Where` / `Map` and the other
built-in higher-order functions stay open-coded.

### Properties

```c
class Temperature {
    double celsius;
    double Fahrenheit {
        get { return celsius * 9 / 5 + 32; }
        set { celsius = (value - 32) * 5 / 9; }
    }
    int Samples { get; set; } = 0;           // auto-property
    String Site { get; }                     // assignable only in constructors
    double Kelvin => celsius + 273.15;       // read-only, expression-bodied
};
```

C# syntax, no keyword: a member whose declarator is followed by `{` (with
`get` / `set` inside) or `=>` is a property. There are no access
modifiers (`private set`): for a value read-only outside the class, use
a field and `T P => field;`.

### Generic constraints

```c
class Cage<T : Animal> { ... }
T Biggest<T : IComparable> (List<T> *xs) { ... }
Cage<Rock> c;    // error at the use: Rock does not derive from Animal
```

A constraint (a base class or an interface) is checked where the generic
is instantiated, so a wrong type argument gets one error at the use
instead of errors inside the expanded body. `Cage<Dog*>` and `Cage<Dog>`
both meet `T : Animal`. The body is still checked per instantiation (it
is monomorphized), so a constraint documents and enforces the contract
but doesn't limit what the body may call.

### Diagnostics

```c
Shape s = Circle (2);     // error: 'Shape' is POLYMORPHIC and cannot be held by value
List<Rect> rs;            // error: same by-value gate
double Area () { ... }    // error in a subclass: hides virtual Shape::Area; add 'override' or 'new'
class Cube : Square {};   // error: 'Square' is sealed
new Shape ("x");          // error: cannot instantiate abstract class 'Shape' (missing: Area)
```

---

## Runtime model

### TypeInfo

One read-only record per polymorphic class, emitted as MIR data:

As built in 2a (prelude classes, so `t.Name` works on the pointer):

```c
class FieldInfo { const char *Name; TypeInfo *Type; unsigned long Offset; };
class TypeInfo {
    const char *Name;  unsigned long Size;  int Kind;   /* TypeKind_* */
    TypeInfo   *Elem;                        /* pointee / array element */
    FieldInfo  *Fields;  int NFields;        /* layout order, data members only */
    TypeInfo   *Base;                        /* NULL until Stage 3 */
    FieldInfo  *Field (const char *name);
};
```

Stage 3 adds `dtor`, `vtable` and `itables` (interface, itable) pairs;
`[[reflect]]` adds method tables.

The object header points at it. Dispatch reads the vtable from it,
`is` / `as` walk `base`, and reflection reads the field and method tables.

### Layout and dispatch

```c
struct Shape  { const TypeInfo *__type; String name; };
struct Circle { struct Shape __base; double r; };

static void *Circle_vtable[] = { Circle_dtor, Circle_Area, Shape_Describe };

/* s.Describe ()  → */
((String (*)(Shape *)) s->__type->vtable[2]) (s);
```

An override reuses its base's slot index. Slot 0 is the destructor.

### Construction and destruction

- `new` already `malloc`s and zero-fills before the constructor runs.
  The header is set to the **final** type before any constructor body
  runs (C#'s rule), so a virtual call inside a base constructor reaches
  the override and sees zeroed fields rather than garbage.
- Constructors chain base-first; destructors run derived-first, and
  `delete` through a base pointer goes through the vtable. After the
  destructors, `delete` destroys the by-value class fields (their
  destructors, then their Strings). A class with no constructor has an
  implicit `C ()`, so `C c = C ();` always works.
- Ownership stays as it is: unique owners, `owned`, `defer`, and the
  ownership checker. There is no GC.

### Devirtualization

A program is one compilation unit (JIT and AOT alike), so gen can do
class hierarchy analysis: a virtual call through a pointer to class S is
direct when S and every class derived from S run the same body for that
method (it is never overridden below S, or the override is `sealed`). A
direct call can then be inlined. `-fno-devirt` keeps every virtual call
indirect.

### AOT

TypeInfo, vtables and itables are ordinary data items whose
function-pointer fields are `ref_data` relocations, which `b2obj` /
`b2objmac` already emit (`R_X86_64_64` / `R_AARCH64_ABS64` /
`ARM64_RELOC_UNSIGNED`).

---

## How it touches the existing compiler

| Area | Change |
|---|---|
| `parser.c` | `: Base`, `base (...)`, `virtual` / `override` / `new` / `abstract` / `sealed`, `is` / `as`, `prop`, `[[reflect]]`, `Func<>` / `Event<>` |
| `check.c` | inheritance scope lookup, slot assignment, override checks, abstract checks, the POLYMORPHIC kind, upcast rules |
| `ownership.c` | treat polymorphic pointers like other class pointers; virtual dtor on delete |
| `midopt.c` | devirtualization; don't prune `[[reflect]]` methods or vtable-reachable overrides |
| `gen.c` | header store in ctors, TypeInfo / vtable / itable emission, indirect calls |
| `Any<I>` / `Ref<I>` | shared itables, `Ref<I>` view, direct method slots (done); generate tables in gen, not by reparsing source text (with Stage 3) |
| dict binding / `json (obj)` | move onto field descriptors |
| exceptions | class hierarchy; ids kept as a compatibility layer |
| LSP | completion and hover from the same class model |

---

## Roadmap

Each stage stands on its own and leaves existing programs working.

- [x] **1a. Shared itables inside the existing handle.** `Any<I>*` keeps
      its owning, arena-tracked semantics, but the handle is now
      `{ data, itab }` and points at one static `__itab_<I>_<C>` per
      (interface, class) instead of copying every slot into each object
      (40 → 16 bytes for a 3-method interface). Source-compatible: all
      Any tests produce identical output in JIT, interpreter and AOT.
- [x] **1b. `Ref<I>` view.** A non-owning two-word `{ data, itab }`
      value reusing the 1a itables: no allocation, no arena entry, no
      destructor. `ref<I>(x)` from a `C*`, an `Any<I>*` or `*h`, plus
      implicit conversion for arguments, initializers, assignment,
      `return` and brace-init. By-value `Any<I>` is now a compile error.
      Tests: `sketch/oop-1b-*.cy`, `sketch/oop-anytests.sh`.
- [x] **1c. Direct itable slots.** An itable slot now points straight
      at the class method when its return and parameter types match the
      interface exactly (`R m(C* this, P...)` has the slot's ABI), so a
      call through `Ref<I>` / `Any<I>*` is one indirect call with no
      forwarding thunk (~10% faster dispatch in
      `sketch/oop-1c-dispatch-bench.cy`). Mismatched types (`int area()`
      for `double area()`, `float` for a `double` parameter) keep a
      converting thunk. midopt treats file-scope initializers as
      liveness roots, so a method reachable only through a table is
      kept; vtables will rely on this. Also fixes `any<I>` / `ref<I>`
      over generic classes (`Ref<Counted> c = &list;` used to crash).
      Tables are still produced by the synthesize-and-reparse path;
      moving emission into gen is deferred to Stage 3, where vtables
      need the class model anyway.
      Tests: `sketch/oop-1c-direct-slots.cy`.
- [x] **2a. Static TypeInfo.** `typeinfo<T> ()` returns one static
      `TypeInfo` record per type (classes, structs, unions, enums, basic
      types, pointers, arrays, generic specializations, and `T` inside
      generic bodies), with field descriptors in layout order and
      `Field (name)`. Emitting T also emits every type reachable through
      its fields, once; self-referential types work. Programs that don't
      use it carry no code or data for it.
      Tests: `sketch/oop-2a-typeinfo.cy`.
- [x] **2b. Exceptions as classes.** `throw new E (...)` / `throw p;`,
      `catch (E e)` by TypeInfo (exact type until Stage 3 adds `Base`),
      `catch (Exception e)` sees the thrown object, handler-owned objects
      freed on every exit, rethrow, typed uncaught message. The id form
      is unchanged; built-in exceptions become classes in Stage 3.
      Also fixed: `return <field of a deferred-freed object>` read the
      field after the defers ran.
      Tests: `sketch/oop-2b-exceptions*.cy`.
- [x] **2c. `json (obj)` on field descriptors.** Serializes any class
      or struct value or pointer at runtime from its TypeInfo (one
      generic routine in `include/cyreflect.h`, no per-type code):
      numbers, bools, String / `char*` / `char[N]`, enums, nested values,
      class pointers (cycles and NULL become `null`), arrays, `List` /
      `Set` as arrays, `Map` as objects, `dict` fields. Round-trips
      through the existing `(T) json (text)` binding, which stays
      open-coded in gen: it already handles String ownership, strict /
      lenient modes and collections, and a TypeInfo-driven rewrite would
      add risk without changing behaviour.
      Tests: `sketch/oop-2c-json.cy`.
- [x] **3a. Single inheritance (no virtuals).** `class C : B`, base
      data members as a layout prefix, inherited fields and methods,
      implicit `C*` -> `B*` upcast, `: base (...)` constructor chaining
      (or the implicit zero-argument base constructor), base-first
      constructors / derived-first destructors, `base.M ()`,
      `TypeInfo.Base`, so `catch (B e)` catches a thrown `C`. Errors for
      slicing, implicit downcasts, and missing base constructors.
      Methods dispatch statically by declared type until 3b.
      Tests: `sketch/oop-3a-inherit*.cy`.
- [x] **3b. Virtual methods.** `virtual` / `override` / `abstract` /
      `sealed override` (soft keywords). The first polymorphic class in a
      chain gets a hidden `TypeInfo *__type` header (after any plain-base
      fields); every constructor stores `typeinfo<C>()` right after the
      base constructor call, so a base constructor runs base versions
      (C++ rule, not C#: derived fields are not initialized yet).
      `TypeInfo.VTable[k]` holds the most-derived method for slot k; gen
      calls `obj.M (...)` through it (the receiver is evaluated once),
      `base.M (...)` stays direct. `TypeInfo.Free` (`__vfree_C`) makes
      `delete` through a base pointer run the dynamic type's destructors;
      `virtual ~C ()` alone also makes a class polymorphic. Errors:
      override without a base virtual, hiding a virtual without
      `override`, re-declaring `virtual`, overriding a sealed method,
      overloaded virtuals, signature mismatch, instantiating an abstract
      class (`new`, by value, `C (...)`). `abstract class C` can't be
      instantiated even without abstract methods; `sealed class C` can't
      be derived from (both soft keywords, only before `class`). Not yet:
      generic classes with virtuals. Tests: `sketch/oop-3b-virtual*.cy`,
      `cy-validate/val-067-devirt.cy`.
- [x] **3c. Type tests.** `x is C` / `x as C` (soft keywords, relational
      precedence): upcasts and same-class tests are static (only null
      fails); downcasts on a polymorphic class read the header through
      `TypeInfo.Cast (obj, header_offset)`; unrelated classes and
      downcasts without virtual methods are errors.  `obj.GetType ()`
      returns the header on polymorphic objects, else the static
      `typeinfo<C> ()` (a user-defined `GetType` wins).  New prelude
      methods `TypeInfo.Is (t)` and `TypeInfo.Cast`. `if (x is C v)` /
      `while (x is C v)` binds `C *v` (NULL when the test fails) for the
      statement. For an interface I, `x as I` is a `Ref<I>` (empty, `data ==
      0`, when x isn't one), `x is I` tests it, and `if (x is I v)` binds
      `Ref<I> v`. One helper per (I, static class S) tries every class below
      S that satisfies I, most derived first, with its own static itable;
      no TypeInfo change.
      Tests: `sketch/oop-3c-typetests*.cy`, `cy-validate/val-067-devirt.cy`.
- [x] **3d. Built-in exceptions as classes.** Prelude `Exception`
      (`Message`, `File`, `Line`, `Inner`, virtual `ToString`) and nine
      subclasses; runtime guards raise objects through a per-program
      factory; `throw new E (...)` only (`throw (Id, msg)` and integer
      ids removed, old fields give hint errors); `throw;`; `finally`;
      unreachable-catch error; `catch (Base*)` vs `Derived*` pointer
      compares; `Inner` takes ownership of a handled exception. The
      exception classes cost a program nothing unless it creates one
      (their TypeInfo records are only forward-declared). Deferred:
      `when` filters. Known, pre-existing: at `-O3` (the AOT default) a
      local assigned in a handler just before a throw can be lost when
      read in an outer handler of the same function.
      Tests: `sketch/oop-3d-exceptions*.cy`, `sketch/oop-2b-exceptions*.cy`.
- [x] **4. Storable closures.** `Func<R(A...)>`, `Event<void(...)>`,
      environments as position-independent blocks.
  - [x] **4a. Func values.** `Func<R(A...)>` (a parser-synthesized class
        per signature), from named functions, function pointers,
        non-capturing lambdas (untyped ones take their parameter types
        from the Func), bound methods (`obj.M` / `p->M`, a per-method
        thunk; virtuals dispatch) and `0`; in initializers, assignments,
        arguments, returns, casts and `?:`; as fields, globals and
        `List` / `Map` elements. `f (x)`, `f.Invoke (x)`, `f == 0`; an
        empty call throws `NullException`. Errors: signature mismatch
        (function, method, lambda arity), non-function values, Funcs of
        another signature. Tests: `sketch/oop-4a-func*.cy`.
  - [x] **4b. Capturing lambdas.** A capturing lambda stored in a Func
        becomes a closure: per lambda an environment struct, a function
        reading the captures as locals, and a creator. Scalars, pointers,
        Strings, Funcs and `this` (explicit, or implied by a bare member
        name in a method) are captured; errors for assigning a capture and
        for capturing a destructor-bearing value, an array or a function
        pointer. Lifetimes as above: the arena keeps a returned Func's
        environment; class fields and globals store through
        `__func_store_<sig>`; collections call `__adopt` / `__destroy`.
        Lambdas in method bodies now work (they were rejected before).
        Tests: `sketch/oop-4b-closures*.cy`, `cy-validate/val-064-closures.cy`.
  - [x] **4c. Events.** `Event<void(...)>` (a parser-synthesized class per
        signature, on the Func of the same signature); check rewrites
        `ev += h` / `ev -= h` to `Add` / `Remove` and `ev (x)` to `Fire`.
        Event fields are freed with their object (gen, like Func fields),
        locals by the Event's destructor. Errors: non-void Events,
        assigning / copying, by-value parameters, by-value captures.
        Also fixed on the way, since Funcs are class values: calls returning
        a class by value took a fresh `alloca` per call (stack overflow in
        long loops; now a frame slot), and MIR's inliner did the same for
        by-value struct arguments (`ext/mir/mir.c`).
        Tests: `sketch/oop-4c-events*.cy`, `cy-validate/val-065-events.cy`.
- [ ] **5. Polish.**
  - [x] **5a. Devirtualization.** In gen (`vcall_devirt_target`): a
        virtual call whose slot resolves to the same body in the
        receiver's static class and all its subclasses is a direct call,
        inlinable like any other; `-fno-devirt` turns it off. Also fixed:
        a derived class with an empty body (`class B : A { };`) now
        inherits the virtual slots, so a class below it can override.
        Tests: `sketch/oop-5a-devirt.cy`, `cy-validate/val-067-devirt.cy`.
  - [x] **5b. Properties.** C# syntax, no keyword, no access modifiers
        (see Properties above). Accessors lower to methods `__get_P` /
        `__set_P` (auto-properties get a field `__prop_P`, shown as `P` by
        TypeInfo and `json`), so inheritance, virtual / abstract / sealed,
        interfaces and `Ref<I>` come with them. Fixed on the way: field
        initializers were ignored except in arrays (they now run in every
        constructor); a String field initializer crashed; direct method
        calls were never MIR-inlined. Tests: `sketch/oop-5b-properties.cy`,
        `sketch/oop-5b-properties-errors.cy` (11 errors),
        `cy-validate/val-068-properties.cy`, `cy-bench/bench-oop-properties.cy`.
  - [x] **5c. `[[reflect]]` method tables and `Invoke`.** (See
        Reflection above.) For a `[[reflect]]` class, check emits one
        thunk per method (`__rinv_<C>_<k>`: converts each boxed argument
        to its parameter type, calls the method, converts the result) and
        a `MethodInfo` table on its TypeInfo. Each `Invoke` call is
        rewritten to a helper (`__rcall_...`) that boxes its arguments as
        (TypeInfo, address) pairs and calls the shared runtime
        (`__cy_refl_dispatch` / `__cy_refl_convert`), synthesized once,
        after the prelude, only in programs with a `[[reflect]]` class.
        TypeInfo gained `Methods` / `NMethods` and `Header` (offset of a
        polymorphic object's type header, + 1), used for downcasts and
        the object check. The prelude gained `ArgumentException`. Fixed on
        the way: at -O3 (the AOT default) MIR-gen's GVN kept a non-escaping
        local in a register across `_setjmp`, so a `catch` could read a
        stale value; a function that calls setjmp now counts as escaped.
        Tests: `sketch/oop-5c-reflect.cy`, `sketch/oop-5c-reflect-errors.cy`
        (4 errors), `cy-validate/val-071-reflect.cy`.
  - [x] **5d. Generic constraints.** `<T : Base>` / `<T : I>` on generic
        classes, functions and methods (see above). Checked when the
        generic is instantiated, from the type argument nodes: a class
        constraint walks the base chain, an interface constraint checks
        that each of its methods / properties exists by name (one level of
        pointer allowed either way). A failure is one error at the use and
        nothing is expanded. Fixed on the way: generic function inference
        turned every pointer argument into `String` (a `Dog*` gave
        `T = String`) and ignored `T *x` parameters; generic methods only
        inferred from a function-pointer argument. Tests:
        `sketch/oop-5d-constraints.cy`, `sketch/oop-5d-constraints-errors.cy`
        (9 errors), `cy-validate/val-070-generic-constraints.cy`.
- [x] **6. Class values are values** (SHORTCOMINGS gotcha 10; the rules
      are in README.md, "Copying class values").
  - [x] **6a. Copy, destroy, move-only.** Check inserts `__copy (x)` (gen:
        bytes into a frame slot, then owned copies of Strings, Func
        environments and class fields) wherever a class value is taken from
        an lvalue: initialization, assignment, returning a non-local, a
        borrowed parameter the function changes (its copy is made on
        entry). A class with a destructor (unless `[[copyable_no_release]]`),
        a `List` / `Map` / `Set`, or an `Event` (or such a field) is
        move-only: copying it, or passing it by value without `move`, is an
        error naming the reason. Every stack class value gets a
        `__destroy (x)` defer (destructor, then owned fields, then class
        fields); assignment destroys the old value; returning a local is a
        `move`; a call result nobody keeps is destroyed at the end of its
        statement (a drop flag per site covers `?:`). Collections use the
        same intrinsics: `__adopt` deep-copies the element just stored,
        `__destroy` frees what it owns. `ListView` lost its empty destructor
        so it stays copyable. Tests: `sketch/oop-values.cy` (heap flat over
        100,000 rounds), `sketch/oop-values-errors.cy` (5 errors),
        `cy-validate/val-073-value-semantics.cy`.
  - [x] **6b. Last-use moves.** A pass right after check
        (`src/values.c`) walks each function over its class-value locals
        and by-value parameters: a forward "maybe moved" analysis reports
        a read after `move x` (also a `move` that runs again on a loop's
        next pass), and a backward liveness analysis marks each
        `__copy (x)` whose x is dead afterwards and appears once in the
        statement, so gen moves the bytes instead. Loops iterate whole
        passes to a fixpoint. Everything moved out of gets a drop flag in
        gen (cleared by the move, set again by assignment) that guards its
        scope-exit destroy. Functions with goto / labels / try, and
        templates, are left alone. Tests: `sketch/oop-moves-errors.cy`
        (5 errors), `cy-validate/val-074-last-use-moves.cy`.
  - [x] **6c. `-Wcopy`.** After the last-use analysis, `src/values.c`
        warns at each `__copy` that is still a copy, naming the value,
        what a copy of it duplicates (Strings and closures, through
        by-value class fields) and why it stays a copy: read again
        later, address taken or used in a defer / lambda, a function
        with goto / labels / try, a for-in variable, a global or
        static, a field or element, a `?:`, or a `(T) { ... }`
        literal; and at each borrowed parameter copied on entry, with
        the reason check recorded (`param_copy_why`: assigned, address
        taken, method called, moved). Off by default; it changes no
        code. Tests: `sketch/oop-wcopy.cy` (12 warnings, one per
        reason), `cy-validate/val-075-wcopy.cy` (built with `-Wcopy`;
        every reported copy adds a String reference, every silent one
        moved).
  - [x] **6d. Strings are reference counted.** Every String has an
        8-byte header `{magic, count}` before its bytes
        (`include/cstring.h`); counts are atomic. A class field, a
        global, a collection slot, an arena entry and a collection read
        (`__share` in list.h / map.h / set.h, and gen's open-coded
        `Get` / `KeyAt` / `ValAt`) each hold one reference, so copying a
        class value shares its Strings instead of copying the bytes, and a
        String read from a collection outlives a later `RemoveAt` /
        overwrite / `delete`. Nothing ever looks for a header: check marks
        a string literal that becomes a String (`str_headed_p`) and gen
        emits it as static data with an immortal count; any other
        `char *` or `char` array that becomes a String goes through
        `__str_from` (a copy), at an argument, a return, an initializer, an
        assignment, a cast, a `?:` arm and a Map key; a dict read is a
        copy; closure and Event environments are headed blocks.
        `detach` keeps the same String and takes it off the arena;
        `String.attach (p)` adopts a malloc'd `char *` in place. A
        `-DC2M_STR_CHECK` build of the compiler verifies the magic on
        every use. Mark-and-sweep was prototyped and measured against it
        (`sketch/bench-str/RESULTS.md`): refcounting won on threads
        (shared Strings), class value copies and memory. Tests:
        `cy-validate/val-076-string-refcount.cy`, the val-074 / val-075
        count checks, `sketch/bench-str/` (benchmarks, thread, exception
        and 3M-request soak tests).

---

## Open questions

- Should stack-constructed polymorphic objects be allowed (`Circle c =
  Circle (2);` with no upcast to a base value)? They're sound as long as
  nothing copies them as the base; the alternative is pointer-only.
- Should the `new` modifier for hiding exist at all, or should hiding a
  virtual simply be an error?
- Are interface default methods (C# 8 style) worth having?
- Should `Ref<I>` accept `NULL` / `0` as an empty view, and should calling
  through an empty view throw `NullException` rather than fault?
