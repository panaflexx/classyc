#include <stdio.h>
class Tag<T> { T V; Tag(T v) { V = v; } String Name() { return f"tag:{V}"; } };
int main() {
    Tag<String> s = Tag<String>("s");
    Tag<int> i = Tag<int>(3);
    printf("%s %s\n", s.Name(), i.Name());
    return 0;
}
