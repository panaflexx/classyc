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

Members of classes are PascalCase (`e.Message`, `xs.Count()`,
`t.Fields`); C-side names stay lowercase. The bundled library is not fully
consistent yet: `String` methods (`split`, `find`, `trim`), `owns()`,
`json()`, and `File` / `Chan` / `Sqlite` methods are lowercase
([known issues](known-issues.md)).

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
time. `?.` works on a `String` too: `s?.length()` is 0 for a null String.

## bool

`bool` is built in; `true` and `false` need `#include <stdbool.h>` (without
it: "undeclared identifier true").

## Enums by name, nameof, typeof

```c
enum Faction { nova, drift, ember };
Faction f = drift;              // no `enum` needed
f.nameof()                      // "drift" — the enumerator's spelling at run time
nameof<Faction>()               // "Faction"
typeof<Ship *>()                // "Ship*" — typeof<T>() is a *string*
nameof(s)                       // "s"
```

## f-strings

`f"..."` interpolates any expression in braces and is a `String`; `{{` and
`}}` are literal braces. There are **no format specifiers**: `{pi:.2f}` is
a syntax error (and the lexer prints a stray fragment such as `04d:d:`
before the message). Use `printf` for formatting. See [03](03-strings.md).

## Lambdas

`(int x) => x * 2`, `x => x * 2` (types from the context), `() => { ... }`.
Passed to collection methods they are open-coded; stored, they become
`Func` values ([09](09-funcs-events.md)). A lambda captures copies of the
locals it uses, and assigning to a captured local is an error.

## dict

`dict` is a dynamic JSON-like value: `dict cfg = { "host": "x", "port": 80
};`, `cfg.host`, `cfg["port"]`, `"host" in cfg`. See
[11](11-reflection-json.md).
