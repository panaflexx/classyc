#include <stdio.h>
#include "list.h"
#include "map.h"

class Node {
    int Kind;
    String Text;
    List<owned Node*> *Items;
    Map<String, owned Node*> *Fields;
    Node(int k) { Kind = k; Items = new List<owned Node*>(); Fields = new Map<String, owned Node*>(); }
    ~Node() { delete Items; delete Fields; }
    Node *Child(String key) { return Fields.GetOr(key, null); }
};

int main() {
    Node *root = new Node(1);
    defer delete root;
    Node *a = new Node(2);
    a.Text = "hello";
    root.Fields["a"] = move a;
    Node *b = new Node(3);
    b.Items.Add(new Node(4));
    root.Fields.Set("b", move b);
    printf("%s %d %d\n", root.Child("a").Text, root.Child("b").Items.Count(), root.Child("zz") == null);
    for (auto k, v in root.Fields) printf("%s=%d\n", k, v.Kind);
    return 0;
}
