#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

int alive = 0, dtor_calls = 0;
class Res { int Id; Res(int i) { Id = i; alive++; } ~Res() { alive--; dtor_calls++; } };
class Owner { Res R; String Name; Owner(int i) { R.Id = i; Name = f"o{i}"; } };
Res mk(int i) { return Res(i); }
void sink(Res r) { }
int main() {
    { Res a = Res(1); }
    check(alive == 0, "scope exit");
    { auto l = List<Res>(); for (int i = 0; i < 4; i++) l.Add(Res(i)); check(alive == 4, f"list holds 4 ({alive})"); l.RemoveAt(1); check(alive == 3, f"RemoveAt destroys ({alive})"); }
    check(alive == 0, f"list destroyed ({alive})");
    { Res r = mk(5); check(r.Id == 5 && alive == 1, "returned value"); }
    check(alive == 0, "returned value destroyed");
    { Res r = Res(6); sink(move r); check(alive == 0, f"moved into sink and destroyed ({alive})"); }
    check(alive == 0, "no double destroy after move");
    { auto m = Map<int, Res>(); m[1] = Res(1); m[1] = Res(2); check(alive == 1, f"map overwrite destroys old ({alive})"); }
    check(alive == 0, f"map destroyed ({alive})");
    try { Res t = Res(7); throw new Exception("x"); } catch (Exception e) { }
    check(alive == 0, f"destroyed on throw ({alive})");
    for (int i = 0; i < 3; i++) { Res lr = Res(i); if (i == 1) continue; if (i == 2) break; }
    check(alive == 0, f"continue/break ({alive})");
    int order[3]; int n = 0;
    { defer order[n++] = 1; defer order[n++] = 2; order[n++] = 0; }
    check(order[0] == 0 && order[1] == 2 && order[2] == 1, "defer order");
    int dn = 0;
    try { defer dn++; throw new Exception("d"); } catch (Exception e) { }
    check(dn == 1, "defer runs on throw");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
