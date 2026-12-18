/* Exercises the parameterized QueryBuilder<T> in include/sqlite.h */

#include "sqlite.h"
#include <stdio.h>

class User {
    int    id;
    String name;
    int    age;
    bool   active;
    User() {}
    void bindRow(dict r) {
        this.id     = (int)r.id;
        this.name   = r.name;
        this.age    = (int)r.age;
        this.active = (int)r.active != 0;
    }
};

class Product {
    int    id;
    String name;
    double price;
    Product() {}
    void bindRow(dict r) {
        this.id    = (int)r.id;
        this.name  = r.name;
        this.price = (double)r.price;
    }
};

int main() {
    printf("=== QueryBuilder<T> (library) ===\n\n");

    owned auto db = Sqlite.OpenOrThrow(":memory:");

    db.Execute("CREATE TABLE Users (id INTEGER PRIMARY KEY, name TEXT, age INT, active INT)");
    db.Execute("CREATE TABLE Products (id INTEGER PRIMARY KEY, name TEXT, price REAL)");

    db.Execute("INSERT INTO Users (name, age, active) VALUES (?,?,?)", "sib", "Alice", 25, true);
    db.Execute("INSERT INTO Users (name, age, active) VALUES (?,?,?)", "sib", "Bob", 17, true);
    db.Execute("INSERT INTO Users (name, age, active) VALUES (?,?,?)", "sib", "Charlie", 30, false);
    db.Execute("INSERT INTO Users (name, age, active) VALUES (?,?,?)", "sib", "Diana", 22, true);
    db.Execute("INSERT INTO Users (name, age, active) VALUES (?,?,?)", "sib", "Eve", 16, false);
    db.Execute("INSERT INTO Users (name, age, active) VALUES (?,?,?)", "sib", "O'Reilly", 40, true);

    db.Execute("INSERT INTO Products (name, price) VALUES (?,?)", "sd", "Apple", 1.50);
    db.Execute("INSERT INTO Products (name, price) VALUES (?,?)", "sd", "Banana", 0.75);
    db.Execute("INSERT INTO Products (name, price) VALUES (?,?)", "sd", "Cherry", 3.00);

    printf("Adults (age > 18) ordered by name:\n");
    owned auto adults = QueryBuilder<User>(db, "Users")
        .Where("age", ">", 18)
        .OrderBy("name")
        .ToList();
    for (auto u in adults)
        printf("  - %s (age %d)\n", u.name, u.age);

    printf("\nActive adults count: %d (expected 3)\n",
        QueryBuilder<User>(db, "Users")
            .Where("age", ">", 18)
            .Where("active", "=", true)
            .Count());

    /* Apostrophes are bound as parameters, never interpolated into SQL. */
    owned auto oreilly = QueryBuilder<User>(db, "Users")
        .Where("name", "=", "O'Reilly")
        .FirstOrDefault();
    printf("\nLookup O'Reilly: %s (age %d)\n", oreilly.name, oreilly.age);

    printf("\nAny minors? %d (expected 1)\n",
        QueryBuilder<User>(db, "Users").Where("age", "<", 18).Any());

    /* Multi-statement chains use From() so the builder lives on the heap. */
    owned auto qb = QueryBuilder<User>.From(db, "Users");
    qb.Where("age", ">", 18);
    owned auto page = qb.OrderBy("name").Skip(1).Take(2).ToList();
    printf("\nPagination (skip 1, take 2) by name:\n");
    for (auto u in page)
        printf("  - %s\n", u.name);

    printf("\nCheap products (< $2.00) by price:\n");
    owned auto cheap = QueryBuilder<Product>(db, "Products")
        .Where("price", "<", 2.00)
        .OrderBy("price")
        .ToList();
    for (auto p in cheap)
        printf("  - %s ($%.2f)\n", p.name, p.price);

    printf("\n=== done ===\n");
    return 0;
}
