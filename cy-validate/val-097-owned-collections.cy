/* val-097-owned-collections.cy — ownership of pointer elements in the type:
 *   List<owned T*> / Set<owned T*> / Map<K, owned V*> / Map<owned K*, V>
 *   delete an element when it is removed, replaced or cleared, and every
 *   element with the collection.  Add / Set take ownership (`move` for a
 *   named object, which stays readable); TakeAt / Pop hand one back.
 *   Views (Filter, Slice, Copy) and plain List<T*> own nothing, and an
 *   owning list converts to List<T*>* for a reader.
 */
#include <stdio.h>
#include "list.h"
#include "set.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

int freed = 0;
class Box {
    int V;
    Box(int v) { V = v; }
    ~Box() { freed++; }
};

int sum(List<Box*> *xs) {                    /* a reader takes the plain type */
    int s = 0;
    for (Box *b in xs) s += b.V;
    return s;
}

void keep(List<owned Box*> *to, owned Box *b) { to.Add(move b); }

int main() {
    /* List<owned T*>: removal, replacement, clear, delete */
    freed = 0;
    List<owned Box*> *l = new List<owned Box*>();
    l.Add(new Box(1));
    Box *two = new Box(2);
    l.Add(move two);
    check(two.V == 2, "a moved plain pointer stays readable");
    l.Add(new Box(3));
    l.Add(new Box(4));
    check(sum(l) == 10, "List<owned T*>* converts to List<T*>*");
    l.RemoveAt(0);
    check(freed == 1, "RemoveAt deletes the element");
    l.Set(0, new Box(20));
    check(freed == 2, "Set deletes the element it replaces");
    Box *t = l.TakeAt(1);
    check(t.V == 3 && freed == 2 && l.Count() == 2, "TakeAt hands the element back undeleted");
    delete t;
    Box *p = l.Pop();
    check(p.V == 4 && freed == 3, "Pop hands the last element back");
    delete p;
    keep(l, new Box(5));
    check(l.Count() == 2, "an owned parameter passes ownership on with move");
    l.Clear();
    check(freed == 6, "Clear deletes every element");
    try { l.Set(99, new Box(99)); } catch (OutOfBoundsException e) { }
    check(freed == 7, "Set with a bad index releases the item it was handed");
    freed = 6;
    l.Add(new Box(6));
    l.Add(new Box(7));
    delete l;
    check(freed == 8, "deleting the list deletes the rest");

    /* views own nothing */
    freed = 0;
    {
        auto owner = List<owned Box*>();
        for (int i = 1; i <= 4; i++) owner.Add(new Box(i));
        {
            auto big = owner.Filter((Box *b) => b.V > 2);
            auto head = owner.Slice(0, 2);
            auto copy = owner.Copy();
            check(big.Count() == 2 && head.Count() == 2 && copy.Count() == 4, "views see the elements");
        }
        check(freed == 0, "dropping views deletes nothing");
        List<Box*> plain;
        plain.Add(owner[0]);
        plain.Clear();
        check(freed == 0, "a plain List<T*> owns nothing");
    }
    check(freed == 4, "a by-value owning list deletes its elements at scope exit");

    /* Set and Map */
    freed = 0;
    {
        Set<owned Box*> s;
        Box *b = new Box(1);
        s.Add(move b);
        s.Add(new Box(2));
        unowned Box *same = b;               /* deliberately the same object again */
        s.Add(move same);
        check(freed == 0 && s.Count() == 2, "adding an object the set already owns deletes nothing");
        s.Remove(b);
        check(freed == 1, "Set<owned T*>.Remove deletes");
    }
    check(freed == 2, "Set<owned T*> deletes the rest");

    freed = 0;
    {
        Map<String, owned Box*> m;
        m.Set("a", new Box(1));
        m.Set("a", new Box(2));
        check(freed == 1, "Map<K, owned V*>.Set deletes the value it replaces");
        m.Set("b", new Box(3));
        m.Remove("b");
        check(freed == 2, "Map<K, owned V*>.Remove deletes the value");
    }
    check(freed == 3, "Map<K, owned V*> deletes its values");

    freed = 0;
    {
        Map<owned Box*, int> byKey;
        byKey.Set(new Box(1), 1);
        byKey.Set(new Box(2), 2);
    }
    check(freed == 2, "Map<owned K*, V> deletes its keys");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
