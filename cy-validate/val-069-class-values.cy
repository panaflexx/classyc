/* val-069-class-values.cy — implicit default constructors and `delete`
 * running the destructors of by-value class fields.
 *
 *   C c = C ();      works for a class with no constructor (C# gives every
 *                    such class an implicit C ()), like `new C ()` always has
 *   delete obj;      runs obj's destructor (and its bases'), then the
 *                    destructors of its by-value class fields -- a
 *                    `List<int> Items;` field frees its buffer, a field of a
 *                    class with ~T () runs it -- then frees String fields
 *
 * (A class value on the stack still doesn't clean up its fields at scope
 * exit: SHORTCOMINGS gotcha 10.)
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-069-class-values.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

int closed = 0;
String closed_log = "";

class Point { int X, Y; };
class Tagged { String Tag = "t"; int N = 7; };

class Handle {
    String Name;
    ~Handle() { closed++; closed_log = closed_log + Name + ";"; }
};
class Device {
    String Label;
    Handle Port;
    List<int> Readings;
    ~Device() { closed_log = closed_log + "dev;"; }
};
class Router : Device {
    Handle Uplink;          /* no destructor of its own: the base's runs, then both handles */
};

int main() {
    printf("=== val-069: class values ===\n");

    Point p = Point();
    Point q = Point();
    q.X = 3;
    check(p.X == 0 && p.Y == 0 && q.X == 3, "C () on a class with no constructor");
    Tagged t = Tagged();
    check(strcmp(t.Tag, "t") == 0 && t.N == 7, "C () runs field initializers");

    Device *d = new Device();
    d.Label = "d1";
    d.Port.Name = "p1";
    for (int i = 0; i < 1000; i++) d.Readings.Add(i);
    delete d;
    check(closed == 1 && strcmp(closed_log, "dev;p1;") == 0,
          "delete: the object's destructor, then its field's");

    Router *r = new Router();
    r.Port.Name = "p2";
    r.Uplink.Name = "up";
    r.Readings.Add(1);
    delete r;
    check(closed == 3 && strcmp(closed_log, "dev;p1;dev;p2;up;") == 0,
          "delete through a subclass: inherited and own fields");

    for (int k = 0; k < 2000; k++) {          /* each frees its List buffer */
        Device *x = new Device();
        for (int i = 0; i < 100; i++) x.Readings.Add(i);
        x.Port.Name = "x";
        delete x;
    }
    check(closed == 2003, "2000 new/delete cycles with by-value List fields");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
