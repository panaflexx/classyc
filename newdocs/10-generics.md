# 10 Generics

Generics are templates: each use with new type arguments makes a
specialized copy (monomorphization). Snippets:
[`generics.cy`](snippets/generics.cy),
[`generics-errors.cy`](snippets/generics-errors.cy).

```c
T Max<T>(T a, T b) { return a > b ? a : b; }            // Max(3, 9), Max(2.5, 1.5)

class Pair<K, V> {
    K Key; V Val;
    Pair(K k, V v) { Key = k; Val = v; }
};
Pair<String, int> p = Pair<String, int>("answer", 42);

int Total<T>(List<T> *xs) { ... }                       // T inferred from List<T>
class Calc { static T Pick<T>(T a, T b, int first) { ... } };   // generic methods
```

Type arguments are inferred from the arguments, including `T *x`
parameters and `List<T>` arguments.

## Constraints

```c
class Cage<T : Animal> { T *Inside; ... }               // T derives from Animal
T *Bigger<T : Sized>(T *a, T *b) { ... }                // T has Sized's members
```

A class constraint walks the base chain; an interface constraint checks that
each method / property exists by name (one level of pointer either way:
`Cage<Dog>` and `Cage<Dog*>` both qualify). A failure is one error at the
use, and nothing is expanded:

```
class Cage<T : Animal>: Rock does not derive from Animal
function Measure<T : Sized>: Rock has no method Size (needed by Sized)
```

The body is still checked per instantiation, so a constraint documents and
enforces the contract but doesn't limit what the body may call; an error
inside a template's body can still show up at expansion.

## Limits

- A class whose name is a single letter that generics use as a parameter
  (`T`, `U`, `K`, `V`, `G`) can't be a type argument.
- Error messages about collections may name the internal specialization
  (`__generic_List_int`).
