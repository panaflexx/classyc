/* parser.cy — from a typed line to commands.

     > take the lamp and the rope. go north then light lantern with tinderbox
     > put all except journal in sarcophagus
     > n, e, x slab, pry it with bar

   A line splits into commands at `.`, `;`, `then`, and at a comma followed
   by a verb or a direction.  Each command is a verb (with its synonyms and
   two-word forms such as "pick up" and "turn on"), then noun phrases joined
   by "and" or commas, then an optional preposition and one more phrase.
   Articles are dropped, and a word nothing in the world uses is reported. */

#include <stdio.h>
#include <string.h>
#include <ctype.h>
#include "game.h"

/* word → canonical verb */
static const char *verb_table[][2] = {
    {"look", "look"}, {"l", "look"}, {"examine", "examine"}, {"x", "examine"},
    {"inspect", "examine"}, {"check", "examine"}, {"describe", "examine"}, {"study", "examine"},
    {"read", "read"}, {"take", "take"}, {"get", "take"}, {"grab", "take"}, {"carry", "take"},
    {"collect", "take"}, {"steal", "take"}, {"remove", "take"}, {"drop", "drop"}, {"discard", "drop"},
    {"put", "put"}, {"place", "put"}, {"insert", "put"}, {"set", "put"}, {"fit", "put"},
    {"open", "open"}, {"close", "close"}, {"shut", "close"}, {"unlock", "unlock"}, {"lock", "lock"},
    {"light", "light"}, {"ignite", "light"}, {"kindle", "light"}, {"burn", "light"},
    {"extinguish", "extinguish"}, {"douse", "extinguish"}, {"snuff", "extinguish"},
    {"i", "inventory"}, {"inv", "inventory"}, {"inventory", "inventory"},
    {"go", "go"}, {"walk", "go"}, {"run", "go"}, {"head", "go"}, {"travel", "go"}, {"proceed", "go"},
    {"push", "push"}, {"shove", "push"}, {"press", "push"}, {"move", "push"}, {"shift", "push"},
    {"lift", "push"}, {"slide", "push"},
    {"pry", "pry"}, {"prise", "pry"}, {"prize", "pry"}, {"lever", "pry"}, {"force", "pry"},
    {"pull", "pull"}, {"tug", "pull"}, {"yank", "pull"}, {"haul", "pull"}, {"ring", "ring"},
    {"climb", "climb"}, {"scale", "climb"}, {"ascend", "up"}, {"descend", "down"},
    {"enter", "enter"}, {"exit", "out"}, {"leave", "out"},
    {"tie", "tie"}, {"attach", "tie"}, {"fasten", "tie"}, {"knot", "tie"}, {"secure", "tie"},
    {"untie", "untie"}, {"unfasten", "untie"}, {"detach", "untie"},
    {"give", "give"}, {"offer", "give"}, {"hand", "give"}, {"feed", "feed"},
    {"throw", "throw"}, {"toss", "throw"}, {"hurl", "throw"}, {"fling", "throw"}, {"lob", "throw"},
    {"eat", "eat"}, {"taste", "eat"}, {"bite", "eat"}, {"drink", "drink"}, {"sip", "drink"},
    {"search", "search"}, {"rummage", "search"}, {"sift", "search"}, {"dig", "search"},
    {"turn", "turn"}, {"rotate", "turn"}, {"spin", "turn"}, {"twist", "turn"}, {"crank", "turn"},
    {"oil", "oil"}, {"grease", "oil"}, {"lubricate", "oil"},
    {"say", "say"}, {"speak", "say"}, {"shout", "say"}, {"yell", "say"}, {"whisper", "say"},
    {"call", "say"}, {"chant", "say"},
    {"wait", "wait"}, {"z", "wait"}, {"rest", "wait"},
    {"listen", "listen"}, {"hear", "listen"}, {"smell", "smell"}, {"sniff", "smell"},
    {"ask", "talk"}, {"chat", "talk"}, {"touch", "touch"}, {"feel", "touch"}, {"rub", "touch"}, {"pat", "touch"},
    {"attack", "attack"}, {"hit", "attack"}, {"kill", "attack"}, {"break", "attack"},
    {"smash", "attack"}, {"kick", "attack"}, {"strike", "attack"}, {"punch", "attack"},
    {"swim", "swim"}, {"jump", "jump"}, {"leap", "jump"}, {"sleep", "sleep"}, {"sing", "sing"},
    {"pray", "pray"}, {"wake", "wake"}, {"shake", "shake"}, {"wave", "wave"}, {"fill", "fill"},
    {"empty", "empty"}, {"pour", "empty"}, {"knock", "knock"}, {"draw", "draw"}, {"sketch", "draw"},
    {"score", "score"}, {"map", "map"}, {"help", "help"}, {"hint", "hint"}, {"hints", "hint"},
    {"about", "help"}, {"save", "save"}, {"restore", "restore"}, {"load", "restore"},
    {"quit", "quit"}, {"q", "quit"}, {"again", "again"}, {"g", "again"},
    {"exits", "exits"}, {"where", "exits"}, {"diagnose", "score"}, {"verbose", "look"},
    {"observe", "examine"}, {"see", "examine"}, {"view", "examine"}, {"peer", "examine"},
    {"gaze", "examine"}, {"stare", "examine"}, {"watch", "examine"}, {"scan", "examine"},
    {"snatch", "take"}, {"nab", "take"}, {"pocket", "take"}, {"pinch", "take"}, {"chuck", "throw"},
    {"lick", "eat"}, {"chew", "eat"}, {"devour", "eat"}, {"consume", "eat"}, {"munch", "eat"},
    {"nibble", "eat"}, {"gobble", "eat"}, {"swallow", "eat"},
    {"kiss", "kiss"}, {"snog", "kiss"}, {"smooch", "kiss"}, {"hug", "hug"}, {"cuddle", "hug"},
    {"embrace", "hug"}, {"pet", "hug"}, {"stroke", "hug"}, {"squeeze", "touch"}, {"poke", "touch"},
    {"prod", "touch"}, {"dance", "dance"}, {"boogie", "dance"}, {"cry", "cry"}, {"weep", "cry"},
    {"sob", "cry"}, {"laugh", "laugh"}, {"giggle", "laugh"}, {"chuckle", "laugh"},
    {"scream", "scream"}, {"shriek", "scream"}, {"howl", "scream"}, {"sit", "sit"}, {"think", "think"},
    {"ponder", "think"}, {"meditate", "think"}, {"hide", "hide"}, {"cower", "hide"},
    {"curse", "swear"}, {"swear", "swear"}, {"pretend", "pretend"}, {"fly", "fly"},
    {"use", "use"}, {"apply", "use"}, {"employ", "use"},
    {NULL, NULL}
};

