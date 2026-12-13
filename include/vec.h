/*
 * vec.h — Standard math vectors, colors, and 4x4 matrices for ClassyC
 *
 * Built on the compiler's built-in `vec<T, N>` primitive:
 *   - Exact packed C struct layout (sizeof(Vec3f) == 12, sizeof(Color) == 16)
 *   - Element-wise +, -, *, /, +=, -=, *=, /=, unary -/+, ==, !=
 *   - Scalar broadcast on both sides (v * s, s * v)
 *   - Explicit lane-wise cast: (Vec3f) iv, Vec3f(iv), (Vec4f) rgba8
 *   - Component lvalues .x/.y/.z/.w, .r/.g/.b/.a, read-only swizzles .xy/.rgb
 *   - Bounds-checked indexing v[i]
 *   - Methods: Dot, Cross (3D), LengthSq, SquaredNorm, Length, Norm,
 *              Normalize, Min, Max, Clamp, Lerp, Sum, Count, Zero, One
 *
 * Mat4f follows column-major storage (M[col][row]) matching OpenGL / NanoGUI.
 */
#ifndef CLASSYC_VEC_H
#define CLASSYC_VEC_H

#include <math.h>

/* ---- Typed vector aliases ---- */

typedef vec<float, 2> Vec2f;
typedef vec<float, 3> Vec3f;
typedef vec<float, 4> Vec4f;

typedef vec<double, 2> Vec2d;
typedef vec<double, 3> Vec3d;
typedef vec<double, 4> Vec4d;

typedef vec<int, 2> Vec2i;
typedef vec<int, 3> Vec3i;
typedef vec<int, 4> Vec4i;

typedef vec<unsigned int, 2> Vec2u;
typedef vec<unsigned int, 3> Vec3u;
typedef vec<unsigned int, 4> Vec4u;

typedef vec<unsigned char, 4> Vec4u8;

/* Short default-precision float aliases */
typedef Vec2f Vec2;
typedef Vec3f Vec3;
typedef Vec4f Vec4;

/* ---- Color (RGBA float[4], ABI-compatible with NVGcolor / OpenGL vec4) ---- */

typedef Vec4f Color;

class Colors {
    static Color Rgb(float r, float g, float b) {
        return Color(r, g, b, 1.0f);
    }

    static Color Rgba(float r, float g, float b, float a) {
        return Color(r, g, b, a);
    }

    static Color Rgb8(int r, int g, int b) {
        return Color((float) r / 255.0f, (float) g / 255.0f, (float) b / 255.0f, 1.0f);
    }

    static Color Rgba8(int r, int g, int b, int a) {
        return Color((float) r / 255.0f, (float) g / 255.0f,
                     (float) b / 255.0f, (float) a / 255.0f);
    }

    static Color Gray(float intensity, float alpha) {
        return Color(intensity, intensity, intensity, alpha);
    }

    static Color FromHex(unsigned int rgb) {
        return Color((float) ((rgb >> 16) & 0xFFu) / 255.0f,
                     (float) ((rgb >> 8) & 0xFFu) / 255.0f,
                     (float) (rgb & 0xFFu) / 255.0f,
                     1.0f);
    }

    static Color FromHexA(unsigned int rgba) {
        return Color((float) ((rgba >> 24) & 0xFFu) / 255.0f,
                     (float) ((rgba >> 16) & 0xFFu) / 255.0f,
                     (float) ((rgba >> 8) & 0xFFu) / 255.0f,
                     (float) (rgba & 0xFFu) / 255.0f);
    }

    static float Luminance(Color c) {
        return 0.299f * c.r + 0.587f * c.g + 0.144f * c.b;
    }

    static Color Contrasting(Color c) {
        float l = Luminance(c);
        return l < 0.5f ? Color(1.0f, 1.0f, 1.0f, 1.0f) : Color(0.0f, 0.0f, 0.0f, 1.0f);
    }

    static Vec4u8 ToRgba8(Color c) {
        Color cl = c.Clamp(Color(0.0f), Color(1.0f)) * 255.0f + Color(0.5f);
        return (Vec4u8) cl;
    }

