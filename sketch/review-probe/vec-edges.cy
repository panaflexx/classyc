#include <stdio.h>
#include "vec.h"
int main() {
  Vec3i v = Vec3i(6, 7, 8);
  Vec3i z = Vec3i(0);
  Vec3f n = Vec3f(0.0f).Normalize();
  printf("v/2=%s n=%s\n", (char*)(v / 2).ToString(), (char*)n.ToString());
  Vec3i q = v / z;
  printf("v/0=%s\n", (char*)q.ToString());
  return 0;
}
