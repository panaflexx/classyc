/* verbs.cy — what commands do: describing rooms, finding the objects a
   command names, the verbs, and the island's puzzles. */

#include <stdio.h>
#include <string.h>
#include "game.h"

void open_folio(Game *g);
static void tie_rope(Game *g);
static void knock_plate_loose(Game *g, String how);
static void turn_valve(Game *g);

/* ---------------------------------------------------------------- quips */

static bool has_quip(Game *g, String key) {
    for (Quip *q in g.Quips)
        if (q.Key == key && q.Lines.Count() > 0) return true;
    return false;
}

/* The next line for KEY from the world's [quips], with {the}, {The} and
   {name} filled in from IT; FALLBACK when the world has none. */
String quip(Game *g, String key, Item *it, String fallback) {
    String line = fallback;
    for (Quip *q in g.Quips)
        if (q.Key == key && q.Lines.Count() > 0) {
            line = q.Lines.Get(q.Next % q.Lines.Count());
            q.Next++;
            break;
        }
    if (key != "nickname" && key != "shrug") g.LastQuip = line;
    if (it != null) {
        String the = it.The();
        String cap = the.Substr(0, 1).Upper() + the.Substr(1, (int) the.Length() - 1);
        line = line.Replace("{the}", the).Replace("{The}", cap).Replace("{name}", it.Name);
    }
    return line;
}

/* The quip for "KEY_<item id>" when the world has one, else for KEY. */
static String quip_for(Game *g, String key, Item *it, String fallback) {
    if (it != null && has_quip(g, key + "_" + it.Id)) return quip(g, key + "_" + it.Id, it, fallback);
    return quip(g, key, it, fallback);
}

/* ---------------------------------------------------------------- rooms */

/* Is exit E open right now (ignoring doors)? */
static bool exit_open_p(Game *g, Exit *e) {
    return !e.To.Empty() && (e.When.Empty() || g.Flag(e.When));
}

static String exits_line(Game *g, Room *r) {
    auto names = List<String>();
    for (Exit *e in r.Exits)
        if (exit_open_p(g, e)) names.Add(dir_name(e.Dir));
    if (names.Count() == 0) return "There is no obvious way out.";
    return "Exits: " + names.Join(", ") + ".";
}

/* "the hare plate, the ship plate and the coil of rope" */
static String name_list(List<Item*> *items) {
    auto names = List<String>();
    for (Item *i in items) names.Add(i.The());
    if (names.Count() == 0) return "nothing";
    if (names.Count() == 1) return names.Get(0);
    String last = names.Last();
    names.RemoveAt(names.Count() - 1);
    return names.Join(", ") + " and " + last;
}

/* What's inside BOX, if it's an open container with anything in it. */
static List<Item*> contents(Game *g, Item *box) {
    auto out = List<Item*>();
    for (Item *i in g.Items)
        if (i.Loc == box.Id && !i.Hidden && !i.Scenery) out.Add(i);
    return out;
}

void describe_room(Game *g, bool force) {
    Room *r = g.Current();
    if (!g.IsLit()) {
        printf("\n%s\n", (const char *) bold(g, "Darkness"));
        say(g, "It is pitch dark. You can't see a thing, though you could feel your way back the way you came.");
        return;
    }
    printf("\n%s\n", (const char *) bold(g, r.Name));
    String text = r.Desc.Trim();
    for (Note *n in r.Notes) {
        if (!n.When.Empty() && !g.Flag(n.When)) continue;
        if (!n.Unless.Empty() && g.Flag(n.Unless)) continue;
        text += " " + n.Text;
    }
    say(g, text);
    /* what's lying here */
    auto loose = List<Item*>();
    for (Item *i in g.Items) {
        if (i.Loc != r.Id || i.Hidden) continue;
        if (!i.Here.Empty() && !i.Moved) {
            say(g, i.Here);
            continue;
        }
        if (!i.Scenery) loose.Add(i);
    }
    for (Item *i in loose) {
        String what = i.Name;
        if (i.Light && i.Lit) what += " (lit)";
        say(g, "There is a " + what + " here.");
    }
    /* open containers that hold something */
    for (Item *box in g.Items) {
        if (box.Loc != r.Id || !box.Container || !box.Open) continue;
        auto inside = contents(g, box);
        if (inside.Count() > 0) say(g, "In " + box.The() + ": " + name_list(&inside) + ".");
    }
    printf("%s\n", (const char *) dim(g, exits_line(g, r)));
    r.Visited = true;
}

/* ---------------------------------------------------------------- scoring */

static void award(Game *g, String reason, int points) {
    if (g.Award(reason, points))
        printf("%s\n", (const char *) accent(g, f"[Your score went up by {points}.]"));
}

static String rank(int score) {
    if (score >= 100) return "Master of the Lantern Below";
    if (score >= 80) return "Cartographer Royal";
    if (score >= 60) return "Chief Surveyor";
    if (score >= 40) return "Surveyor";
    if (score >= 20) return "Junior Surveyor";
    return "Lost Tourist";
}

void show_score(Game *g) {
    int placed = 0;
    for (Item *i in g.Items)
        if (i.Plate && i.Loc == "orrery") placed++;
    say(g, f"Your score is {g.Score} of {g.MaxScore}, in {g.Moves} moves. You have set {placed} of the 5 star plates. That makes you a {rank(g.Score)}.");
}

/* ---------------------------------------------------------------- objects */

static void ask_which(Game *g, Command *c, String phrase, List<Item*> *hits) {
    auto names = List<String>();
    for (Item *i in hits) names.Add(i.The());
    String last = names.Last();
    names.RemoveAt(names.Count() - 1);
    say(g, "Which do you mean, " + names.Join(", ") + " or " + last + "?");
    g.Pending = c.Raw;
    g.PendingPhrase = phrase;
}

/* The one item PHRASE names here.  PREFER ("held" or "here") breaks a tie.
   null after saying why. */
