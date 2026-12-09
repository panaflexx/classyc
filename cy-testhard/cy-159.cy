/* Test 159: LINQ-style chains on class-value lists with captured state */
#include <stdio.h>
#include "list.h"
class Item { String Name; int Price; int Cheap() { return Price < 50; } };
Item mk(int i) { Item it; it.Name = f"i{i}"; it.Price = (i * 37) % 100; return it; }
int main() {
    auto items = List<Item>();
    for (int i = 0; i < 40; i++) items.Add(mk(i));
    int limit = 30;
    String prefix = "i1";
    auto cheap = items.Where((Item x) => x.Price < limit);
    auto ones = items.Where((Item x) => x.Name.starts_with(prefix));
    int any = items.Any((Item x) => x.Price == 99);
    Item best = items.Find((Item x) => x.Cheap() && x.Price > 40);
    printf("%d %d %d %s\n", (int) cheap.Count(), (int) ones.Count(), any, best.Name);
    for (int r = 0; r < 200; r++) { auto t = items.Where((Item x) => x.Price > r % 100); }
    return 0;
}
