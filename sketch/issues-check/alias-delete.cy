/* EXPECT run
 * A second pointer after delete. Run plain and with -fobject-guards.
 */
#include <stdio.h>

class Node {
    int V;
    Node(int v) { V = v; }
};

int main() {
    Node *a = new Node(1);
    Node *b = a;
    delete a;
    try {
        printf("alias=%d\n", b.V);
    } catch (Exception e) {
        printf("threw %s\n", e.ToString());
    }
    return 0;
}
