/* val-093-defaults-and-obj-init.cy — validation for:
 *   1. Default parameter values (free functions, forward decls, constructors,
 *      stack default-init, named args in `new T(...)`, overloads, instance/static/virtual/generic
 *      methods, String/Vec/nullable/lambda defaults, per-call evaluation).
 *   2. Object initializers on value types and properties:
 *      `T(args) { ... }`, `T { ... }`, `new T(args) { ... }`, `new T { ... }`,
 *      `.Name = val` (the leading '.' is required), auto-properties, validating setters,
 *      inherited fields/properties, nested initializers, String/Func/T?/Vec fields,
 *      method chaining, and collection brace-init coexistence.
 */

#include <stdio.h>
#include <string.h>
#include "list.h"
#include "vec.h"

static int passed = 0, failed = 0;

static void check(int cond, char *label) {
    if (cond) {
        printf("  PASS  %s\n", label);
        passed++;
    } else {
        printf("  FAIL  %s\n", label);
        failed++;
    }
}

/* ---- 1. Default parameters: forward decl, free functions, side effects ---- */
int fwd_sum(int a, int b = 10, int c = 100);
int fwd_sum(int a, int b, int c) { return a + b + c; }

static int g_default_evals = 0;
static int next_default_id() {
    g_default_evals++;
    return g_default_evals * 10;
}

int make_id(int id = next_default_id()) { return id; }

String build_addr(String host = "localhost", int port = 8080, bool tls = false) {
    String scheme = tls ? "https" : "http";
    return f"{scheme}://{host}:{port}";
}

Vec3f nudge(Vec3f p, Vec3f delta = Vec3f(1.0f, 2.0f, 3.0f), float s = 2.0f) {
    return p + delta * s;
}

int opt_add(int a, int? b = null, int fallback = 7) {
    return a + (b ?? fallback);
}

int apply_fn(int x, Func<int(int)> f = v => v * 3) {
    return f(x);
}

/* ---- 2. Classes with default params, overloads, virtuals, generics ---- */
class Greeter {
    String Prefix;
    Greeter(String prefix = "Hi") { Prefix = prefix; }

    virtual String Say(String who = "world", int times = 1) {
        return f"{Prefix} {who} x{times}";
    }

    static String Tag(String name = "app", int ver = 1) {
        return f"{name}-v{ver}";
    }
};

class LoudGreeter : Greeter {
    LoudGreeter(String prefix = "HEY") : base(prefix) {}

    override String Say(String who = "EVERYONE", int times = 2) {
        return f"{Prefix} {who}! x{times}";
    }
};

class OverloadBox {
    int Tag;
    int Val;
    OverloadBox(int a) { Tag = 1; Val = a; }
    OverloadBox(int a, int b = 50) { Tag = 2; Val = a + b; }

    int Compute(int a) { return 1000 + a; }
    int Compute(int a, int b = 20) { return 2000 + a + b; }
};

class GenBox<T> {
    T Item;
    GenBox(T item) { Item = item; }
    int Calc(int mult = 2, int add = 5) { return (int) Item * mult + add; }
};

/* ---- 3. Classes for value & property object initializers ---- */
class BaseWidget {
    String Title;
    int _width;
    int Width {
        get { return _width; }
        set { _width = value < 10 ? 10 : value; }
    }
};

class Panel : BaseWidget {
    int Height;
    bool Visible;
    String Theme { get; set; }
    Vec2f Pos;
    int? ZIndex;
    Func<int(int)> Transform;

    Panel(String title = "untitled", int height = 100) {
        Title = title;
        _width = 200;
        Height = height;
        Visible = true;
    }

    String ToString() {
        return f"Panel({Title}, {Width}x{Height}, vis={Visible}, theme={Theme}, pos={Pos}, z={ZIndex})";
    }
};

class Layout {
    Panel Main;
    String Name;
    String ToString() { return f"Layout({Name}: {Main})"; }
};

static String fmt_panel(Panel p) { return f"{p}"; }

