/* map.cy — the surveyor's map: the rooms of one level on a grid.

     ┌─────────┐   ╔═════════╗
     │ Garden  ├───║  Tower ▲║        ╔═╗ you are here
     └────┬────┘   ╚═════════╝        ▲ ▼ a way up or down
          │                           ┌·┐ seen, not yet visited

   Each room is drawn where its pos puts it.  Only rooms you've been in are
   named; a doorway you've seen but not used shows a "?" room. */

#include <stdio.h>
#include <string.h>
#include "game.h"

#define CW 14      /* columns per grid cell: an 11-wide box and a 3-wide gap */
#define CH 4       /* rows per grid cell: a 3-high box and a 1-high gap */
#define MAXR 64
#define MAXC 160

enum { G_TL = 256, G_TR, G_BL, G_BR, G_H, G_V, D_TL, D_TR, D_BL, D_BR, D_H, D_V, G_UP, G_DN, G_DOT, G_UD };
enum { C_PLAIN, C_HERE, C_UNKNOWN, C_STAIR };

static const char *glyph_utf8[] = {"┌", "┐", "└", "┘", "─", "│", "╔", "╗", "╚", "╝", "═", "║", "▲", "▼", "·", "↕"};
static const char *glyph_ascii[] = {"+", "+", "+", "+", "-", "|", "#", "#", "#", "#", "=", "#", "^", "v", ".", "%"};

static int cell[MAXR][MAXC];
static int tint[MAXR][MAXC];
static int rows, cols;

static void put(int r, int c, int ch, int color) {
    if (r < 0 || r >= rows || c < 0 || c >= cols) return;
    cell[r][c] = ch;
    tint[r][c] = color;
}

/* Is E a way the map should show: one that's open now, or that leads
   somewhere already visited? */
static bool shown_p(Game *g, Exit *e) {
    if (e.To.Empty()) return false;
    Room *to = g.RoomById(e.To);
    if (to != null && to.Visited) return true;
    if (!e.When.Empty() && !g.Flag(e.When)) return false;
    return true;
}

static void box(Game *g, Room *r, int r0, int c0, bool here, bool known) {
    int tl = here ? D_TL : G_TL, tr = here ? D_TR : G_TR, bl = here ? D_BL : G_BL, br = here ? D_BR : G_BR;
    int h = here ? D_H : known ? G_H : G_DOT, v = here ? D_V : known ? G_V : G_DOT;
    int color = here ? C_HERE : known ? C_PLAIN : C_UNKNOWN;
    if (!known) { tl = tr = bl = br = G_DOT; }
    put(r0, c0, tl, color);
    put(r0, c0 + 10, tr, color);
    put(r0 + 2, c0, bl, color);
    put(r0 + 2, c0 + 10, br, color);
    for (int i = 1; i < 10; i++) {
        put(r0, c0 + i, h, color);
        put(r0 + 2, c0 + i, h, color);
    }
    put(r0 + 1, c0, v, color);
    put(r0 + 1, c0 + 10, v, color);
    String label = known ? r.Short : (String) "?";
    const char *s = label;
    int n = (int) strlen(s);
    if (n > 8) n = 8;
    int at = c0 + 1 + (9 - n) / 2;
    if (known && n > 0 && (9 - n) / 2 == 0) at = c0 + 1;
    for (int i = 0; i < n; i++) put(r0 + 1, at + i, (unsigned char) s[i], color);
    if (!known) return;
    bool up = false, down = false;
    for (Exit *e in r.Exits) {
        if (!shown_p(g, e)) continue;
        if (e.Dir == "u") up = true;
        if (e.Dir == "d") down = true;
    }
    if (up || down) put(r0 + 1, c0 + 9, up && down ? G_UD : up ? G_UP : G_DN, C_STAIR);
}

