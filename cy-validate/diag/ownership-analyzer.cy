/* ownership-analyzer.cy — CODEREVIEW-20261217 §2 analyzer fixes.
 * Each marked line must draw a diagnostic; unmarked lines must not. */
#include <stdlib.h>
#include "list.h"

class Node { Node *next; int V; };

/* a one-statement wrapper still returns what it allocates */
char *make (int n) { return (char *) malloc (n); }
int wrapper_result_tracked () {
    char *q = make (4);                         /* WARN */
    q[0] = 1;
    return 0;
}

/* a leak warning on an early return no longer hides a later error */
int leak_then_double_free (int c) {
    char *p = malloc (8);                       /* WARN */
    if (c) return 0;
    free (p);
    free (p);                                   /* WARN */
    return 0;
}

/* the block form of defer is a release like `defer free (p);` */
int defer_block () {
    owned char *p = malloc (8);
    defer { free (p); }
    p[0] = 'a';
    return p[0];
}

/* the operand of delete is read: `p` is already freed */
int delete_operand (void) {
    Node *p = new Node ();
    p->next = new Node ();
    Node *q = p->next;
    delete q;
    delete p;
    delete p->next;                             /* WARN */
    return 0;
}

int delete_uninit (void) {
    Node *p;
    delete p;                                   /* WARN */
    return 0;
}

/* `delete p` nulls p: a non-null p after a conditional delete is live */
class Box { int V; Box (int v) { V = v; } };
void show (Box *b) { b->V++; }
void destroy (Box *b __attribute__((releases))) { delete b; }
int cond_delete_then_test (int c) {
    Box *p = new Box (1);
    if (c) delete p;
    if (p) show (p);
    delete p;
    return 0;
}
/* ... but a releasing call leaves p dangling */
int cond_release_then_test (int c) {
    Box *p = new Box (1);
    if (c) destroy (p);
    if (p) show (p);                            /* WARN */
    return 0;
}

/* reading an element (Get) doesn't take it from the list: it dies with it */
int element_outlives_list () {
    auto l = new List<owned Box*> ();
    Box *b = new Box (1);
    Box *alias = b;
    l->Add (move b);
    Box *first = l->Get (0);
    delete l;
    return alias->V;                            /* WARN */
}
int popped_element_survives () {
    auto l = new List<owned Box*> ();
    Box *b = new Box (1);
    Box *alias = b;
    l->Add (move b);
    Box *t = l->Pop ();
    delete l;
    int v = alias->V;
    delete t;
    return v;
}

int main () { return 0; }
