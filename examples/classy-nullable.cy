// @expect: pass
/* classy-nullable.cy — built-in `null` and nullable value types (`T?`).
 *
 * Demonstrates:
 *   - Default null vs non-null zero (`int? z = 0`)
 *   - `.HasValue`, `.Value` (throws NullException when null), `.GetValueOrDefault()`
 *   - Lazy `??` chaining (`T? ?? T? ?? T`) for both scalars and structs/vectors
 *   - `==` / `!=` against `null`, `T`, and `T?`
 *   - `?.` safe navigation on nullable structs/classes/vectors
 *   - Functions returning/taking `T?`, `List<int?>`, and `f"{opt}"` formatting
 *
 * Run:
 *   ./bin/classyc -I include examples/classy-nullable.cy -eg
 */

#include <stdio.h>
#include "list.h"
#include "vec.h"

class Hit {
    Vec3f Point;
    float Distance;

    Hit(Vec3f pt, float dist) {
        Point = pt;
        Distance = dist;
    }

    String ToString() {
        return f"Hit({Point}, d={Distance:.1f})";
    }
};

// Return null on miss, or a Hit value on intersection.
Hit? raycast_plane_y0(Vec3f origin, Vec3f dir) {
    if (dir.y >= -1e-5f) return null;
    float t = -origin.y / dir.y;
    if (t < 0.0f) return null;
    return Hit(origin + dir * t, t);
}

// Find the first positive reading in a list that may contain missing (null) samples.
int? first_positive(List<int?> *samples) {
    for (int i = 0; i < samples.Count(); i++) {
        int? s = samples.Get(i);
        if (s.HasValue && s.Value > 0) return s;
    }
    return null;
}

int main() {
    printf("=== Nullable Value Types (T?) ===\n\n");

    // 1. Default null vs non-null zero
    int? unset;
    int? zero = 0;
    int? port = 8080;
    printf("unset=%s  zero=%s (HasValue=%d)  port=%s\n",
           f"{unset}", f"{zero}", (int) zero.HasValue, f"{port}");

    // 2. Null-coalescing ?? and GetValueOrDefault
    int? env_port = null;
    int? cfg_port = 9000;
    int active_port = env_port ?? cfg_port ?? 80;
    int fallback_val = unset.GetValueOrDefault(-1);
    printf("active_port=%d  fallback=%d\n", active_port, fallback_val);

    // 3. Unwrapping null throws catchable NullException
    bool caught = false;
    try {
        int bad = unset.Value;
        (void) bad;
    } catch (NullException e) {
        caught = true;
        printf("caught NullException: %s\n", e.Message);
    }

    // 4. Nullable structs/vectors + safe navigation `?.`
    Hit? hit  = raycast_plane_y0(Vec3f(0.0f, 10.0f, 0.0f), Vec3f(0.0f, -1.0f, 0.5f));
    Hit? miss = raycast_plane_y0(Vec3f(0.0f, 10.0f, 0.0f), Vec3f(0.0f,  1.0f, 0.0f));
    printf("hit  = %s  (dist=%.1f)\n", f"{hit}", hit?.Distance ?? -1.0f);
    printf("miss = %s  (dist=%.1f)\n", f"{miss}", miss?.Distance ?? -1.0f);

    Vec3f? opt_pos = null;
    Vec3f resolved_pos = opt_pos ?? Vec3f(1.0f, 2.0f, 3.0f);
    printf("resolved_pos = %s\n", f"{resolved_pos}");

    // 5. Generic collection of nullable elements: List<int?>
    List<int?> *samples = new List<int?>();
    defer delete samples;
    samples.Add(null);
    samples.Add(-5);
    samples.Add(0);
    samples.Add(null);
    samples.Add(42);

    printf("samples: [");
    for (int i = 0; i < samples.Count(); i++) {
        int? v = samples.Get(i);
        printf("%s%s", i > 0 ? ", " : "", f"{v}");
    }
    printf("]\n");

    int? found = first_positive(samples);
    printf("first positive = %s\n", f"{found}");

    // 6. Verify all assertions
    bool ok = true;
    ok = ok && (unset == null && !unset.HasValue);
    ok = ok && (zero != null && zero.HasValue && zero == 0);
    ok = ok && (port == 8080 && port != 9000);
    ok = ok && (active_port == 9000 && fallback_val == -1 && caught);
    ok = ok && (hit.HasValue && miss == null);
    ok = ok && (f"{hit}" == "Hit((0, 0, 5), d=10.0)");
    ok = ok && (f"{miss}" == "null");
    ok = ok && (resolved_pos == Vec3f(1.0f, 2.0f, 3.0f));
    ok = ok && (found == 42);

    printf("\nAll nullable checks: %s\n", ok ? "PASS" : "FAIL");
    return ok ? 0 : 1;
}
