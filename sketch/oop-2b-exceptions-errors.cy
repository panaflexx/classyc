/* oop-2b-exceptions-errors.cy — EXPECTED TO FAIL compilation (6 errors):
 * throw of a class value, throw of a non-class pointer, the removed
 * throw (Id, msg) form, a thrown class not derived from Exception, a catch
 * of a non-exception class, and an unreachable catch clause.
 *   ./bin/classyc -I include sketch/oop-2b-exceptions-errors.cy -eg
 */
class Oops { int code; };
int main() {
    KeyException k;
    int *p = 0;
    try { throw k; } catch (Exception e) {}
    try { throw p; } catch (Exception e) {}
    try { throw (KeyException, "msg"); } catch (Exception e) {}
    try { throw new Oops(); } catch (Oops e) {}
    try { } catch (Exception e) {} catch (KeyException e) {}
    return 0;
}
