/* List, Map and Set: by-value shells, pipelines, lookups and iteration. */
#include <stdio.h>
#include "list.h"
#include "map.h"
#include "set.h"

class Ship { String Name; int Speed; void Boost(int n) { Speed += n; } };

int main() {
    /* a by-value List: freed at the end of the scope */
    auto nums = List<int>();
    for (int i = 1; i <= 6; i++) nums.Add(i);

    /* pipelines return new by-value Lists */
    auto evens = nums.Where((int x) => x % 2 == 0);
    auto doubled = evens.Map((int x) => x * 2);
    printf("evens %d, doubled:", evens.Count());
    for (int x in doubled) printf(" %d", x);
    printf("; sum via ForEach:");
    int sum = 0;
    int *ps = &sum;                      /* captures are copies: count through a pointer */
    nums.ForEach((int x) => { *ps += x; });
    printf(" %d\n", sum);
    printf("Take(3) %d, Find(x==4) %d, Find miss %d, Any(>5) %d, All(>0) %d\n",
           nums.Take(3).Count(), nums.Find((int x) => x == 4), nums.Find((int x) => x == 99),
           nums.Any((int x) => x > 5), nums.All((int x) => x > 0));

    /* Map keeps the element type; Select<U> changes it; Sort takes a comparison */
    auto halves = nums.Map((int x) => (int) (x * 0.5)); /* stays List<int>: cast the body (known issue) */
    auto two = nums.Take(2);                             /* Select<U> needs a variable, */
    auto labels = two.Select<String>((int x) => f"n{x}"); /* not a temporary */
    auto desc = nums.Copy();
    desc.Sort((int a, int b) => b - a);
    printf("Map(x*0.5)[1] = %d, Select: %s %s, sorted desc first %d\n",
           halves[1], labels[0], labels[1], desc[0]);

    /* Set<String> hashes by content */
    auto tags = Set<String>();
    tags.Add("c"); tags.Add((String) "c" + ""); tags.Add("rust");
    printf("tags %d, has rust %d:", tags.Count(), tags.Contains("rust"));
    for (String t in tags) printf(" %s", t);
    printf("\n");

    /* Map: [] reads and writes; Get throws on a miss, GetOr doesn't */
    auto ages = Map<String, int>();
    ages["Ada"] = 36;
    ages["Alan"] = 41;
    ages["Ada"] = ages["Ada"] + 1;
    printf("Ada %d, Bob %d, has Alan %d\n", ages["Ada"], ages.GetOr("Bob", -1), ages.ContainsKey("Alan"));
    try { ages.Get("Bob"); } catch (KeyException e) { printf("Get: %s\n", e.ToString()); }
    for (auto k, v in ages) printf("  %s -> %d\n", k, v);

    /* list[i] is an lvalue: a method call through it changes the element */
    auto fleet = List<Ship>();
    Ship s; s.Name = "Kestrel"; s.Speed = 10;
    fleet.Add(s);
    fleet[0].Boost(5);
    printf("%s speed %d (the local copy still %d)\n", fleet[0].Name, fleet[0].Speed, s.Speed);

    /* a List of pointers frees its objects only after .Owns() */
    List<Ship*> *ptrs = new List<Ship*>();
    ptrs.Owns();
    ptrs.Add(new Ship());
    delete ptrs;                         /* deletes the Ship too */
    printf("json: %s\n", nums.ToJson());
    return 0;
}
