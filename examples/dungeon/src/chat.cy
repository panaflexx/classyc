#include <stdlib.h>
/* chat.cy — talking to the survey journal.

   When the parser can't use a line, the journal gets it:

     1. canned banter from the world's [[banter]] table ("hello", "thanks",
        swearing, "xyzzy");
     2. with a model (--llm URL: llama-server, or anything else that speaks
        the OpenAI chat API), the line is first read as a possible command:
        the model picks a verb and nouns from what the parser knows and what
        is in view, a few rules repair its guess, and the result runs as if
        typed, echoed so the player learns the words;
     3. failing that, the model answers in the journal's voice.

   The model never changes the game: everything it proposes goes through the
   parser and the verbs like typed input.  Without --llm, or once the server
   stops answering, the game plays exactly as it does without this file. */

#include <stdio.h>
#include <string.h>
#include <ctype.h>
#include <unistd.h>
#include "game.h"
#include "httpclient.h"

static String llm_url = "";
static bool llm_live = false;
static List<String> history;   /* the last exchanges: said, reply, said, reply */
static List<String> events;    /* what the player has been up to, newest last */

/* Something happened that the journal might bring up. */
void chat_event(String what) {
    if (getenv("LANTERN_DEBUG") != NULL) fprintf(stderr, "[event: %s]\n", (const char *) what);
    /* a walk through three rooms is one event, not three */
    int n = events.Count();
    if (n > 0 && what.StartsWith("walked") && events.Get(n - 1).StartsWith("walked")) {
        String room = what.Substr(16, (int) what.Length() - 16);   /* after "walked into the " */
        events.RemoveAt(n - 1);
        what = "walked on to the " + room;
    }
    events.Add(what);
    while (events.Count() > 4) events.RemoveAt(0);
}

/* How the journal should take each kind of remark. */
static String tone_for(String intent) {
    if (intent == "insult") return "They are insulting you. Give a crisp, unbothered comeback, never hurt.";
    if (intent == "feeling") return "They are telling you how they feel. Be kind underneath the dryness.";
    if (intent == "question") return "They are asking you something. Answer it, from FACTS if you can.";
    if (intent == "nonsense") return "That made no sense. Be politely baffled, in one line.";
    if (intent == "command") return "They tried to do something the game can't do. Tease them about it.";
    return "Small talk. Be wry and brief.";
}

void chat_setup(String url) {
    llm_url = url;
    while (llm_url.EndsWith("/")) llm_url = llm_url.Substr(0, (int) llm_url.Length() - 1);
    llm_live = !llm_url.Empty();
}

bool chat_on() { return llm_live; }

/* ---------------------------------------------------------------- text */

/* The lower-case words of S. */
static List<String> words_of(String s) {
    auto out = List<String>();
    const char *p = s;
    char w[64];
    int n = 0;
    for (int i = 0;; i++) {
        char c = p[i];
        if (isalnum((unsigned char) c)) {
            if (n < 63) w[n++] = (char) tolower((unsigned char) c);
            continue;
        }
        if (c == '\'' && n > 0) continue;   /* don't → dont */
        if (n > 0) {
            w[n] = 0;
            out.Add((String) w);
            n = 0;
        }
        if (c == 0) break;
    }
    return out;
}

/* S as a JSON string literal. */
static String jstr(String s) {
    String out = "\"";
    const char *p = s;
    for (int i = 0; p[i] != 0; i++) {
        char c = p[i];
        if (c == '"') out += "\\\"";
        else if (c == '\\') out += "\\\\";
        else if (c == '\n') out += "\\n";
        else if ((unsigned char) c < 0x20) out += " ";
        else out += String.Copy(&p[i], 1);
    }
    return out + "\"";
}

static String msg(const char *role, String content) {
    return "{\"role\":\"" + (String) role + "\",\"content\":" + jstr(content) + "}";
}

static void show(Game *g, String text) {
    say(g, accent(g, "The journal:") + " " + text);
}

/* ---------------------------------------------------------------- canned */

/* The next canned reply to LINE, or "".  Entries for this room come first. */
static String canned(Game *g, String line) {
    auto words = words_of(line);
    String padded = " " + words.Join(" ") + " ";
    for (int pass = 0; pass < 2; pass++) {
        for (Banter *b in g.Banters) {
            if (pass == 0 ? b.Room != g.Here : !b.Room.Empty()) continue;
            for (String w in b.Words) {
                if (!padded.Contains(" " + w + " ")) continue;
                String reply = b.Replies.Get(b.Next % b.Replies.Count());
                b.Next++;
                return reply;
            }
        }
    }
    return "";
}

