# 14 Libraries

Header-only libraries in `include/`. Snippet:
[`libraries.cy`](snippets/libraries.cy). Methods follow the PascalCase
standard.

## file.h

Files, directories and paths. Every text result is a `String` (nothing to
free); methods that can fail return 0, or -1 with `errno` set. Null paths
fail safely (`EINVAL`) instead of crashing.

```c
File.WriteText(path, "one\ntwo\n");        // static one-liners; null data -> -1, file untouched
File.AppendText(path, "three\n");
String text = File.ReadText(path);         // null when it can't be read
File.Exists(p);  File.IsFile(p);  File.IsDir(p);
File.SizeOf(p);  File.ModTime(p);          // bytes; ns since the epoch (0: missing)
File.Copy(a, b);  File.Rename(a, b);  File.RemoveFile(p);
                                           // Copy refuses self/hardlink copies (EINVAL), keeps mode bits

owned auto f = File.Open(path);            // mode defaults to "r"; always an object: check f.IsOpen / f.Ok()
owned auto g = File.OpenOrThrow(path, "rb"); // throws IOException on failure
String all = f.ReadAll();                  // null on read error / closed handle
String line = f.ReadLine();                // null at the end or on read error; \n / \r\n removed
f.Write(text);  f.WriteLn(text);           // 0, or -1 on error
f.SeekStart(0);  f.SeekEnd(0);             // or f.Seek(off, SEEK_SET / SEEK_CUR / SEEK_END)
f.EachLine(callback, &ctx);                // int callback(char *line, int lineno, void *ctx); return 0 to stop
f.EachChunk(callback, &ctx, 4096);         // int callback(char *chunk, int bytes, void *ctx)

Dir.CreateAll("build/debug");              // mkdir -p
auto names = Dir.Entries("src");           // sorted, without . and .. (empty on error)
Dir.RemoveAll("build");                    // rm -r; links unlinked, not followed; refuses "", ".", "..", "/"
Dir.Current();  Dir.Change(p);             // Current() is null when the cwd can't be determined

Path.Join("src", "main.cy")                // "src/main.cy"
Path.DirName(p)  Path.BaseName(p)  Path.Extension(p)  Path.Stem(p)
Path.ChangeExtension("a/b.cy", "o")       // "a/b.o" (leading dot optional; "" removes)
Path.Normalize("a/./b/../c")               // "a/c" (lexical)
Path.Absolute(p)  Path.Relative(p, base)
Path.Match("src/**/*.cy", "src/x/y.cy")    // ** spans non-hidden dirs; * skips dotfiles
auto hits = Path.Glob(".", "src/**/*.cy"); // sorted paths relative to the base; trailing ** lists all below
```

`examples/classy-file.cy` and `classy-file2.cy` show the API;
`sketch/file/file-api.cy` and `cy-validate/val-101-file.cy` test it.

## toml.h

A TOML 1.0 reader and writer. A document is a tree of `TomlValue`:
tables keep their keys in file order and own their values.

```c
TomlValue *doc = Toml.ParseFile("cyproj.toml");   // throws TomlError (Row, Column)
defer delete doc;
String name = doc.GetString("name", "app");        // dotted paths, with a default
long   opt  = doc.GetInt("compiler.opt", 0);
bool   dbg  = doc.GetBool("profile.debug.debug", false);
auto   libs = doc.GetStrings("link.libs");         // List<String>
TomlValue *t = doc.Get("target");                  // null when absent
t.Count();  t.At(0);  t.Key("name");
for (auto key, v in doc.Get("link").Fields) ...
doc.Put("version", TomlValue.NewString("0.2.0"));
String text = doc.ToToml();                        // write it back
```

Dates and times are kept as text (`TomlDateTime`). A key that itself
contains a dot is reached with `Key(k)` one level at a time.
`sketch/toml/toml-basic.cy` tests it.

## sqlite.h (`-l sqlite3`)

RAII connection, statement, and transaction wrappers; rows come back as
reference-counted `dict`s that bind-cast onto classes:

```c
owned auto db = Sqlite.OpenOrThrow(":memory:");   // throws SqliteError (with .Code)
db.Execute("CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT, active INT)");
db.Execute("INSERT INTO customers VALUES (?, ?, ?)", "isb", 1, "O'Reilly", true);

owned auto rows = db.Query("SELECT * FROM customers WHERE id >= ?", "i", 1);
for (auto r in rows) { Customer c = (Customer) r; ... }   // bind a row to a class

dict one = db.QueryOne("SELECT * FROM customers WHERE id = ?", "i", 1);  // steps once
```

