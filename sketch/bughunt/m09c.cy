#include <stdio.h>
class Tag<T> { T V; Tag(T v) { V = v; } String Name() { return f"tag:{V}"; } };
int main() {
    Tag<String> s = Tag<String>("s");
    printf("%s\n", s.Name());
    return 0;
}
