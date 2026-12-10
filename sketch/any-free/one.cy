#include <stdio.h>
int destroyed = 0;
interface View { void render(); }
class Spacer { Spacer() {} void render() { printf("render\n"); } ~Spacer() { destroyed++; } };
int main() {
    Any<View>* v = any<View>(new Spacer());
    v->render();
    delete v;
    printf("destroyed=%d\n", destroyed);
    return 0;
}
