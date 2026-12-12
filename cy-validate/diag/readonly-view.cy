/* readonly-view.cy — `delete` of a readonly view is an error: its owner
 * releases the object, so the delete would double-free (was bugs/015). */
class Box { int V; };

int delete_view () {
    owned auto x = new Box ();
    auto view = readonly x;
    delete view;                           /* WARN */
    return 0;
}

int delete_readonly_expr () {
    owned auto x = new Box ();
    delete (readonly x);                   /* WARN */
    return 0;
}

int reassigned_view_is_not_a_view () {
    owned auto x = new Box ();
    auto view = readonly x;
    view = new Box ();
    delete view;
    return view == 0 ? 0 : 1;
}

int read_through_view () {
    owned auto x = new Box ();
    x->V = 3;
    auto view = readonly x;
    return view->V - 3;
}

int main () {
    return reassigned_view_is_not_a_view () + read_through_view ();
}
