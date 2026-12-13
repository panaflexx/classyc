/* bench-vec.cy — cost of built-in vec<T, N> operations and Mat4f transforms.
 *
 * Compares a plain C scalar baseline against vec<T, N> and Mat4f hot loops:
 *   A. C scalar 3-float integrate      baseline (x += vx * dt; y += ...; z += ...)
 *   B. Vec3f binary (p = p + v * dt)   element-wise * and + (frame-temp reuse)
 *   C. Vec3f compound (p += step)      in-place lane update
 *   D. Vec3f Dot + Cross               method calls on by-value vectors
 *   E. Vec3f Normalize                 LengthSq + sqrt + lane divide
 *   F. Vec4u8 -> Vec4f cast + swizzle  (Vec4f) px * inv255, .rgb
 *   G. Particle step (10k Vec3f array) pos[i] += vel[i] * dt
 *   H. Mat4f.TransformPoint (10k)      vertex transform hot loop
 *   I. Mat4f.Mul                       4x4 matrix multiply
 *
 * Run: classyc -I include -O2 cy-bench/bench-vec.cy -eg
 */
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <time.h>
#include "vec.h"

#ifndef BENCH_N
#define BENCH_N 20000000
#endif

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1.0e6;
}

int failures = 0;
void expect_near(double got, double want, double tol, const char *what) {
    double d = got - want;
    if (d < 0.0) d = -d;
    if (d > tol) {
        printf("  !! CHECK FAILED: %s (got %.4f, want %.4f, diff %.4f)\n", what, got, want, d);
        failures++;
    }
}

void row(const char *name, double ms, long n) {
    printf("  %-34s %8.1f ms  %6.2f ns/op\n", name, ms, ms * 1.0e6 / (double) n);
}

