/* oop-3d-exceptions-errors.cy — EXPECTED TO FAIL compilation (6 errors):
 * the old exception fields (msg, line, file, id, obj) each name their
 * replacement, and `throw;` outside a catch.
 *   ./bin/classyc -I include sketch/oop-3d-exceptions-errors.cy -eg
 */
int main() {
    try { throw new KeyException("k"); }
    catch (Exception e) {
        (void) e.msg; (void) e.line; (void) e.file; (void) e.id; (void) e.obj;
    }
    throw;
    return 0;
}