static Item *resolve(Game *g, Command *c, String phrase, String prefer) {
    if (phrase == "it" || phrase == "them") {
        if (g.It != null && g.Visible(g.It)) return g.It;
        say(g, "I'm not sure what you mean by \"" + phrase + "\".");
        return null;
    }
    auto words = phrase.Split(" ");
    defer delete words;
    auto hits = List<Item*>();
    for (Item *i in g.Items)
        if (g.Visible(i) && i.Matches(words)) hits.Add(i);
    if (hits.Count() > 1 && !prefer.Empty()) {
        auto better = List<Item*>();
        for (Item *i in hits) {
            bool held = g.Carried(i);
            if ((prefer == "held" && held) || (prefer == "here" && !held)) better.Add(i);
        }
        if (better.Count() > 0) {
            hits.Clear();
            for (Item *i in better) hits.Add(i);
        } else if (prefer == "here" && c.Verb == "take") {
            /* TAKE PLATE with every plate in hand */
            say(g, "You already have " + name_list(&hits) + ".");
            return null;
        }
    }
    if (hits.Count() > 1) {
        /* a scenery fixture and a loose thing of the same name: the loose one */
        auto loose = List<Item*>();
        for (Item *i in hits)
            if (!i.Scenery) loose.Add(i);
        if (loose.Count() == 1) return loose.Get(0);
        ask_which(g, c, phrase, &hits);
        return null;
    }
    if (hits.Count() == 0) {
        if (!g.IsLit()) say(g, "It's too dark to see anything like that.");
        else say(g, quip(g, "not_here", null, "You can't see any {what} here.").Replace("{what}", phrase));
        return null;
    }
    g.It = hits.Get(0);
    return hits.Get(0);
}

static Item *held_item(Game *g, String id) {
    Item *i = g.ItemById(id);
    return i != null && g.Carried(i) ? i : null;
}

static int plates_set(Game *g) {
    int n = 0;
    for (Item *i in g.Items)
        if (i.Plate && i.Loc == "orrery") n++;
    return n;
}

/* A hidden thing comes to light at LOC. */
static void reveal(Game *g, String id, String loc) {
    Item *i = g.ItemById(id);
    i.Hidden = false;
    i.Loc = loc;
}

/* ---------------------------------------------------------------- moving */

static void go(Game *g, String dir) {
    Room *r = g.Current();
    if (dir == "back") {
        if (g.Prev.Empty()) {
            say(g, "You haven't been anywhere yet.");
            return;
        }
        for (Exit *e in r.Exits)
            if (e.To == g.Prev && exit_open_p(g, e)) {
                go(g, e.Dir);
                return;
            }
        say(g, "You can't go back that way from here.");
        return;
    }
    Exit *e = r.ExitFor(dir);
    if (e == null) {
        if (!g.IsLit()) say(g, "You grope around in the dark, but there's no way " + dir_name(dir) + ".");
        else if (dir == "in" || dir == "out") say(g, "You'll have to say which way.");
        else say(g, quip(g, "cant_go", null, "You can't go that way.").Replace("{dir}", dir_name(dir)));
        return;
    }
    if (!exit_open_p(g, e)) {
        say(g, e.Blocked.Empty() ? (String) "You can't go that way." : e.Blocked);
        return;
    }
    if (!e.Door.Empty()) {
        Item *door = g.ItemById(e.Door);
        if (!door.Open) {
            say(g, door.Locked ? "The " + door.Name + " is locked." : "The " + door.Name + " is closed.");
            return;
        }
    }
    g.Prev = g.Here;
    g.Here = e.To;
    describe_room(g, false);
}

/* ---------------------------------------------------------------- verbs */

static void examine(Game *g, Item *i) {
    String text = i.Desc;
    if (i.Id == "bell" && g.ItemById("hare").Hidden)
        text += " Wedged up inside its lip is something flat and silver, well out of reach of your fingers.";
    if (i.Id == "gull" || (i.Id == "nest" && g.ItemById("gullplate").Hidden && g.ItemById("gull").Loc == "gate"))
        text += " Whatever is shining under the gull, it isn't letting you near it.";
    if (i.Id == "silt" && g.ItemById("crown").Hidden)
        text += " Something round makes a bump near the top of the heap.";
    if (i.Id == "slab" && g.Flag("slab_moved")) text = "The slab lies pushed aside from the stairway.";
    if (i.Id == "valve" && g.Flag("drained")) text = "The valve wheel stands open. Fresh oil gleams on its spindle.";
    else if (i.Id == "valve" && g.Flag("valve_oiled")) text += " Oil glistens on the spindle.";
    if (i.Light) text += i.Lit ? " It is lit." : " It is dark.";
    if (i.Id == "rope" && g.Flag("well_rope")) text += " It's tied to the well's windlass post.";
    if (i.Id == "sarcophagus" && i.Open) text = "The lid has been levered aside.";
    say(g, text);
    if (i.Container && i.Open) {
        auto inside = contents(g, i);
        if (inside.Count() > 0) say(g, "In " + i.The() + ": " + name_list(&inside) + ".");
        else if (i.Id != "orrery") say(g, "It's empty.");
    }
    if (i.Id == "orrery") {
        int n = plates_set(g);
        say(g, n == 0 ? (String) "All five sockets are empty." : f"{n} of the five sockets hold a plate.");
    }
    if (i.Id == "folio") open_folio(g);
}

/* The folio gives up the heron plate the first time it's looked into. */
void open_folio(Game *g) {
    Item *heron = g.ItemById("heron");
    if (!heron.Hidden) return;
    reveal(g, "heron", "player");
    heron.Moved = true;
    say(g, "As you turn to the marked page, the bookmark slides out into your hand. It is a disc of silver, engraved with stars: the heron plate.");
    award(g, "find:heron", 4);
}

static void read_item(Game *g, Item *i) {
    if (i.Read.Empty()) {
        say(g, "There's nothing written on " + i.The() + ".");
        return;
    }
    say(g, i.Read);
    if (i.Id == "folio") open_folio(g);
}

