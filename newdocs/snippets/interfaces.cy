/* Interfaces: structural by default, Ref<I> views, Any<I> owning handles. */
#include <stdio.h>
#include "list.h"

interface Drawable { String Draw(); }
interface Sized { double Size { get; } }

class Button { String Label; Button(String l) { Label = l; } String Draw() { return "[" + Label + "]"; } };
class Box impl Drawable, Sized {              /* impl: checked at the class */
    double W;
    Box(double w) { W = w; }
    String Draw() { return f"<box {W}>"; }
    double Size => W * W;
};

/* a polymorphic class can be asked at run time whether it implements an interface */
class Widget { virtual String Name() { return "widget"; } };
class Slider : Widget { int V; String Draw() { return f"--o-- {V}"; } };

void render(Ref<Drawable> d) { printf("  %s\n", d.Draw()); }

int main() {
    Button ok = Button("OK");
    Box b = Box(2);
    printf("Ref<I> views (no allocation):\n");
    render(&ok);                              /* C* converts to Ref<I> */
    render(&b);
    Ref<Sized> sz = ref<Sized>(&b);
    printf("  size %g\n", sz.Size);

    printf("a List of views:\n");
    auto all = List<Ref<Drawable>>();
    all.Add(&ok); all.Add(&b);
    for (Ref<Drawable> d in all) printf("  %s\n", d.Draw());

    printf("Any<I> owns its object:\n");
    Any<Drawable> *h = any<Drawable>(new Button("Go"));
    render(h);
    delete h;

    printf("is I x on a polymorphic object:\n");
    Widget *ws[2] = { new Widget(), new Slider() };
    for (int i = 0; i < 2; i++) {
        if (ws[i] is Drawable d) printf("  %s draws %s\n", ws[i].Name(), d.Draw());
        else printf("  %s doesn't draw\n", ws[i].Name());
        delete ws[i];
    }
    return 0;
}