/* ---------------------------------------------------------------- the model */

/* POST BODY to the chat endpoint and return the reply's text, or "".  A
   transport error switches the model off for the rest of the game. */
static bool cut_short = false;   /* the last reply ran out of tokens */

static String complete(Game *g, String body) {
    cut_short = false;
    String url = llm_url + "/v1/chat/completions";
    bool tty = isatty(1);
    if (tty) {
        printf("%s", (const char *) dim(g, "(the journal is thinking...)"));
        fflush(stdout);
    }
    HttpResponse *resp = Http.Post((char *) url, "application/json", (char *) body);
    defer delete resp;
    if (tty) {
        printf("\r\033[K");
        fflush(stdout);
    }
    if (resp.status == 0) {
        llm_live = false;
        say(g, dim(g, "(The journal has gone quiet: nothing answers at " + llm_url + ". Playing on without it.)"));
        return "";
    }
    if (!resp.Ok()) return "";
    dict d = resp.AsDict();
    if (d == 0 || !("choices" in d)) return "";
    String text = (char *) d.choices[0].message.content;
    if ("finish_reason" in d.choices[0]) cut_short = (String) (char *) d.choices[0].finish_reason == "length";
    return text;
}

/* What's in view (not scenery the room text already covers is fine too). */
static List<Item*> in_view(Game *g) {
    auto out = List<Item*>();
    for (Item *i in g.Items)
        if (g.Visible(i)) out.Add(i);
    return out;
}

/* The word the parser knows I by: its first noun, with its first adjective
   when something else in view shares the noun ("hare plate"). */
static String noun_for(Item *i, List<Item*> *items) {
    String n = i.Words.Get(0);
    for (Item *o in items)
        if (o != i && o.Words.Get(0) == n && i.Adjs.Count() > 0) return i.Adjs.Get(0) + " " + n;
    return n;
}

static Item *item_for_noun(List<Item*> *items, String noun) {
    for (Item *i in items)
        if (noun_for(i, items) == noun) return i;
    return null;
}

static bool names_p(Item *i, String w) {
    return i.Words.Contains(w) || i.Adjs.Contains(w);
}

/* Did the player's WORDS name I (allowing a typo), or point at it with
   "it" / "that" when it's what was last mentioned? */
static bool mentioned_p(Game *g, Item *i, List<String> *words) {
    for (String w in words) {
        if ((w == "it" || w == "that" || w == "this" || w == "them") && g.It == i) return true;
        if (names_p(i, w)) return true;
        for (String n in i.Words)
            if (close_word_p(w, n)) return true;
    }
    return false;
}

static String exits_text(Game *g, bool json) {
    auto names = List<String>();
    for (Exit *e in g.Current().Exits)
        if (!e.To.Empty() && (e.When.Empty() || g.Flag(e.When)))
            names.Add(json ? jstr(dir_name(e.Dir)) : dir_name(e.Dir));
    return names.Join(json ? (String) "," : (String) ", ");
}

/* "Room: Chapel (exits: west, down). Visible: slab, altar. Carrying: bar." */
static String scene(Game *g, List<Item*> *items) {
    auto here = List<String>();
    auto held = List<String>();
    for (Item *i in items) {
        if (g.Carried(i)) held.Add(noun_for(i, items));
        else here.Add(noun_for(i, items));
    }
    String s = "Room: " + g.Current().Name + " (exits: " + exits_text(g, false) + "). ";
    s += "Visible: " + (here.Count() > 0 ? here.Join(", ") : (String) "nothing") + ". ";
    s += "Carrying: " + (held.Count() > 0 ? held.Join(", ") : (String) "nothing") + ".";
    return s;
}

static const char *model_verbs[] = {
    "look", "examine", "read", "take", "drop", "put", "open", "close", "unlock", "lock", "light",
    "extinguish", "push", "pry", "pull", "ring", "climb", "enter", "tie", "untie", "give", "throw",
    "eat", "search", "turn", "oil", "go", "listen", "smell", "wait", "inventory", "chat", NULL};

/* Verbs a word in the player's own sentence settles ("lever" → pry): the
   model's guess at these is the weakest part of its answer. */