static void take(Game *g, Item *i, bool quiet_ok) {
    if (g.Carried(i) && i.Loc == "player") {
        say(g, quip(g, "already_have", i, "You already have {the}."));
        return;
    }
    if (i.Id == "rope" && g.Flag("well_rope")) {
        say(g, "It's tied to the well. You'd have to untie it first.");
        return;
    }
    if (!i.Portable) {
        if (i.Id == "gull") say(g, "The gull would have your fingers off.");
        else if (i.Id == "bellrope") say(g, "It's fixed to the bell. You could pull it, though.");
        else if (i.Id == "slab" || i.Id == "sarcophagus") say(g, "It weighs as much as a cart.");
        else say(g, quip_for(g, "cant_take", i, "That's not something you can carry."));
        return;
    }
    i.Loc = "player";
    i.Moved = true;
    say(g, quiet_ok ? (String) "Taken." : "You take " + i.The() + ".");
    if (i.Plate) award(g, "find:" + i.Id, 4);
    if (i.Id == "key") award(g, "key", 5);
}

static void drop(Game *g, Item *i) {
    if (!g.Carried(i)) {
        say(g, quip(g, "not_held", i, "You aren't carrying {the}."));
        return;
    }
    i.Loc = g.Here;
    say(g, "Dropped.");
}

static void put_in(Game *g, Item *i, Item *box, String prep) {
    if (!g.Carried(i)) {
        say(g, "You aren't holding " + i.The() + ".");
        return;
    }
    if (i == box) {
        say(g, "That would take some doing.");
        return;
    }
    if (box.Id == "well") {
        if (i.Id == "rope") tie_rope(g);
        else say(g, "You'd never see it again.");
        return;
    }
    if (!box.Container) {
        say(g, "You can't put things " + (prep == "on" ? (String) "on" : (String) "in") + " " + box.The() + ".");
        return;
    }
    if (!box.Open) {
        say(g, "The " + box.Name + " is closed.");
        return;
    }
    if (box.Id == "orrery") {
        if (!i.Plate) {
            say(g, "The sockets are made for something flat and round, the size of your palm.");
            return;
        }
        i.Loc = "orrery";
        int n = plates_set(g);
        say(g, f"The {i.Name} settles into a socket with a soft click. ({n} of 5)");
        award(g, "set:" + i.Id, 10);
        if (n == 5 && !g.Flag("orrery_full")) {
            g.Set("orrery_full");
            say(g, "As the fifth plate clicks home, the whole orrery shivers and the bronze arms tremble on their bearings. Around its base the engraved words begin to glow with a pale, starry light.");
        }
        return;
    }
    i.Loc = box.Id;
    say(g, "You put " + i.The() + " in " + box.The() + ".");
}

static void tie_rope(Game *g) {
    Item *rope = held_item(g, "rope");
    if (rope == null) {
        say(g, "You don't have a rope.");
        return;
    }
    if (g.Here != "cloister") {
        say(g, "There's nothing here worth tying it to.");
        return;
    }
    rope.Loc = "cloister";
    rope.Moved = true;
    rope.Scenery = true;
    g.Set("well_rope");
    say(g, "You knot the rope firmly around the windlass post and drop the coil down the shaft. It uncoils into the dark and goes taut. You could climb down now.");
}

static void untie_rope(Game *g) {
    if (!g.Flag("well_rope") || g.Here != "cloister") {
        say(g, "There's nothing tied here.");
        return;
    }
    Item *rope = g.ItemById("rope");
    g.Flags.Set("well_rope", 0);
    rope.Loc = "player";
    rope.Scenery = false;
    say(g, "You haul the rope back up and untie it.");
}

/* Lever something with the bar (pry, push, lift, open). */
static void lever(Game *g, Item *i) {
    bool bar = held_item(g, "bar") != null;
    if (i.Id == "slab") {
        if (g.Flag("slab_moved")) {
            say(g, "It's already been moved aside.");
            return;
        }
        if (!bar) {
            say(g, "You strain at the slab but it doesn't move a hair. If only you had something to lever it with.");
            return;
        }
        g.Set("slab_moved");
        say(g, "You jam the flat end of the iron bar into the gap and throw your weight on it. With a groan the slab lifts, shifts, and grinds aside, uncovering a flight of worn steps leading down into the dark.");
        award(g, "slab", 5);
        return;
    }
    if (i.Id == "sarcophagus") {
        if (i.Open) {
            say(g, "The lid is already off.");
            return;
        }
        if (!bar) {
            say(g, "The stone lid is far too heavy to shift by hand. You'd need a lever.");
            return;
        }
        i.Open = true;
        say(g, "You set the bar into the chisel-mark and lean on it. The lid scrapes aside a hand's breadth, then another, until you can see in.");
        auto inside = contents(g, i);
        say(g, "Inside lie the bones of the astronomer, and on his chest, " + name_list(&inside) + ".");
        return;
    }
    if (i.Id == "bell") {
        knock_plate_loose(g, bar ? (String) "You reach up with the bar and work it into the lip of the bell. " : (String) "");
        return;
    }
    if (i.Id == "door") {
        say(g, "The oak is iron-bound and sound. You'd do better with its key.");
        return;
    }
    if (i.Id == "valve") {
        turn_valve(g);
        return;
    }
    say(g, "Nothing you can lever there.");
}

/* The hare plate comes out of the bell. */
static void knock_plate_loose(Game *g, String how) {
    Item *hare = g.ItemById("hare");
    if (!hare.Hidden) {
        say(g, how + "Nothing else is lodged in the bell.");
        return;
    }
    if (g.Here == "belfry" && how.Empty()) {
        say(g, "It's wedged up inside the lip of the bell, out of reach of your fingers.");
        return;
    }
    if (g.Here == "belfry") {
        reveal(g, "hare", "belfry");
        say(g, how + "With a ringing scrape the silver disc pops free and lands on the beam beside you.");
    } else {
        reveal(g, "hare", "tower");
        say(g, how + "Somewhere up in the dark, something comes loose. A silver disc spins down out of the gloom and rings off the flagstones at your feet.");
    }
}

