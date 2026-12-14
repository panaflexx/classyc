# 02 Language basics

ClassyC accepts C (C11 with common GNU extensions, through MIR's c2m) and
adds the features below. Every C program that c2m accepts is meant to keep
working; most new words are *soft* keywords that only mean something in
their new position (`defer`, `in`, `is`, `as`, `move`, `owned`, `new`,
`interface`, `impl`, `Ref`, `any`, `bool`, ...).

Full example: [`snippets/language-extras.cy`](snippets/language-extras.cy).

## Members use `.`

On a class pointer, `p.X` and `p->X` both work. The newer code uses `.`
everywhere.

## Naming convention

ClassyC uses **Option 1** (C#-style dot calls, C-style free functions):

- **Types and everything after `.` are `PascalCase`**: classes, interfaces,
  enums, fields, properties, and every method on classes and built-in types
  (`e.Message`, `xs.Count()`, `xs.Owns()`, `s.Trim()`, `s.StartsWith()`,
  `d.Length()`, `d.Type()`, `File.ReadText()`, `db.Query()`, `ch.Send()`).
- **Free C functions and language operators stay lowercase**: `printf`,
  `strlen`, `json()`, `nameof()`, `typeof()`, `typeinfo()`, and the
  pseudo-operator `f.nameof()`.

## auto, for-in

```c
auto words = "a b c";                     // type from the initializer
String names[3] = { "ann", "bob", "cy" };
for (String n in names) printf("%s ", n);  // C arrays of known length
for (int x in list) ...                    // List / Set
for (auto k, v in map) ...                 // Map: key and value
```

## defer

`defer stmt;` runs `stmt` when the enclosing block exits — normal exit,
`return`, `break`, `continue` — last registered first. A *throw* runs it
too, except in a function that contains a `goto` ([08](08-exceptions.md)).

```c
{
    defer printf("deferred 1\n");
    defer printf("deferred 2\n");
    printf("body\n");
}                       // body, deferred 2, deferred 1
```

## ?. and ??

```c
sp?.Eng?.Boost()          // 0 / null as soon as a link is null
sp?.Name ?? "unnamed"     // a ?? b: a unless it is 0 / null
int p = none?.Eng?.Power ?? -1;
```

`??` evaluates its left side once and its right side only when needed.

The receiver is evaluated once: `pick(sp)?.Eng?.Power` calls `pick` one
time. `?.` works on a `String` too: `s?.Length()` is 0 for a null String.

## Default parameter values

Functions, methods, constructors, static methods, and generic methods may give
trailing parameters default values (`= expr`), evaluated at each call site when
the argument is omitted ([`defaults.cy`](snippets/defaults.cy)):

```c
String url(String host = "127.0.0.1", int port = 8080, bool tls = false);

url();                          // "http://127.0.0.1:8080"
url("api.io", 443, true);       // "https://api.io:443"
Endpoint ep;                    // runs all-defaulted constructor automatically
Endpoint *p = new Endpoint(port = 9000);   // named arg fills earlier defaults
```

Once a parameter has a default, every following parameter must also have one.
Exact-arity overloads are preferred over defaulted ones, and virtual calls use
the static type's declared defaults: with `Base::Size(int n = 1)` overridden as
`Big::Size(int n = 100)`, `Size()` passes 100 through a `Big *` and 1 through a
`Base *`.

**Named arguments work only in `new` constructor calls** (`new T(port = 9000)`).
In a value constructor call (`T(port = 9000)`) or a function or method call, `port = 9000` is an ordinary C
assignment expression: with no local `port` it is an "undeclared identifier"
error ([`defaults-errors.cy`](snippets/defaults-errors.cy)), and with a local
`port` in scope it assigns that local and passes the value *positionally*.
The compiler warns when the assigned name is a parameter of the callee
([known issues](known-issues.md)).

## bool and null

`bool`, `true`, `false`, and `null` are built in (no `<stdbool.h>` or
`<stddef.h>` needed). `true`/`false` are soft `bool` constants and `null` is a
soft `(void *) 0` constant, so existing C code that shadows those names or
includes `<stdbool.h>` continues to work.

## Nullable value types (`T?`)

Append `?` to a value type (`int?`, `double?`, `bool?`, `Vec3f?`, `Point?`)
to represent an optional value that is either null or holds a `T`.
`String?` is `String`
([`nullable.cy`](snippets/nullable.cy)).

```c
int? empty;                       // defaults to null (HasValue == false)
int? z = 0;                       // non-null zero (HasValue == true, Value == 0)
int? n = NULL;                    // null: NULL and null make a null T?, 0 doesn't
int? x = 42;                      // implicit wrap from T (or null / NULL)

if (x.HasValue) printf("%d\n", x.Value); // .Value throws NullException when null
int a = empty.GetValueOrDefault(-1);     // -1 (0-arg form returns zeroed T)
int b = empty ?? 99;                     // 99 (RHS evaluated lazily)
int? c = empty ?? x ?? 0;                // chains T? ?? T? ?? T
bool eq = (x == 42 && empty == null);    // == and != against null, T, or T?
int raw = (int) x;                       // unwrap cast (throws NullException if null)

Point? pt = Point(3, 4);
int px = pt?.X ?? -1;                    // ?. safe navigation on T?
String s = f"{empty}, {x}, {pt}";        // "null, 42, (3, 4)"
```

Testing a `T?` directly (`if (opt)`) is a compile error: use `HasValue`.
`String?` is `String`. A null pointer means no value: `HasValue` is false,
`Value` throws `NullException`, and `??` takes the other side. A real `""`
is a value, so `HasValue` is true. Text comparison still treats that null
as `""`, and an f-string of it is empty text:

```c
String missing = null;          // HasValue is 0, missing == ""
String blank = "";              // HasValue is 1, Value is ""
String shown = missing ?? "none";
```

`T?` works in parameters, return types, struct/class fields, and generic
collections (`List<int?>`, `Map<String, Vec3f?>`). Lenient dict bind casts
keep the `(T)? d` syntax (question mark after the closing parenthesis) so they
stay unambiguous from `(T?) expr`.

## Vectors (`vec<T, N>`)

Fixed-length math vectors (`N` in `2..16`, arithmetic scalar `T`) are built
into the compiler with exact packed C struct layout (`sizeof(vec<float, 3>) == 12`,
ABI-compatible with C graphics libraries) ([`vectors.cy`](snippets/vectors.cy)):

```c
typedef vec<float, 3> Vec3f;
typedef vec<int, 3>   Vec3i;

Vec3f a = Vec3f(1.0f, 2.0f, 3.0f);
Vec3f b = Vec3f(4.0f, 5.0f, 6.0f);
auto c = (a + b) * 0.5f;              // element-wise ops + scalar broadcast
auto d = 2.0 * a - b;                 // scalar on either side
c += Vec3f(1.0f);                     // splat + compound assignment
c.y = 10.0f;                          // .x/.y/.z/.w and .r/.g/.b/.a lvalues
auto xy = c.xy;                       // read-only swizzles (.xy, .rgb, .zyx)
auto f  = (Vec3f) Vec3i(1, 2, 3);     // explicit lane-wise cast (or Vec3f(iv))
float dp = a.Dot(b);                  // Dot, Cross (3D), Length, Normalize, Min, Max, Clamp, Lerp
```

Indexing (`v[i]`) is bounds-checked, and integer division by a zero lane
throws `ArithmeticException`.

`include/vec.h` adds standard aliases (`Vec2f`..`Vec4f`, `Vec2d`..`Vec4d`,
`Vec2i`..`Vec4i`, `Vec4u8`), `Color`/`Colors`, and column-major `Mat4f`
([14](14-libraries.md)).

## Enums by name, nameof, typeof

```c
enum Faction { nova, drift, ember };
Faction f = drift;              // no `enum` needed
f.nameof()                      // "drift" — the enumerator's spelling at run time
nameof<Faction>()               // "Faction"
typeof<Ship *>()                // "Ship*" — typeof<T>() is a *string*
nameof(s)                       // "s"
```

Each is a `String`, so `f.nameof() == "drift"` compares the text.

## f-strings

`f"..."` interpolates any expression in braces and is a `String`; `{{` and
`}}` are literal braces. A **format spec** after a colon is a basic printf
spec: flags (`-+ #0`), width, `.precision`, then a conversion letter
([`fstring-format.cy`](snippets/fstring-format.cy)):

```c
f"{n:04d}"   f"{mask:x}"   f"{pi:.2f}"   f"{name:-6s}"   f"{'Q':c}"
```

| conversion | argument converts to |
|---|---|
| `d` `i` | `long long` (any integer: no `l` / `ll` needed) |
| `u` `x` `X` `o` | `unsigned long long` |
| `e` `E` `f` `F` `g` `G` | `double` |
| `c` | `int` |
| `s` | `String` (a `char *` is fine; an integer is an error) |

The conversion letter is required: `{n:5}` and `{x:.2}` are errors, as is
an argument of the wrong kind (`{n:s}`, `{s:d}`). A `:` that belongs to a
`?:` inside the braces isn't a spec. `#define` macros in scope (including
standard macros like `atomic_load(&n)`) expand inside `{...}` braces, while
literal text outside braces is untouched; a macro definition like
`#define F(x) f"{x}"` still sees the f-string as one token and does not
substitute parameter `x`. See [03](03-strings.md).

## Lambdas

`(int x) => x * 2`, `x => x * 2` (types from the context), `() => { ... }`.
Passed to collection methods they are open-coded; stored, they become
`Func` values ([09](09-funcs-events.md)). A lambda captures copies of the
locals it uses, and assigning to a captured local is an error.

## dict

`dict` is a dynamic JSON-like value: `dict cfg = { "host": "x", "port": 80
};`, `cfg.host`, `cfg["port"]`, `"host" in cfg`. See
[11](11-reflection-json.md).
