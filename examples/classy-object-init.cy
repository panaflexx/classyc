// @expect: pass
/* classy-object-init.cy — full tour of C11/C++23-style object initializers.
 *
 * Uses one uniform designated-member syntax (`.Name = val`) across C11 structs,
 * value classes, and heap classes, alongside JSON `dict` literals:
 *   1. C11 struct initializers (`struct Rect r = { .x = 16, ... }`, compound literals)
 *   2. Value-type object initializers: `T { .X = ... }` and `T(args) { .X = ... }`
 *   3. Heap object initializers: `new T { .X = ... }` and `new T(args) { .X = ... }`
 *   4. Own fields, inherited base fields, auto-properties, validating setters
 *   5. Rich member types: String (including ctor overwrite), Vec/Color, T?, Func, dict
 *   6. Nested initializers (`Card { .Style = BoxStyle { ... } }`)
 *   7. Inline args, method chaining, self-referencing reassignment, `new List<T>{ ... }`
 *
 * Run:
 *   ./bin/classyc -I include examples/classy-object-init.cy -eg
 */

#include <stdio.h>
#include "list.h"
#include "vec.h"

struct Point2i {
    int x, y;
};

struct Rect {
    struct Point2i origin;
    int w, h;
};

class BoxStyle {
    Color Bg;
    int _radius;
    int Radius {
        get { return _radius; }
        set { _radius = value < 0 ? 0 : (value > 32 ? 32 : value); }
    }
    int Padding;

    BoxStyle() {
        Bg = Colors.White();
        _radius = 4;
        Padding = 8;
    }

    String ToString() {
        return f"Style(r={Radius}, pad={Padding}, bg={Colors.ToRgba8(Bg)})";
    }
};

class Widget {
    String Id;
    int _width;
    int Width {
        get { return _width; }
        set { _width = value < 40 ? 40 : value; }
    }
    bool Visible;

    Widget() {
        Id = "widget";
        _width = 120;
        Visible = true;
    }
};

class Card : Widget {
    String Title { get; set; }
    int Height;
    Vec2f Pos;
    struct Rect Bounds;
    dict Meta;
    int? TabIndex;
    BoxStyle Style;
    Func<int(int)> OnScore;

    Card(String title = "Untitled", int height = 80) : base() {
        Title = title;
        Height = height;
    }

    String ToString() {
        return f"Card({Id}: \"{Title}\" {Width}x{Height} @ {Pos}, rect=({Bounds.origin.x},{Bounds.origin.y},{Bounds.w},{Bounds.h}), tab={TabIndex}, {Style})";
    }
};

static String render_card(Card c) {
    return f"  render => {c}";
}

int main() {
    printf("=== Object Initializers (.Name = val) ===\n\n");

    // 1. C11 struct initializers & JSON dict
    struct Rect hero_rect = { .origin = { .x = 16, .y = 24 }, .w = 320, .h = 160 };
    dict hero_meta = {
        "role": "banner",
        "priority": 1,
        "tags": ["ui", "hero"],
    };
    defer delete hero_meta;
    printf("1. C11 struct:   (%d, %d, %d, %d)\n",
           hero_rect.origin.x, hero_rect.origin.y, hero_rect.w, hero_rect.h);
    printf("   dict JSON:    %s\n", hero_meta.Json());

    // 2. Value-type object initializer (nested C11 compound literal + nested class + properties)
    auto hero = Card {
        .Id = "hero",
        .Title = "Welcome",
        .Width = 320,
        .Height = 160,
        .Pos = Vec2f(16.0f, 24.0f),
        .Bounds = (struct Rect){ .origin = { .x = 16, .y = 24 }, .w = 320, .h = 160 },
        .Meta = hero_meta,
        .TabIndex = 1,
        .Style = BoxStyle {
            .Bg = Colors.FromHex(0x224466u),
            .Radius = 12,
            .Padding = 16,
        },
        .OnScore = x => x * 10,
    };
    printf("2. Value T {}:   %s  (score=%d)\n", f"{hero}", hero.OnScore(5));

    // 3. Constructor args + validating property setters + String overwrite
    auto clamped = Card("Initial Title", 100) {
        .Title = "Clamped Card",
        .Width = 5,                                         // clamps 5 -> 40
        .Style = BoxStyle() { .Radius = 999, .Padding = 4 }, // clamps 999 -> 32
    };
    printf("3. Ctor + props: %s\n", f"{clamped}");

    // 4. Heap `new T { ... }` and `new T(args) { ... }`
    Card *h1 = new Card {
        .Id = "modal",
        .Title = "Confirm",
        .Width = 280,
        .Bounds = hero_rect,
        .TabIndex = 0,
    };
    defer delete h1;

    Card *h2 = new Card("Toast", 48) {
        .Id = "toast",
        .Width = 240,
        .Visible = false,
    };
    defer delete h2;
    printf("4. Heap new T:   %s\n", f"{h1}");
    printf("   Heap new T(): %s  (vis=%d)\n\n", f"{h2}", (int) h2.Visible);

    // 5. Inline function arg, method chaining, self-referencing reassignment, List<Card>
    printf("5. Inline arg:\n%s\n",
           render_card(Card { .Id = "inline", .Title = "Quick", .Width = 180 }));

    String chained = Card() { .Id = "chain", .Title = "Chained", .Width = 150 }.ToString();
    printf("6. Chained:      %s\n", chained);

    hero = Card {
        .Id = hero.Id,
        .Title = hero.Title,
        .Width = hero.Width + 80,
        .Height = hero.Height,
        .Bounds = hero.Bounds,
        .Style = hero.Style,
    };
    printf("7. Reassigned:   width=%d (was 320)\n", hero.Width);

    List<Card> *deck = new List<Card>{
        Card { .Id = "c1", .Title = "Alpha", .Width = 200 },
        Card("Beta", 90) { .Id = "c2", .TabIndex = 2 },
    };
    defer delete deck;
    printf("8. List<Card>:   count=%d  [0]=%s  [1]=%s\n",
           deck.Count(), deck.Get(0).Title, deck.Get(1).Title);

    bool ok = true;
    ok = ok && (hero.Width == 400 && hero.Bounds.w == 320 && hero.Bounds.origin.x == 16);
    ok = ok && ((int) hero_meta.priority == 1);
    ok = ok && (clamped.Title == "Clamped Card" && clamped.Width == 40 && clamped.Style.Radius == 32);
    ok = ok && (h1.Id == "modal" && h1.TabIndex == 0 && h1.TabIndex.HasValue);
    ok = ok && (h2.Id == "toast" && h2.Height == 48 && !h2.Visible);
    ok = ok && (deck.Count() == 2 && deck.Get(0).Title == "Alpha" && deck.Get(1).TabIndex == 2);

    printf("\nAll object-initializer checks: %s\n", ok ? "PASS" : "FAIL");
    return ok ? 0 : 1;
}