static void ring_bell(Game *g) {
    if (g.Here == "tower") {
        say(g, "You haul on the bell rope. High above, the great bell swings and speaks: BONNNG. The whole tower hums with it, and dust sifts down around you.");
        knock_plate_loose(g, "");
        return;
    }
    if (g.Here == "belfry") {
        if (held_item(g, "bar") != null) {
            say(g, "You swing the bar against the bell. BONNNG! Your ears ring for a long time.");
            knock_plate_loose(g, "");
        } else {
            say(g, "You rap the bell with your knuckles. It makes a sound like a distant gong, and your knuckles hurt.");
        }
        return;
    }
    say(g, "There's no bell here.");
}

static void light(Game *g, Item *i) {
    if (!i.Light) {
        if (i.Id == "tinderbox") say(g, "The tinderbox is for lighting other things.");
        else say(g, "That won't burn usefully.");
        return;
    }
    if (i.Lit) {
        say(g, "It's already lit.");
        return;
    }
    if (g.Fuel <= 0) {
        say(g, "The reservoir is dry. The lantern won't light again.");
        return;
    }
    if (held_item(g, "tinderbox") == null) {
        say(g, "You have nothing to light it with.");
        return;
    }
    bool was_dark = !g.IsLit();
    i.Lit = true;
    say(g, "You strike a spark from the tinderbox and the lantern's wick catches, burning warm and yellow.");
    if (was_dark) describe_room(g, true);
}

static void extinguish(Game *g, Item *i) {
    if (!i.Light || !i.Lit) {
        say(g, "That isn't burning.");
        return;
    }
    i.Lit = false;
    say(g, "You turn down the wick and the lantern goes out.");
    if (!g.IsLit()) say(g, "It is now pitch dark.");
}

static void open_item(Game *g, Item *i) {
    if (i.Id == "sarcophagus" || i.Id == "slab") {
        lever(g, i);
        return;
    }
    if (i.Id == "folio") {
        read_item(g, i);
        return;
    }
    if (!i.Openable) {
        say(g, "That's not something you can open.");
        return;
    }
    if (i.Open) {
        say(g, "It's already open.");
        return;
    }
    if (i.Locked) {
        if (held_item(g, i.Key) != null) {
            i.Locked = false;
            say(g, "(first unlocking it with " + g.ItemById(i.Key).The() + ")");
        } else {
            say(g, "It's locked.");
            return;
        }
    }
    i.Open = true;
    say(g, i.Id == "door" ? (String) "The oak door swings open on stiff hinges." : (String) "Opened.");
}

static void close_item(Game *g, Item *i) {
    if (!i.Openable) {
        say(g, i.Id == "sarcophagus" ? (String) "You'd rather leave the astronomer some air." : (String) "That's not something you can close.");
        return;
    }
    if (!i.Open) {
        say(g, "It's already closed.");
        return;
    }
    i.Open = false;
    say(g, "Closed.");
}

static void lock_item(Game *g, Item *i, bool lock, Item *with) {
    if (i.Key.Empty()) {
        say(g, "There's no lock on that.");
        return;
    }
    Item *key = with != null ? with : held_item(g, i.Key);
    if (key == null) {
        say(g, "You have nothing to " + (lock ? (String) "lock" : (String) "unlock") + " it with.");
        return;
    }
    if (key.Id != i.Key) {
        say(g, "That doesn't fit the lock.");
        return;
    }
    if (lock && i.Open) {
        say(g, "You'll have to close it first.");
        return;
    }
    if (i.Locked == lock) {
        say(g, lock ? (String) "It's already locked." : (String) "It's already unlocked.");
        return;
    }
    i.Locked = lock;
    say(g, lock ? (String) "Locked." : (String) "The key turns with a gritty click. Unlocked.");
}

static void search(Game *g, Item *i) {
    if (i == null) {
        say(g, "You look around carefully but find nothing new. Try searching something in particular.");
        return;
    }
    if (i.Id == "ashes" || i.Id == "hearth") {
        Item *key = g.ItemById("key");
        if (!key.Hidden) {
            say(g, "Nothing else is hidden in the ashes.");
            return;
        }
        reveal(g, "key", "kitchen");
        say(g, "You rake your fingers through the cold ashes. Near the back of the hearth they close on something small and hard: a brass key.");
        return;
    }
    if (i.Id == "silt") {
        Item *crown = g.ItemById("crown");
        if (!crown.Hidden) {
            say(g, "You find nothing else in the silt but mud.");
            return;
        }
        reveal(g, "crown", "gallery");
        say(g, "You dig into the silt with both hands. It's cold and it stinks of the sea, but near the top of the heap your fingers find an edge, and you pull out a silver disc: the crown plate.");
        return;
    }
    if (i.Id == "nest") {
        say(g, "The nest is far up in the arch, and the gull is sitting on it.");
        return;
    }
    if (i.Id == "bell") {
        examine(g, i);
        return;
    }
    if (i.Container) {
        if (!i.Open) {
            say(g, "It's closed.");
            return;
        }
        auto inside = contents(g, i);
        say(g, inside.Count() > 0 ? "In " + i.The() + ": " + name_list(&inside) + "." : (String) "It's empty.");
        return;
    }
    say(g, "You find nothing of interest.");
}

static void turn_valve(Game *g) {
    if (g.Flag("drained")) {
        say(g, "The valve is already open as far as it goes.");
        return;
    }
    if (!g.Flag("valve_oiled")) {
        say(g, "You heave on the wheel until your shoulders crack. It's rusted solid and won't move an inch.");
        return;
    }
    g.Set("drained");
    say(g, "You heave on the wheel. The oil has done its work: with a shriek of iron the spindle turns, a quarter, a half, a full turn. Deep in the walls something gulps, then roars, as water pours away down hidden drains. Then silence, and the drip of an emptied cistern.");
    award(g, "drained", 5);
}

