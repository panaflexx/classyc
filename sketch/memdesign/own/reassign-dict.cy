int main() {
  dict m = {};
  defer delete m;
  m = { "p": 1 };
  return (int) m.p;
}