/* two words → canonical verb; a direction verb takes the second word as
   its direction */
static const char *phrase_table[][3] = {
    {"pick", "up", "take"}, {"put", "down", "drop"}, {"set", "down", "drop"}, {"lay", "down", "drop"},
    {"turn", "on", "light"}, {"turn", "off", "extinguish"}, {"switch", "on", "light"},
    {"switch", "off", "extinguish"}, {"blow", "out", "extinguish"}, {"put", "out", "extinguish"},
    {"light", "up", "light"}, {"look", "at", "examine"}, {"look", "in", "search"},
    {"look", "inside", "search"}, {"look", "into", "search"}, {"look", "under", "search"},
    {"look", "through", "search"}, {"look", "around", "look"}, {"look", "for", "search"},
    {"search", "through", "search"}, {"dig", "in", "search"}, {"dig", "through", "search"},
    {"sift", "through", "search"}, {"listen", "to", "listen"}, {"take", "inventory", "inventory"},
    {"get", "in", "enter"}, {"get", "out", "out"}, {"go", "in", "enter"}, {"go", "inside", "enter"},
    {"go", "out", "out"}, {"go", "back", "back"}, {"climb", "up", "up"}, {"climb", "down", "down"},
    {"go", "up", "up"}, {"go", "down", "down"}, {"get", "down", "down"}, {"lie", "down", "sleep"},
    {"wind", "up", "turn"}, {"speak", "to", "say"}, {"talk", "to", "talk"}, {"tie", "up", "tie"},
    {"climb", "into", "enter"}, {"climb", "in", "enter"}, {"climb", "out", "out"},
    {"sit", "down", "sit"}, {"freak", "out", "scream"}, {"calm", "down", "think"},
    {"make", "out", "kiss"}, {"look", "after", "examine"}, {"check", "out", "examine"},
    {NULL, NULL, NULL}
};