static void oil(Game *g, Item *i) {
    if (held_item(g, "oilcan") == null) {
        say(g, "You have nothing to oil it with.");
        return;
    }
    if (i.Id == "valve") {
        if (g.Flag("valve_oiled")) {
            say(g, "It's had plenty already.");
            return;
        }
        g.Set("valve_oiled");
        say(g, "You work the oilcan's spout into the crusted spindle and squeeze until oil runs out of every crack.");
        return;
    }
    if (i.Id == "door") {
        say(g, "The hinges are fine. It's the lock that's the problem.");
        return;
    }
    if (i.Id == "lantern") {
        say(g, "That's lamp oil it needs, and the lantern still has plenty.");
        return;
    }
    say(g, "That doesn't need oiling.");
}

static void feed_gull(Game *g, Item *food) {
    Item *gull = g.ItemById("gull");
    if (gull.Loc != g.Here) {
        say(g, "There's nothing here to feed.");
        return;
    }
    if (food == null || food.Id != "bread") {
        say(g, food == null ? (String) "You have nothing the gull wants." : (String) "The gull eyes it, decides it isn't food, and ignores you.");
        return;
    }
    if (!g.Carried(food)) {
        say(g, "You'd need to be holding the bread.");
        return;
    }
    food.Loc = "";
    gull.Loc = "";
    g.Set("gull_fed");
    reveal(g, "gullplate", "gate");
    say(g, "You toss the bread high. The gull launches off its nest with a scream, snatches it out of the air, and flaps away over the sea with its prize. In its hurry it has knocked something out of the nest: a silver disc clatters onto the stones at your feet.");
    award(g, "gull", 5);
}

static void throw_item(Game *g, Item *i, Item *at) {
    if (!g.Carried(i)) {
        say(g, "You aren't holding " + i.The() + ".");
        return;
    }
    if (at != null && at.Id == "gull") {
        feed_gull(g, i);
        return;
    }
    if (i.Id == "bread" && g.ItemById("gull").Loc == g.Here) {
        feed_gull(g, i);
        return;
    }
    if (at != null && at.Id == "bell" && i.Id == "bar") {
        ring_bell(g);
        return;
    }
    if (at != null && at.Id == "well") {
        say(g, "You'd never see it again. Best not.");
        return;
    }
    i.Loc = g.Here;
    say(g, "Thrown. It lands nearby.");
}

static void say_word(Game *g, String text) {
    String t = text.Trim().Lower();
    if (t.Empty()) {
        say(g, "Say what?");
        return;
    }
    if (t != MAGIC_WORD) {
        say(g, "You say \"" + text + "\" to the empty air. Nothing happens.");
        return;
    }
    if (g.Here != "lantern") {
        say(g, "\"Ilvaris.\" The name drops into the silence. Far below your feet, something hums, then is still.");
        return;
    }
    if (!g.Flag("orrery_full")) {
        say(g, "The word rings around the dome. The orrery's empty sockets seem to wait for something more.");
        return;
    }
    award(g, "finish", 10);
    printf("\n");
    say(g, g.Ending);
    g.Over = true;
    g.Won = true;
}

static void climb(Game *g, Item *i, String dir) {
    if (i == null) {
        if (dir.Empty()) say(g, "Climb what?");
        else go(g, dir);
        return;
    }
    if (i.Id == "rungs" || i.Id == "bellrope") {
        if (g.Here == "tower") go(g, "u");
        else go(g, dir.Empty() ? (String) "d" : dir);
        return;
    }
    if (i.Id == "well" || i.Id == "rope") {
        if (g.Here == "cloister") go(g, "d");
        else if (g.Here == "crypt") go(g, "u");
        else say(g, quip_for(g, "cant_climb", i, "You can't climb that."));
        return;
    }
    if (i.Id == "slab") {
        go(g, "d");
        return;
    }
    say(g, quip_for(g, "cant_climb", i, "You can't climb that."));
}

static void inventory(Game *g) {
    auto held = List<Item*>();
    for (Item *i in g.Items)
        if (i.Loc == "player") held.Add(i);
    if (held.Count() == 0) {
        say(g, "You're empty-handed.");
        return;
    }
    printf("You are carrying:\n");
    for (Item *i in held) {
        String line = "  " + i.Name;
        if (i.Light && i.Lit) line += " (lit)";
        printf("%s\n", (const char *) line);
    }
}

static String hint(Game *g) {
    Item *lantern = g.ItemById("lantern");
    if (!g.Carried(lantern)) return "There's a lantern in the scriptorium, west of the cloister. You'll want it before you go anywhere dark.";
    if (!lantern.Lit && g.Fuel > 0 && !g.Carried(g.ItemById("tinderbox")))
        return "The lantern needs a flame. Kitchens keep a tinderbox; there's a kitchen off the garden.";
    if (g.ItemById("key").Hidden) return "Old hearths keep secrets in their ashes.";
    if (g.ItemById("door").Locked) return "The brass key fits the oak door in the scriptorium.";
    if (g.ItemById("heron").Hidden) return "The library's folio has something marking a page. Read it.";
    if (g.ItemById("hare").Hidden) return "Something is lodged in the bell. A good hard ring might shake it loose: try pulling the bell rope in the tower.";
    if (g.ItemById("gullplate").Hidden) return "The gull at the gate is sitting on something. Gulls will do anything for food.";
    if (!g.Flag("slab_moved")) return "The chapel slab has a gap along one edge. One of the gate's bars is loose.";
    if (!g.ItemById("sarcophagus").Open) return "The astronomer's sarcophagus needs the same trick as the slab.";
    if (!g.Flag("valve_oiled")) return "The valve in the undercroft is rusted fast. There was an oilcan up in the belfry.";
    if (!g.Flag("drained")) return "Now that it's oiled, turn the valve.";
    if (g.ItemById("crown").Hidden) return "Things settle in silt. Search the drowned gallery.";
    if (!g.Flag("orrery_full")) return "Set all five plates in the orrery, in the Lantern Below.";
    return "The folio names the evening star. Say her name in the Lantern Below.";
}

