/* main.cy — The Lantern Below, a text adventure.

     cyborg run                         play (JIT)
     cyborg run -- --no-color           options go after --
     cyborg run < walkthrough.txt       play a script
     cyborg build --release             a native binary in .cyborg/build/release/

   Options: --no-color, --color, --ascii (plain map lines), --world FILE,
   --save FILE, --llm URL (a llama-server or other OpenAI-style chat API, for
   talking with the journal; $LANTERN_LLM works too). */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "game.h"
#include "file.h"

/* The world file: --world, $LANTERN_WORLD, ./data/world.toml, or data/
   beside the executable or three directories above it (the build dir). */
static String find_world(String given, String argv0) {
    if (!given.Empty()) return given;
    const char *env = getenv("LANTERN_WORLD");
    if (env && *env) return (String) env;
    if (File.IsFile("data/world.toml")) return "data/world.toml";
    char buf[4096];
    long n = readlink("/proc/self/exe", buf, sizeof buf - 1);
    String exe = argv0;
    if (n > 0) {
        buf[n] = 0;
        exe = (String) buf;
    }
    String dir = Path.DirName(Path.Absolute(exe));
    String up = dir;
    for (int i = 0; i < 4; i++) {
        String cand = Path.Join(up, "data/world.toml");
        if (File.IsFile(cand)) return cand;
        up = Path.DirName(up);
    }
    return "data/world.toml";
}

static void usage() {
    printf("usage: dungeon [--no-color] [--color] [--ascii] [--world FILE] [--save FILE] [--llm URL]\n");
}

/* The words of LINE start a new command (rather than answer "which?"). */
static bool new_command_p(Game *g, String line) {
    auto cmds = parse_line(g, line);
    bool ok = g.ParseError.Empty() && cmds.Count() > 0;
    g.ParseError = "";
    return ok;
}

int main(int argc, char **argv) {
    String world = "";
    String save = "";
    String llm = "";
    const char *llm_env = getenv("LANTERN_LLM");
    if (llm_env && *llm_env) llm = llm_env;
    int color = isatty(1) ? 1 : 0;
    bool ascii = false;
    for (int i = 1; i < argc; i++) {
        String a = argv[i];
        if (a == "--no-color") color = 0;
        else if (a == "--color") color = 1;
        else if (a == "--ascii") ascii = true;
        else if ((a == "--world" || a == "--save" || a == "--llm") && i + 1 < argc) {
            if (a == "--world") world = argv[++i];
            else if (a == "--save") save = argv[++i];
            else llm = argv[++i];
        } else if (a == "-h" || a == "--help") {
            usage();
            return 0;
        } else {
            usage();
            return 2;
        }
    }
    String path = find_world(world, argv[0]);
    Game *g = null;
    try {
        g = load_world(path);
    } catch (TomlError e) {
        fprintf(stderr, "dungeon: %s\n", (const char *) e.ToString());
        return 1;
    } catch (WorldError e) {
        fprintf(stderr, "dungeon: %s: %s\n", (const char *) path, (const char *) e.Message);
        return 1;
    }
    defer delete g;
    ui_setup(g, color != 0);
    g.Ascii = ascii;
    g.Echo = !isatty(0);
    if (!save.Empty()) g.SavePath = save;
    chat_setup(llm);

    printf("\n%s\n", (const char *) accent(g, g.Title));
    printf("%s\n\n", (const char *) dim(g, "A text adventure in ClassyC. Type HELP for help."));
    say(g, g.Intro);
    if (chat_on()) say(g, dim(g, "(Your journal is in a talkative mood. Say anything to it.)"));
    describe_room(g, true);

    char buf[1024];
    while (!g.Over) {
        printf("\n> ");
        fflush(stdout);
        if (!fgets(buf, sizeof buf, stdin)) {
            printf("\n");
            break;
        }
        String line = ((String) buf).Trim();
        if (g.Echo) printf("%s\n", (const char *) line);
        if (line.Empty()) {
            say(g, "Beg pardon?");
            continue;
        }
        String low = line.Lower();
        if (!g.Pending.Empty() && !new_command_p(g, line)) {
            /* the answer to "Which do you mean?" */
            String phrase = g.PendingPhrase;
            line = g.Pending.Replace(phrase, low + " " + phrase);
        }
        g.Pending = "";
        if (chat_nickname(g, line)) continue;   /* CALL ME CAT */
        auto cmds = parse_line(g, line);
        if (!g.ParseNote.Empty() && cmds.Count() > 0) say(g, dim(g, g.ParseNote));
        if (cmds.Count() == 0 && !g.ParseError.Empty()) {
            /* not a command: perhaps small talk, or a sentence the model can read */
            String err = g.ParseError;
            if (chat_handle(g, line)) continue;
            g.ParseError = err;
        }
        for (Command *c in cmds) {
            if (c.Verb == "again") {
                /* AGAIN (or G) repeats the last command, even mid-line */
                if (g.LastLine.Empty()) {
                    say(g, "There's nothing to repeat.");
                    break;
                }
                auto redo = parse_line(g, g.LastLine);
                for (Command *r in redo) perform(g, r);
            } else {
                g.LastLine = c.Raw;
                perform(g, c);
            }
            if (g.Over || !g.Pending.Empty()) break;
        }
        if (!g.ParseError.Empty()) say(g, g.ParseError);
    }
    printf("\n");
    show_score(g);
    if (!g.Won) say(g, "The sea will have Saint Vesper soon. Perhaps another surveyor will finish what you started.");
    return 0;
}