    static Color Black()       { return Color(0.0f, 0.0f, 0.0f, 1.0f); }
    static Color White()       { return Color(1.0f, 1.0f, 1.0f, 1.0f); }
    static Color Red()         { return Color(1.0f, 0.0f, 0.0f, 1.0f); }
    static Color Green()       { return Color(0.0f, 1.0f, 0.0f, 1.0f); }
    static Color Blue()        { return Color(0.0f, 0.0f, 1.0f, 1.0f); }
    static Color Transparent() { return Color(0.0f, 0.0f, 0.0f, 0.0f); }
};

/* ---- Mat4f: Column-major 4x4 float matrix (M[col][row]) ---- */

class Mat4f {
    float M[4][4];

    Mat4f() {
        for (int c = 0; c < 4; c++)
            for (int r = 0; r < 4; r++)
                M[c][r] = 0.0f;
    }

    Mat4f(float diag) {
        for (int c = 0; c < 4; c++)
            for (int r = 0; r < 4; r++)
                M[c][r] = (c == r) ? diag : 0.0f;
    }

    static Mat4f Zero() {
        return Mat4f();
    }

    static Mat4f Identity() {
        return Mat4f(1.0f);
    }

    static Mat4f Scale(Vec3f v) {
        Mat4f res = Mat4f(1.0f);
        res.M[0][0] = v.x;
        res.M[1][1] = v.y;
        res.M[2][2] = v.z;
        return res;
    }

    static Mat4f Translate(Vec3f v) {
        Mat4f res = Mat4f(1.0f);
        res.M[3][0] = v.x;
        res.M[3][1] = v.y;
        res.M[3][2] = v.z;
        return res;
    }

    static Mat4f Rotate(Vec3f axis, float angle) {
        Vec3f a = axis.Normalize();
        float s = (float) sin((double) angle);
        float c = (float) cos((double) angle);
        float t = 1.0f - c;

        Mat4f res = Mat4f(1.0f);
        res.M[0][0] = c + a.x * a.x * t;
        res.M[0][1] = a.y * a.x * t + a.z * s;
        res.M[0][2] = a.z * a.x * t - a.y * s;

        res.M[1][0] = a.x * a.y * t - a.z * s;
        res.M[1][1] = c + a.y * a.y * t;
        res.M[1][2] = a.z * a.y * t + a.x * s;

        res.M[2][0] = a.x * a.z * t + a.y * s;
        res.M[2][1] = a.y * a.z * t - a.x * s;
        res.M[2][2] = c + a.z * a.z * t;
        return res;
    }

    static Mat4f Perspective(float fovY, float nearZ, float farZ, float aspect) {
        float recip = 1.0f / (nearZ - farZ);
        float f = 1.0f / (float) tan((double) fovY * 0.5);

        Mat4f res = Mat4f();
        res.M[0][0] = f / aspect;
        res.M[1][1] = f;
        res.M[2][2] = (farZ + nearZ) * recip;
        res.M[2][3] = -1.0f;
        res.M[3][2] = 2.0f * farZ * nearZ * recip;
        return res;
    }

    static Mat4f Ortho(float left, float right, float bottom, float top,
                       float nearZ, float farZ) {
        Mat4f res = Mat4f(1.0f);
        res.M[0][0] = 2.0f / (right - left);
        res.M[1][1] = 2.0f / (top - bottom);
        res.M[2][2] = 2.0f / (nearZ - farZ);
        res.M[3][0] = (left + right) / (left - right);
        res.M[3][1] = (bottom + top) / (bottom - top);
        res.M[3][2] = (farZ + nearZ) / (nearZ - farZ);
        return res;
    }

