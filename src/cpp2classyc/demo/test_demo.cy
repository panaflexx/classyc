/* demo/test_demo.cy — exercises generated C++ bindings in both JIT and AOT */
#include <stdio.h>
#include <math.h>
#include <assert.h>
#include "widget.cyh"

static bool near(double a, double b) {
    return fabs(a - b) < 1e-6;
}

int main(void) {
    /* 1. Value struct with properties, overloaded ctors, static factory, by-value return */
    Vec2 a = Vec2(3.0, 4.0);
    assert(near(a.x, 3.0) && near(a.y, 4.0));
    assert(near(a.Length(), 5.0));

    Vec2 ux = Vec2.UnitX();
    ux.y = 2.0;
    assert(near(a.Dot(&ux), 11.0));

    Vec2 sum = a.Added(&ux);
    assert(near(sum.x, 4.0) && near(sum.y, 6.0));
    printf("Vec2: len=%.1f dot=%.1f sum=(%.1f, %.1f)\n",
           a.Length(), a.Dot(&ux), sum.x, sum.y);

    /* 2. Non-trivial C++ class with std::string, overloads, enum class, RAII & move */
    assert(Greeter.LiveCount() == 0);
    {
        Greeter g = Greeter("Hello");
        assert(Greeter.LiveCount() == 1);

        String s1 = g.Greet();
        String s2 = g.Greet("ClassyC");
        String s3 = g.Greet(Color_Blue);
        assert(s1 == "Hello, world!");
        assert(s2 == "Hello, ClassyC!");
        assert(s3 == "Hello [blue]");
        printf("Greeter: %s | %s | %s\n", s1, s2, s3);

        /* Move ownership to a new ClassyC local — still exactly 1 live C++ instance */
        Greeter g2 = move g;
        assert(Greeter.LiveCount() == 1);
        assert(g2.Risky(21) == 42);

        /* Catch C++ std::runtime_error translated into ClassyC CppException */
        bool caught = false;
        try {
            g2.Risky(-5);
        } catch (CppException e) {
            caught = true;
            assert(e.Message == "Hello: negative input not allowed");
            printf("Caught C++ exception: %s\n", e.Message);
        }
        assert(caught);
    }
    /* ~Greeter() ran deterministically on ClassyC scope exit! */
    assert(Greeter.LiveCount() == 0);
    printf("RAII verified: Greeter.LiveCount() == %d\n", Greeter.LiveCount());

    /* 3. Polymorphic C++ inheritance & virtual dispatch across boundary */
    Circle c = Circle(2.0);
    Rect r = Rect(3.0, 5.0);
    Shape cs = c.AsShape();
    Shape rs = r.AsShape();
    String dc = demo.describe_shape(&cs);
    String dr = demo.describe_shape(&rs);
    assert(dc == "Circle(area=12.57)");
    assert(dr == "Rect(area=15.00)");
    printf("Shapes: %s, %s\n", dc, dr);

    /* 4. Overloaded namespace free functions & exception-throwing free function */
    assert(demo.add(10, 32) == 42);
    assert(near(demo.add(1.25, 2.75), 4.0));
    assert(near(demo.checked_div(9.0, 2.0), 4.5));

    bool caught_div = false;
    try {
        demo.checked_div(1.0, 0.0);
    } catch (CppException e) {
        caught_div = true;
        assert(e.Message == "division by zero in C++");
        printf("Caught C++ div error: %s\n", e.Message);
    }
    assert(caught_div);

    printf("ALL C++ INTEROP CHECKS PASSED!\n");
    return 0;
}
