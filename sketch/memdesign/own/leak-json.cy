#include <stdio.h>
int main() {
  String text = "{\"port\": 8080}";
  dict p = json(text);
  printf("%d\n", (int) p.port);
  return 0;
}
