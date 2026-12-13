/* EXPECT run
 * Reading e.Message keeps the text after the handler deletes the exception.
 */
#include <stdio.h>

int main() {
    String kept = null;
    try {
        throw new RuntimeException("hello-msg");
    } catch (Exception e) {
        kept = e.Message;
    }
    printf("kept=%s\n", kept);
    return kept == "hello-msg" ? 0 : 1;
}