static const char *dir_table[][2] = {
    {"n", "n"}, {"north", "n"}, {"s", "s"}, {"south", "s"}, {"e", "e"}, {"east", "e"},
    {"w", "w"}, {"west", "w"}, {"u", "u"}, {"up", "u"}, {"upstairs", "u"}, {"upward", "u"},
    {"d", "d"}, {"down", "d"}, {"downstairs", "d"}, {"downward", "d"},
    {"in", "in"}, {"inside", "in"}, {"out", "out"}, {"outside", "out"}, {"back", "back"},
    {NULL, NULL}
};

static const char *stop_words[] = {"the", "a", "an", "some", "my", "this", "that", "these", "those",
                                   "please", "carefully", "gently", "quickly", "slowly", NULL};

static const char *preps[] = {"with", "using", "to", "into", "in", "inside", "on", "onto", "upon",
                              "at", "from", "under", "through", "off", "over", "toward", "towards",
                              NULL};

static String lookup(const char *table[][2], String w) {
    for (int i = 0; table[i][0] != NULL; i++)
        if (w == (String) table[i][0]) return (String) table[i][1];
    return "";
}

static bool in_list(const char **list, String w) {
    for (int i = 0; list[i] != NULL; i++)
        if (w == (String) list[i]) return true;
    return false;
}

/* Verbs for things you do rather than things you do *to* something: the
   rest of the line is free text (DANCE WITH WILD ABANDON). */
static bool free_text_verb_p(String v) {
    return v == "dance" || v == "cry" || v == "laugh" || v == "scream" || v == "sit" || v == "think"
           || v == "hide" || v == "swear" || v == "pretend" || v == "fly" || v == "sing" || v == "pray"
           || v == "jump" || v == "sleep" || v == "swim" || v == "wait";
}

/* Is TYPED a slip of the keyboard for KNOWN: one letter wrong, missing,
   extra or two swapped (two of those for longer words)? */
bool close_word_p(String typed, String known) {
    const char *a = typed;
    const char *b = known;
    int n = (int) strlen(a), m = (int) strlen(b);
    if (n < 4 || m < 3 || n > 30 || m > 30 || typed == known) return false;
    /* slips keep the first letter, or swap the first two: "what" isn't "chat" */
    if (a[0] != b[0] && !(a[0] == b[1] && a[1] == b[0])) return false;
    int limit = n >= 7 ? 2 : 1;
    if (n - m > limit || m - n > limit) return false;
    int d[32][32];
    for (int i = 0; i <= n; i++) d[i][0] = i;
    for (int j = 0; j <= m; j++) d[0][j] = j;
    for (int i = 1; i <= n; i++)
        for (int j = 1; j <= m; j++) {
            int cost = a[i - 1] == b[j - 1] ? 0 : 1;
            int best = d[i - 1][j] + 1;
            if (d[i][j - 1] + 1 < best) best = d[i][j - 1] + 1;
            if (d[i - 1][j - 1] + cost < best) best = d[i - 1][j - 1] + cost;
            if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] && d[i - 2][j - 2] + 1 < best)
                best = d[i - 2][j - 2] + 1;
            d[i][j] = best;
        }
    return d[n][m] <= limit;
}

/* Ways of starting a sentence that mean nothing to the parser: "I want to
   eat the bird" is EAT BIRD. */
static const char *lead_ins[] = {"i want to", "i wanna", "i would like to", "i'd like to", "id like to",
    "i will", "i'll", "ill", "i shall", "i try to", "i try", "try to", "i", "let me", "lets", "let's",
    "can i", "could i", "may i", "should i", "i should", "i need to", "i have to", "i must", "please",
    "now", "ok", "okay", "fine", "right", "then", "so", "well", "just", "quickly", "maybe", "perhaps",
    "go and", "go ahead and", NULL};

