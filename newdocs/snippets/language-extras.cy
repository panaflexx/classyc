/* Smaller extensions: auto, for-in, defer, ?. and ??, bool, enums by name, nameof/typeof. */
#include <stdio.h>
#include <stdbool.h>                 /* bool is built in; true / false come from here */

enum Faction { nova, drift, ember };
class Engine { int Power; int Boost() { return Power * 2; } };
class Ship { String Name; Engine *Eng; };

int calls = 0;
Ship *pick(Ship *s) { calls++; return s; }

int main() {
    /* auto and for-in over a C array */
    auto words = "a b c";
    String names[3] = { "ann", "bob", "cy" };
    for (String n in names) printf("%s ", n);
    printf("| %s\n", words);

    /* defer runs at scope exit, last first */
    {
        defer printf("deferred 1\n");
        defer printf("deferred 2\n");
        printf("body\n");
    }

    /* ?. guards the rest of the chain; ?? supplies a default */
    Ship *none = 0;
    Ship s; s.Name = "Kestrel"; Engine e; e.Power = 21; s.Eng = &e;
    Ship *sp = &s;
    printf("%d %d %s %s\n", sp?.Eng?.Boost(), none?.Eng?.Boost(),
           sp?.Name ?? "unnamed", none?.Name ?? "unnamed");
    int dflt = none?.Eng?.Power ?? -1;
    printf("power or default: %d\n", dflt);
    int p = pick(sp)?.Eng?.Power;
    printf("receiver evaluated %d time(s)\n", calls);

    /* bool, named enums, nameof / typeof */
    bool ok = true;
    Faction f = drift;
    printf("ok=%d faction=%s type=%s %s %s\n", ok, f.nameof(), nameof<Faction>(),
           typeof<Ship *>(), nameof(s));

    /* "key" in dict */
    dict cfg = { "host": "x", "port": 80 };
    printf("host in cfg %d, nope in cfg %d\n", "host" in cfg, "nope" in cfg);
    return 0;
}
