#include <stdio.h>
class Doc { String Title; };
void Touch(Doc *d) { String r = d->Title.Replace(0, 1, "X"); }
int main() {
    Doc d; d.Title = f"title-{42}";
    Touch(&d);
    for (int i = 0; i < 50; i++) { String junk = f"junkjunkjunk{i}"; }
    printf("[%s]\n", d.Title);
    return 0;
}
