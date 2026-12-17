#include <stdio.h>
#include "list.h"
int main() {
    auto l = List<String>();
    l.Add("a");
    String s = f"{l.Join(",")} done";
    printf("%s\n", s);
    return 0;
}
