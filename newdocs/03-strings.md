# 03 Strings

`String` is a built-in type: an immutable, reference-counted, UTF-8,
NUL-terminated string. In memory a String *is* a `char *` to its bytes,
with an 8-byte header `{magic, count}` just before them, so it passes to
any C function that reads a `const char *`, and **`printf("%s", s)` works
without a cast**. (Older examples write `(char *) s` everywhere; that is
habit, not a requirement.)

Snippets: [`strings-basics.cy`](snippets/strings-basics.cy),
[`strings-pitfalls.cy`](snippets/strings-pitfalls.cy),
[`strings-memory.cy`](snippets/strings-memory.cy).

## Making Strings

```c
String a = "literal";                 // static data, never counted or freed
String b = buf;                       // a char * / char[] becomes a String by a copy
String c = name + ": " + 128 + ", ratio " + 0.5;   // "rows: 128, ratio 0.5"
String d = f"{a} + {b} = {a + b}";    // f-string: any expression in braces
String e = f"{ratio:.2f} {n:04d}";    // with a printf spec (02-language.md)
String f = f"{tags.Join(", ")} via {tls ? "https" : "http"}";   // quotes nest in braces
```

`+` concatenates when **one operand is a String** (a `String` variable or
a `(String)` cast); the other may be a String, a literal, a `char *`, a
number, a class value/pointer with `ToString()`, or a nullable `T?`.
`s += x` is `s = s + x`, on a variable, field, property or element.
`(String) x` gives the same text as `"" + x` for a number, a class with
`ToString()` or a `T?` (`(String) 42` is `"42"`); `(String) 0` is the null
String, and a cast of a pointer or class without `ToString()` is an error.

### Automatic `.ToString()` in f-strings and `+`

([`tostring.cy`](snippets/tostring.cy))

Any class (value or pointer) that defines a zero-argument `String ToString()`
(or `char * ToString()`) formats automatically inside `f"{obj}"`,
`f"{obj:-12s}"`, and `str + obj` — including virtual overrides and inherited
`ToString()` methods. Null class pointers and null `T?` values format as
`"null"`, and receiver expressions are evaluated once. Built-in `vec<T, N>`
vectors and `Mat4f` provide `ToString()` automatically. Interpolating a class
without `ToString()` is a compile-time error.

```c
class Point {
    int X, Y;
    Point(int x, int y) { X = x; Y = y; }
    String ToString() { return f"({X}, {Y})"; }
};

Point p = Point(3, 4);
Point *np = null;
String s = f"p={p}, np={np}, pad={p:-8s}";   // "p=(3, 4), np=null, pad=(3, 4)  "
```

## Methods

These are the built-in methods (`include/string_builtins.h`):