- **Binding:** format chars are `i` (int), `l` (long), `d`/`f` (double), `b`
  (bool), `s` (`String` / `char *`; null → SQL `NULL`), `n` (SQL `NULL`).
  Unknown format chars or a count that doesn't match `?` throw `SqliteError`
  instead of silently shifting arguments or binding `NULL`.  You can also pass
  a `List<dict>` of arguments (`db.Execute(sql, args)`).
- **Prepared statements:** `owned auto st = db.Prepare(sql);` with typed
  `st.Bind(1, ...)` (`int`, `long`, `long long`, `bool`, `double`, `String`,
  `dict`), `BindBlob` / `ColumnBlob`, `Step`, `Execute`, `Query`, `QueryOne`,
  `Reset`, `Close`, `IsOpen`, `LastError`.  Closing `db` uses
  `sqlite3_close_v2`, so live statements finish safely without leaking.
- **Transactions:** `owned auto tx = db.Begin(); ... tx.Commit();` rolls back
  automatically at scope exit or on `throw` unless `Commit()` runs.  The
  destructor never throws.
- **`QueryBuilder<T>`:** fluent `SELECT` whose `Where` values are **always
  bound as `?` parameters** (apostrophes like `"O'Reilly"` and untrusted input
  are safe).  Entities provide `T()` and `void bindRow(dict r)`:

  ```c
  owned auto qb = QueryBuilder<User>.From(db, "Users");   // heap builder for multi-step chains
  qb.Where("Age", ">=", 18).Where("Active", "=", true).OrderBy("Name").Take(10);
  owned auto users = qb.ToList();          // List<owned User*>*
  owned auto first = qb.FirstOrDefault();  // does not stick LIMIT 1 on qb
  int n = qb.Count();
  ```

  For a single expression, `QueryBuilder<User>(db, "Users").Where(...).ToList()`
  works without `From`.  `EntityOps<T>` adds `Save` / `Update` / `Delete` /
  `FromRow` from an entity's column metadata.  See the comment at the top of
  `include/sqlite.h` and `cy-validate/val-100-sqlite.cy`.

## vec.h

Built on the compiler's `vec<T, N>` primitive ([02](02-language.md)):

- **Vector aliases**: `Vec2f`/`Vec3f`/`Vec4f` (`Vec2`/`Vec3`/`Vec4`),
  `Vec2d`/`Vec3d`/`Vec4d`, `Vec2i`/`Vec3i`/`Vec4i`, `Vec2u`/`Vec3u`/`Vec4u`,
  `Vec4u8`. Exact packed C struct layout (`sizeof(Vec3f) == 12`,
  `sizeof(Vec4u8) == 4`).
- **`Color` & `Colors`**: `typedef Vec4f Color` (16-byte RGBA float, compatible
  with `NVGcolor`/OpenGL) plus `Colors.Rgb`, `Colors.Rgba`, `Colors.Rgb8`,
  `Colors.Rgba8`, `Colors.Gray`, `Colors.FromHex`, `Colors.FromHexA`,
  `Colors.Luminance`, `Colors.Contrasting`, `Colors.ToRgba8`, and presets
  (`Black`, `White`, `Red`, `Green`, `Blue`, `Transparent`).
- **`Mat4f`**: Column-major 4x4 float matrix (`float M[4][4]`, 64 bytes) with
  `Identity`, `Zero`, `Scale`, `Translate`, `Rotate`, `Perspective`, `Ortho`,
  `LookAt`, `Mul`, `Transpose`, `Transform`, `TransformPoint`, `TransformDir`,
  `GetCol`/`SetCol`, `GetRow`/`SetRow`, `At`/`Set`, and `ToString`.
  Both `vec<T, N>` and `Mat4f` format directly inside `f"{v}"` / `f"{m}"`.

```c
#include "vec.h"

Vec3f p = Vec3f(1.0f, 2.0f, 3.0f);
Mat4f m = Mat4f.Translate(Vec3f(10.0f, 0.0f, 0.0f)).Mul(Mat4f.Scale(Vec3f(2.0f)));
Vec3f q = m.TransformPoint(p);
Color tint = Colors.FromHex(0x336699u);
Color text = Colors.Contrasting(tint);
```

## Others (not re-verified for these pages)

| | |
|---|---|
| `httpclient.h` | HTTP / HTTPS client (`examples/classy-curl.cy`, needs network) |
| `httpserve.h` | contract for the multi-file HTTP server (`examples/http-serve*.c`, `webmain.cy`) |
| `tcp.h` | minimal TCP server / client |
| `term.h` | terminal colours and styling |
| `stringbuffer.h` | a stack `Buffer` class |
| `chan.h`, `cyfiber.h` | fibers ([13](13-concurrency.md)) |
