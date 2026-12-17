/* game.h — The Lantern Below: the world model shared by every unit.

   The rooms, items and their text come from data/world.toml (world.cy);
   this header holds the classes and the functions each unit provides. */

#ifndef DUNGEON_GAME_H
#define DUNGEON_GAME_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "list.h"
#include "map.h"
#include "toml.h"

/* The word that finishes the game: it's in the folio. */
#define MAGIC_WORD "ilvaris"

class WorldError : Exception {
    WorldError(String msg) : base(msg) { }
};

/* One way out of a room. */
class Exit {
    String Dir;       /* n s e w u d in out */
    String To;        /* room id; "" when it never opens */
    String When;      /* a flag that must be set first */
    String Door;      /* an item that must be open first */
    String Blocked;   /* said when the way is shut */

    Exit() {
        Dir = "";
        To = "";
        When = "";
        Door = "";
        Blocked = "";
    }
};

/* A sentence added to a room's description while a flag is (or isn't) set. */
class Note {
    String When;
    String Unless;
    String Text;
};

class Room {
    String Id;
    String Name;
    String Short;     /* the label on the map */
    String Desc;
    int X;
    int Y;
    int Z;
    bool Dark;
    bool Visited;
    List<owned Exit*> Exits;
    List<owned Note*> Notes;

    Room() {
        X = 0;
        Y = 0;
        Z = 0;
        Dark = false;
        Visited = false;
    }

    Exit *ExitFor(String dir) {
        for (Exit *e in Exits)
            if (e.Dir == dir) return e;
        return null;
    }
};

class Item {
    String Id;
    String Name;      /* "brass lantern" */
    String Desc;
    String Here;      /* how the room mentions it before it's first moved */
    String Read;      /* what reading it says */
    List<String> Words;  /* nouns */
    List<String> Adjs;
    String Loc;       /* a room id, "player", an item id (inside it), or "" */
    String Key;       /* the item that locks and unlocks it */
    String Use;       /* what USE <this> ON <target> means: "pry {target} with {self}" */
    bool Portable;
    bool Scenery;     /* part of the room: never listed */
    bool Container;
    bool Openable;
    bool Open;
    bool Locked;
    bool Light;
    bool Lit;
    bool Hidden;
    bool Moved;
    bool Plate;       /* one of the five star plates */

    Item() {
        Loc = "";
        Key = "";
        Use = "";
        Here = "";
        Read = "";
        Portable = true;
        Scenery = false;
        Container = false;
        Openable = false;
        Open = false;
        Locked = false;
        Light = false;
        Lit = false;
        Hidden = false;
        Moved = false;
        Plate = false;
    }

    /* Does every word of PHRASE name this item? */
    bool Matches(List<String> *phrase) {
        bool noun = false;
        for (String w in phrase) {
            bool known = false;
            for (String n in Words)
                if (n == w) { known = true; noun = true; }
            for (String a in Adjs)
                if (a == w) known = true;
            if (!known && w != Id) return false;
            if (w == Id) noun = true;
        }
        return noun;
    }

    String The() { return "the " + Name; }
};

/* A canned reply to small talk: when a line the parser can't use contains
   one of Words (a word or a phrase), say the next of Replies. */
class Banter {
    List<String> Words;
    String Room;              /* only here, or "" for anywhere */
    List<String> Replies;
    int Next;                 /* which reply comes next */

    Banter() {
        Room = "";
        Next = 0;
    }
};

/* Lines for one situation ("not_food", "attack"), said in turn. */
class Quip {
    String Key;
    List<String> Lines;
    int Next;

    Quip() { Next = 0; }
};

class Game {
    String Title;
    String Intro;
    String Ending;
    String Start;
    List<owned Room*> Rooms;
    List<owned Item*> Items;
    Map<String, String> LevelNames;  /* "0" → "Surface" */
    List<owned Banter*> Banters;
    List<owned Quip*> Quips;
    String Nickname;          /* "call me Cat" */
    String ParseNote;         /* what the parser corrected: (taking "burd" as "bird") */
    Map<String, int> Flags;   /* puzzle state, and "pts:" awards */
    String Here;
    String Prev;              /* where `back` goes */
    int Score;
    int MaxScore;
    int Moves;
    int Fuel;                 /* turns of lantern oil left */
    bool Over;
    bool Won;
    bool Color;
    bool Ascii;               /* plain map lines */
    bool Echo;                /* print commands read from a pipe */
    Item *It;                 /* what "it" means: lent */
    String Pending;           /* a command waiting for "which one?" */
    String PendingPhrase;
    String LastLine;          /* for `again` */
    String LastQuip;          /* the joke the last command earned, for the journal */
    String LastSaid;          /* the last thing say() printed */
    String ParseError;        /* why parse_line stopped early, or "" */
    String SavePath;