| | |
|---|---|
| `Length()` | code points, not bytes (`"Schöne"` is 6; `strlen` gives bytes) |
| `Empty()` | 1 when the length is 0 |
| `IndexOf(s)` | code-point index of the first match, or `-1`. C++ `find` and Python `find` are this method |
| `LastIndexOf(s)` | code-point index of the last match, or `-1`. An empty needle matches at `Length()` |
| `Contains(s)`, `StartsWith(s)`, `EndsWith(s)` | 0 / 1. `Contains(s)` is `IndexOf(s) >= 0`. An empty needle is present |
| `Equals(s)` | content equality; a null String counts as `""` |
| `Substr(pos, len)` | a negative `pos` or `len`, or `pos` past the end, throws `OutOfBoundsException`; `pos == Length()` gives `""`; a `len` past the end is clamped |
| `Replace(old, new)` | every occurrence |
| `Replace(pos, len, new)` | positional (code points), pairs with `IndexOf`; returns a new String like the others |
| `Upper()`, `Lower()` | Unicode, one character to one (like C#'s `ToUpperInvariant`): `"grüße".Upper()` is `"GRÜßE"` |
| `Trim()` | strips leading and trailing whitespace (space, `\t \n \v \f \r`); other control bytes, such as an ANSI escape, are kept |
| `Split(sep)` | a new `List<String> *` — `delete` it |
| `Detach()` | see Lifetimes |
| `String.Copy(p, n)` | static: a String from the first `n` bytes of `p` |
| `String.Attach(p)` | static: see Lifetimes |
| `list.Join(sep)` | on a `List<String>` |

```c
String s = "Schöne Grüße";
int i = s.IndexOf("ü");              // 9, or -1 when absent
s.Substr(i, 3)                       // "üße"
s.Contains("Grü")                    // 1
s.LastIndexOf("ü")                   // 9
"hello world".IndexOf("world")       // 6
h.Replace(0, 5, "HELLO")             // "HELLO world"
List<String> *parts = "a,b,c".Split(",");
defer delete parts;
parts.Join(" | ")                    // "a | b | c"
```

## Comparing

`==` and `!=` on a `String` compare **text**, the same rule as `Equals()`:
a null String counts as `""`. That includes a String compared with a
string literal.

```c
String x = "abc";
String y = (String) "ab" + "c";
x == y           // 1
x != y           // 0
x == "abc"       // 1
x.Equals(y)      // 1
```

A `switch` on a String compares text the same way. The expression is
evaluated once, and each case label is a string literal (`case "go":`,
or `(String) "go"`). A null String matches `case ""`. Several labels can
share an arm, and execution falls through until a `break`, as in an
integer switch. A variable, a computed String, or a range
(`case "a" ... "z":`) is an error. A `char *` is not a String switch.

```c
switch (y) {             // y is "abc", evaluated once
case "no":
    break;
case "abc":              // taken
    break;
default:
    break;
}
```

`<` `<=` `>` `>=` on a `String` order the **text** by bytes, which for
UTF-8 is code point order (`"Z" < "a"`, `"z" < "é"`); a null String is
`""`, and no locale rules apply.

`s == 0`, `s == NULL`, and `s == (String) 0` are still null tests, not
comparisons with `""`. `char *` compared with `char *` still compares
addresses. A `String` compared with a `char *` variable compares addresses
and warns. `(String) p` compares text. `(char *) s` compares addresses.

`List` / `Set` / `Map` compare String elements by content (`Contains`,
`IndexOf`, keys), same as `==`.

## Lifetimes

You don't free Strings. The rules, all verified in
[`strings-memory.cy`](snippets/strings-memory.cy):

- **Reading** a String into a local (from a field, a global, a collection
  element, a function result) gives the current scope its own reference.
  Overwriting the field, removing the element or deleting the owner later
  doesn't affect the local.
- **Storing** a String in a class field, a global or a collection slot takes
  a reference and releases the old value's.
- A String made in a function is released when the function (or the loop
  iteration) ends, unless it is returned, stored, or detached. A returned
  String passes to the caller.
- Counts are atomic: threads can share Strings ([13](13-concurrency.md)).

```c
Door *d = new Door();
d.State = f"closed{1}";
String was = d.State;
d.State = "open";
delete d;
printf("was %s\n", was);          // was closed1
```

### Leaving and joining the automatic world

| | |
|---|---|
| `s.Detach()` | the same String, no longer released by its scope; release it with `c2m_str_drop(s)` (declare `extern void c2m_str_drop(const char *);`) |
| `String.Attach(p)` | adopt a `malloc`'d `char *` (from `strdup`, a C library). It is `realloc`'d to make room for the header, so **`p` is consumed**: don't use or free it afterwards |
| `strdup((char *) s)` | hand a C function a buffer it will `free` |

**Never `free()` a String** — not one you made, not one you detached. Its
pointer is 8 bytes past the allocation, so `free` aborts with "free():
invalid pointer".

## Pitfalls

From [`strings-pitfalls.cy`](snippets/strings-pitfalls.cy).

1. **`"literal" + int` is pointer arithmetic.** `"rows: " + 3` is `"s: "`;
   `"message " + 42` points past the literal (undefined behaviour). Where
   the result would become a String (`String s = "rows: " + n;`, an
   assignment, a String argument or return) it is a compile error: "string
   literal + number is pointer arithmetic, not a String". Passed to
   `printf("%s", ...)` or a `char *` it is a warning with the same text.
   Write `(String) "rows: " + 3`, `f"rows: {n}"`, or start from a String variable.
2. **`if (s.IndexOf(x))` is still a C condition.** A match at 0 is false
   and a miss (`-1`) is true. Use `Contains`, or store the index and test
   `i < 0`. There is no `String.Find`. `List.Find` still returns the element.
3. **`s == 0` is a null test**, not `s == ""`. A null String and `""` are
   `==` to each other (both empty text) and a null String is `== 0`.
   A `String` compared with a `char *` variable compares addresses and
   warns. Cast to `String` for text, or to `char *` for the addresses.
4. **`Upper` / `Lower` map one character to one:** `"ß".Upper()` stays
   `"ß"` (its uppercase is two letters, `"SS"`), and there are no
   language-specific rules (Turkish dotless `ı`).
5. **A String can't be indexed:** `s[1]` is an error ("subscripted value is
   neither array nor pointer"). `((char *) s)[1]` gives a byte.
6. **f-string format specs need a conversion letter:** `{x:.2f}`, not
   `{x:.2}` ([02](02-language.md)).