static List<String> drop_lead_ins(List<String> *toks) {
    int at = 0;
    bool more = true;
    while (more) {
        more = false;
        for (int k = 0; lead_ins[k] != NULL; k++) {
            auto parts = ((String) lead_ins[k]).Split(" ");
            defer delete parts;
            int len = parts.Count();
            if (at + len >= toks.Count()) continue;   /* keep something to parse */
            bool match = true;
            for (int j = 0; j < len && match; j++) match = toks.Get(at + j) == parts.Get(j);
            if (match) {
                at += len;
                more = true;
                break;
            }
        }
    }
    auto out = List<String>();
    for (int i = at; i < toks.Count(); i++) out.Add(toks.Get(i));
    return out;
}

/* The verb a single word means ("lever" → "pry"), or "". */
String verb_for_word(String w) {
    return lookup(verb_table, w);
}

/* "n" → "north" */
String dir_name(String dir) {
    switch (dir) {
    case "n": return "north";
    case "s": return "south";
    case "e": return "east";
    case "w": return "west";
    case "u": return "up";
    case "d": return "down";
    case "in": return "in";
    case "out": return "out";
    default: return dir;
    }
}

/* Does anything in the world answer to W? */
static bool noun_word_p(Game *g, String w);

/* Does the parser know W at all? */
static bool known_word_p(Game *g, String w) {
    if (w == "," || w == "." || w == "and" || w == "all" || w == "everything" || w == "except"
        || w == "but" || w == "it" || w == "them" || w == "then" || w == MAGIC_WORD)
        return true;
    if (isdigit((unsigned char) ((const char *) w)[0])) return true;
    if (!lookup(verb_table, w).Empty() || !lookup(dir_table, w).Empty()) return true;
    if (in_list(stop_words, w) || in_list(preps, w)) return true;
    for (int i = 0; phrase_table[i][0] != NULL; i++)
        if (w == (String) phrase_table[i][0] || w == (String) phrase_table[i][1]) return true;
    return noun_word_p(g, w);
}

/* The one known word W is a slip for, or "": a verb or direction when it
   starts the command, else a direction or a noun, things in view first. */
static String correction(Game *g, String w, bool first) {
    String best = "";
    int count = 0;
    if (first)
        for (int i = 0; verb_table[i][0] != NULL; i++)
            if (close_word_p(w, (String) verb_table[i][0]) && best != (String) verb_table[i][0]) {
                best = (String) verb_table[i][0];
                count++;
            }
    for (int i = 0; dir_table[i][0] != NULL; i++)
        if (close_word_p(w, (String) dir_table[i][0]) && best != (String) dir_table[i][0]) {
            best = (String) dir_table[i][0];
            count++;
        }
    if (count > 0 || first) return count == 1 ? best : (String) "";
    for (int pass = 0; pass < 2 && count == 0; pass++)
        for (Item *it in g.Items) {
            bool near = g.Visible(it);
            if (pass == 0 && !near) continue;
            for (String n in it.Words)
                if (close_word_p(w, n) && best != n) {
                    best = n;
                    count++;
                }
            for (String a in it.Adjs)
                if (close_word_p(w, a) && best != a) {
                    best = a;
                    count++;
                }
        }
    return count == 1 ? best : (String) "";
}

/* The direction a word names ("upstairs" → "up"), or "". */
String dir_for_word(String w) {
    String d = lookup(dir_table, w);
    return d.Empty() ? d : dir_name(d);
}

static bool noun_word_p(Game *g, String w) {
    for (Item *i in g.Items) {
        if (i.Id == w) return true;
        for (String n in i.Words)
            if (n == w) return true;
        for (String a in i.Adjs)
            if (a == w) return true;
    }
    return false;
}

