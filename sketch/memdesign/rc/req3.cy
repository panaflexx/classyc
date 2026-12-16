#include "httpserve.h"
#include <stdio.h>
unsigned dict_refcount (dict d);
static void show(Request* req) {
    printf("in show %u\n", dict_refcount (req->body));
    Response* r = route_dispatch(req);
    printf("after dispatch %u\n", dict_refcount (req->body));
    delete r;
}
int main() {
  { Request* q = new Request("POST", "/x", "", "{\"a\":1,\"b\":2}");
    printf("before %u\n", dict_refcount (q->body)); show(q);
    printf("after %u\n", dict_refcount (q->body)); delete q; }
  return 0;
}
