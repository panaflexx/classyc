# 14 Libraries

Header-only libraries in `include/`. Snippet:
[`libraries.cy`](snippets/libraries.cy). Methods follow the PascalCase
standard.

## file.h

```c
File.WriteText(path, "one\ntwo\n");        // static one-liners
File.AppendText(path, "three\n");
File.Exists(path);   File.RemoveFile(path);
char *text = File.ReadText(path);          // malloc'd: free() it

File *f = File.Open(path, "r");            // NULL on failure
defer delete f;                            // closes
f.Size();
char *all = f.ReadAll();                   // malloc'd: free() it
char *line = f.ReadLine();
f.Write(text);                             // 0, or -1 on error
f.EachLine(callback, &ctx);                // int callback(char *line, int lineno, void *ctx); return 0 to stop
```

Results are `char *`, not String: keep them as `char *` and `free` them
(gotcha 11). `examples/classy-file.cy` and `classy-file2.cy` show the API.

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
