// @expect: pass
/* classy-vec.cy — built-in vec<T, N>, Color/Colors, Mat4f, and bool literals.
 *
 * Run:
 *   ./bin/classyc -I include examples/classy-vec.cy -eg
 */

#include <stdio.h>
#include <math.h>
#include "vec.h"

static bool approx(float a, float b) {
    float d = a - b;
    return (d < 0.0f ? -d : d) < 1e-4f;
}

int main() {
    printf("=== ClassyC vec<T, N>, Color, and Mat4f ===\n\n");

    // 1. Construction, element-wise ops, scalar broadcast, and f-string formatting
    Vec3f pos = Vec3f(1.0f, 2.0f, 3.0f);
    Vec3f vel = Vec3f(0.5f, -1.0f, 2.0f);
    Vec3f next = pos + vel * 2.0f;
    printf("pos  = %s\n", f"{pos}");
    printf("vel  = %s\n", f"{vel}");
    printf("next = %s  (len=%.3f)\n", f"{next}", next.Length());

    // 2. Swizzles, component aliases, and lane-wise casts
    Vec2f xz = next.xz;
    Vec3f rev = next.zyx;
    Vec3i grid = (Vec3i) next;
    Vec3f back = Vec3f(grid);
    printf("xz   = %s, zyx = %s, grid = %s, back = %s\n",
           f"{xz}", f"{rev}", f"{grid}", f"{back}");

    // 3. Vector math: Dot, Cross, Normalize, Lerp, Clamp
    Vec3f right = Vec3f(1.0f, 0.0f, 0.0f);
    Vec3f up    = Vec3f(0.0f, 1.0f, 0.0f);
    Vec3f fwd   = right.Cross(up);
    Vec3f mid   = right.Lerp(up, 0.5f).Normalize();
    printf("right x up = %s, dot = %.1f, diag = %s\n",
           f"{fwd}", right.Dot(up), f"{mid}");

    // 4. Colors (Vec4f) and packed 8-bit pixels (Vec4u8)
    Color brand = Colors.FromHex(0x336699u);
    Color text  = Colors.Contrasting(brand);
    Vec4u8 px   = Colors.ToRgba8(brand);
    printf("brand = %s  rgba8 = %s  lum = %.3f  text = %s\n",
           f"{brand}", f"{px}", Colors.Luminance(brand), f"{text}");

    // 5. Column-major Mat4f transform pipeline
    Mat4f model = Mat4f.Translate(Vec3f(10.0f, 0.0f, -5.0f))
                       .Mul(Mat4f.Scale(Vec3f(2.0f, 2.0f, 2.0f)));
    Vec3f p_world = model.TransformPoint(Vec3f(1.0f, 2.0f, 3.0f));
    Vec3f n_world = model.TransformDir(Vec3f(0.0f, 1.0f, 0.0f)).Normalize();
    printf("world point = %s, world normal = %s\n", f"{p_world}", f"{n_world}");
    printf("model matrix = %s\n", f"{model}");

    // 6. Verify exact C-compatible memory layout and math results
    bool ok = true;
    ok = ok && (sizeof(Vec3f) == 12 && sizeof(Vec4u8) == 4 && sizeof(Mat4f) == 64);
    ok = ok && approx(next.x, 2.0f) && approx(next.y, 0.0f) && approx(next.z, 7.0f);
    ok = ok && approx(fwd.z, 1.0f) && approx(mid.Length(), 1.0f);
    ok = ok && (px.r == 0x33 && px.g == 0x66 && px.b == 0x99 && px.a == 255);
    ok = ok && approx(p_world.x, 12.0f) && approx(p_world.y, 4.0f) && approx(p_world.z, 1.0f);
    ok = ok && approx(n_world.y, 1.0f);

    printf("\nAll vector checks: %s\n", ok ? "PASS" : "FAIL");
    return ok ? 0 : 1;
}
