/* world.cy — load the world from TOML, and save/restore a game as TOML. */

#include <stdio.h>
#include <string.h>
#include "game.h"
#include "file.h"

static String req_string(TomlValue *t, String key, String what) {
    TomlValue *v = t.Key(key);
    if (v == null || !v.IsString()) throw new WorldError(what + ": needs a string `" + key + "`");
    return v.Str;
}

static Exit *load_exit(String dir, TomlValue *v, String room) {
    Exit *e = new Exit();
    e.Dir = dir;
    if (v.IsString()) {
        e.To = v.Str;
    } else if (v.IsTable()) {
        e.To = v.GetString("to", "");
        e.When = v.GetString("when", "");
        e.Door = v.GetString("door", "");
        e.Blocked = v.GetString("blocked", "");
    } else {
        delete e;
        throw new WorldError("room " + room + ": exit " + dir + " must be a room id or a table");
    }
    return e;
}

static Room *load_room(String id, TomlValue *t) {
    Room *r = new Room();
    try {
        r.Id = id;
        r.Name = req_string(t, "name", "room " + id);
        r.Short = t.GetString("short", r.Name);
        r.Desc = req_string(t, "desc", "room " + id);
        r.Dark = t.GetBool("dark", false);
        TomlValue *pos = t.Key("pos");
        if (pos == null || !pos.IsArray() || pos.Count() != 3)
            throw new WorldError("room " + id + ": pos must be [x, y, level]");
        r.X = (int) pos.At(0).Int;
        r.Y = (int) pos.At(1).Int;
        r.Z = (int) pos.At(2).Int;
        TomlValue *exits = t.Key("exits");
        if (exits != null)
            for (auto dir, v in exits.Fields) r.Exits.Add(load_exit(dir, v, id));
        TomlValue *notes = t.Key("notes");
        if (notes != null) {
            for (int i = 0; i < notes.Count(); i++) {
                TomlValue *nv = notes.At(i);
                owned auto n = new Note();
                n.When = nv.GetString("when", "");
                n.Unless = nv.GetString("unless", "");
                n.Text = nv.GetString("text", "");
                r.Notes.Add(move n);
            }
        }
    } catch (Exception e) {
        delete r;
        throw;
    }
    return r;
}

static Item *load_item(String id, TomlValue *t) {
    Item *it = new Item();
    try {
        it.Id = id;
        it.Name = req_string(t, "name", "item " + id);
        it.Desc = t.GetString("desc", "You see nothing special about the " + it.Name + ".");
        it.Here = t.GetString("here", "");
        it.Read = t.GetString("read", "");
        auto words = t.GetStrings("words");
        for (String w in words) it.Words.Add(w);
        auto adjs = t.GetStrings("adj");
        for (String a in adjs) it.Adjs.Add(a);
        it.Loc = t.GetString("where", "");
        it.Key = t.GetString("key", "");
        it.Use = t.GetString("use", "");
        it.Scenery = t.GetBool("scenery", false);
        it.Portable = t.GetBool("portable", !it.Scenery);
        it.Container = t.GetBool("container", false);
        it.Openable = t.GetBool("openable", false);
        it.Open = t.GetBool("open", false);
        it.Locked = t.GetBool("locked", false);
        it.Light = t.GetBool("light", false);
        it.Lit = t.GetBool("lit", false);
        it.Hidden = t.GetBool("hidden", false);
        it.Plate = t.GetBool("plate", false);
    } catch (Exception e) {
        delete it;
        throw;
    }
    return it;
}

static Banter *load_banter(TomlValue *t) {
    Banter *b = new Banter();
    auto words = t.GetStrings("words");
    for (String w in words) b.Words.Add(w.Lower());
    auto replies = t.GetStrings("replies");
    for (String r in replies) b.Replies.Add(r);
    b.Room = t.GetString("room", "");
    if (b.Words.Count() == 0 || b.Replies.Count() == 0) {
        delete b;
        throw new WorldError("a [[banter]] entry needs words and replies");
    }
    return b;
}

