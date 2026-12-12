/* The bundled libraries: File (file.h) and Sqlite (sqlite.h, needs -l sqlite3). */
// FLAGS: -l sqlite3
#include <stdio.h>
#include <stdlib.h>
#include "file.h"
#include "sqlite.h"

class Customer { int id; String name; };

int main() {
    /* File: static one-liners, or a handle */
    char *path = "/tmp/classyc-newdocs-notes.txt";
    File.write_text(path, "one\ntwo\n");
    File.append_text(path, "three\n");
    File *f = File.open(path, "r");
    char *all = f->read_all();                 /* a malloc'd char *: free it */
    printf("%ld bytes, exists %d:\n%s", f->size(), File.exists(path), all);
    free(all);
    delete f;
    File.remove_file(path);

    /* Sqlite: execute with a bind format ("i" int, "s" string, ...), query to List<dict> */
    Sqlite *db = Sqlite.open(":memory:");
    defer delete db;
    db->execute("CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT)");
    db->execute("INSERT INTO customers VALUES (?, ?)", "is", 1, "Ada");
    db->execute("INSERT INTO customers VALUES (?, ?)", "is", 2, "Alan");
    List<dict> *rows = db->query("SELECT * FROM customers WHERE id >= ? ORDER BY id", "i", 1);
    defer delete rows;
    for (auto r in rows) {
        Customer c = (Customer) r;             /* bind a row onto a class */
        printf("#%d %s\n", c.id, c.name);
    }
    try { db->execute("INSERT INTO nope VALUES (?)", "i", 1); }
    catch (SqliteError e) { printf("error: %s\n", e.Message); }
    return 0;
}
