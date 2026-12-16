#include <stdio.h>
#include <list.h>
#include <map.h>

class Cfg {
  dict Meta;
  String Name;
  Cfg (String n) { this.Name = n; this.Meta = { "name": "x", "n": 1 }; }
};

dict gcfg;
dict gtags;

void set_global (int n) {
  dict d = { "n": n, "tags": [1, 2, 3] };
  gcfg = d;                 /* the global holds its own reference */
  gtags = d.tags;           /* a view held by a global */
}

dict pick (dict d) { return d.tags; }      /* view of a parameter */

List<dict> *rows () {
  List<dict> *l = new List<dict> ();
  for (int i = 0; i < 3; i++) {
    dict r = { "id": i };
    l->Add (r);             /* the list holds its own reference */
  }
  return l;
}

int main () {
  Cfg *c = new Cfg ("a");
  c->Meta = { "name": "y", "n": 2 };      /* old Meta dropped */
  dict m = c->Meta;
  c->Meta = { "name": "z" };
  printf ("%s %s\n", json (m), json (c->Meta));
  delete c;
  printf ("%s\n", json (m));               /* still alive: m's reference */

  set_global (5);
  set_global (6);
  printf ("%s %s\n", json (gcfg), json (gtags));

  dict t = pick (gcfg);
  gcfg = { "other": 1 };
  printf ("%s\n", json (t));

  List<dict> *l = rows ();
  for (int i = 0; i < l->Count (); i++) {
    dict r = l->Get (i);
    printf ("%d ", (int) r.id);
  }
  printf ("\n");
  dict first = l->Get (0);
  delete l;
  printf ("%s\n", json (first));

  Map<String, dict> *mm = new Map<String, dict> ();
  dict v = { "k": "v" };
  mm->Set ("a", v);
  v = { "k": "w" };
  printf ("%s\n", json (mm->Get ("a")));
  delete mm;

  Cfg a = Cfg ("v");
  Cfg b = a;                                /* class value copy: shares Meta */
  b.Meta = { "b": 1 };
  printf ("%s %s\n", json (a.Meta), json (b.Meta));
  delete gcfg;
  delete gtags;
  return 0;
}
