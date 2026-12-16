#include "httpserve.h"
#include <stdio.h>
int main() {
  { owned Request* q = new Request("POST", "/x", "", "{\"a\":1,\"b\":2}"); printf("%d\n", (int) q->body.a); }
  { Request* q = new Request("POST", "/x", "", "{\"a\":1,\"b\":2}"); delete q; }
  return 0;
}
