#!/usr/bin/env python3
"""Rewrite `.Owns()` / `.OwnsValues()` / `.OwnsKeys()` calls into the type
form `List<owned T*>` / `Map<K, owned V*>`.  Prints what it could not do."""
import re, sys
IDX = {"Owns": None, "OwnsKeys": 0, "OwnsValues": 1}

def split_args(t):
    out, d, cur = [], 0, ""
    for ch in t:
        if ch == '<': d += 1
        if ch == '>': d -= 1
        if ch == ',' and d == 0: out.append(cur); cur = ""
        else: cur += ch
    out.append(cur); return out

def own_type(cls, args, idx):
    a = split_args(args)
    if idx is None: idx = 1 if cls == "Map" else 0
    if idx >= len(a) or a[idx].strip().startswith("owned"): return None
    lead = re.match(r'\s*', a[idx]).group(0)
    a[idx] = lead + "owned " + a[idx].strip()
    return f"{cls}<{','.join(a)}>"

TYPE = r'(List|Set|Map)<((?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*)>'

def own_all(line, idx, only_text=None):
    def rep(m):
        if only_text is not None and m.group(0) != only_text: return m.group(0)
        r = own_type(m.group(1), m.group(2), idx)
        return r if r else m.group(0)
    return re.sub(TYPE, rep, line)

for path in sys.argv[1:]:
    L = open(path).read().split('\n')
    todo = []
    for i, ln in enumerate(L):
        # chained: new C<..>().Owns()  /  (new C<..>())->Owns()
        m = re.search(r'\(?new ' + TYPE + r'\(\)\)?\s*(?:\.|->)(Owns|OwnsKeys|OwnsValues)\(\)', ln)
        if m:
            idx = IDX[m.group(3)]
            typetext = f"{m.group(1)}<{m.group(2)}>"
            new = ln[:m.start()] + f"new {typetext}()" + ln[m.end():]
            L[i] = own_all(new, idx, typetext)
            continue
        m = re.search(r'(?<![\w.>])([A-Za-z_]\w*)\s*(?:\.|->)\s*(Owns|OwnsKeys|OwnsValues)\(\);', ln)
        if m:
            todo.append((i, m.group(1), IDX[m.group(2)], m))
    for i, v, idx, m in todo:
        ln = L[i]
        L[i] = (ln[:m.start()] + ln[m.end():]).rstrip()
        if L[i].strip() == "" or re.fullmatch(r'\s*/\*.*\*/\s*|\s*//.*', L[i]):
            L[i] = None
        hit = False
        for j, x in enumerate(L):
            if x is None: continue
            pats = [TYPE + r'\s*\*?\s*' + re.escape(v) + r'\b',
                    r'\b' + re.escape(v) + r'\s*=\s*new\s+' + TYPE,
                    r'\bauto\s+' + re.escape(v) + r'\s*=\s*new\s+' + TYPE]
            for p in pats:
                mm = re.search(p, x)
                if mm:
                    tm = re.search(TYPE, x[mm.start():mm.end()] if 'auto' not in p and '=' not in p else x[mm.start():])
                    if tm:
                        L[j] = own_all(x, idx, tm.group(0)); hit = True
                    break
        if not hit: print(f"{path}:{i+1}: no declaration found for {v}")
    open(path, 'w').write('\n'.join(x for x in L if x is not None))