static bool strong_verb_p(String v) {
    return v == "pry" || v == "light" || v == "unlock" || v == "open" || v == "search" || v == "tie"
           || v == "oil" || v == "turn" || v == "read" || v == "eat" || v == "give" || v == "throw"
           || v == "ring" || v == "climb" || v == "extinguish" || v == "close" || v == "untie";
}

static const char *prep_for(String verb) {
    if (verb == "put") return "in";
    if (verb == "give" || verb == "tie") return "to";
    if (verb == "throw") return "at";
    return "with";
}

/* The model's (VERB, OBJECT, WITH) for LINE, repaired into a command, or
   "chat" when it's talk, or "" when it makes no sense. */
static String repair(Game *g, String line, String verb, String object, String with, List<Item*> *items) {
    if (verb == "chat" || verb.Empty()) return "chat";
    auto words = words_of(line);
    for (String w in words) {
        String v = verb_for_word(w);
        if (strong_verb_p(v)) {
            verb = v;
            break;
        }
    }
    if (verb == "go") {
        /* only a way the player named: "forward" is not a direction here */
        for (String w in words)
            if (!object.Empty() && dir_for_word(w) == object) return "go " + object;
        return "chat";
    }
    if (verb == "look" || verb == "inventory" || verb == "wait" || verb == "listen" || verb == "smell")
        return verb;
    Item *obj = item_for_noun(items, object);
    if (verb == "light" && (obj == null || !obj.Light)) {
        /* "light tinderbox": what they mean to light is the light source */
        for (Item *i in items)
            if (i.Light) {
                if (obj != null && with.Empty()) with = noun_for(obj, items);
                obj = i;
                break;
            }
    }
    if (obj == null) return verb == "search" ? (String) "search" : (String) "chat";
    /* a small model fills the blank with whatever is in view: "I eat the
       squirrel" is not "eat journal".  The thing must be one they named (a
       light source they asked to light counts). */
    if (!mentioned_p(g, obj, &words) && !(verb == "light" && obj.Light)) return "chat";
    object = noun_for(obj, items);
    /* an instrument the player named in passing: "with the iron thing" */
    if (with.Empty() || with == object) {
        with = "";
        for (String w in words)
            for (Item *i in items)
                if (i != obj && g.Carried(i) && names_p(i, w) && with.Empty()) with = noun_for(i, items);
    } else {
        Item *w = item_for_noun(items, with);
        if (w == null || !mentioned_p(g, w, &words)) with = "";
    }
    String cmd = verb + " " + object;
    if (!with.Empty() && with != object) cmd += " " + (String) prep_for(verb) + " " + with;
    return cmd;
}

/* Ask the model what LINE means as a command. */
static String last_intent = "small_talk";   /* what interpret took the last line for */

