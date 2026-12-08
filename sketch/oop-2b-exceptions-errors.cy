/* oop-2b-exceptions-errors.cy — EXPECTED TO FAIL compilation with 3 errors:
 *   throw of a class value, throw of a non-class pointer, class throw with a message.
 *   ./bin/classyc -I include sketch/oop-2b-exceptions-errors.cy -eg
 */
class Oops { int code; };
int main() {
    Oops o;
    int *p = 0;
    try { throw o; } catch (Oops e) {}
    try { throw p; } catch (Exception e) {}
    try { throw (new Oops(), "msg"); } catch (Exception e) {}
    return 0;
}
