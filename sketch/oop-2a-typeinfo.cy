/* oop-2a-typeinfo.cy — OOP 2a: typeinfo<T>() static type records.
 * Expect ALL PASSED in -eg / -ei / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-2a-typeinfo.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

class Node   { int v; Node* next; };
typedef struct Pt { double x, y; } Pt;
enum Color   { Red, Green };
class User   { String name; int age; unsigned long id; char tag[8]; Pt at; Color c;
               static int count; int area() { return 0; } };
class Box<T> { T item; static const char *Kind() { return typeinfo<T>().Name; } };

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

void dump(TypeInfo *t) {
    printf("%s (size %lu, kind %d)\n", t.Name, t.Size, t.Kind);
    for (int i = 0; i < t.NFields; i++)
        printf("  %-5s : %-10s @%lu\n", t.Fields[i].Name, t.Fields[i].Type.Name, t.Fields[i].Offset);
}

int main() {
    TypeInfo *u = typeinfo<User>();
    dump(u);
    check(strcmp(u.Name, "User") == 0 && u.Kind == TypeKind_Class, "class name and kind");
    check(u.Size == sizeof(User), "size matches sizeof");
    check(u.NFields == 6, "static members and methods are not fields");
    User x;
    check(u.Field("age") != 0 && u.Field("age").Offset == (unsigned long)((char*)&x.age - (char*)&x),
          "Field(name).Offset");
    check(u.Field("nope") == 0, "Field of unknown name is NULL");
    check(strcmp(u.Field("id").Type.Name, "unsigned long") == 0, "precise basic type names");
    check(strcmp(u.Field("tag").Type.Name, "char[8]") == 0 && u.Field("tag").Type.Kind == TypeKind_Array
          && u.Field("tag").Type.Elem == typeinfo<char>(), "array field");
    check(u.Field("at").Type == typeinfo<Pt>() && u.Field("at").Type.NFields == 2, "nested struct shares its record");
    check(u.Field("c").Type.Kind == TypeKind_Enum, "enum field");
    check(typeinfo<User>() == u, "one record per type");

    TypeInfo *n = typeinfo<Node>();
    TypeInfo *np = n.Field("next").Type;
    check(np.Kind == TypeKind_Pointer && np.Elem == n && np == typeinfo<Node*>(), "self-referential pointer field");

    TypeInfo *li = typeinfo<List<int>>();
    check(strcmp(li.Name, "List<int>") == 0 && li.Size == sizeof(List<int>), "generic specialization");
    check(strcmp(Box<double>.Kind(), "double") == 0 && strcmp(Box<Node*>.Kind(), "Node*") == 0,
          "typeinfo<T>() inside a generic body");
    check(typeinfo<int>().Size == 4 && typeinfo<double>().Kind == TypeKind_Basic, "basic types");
    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