    static Mat4f LookAt(Vec3f origin, Vec3f target, Vec3f up) {
        Vec3f f = (target - origin).Normalize();
        Vec3f s = f.Cross(up).Normalize();
        Vec3f u = s.Cross(f);

        Mat4f res = Mat4f(1.0f);
        res.M[0][0] = s.x;  res.M[1][0] = s.y;  res.M[2][0] = s.z;
        res.M[0][1] = u.x;  res.M[1][1] = u.y;  res.M[2][1] = u.z;
        res.M[0][2] = -f.x; res.M[1][2] = -f.y; res.M[2][2] = -f.z;
        res.M[3][0] = -s.Dot(origin);
        res.M[3][1] = -u.Dot(origin);
        res.M[3][2] = f.Dot(origin);
        return res;
    }

    float At(int col, int row) {
        return M[col][row];
    }

    void Set(int col, int row, float val) {
        M[col][row] = val;
    }

    Vec4f GetCol(int col) {
        return Vec4f(M[col][0], M[col][1], M[col][2], M[col][3]);
    }

    void SetCol(int col, Vec4f v) {
        M[col][0] = v.x;
        M[col][1] = v.y;
        M[col][2] = v.z;
        M[col][3] = v.w;
    }

    Vec4f GetRow(int row) {
        return Vec4f(M[0][row], M[1][row], M[2][row], M[3][row]);
    }

    void SetRow(int row, Vec4f v) {
        M[0][row] = v.x;
        M[1][row] = v.y;
        M[2][row] = v.z;
        M[3][row] = v.w;
    }

    Mat4f Transpose() {
        Mat4f res = Mat4f();
        for (int c = 0; c < 4; c++)
            for (int r = 0; r < 4; r++)
                res.M[c][r] = M[r][c];
        return res;
    }

    Mat4f Mul(Mat4f b) {
        Mat4f res;
        for (int c = 0; c < 4; c++) {
            for (int r = 0; r < 4; r++) {
                res.M[c][r] = M[0][r] * b.M[c][0]
                            + M[1][r] * b.M[c][1]
                            + M[2][r] * b.M[c][2]
                            + M[3][r] * b.M[c][3];
            }
        }
        return res;
    }

    Vec4f Transform(Vec4f v) {
        return Vec4f(
            M[0][0] * v.x + M[1][0] * v.y + M[2][0] * v.z + M[3][0] * v.w,
            M[0][1] * v.x + M[1][1] * v.y + M[2][1] * v.z + M[3][1] * v.w,
            M[0][2] * v.x + M[1][2] * v.y + M[2][2] * v.z + M[3][2] * v.w,
            M[0][3] * v.x + M[1][3] * v.y + M[2][3] * v.z + M[3][3] * v.w
        );
    }

    Vec3f TransformPoint(Vec3f p) {
        float x = M[0][0] * p.x + M[1][0] * p.y + M[2][0] * p.z + M[3][0];
        float y = M[0][1] * p.x + M[1][1] * p.y + M[2][1] * p.z + M[3][1];
        float z = M[0][2] * p.x + M[1][2] * p.y + M[2][2] * p.z + M[3][2];
        float w = M[0][3] * p.x + M[1][3] * p.y + M[2][3] * p.z + M[3][3];
        if (w != 0.0f && w != 1.0f) {
            float iw = 1.0f / w;
            return Vec3f(x * iw, y * iw, z * iw);
        }
        return Vec3f(x, y, z);
    }

    Vec3f TransformDir(Vec3f d) {
        return Vec3f(
            M[0][0] * d.x + M[1][0] * d.y + M[2][0] * d.z,
            M[0][1] * d.x + M[1][1] * d.y + M[2][1] * d.z,
            M[0][2] * d.x + M[1][2] * d.y + M[2][2] * d.z
        );
    }

    String ToString() {
        return f"Mat4f([{M[0][0]}, {M[1][0]}, {M[2][0]}, {M[3][0]}], "
             + f"[{M[0][1]}, {M[1][1]}, {M[2][1]}, {M[3][1]}], "
             + f"[{M[0][2]}, {M[1][2]}, {M[2][2]}, {M[3][2]}], "
             + f"[{M[0][3]}, {M[1][3]}, {M[2][3]}, {M[3][3]}])";
    }
};

#endif /* CLASSYC_VEC_H */
