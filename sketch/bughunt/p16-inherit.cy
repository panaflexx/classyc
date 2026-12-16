#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"
#include "set.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

int dtors = 0;
class Animal {
    String Name;
    Animal(String n) { Name = n; }
    abstract String Sound();
    virtual String Describe() { return Name + ":" + Sound(); }
    virtual int Legs { get { return 4; } }
    virtual ~Animal() { dtors++; }
};
class Bird : Animal {
    String Song;
    Bird(String n, String s) : base(n) { Song = s; }
    override String Sound() { return Song; }
    override int Legs { get { return 2; } }
    ~Bird() { dtors++; }
};
class Parrot : Bird {
    Parrot(String n) : base(n, "hello") { }
    override String Describe() { return "[" + base.Describe() + "]"; }
};
int main() {
    Animal *a = new Parrot("polly");
    check(a.Describe() == "[polly:hello]", f"base.Describe chain ({a.Describe()})");
    check(a.Legs == 2, "virtual property override");
    check(a is Bird && a is Parrot, "is");
    Bird *b = a as Bird;
    check(b != null && b.Song == "hello", "as");
    dtors = 0;
    delete a;
    check(dtors == 2, f"virtual dtor chain ({dtors})");
    auto zoo = List<Animal*>(); zoo.Owns();
    for (int i = 0; i < 3; i++) zoo.Add(new Bird(f"b{i}", f"s{i}"));
    String all = "";
    for (Animal *z in zoo) all = all + z.Sound();
    check(all == "s0s1s2", "virtual via list");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
