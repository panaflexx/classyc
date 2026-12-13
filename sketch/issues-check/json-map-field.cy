/* EXPECT compile-fail
 * Binding JSON onto a class with a Map<K,V>* field.
 */
#include "map.h"

class Bag {
    Map<String, int> *Counts;
};

int main() {
    Bag b = (Bag) json("{\"Counts\": {\"a\": 1}}");
    return b.Counts == null ? 0 : 1;
}
