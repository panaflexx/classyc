# 14 Libraries

Header-only libraries in `include/`. Snippet:
[`libraries.cy`](snippets/libraries.cy). These are written in the older,
C-flavoured style: lowercase methods, `->`, C callbacks with `void *`
context.

## file.h

```c
File.write_text(path, "one\ntwo\n");       // static one-liners
File.append_text(path, "three\n");
File.exists(path);   File.remove_file(path);
char *text = File.read_text(path);         // malloc'd: free() it

File *f = File.open(path, "r");            // NULL on failure
defer delete f;                            // closes
f->size();
char *all = f->read_all();                 // malloc'd: free() it
char *line = f->read_line();
f->write(text);                            // 0, or -1 on error
f->each_line(callback, &ctx);              // int callback(char *line, int lineno, void *ctx); return 0 to stop
```

Results are `char *`, not String: keep them as `char *` and `free` them
(gotcha 11). `examples/classy-file.cy` and `classy-file2.cy` show the API.

## sqlite.h (`-l sqlite3`)

```c
Sqlite *db = Sqlite.open(":memory:");
defer delete db;
db->execute("CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT)");
db->execute("INSERT INTO customers VALUES (?, ?)", "is", 1, "Ada");   // bind format: i, s, ...
List<dict> *rows = db->query("SELECT * FROM customers WHERE id >= ?", "i", 1);
defer delete rows;
for (auto r in rows) { Customer c = (Customer) r; ... }               // bind a row to a class
```

A bound `execute` throws `SqliteError` ("execute/prepare: no such table:
nope"). Also `query_one`, `prepare` (a `Statement` with `bind`, `step`,
`reset`), `begin` (a `Transaction`), `lastInsertRowId`, `changes`,
`errmsg`. The full API is the comment at the top of `include/sqlite.h`.

## Others (not re-verified for these pages)

| | |
|---|---|
| `httpclient.h` | HTTP / HTTPS client (`examples/classy-curl.cy`, needs network) |
| `httpserve.h` | contract for the multi-file HTTP server (`examples/http-serve*.c`, `webmain.cy`) |
| `tcp.h` | minimal TCP server / client |
| `term.h` | terminal colours and styling |
| `stringbuffer.h` | a stack `Buffer` class |
| `chan.h`, `cyfiber.h` | fibers ([13](13-concurrency.md)) |
