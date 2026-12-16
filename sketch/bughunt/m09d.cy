#include <stdio.h>
class Tag<T> {
    T V;
    Tag(T v) { V = v; }
    String ToString() { return f"<{V}>"; }
};
int main() {
    Tag<int> t = Tag<int>(4);
    String s = f"{t}";
    printf("%s\n", s);
    return 0;
}
