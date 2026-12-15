/* val-091-bool-and-vec.cy — validates built-in true/false booleans,
 * built-in vec<T, N> math vectors, and include/vec.h (Color, Colors, Mat4f).
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-091-bool-and-vec.cy -eg
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "vec.h"
#include "dict_types.h"

/* Tested BEFORE #include "list.h" (which pulls in <stdbool.h>): proves true
   and false are compiler built-ins of type bool, and C11 local shadowing works. */
_Static_assert(true == 1 && false == 0, "true/false compile-time constants");

int builtin_bool_tests() {
    bool t = true;
    bool f = false;
    auto at = true;
    auto af = false;
    if (!(t && !f)) return 0;
    if (sizeof(at) != sizeof(bool) || sizeof(af) != sizeof(bool)) return 0;
    if ((int)at != 1 || (int)af != 0) return 0;
    dict d = { "ok": true, "bad": false };
    defer delete d;
    String dj = d.Json();
    if (dj != "{\"ok\":true,\"bad\":false}") return 0;
    return 1;
}

int shadow_bool_test() {
    int true = 42;
    int false = 99;
    return true + false;
}

#include "list.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

int near(float a, float b) {
    float d = a - b;
    if (d < 0.0f) d = -d;
    return d < 1e-4f;
}

int near_d(double a, double b) {
    double d = a - b;
    if (d < 0.0) d = -d;
    return d < 1e-6;
}

int near3(Vec3f a, Vec3f b) {
    return near(a.x, b.x) && near(a.y, b.y) && near(a.z, b.z);
}

int near4(Vec4f a, Vec4f b) {
    return near(a.x, b.x) && near(a.y, b.y) && near(a.z, b.z) && near(a.w, b.w);
}

/* Compile-time layout assertions: exact C struct packing */
_Static_assert(sizeof(Vec2f) == 8, "Vec2f must be 8 bytes");
_Static_assert(sizeof(Vec3f) == 12, "Vec3f must be 12 bytes");
_Static_assert(sizeof(Vec4f) == 16, "Vec4f must be 16 bytes");
_Static_assert(sizeof(Color) == 16, "Color must be 16 bytes");
_Static_assert(sizeof(Vec2d) == 16, "Vec2d must be 16 bytes");
_Static_assert(sizeof(Vec3d) == 24, "Vec3d must be 24 bytes");
_Static_assert(sizeof(Vec3i) == 12, "Vec3i must be 12 bytes");
_Static_assert(sizeof(Vec4u8) == 4, "Vec4u8 must be 4 bytes");
_Static_assert(sizeof(Mat4f) == 64, "Mat4f must be 64 bytes");

class Particle {
    Vec3f Pos;
    Vec3f Vel;
    Color Tint;

    Particle(Vec3f p, Vec3f v, Color c) {
        Pos = p;
        Vel = v;
        Tint = c;
    }

    void Step(float dt) {
        Pos += Vel * dt;
    }
};

Vec3f reflect(Vec3f v, Vec3f n) {
    return v - 2.0f * v.Dot(n) * n;
}