    Game() {
        Score = 0;
        MaxScore = 100;
        Moves = 0;
        Fuel = 400;
        Over = false;
        Won = false;
        Color = false;
        Ascii = false;
        Echo = false;
        It = null;
        Pending = "";
        PendingPhrase = "";
        LastLine = "";
        ParseError = "";
        ParseNote = "";
        LastQuip = "";
        LastSaid = "";
        Nickname = "";
        Prev = "";
        SavePath = "lantern.sav";
    }

    Room *RoomById(String id) {
        for (Room *r in Rooms)
            if (r.Id == id) return r;
        return null;
    }

    Item *ItemById(String id) {
        for (Item *i in Items)
            if (i.Id == id) return i;
        return null;
    }

    Room *Current() { return RoomById(Here); }

    bool Flag(String f) { return Flags.GetOr(f, 0) != 0; }
    void Set(String f) { Flags.Set(f, 1); }

    /* Is IT held, directly or inside something held? */
    bool Carried(Item *it) {
        String loc = it.Loc;
        for (int depth = 0; depth < 8; depth++) {
            if (loc == "player") return true;
            Item *box = ItemById(loc);
            if (box == null) return false;
            loc = box.Loc;
        }
        return false;
    }

    /* The room IT is in (through containers), or "" (held or nowhere). */
    String RoomOf(Item *it) {
        String loc = it.Loc;
        for (int depth = 0; depth < 8; depth++) {
            if (loc == "player" || loc.Empty()) return "";
            Item *box = ItemById(loc);
            if (box == null) return loc;
            loc = box.Loc;
        }
        return "";
    }

    /* Can the player see into everything between them and IT? */
    bool Reachable(Item *it) {
        String loc = it.Loc;
        for (int depth = 0; depth < 8; depth++) {
            Item *box = ItemById(loc);
            if (box == null) return true;
            if (box.Container && !box.Open) return false;
            loc = box.Loc;
        }
        return false;
    }

    /* Is there light here: daylight, or a lit lamp held or lying here? */
    bool IsLit() {
        Room *r = Current();
        if (r == null || !r.Dark) return true;
        for (Item *i in Items)
            if (i.Light && i.Lit && (Carried(i) || RoomOf(i) == Here)) return true;
        return false;
    }

    /* Can the player see IT right now? */
    bool Visible(Item *it) {
        if (it.Hidden || it.Loc.Empty()) return false;
        if (Carried(it)) return Reachable(it) || it.Loc == "player";
        if (RoomOf(it) != Here) return false;
        return IsLit() && Reachable(it);
    }

    /* Award POINTS once for REASON. */
    bool Award(String reason, int points) {
        String key = "pts:" + reason;
        if (Flag(key)) return false;
        Set(key);
        Score += points;
        return true;
    }
};

/* A parsed command. */
class Command {
    String Verb;              /* canonical: take, go, put, ... */
    String Dir;               /* go: n s e w u d in out back */
    List<String> Objects;     /* noun phrases, words joined by spaces */
    List<String> Except;      /* take all except ... */
    bool All;
    String Prep;              /* with, in, on, to, at, ... */
    String Indirect;          /* the phrase after the preposition */
    String Text;              /* say: what was said */
    String Raw;               /* the command as typed */

    Command() {
        Verb = "";
        Dir = "";
        All = false;
        Prep = "";
        Indirect = "";
        Text = "";
        Raw = "";
    }
};

/* world.cy */
Game *load_world(String path);
int save_game(Game *g, String path);
bool restore_game(Game *g, String path);

/* text.cy */
void ui_setup(Game *g, bool color);
void say(Game *g, String text);
void say_raw(String text);
String bold(Game *g, String s);
String dim(Game *g, String s);
String accent(Game *g, String s);
String warn(Game *g, String s);
int term_cols();

/* parser.cy */
List<owned Command*> parse_line(Game *g, String line);
String dir_name(String dir);
String verb_for_word(String w);

/* chat.cy */
void chat_setup(String url);
bool chat_on();
bool chat_nickname(Game *g, String line);
void chat_event(String what);
bool chat_handle(Game *g, String line);
void chat_talk(Game *g, String said);

/* verbs.cy, for the chat layer */
String hint_text(Game *g);
String quip(Game *g, String key, Item *it, String fallback);

/* parser.cy */
bool close_word_p(String typed, String known);
String dir_for_word(String w);

/* map.cy */
void draw_map(Game *g, bool all_levels);

/* verbs.cy */
void describe_room(Game *g, bool force);
void perform(Game *g, Command *c);
void game_tick(Game *g);
void show_score(Game *g);

#endif