String hint_text(Game *g) {
    return hint(g);
}

static void help(Game *g) {
    say(g, "Type what you want to do, in plain words. A few examples:");
    say_raw("  NORTH (or N), UP, BACK        LOOK, EXAMINE SLAB (X SLAB)");
    say_raw("  TAKE LANTERN, TAKE ALL        DROP ALL EXCEPT JOURNAL");
    say_raw("  OPEN DOOR, UNLOCK DOOR WITH KEY, PUT PLATE IN ORRERY");
    say_raw("  LIGHT LANTERN WITH TINDERBOX  PRY SLAB WITH BAR, SEARCH ASHES");
    say_raw("  N. E. TAKE ROPE THEN W        (several commands on one line)");
    say_raw("  INVENTORY (I), MAP, MAP ALL, SCORE, HINT, AGAIN (G)");
    say_raw("  SAVE, RESTORE, QUIT");
    say(g, "IT means the last thing you mentioned. When a word could mean two things, the game asks which.");
}

static bool needs_object(Game *g, Command *c, String what) {
    if (c.Objects.Count() > 0 || c.All) return true;
    say(g, what + " what?");
    return false;
}

/* The single direct object of C, or null after saying why. */
static Item *one_object(Game *g, Command *c, String prefer) {
    if (c.Objects.Count() > 1 || c.All) {
        say(g, "You can only do that to one thing at a time.");
        return null;
    }
    return resolve(g, c, c.Objects.Get(0), prefer);
}

/* The items TAKE ALL / DROP ALL would act on. */
static List<Item*> all_items(Game *g, Command *c, bool held) {
    auto out = List<Item*>();
    for (Item *i in g.Items) {
        if (!g.Visible(i) || i.Scenery || !i.Portable) continue;
        if (held != (i.Loc == "player")) continue;
        if (!held && i.Loc != g.Here) continue;
        bool skip = false;
        for (String ex in c.Except) {
            auto words = ex.Split(" ");
            if (i.Matches(words)) skip = true;
            delete words;
        }
        if (!skip) out.Add(i);
    }
    return out;
}

/* Run VERB on each object of C (TAKE A AND B, DROP ALL). */
static void each(Game *g, Command *c, String prefer, bool held_for_all) {
    auto targets = List<Item*>();
    if (c.All) {
        auto all = all_items(g, c, held_for_all);
        for (Item *i in all) targets.Add(i);
        if (targets.Count() == 0) {
            say(g, held_for_all ? (String) "You aren't carrying anything to drop." : (String) "There's nothing here to take.");
            return;
        }
    }
    for (String p in c.Objects) {
        Item *i = resolve(g, c, p, prefer);
        if (i == null) return;
        targets.Add(i);
    }
    bool many = targets.Count() > 1 || c.All;
    for (Item *i in targets) {
        if (many) printf("%s: ", (const char *) i.Name);
        if (c.Verb == "take") take(g, i, true);
        else if (c.Verb == "drop") drop(g, i);
        else if (c.Verb == "examine") examine(g, i);
    }
}

static bool meta_verb_p(String v) {
    /* (USE counts its turn in the verb it turns into) */
    return v == "score" || v == "map" || v == "help" || v == "hint" || v == "save" || v == "restore"
           || v == "quit" || v == "exits" || v == "use";
}

/* One turn passes. */
void game_tick(Game *g) {
    g.Moves++;
    Item *lantern = g.ItemById("lantern");
    if (lantern.Lit) {
        g.Fuel--;
        if (g.Fuel == 40 || g.Fuel == 15)
            say(g, warn(g, "The lantern's flame is getting low."));
        if (g.Fuel <= 0) {
            lantern.Lit = false;
            say(g, warn(g, "The lantern gutters and goes out. Its oil is spent."));
        }
    }
}

