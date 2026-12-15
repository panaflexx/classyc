# 11 Reflection and JSON

Snippet: [`reflection-json.cy`](snippets/reflection-json.cy).

## TypeInfo

```c
TypeInfo *t = typeinfo<Account>();      // any type, static
TypeInfo *d = obj.GetType();            // a polymorphic object's dynamic type
t.Name;  t.NFields;  t.Fields[i].Name;  t.Fields[i].Type.Name;  t.Fields[i].Offset;
t.Field("Cents");   t.Is(typeinfo<Base>());
```

Field tables exist for every class. Auto-properties show under their
property name. (`typeof<T>()` is different: it returns the type's *name* as
a string.)

## [[reflect]]: methods and Invoke

```c
[[reflect]]
class Account { ... void Deposit(long c) { ... } String Greet(String who) { ... } };

for (int i = 0; i < t.NMethods; i++) t.Methods[i].Name ...   // Name, NParams, Params,
                                                             // Return, DeclaringType, Static
t.Method("Deposit").Invoke(a, 50);                           // looks in t, then its bases
String g = (String) t.Method("Greet").Invoke(a, "bob");      // the cast picks the result type
```

Arguments go with their static types and are converted at run time
(integers widen, numbers to floating, `char *` to String, a pointer to a
base, or to a derived class when the object really is one). A mismatch
throws `ArgumentException` with a precise message:

```
Account.Deposit: argument 1 is String, expected long
```

A null object throws `NullException`. Structs, unions and class values by
value, arrays and `long double` can't cross `Invoke` (compile error).
Constructors, destructors and property accessors aren't listed. Only
`[[reflect]]` classes have method tables, because the table keeps methods
alive that the optimizer would otherwise drop.

## json()

```c
String js = json(p);                                   // any class: {"X":1,"Y":2,"Label":"..."}
Point q = (Point) json("{\"X\": 7, \"Y\": 8, \"Label\": \"parsed\"}");   // bind onto a type
```

Binding fills fields by name, including Strings, nested class values and
`List<T> *` fields. **A `Map<K, V> *` field makes the bind a compile
error**: "dict->collection bind: '__generic_Map_String_int' has no Add(T)
method". (`SHORTCOMINGS.md` gotcha 8 still says such fields are silently
left empty; that is out of date.)

## dict

A dynamic JSON value:

```c
dict cfg = { "host": "localhost", "port": 8080, "tags": ["a", "b"] };
defer delete cfg;            // see Lifetime below
cfg["debug"] = 1;
cfg.host                     // a dict; cast leaves to read them
(char *) cfg.host            // "localhost"
(int) cfg.port               // 8080
"host" in cfg                // 1
cfg.Length()                 // number of keys (arrays: element count; alias: Count())
cfg.Type()                   // DictType tag (include "dict_types.h")
cfg.Json()                   // serialize to String (same as json(cfg))
json(cfg)                    // {"host":"localhost","port":8080,"tags":["a","b"],"debug":1}
dict d = json(text);         // parse
for (auto k in d) ...        // keys
```

`json(text)` gives a null dict (`d == 0`) when the text isn't valid JSON or
nests arrays/objects more than 512 deep. The reason isn't reported.

### Lifetime

A dict is freed by hand. The one that a brace literal, `json(text)` or
`new dict(N)` made is yours: `defer delete d;`. The ownership analyzer
warns when such a local is never deleted, returned or stored, and a use
after `delete d` is an error ([12](12-memory.md)).

```c
dict cfg = { "host": "localhost" };
defer delete cfg;
dict tags = cfg.tags;        // a view into cfg: never delete it
dict same = cfg;             // the same tree, not a copy
cfg["backup"] = other;       // stores a copy of other
```

A view (`cfg.tags`) dangles once `cfg` is deleted or `cfg["tags"]` is
overwritten. The analyzer reports a use after either as use-after-free,
and `delete tags;` as an error (`cfg` releases it). It can't follow a
replacement on only some paths, a non-constant key (`cfg[k] = x`), or a
view of a dict parameter or field.

Pitfalls (`SHORTCOMINGS.md` gotchas 3, 4, 6):

- Casting a *numeric* (or other non-string) leaf to `char *` throws
  `TypeException: dict value is not a string` (under default `-fexceptions`);
  use `(int)` / `(double)` for numbers, or `json()` to serialize any leaf.
- Don't `#include "dict.h"` (it is the runtime's internal header and
  refuses to compile in user code).
- `[a, b]` array literals work in an initializer, not in an assignment
  (`d.tags = ["x"];` is a syntax error).
