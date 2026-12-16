#include "httpserve.h"
#include <stdio.h>
static void show(Request* req) {
    Response* r = route_dispatch(req);
    printf("%d\n", r->status);
    delete r;
}
int main() {
  { owned Request* q = new Request("POST", "/x", "", "{\"a\":1,\"b\":2}"); show(q); }
  return 0;
}
