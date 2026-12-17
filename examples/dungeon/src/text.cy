/* text.cy — output: paragraphs wrapped to the terminal, and a few colors. */

#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include "game.h"

static bool use_color = false;

void ui_setup(Game *g, bool color) {
    use_color = color;
    g.Color = color;
}

/* The terminal's width, at most 80; 80 when it isn't a terminal. */
int term_cols() {
    struct winsize ws;
    if (isatty(1) && ioctl(1, TIOCGWINSZ, &ws) == 0 && ws.ws_col > 20)
        return ws.ws_col < 80 ? ws.ws_col : 80;
    return 80;
}

static String wrap(String s, const char *code) {
    if (!use_color) return s;
    return (String) code + s + "\033[0m";
}

String bold(Game *g, String s) { return wrap(s, "\033[1m"); }
String dim(Game *g, String s) { return wrap(s, "\033[2m"); }
String accent(Game *g, String s) { return wrap(s, "\033[1;33m"); }
String warn(Game *g, String s) { return wrap(s, "\033[1;31m"); }

/* The display width of S: escape sequences take none, and a UTF-8
   character takes one column. */
static int width_of(const char *s, int n) {
    int w = 0;
    for (int i = 0; i < n; i++) {
        unsigned char c = (unsigned char) s[i];
        if (c == 27) {
            while (i < n && s[i] != 'm') i++;
            continue;
        }
        if ((c & 0xC0) != 0x80) w++;
    }
    return w;
}

/* Print TEXT as it is. */
void say_raw(String text) {
    printf("%s\n", (const char *) text);
}

/* Print TEXT as paragraphs: blank lines separate them, other line breaks
   are spaces, and each paragraph is wrapped to the terminal. */
void say(Game *g, String text) {
    g.LastSaid = text;
    int cols = term_cols() - 1;
    auto paras = text.Trim().Split("\n\n");
    defer delete paras;
    bool first = true;
    for (String para in paras) {
        if (!first) printf("\n");
        first = false;
        String flat = para.Replace("\n", " ");
        auto words = flat.Split(" ");
        int col = 0;
        for (String w in words) {
            if (w.Empty()) continue;
            int ww = width_of(w, (int) strlen(w));
            if (col > 0 && col + 1 + ww > cols) {
                printf("\n");
                col = 0;
            }
            if (col > 0) {
                printf(" ");
                col++;
            }
            printf("%s", (const char *) w);
            col += ww;
        }
        delete words;
        printf("\n");
    }
}