/* Lower-case words and punctuation tokens ("." "," ";"). */
static List<String> tokenize(String line) {
    auto out = List<String>();
    const char *s = line;
    char word[64];
    int n = 0;
    bool skip = false;   /* after an apostrophe: gull's → gull */
    for (int i = 0;; i++) {
        char c = s[i];
        if (isalnum((unsigned char) c) || c == '-') {
            if (!skip && n < 63) word[n++] = (char) tolower((unsigned char) c);
            continue;
        }
        if (c == '\'' && n > 0) {
            skip = true;
            continue;
        }
        if (n > 0) {
            word[n] = 0;
            out.Add((String) word);
            n = 0;
        }
        skip = false;
        if (c == 0) break;
        if (c == '.' || c == ';' || c == ',' || c == '!' || c == '?') {
            if (c == ',') out.Add(",");
            else out.Add(".");
        }
    }
    return out;
}

/* Is W a word that starts a command (after a comma)? */
static bool starts_command_p(Game *g, String w) {
    if (!lookup(dir_table, w).Empty() && w != "in" && w != "out") return true;
    if (lookup(verb_table, w).Empty()) return false;
    return !noun_word_p(g, w);
}

/* Words to a noun phrase: drop articles; "" when nothing is left. */
static String phrase_of(Game *g, List<String> *words, int from, int to) {
    auto kept = List<String>();
    for (int i = from; i < to; i++) {
        String w = words.Get(i);
        if (!in_list(stop_words, w)) kept.Add(w);
    }
    return kept.Join(" ");
}

/* One command from WORDS.  null (with *ERROR set) when it doesn't parse. */
static Command *parse_command(Game *g, List<String> *words) {
    int n = words.Count();
    if (n == 0) return null;
    Command *c = new Command();
    c.Raw = words.Join(" ");
    String w0 = words.Get(0);
    int at = 1;
    /* a bare direction */
    String d0 = lookup(dir_table, w0);
    if (!d0.Empty() && n == 1) {
        c.Verb = "go";
        c.Dir = d0;
        return c;
    }
    /* two-word verbs */
    if (n >= 2) {
        String w1 = words.Get(1);
        for (int i = 0; phrase_table[i][0] != NULL; i++)
            if (w0 == (String) phrase_table[i][0] && w1 == (String) phrase_table[i][1]) {
                c.Verb = (String) phrase_table[i][2];
                at = 2;
                break;
            }
    }
    if (c.Verb.Empty()) c.Verb = lookup(verb_table, w0);
    if (c.Verb.Empty()) {
        if (n == 1 && w0 == MAGIC_WORD) {
            c.Verb = "say";
            c.Text = w0;
            return c;
        }
        if (noun_word_p(g, w0)) g.ParseError = "That's not a verb I know. Try starting with one, like EXAMINE " + w0.Upper() + ".";
        else g.ParseError = "I don't know the word \"" + w0 + "\".";
        delete c;
        return null;
    }
    /* directions as verbs: up, down, back, out */
    if (c.Verb == "up" || c.Verb == "down" || c.Verb == "back" || c.Verb == "out") {
        c.Dir = c.Verb == "up" ? (String) "u" : c.Verb == "down" ? (String) "d" : c.Verb;
        c.Verb = at < n ? (String) "climb" : (String) "go";
        if (c.Dir == "back" || c.Dir == "out") c.Verb = "go";
        if (c.Verb == "go" || at >= n) return c;
    }
    if (c.Verb == "go" || c.Verb == "climb" || c.Verb == "enter") {
        /* go north, go to the north, climb up the rope */
        while (at < n && (words.Get(at) == "to" || in_list(stop_words, words.Get(at)))) at++;
        if (at < n) {
            String d = lookup(dir_table, words.Get(at));
            if (!d.Empty()) {
                c.Dir = d;
                at++;
                if (c.Verb == "go" || at >= n) {
                    c.Verb = "go";
                    return c;
                }
            }
        }
        if (c.Verb == "go" && at >= n) {
            g.ParseError = "Which way? (north, south, east, west, up, down, or back)";
            delete c;
            return null;
        }
    }
    if (free_text_verb_p(c.Verb)) {
        auto rest = List<String>();
        for (int i = at; i < n; i++) rest.Add(words.Get(i));
        c.Text = rest.Join(" ");
        return c;
    }
    if (c.Verb == "talk") {
        /* TALK TO JOURNAL, ASK JOURNAL ABOUT ANYTHING: the rest is free text */
        if (n > at && words.Get(at).Contains("gull")) c.Objects.Add("gull");
        /* drop who it's addressed to: "to my journal", "the notebook" */
        while (at < n) {
            String w = words.Get(at);
            if (w != "to" && w != "my" && w != "the" && w != "journal" && w != "notebook" && w != "book") break;
            at++;
        }
        auto said = List<String>();
        for (int i = at; i < n; i++) said.Add(words.Get(i));
        c.Text = said.Join(" ");
        return c;
    }
    if (c.Verb == "say") {
        auto said = List<String>();
        for (int i = at; i < n; i++) said.Add(words.Get(i));
        c.Text = said.Join(" ");
        return c;
    }
    /* the noun phrases, then a preposition and the indirect phrase */
    int prep = -1;
    for (int i = at; i < n; i++)
        if (in_list(preps, words.Get(i)) && i > at) {
            prep = i;
            break;
        }
    /* "look in X" style: a leading preposition belongs to the verb */
    if (prep < 0 && at < n && in_list(preps, words.Get(at)) && n > at + 1) {
        c.Prep = words.Get(at);
        at++;
    }
    int end = prep < 0 ? n : prep;
    if (prep >= 0) {
        c.Prep = words.Get(prep);
        c.Indirect = phrase_of(g, words, prep + 1, n);
    }
    /* objects: split on "and" and commas; all / everything; except / but */
    bool except = false;
    int start = at;
    for (int i = at; i <= end; i++) {
        String w = i < end ? words.Get(i) : (String) "";
        if (i == end || w == "and" || w == "," || w == "except" || w == "but") {
            String p = phrase_of(g, words, start, i);
            if (p == "all" || p == "everything") c.All = true;
            else if (!p.Empty()) {
                if (except) c.Except.Add(p);
                else c.Objects.Add(p);
            }
            if (w == "except" || w == "but") except = true;
            start = i + 1;
        }
    }
    /* every word must mean something */
    auto check = List<String>();
    for (String p in c.Objects) check.Add(p);
    for (String p in c.Except) check.Add(p);
    if (!c.Indirect.Empty()) check.Add(c.Indirect);
    for (String p in check) {
        auto ws = p.Split(" ");
        for (String w in ws) {
            if (w == "it" || w == "them" || w == "all" || w == "everything" || w == "and") continue;
            if (!lookup(dir_table, w).Empty()) continue;
            if (!noun_word_p(g, w)) {
                g.ParseError = "I don't know the word \"" + w + "\".";
                delete ws;
                delete c;
                return null;
            }
        }
        delete ws;
    }
    return c;
}