/* Draw level Z.  False when nothing on it has been seen. */
static bool draw_level(Game *g, int z) {
    int minx = 1000, maxx = -1000, miny = 1000, maxy = -1000;
    bool any = false;
    for (Room *r in g.Rooms) {
        if (r.Z != z) continue;
        if (r.X < minx) minx = r.X;
        if (r.X > maxx) maxx = r.X;
        if (r.Y < miny) miny = r.Y;
        if (r.Y > maxy) maxy = r.Y;
        if (r.Visited) any = true;
    }
    if (!any) return false;
    rows = (maxy - miny + 1) * CH;
    cols = (maxx - minx + 1) * CW;
    if (rows > MAXR) rows = MAXR;
    if (cols > MAXC) cols = MAXC;
    for (int i = 0; i < rows; i++)
        for (int j = 0; j < cols; j++) {
            cell[i][j] = ' ';
            tint[i][j] = C_PLAIN;
        }
    /* the rooms seen from a visited room */
    auto seen = List<String>();
    for (Room *r in g.Rooms) {
        if (r.Z != z || !r.Visited) continue;
        for (Exit *e in r.Exits)
            if (shown_p(g, e)) seen.Add(e.To);
    }
    for (Room *r in g.Rooms) {
        if (r.Z != z) continue;
        bool known = r.Visited;
        if (!known && !seen.Contains(r.Id)) continue;
        int r0 = (maxy - r.Y) * CH, c0 = (r.X - minx) * CW;
        box(g, r, r0, c0, r.Id == g.Here, known);
        if (!known) continue;
        /* corridors to the neighbours on the grid */
        for (Exit *e in r.Exits) {
            if (!shown_p(g, e)) continue;
            Room *to = g.RoomById(e.To);
            if (to == null || to.Z != z) continue;
            if (e.Dir == "e" && to.X == r.X + 1 && to.Y == r.Y)
                for (int i = 11; i < CW; i++) put(r0 + 1, c0 + i, G_H, C_PLAIN);
            if (e.Dir == "w" && to.X == r.X - 1 && to.Y == r.Y)
                for (int i = 1; i <= CW - 11; i++) put(r0 + 1, c0 - i, G_H, C_PLAIN);
            if (e.Dir == "n" && to.Y == r.Y + 1 && to.X == r.X) put(r0 - 1, c0 + 5, G_V, C_PLAIN);
            if (e.Dir == "s" && to.Y == r.Y - 1 && to.X == r.X) put(r0 + 3, c0 + 5, G_V, C_PLAIN);
        }
    }
    const char **glyphs = g.Ascii ? glyph_ascii : glyph_utf8;
    static const char *tint_code[] = {"", "\033[1;33m", "\033[2m", "\033[1;36m"};
    for (int i = 0; i < rows; i++) {
        int last = cols - 1;
        while (last >= 0 && cell[i][last] == ' ') last--;
        if (last < 0) continue;
        String line = "   ";
        int cur = C_PLAIN;
        for (int j = 0; j <= last; j++) {
            if (g.Color && tint[i][j] != cur && cell[i][j] != ' ') {
                line += "\033[0m";
                line += (String) tint_code[tint[i][j]];
                cur = tint[i][j];
            }
            int ch = cell[i][j];
            if (ch >= 256) {
                line += (String) glyphs[ch - 256];
            } else {
                char b = (char) ch;
                line += String.Copy(&b, 1);
            }
        }
        if (g.Color && cur != C_PLAIN) line += "\033[0m";
        printf("%s\n", (const char *) line);
    }
    return true;
}

static String level_name(Game *g, int z) {
    String key = f"{z}";
    if (g.LevelNames.ContainsKey(key)) return g.LevelNames.Get(key);
    return f"Level {z}";
}

/* MAP: the current level; MAP ALL: every level seen, top down. */
void draw_map(Game *g, bool all_levels) {
    Room *here = g.Current();
    int top = -1000, bottom = 1000;
    for (Room *r in g.Rooms) {
        if (r.Z > top) top = r.Z;
        if (r.Z < bottom) bottom = r.Z;
    }
    for (int z = top; z >= bottom; z--) {
        if (!all_levels && z != here.Z) continue;
        bool any = false;
        for (Room *r in g.Rooms)
            if (r.Z == z && r.Visited) any = true;
        if (!any) continue;
        printf("\n  %s\n\n", (const char *) bold(g, "SAINT VESPER: " + level_name(g, z).Upper()));
        draw_level(g, z);
    }
    const char *you = g.Ascii ? "#=#" : "╔═╗";
    const char *ud = g.Ascii ? "^ v %" : "▲ ▼ ↕";
    const char *unk = g.Ascii ? ".?." : "·?·";
    printf("\n   %s you   %s up, down, both   %s not yet explored", you, ud, unk);
    if (!all_levels) {
        int levels = 0;
        for (int z = top; z >= bottom; z--)
            for (Room *r in g.Rooms)
                if (r.Z == z && r.Visited) { levels++; break; }
        if (levels > 1) printf("   (MAP ALL for every level)");
    }
    printf("\n");
}