/* Read the world at PATH.  Throws TomlError or WorldError. */
Game *load_world(String path) {
    TomlValue *doc = Toml.ParseFile(path);
    defer delete doc;
    Game *g = new Game();
    try {
        g.Title = doc.GetString("title", "ADVENTURE");
        g.Intro = doc.GetString("intro", "");
        g.Ending = doc.GetString("ending", "");
        g.Start = req_string(doc, "start", "the world");
        TomlValue *levels = doc.Key("levels");
        if (levels != null)
            for (auto k, v in levels.Fields)
                if (v.IsString()) g.LevelNames.Set(k, v.Str);
        TomlValue *rooms = doc.Key("rooms");
        if (rooms == null) throw new WorldError("the world has no [rooms]");
        for (auto id, rt in rooms.Fields) g.Rooms.Add(load_room(id, rt));
        TomlValue *items = doc.Key("items");
        if (items != null)
            for (auto id, itv in items.Fields) g.Items.Add(load_item(id, itv));
        TomlValue *quips = doc.Key("quips");
        if (quips != null)
            for (auto key, v in quips.Fields) {
                owned auto q = new Quip();
                q.Key = key;
                auto lines = quips.GetStrings(key);
                for (String l in lines) q.Lines.Add(l);
                g.Quips.Add(move q);
            }
        TomlValue *banter = doc.Key("banter");
        if (banter != null)
            for (int i = 0; i < banter.Count(); i++) g.Banters.Add(load_banter(banter.At(i)));
        /* every reference must lead somewhere */
        if (g.RoomById(g.Start) == null) throw new WorldError("start room " + g.Start + " doesn't exist");
        for (Room *r in g.Rooms)
            for (Exit *e in r.Exits) {
                if (!e.To.Empty() && g.RoomById(e.To) == null)
                    throw new WorldError("room " + r.Id + ": exit " + e.Dir + " leads to unknown room " + e.To);
                if (!e.Door.Empty() && g.ItemById(e.Door) == null)
                    throw new WorldError("room " + r.Id + ": exit " + e.Dir + " has unknown door " + e.Door);
            }
        for (Item *i in g.Items)
            if (!i.Loc.Empty() && i.Loc != "player" && g.RoomById(i.Loc) == null && g.ItemById(i.Loc) == null)
                throw new WorldError("item " + i.Id + " is in unknown place " + i.Loc);
        g.Here = g.Start;
    } catch (Exception e) {
        delete g;
        throw;
    }
    return g;
}

/* ---- saving ---- */

int save_game(Game *g, String path) {
    TomlValue *doc = TomlValue.NewTable();
    defer delete doc;
    doc.Put("here", TomlValue.NewString(g.Here));
    doc.Put("prev", TomlValue.NewString(g.Prev));
    doc.Put("score", TomlValue.NewInt(g.Score));
    doc.Put("moves", TomlValue.NewInt(g.Moves));
    doc.Put("fuel", TomlValue.NewInt(g.Fuel));
    TomlValue *visited = TomlValue.NewArray();
    for (Room *r in g.Rooms)
        if (r.Visited) visited.Append(TomlValue.NewString(r.Id));
    doc.Put("visited", move visited);
    TomlValue *flags = TomlValue.NewTable();
    for (auto k, v in g.Flags)
        if (v != 0) flags.Put(k, TomlValue.NewBool(true));
    doc.Put("flags", move flags);
    TomlValue *items = TomlValue.NewTable();
    for (Item *i in g.Items) {
        TomlValue *t = TomlValue.NewTable();
        t.Put("where", TomlValue.NewString(i.Loc));
        t.Put("open", TomlValue.NewBool(i.Open));
        t.Put("locked", TomlValue.NewBool(i.Locked));
        t.Put("lit", TomlValue.NewBool(i.Lit));
        t.Put("hidden", TomlValue.NewBool(i.Hidden));
        t.Put("moved", TomlValue.NewBool(i.Moved));
        items.Put(i.Id, move t);
    }
    doc.Put("items", move items);
    String text = "# The Lantern Below: a saved game\n" + doc.ToToml();
    return File.WriteText(path, text);
}

/* Restore the game saved at PATH into G.  False (and G untouched) when the
   file can't be read or isn't a save of this world. */
bool restore_game(Game *g, String path) {
    if (!File.IsFile(path)) return false;
    TomlValue *doc = null;
    try {
        doc = Toml.ParseFile(path);
    } catch (TomlError e) {
        return false;
    }
    defer delete doc;
    String here = doc.GetString("here", "");
    if (g.RoomById(here) == null) return false;
    TomlValue *items = doc.Key("items");
    if (items == null) return false;
    for (auto id, t in items.Fields)
        if (g.ItemById(id) == null) return false;
    g.Here = here;
    g.Prev = doc.GetString("prev", "");
    g.Score = (int) doc.GetInt("score", 0);
    g.Moves = (int) doc.GetInt("moves", 0);
    g.Fuel = (int) doc.GetInt("fuel", 400);
    g.Flags.Clear();
    TomlValue *flags = doc.Key("flags");
    if (flags != null)
        for (auto k, v in flags.Fields) g.Set(k);
    for (Room *r in g.Rooms) r.Visited = false;
    auto visited = doc.GetStrings("visited");
    for (String id in visited) {
        Room *r = g.RoomById(id);
        if (r != null) r.Visited = true;
    }
    for (auto id, t in items.Fields) {
        Item *i = g.ItemById(id);
        i.Loc = t.GetString("where", i.Loc);
        i.Open = t.GetBool("open", i.Open);
        i.Locked = t.GetBool("locked", i.Locked);
        i.Lit = t.GetBool("lit", i.Lit);
        i.Hidden = t.GetBool("hidden", i.Hidden);
        i.Moved = t.GetBool("moved", i.Moved);
    }
    g.It = null;
    g.Pending = "";
    g.Over = false;
    return true;
}
