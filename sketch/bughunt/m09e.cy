#include <stdio.h>
class Tag<T> {
    T V;
    Tag(T v) { V = v; }
    String ToString() { return f"<{V}>"; }
};
int main() {
    Tag<int> t = Tag<int>(4);
    printf("%s\n", t.ToString());
    return 0;
}