int main() {
    long n = BENCH_N;
    double t0;
    printf("=== vec<T, N> & Mat4f bench  (N=%ld) ===\n", n);

    float dt = 0.016f;
    float vx = 1.25f, vy = -0.5f, vz = 0.75f;

    /* A. Plain C scalar baseline */
    float px = 0.0f, py = 0.0f, pz = 0.0f;
    t0 = now_ms();
    for (long i = 0; i < n; i++) {
        px = px + vx * dt;
        py = py + vy * dt;
        pz = pz + vz * dt;
    }
    row("A. C scalar 3-float integrate", now_ms() - t0, n);
    double ref_sum = (double) px + (double) py + (double) pz;

    /* B. Vec3f binary (p = p + v * dt) */
    Vec3f p = Vec3f.Zero();
    Vec3f v = Vec3f(vx, vy, vz);
    t0 = now_ms();
    for (long i = 0; i < n; i++) {
        p = p + v * dt;
    }
    row("B. Vec3f binary (p = p + v * dt)", now_ms() - t0, n);
    expect_near((double) p.Sum(), ref_sum, 1.0, "B");

    /* C. Vec3f compound (p += step) */
    Vec3f p2 = Vec3f.Zero();
    Vec3f step = v * dt;
    t0 = now_ms();
    for (long i = 0; i < n; i++) {
        p2 += step;
    }
    row("C. Vec3f compound (p += step)", now_ms() - t0, n);
    expect_near((double) p2.Sum(), ref_sum, 1.0, "C");

    /* D. Vec3f Dot + Cross */
    long n_dc = n / 4;
    Vec3f a = Vec3f(1.0f, 2.0f, 3.0f);
    Vec3f b = Vec3f(4.0f, -1.0f, 2.0f);
    float dsum = 0.0f;
    t0 = now_ms();
    for (long i = 0; i < n_dc; i++) {
        Vec3f cr = a.Cross(b);
        dsum += cr.Dot(a);
        a.x += 0.0001f;
    }
    row("D. Vec3f Cross + Dot", now_ms() - t0, n_dc);
    /* (a x b) . a == 0 up to floating-point rounding */
    expect_near((double) dsum, 0.0, 5.0, "D");

    /* E. Vec3f Normalize */
    long n_norm = n / 4;
    Vec3f nv = Vec3f(3.0f, 4.0f, 12.0f);
    double nsum = 0.0;
    t0 = now_ms();
    for (long i = 0; i < n_norm; i++) {
        Vec3f u = nv.Normalize();
        nsum += (double) u.z;
    }
    row("E. Vec3f Normalize", now_ms() - t0, n_norm);
    expect_near(nsum, (double) n_norm * (12.0 / 13.0), (double) n_norm * 1e-5, "E");

    /* F. Vec4u8 -> Vec4f cast + scale + .rgb swizzle */
    long n_px = n / 2;
    Vec4u8 px8 = Vec4u8(255, 128, 64, 255);
    float inv255 = 1.0f / 255.0f;
    Vec3f cacc = Vec3f.Zero();
    t0 = now_ms();
    for (long i = 0; i < n_px; i++) {
        Color c = (Color) px8 * inv255;
        cacc += c.rgb;
    }
    row("F. Vec4u8->Color cast + .rgb", now_ms() - t0, n_px);
    expect_near((double) cacc.x, (double) n_px, (double) n_px * 0.02, "F");

    /* G. Particle array step: 10,000 Vec3f particles x 500 frames = 5M ops */
    int np = 10000;
    int frames = 500;
    Vec3f *pos = (Vec3f *) malloc((size_t) np * sizeof(Vec3f));
    Vec3f *vel = (Vec3f *) malloc((size_t) np * sizeof(Vec3f));
    for (int i = 0; i < np; i++) {
        pos[i] = Vec3f((float) i * 0.01f, 0.0f, 0.0f);
        vel[i] = Vec3f(1.0f, 2.0f, -1.0f);
    }
    t0 = now_ms();
    for (int f = 0; f < frames; f++) {
        for (int i = 0; i < np; i++) {
            pos[i] += vel[i] * dt;
        }
    }
    row("G. Particle step (10k x 500)", now_ms() - t0, (long) np * frames);
    expect_near((double) pos[0].y, 2.0 * (double) dt * (double) frames, 0.1, "G");

    /* H. Mat4f.TransformPoint over 10,000 vertices x 200 passes = 2M transforms */
    int vpasses = 200;
    Mat4f mvp = Mat4f.Translate(Vec3f(10.0f, -5.0f, 2.0f))
                    .Mul(Mat4f.Rotate(Vec3f(0.0f, 1.0f, 0.0f), 0.5f))
                    .Mul(Mat4f.Scale(Vec3f(2.0f, 2.0f, 2.0f)));
    Vec3f *out = (Vec3f *) malloc((size_t) np * sizeof(Vec3f));
    t0 = now_ms();
    for (int f = 0; f < vpasses; f++) {
        for (int i = 0; i < np; i++) {
            out[i] = mvp.TransformPoint(pos[i]);
        }
    }
    row("H. Mat4f.TransformPoint (10k x 200)", now_ms() - t0, (long) np * vpasses);
    Vec3f check_pt = mvp.TransformPoint(pos[0]);
    expect_near((double) out[0].x, (double) check_pt.x, 1e-3, "H");

    free(out);
    free(vel);
    free(pos);

    /* I. Mat4f.Mul chain (exact binary step 0.0625f avoids float rounding drift) */
    long n_mat = 2000000;
    Mat4f m1 = Mat4f.Translate(Vec3f(0.0625f, 0.0f, 0.0f));
    Mat4f macc = Mat4f.Identity();
    t0 = now_ms();
    for (long i = 0; i < n_mat; i++) {
        macc = macc.Mul(m1);
    }
    row("I. Mat4f.Mul (4x4 multiply)", now_ms() - t0, n_mat);
    expect_near((double) macc.At(3, 0), (double) n_mat * 0.0625, 0.5, "I");

    if (failures == 0) printf("OK\n");
    return failures;
}