static void do_verb(Game *g, Command *c) {
    String v = c.Verb;
    Item *ind = null;
    if (!c.Indirect.Empty() && v != "say") {
        ind = resolve(g, c, c.Indirect, v == "put" || v == "throw" || v == "give" || v == "feed" ? (String) "here" : (String) "held");
        if (ind == null) return;
    }
    if (!meta_verb_p(v)) game_tick(g);
    switch (v) {
    case "go":
        go(g, c.Dir);
        break;
    case "look":
        if (c.Objects.Count() > 0) each(g, c, "", false);
        else describe_room(g, true);
        break;
    case "exits":
        say(g, exits_line(g, g.Current()));
        break;
    case "examine":
        if (c.Objects.Count() == 0 && !c.All) describe_room(g, true);  /* OBSERVE, X */
        else each(g, c, "", false);
        break;
    case "read": {
        if (!needs_object(g, c, "Read")) break;
        Item *i = one_object(g, c, "");
        if (i != null) read_item(g, i);
        break;
    }
    case "take":
        if (!needs_object(g, c, "Take")) break;
        if (c.Prep == "from" || c.Prep == "out" || c.Prep == "off") c.Indirect = "";
        each(g, c, "here", false);
        break;
    case "drop":
        if (!needs_object(g, c, "Drop")) break;
        each(g, c, "held", true);
        break;
    case "put": {
        if (!needs_object(g, c, "Put")) break;
        if (ind == null) {
            say(g, "Put it where?");
            break;
        }
        if (c.All) {
            auto all = all_items(g, c, true);
            for (Item *i in all) {
                printf("%s: ", (const char *) i.Name);
                put_in(g, i, ind, c.Prep);
            }
            break;
        }
        for (String p in c.Objects) {
            Item *i = resolve(g, c, p, "held");
            if (i == null) break;
            if (c.Objects.Count() > 1) printf("%s: ", (const char *) i.Name);
            put_in(g, i, ind, c.Prep);
        }
        break;
    }
    case "open": {
        if (!needs_object(g, c, "Open")) break;
        Item *i = one_object(g, c, "");
        if (i != null) open_item(g, i);
        break;
    }
    case "close": {
        if (!needs_object(g, c, "Close")) break;
        Item *i = one_object(g, c, "");
        if (i != null) close_item(g, i);
        break;
    }
    case "unlock":
    case "lock": {
        if (!needs_object(g, c, v == "lock" ? (String) "Lock" : (String) "Unlock")) break;
        Item *i = one_object(g, c, "");
        if (i != null) lock_item(g, i, v == "lock", ind);
        break;
    }
    case "light":
    case "extinguish": {
        if (!needs_object(g, c, v == "light" ? (String) "Light" : (String) "Extinguish")) break;
        Item *i = one_object(g, c, "held");
        if (i == null) break;
        if (v == "light") light(g, i);
        else extinguish(g, i);
        break;
    }
    case "inventory":
        inventory(g);
        break;
    case "push":
    case "pry": {
        if (!needs_object(g, c, v == "pry" ? (String) "Pry" : (String) "Push")) break;
        Item *i = one_object(g, c, "here");
        if (i == null) break;
        if (ind != null && ind.Id != "bar") {
            say(g, "That won't make a good lever.");
            break;
        }
        if (i.Portable && v == "push") say(g, "You push " + i.The() + " around a bit. Nothing comes of it.");
        else lever(g, i);
        break;
    }
    case "pull": {
        if (!needs_object(g, c, "Pull")) break;
        Item *i = one_object(g, c, "here");
        if (i == null) break;
        if (i.Id == "bellrope") ring_bell(g);
        else if (i.Id == "bar" && !g.Carried(i)) take(g, i, false);
        else if (i.Id == "rope" && g.Flag("well_rope")) say(g, "It's tied fast. It'll hold your weight.");
        else if (i.Id == "valve") turn_valve(g);
        else say(g, quip_for(g, "nothing", i, "Nothing happens."));
        break;
    }
    case "ring":
        if (c.Objects.Count() > 0) {
            Item *i = one_object(g, c, "");
            if (i == null) break;
            if (i.Id != "bell" && i.Id != "bellrope") {
                say(g, "That doesn't ring.");
                break;
            }
        }
        ring_bell(g);
        break;
    case "climb": {
        Item *i = null;
        if (c.Objects.Count() > 0) {
            i = one_object(g, c, "here");
            if (i == null) break;
        }
        climb(g, i, c.Dir);
        break;
    }
    case "enter":
        if (c.Objects.Count() > 0) {
            Item *i = one_object(g, c, "");
            if (i == null) break;
            if (i.Id == "well") go(g, "d");
            else if (i.Id == "door") go(g, "w");
            else say(g, "You can't get into that.");
        } else {
            go(g, "in");
        }
        break;
    case "tie": {
        if (!needs_object(g, c, "Tie")) break;
        Item *i = one_object(g, c, "held");
        if (i == null) break;
        if (i.Id != "rope") {
            say(g, "You can't tie that.");
            break;
        }
        if (ind != null && ind.Id != "well") {
            say(g, "That's no good to tie it to.");
            break;
        }
        tie_rope(g);
        break;
    }
    case "untie":
        untie_rope(g);
        break;
    case "give":
    case "feed":
    case "throw": {
        if (!needs_object(g, c, v == "feed" ? (String) "Feed" : v == "give" ? (String) "Give" : (String) "Throw")) break;
        Item *i = one_object(g, c, v == "feed" ? (String) "" : (String) "held");
        if (i == null) break;
        if (v == "feed" && i.Id == "gull") {
            feed_gull(g, ind != null ? ind : held_item(g, "bread"));
            break;
        }
        if (v == "feed" && ind != null && ind.Id == "gull") {
            feed_gull(g, i);
            break;
        }
        if (v == "throw") {
            throw_item(g, i, ind);
            break;
        }
        if (ind == null) {
            if (g.ItemById("gull").Loc == g.Here) feed_gull(g, i);
            else say(g, "Give it to whom?");
            break;
        }
        if (ind.Id == "gull") feed_gull(g, i);
        else say(g, "There's no one to give it to.");
        break;
    }
    case "eat": {
        if (!needs_object(g, c, "Eat")) break;
        Item *i = one_object(g, c, "");
        if (i == null) break;
        if (i.Id == "bread") say(g, "You gnaw at the crust. It's hard as stone, and something with a beak would want it more than you.");
        else say(g, quip_for(g, "not_food", i, "That's not food."));
        break;
    }
    case "drink":
        say(g, g.Here == "crypt" && !g.Flag("drained") ? (String) "The black water smells of rot. No thank you." : (String) "There's nothing fit to drink.");
        break;
    case "search": {
        Item *i = null;
        if (c.Objects.Count() > 0) {
            i = one_object(g, c, "here");
            if (i == null) break;
        } else if (g.Here == "kitchen") {
            i = g.ItemById("ashes");
        } else if (g.Here == "gallery" && g.IsLit()) {
            i = g.ItemById("silt");
        }
        if (!g.IsLit()) {
            say(g, "You fumble about in the dark and find nothing.");
            break;
        }
        search(g, i);
        break;
    }
    case "turn": {
        if (!needs_object(g, c, "Turn")) break;
        Item *i = one_object(g, c, "");
        if (i == null) break;
        if (i.Id == "valve") turn_valve(g);
        else if (i.Id == "orrery") say(g, g.Flag("orrery_full") ? (String) "The arms strain against something. They want a word, not a hand." : (String) "The arms won't move by hand.");
        else if (i.Light) light(g, i);
        else say(g, "It doesn't turn.");
        break;
    }
    case "oil": {
        if (!needs_object(g, c, "Oil")) break;
        Item *i = one_object(g, c, "here");
        if (i != null) oil(g, i);
        break;
    }
    case "say":
        say_word(g, c.Text);
        break;
    case "wait":
        say(g, "Time passes. Somewhere, the sea keeps rising.");
        break;
    case "listen":
        if (g.Here == "belfry" || g.Here == "tower") say(g, "The wind moans through the tower.");
        else if (g.Current().Z < 0) say(g, "Water drips, slow and patient, somewhere in the dark.");
        else say(g, "Waves, gulls, and the wind off the sea.");
        break;
    case "smell":
        if (g.Here == "garden") say(g, "Fennel, rosemary and salt.");
        else if (g.Here == "kitchen") say(g, "Old smoke.");
        else if (g.Current().Z < 0) say(g, "Damp stone and old water.");
        else say(g, "Salt air.");
        break;
    case "touch":
    case "kiss":
    case "hug":
    case "attack": {
        /* things done to something: a line for that thing, or for the verb */
        Item *i = null;
        if (c.Objects.Count() > 0) {
            i = one_object(g, c, "");
            if (i == null) break;
        }
        String plain = v == "touch" ? (String) "Cold and damp, like everything on this island."
                     : v == "attack" ? (String) "Violence won't help you here."
                     : (String) "Nothing comes of that.";
        if (i == null && v != "touch") say(g, quip(g, v + "_air", null, plain));
        else say(g, quip_for(g, v, i, plain));
        break;
    }
    case "swim":
        say(g, quip(g, "swim", null, "The water here is cold enough to stop your heart. Find another way."));
        break;
    case "jump":
    case "fly":
        say(g, quip(g, v, null, "You jump on the spot. You feel slightly sillier."));
        break;
    case "sleep":
        say(g, quip(g, "sleep", null, "Not with the tide rising."));
        break;
    case "sing":
        say(g, quip(g, "sing", null, "Your voice comes back to you from the stones, thinner than it went out."));
        break;
    case "dance":
    case "cry":
    case "laugh":
    case "scream":
    case "sit":
    case "think":
    case "hide":
    case "swear":
    case "pretend":
        say(g, quip(g, v, null, "You do. Nothing on the island takes any notice."));
        break;
    case "use": {
        /* USE BAR ON SLAB: the item says what using it means */
        if (!needs_object(g, c, "Use")) break;
        Item *i = one_object(g, c, "held");
        if (i == null) break;
        if (i.Use.Empty()) {
            say(g, quip(g, "use_what", i, "Use {the} how, exactly? Try saying what you want to do with it."));
            break;
        }
        if (i.Use.Contains("{target}") && ind == null) {
            say(g, "Use " + i.The() + " on what?");
            break;
        }
        String cmd = i.Use.Replace("{self}", i.Words.Get(0));
        if (ind != null) cmd = cmd.Replace("{target}", ind.Words.Get(0));
        auto cmds = parse_line(g, cmd);
        g.ParseError = "";
        for (Command *uc in cmds) perform(g, uc);
        break;
    }
    case "pray":
        say(g, g.Here == "chapel" ? (String) "You bow your head before the bare altar. For a moment the wind drops." : (String) "You murmur a prayer for the brothers of Saint Vesper.");
        break;
    case "talk":
        if (c.Objects.Count() > 0 && c.Objects.Get(0).Contains("gull") && g.ItemById("gull").Loc == g.Here)
            say(g, "The gull regards you with contempt.");
        else
            chat_talk(g, c.Text.Empty() ? c.Raw : c.Text);  /* the journal answers */
        break;
    case "wake":
    case "shake":
    case "wave":
    case "knock":
    case "fill":
    case "empty":
        say(g, quip(g, "nothing", null, "Nothing comes of that."));
        break;
    case "draw":
        say(g, "You add a few careful lines to your journal. (MAP shows what you've drawn.)");
        break;
    case "map":
        if (held_item(g, "journal") == null) {
            say(g, "Your map is in your survey journal, and you aren't carrying it.");
            break;
        }
        draw_map(g, c.All);
        break;
    case "score":
        show_score(g);
        break;
    case "help":
        help(g);
        break;
    case "hint":
        say(g, hint(g));
        break;
    case "save":
        if (save_game(g, g.SavePath) == 0) say(g, "Saved to " + g.SavePath + ".");
        else say(g, "Couldn't write " + g.SavePath + ".");
        break;
    case "restore":
        if (restore_game(g, g.SavePath)) {
            say(g, "Restored.");
            describe_room(g, true);
        } else {
            say(g, "There's no saved game at " + g.SavePath + ".");
        }
        break;
    case "quit":
        g.Over = true;
        break;
    default:
        say(g, "I understood the verb \"" + v + "\", but not what to do with it there.");
        break;
    }
}

