/* `owned` accepts every primitive type supported by the surrounding grammar.
 * An owning type argument also has a distinct mangled prefix, so it cannot
 * collide with a class whose name merely starts with "owned". */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"

class Widget {
    int V;
    Widget(int v) { V = v; }
};
class ownedWidget {
    int V;
    ownedWidget(int v) { V = v; }
};

int failures = 0;
void take_uchar(owned unsigned char *p) {
    if (*p != 7) failures++;
    delete p;
}

int main() {
    auto owning = List<owned Widget*>();
    owning.Add(new Widget(11));
    auto plain = List<ownedWidget*>();
    ownedWidget *w = new ownedWidget(12);
    plain.Add(w);
    if (owning.Get(0)->V != 11 || plain.Get(0)->V != 12) failures++;
    plain.Clear();
    delete w;

    auto ints = List<owned int*>();
    int *ip = (int *)malloc(sizeof(int));
    *ip = 13;
    ints.Add(move ip);
    if (*ints.Get(0) != 13) failures++;

    unsigned char *p = (unsigned char *)malloc(1);
    *p = 7;
    take_uchar(move p);

    printf("%s\n", failures == 0 ? "owned parser/mangling ok" : "FAILED");
    return failures != 0;
}
