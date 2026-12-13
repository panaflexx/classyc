/* Built-in vec<T, N> (02-language). */
#include <stdio.h>

typedef vec<float, 3> Vec3f;
typedef vec<int, 3>   Vec3i;

int main() {
    Vec3f a = Vec3f(1.0f, 2.0f, 3.0f);
    Vec3f b = Vec3f(4.0f, 5.0f, 6.0f);
    auto c = (a + b) * 0.5f;
    auto d = 2.0 * a - b;
    c += Vec3f(1.0f);
    c.y = 10.0f;
    auto xy = c.xy;
    auto f  = (Vec3f) Vec3i(1, 2, 3);
    float dp = a.Dot(b);
    printf("c=%s d=%s xy=%s f=%s dot=%g\n", c.ToString(), d.ToString(), xy.ToString(),
           f.ToString(), dp);
    printf("sizeof(Vec3f)=%d\n", (int) sizeof(Vec3f));

    Vec3i v = Vec3i(6, 7, 8);
    try {
        Vec3i q = v / Vec3i(0);
        printf("unreachable %s\n", q.ToString());
    } catch (ArithmeticException e) {
        printf("caught ArithmeticException\n");
    }
    return 0;
}