/* Do C, and tell the journal what came of it: a joke at the player's expense,
   points, a new room.  The journal's banter remembers the last few. */
void perform(Game *g, Command *c) {
    String was = g.Here;
    int score = g.Score;
    g.LastQuip = "";
    g.LastSaid = "";
    do_verb(g, c);
    String v = c.Verb;
    String raw = c.Raw.Trim();
    bool quiet = meta_verb_p(v) || v == "look" || v == "examine" || v == "read" || v == "inventory"
                 || v == "talk" || v == "go" || v == "again";
    if (g.Score > score) {
        chat_event("did \"" + raw + "\" and earned points, well done");
    } else if (!quiet && g.Here == was) {
        /* the game's answer, first sentence: what the journal might tease */
        String told = g.LastQuip.Empty() ? g.LastSaid.Trim() : g.LastQuip;
        int dot = told.IndexOf(". ");
        if (dot > 0) told = told.Substr(0, dot + 1);
        if (told.Length() > 140) told = told.Substr(0, 140) + "...";
        if (!told.Empty() && told != "Taken." && told != "Dropped." && told != "Done.")
            chat_event("tried \"" + raw + "\" and was told: " + told);
    }
    if (g.Here != was) chat_event("walked into the " + g.Current().Name);
    g.LastQuip = "";
}
