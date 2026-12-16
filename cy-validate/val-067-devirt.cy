/* val-067-devirt.cy — OOP stage 5a: devirtualization must not change results.
 *
 * The compiler sees the whole program, so a virtual call through a pointer
 * to class S becomes a direct (inlinable) call when S and every class
 * derived from S run the same body for that method.  Every call below has a
 * known right answer; the interesting ones are those that must still
 * dispatch: overrides in a grandchild only, overrides declared after the
 * caller, implicit-this calls inside base methods, calls through base
 * pointers stored in collections, closures and bound methods.  Run it with
 * and without -fno-devirt.
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-067-devirt.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

/* ---- a document model ----------------------------------------------- */
class Node {
    String Text;
    virtual String Tag() { return "node"; }
    virtual int Weight() { return 1; }                 /* overridden only by Heading, below */
    String Render() { return "<" + Tag() + ">" + Text + "</" + Tag() + ">"; }   /* implicit this */
    int Score() { return Weight() * 10; }
    virtual ~Node() { }
};
class Para : Node {
    Para(String t) { Text = t; }
    override String Tag() { return "p"; }
};
class Quote : Para {                                    /* overrides nothing */
    Quote(String t) : base(t) { }
};
class Code : Node {
    Code(String t) { Text = t; }
    sealed override String Tag() { return "code"; }
};

int score_para(Para *p) { return p.Score() + p.Weight(); }   /* Weight: Heading is no Para */
String render_quote(Quote *q) { return q.Render(); }

/* declared after the functions above that call through Node* / Para* */
class Heading : Node {
    int Level;
    Heading(String t, int level) { Text = t; Level = level; }
    override String Tag() { return f"h{Level}"; }
    override int Weight() { return 5 - Level; }
};

/* ---- shapes: one abstract method, one implementation ---------------- */
class Shape { abstract double Area(); virtual String Name() { return "shape"; } };
class Square : Shape { double S; Square(double s) { S = s; } override double Area() { return S * S; } };

/* ---- interface tests: x is I / x as I ------------------------------ */
interface Speaker { String Speak(); }
class Animal { virtual int Legs() { return 0; } };
class Dog : Animal { override int Legs() { return 4; } virtual String Speak() { return "woof"; } };
class Puppy : Dog { override String Speak() { return "yip"; } };   /* overrides it */
class Corgi : Puppy { };                                             /* only inherits it */
class Fish : Animal { };                                             /* not a Speaker */
String speak_or_dash(Animal *a) { if (a is Speaker s) return s.Speak(); return "-"; }

/* ---- abstract and sealed classes ---------------------------------- */
abstract class Base { String Label; Base(String l) { Label = l; } virtual int Size() { return 1; } };
abstract class Mid : Base { Mid(String l) : base(l) { } };       /* still abstract */
sealed class Leaf : Mid { Leaf() : base("leaf") { } override int Size() { return 7; } };
abstract class Data { int X; };                                    /* no virtuals at all */
class Row : Data { int Y; };
int sealed = 2;                                                    /* still identifiers */
int abstract(int x) { return x * 3; }

/* ---- a chain where only the grandchild overrides -------------------- */
class A { virtual int F() { return 1; } int G() { return F() + 100; } };
class B : A { };
class C : B { override int F() { return 3; } };

typedef Node *NodeP;

int main() {
    printf("=== val-067: devirtualization ===\n");

    Para *p = new Para("hi");
    Quote *q = new Quote("cite");
    Code *c = new Code("x++");
    Heading *h = new Heading("Title", 1);

    check(strcmp(p.Render(), "<p>hi</p>") == 0, "implicit-this Tag () from a base method");
    check(strcmp(render_quote(q), "<p>cite</p>") == 0, "Quote inherits Para's Tag");
    check(strcmp(c.Render(), "<code>x++</code>") == 0 && strcmp(c.Tag(), "code") == 0, "sealed override");
    check(strcmp(h.Render(), "<h1>Title</h1>") == 0, "an override declared after the callers");
    check(score_para(p) == 11 && score_para(q) == 11, "Weight through Para* (never overridden there)");
    check(h.Score() == 40 && h.Weight() == 4, "Weight through Heading*");

    auto doc = new List<owned NodeP>();
    doc.Add(move h); doc.Add(move p); doc.Add(move q); doc.Add(move c);
    String html = "";
    int total = 0;
    for (NodeP n in doc) { html = html + n.Render(); total += n.Score(); }
    check(strcmp(html, "<h1>Title</h1><p>hi</p><p>cite</p><code>x++</code>") == 0,
          "through Node* in a List: each object's own Tag");
    check(total == 40 + 10 + 10 + 10, "through Node* in a List: Weight dispatches");

    Func<String()> f1 = h.Tag, f2 = q.Tag;
    Func<int()> w = p.Weight;
    check(strcmp(f1(), "h1") == 0 && strcmp(f2(), "p") == 0 && w() == 1, "bound methods");
    NodeP first = doc[0];
    Func<String()> r = () => first.Render();
    check(strcmp(r(), "<h1>Title</h1>") == 0, "a closure calling through Node*");

    Shape *s = new Square(3);
    check(s.Area() == 9 && strcmp(s.Name(), "shape") == 0, "abstract method with one implementation");

    A *a = new A(); A *b = new B(); A *cc = new C();
    B *bb = new C();
    check(a.G() == 101 && b.G() == 101 && cc.G() == 103, "override only in a grandchild (via base method)");
    check(bb.F() == 3, "through B* to the grandchild's F");

    Base *lb = new Leaf();
    Leaf *lf = new Leaf();
    Row row; row.X = 4; row.Y = 5;
    Data *dp = &row;
    check(lb.Size() == 7 && lf.Size() == 7 && strcmp(lb.Label, "leaf") == 0 && dp->X == 4,
          "abstract and sealed classes");
    check(sealed == 2 && abstract(2) == 6, "sealed / abstract stay usable as names");
    int heads = 0, sum = 0;
    for (NodeP n in doc) {
        if (n is Heading hd && hd.Level == 1) heads++;     /* test and bind */
        else if (n is Para pa) sum += pa.Weight();
    }
    Node *walk = h;
    while (walk is Heading wh) { sum += 100; walk = NULL; }
    check(heads == 1 && sum == 102, "x is C v binds v in if / else if / while");
    Animal *zoo[5] = { new Dog(), new Puppy(), new Corgi(), new Fish(), NULL };
    String said = "";
    for (int i = 0; i < 5; i++) said = said + speak_or_dash(zoo[i]) + " ";
    Ref<Speaker> none = zoo[3] as Speaker;
    Ref<Speaker> corgi = zoo[2] as Speaker;
    check(strcmp(said, "woof yip yip - - ") == 0 && none.data == 0 && strcmp(corgi.Speak(), "yip") == 0
          && (zoo[0] is Speaker) && !(zoo[3] is Speaker),
          "x is I / x as I: the most derived method, an empty Ref otherwise");
    for (int i = 0; i < 4; i++) delete zoo[i];
    delete lb; delete lf;

    delete doc; delete s; delete a; delete b; delete cc; delete bb;
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
