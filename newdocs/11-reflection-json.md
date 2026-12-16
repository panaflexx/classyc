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
cfg["debug"] = 1;            // freed automatically: see Lifetime below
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

A dict is reference counted, with Python's semantics: there is nothing to
free. The scope that makes or reads a dict holds a reference, and so does
every dict slot, field, global and collection element that stores it; the
tree is freed when the last one goes ([12](12-memory.md)).

```c
dict cfg = { "host": "localhost", "tags": ["a", "b"] };
dict tags = cfg.tags;        // another reference to the array, not a copy
dict same = cfg;             // the same tree, not a copy
cfg.tags = 5;                // tags still holds the old array
cfg["backup"] = other;       // stores a copy of other
delete cfg;                  // optional: unbinds cfg; same still holds the tree
```

`delete d;` frees the tree early when nothing else holds it;
`delete d.key;` removes a key. Reassigning a variable releases its old
tree, so `d = json(next);` in a loop stays bounded.

Pitfalls (`SHORTCOMINGS.md` gotchas 3, 4, 6):

- Casting a *numeric* (or other non-string) leaf to `char *` throws
  `TypeException: dict value is not a string` (under default `-fexceptions`);
  use `(int)` / `(double)` for numbers, or `json()` to serialize any leaf.
- Don't `#include "dict.h"` (it is the runtime's internal header and
  refuses to compile in user code).
- `[a, b]` array literals work in an initializer, not in an assignment
  (`d.tags = ["x"];` is a syntax error).