int main() {
    printf("=== 1. Built-in true / false ===\n");
    check(builtin_bool_tests() == 1, "built-in true/false (bool, auto, dict JSON) without <stdbool.h>");
    check(shadow_bool_test() == 141, "C11 local shadowing of true/false without <stdbool.h>");
    bool t_after = true;
    bool f_after = false;
    check(t_after && !f_after, "true/false still work after <stdbool.h> is included");

    printf("=== 2. vec<T, N> constructors & layout ===\n");
    Vec3f z;
    Vec3f splat = Vec3f(2.5f);
    Vec3f a = Vec3f(1.0f, 2.0f, 3.0f);
    Vec2f xy = Vec2f(4.0f, 5.0f);
    Vec3f from_xy = Vec3f(xy, 6.0f);
    Vec4f from_xyz = Vec4f(a, 1.0f);
    Vec4f from_2 = Vec4f(xy, 7.0f, 8.0f);
    check(near3(z, Vec3f(0.0f, 0.0f, 0.0f)), "default ctor zero-inits");
    check(near3(splat, Vec3f(2.5f, 2.5f, 2.5f)), "splat ctor");
    check(near3(from_xy, Vec3f(4.0f, 5.0f, 6.0f)), "Vec3f(Vec2f, float) ctor");
    check(near4(from_xyz, Vec4f(1.0f, 2.0f, 3.0f, 1.0f)), "Vec4f(Vec3f, float) ctor");
    check(near4(from_2, Vec4f(4.0f, 5.0f, 7.0f, 8.0f)), "Vec4f(Vec2f, float, float) ctor");

    printf("=== 3. Arithmetic, scalar broadcast, unary, compound ===\n");
    Vec3f b = Vec3f(4.0f, 5.0f, 6.0f);
    check(near3(a + b, Vec3f(5.0f, 7.0f, 9.0f)), "vec + vec");
    check(near3(b - a, Vec3f(3.0f, 3.0f, 3.0f)), "vec - vec");
    check(near3(a * b, Vec3f(4.0f, 10.0f, 18.0f)), "vec * vec");
    check(near3(b / Vec3f(2.0f, 5.0f, 3.0f), Vec3f(2.0f, 1.0f, 2.0f)), "vec / vec");
    check(near3(a * 2.0f, Vec3f(2.0f, 4.0f, 6.0f)), "vec * scalar");
    check(near3(2.0 * a, Vec3f(2.0f, 4.0f, 6.0f)), "scalar * vec (double->float)");
    check(near3(10.0f - a, Vec3f(9.0f, 8.0f, 7.0f)), "scalar - vec");
    check(near3(12.0f / Vec3f(2.0f, 3.0f, 4.0f), Vec3f(6.0f, 4.0f, 3.0f)), "scalar / vec");
    check(near3(-a, Vec3f(-1.0f, -2.0f, -3.0f)), "unary -vec");
    check(near3(+a, Vec3f(1.0f, 2.0f, 3.0f)), "unary +vec");

    Vec3f acc = Vec3f(1.0f, 2.0f, 3.0f);
    acc += Vec3f(10.0f, 20.0f, 30.0f);
    acc *= 0.5f;
    acc -= 1.0f;
    acc /= 2.0f;
    check(near3(acc, Vec3f(2.25f, 5.0f, 7.75f)), "compound += *= -= /=");
    Vec3f self = Vec3f(1.0f, 2.0f, 3.0f);
    self += self;
    check(near3(self, Vec3f(2.0f, 4.0f, 6.0f)), "self-aliased v += v");

    Vec3i ia = Vec3i(10, -20, 30);
    Vec3i ib = Vec3i(3, 5, -6);
    check(ia + ib == Vec3i(13, -15, 24), "Vec3i +");
    check(ia / ib == Vec3i(3, -4, -5), "Vec3i signed /");
    check(-ib == Vec3i(-3, -5, 6), "Vec3i unary -");

    printf("=== 4. Explicit casts (vec<U, N>) v and Vec3f(iv) ===\n");
    Vec3i iv = Vec3i(3, -4, 5);
    auto fv1 = (Vec3f) iv;
    auto fv2 = Vec3f(iv);
    auto dv1 = (Vec3d) fv1;
    Vec4u8 rgba8 = Vec4u8(255, 128, 64, 0);
    auto col = (Vec4f) rgba8 / 255.0f;
    auto splat_cast = (Vec3f) 7;
    check(near3(fv1, Vec3f(3.0f, -4.0f, 5.0f)), "(Vec3f) Vec3i cast");
    check(near3(fv2, Vec3f(3.0f, -4.0f, 5.0f)), "Vec3f(Vec3i) ctor cast");
    check(near_d(dv1.x, 3.0) && near_d(dv1.y, -4.0) && near_d(dv1.z, 5.0), "(Vec3d) Vec3f cast");
    check(near(col.r, 1.0f) && near(col.g, 128.0f / 255.0f) && near(col.b, 64.0f / 255.0f) && near(col.a, 0.0f),
          "(Vec4f) Vec4u8 unsigned cast");
    check(near3(splat_cast, Vec3f(7.0f, 7.0f, 7.0f)), "(Vec3f) scalar splat cast");

    printf("=== 5. Components, swizzles, indexing, exceptions ===\n");
    Vec4f p = Vec4f(1.0f, 2.0f, 3.0f, 4.0f);
    p.y = 20.0f;
    p.a = 40.0f;
    p[2] = 30.0f;
    Vec4f *pp = &p;
    pp.x = 10.0f;
    pp->z = 35.0f;
    check(near4(p, Vec4f(10.0f, 20.0f, 35.0f, 40.0f)), "component/index lvalues (val + ptr)");
    auto sw_xy = p.xy;
    auto sw_rgb = p.rgb;
    auto sw_rev = p.wzyx;
    auto sw_dup = p.xxz;
    auto sw_chain = (a + b).zyx;
    check(near(sw_xy.x, 10.0f) && near(sw_xy.y, 20.0f), ".xy swizzle");
    check(near3(sw_rgb, Vec3f(10.0f, 20.0f, 35.0f)), ".rgb swizzle");
    check(near4(sw_rev, Vec4f(40.0f, 35.0f, 20.0f, 10.0f)), ".wzyx swizzle");
    check(near3(sw_dup, Vec3f(10.0f, 10.0f, 35.0f)), ".xxz repeated-lane swizzle");
    check(near3(sw_chain, Vec3f(9.0f, 7.0f, 5.0f)), "chained (a+b).zyx swizzle");

    int caught_oob = 0;
    try {
        int bad = 4;
        float x = p[bad];
        (void) x;
    } catch (OutOfBoundsException e) {
        caught_oob = 1;
    }
    check(caught_oob == 1, "v[i] out-of-bounds throws OutOfBoundsException");

    int caught_div0 = 0;
    try {
        Vec3i zero_lane = Vec3i(1, 0, 2);
        Vec3i q = Vec3i(10, 20, 30) / zero_lane;
        (void) q;
    } catch (ArithmeticException e) {
        caught_div0 = 1;
    }
    check(caught_div0 == 1, "integer vec / 0 throws ArithmeticException");

    printf("=== 6. Equality & IEEE float edge cases ===\n");
    Vec3f neg0 = Vec3f(-0.0f, 0.0f, 1.0f);
    Vec3f pos0 = Vec3f(0.0f, -0.0f, 1.0f);
    bool eq_val = (neg0 == pos0);
    bool ne_val = (neg0 != pos0);
    check(eq_val && !ne_val, "-0.0 == +0.0 value mode");
    int eq_br = 0;
    if (neg0 == pos0) eq_br = 1;
    check(eq_br == 1, "-0.0 == +0.0 branch mode");
    float zf = 0.0f;
    float nanf = zf / zf;
    Vec3f vnan = Vec3f(nanf, 1.0f, 2.0f);
    check(!(vnan == vnan) && (vnan != vnan), "NaN != NaN IEEE equality");

    printf("=== 7. Built-in vector methods ===\n");
    Vec3f ux = Vec3f(1.0f, 0.0f, 0.0f);
    Vec3f uy = Vec3f(0.0f, 1.0f, 0.0f);
    check(near(a.Dot(b), 32.0f), "Dot");
    check(near3(ux.Cross(uy), Vec3f(0.0f, 0.0f, 1.0f)), "Cross");
    Vec3f v34 = Vec3f(3.0f, 4.0f, 0.0f);
    check(near(v34.LengthSq(), 25.0f) && near(v34.SquaredNorm(), 25.0f), "LengthSq/SquaredNorm");
    check(near(v34.Length(), 5.0f) && near(v34.Norm(), 5.0f), "Length/Norm");
    check(near3(v34.Normalize(), Vec3f(0.6f, 0.8f, 0.0f)), "Normalize");
    check(near3(Vec3f.Zero().Normalize(), Vec3f.Zero()), "Normalize(Zero) safe");
    check(near(a.Sum(), 6.0f) && a.Count() == 3, "Sum & Count");
    check(near3(Vec3f(1.0f, 5.0f, 3.0f).Min(Vec3f(4.0f, 2.0f, 6.0f)), Vec3f(1.0f, 2.0f, 3.0f)), "Min");
    check(near3(Vec3f(1.0f, 5.0f, 3.0f).Max(Vec3f(4.0f, 2.0f, 6.0f)), Vec3f(4.0f, 5.0f, 6.0f)), "Max");
    check(near3(Vec3f(-2.0f, 0.5f, 3.0f).Clamp(Vec3f.Zero(), Vec3f.One()), Vec3f(0.0f, 0.5f, 1.0f)), "Clamp");
    check(near3(Vec3f.Zero().Lerp(Vec3f(10.0f, 20.0f, 30.0f), 0.25f), Vec3f(2.5f, 5.0f, 7.5f)), "Zero().Lerp()");
    check(near3(reflect(Vec3f(1.0f, -1.0f, 0.0f), Vec3f(0.0f, 1.0f, 0.0f)), Vec3f(1.0f, 1.0f, 0.0f)),
          "function taking/returning Vec3f");

    printf("=== 8. Class fields, List<Vec3f>, loop temp stability ===\n");
    Particle pt = Particle(Vec3f(1.0f, 2.0f, 3.0f), Vec3f(10.0f, -5.0f, 0.0f), Colors.Red());
    pt.Step(0.5f);
    check(near3(pt.Pos, Vec3f(6.0f, -0.5f, 3.0f)), "Particle class with Vec3f fields");

    List<Vec3f> pts;
    pts.Add(Vec3f(1.0f, 2.0f, 3.0f));
    pts.Add(Vec3f(4.0f, 5.0f, 6.0f));
    check(pts.Count() == 2 && near3(pts[1], Vec3f(4.0f, 5.0f, 6.0f)), "List<Vec3f>");

    Vec3f loop_sum = Vec3f.Zero();
    for (int i = 0; i < 100000; i++) {
        loop_sum = loop_sum + Vec3f(0.001f, 0.002f, 0.003f);
    }
    check(loop_sum.x > 99.0f && loop_sum.x < 101.0f && loop_sum.z > 299.0f && loop_sum.z < 301.0f,
          "100k loop iterations frame-temp stability");

    printf("=== 9. Color & Colors ===\n");
    Color hex = Colors.FromHex(0xFF8040u);
    check(near(hex.r, 1.0f) && near(hex.g, 128.0f / 255.0f) && near(hex.b, 64.0f / 255.0f) && near(hex.a, 1.0f),
          "Colors.FromHex");
    Color dark = Colors.Rgb8(20, 30, 40);
    Color light = Colors.Rgb8(240, 240, 220);
    check(Colors.Contrasting(dark) == Colors.White(), "Colors.Contrasting(dark) == White");
    check(Colors.Contrasting(light) == Colors.Black(), "Colors.Contrasting(light) == Black");
    Vec4u8 back8 = Colors.ToRgba8(Color(1.0f, 0.5f, 0.0f, 1.0f));
    check(back8.r == 255 && (back8.g == 128 || back8.g == 127) && back8.b == 0 && back8.a == 255,
          "Colors.ToRgba8");
    Color blended = Colors.Red().Lerp(Colors.Blue(), 0.5f);
    check(near4(blended, Color(0.5f, 0.0f, 0.5f, 1.0f)), "Color.Lerp");

    printf("=== 10. Mat4f ===\n");
    Mat4f id = Mat4f.Identity();
    check(near3(id.TransformPoint(Vec3f(1.0f, 2.0f, 3.0f)), Vec3f(1.0f, 2.0f, 3.0f)), "Mat4f.Identity");

    Mat4f tr = Mat4f.Translate(Vec3f(10.0f, 20.0f, 30.0f));
    Mat4f sc = Mat4f.Scale(Vec3f(2.0f, 3.0f, 4.0f));
    Mat4f trs = tr.Mul(sc);
    check(near3(trs.TransformPoint(Vec3f(1.0f, 2.0f, 3.0f)), Vec3f(12.0f, 26.0f, 42.0f)),
          "Translate * Scale TransformPoint");
    check(near3(trs.TransformDir(Vec3f(1.0f, 2.0f, 3.0f)), Vec3f(2.0f, 6.0f, 12.0f)),
          "Translate * Scale TransformDir ignores translation");

    float half_pi = 1.57079632679f;
    Mat4f rz = Mat4f.Rotate(Vec3f(0.0f, 0.0f, 1.0f), half_pi);
    check(near3(rz.TransformPoint(Vec3f(1.0f, 0.0f, 0.0f)), Vec3f(0.0f, 1.0f, 0.0f)),
          "Rotate 90deg around Z");

    Mat4f la = Mat4f.LookAt(Vec3f(0.0f, 0.0f, 5.0f), Vec3f(0.0f, 0.0f, 0.0f), Vec3f(0.0f, 1.0f, 0.0f));
    check(near3(la.TransformPoint(Vec3f(0.0f, 0.0f, 0.0f)), Vec3f(0.0f, 0.0f, -5.0f)),
          "LookAt origin->target maps to -Z");

    Mat4f ortho = Mat4f.Ortho(0.0f, 800.0f, 0.0f, 600.0f, -1.0f, 1.0f);
    check(near3(ortho.TransformPoint(Vec3f(400.0f, 300.0f, 0.0f)), Vec3f(0.0f, 0.0f, 0.0f)),
          "Ortho center maps to (0,0,0)");
    check(near3(ortho.TransformPoint(Vec3f(800.0f, 600.0f, 0.0f)), Vec3f(1.0f, 1.0f, 0.0f)),
          "Ortho top-right maps to (1,1,0)");

    Mat4f persp = Mat4f.Perspective(half_pi, 0.1f, 100.0f, 1.0f);
    Vec4f clip = persp.Transform(Vec4f(0.0f, 0.0f, -0.1f, 1.0f));
    check(near(clip.z / clip.w, -1.0f), "Perspective near plane maps to NDC -1");

    Mat4f mt = tr.Transpose();
    check(near4(mt.GetRow(3), Vec4f(10.0f, 20.0f, 30.0f, 1.0f)), "Transpose + GetRow");

    printf("\nSummary: %d passed, %d failed\n", passed, failed);
    return failed;
}
