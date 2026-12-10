/* val-077-func-name.cy — __func__ and its GNU aliases hold the function's name.
 *
 *   __func__, __FUNCTION__ and __PRETTY_FUNCTION__ are each a
 *   `static const char[]` sized from the name, in plain functions,
 *   static functions, main and class methods.
 *
 *   Before this was fixed every one was a zero-length array: the lexer
 *   cleared an identifier's string length, so the name's size came out 0
 *   and printing it showed whatever bytes followed.
 *
 * Run: ./bin/classyc -I include cy-validate/val-077-func-name.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>
#include <string.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

const char *plain() { return __func__; }
static const char *hidden() { return __FUNCTION__; }
const char *pretty() { return __PRETTY_FUNCTION__; }
int size_of_name() { return (int) sizeof(__func__); }

class Probe {
    const char *Where() { return __func__; }
};

int main() {
    printf("=== __func__ ===\n");
    check(strcmp(plain(), "plain") == 0, "__func__ in a function");
    check(strcmp(hidden(), "hidden") == 0, "__FUNCTION__ in a static function");
    check(strcmp(pretty(), "pretty") == 0, "__PRETTY_FUNCTION__");
    check(size_of_name() == 13, "sizeof __func__ counts the name and its NUL");
    check(strcmp(__func__, "main") == 0, "__func__ in main");
    Probe p;
    check(strstr(p.Where(), "Where") != NULL, "__func__ in a class method names the method");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
