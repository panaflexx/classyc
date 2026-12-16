#include <stdio.h>
int main(int argc, char **argv) {
  dict cfg = { "host": "x", "tags": ["a", "b"], "db": { "port": 5432, "opts": { "ssl": 1 } } };
  dict tags = cfg.tags;
  dict db = cfg["db"];
  dict opts = db.opts;            // view of a view: cfg.db.opts
  dict same = cfg;                // alias: all of cfg
  printf("%s %d\n", json(tags), (int) opts.ssl);
  cfg["host"] = "y";              // other key: tags/db/opts stay valid
  printf("%s %d\n", json(tags), (int) db.port);
  cfg.tags = 5;                   // replaces cfg.tags: tags dangles
  printf("%s\n", json(tags));     // ERROR 1
  db.opts = 0;                    // through a view: replaces cfg.db.opts
  printf("%d\n", (int) opts.ssl); // ERROR 2
  printf("%d\n", (int) db.port);  // fine: db itself not replaced
  delete cfg;
  printf("%s\n", json(same));     // ERROR 3: owner deleted
  return 0;
}
