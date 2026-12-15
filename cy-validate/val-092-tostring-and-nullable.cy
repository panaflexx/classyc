/* val-092-tostring-and-nullable.cy — validates:
 *   1. Automatic .ToString() in f"{obj}", f"{obj:spec}", and String + obj
 *      (values, pointers, null pointers -> "null", virtual overrides, vec, Mat4f)
 *   2. Nullable value types T? (int?, double?, bool?, String?, Vec3f?, Point?):
 *      default null, = null / = NULL / = 0, HasValue, Value (+ NullException),
 *      GetValueOrDefault, ??, == / !=, casts (T?) / (T), ?., functions,
 *      List<int?>, f"{opt}", and coexistence with lenient dict bind `(T)? d`.
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-092-tostring-and-nullable.cy -eg
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "vec.h"
#include "dict_types.h"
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

class Point {
    int X, Y;
    Point() { X = 0; Y = 0; }
    Point(int x, int y) { X = x; Y = y; }
    String ToString() { return f"({X}, {Y})"; }
};

class Shape {
    virtual String ToString() { return "Shape"; }
};

class Circle : Shape {
    int R;
    Circle(int r) { R = r; }
    override String ToString() { return f"Circle(r={R})"; }
};

class BaseItem {
    String Name;
    BaseItem(String n) { Name = n; }
    String ToString() { return f"Item:{Name}"; }
};

class SubItem : BaseItem {
    SubItem(String n) : base(n) {}
};

class BindCfg {
    String Host;
    int Port;
};

int g_calls = 0;
Shape *get_shape(Shape *s) { g_calls++; return s; }
int expensive_default() { g_calls++; return 999; }

int? find_first(int *arr, int n, int target) {
    for (int i = 0; i < n; i++) {
        if (arr[i] == target) return i;
    }
    return null;
}

Vec3f? maybe_hit(bool hit) {
    if (hit) return Vec3f(1.0f, 2.0f, 3.0f);
    return null;
}

int score_or_zero(int? s) {
    return s ?? 0;
}

int main() {
    printf("=== 1. Automatic f\"{obj}\" .ToString() ===\n");
    Point p = Point(3, 4);
    Point *pp = &p;
    Point *np = null;
    check(f"{p}" == "(3, 4)", "f\"{value}\" calls ToString()");
    check(f"{pp}" == "(3, 4)", "f\"{ptr}\" calls ToString()");
    check(f"{np}" == "null", "f\"{null_ptr}\" produces \"null\"");
    check(("pt=" + p) == "pt=(3, 4)", "String + obj calls ToString()");
    check(f"[{p:-10s}]" == "[(3, 4)    ]", "f\"{obj:-10s}\" formats ToString()");
    check(f"[{np:6s}]" == "[  null]", "f\"{null_ptr:6s}\" formats \"null\"");

    Shape *sh = new Circle(5);
    defer delete sh;
    Shape *nsh = null;
    check(f"{sh}" == "Circle(r=5)", "virtual ToString() override dispatch");
    check(f"{nsh}" == "null", "null polymorphic pointer -> \"null\"");

    g_calls = 0;
    String s_once = f"{get_shape(sh)}";
    check(s_once == "Circle(r=5)" && g_calls == 1, "f\"{call()}\" evaluates receiver once");

    SubItem sub = SubItem("bolt");
    check(f"{sub}" == "Item:bolt", "inherited ToString() on derived class");

    Vec3f v3 = Vec3f(1.0f, 2.5f, 3.0f);
    Vec3i vi = Vec3i(7, -8, 9);
    Vec4u8 u8 = Vec4u8(255, 128, 64, 0);
    Mat4f id = Mat4f.Identity();
    check(f"{v3}" == "(1, 2.5, 3)", "Vec3f.ToString() in f-string");
    check(f"{vi}" == "(7, -8, 9)", "Vec3i.ToString() in f-string");
    check(f"{u8}" == "(255, 128, 64, 0)", "Vec4u8.ToString() prints numeric lanes");
    check(f"{id}".StartsWith("Mat4f([1, 0, 0, 0]"), "Mat4f.ToString() in f-string");

    printf("=== 2. Nullable primitives (int?, double?, bool?, String?) ===\n");
    int? a;
    int? b = null;
    int? c = NULL;
    int? z = 0;
    int? v = 42;
    check(!a.HasValue && !b.HasValue && !c.HasValue, "default / null / NULL have HasValue==false");
    check(z.HasValue && z.Value == 0, "int? z = 0 is NON-null zero");
    check(v.HasValue && v.Value == 42, "int? v = 42 has Value==42");
    check(a == null && b == null && c == null && null == a, "null == checks");
    check(z != null && v != null && null != v, "non-null != null checks");
    check(a == b && !(a == z) && z == 0 && 0 == z && v == 42 && v != 41, "nullable == / != with T? and T");

    int? w = 42;
    check(v == w && !(v != w), "two equal non-null T? compare equal");
    w = 99;
    check(v != w && w.Value == 99, "reassignment to new value");
    w = null;
    check(!w.HasValue && w == null && w == a, "reassignment back to null");

    check(a.GetValueOrDefault() == 0, "null.GetValueOrDefault() == 0");
    check(a.GetValueOrDefault(-1) == -1, "null.GetValueOrDefault(-1) == -1");
    check(v.GetValueOrDefault(-1) == 42, "val.GetValueOrDefault(-1) == 42");

    int caught_null = 0;
    try {
        int bad = a.Value;
        (void) bad;
    } catch (NullException e) {
        caught_null = 1;
    }
    check(caught_null == 1, "null.Value throws NullException");

    int caught_cast = 0;
    try {
        int bad2 = (int) a;
        (void) bad2;
    } catch (NullException e) {
        caught_cast = 1;
    }
    check(caught_cast == 1, "(int) null_opt throws NullException");
    check((int) v == 42 && (double) v == 42.0, "unwrap cast (int) / (double) on non-null");

    int? cast_val = (int?) 77;
    int? cast_null = (int?) null;
    check(cast_val.HasValue && cast_val.Value == 77 && !cast_null.HasValue, "(int?) explicit casts");

    printf("=== 3. Null-coalescing ?? & lazy RHS ===\n");
    g_calls = 0;
    int r1 = v ?? expensive_default();
    check(r1 == 42 && g_calls == 0, "val ?? rhs does not evaluate rhs");
    int r2 = a ?? expensive_default();
    check(r2 == 999 && g_calls == 1, "null ?? rhs evaluates rhs once");
    int? chained = a ?? b ?? v;
    check(chained.HasValue && chained.Value == 42, "T? ?? T? ?? T? chaining");
    int? cond1 = true ? v : null;
    int? cond2 = false ? v : null;
    int? cond3 = false ? a : 123;
    check(cond1 == 42 && cond2 == null && cond3 == 123, "ternary with T? and null/T");

    bool? flag = null;
    check(!flag.HasValue && (flag ?? true) == true, "bool? null ?? true");
    flag = false;
    check(flag.HasValue && flag.Value == false && (flag ?? true) == false, "bool? false is non-null");

    double? dbl = 3.5;
    check(dbl.HasValue && dbl == 3.5 && f"{dbl}" == "3.5", "double? works and formats");
    dbl = null;
    check(f"{dbl}" == "null", "null double? formats as \"null\"");

    String? opt_s = null;
    check(!opt_s.HasValue && (opt_s ?? "fallback") == "fallback" && f"{opt_s}" == "",
          "String? is String: null coalesces, f-string is empty text");
    opt_s = "hello";
    check(opt_s.HasValue && opt_s == "hello" && (opt_s ?? "fallback") == "hello" && f"{opt_s}" == "hello",
          "String? value + equality + f-string");

    printf("=== 4. Nullable structs/vectors/classes & safe nav ?. ===\n");
    Vec3f? hit1 = maybe_hit(true);
    Vec3f? hit0 = maybe_hit(false);
    check(hit1.HasValue && !hit0.HasValue, "function returning Vec3f?");
    check(hit1 == Vec3f(1.0f, 2.0f, 3.0f) && hit0 == null, "Vec3f? == Vec3f and == null");
    Vec3f p1 = hit1 ?? Vec3f.Zero();
    Vec3f p0 = hit0 ?? Vec3f(9.0f, 8.0f, 7.0f);
    check(p1 == Vec3f(1.0f, 2.0f, 3.0f) && p0 == Vec3f(9.0f, 8.0f, 7.0f), "Vec3f? ?? Vec3f");
    check(f"{hit1}" == "(1, 2, 3)" && f"{hit0}" == "null", "f\"{Vec3f?}\"");
    check(near(hit1?.Length(), Vec3f(1.0f, 2.0f, 3.0f).Length()) && near(hit0?.Length(), 0.0f),
          "Vec3f? safe navigation ?.");

    Point? mp = Point(7, 8);
    Point? mp_null = null;
    check(mp?.X == 7 && mp_null?.X == 0, "Point? safe navigation ?.X");
    check(f"{mp}" == "(7, 8)" && f"{mp_null}" == "null", "f\"{Point?}\"");

    printf("=== 5. Functions, List<int?>, f-string specs, and (T)? dict bind ===\n");
    int nums[4] = { 10, 20, 30, 40 };
    int? found = find_first(nums, 4, 30);
    int? miss = find_first(nums, 4, 99);
    check(found == 2 && miss == null, "find_first returning int?");
    check(score_or_zero(null) == 0 && score_or_zero(55) == 55 && score_or_zero(found) == 2,
          "passing null, int, and int? to int? parameter");

    List<int?> opt_list;
    opt_list.Add(10);
    opt_list.Add(null);
    opt_list.Add(30);
    int sum = 0;
    for (int i = 0; i < opt_list.Count(); i++) sum += opt_list[i] ?? 0;
    check(opt_list.Count() == 3 && !opt_list[1].HasValue && sum == 40, "List<int?> with null elements");

    check(f"{v}" == "42" && f"{a}" == "null" && f"[{v:-5s}]" == "[42   ]" && f"[{a:6s}]" == "[  null]",
          "f\"{int?}\" and f\"{int?:spec}\"");

    /* Coexistence check: lenient dict bind `(BindCfg)? d` must still parse! */
    dict cfg_d = { "Host": "localhost" };
    defer delete cfg_d;
    BindCfg bc = (BindCfg)? cfg_d;
    check(bc.Host == "localhost" && bc.Port == 0, "lenient dict bind (T)? d still works");

    printf("\nSummary: %d passed, %d failed\n", passed, failed);
    return failed;
}