/* The commands in LINE.  On an error the commands before it are kept and
   g.ParseError says what went wrong. */
List<owned Command*> parse_line(Game *g, String line) {
    auto out = List<owned Command*>();
    g.ParseError = "";
    g.ParseNote = "";
    auto all = tokenize(line);
    auto raw = drop_lead_ins(&all);
    /* slips of the keyboard: "burd" for "bird", when only one word fits */
    auto toks = List<String>();
    auto notes = List<String>();
    bool first = true;
    for (String t in raw) {
        String fix = known_word_p(g, t) ? (String) "" : correction(g, t, first);
        first = t == "," || t == "." || t == "then";
        if (!fix.Empty()) notes.Add("\"" + t + "\" as \"" + fix + "\"");
        toks.Add(fix.Empty() ? t : fix);
    }
    if (notes.Count() > 0) g.ParseNote = "(taking " + notes.Join(", ") + ")";
    auto cur = List<String>();
    for (int i = 0; i <= toks.Count(); i++) {
        String t = i < toks.Count() ? toks.Get(i) : (String) ".";
        bool split = t == "." || t == "then"
                     || (t == "," && cur.Count() > 0 && i + 1 < toks.Count() && starts_command_p(g, toks.Get(i + 1)));
        if (!split) {
            cur.Add(t);
            continue;
        }
        if (cur.Count() > 0) {
            Command *c = parse_command(g, &cur);
            if (c == null) {
                if (g.ParseError.Empty()) continue;
                return out;
            }
            out.Add(move c);
            cur.Clear();
        }
    }
    return out;
}
