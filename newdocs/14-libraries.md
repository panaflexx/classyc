# 14 Libraries

Header-only libraries in `include/`. Snippet:
[`libraries.cy`](snippets/libraries.cy). Methods follow the PascalCase
standard.

## file.h

Files, directories and paths. Every result is a `String` (nothing to
free); methods that can fail return 0, or -1 with `errno` set.

```c
File.WriteText(path, "one\ntwo\n");        // static one-liners
File.AppendText(path, "three\n");
String text = File.ReadText(path);         // null when it can't be read
File.Exists(p);  File.IsFile(p);  File.IsDir(p);
File.SizeOf(p);  File.ModTime(p);          // bytes; ns since the epoch (0: missing)
File.Copy(a, b);  File.Rename(a, b);  File.RemoveFile(p);

File *f = File.Open(path, "r");            // always an object: check f.Ok()
defer delete f;                            // closes
String all = f.ReadAll();
String line = f.ReadLine();                // null at the end; \n / \r\n removed
f.Write(text);  f.WriteLn(text);           // 0, or -1 on error
f.EachLine(callback, &ctx);                // int callback(char *line, int lineno, void *ctx); return 0 to stop

Dir.CreateAll("build/debug");              // mkdir -p
auto names = Dir.Entries("src");           // sorted, without . and ..
Dir.RemoveAll("build");                    // rm -r; links are removed, not followed
Dir.Current();  Dir.Change(p);

Path.Join("src", "main.cy")                // "src/main.cy"
Path.DirName(p)  Path.BaseName(p)  Path.Extension(p)  Path.Stem(p)
Path.ChangeExtension("a/b.cy", ".o")       // "a/b.o"
Path.Normalize("a/./b/../c")               // "a/c" (lexical)
Path.Absolute(p)  Path.Relative(p, base)
Path.Match("src/**/*.cy", "src/x/y.cy")    // ** spans directories; * skips dotfiles
auto hits = Path.Glob(".", "src/**/*.cy"); // sorted paths relative to the base
```

`examples/classy-file.cy` and `classy-file2.cy` show the API;
`sketch/file/file-api.cy` tests all of it.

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

```c
Sqlite *db = Sqlite.Open(":memory:");
defer delete db;
db.Execute("CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT)");
db.Execute("INSERT INTO customers VALUES (?, ?)", "is", 1, "Ada");   // bind format: i, s, ...
List<dict> *rows = db.Query("SELECT * FROM customers WHERE id >= ?", "i", 1);
defer delete rows;
for (auto r in rows) { Customer c = (Customer) r; ... }              // bind a row to a class
```

A bound `Execute` throws `SqliteError` ("execute/prepare: no such table:
nope"). Also `QueryOne`, `Prepare` (a `Statement` with `Bind`, `Step`,
`Reset`), `Begin` (a `Transaction`), `LastInsertRowId`, `Changes`,
`ErrMsg`. The full API is the comment at the top of `include/sqlite.h`.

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
