/* val-090-pascalcase-stdlib.cy — validates canonical Option 1 PascalCase
 * methods across String, dict, List/Map/Set, seq methods, File, and Buffer.
 * The old lowercase names were removed (no aliases).
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-090-pascalcase-stdlib.cy -eg
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "dict_types.h"
#include "list.h"
#include "map.h"
#include "set.h"
#include "file.h"

extern void c2m_str_drop(const char *s);

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

int g_dtors = 0;
class Box {
    int Id;
    Box(int id) { Id = id; }
    ~Box() { g_dtors++; }
};

int sum_list(List<int> *xs) {
    int s = 0;
    for (int i = 0; i < xs.Count(); i++) s += xs[i];
    return s;
}

int main() {
    printf("=== val-090 PascalCase built-ins & stdlib ===\n\n");

    /* 1. String instance & static methods */
    String s = "  Hello World  ";
    String t = s.Trim();
    check(t == "Hello World", "String.Trim()");
    check(t.Length() == 11, "String.Length()");
    check(!t.Empty() && ((String)"").Empty(), "String.Empty()");
    check(t.Upper() == "HELLO WORLD", "String.Upper()");
    check(t.Lower() == "hello world", "String.Lower()");
    check(t.IndexOf("World") == 6, "String.IndexOf()");
    check(t.LastIndexOf("l") == 9, "String.LastIndexOf()");
    check(t.Contains("lo Wo") == 1, "String.Contains()");
    check(t.StartsWith("Hello") == 1, "String.StartsWith()");
    check(t.EndsWith("World") == 1, "String.EndsWith()");
    check(t.Substr(6, 5) == "World", "String.Substr()");
    check(t.Replace("World", "ClassyC") == "Hello ClassyC", "String.Replace(2)");
    String t2 = t;
    check(t2.Replace(0, 5, "Hi") == "Hi World", "String.Replace(3)");
    check(t.Equals("Hello World") == 1, "String.Equals()");

    String null_s = 0;
    check(null_s?.Length() == 0, "null String ?.Length()");

    String cloned = t.Clone();
    check(cloned == "Hello World", "String.Clone()");

    String detached = ((String)"temp-" + 7).Detach();
    check(detached == "temp-7", "String.Detach()");
    c2m_str_drop(detached);

    String copied = String.Copy("abcdef", 3);
    check(copied == "abc", "String.Copy()");

    char *raw = strdup("adopted");
    String attached = String.Attach(raw);
    check(attached == "adopted", "String.Attach()");

    /* 2. String.Split() and List<String>.Join() */
    List<String> *parts = "red,green,blue".Split(",");
    defer delete parts;
    check(parts.Count() == 3 && parts[1] == "green", "String.Split()");
    check(parts.Join(" | ") == "red | green | blue", "List<String>.Join()");

    /* 3. dict.Length() / Count() / Type() / Json() */
    dict cfg = { "type": "web", "length": 42, "items": [10, 20, 30] };
    defer delete cfg;
    check(cfg.Length() == 3 && cfg.Count() == 3, "dict.Length() / Count()");
    check(cfg.items.Length() == 3, "dict array Length()");
    check(cfg.Type() == DICT_OBJECT && cfg.items.Type() == DICT_ARRAY, "dict.Type()");
    check(cfg.type.Type() == DICT_STRING && strcmp((char *)cfg.type, "web") == 0,
          "bare dict key 'type' unaffected by .Type()");
    check((int)cfg.length == 42, "bare dict key 'length' unaffected by .Length()");
    dict tiny = { "a": 1 };
    defer delete tiny;
    check(tiny.Json() == "{\"a\":1}", "dict.Json()");

    /* 4. List / Map / Set Owns() / OwnsValues() / OwnsKeys() */
    g_dtors = 0;
    {
        auto boxes = List<Box*>();
        boxes.Owns();
        boxes.Add(new Box(1));
        boxes.Add(new Box(2));
    }
    check(g_dtors == 2, "List.Owns() destroys elements");

    g_dtors = 0;
    {
        auto m = Map<String, Box*>();
        m.OwnsValues();
        m["a"] = new Box(3);
        m["b"] = new Box(4);
    }
    check(g_dtors == 2, "Map.OwnsValues() destroys values");

    g_dtors = 0;
    {
        auto st = Set<Box*>();
        st.Owns();
        st.Add(new Box(5));
    }
    check(g_dtors == 1, "Set.Owns() destroys elements");

    /* 5. C-array sequence methods in PascalCase + List<int>* param .Count() */
    int nums[4] = { 1, 2, 3, 4 };
    check(nums.Count() == 4, "array.Count()");
    auto doubled_evens = nums.Filter((int x) => x % 2 == 0).Map((int x) => x * 10).ToList();
    defer delete doubled_evens;
    check(doubled_evens.Count() == 2 && doubled_evens[0] == 20 && doubled_evens[1] == 40,
          "array.Filter().Map().ToList()");
    check(sum_list(doubled_evens) == 60, "List<int>* param .Count()");
    int total = nums.Reduce(0, (int acc, int x) => acc + x);
    check(total == 10, "array.Reduce()");

    /* 6. File PascalCase API */
    char *path = "/tmp/classyc-val090-file.txt";
    check(File.WriteText(path, "alpha\n") == 0, "File.WriteText()");
    check(File.AppendText(path, "beta\n") == 0, "File.AppendText()");
    check(File.Exists(path) == 1, "File.Exists()");
    {
        File *f = File.Open(path, "r");
        defer delete f;
        check(f.Ok() == 1 && f.Size() == 11, "File.Open() / Ok() / Size()");
        char *line1 = f.ReadLine();
        check(line1 != 0 && strcmp(line1, "alpha") == 0, "File.ReadLine()");
        free(line1);
        check(f.Pos() == 6 && f.Seek(0, 0) == 0, "File.Pos() / Seek()");
        char *all = f.ReadAll();
        check(all != 0 && strcmp(all, "alpha\nbeta\n") == 0, "File.ReadAll()");
        free(all);
        check(f.Eof() == 1, "File.Eof()");
        f.Close();
    }
    char *rt = File.ReadText(path);
    check(rt != 0 && strcmp(rt, "alpha\nbeta\n") == 0, "File.ReadText()");
    free(rt);
    check(File.RemoveFile(path) == 0 && File.Exists(path) == 0, "File.RemoveFile()");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed == 0 ? 0 : 1;
}