static String interpret(Game *g, String line) {
    last_intent = "small_talk";
    auto items = in_view(g);
    auto nouns = List<String>();
    nouns.Add(jstr(""));
    for (Item *i in items) {
        String n = jstr(noun_for(i, &items));
        if (!nouns.Contains(n)) nouns.Add(n);
    }
    String exits = exits_text(g, true);
    if (!exits.Empty()) nouns.Add(exits);
    auto verbs = List<String>();
    for (int i = 0; model_verbs[i] != NULL; i++) verbs.Add(jstr((String) model_verbs[i]));
    String noun_enum = "{\"enum\":[" + nouns.Join(",") + "]}";
    String schema = "{\"type\":\"object\",\"properties\":{\"verb\":{\"enum\":[" + verbs.Join(",")
                    + "]},\"object\":" + noun_enum + ",\"with\":" + noun_enum
                    + ",\"intent\":{\"enum\":[\"command\",\"question\",\"small_talk\",\"insult\",\"feeling\",\"nonsense\"]}"
                    + "},\"required\":[\"intent\",\"verb\",\"object\",\"with\"]}";
    auto msgs = List<String>();
    msgs.Add(msg("system", "Say what kind of thing the player typed (intent), and turn it into one game "
                           "command. Use verb \"chat\" when it isn't something to do here."));
    msgs.Add(msg("user", "Room: Kitchen (exits: east). Visible: hearth, ashes, bread. Carrying: journal.\nPlayer: grab that loaf"));
    msgs.Add(msg("assistant", "{\"intent\":\"command\",\"verb\":\"take\",\"object\":\"bread\",\"with\":\"\"}"));
    msgs.Add(msg("user", "Room: Kitchen (exits: east). Visible: hearth, ashes, bread. Carrying: journal.\nPlayer: poke around in the cinders"));
    msgs.Add(msg("assistant", "{\"intent\":\"command\",\"verb\":\"search\",\"object\":\"ashes\",\"with\":\"\"}"));
    msgs.Add(msg("user", "Room: Kitchen (exits: east). Visible: hearth, ashes, bread. Carrying: journal.\nPlayer: you useless pile of paper"));
    msgs.Add(msg("assistant", "{\"intent\":\"insult\",\"verb\":\"chat\",\"object\":\"\",\"with\":\"\"}"));
    msgs.Add(msg("user", "Room: Herb Garden (exits: south, east, west). Visible: rope, herbs. Carrying: journal, key.\nPlayer: wander over to the east"));
    msgs.Add(msg("assistant", "{\"intent\":\"command\",\"verb\":\"go\",\"object\":\"east\",\"with\":\"\"}"));
    msgs.Add(msg("user", "Room: Crypt (exits: up). Visible: bones, tombs. Carrying: journal, lantern.\nPlayer: this place gives me the creeps"));
    msgs.Add(msg("assistant", "{\"intent\":\"feeling\",\"verb\":\"chat\",\"object\":\"\",\"with\":\"\"}"));
    msgs.Add(msg("user", "Room: Herb Garden (exits: south, east, west). Visible: rope, herbs. Carrying: journal, key.\nPlayer: what a lovely day"));
    msgs.Add(msg("assistant", "{\"intent\":\"small_talk\",\"verb\":\"chat\",\"object\":\"\",\"with\":\"\"}"));
    msgs.Add(msg("user", "Room: Herb Garden (exits: south, east, west). Visible: rope, herbs. Carrying: journal, key.\nPlayer: I eat the squirrel"));
    msgs.Add(msg("assistant", "{\"intent\":\"command\",\"verb\":\"chat\",\"object\":\"\",\"with\":\"\"}"));
    msgs.Add(msg("user", "Room: Herb Garden (exits: south, east, west). Visible: rope, herbs. Carrying: journal, key.\nPlayer: blorp the wibble sideways"));
    msgs.Add(msg("assistant", "{\"intent\":\"nonsense\",\"verb\":\"chat\",\"object\":\"\",\"with\":\"\"}"));
    msgs.Add(msg("user", scene(g, &items) + "\nPlayer: " + line));
    String body = "{\"messages\":[" + msgs.Join(",") + "],\"max_tokens\":40,\"temperature\":0,"
                  + "\"response_format\":{\"type\":\"json_schema\",\"json_schema\":{\"schema\":" + schema + "}}}";
    String reply = complete(g, body);
    if (reply.Empty()) return "";
    dict c = json((char *) reply);
    if (c == 0 || !("verb" in c) || !("object" in c) || !("with" in c)) return "";
    String verb = (char *) c.verb;
    String object = (char *) c.object;
    String with = (char *) c.with;
    if ("intent" in c) last_intent = (char *) c.intent;
    return repair(g, line, verb, object, with, &items);
}

static void shot(List<String> *msgs, const char *room, const char *hint, const char *intent, const char *said,
                 const char *reply) {
    msgs.Add(msg("user", "FACTS: Room: " + (String) room + ". HINT: " + (String) hint + "\nTONE: "
                         + tone_for((String) intent) + "\nSURVEYOR: " + (String) said));
    msgs.Add(msg("assistant", (String) reply));
}

