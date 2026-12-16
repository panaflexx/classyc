#include <stdio.h>
String? wrap(String s) { return s; }
int? wrapi(int k) { return k; }
int main() {
    String? o = wrap("hi");
    int? i = wrapi(3);
    printf("%s %d\n", o.Value, i.Value);
    return 0;
}
