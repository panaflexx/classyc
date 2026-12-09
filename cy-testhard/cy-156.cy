/* Test 156: Generic class with constraint, nested generic instantiations */
#include <stdio.h>
#include "list.h"
#include "map.h"
class Animal { String Name; virtual String Sound() { return "..."; } };
class Cow : Animal { override String Sound() { return "moo"; } };
class Pen<T : Animal> {
    List<T*> Items;
    void Put(T *x) { Items.Add(x); }
    String All() { String s = ""; for (auto x in Items) s = s + x.Sound() + ","; return s; }
};
int main() {
    Pen<Cow> p;
    for (int i = 0; i < 5; i++) { Cow *c = new Cow(); c.Name = f"c{i}"; p.Put(c); }
    printf("%s\n", p.All());
    auto nested = Map<String, List<int>>();
    for (int i = 0; i < 10; i++) {
        String k = f"k{i % 3}";
        if (!nested.ContainsKey(k)) nested[k] = List<int>();
        nested[k].Add(i);
    }
    printf("%d %d\n", (int) nested.Count(), (int) nested["k0"].Count());
    for (auto c in p.Items) delete c;
    return 0;
}