/* The journal's reply to SAID, cleaned up, or "". */
static String banter(Game *g, String said, String intent) {
    auto items = in_view(g);
    String facts = scene(g, &items) + " HINT: " + hint_text(g);
    if (!g.Nickname.Empty()) facts += " The surveyor insists on being called " + g.Nickname + ".";
    if (events.Count() > 0) {
        /* newest first: small models weigh the start of a list */
        auto told = List<String>();
        for (int i = events.Count() - 1; i >= 0; i--) told.Add(events.Get(i));
        facts += "\nRECENTLY, newest first, the surveyor just " + told.Join("; before that ") + ".";
    }
    auto msgs = List<String>();
    msgs.Add(msg("system", "You are the surveyor's journal in a comic text adventure, in the style of the old "
                           "Infocom games: dry, sardonic, deadpan, fond of the surveyor and never cruel. Answer "
                           "what the SURVEYOR says in one or two short sentences, with a joke when you can. "
                           "Don't describe the room unless asked. If they mention something absurd or not in "
                           "FACTS, play along with a quip but make clear it isn't here. If asked what to do, "
                           "hint vaguely using HINT. You may bring up something from RECENTLY if it's funny, "
                           "but answer what they said first."));
    shot(&msgs, "Herb Garden", "The kitchen keeps a tinderbox.", "small_talk", "hello journal",
         "Hello yourself. Three days on this rock and you're greeting stationery. I'm flattered.");
    shot(&msgs, "Kitchen", "Old hearths keep secrets.", "insult", "you're fat",
         "I'm a journal. I'm exactly as thick as this expedition is long, and getting thicker.");
    shot(&msgs, "Cloister", "The chapel slab has a gap along one edge.", "command", "I eat the squirrel",
         "There is no squirrel. There is barely an island. Eat your words instead; we have plenty.");
    shot(&msgs, "Abbey Gate", "Gulls love food.", "command", "go forward and attack the moon",
         "The moon is a quarter of a million miles away and has never wronged you.");
    shot(&msgs, "Crypt", "The cellar valve is rusted.", "question", "do you see vampires?",
         "Only the one holding the pen, and you look perfectly healthy. Pale, but healthy.");
    shot(&msgs, "Crypt", "The cellar valve is rusted.", "feeling", "I'm scared",
         "Noted. Hold the lantern higher; the dead have been very well behaved so far.");
    shot(&msgs, "Herb Garden", "The kitchen keeps a tinderbox.", "question", "what should I do?",
         "Kitchens keep tinderboxes, I'm told. I'm only a journal, but I'd look.");
    msgs.Add(msg("user", "FACTS: Room: Abbey Gate. HINT: Gulls love food.\nRECENTLY the surveyor tried \"take gull\" "
                         "and was told: The gull would have your fingers off.\nTONE: " + tone_for("feeling")
                         + "\nSURVEYOR: I hate this place"));
    msgs.Add(msg("assistant", "It's not the place, it's the gull. You did try to pick it up. It's still talking about it."));
    shot(&msgs, "Abbey Gate", "Gulls love food.", "small_talk", "thanks",
         "Don't mention it. Really. I'm trying to keep this professional.");
    for (int i = 0; i + 1 < history.Count(); i += 2) {
        msgs.Add(msg("user", "SURVEYOR: " + history.Get(i)));
        msgs.Add(msg("assistant", history.Get(i + 1)));
    }
    if (getenv("LANTERN_DEBUG") != NULL && ((String) getenv("LANTERN_DEBUG")) == "2")
        printf("%s\n", (const char *) dim(g, "[facts: " + facts + "]"));
    msgs.Add(msg("user", "FACTS: " + facts + "\nTONE: " + tone_for(intent) + "\nSURVEYOR: " + said));
    String body = "{\"messages\":[" + msgs.Join(",") + "],\"max_tokens\":70,\"temperature\":" + (intent == "question" ? (String) "0.5" : (String) "0.9") + "}";
    String reply = complete(g, body).Replace("\n", " ").Trim();
    /* small models sometimes carry on with the transcript or sign their lines */
    int cut = reply.IndexOf("SURVEYOR");
    if (cut >= 0) reply = reply.Substr(0, cut).Trim();
    if (reply.StartsWith("Journal:") || reply.StartsWith("JOURNAL:")) reply = reply.Substr(8, (int) reply.Length() - 8).Trim();
    if (reply.Length() >= 2 && reply.StartsWith("\"") && reply.EndsWith("\""))
        reply = reply.Substr(1, (int) reply.Length() - 2);
    if (reply.Length() > 320) {
        String head = reply.Substr(0, 320);
        int end = head.LastIndexOf(".");
        reply = end > 40 ? head.Substr(0, end + 1) : head + "...";
    }
    /* out of tokens mid-sentence: end at the last full stop */
    if (cut_short && !reply.EndsWith(".") && !reply.EndsWith("!") && !reply.EndsWith("?")) {
        int end = reply.LastIndexOf(". ");
        if (reply.LastIndexOf("! ") > end) end = reply.LastIndexOf("! ");
        if (reply.LastIndexOf("? ") > end) end = reply.LastIndexOf("? ");
        if (end > 0) reply = reply.Substr(0, end + 1);
    }
    if (reply.Empty()) return "";
    history.Add(said);
    history.Add(reply);
    while (history.Count() > 4) history.RemoveAt(0);
    return reply;
}

/* A question about the world, not a request: it opens with a question word
   and names no action the parser knows ("who lived here?", but not "could
   I lever the slab?" or "why won't the valve turn"). */
