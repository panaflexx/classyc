int main() {
    String s = "hi"; int k = 1;
    String? o = s;
    return o.HasValue && o.Value == "hi" ? 0 : 1;
}
