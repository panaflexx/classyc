#include "vec.h"
#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

typedef vec<float, 3> V3;
class Body { V3 Pos; V3 Vel; String Name; float? Mass; };
T Clamp<T>(T v, T lo, T hi) { return v < lo ? lo : v > hi ? hi : v; }
class Stack<T> {
    List<T> Items;
    Stack() { Items = List<T>(); }
    void Push(T v) { Items.Add(v); }
    T Pop() { T v = Items[Items.Count() - 1]; Items.RemoveAt(Items.Count() - 1); return v; }
    int Size() { return Items.Count(); }
};
int main() {
    Body b; b.Pos = V3(1.0f, 2.0f, 3.0f); b.Vel = V3(0.5f); b.Name = "rock";
    for (int i = 0; i < 4; i++) b.Pos += b.Vel;
    check(b.Pos.x == 3.0f && b.Pos.z == 5.0f, "vec field +=");
    Body c = b;
    c.Pos.y = 100.0f; c.Name = c.Name + "2";
    check(b.Pos.y == 4.0f && b.Name == "rock", "class copy with vec and String fields");
    check(!b.Mass.HasValue, "float? field default null");
    b.Mass = 2.5f;
    check(b.Mass.Value == 2.5f, "float? field set");
    auto bodies = List<Body>();
    bodies.Add(b); bodies.Add(c);
    check(bodies[1].Name == "rock2" && bodies[0].Pos.x == 3.0f, "List of classes with vec/String/T? fields");
    check(Clamp(15, 0, 10) == 10 && Clamp(-1.5, 0.0, 1.0) == 0.0, "generic function int and double");
    String lo = "b", hi = "d";
    Stack<String> st;
    for (int i = 0; i < 20; i++) st.Push(f"s{i}");
    String top = st.Pop();
    check(top == "s19" && st.Size() == 19, "generic Stack<String> with List<T> field");
    Stack<V3> sv;
    sv.Push(V3(1.0f)); sv.Push(V3(2.0f));
    check(sv.Pop().x == 2.0f, "Stack<vec>");
    Stack<int?> sn;
    sn.Push(3); sn.Push(null);
    int? n = sn.Pop();
    check(!n.HasValue && sn.Pop().Value == 3, "Stack<int?>");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