static bool question_p(List<String> *words) {
    if (words.Count() == 0) return false;
    String w0 = words.Get(0);
    bool q = w0 == "who" || w0 == "why" || w0 == "what" || w0 == "where" || w0 == "when" || w0 == "how"
             || w0 == "is" || w0 == "are" || w0 == "was" || w0 == "were" || w0 == "tell" || w0 == "whats"
             || w0 == "do" || w0 == "does" || w0 == "did" || w0 == "can" || w0 == "could" || w0 == "would"
             || w0 == "will" || w0 == "should" || w0 == "have" || w0 == "has" || w0 == "am" || w0 == "may"
             || w0 == "wassup" || w0 == "sup";
    if (!q) return false;
    /* "can I open the door?" and "could I go north?" are requests */
    for (String w in words) {
        String v = verb_for_word(w);
        if (!v.Empty() && v != "examine" && v != "look" && v != "talk" && v != "wait") return false;
    }
    return true;
}

/* ---------------------------------------------------------------- entry points */

/* LINE didn't parse.  True when the journal dealt with it. */
/* CALL ME CAT, MY NAME IS CAT: the journal will humour that. */
static bool nickname(Game *g, List<String> *words) {
    if (words.Count() > 6) return false;
    int n = words.Count(), at = -1;
    if (n >= 3 && words.Get(0) == "call" && words.Get(1) == "me") at = 2;
    if (n >= 4 && words.Get(0) == "my" && words.Get(1) == "name" && words.Get(2) == "is") at = 3;
    if (n >= 4 && words.Get(0) == "i" && words.Get(1) == "am" && words.Get(2) == "called") at = 3;
    if (at < 0) return false;
    String name = words.Get(at);
    if ((name == "a" || name == "an" || name == "the") && at + 1 < n) name = words.Get(at + 1);
    g.Nickname = name.Substr(0, 1).Upper() + name.Substr(1, (int) name.Length() - 1);
    show(g, quip(g, "nickname", null, "Very well, {nick}. I've noted it under 'Eccentricities'.").Replace("{nick}", g.Nickname));
    return true;
}

bool chat_nickname(Game *g, String line) {
    auto words = words_of(line);
    return nickname(g, &words);
}

bool chat_handle(Game *g, String line) {
    auto words = words_of(line);
    int n = words.Count();
    if (nickname(g, &words)) return true;
    String quick = canned(g, line);
    if (!quick.Empty() && (!llm_live || n <= 4)) {
        show(g, quick);
        return true;
    }
    if (!llm_live) return false;
    String intent = "small_talk";
    String cmd = "chat";
    if (question_p(&words)) intent = "question";
    else {
        cmd = interpret(g, line);
        intent = last_intent;
    }
    if (!cmd.Empty() && cmd != "chat") {
        auto cmds = parse_line(g, cmd);
        bool ok = g.ParseError.Empty() && cmds.Count() > 0;
        g.ParseError = "";
        if (ok) {
            printf("%s\n", (const char *) dim(g, "(" + cmd + ")"));
            for (Command *c in cmds) {
                g.LastLine = c.Raw;
                perform(g, c);
                if (g.Over || !g.Pending.Empty()) break;
            }
            return true;
        }
    }
    if (!llm_live) {
        /* the server went away mid-request */
        if (quick.Empty()) return false;
        show(g, quick);
        return true;
    }
    if (getenv("LANTERN_DEBUG") != NULL) printf("%s\n", (const char *) dim(g, "[intent: " + intent + "]"));
    String reply = banter(g, line, intent);
    if (reply.Empty()) reply = quick;
    if (reply.Empty()) reply = quip(g, "shrug", null, "");
    if (reply.Empty()) return false;
    show(g, reply);
    return true;
}

/* TALK TO JOURNAL ..., ASK JOURNAL ABOUT ... */
void chat_talk(Game *g, String said) {
    if (said.Trim().Empty() || said == "journal") said = "hello";
    auto words = words_of(said);
    if (nickname(g, &words)) return;
    auto said_words = words_of(said);
    String reply = llm_live ? banter(g, said, question_p(&said_words) ? (String) "question" : (String) "small_talk") : (String) "";
    if (reply.Empty()) reply = canned(g, said);
    if (!reply.Empty())
        show(g, reply);
    else if (llm_live)
        say(g, "The journal's pages riffle in the draught. Nothing more.");
    else
        say(g, "Your journal keeps its own counsel. (Start the game with --llm URL to talk with it.)");
}
