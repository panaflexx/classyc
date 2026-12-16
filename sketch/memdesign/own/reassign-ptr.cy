class Box { int V; };
int main() {
  Box *m = new Box();
  defer delete m;
  delete m;
  m = new Box();
  return m.V;
}
