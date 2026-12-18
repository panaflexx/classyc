/* bugs/078-generic-temp-overload.cy — overloaded method on a generic value temporary.
 *
 * `QueryBuilder<User>(db, "Users").Where("age", ">", 18)` (a value temporary
 * of a lazily-monomorphized generic class) was re-checked after `this` had
 * already been prepended to arg_list.  select_method_overload skipped `this`
 * only in the callee's parameter list, not in arg_list, so every overload was
 * rejected and it silently fell back to the first overload — checking `18`
 * against `String` and failing with "incompatible argument type for string
 * type parameter" (or calling the wrong overload).
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

class Query<T> {
    String table;
    List<String> parts;
    int nums[8];
    int n;

    Query(String table) { this.table = table; n = 0; }

    Query<T>* Where(String col, String op, String val) {
        parts.Add(f"{col}{op}'{val}'");
        return this;
    }
    Query<T>* Where(String col, String op, int val) {
        parts.Add(f"{col}{op}{val}");
        return this;
    }
    Query<T>* Where(String col, String op, bool val) {
        parts.Add(f"{col}{op}{val ? 1 : 0}");
        return this;
    }
    /* Collection count expansion on a re-checked generic method call. */
    Query<T>* Ids(List<int> src) {
        for (int i = 0; i < src.Count(); i++) nums[n++] = src.Get(i);
        return this;
    }
    Query<T>* Ids(List<int> src, int count) {
        for (int i = 0; i < count && i < src.Count(); i++) nums[n++] = src.Get(i);
        return this;
    }
    String Sql() { return table + "(" + parts.Join(",") + ")"; }
    int Sum() { int s = 0; for (int i = 0; i < n; i++) s += nums[i]; return s; }
};

int main() {
    int fails = 0;
    String s1 = Query<int>("Users").Where("age", ">", 18).Where("active", "=", true).Sql();
    if (strcmp(s1, "Users(age>18,active=1)") != 0) { printf("FAIL s1=%s\n", s1); fails++; }

    String s2 = Query<int>("Users").Where("name", "=", "O'Reilly").Where("age", "<=", 40).Sql();
    if (strcmp(s2, "Users(name='O'Reilly',age<=40)") != 0) { printf("FAIL s2=%s\n", s2); fails++; }

    auto xs = List<int>();
    xs.Add(10); xs.Add(20); xs.Add(30);
    int sum = Query<int>("T").Ids(xs).Sum();
    if (sum != 60) { printf("FAIL sum=%d\n", sum); fails++; }

    if (fails == 0) printf("ok generic value-temporary overload resolution\n");
    return fails;
}
