# 04 Collections

`List<T>`, `Map<K, V>` and `Set<T>` are generic classes in
`include/list.h`, `map.h` and `set.h`. Include the header you use.

Snippet: [`collections.cy`](snippets/collections.cy).

## Values or pointers

```c
auto nums = List<int>();              // a value: freed at the end of the scope
List<Ship*> *ptrs = new List<Ship*>();  // a pointer: delete it
```

A collection value is **move-only**: `auto ys = xs;` is an error; use
`move xs`, or bind a by-value return (`auto evens = nums.Where(...)`).
`List<Shape*>` works directly; the `typedef Shape *ShapeP;` in older
examples isn't needed.

## Elements that are pointers: `owned`

Whether a collection owns the objects its pointers point to is part of its
type:

```c
List<owned Shape*> *scene = new List<owned Shape*>();   // deletes its Shapes
Set<owned Item*> s;                                     // the same for a Set
Map<String, owned Term*> inv;                           // owns the values
Map<owned Key*, int> byKey;                             // owns the keys
List<Shape*> *view;                                     // owns nothing: a view
```

An owning collection deletes an element when it is removed (`RemoveAt`,
`Remove`, `Clear`, a `Set` that replaces it) and every element when the
collection itself goes. Its `Add` / `Insert` / `Set` take ownership, so a
named object is handed over with `move` ([12](12-memory.md)):

```c
scene.Add(new Rect("floor", 0, 9, 40, 2));   // a new object: nothing to write
Group *house = new Group("house");
scene.Add(move house);                       // `house` stays readable, not deletable
Shape *s = scene.TakeAt(0);                  // taken out: yours to delete
```

`List<owned T*>*` converts to `List<T*>*`, so a function that only reads
the elements takes the plain type. The conversion is a read-only view:
trying to add, remove, clear, or otherwise mutate the owning collection
through it throws `InvalidOperationException`. Filter, Slice, Copy and the
other views of an owning list are plain (non-owning) lists over the same
objects.

`Concat`, `AddRange`, and `InsertRange` on an owning list move elements out
of an owning source and leave that source empty. A non-owning source and an
owning list appended to itself are rejected with `InvalidOperationException`.
`Map.Merge` follows the same rule when the destination owns pointer keys or
values: source and destination ownership must match, the entries move, and
the source is left empty. Non-owning maps copy entries as before.

The analyzer warns when a `new` object goes into a collection that doesn't
own it ("this `new` object is lent to a method that doesn't take
ownership"), and about a local pointer collection that holds new objects
without owning them.

`.Owns()` / `.OwnsValues()` / `.OwnsKeys()`, the older run-time switch, still
work but are deprecated (a warning): calls can't see ownership that is
turned on at run time.

Strings and class values in a collection are always owned by it: storing
copies (a String adds a reference), removing or deleting releases.

## List

Pipelines return new by-value lists:

```c
auto evens   = nums.Where((int x) => x % 2 == 0);
auto doubled = evens.Map((int x) => x * 2);            // T -> T
auto two     = nums.Take(2);
auto labels  = two.Select<String>((int x) => f"n{x}"); // T -> U
int  four    = nums.Find((int x) => x == 4);          // a miss gives 0 for scalars
nums.Any((int x) => x > 5);   nums.All((int x) => x > 0);
nums.ForEach((int x) => { *ps += x; });   // captures are copies: write through a pointer
desc.Sort((int a, int b) => b - a);
```

Two things to know:

- **`Map` keeps the element type.** A lambda whose body has another type
  converts to it, as a C function's return does: `(int x) => x * 0.5` on a
  `List<int>` gives `int`s (1 2 3 for 2 4 6). Use `Select<U>` to change the
  element type. Passing a named function of another return type
  (`double half (int)`) is a warning ("incompatible argument type").
- `Select<U>` works on a temporary too: `xs.Take(2).Select<String>(...)`.

The full method set (`include/list.h`): `Add AddRange Insert InsertRange
Remove RemoveAt Pop Clear Get GetMut GetOr TryGet Set First FirstOr Last
LastOr Find FindOr FindIndex IndexOf LastIndexOf Contains Count IsEmpty
Where Filter Map Select<U> SelectString CountWhere Any All ForEach
Take Skip Slice Range Repeat Concat Plus Distinct Reverse Sort GroupBy
Copy CopyTo ToArray ToList ToDict ToDictBy ToJson ToJsonArray FromJson
View Capacity EnsureCapacity TrimExcess`, plus `Join(sep)` on
`List<String>`.

### Indexing

`list[i]` is an lvalue: `fleet[0].Boost(5)` and `l[0].Age = 99` change the
element. `Get(i)` returns a copy. A bad index throws
`OutOfBoundsException`.

`for (P p in list)` gives **copies** of class elements, and assigning to
`p` changes only the copy, with no warning
(see [known issues](known-issues.md)).

## Map

```c
auto ages = Map<String, int>();
ages["Ada"] = 36;
ages["Ada"] = ages["Ada"] + 1;
ages.GetOr("Bob", -1)            // -1
ages.ContainsKey("Alan")
ages.Get("Bob")                  // throws KeyException: "missing key in Map"
for (auto k, v in ages) ...      // insertion order
```

String keys hash and compare by content. Each Map and Set hashes with
its own random key (SipHash-1-3, `include/cy_hash.h`), so nobody can
prepare keys that all collide, even for a table filled from network
input. Order is insertion order, and
`Remove` keeps it: later entries stay in place, and `KeyAt(i)` / `ValAt(i)`
count only live entries. Removing during a `for-in` over the same Map or
Set is not supported: collect the keys first. Also: `TryAdd AddOrUpdate
GetOrAdd TryGet Remove Contains ContainsValue Keys Values KeyAt ValAt
Where WhereKeys WhereValues SelectKeys<G> SelectValues<W> GroupBy<G> Merge
Copy ToDict ToJson`.

## Set

```c
auto tags = Set<String>();
tags.Add("c"); tags.Add((String) "c" + ""); tags.Add("rust");
tags.Count()            // 2: by content
for (String t in tags)  // insertion order
```

Also: `Union Intersect Difference IsSubsetOf Equals Filter Remove First
Last`.

## dict and JSON

`dict` is the dynamic, JSON-shaped value; see
[11 Reflection and JSON](11-reflection-json.md). `List<T>` converts both
ways with `ToJson` / `FromJson`.
