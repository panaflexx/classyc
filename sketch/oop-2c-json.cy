/* oop-2c-json.cy — OOP 2c: json(obj) serializes any class/struct value or
 * pointer at runtime from its TypeInfo field descriptors, and round-trips
 * through the existing typed binding `(T) json(text)`.
 * Expect ALL PASSED in -eg / -ei / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-2c-json.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"

enum Color { Red, Green, Blue };
typedef struct Pt { double x, y; } Pt;
class Address { String city; int zip; };
class User {
    String name; int age; bool admin; Address addr; Pt at;
    char tag[8]; const char *note; Color fav; unsigned long id;
    List<int>* scores; Map<String, int>* ranks; User* boss; int *raw;
};
class Node { int v; Node* next; };

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

int main() {
    User u;
    u.name = "Ada \"the\" Countess\n"; u.age = 36; u.admin = true;
    u.addr.city = "London"; u.addr.zip = 12345;
    u.at.x = 1.5; u.at.y = -2;
    strcpy(u.tag, "vip"); u.note = "hi"; u.fav = Blue; u.id = 18446744073709551615UL;
    u.scores = new List<int>(); u.scores.Add(3); u.scores.Add(5);
    u.ranks = new Map<String, int>(); u.ranks["chess"] = 1; u.ranks["go"] = 2;
    u.boss = 0; u.raw = &u.age;

    String js = json(u);
    printf("%s\n", js);
    check(strstr(js, "\"name\":\"Ada \\\"the\\\" Countess\\n\"") != 0, "String with escapes");
    check(strstr(js, "\"age\":36,\"admin\":true") != 0, "int and bool");
    check(strstr(js, "\"addr\":{\"city\":\"London\",\"zip\":12345}") != 0, "nested class by value");
    check(strstr(js, "\"at\":{\"x\":1.5,\"y\":-2}") != 0, "nested struct, doubles");
    check(strstr(js, "\"tag\":\"vip\",\"note\":\"hi\",\"fav\":2") != 0, "char[N], char*, enum");
    check(strstr(js, "\"id\":18446744073709551615") != 0, "unsigned long");
    check(strstr(js, "\"scores\":[3,5]") != 0, "List<int>* as array");
    check(strstr(js, "\"ranks\":{\"chess\":1,\"go\":2}") != 0, "Map<String,int>* as object");
    check(strstr(js, "\"boss\":null,\"raw\":null") != 0, "NULL class pointer and raw pointer");
    check(strcmp(json(&u), js) == 0, "json(ptr) == json(value)");

    Node a, b; a.v = 1; a.next = &b; b.v = 2; b.next = &a;      /* cycle */
    check(strcmp(json(a), "{\"v\":1,\"next\":{\"v\":2,\"next\":null}}") == 0, "pointer cycle cut to null");

    Address *none = 0;
    check(strcmp(json(none), "null") == 0, "json(NULL pointer)");

    /* Round trip through the existing typed binder. */
    Address src; src.city = "Paris"; src.zip = 75001;
    Address back = (Address) json(json(src));
    check(strcmp(back.city, "Paris") == 0 && back.zip == 75001, "round trip json -> (Address) json(text)");

    delete u.scores; delete u.ranks;
    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
