class Box { int V; Box(int v) { V = v; } };
void dispose(Box *b) { delete b; }
void dispose2(Box *b) {
  delete b;
}
int main() { Box *p = new Box(1); dispose(p); return 0; }