int main() {
    printf("=== 1. Default parameter values ===\n");
    check(fwd_sum(1) == 111 && fwd_sum(1, 2) == 103 && fwd_sum(1, 2, 3) == 6,
          "forward-declared function defaults");

    int id1 = make_id();
    int id2 = make_id();
    int id3 = make_id(99);
    check(id1 == 10 && id2 == 20 && id3 == 99 && g_default_evals == 2,
          "default expression evaluated per call (skipped when supplied)");

    check(build_addr() == "http://localhost:8080"
          && build_addr("api.io") == "http://api.io:8080"
          && build_addr("api.io", 443, true) == "https://api.io:443",
          "String and bool defaults");

    Vec3f np = nudge(Vec3f(10.0f, 0.0f, 0.0f));
    check(np == Vec3f(12.0f, 4.0f, 6.0f), "Vec3f and float defaults");
    check(opt_add(10) == 17 && opt_add(10, 5) == 15 && opt_add(10, null, 20) == 30,
          "nullable T? = null default");
    check(apply_fn(4) == 12 && apply_fn(4, v => v + 1) == 5,
          "untyped lambda default parameter");

    // Constructors: stack auto-defaulted, explicit value, heap, named args
    Greeter g0;
    Greeter g1 = Greeter("Hello");
    Greeter *gp = new Greeter();
    defer delete gp;
    check(g0.Say() == "Hi world x1" && g1.Say("Ada") == "Hello Ada x1"
          && gp.Say("Bob", 3) == "Hi Bob x3",
          "stack default-init, value ctor, heap ctor, and method defaults");

    Panel *pn = new Panel(height = 250);
    defer delete pn;
    check(pn.Title == "untitled" && pn.Height == 250,
          "named args fill omitted earlier parameter from default");

    check(Greeter.Tag() == "app-v1" && Greeter.Tag("svc", 4) == "svc-v4",
          "static method defaults");

    // Virtual call uses static type's declared defaults
    Greeter *poly = new LoudGreeter();
    defer delete poly;
    check(poly.Say() == "HEY world! x1",
          "virtual call uses base static-type default arguments");
    LoudGreeter *loud = new LoudGreeter();
    defer delete loud;
    check(loud.Say() == "HEY EVERYONE! x2",
          "derived call uses derived default arguments");

    // Overloads: exact arity preferred over defaulted
    OverloadBox ob1 = OverloadBox(5);
    OverloadBox ob2 = OverloadBox(5, 7);
    check(ob1.Tag == 1 && ob1.Val == 5 && ob2.Tag == 2 && ob2.Val == 12,
          "constructor overload exact arity preferred over defaulted");
    check(ob1.Compute(5) == 1005 && ob1.Compute(5, 7) == 2012,
          "method overload exact arity preferred over defaulted");

    // Generic class method defaults
    GenBox<int> gb = GenBox<int>(10);
    check(gb.Calc() == 25 && gb.Calc(3) == 35 && gb.Calc(3, 1) == 31,
          "generic class method defaults");

    printf("=== 2. Object initializers (values & properties, .Name = val) ===\n");
    // Value type with parens, inherited field + validating prop + auto-prop + Func + Vec + T?
    Panel p1 = Panel() {
        .Title = "Dashboard",
        .Width = 320,
        .Height = 240,
        .Visible = false,
        .Theme = "dark",
        .Pos = Vec2f(4.0f, 8.0f),
        .ZIndex = 3,
        .Transform = x => x * 2,
    };
    check(p1.Title == "Dashboard" && p1.Width == 320 && p1.Height == 240
          && !p1.Visible && p1.Theme == "dark" && p1.Pos == Vec2f(4.0f, 8.0f)
          && p1.ZIndex == 3 && p1.Transform(21) == 42,
          "value T() { .Name = val } with fields, inherited field, properties, Func, Vec, T?");

    // Validating setter clamps invalid width; String field set in ctor overwritten cleanly
    auto p2 = Panel("Initial", 80) { .Title = "Replaced", .Width = 2, .Theme = "light" };
    check(p2.Title == "Replaced" && p2.Width == 10 && p2.Height == 80 && p2.Theme == "light",
          "auto T(args) { .Field, .Prop } + validating setter + String overwrite");

    // Value type without parens: `T { .Name = val }`
    auto p3 = Panel { .Title = "Bare", .Width = 640, .Theme = "solar" };
    check(p3.Title == "Bare" && p3.Width == 640 && p3.Height == 100 && p3.Theme == "solar",
          "value T { .Name = val } without parens");

    // Empty object initializers
    auto p_empty = Panel() {};
    check(p_empty.Title == "untitled" && p_empty.Width == 200,
          "empty object initializer T() {}");

    // Nested object initializers
    Layout lay = Layout {
        .Name = "Root",
        .Main = Panel { .Title = "Inner", .Width = 500, .Theme = "mono" },
    };
    check(lay.Name == "Root" && lay.Main.Title == "Inner"
          && lay.Main.Width == 500 && lay.Main.Theme == "mono",
          "nested value object initializers");

    // Inline function arg & method chaining
    String s_arg = fmt_panel(Panel { .Title = "Arg", .Width = 50, .Theme = "t" });
    String s_chain = Panel() { .Title = "Chain", .Width = 60, .Theme = "c" }.ToString();
    check(s_arg == "Panel(Arg, 50x100, vis=true, theme=t, pos=(0, 0), z=null)",
          "value object initializer as function argument");
    check(s_chain == "Panel(Chain, 60x100, vis=true, theme=c, pos=(0, 0), z=null)",
          "method chaining on value object initializer");

    // Reassignment with aliasing (`p3 = Panel { .Width = p3.Width + 10 }`)
    p3 = Panel { .Title = p3.Title, .Width = p3.Width + 10, .Theme = "updated" };
    check(p3.Title == "Bare" && p3.Width == 650 && p3.Theme == "updated",
          "reassignment with self-referencing value object initializer");

    // Heap `new T { ... }` and `new T(args) { ... }` with properties
    Panel *hp1 = new Panel { .Title = "HeapBare", .Width = 400, .Theme = "blue" };
    defer delete hp1;
    Panel *hp2 = new Panel("Old", 50) { .Title = "HeapArgs", .Width = -99, .Theme = "red" };
    defer delete hp2;
    check(hp1.Title == "HeapBare" && hp1.Width == 400 && hp1.Theme == "blue",
          "new T { .Name = val } with fields and properties");
    check(hp2.Title == "HeapArgs" && hp2.Width == 10 && hp2.Height == 50 && hp2.Theme == "red",
          "new T(args) { .Name = val } with validating setter and String overwrite");

    // Coexistence with collection brace-init `new List<T>{ ... }`
    List<Panel> *panels = new List<Panel>{
        Panel { .Title = "A", .Width = 100, .Theme = "t1" },
        Panel("B") { .Width = 200, .Theme = "t2" },
    };
    defer delete panels;
    check(panels.Count() == 2 && panels.Get(0).Title == "A"
          && panels.Get(1).Title == "B" && panels.Get(1).Width == 200,
          "new List<T>{ T { .Name = val }, T(args) { .Name = val } } coexistence");

    printf("\nSummary: %d passed, %d failed\n", passed, failed);
    return failed == 0 ? 0 : 1;
}
