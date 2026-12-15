#include <stdio.h>
#include "list.h"
#include "map.h"

class Track {
    String title;
    String artist;
    int    seconds;

    Track (String title, String artist, int seconds) {
        this.title = title;
        this.artist = artist;
        this.seconds = seconds;
    }

    int IsLong () { return seconds >= 360; }

    String Label () { return f"{artist} — {title} ({seconds / 60}:{seconds % 60:02d})"; }
};

int main (void) {
    auto crate = List<Track> ();
    crate.Add (Track ("Kashmir", "Led Zeppelin", 508));
    crate.Add (Track ("Africa", "Toto", 295));
    crate.Add (Track ("Tom Sawyer", "Rush", 276));
    crate.Add (Track ("Echoes", "Pink Floyd", 1412));

    auto epics = crate.Where ((Track t) => t.IsLong ());
    puts (f"{crate.Count ()} tracks, {epics.Count ()} of them stretch out");

    for (auto t in epics)
        puts (f"  {t.Label ()}");

    auto counts = Map<String, int> ();
    for (auto t in crate)
        counts[t.artist] = counts.GetOr (t.artist, 0) + 1;

    dict night = { "mood": "late", "volume": 7 };
    defer delete night;
    puts (f"mood={(char *) night.mood}  artists={counts.Count ()}  vol={(int) night.volume:02d}");
    return 0;
}
