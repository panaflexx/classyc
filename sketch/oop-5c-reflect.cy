/* oop-5c-reflect.cy -- [[reflect]] method tables and Invoke (OOP 5c).
 *
 * Run: ./bin/classyc -I include sketch/oop-5c-reflect.cy -eg
 * Expect: ALL PASSED
 */
#include <stdio.h>
#include <string.h>

int fails = 0;
void check(int c, const char *what) { if (!c) { printf("FAIL %s\n", what); fails++; } }

struct Pt { int X, Y; };
enum Color { Red, Green, Blue };

[[reflect]]
class Animal {
    String Name;
    int Legs;
    Animal(String n, int legs) { Name = n; Legs = legs; }
    virtual String Speak() { return "..."; }
    String Describe(String prefix) { return f"{prefix}{Name} ({Legs} legs) says {Speak()}"; }
    int AddLegs(int n) { Legs += n; return Legs; }
    double Ratio(double d) { return Legs / d; }
    bool HasLegs() { return Legs > 0; }
    char Initial() { const char *s = Name; return s[0]; }
    long Big(long a, short b, char c) { return a * 1000 + b * 10 + c; }
    Color Fav(Color c) { return c == Red ? Blue : Red; }
    Animal *Self() { return this; }
    bool Same(Animal *other) { return other == this; }
    int Area(struct Pt p) { return p.X * p.Y; }       /* not invokable: struct by value */
    static int Count(int base) { return base + 100; }
    String Label { get; set; }                         /* accessors aren't listed */
};

[[reflect]]
class Dog : Animal {
    Dog(String n) : base(n, 4) {}
    override String Speak() { return "woof"; }
    String Fetch(String what, int times) { return f"{Name} fetched {what} x{times}"; }
};

class Rock { int W; };

int main() {
    Animal *a = new Animal("generic", 2);
    Dog *d = new Dog("rex");
    TypeInfo *ta = typeinfo<Animal>();
    TypeInfo *td = typeinfo<Dog>();

    /* tables */
    check(ta.NMethods == 12, "Animal declares 12 methods");
    check(td.NMethods == 2, "Dog declares 2 (Speak, Fetch)");
    MethodInfo *m = ta.Method("Big");
    check(m != 0 && m.NParams == 3 && strcmp(m.Params[1].Name, "short") == 0
          && strcmp(m.Return.Name, "long") == 0 && m.DeclaringType == ta, "MethodInfo fields");
    check(ta.Method("Nope") == 0, "unknown method");
    check(td.Method("Describe") == ta.Method("Describe"), "Method() looks in the base");
    check(ta.Method("Count").Static == 1, "static flag");

    /* calls */
    check(strcmp((String) ta.Method("Describe").Invoke(a, "an "), "an generic (2 legs) says ...") == 0,
          "String in, String out");
    check(strcmp((String) ta.Method("Speak").Invoke(d), "woof") == 0, "virtual through the base's MethodInfo");
    check(strcmp((String) d.GetType().Method("Speak").Invoke(d), "woof") == 0, "GetType().Method");
    check(strcmp((String) td.Method("Fetch").Invoke(d, "ball", 3), "rex fetched ball x3") == 0, "derived method");
    Animal *ad = d;
    check(strcmp((String) td.Method("Fetch").Invoke(ad, "stick", 1), "rex fetched stick x1") == 0,
          "derived method through a base pointer (object is a Dog)");
    check((int) ta.Method("AddLegs").Invoke(a, 2) == 4 && a.Legs == 4, "int");
    check((long) ta.Method("AddLegs").Invoke(a, (char) 1) == 5, "char arg widened, long result");
    check((double) ta.Method("Ratio").Invoke(a, 2) == 2.5, "int arg to double");
    check((float) ta.Method("Ratio").Invoke(a, 2.0f) == 2.5f, "float arg, float result");
    check((bool) ta.Method("HasLegs").Invoke(a), "bool");
    check((char) ta.Method("Initial").Invoke(d) == 'r', "char");
    check((long) ta.Method("Big").Invoke(a, 7, 3, 2) == 7032, "long, short, char params");
    check((Color) ta.Method("Fav").Invoke(a, Red) == Blue, "enum");
    check((Animal *) ta.Method("Self").Invoke(d) == d, "class pointer result");
    check((Dog *) ta.Method("Self").Invoke(d) == d, "downcast of the result (the object is a Dog)");
    check((bool) ta.Method("Same").Invoke(d, d), "Dog* to Animal* parameter");
    check((int) ta.Method("Count").Invoke(0, 5) == 105, "static method, object 0");
    check(ta.Method("__get_Label") == 0, "property accessors aren't methods");
    ta.Method("AddLegs").Invoke(a, 1);                 /* result ignored */
    check(a.Legs == 6, "no cast: result ignored");

    /* errors */
    int caught = 0;
    try { ta.Method("Area").Invoke(a, 1); } catch (ArgumentException e) { caught++; check(strstr(e.Message, "can't be called") != 0, "unsupported msg"); }
    try { ta.Method("AddLegs").Invoke(a); } catch (ArgumentException e) { caught++; check(strstr(e.Message, "takes 1 argument(s), got 0") != 0, "count msg"); }
    try { ta.Method("AddLegs").Invoke(a, "x"); } catch (ArgumentException e) { caught++; check(strstr(e.Message, "argument 1 is String, expected int") != 0, "type msg"); }
    try { ta.Method("AddLegs").Invoke(a, 1.5); } catch (ArgumentException e) { caught++; }
    try { String s = (String) ta.Method("AddLegs").Invoke(a, 1); } catch (ArgumentException e) { caught++; check(strstr(e.Message, "returns int, not String") != 0, "result msg"); }
    try { ta.Method("Speak").Invoke((Animal *) 0); } catch (NullException e) { caught++; }
    Rock *r = new Rock();
    try { ta.Method("Speak").Invoke(r); } catch (ArgumentException e) { caught++; check(strstr(e.Message, "invoked on a Rock") != 0, "wrong object msg"); }
    try { ta.Method("Same").Invoke(a, r); } catch (ArgumentException e) { caught++; }
    try { int x = (int) td.Method("Fetch").Invoke(a, "b", 1); } catch (ArgumentException e) { caught++; }
    try { Dog *x = (Dog *) ta.Method("Self").Invoke(a); } catch (ArgumentException e) { caught++; check(strstr(e.Message, "returns Animal*, not Dog*") != 0, "failed downcast msg"); }
    check(caught == 10, "10 errors caught");

    /* many String results: the arena hands each one over */
    long total = 0;
    MethodInfo *f = td.Method("Fetch");
    for (int i = 0; i < 100000; i++) {
        String s = (String) f.Invoke(d, "stick", i);
        total += strlen(s);
    }
    check(total > 1000000, "100000 String results");

    delete a; delete d; delete r;
    if (fails == 0) printf("ALL PASSED\n");
    return fails;
}
