class Box { int V; };
int main(int argc, char **argv) {
  Box *d = new Box();
  if (argc > 5) delete d;
  delete d;
  return 0;
}
