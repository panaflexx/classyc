/* Nullable value types T? (02-language). */
#include <stdio.h>

class Point {
    int X, Y;
    Point(int x, int y) { X = x; Y = y; }
    String ToString() { return f"({X}, {Y})"; }
};

int main() {
    int? empty;                       /* null */
    int? z = 0;                       /* non-null zero */
    int? n = NULL;                    /* null: NULL and null, unlike 0 */
    int? x = 42;
    printf("HasValue: empty=%d z=%d n=%d x=%d\n", empty.HasValue, z.HasValue, n.HasValue,
           x.HasValue);
    if (x.HasValue) printf("%d\n", x.Value);
    int a = empty.GetValueOrDefault(-1);
    int b = empty ?? 99;
    int? c = empty ?? x ?? 0;
    bool eq = (x == 42 && empty == null);
    int raw = (int) x;
    printf("%d %d %d %d %d\n", a, b, c.Value, eq, raw);

    Point? pt = Point(3, 4);
    int px = pt?.X ?? -1;
    printf("%d %s\n", px, f"{empty}, {x}, {pt}");

    try {
        int bad = empty.Value;
        printf("unreachable %d\n", bad);
    } catch (NullException e) {
        printf("caught NullException\n");
    }
    return 0;
}
