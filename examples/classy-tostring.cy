// @expect: pass
/* classy-tostring.cy — automatic .ToString() in f"{obj}" and String + obj.
 *
 * Any class with a zero-arg `String ToString()` (or `char * ToString()`)
 * formats automatically inside f-strings, format specs (`{obj:-18s}`), and
 * String concatenation — including values, pointers, null pointers ("null"),
 * inherited methods, virtual overrides, vec<T, N>, and Mat4f.
 *
 * Run:
 *   ./bin/classyc -I include examples/classy-tostring.cy -eg
 */

#include <stdio.h>
#include "list.h"
#include "vec.h"

class Entity {
    String Name;
    Vec2f Pos;

    Entity(String name, Vec2f pos) {
        Name = name;
        Pos = pos;
    }

    virtual String ToString() {
        return f"Entity({Name} @ {Pos})";
    }
};

class Player : Entity {
    int Hp;

    Player(String name, Vec2f pos, int hp) : base(name, pos) {
        Hp = hp;
    }

    override String ToString() {
        return f"Player({Name}, hp={Hp} @ {Pos})";
    }
};

class Npc : Entity {
    Npc(String name, Vec2f pos) : base(name, pos) {}
    // Inherits Entity.ToString()
};

int main() {
    printf("=== Automatic f\"{obj}\" .ToString() ===\n\n");

    // 1. Value object and String + obj
    Entity beacon = Entity("Beacon", Vec2f(4.0f, 8.0f));
    String line1 = f"value:  {beacon}";
    String line2 = (String) "concat: " + beacon;
    printf("%s\n%s\n", line1, line2);

    // 2. Polymorphic pointers (virtual dispatch) + null pointer -> "null"
    List<owned Entity *> *world = new List<owned Entity *>();
    defer delete world;                        /* and its entities */

    world.Add(new Player("Ada", Vec2f(1.5f, 2.5f), 100));
    world.Add(new Npc("Merchant", Vec2f(10.0f, -3.0f)));

    Entity *missing = null;
    printf("missing: %s\n\n", f"{missing}");

    // 3. Width / alignment format specs work on objects via :s
    printf("%-4s | %-34s\n", "Idx", "Description");
    printf("-----+-----------------------------------\n");
    for (int i = 0; i < world.Count(); i++) {
        Entity *e = world.Get(i);
        printf("%s\n", f"{i:4d} | {e:-34s}");
    }

    // 4. Verify expected output
    bool ok = true;
    ok = ok && (line1 == "value:  Entity(Beacon @ (4, 8))");
    ok = ok && (line2 == "concat: Entity(Beacon @ (4, 8))");
    ok = ok && (f"{world.Get(0)}" == "Player(Ada, hp=100 @ (1.5, 2.5))");
    ok = ok && (f"{world.Get(1)}" == "Entity(Merchant @ (10, -3))");
    ok = ok && (f"{missing}" == "null");
    ok = ok && (f"[{missing:6s}]" == "[  null]");

    printf("\nAll ToString checks: %s\n", ok ? "PASS" : "FAIL");
    return ok ? 0 : 1;
}
