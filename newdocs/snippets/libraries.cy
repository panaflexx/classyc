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
    File.WriteText(path, "one\ntwo\n");
    File.AppendText(path, "three\n");
    File *f = File.Open(path, "r");
    char *all = f.ReadAll();                   /* a malloc'd char *: free it */
    printf("%ld bytes, exists %d:\n%s", f.Size(), File.Exists(path), all);
    free(all);
    delete f;
    File.RemoveFile(path);

    /* Sqlite: Execute with a bind format ("i" int, "s" string, ...), Query to List<dict> */
    Sqlite *db = Sqlite.Open(":memory:");
    defer delete db;
    db.Execute("CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT)");
    db.Execute("INSERT INTO customers VALUES (?, ?)", "is", 1, "Ada");
    db.Execute("INSERT INTO customers VALUES (?, ?)", "is", 2, "Alan");
    List<dict> *rows = db.Query("SELECT * FROM customers WHERE id >= ? ORDER BY id", "i", 1);
    defer delete rows;
    for (auto r in rows) {
        Customer c = (Customer) r;             /* bind a row onto a class */
        printf("#%d %s\n", c.id, c.name);
    }
    try { db.Execute("INSERT INTO nope VALUES (?)", "i", 1); }
    catch (SqliteError e) { printf("error: %s\n", e.Message); }
    return 0;
}
