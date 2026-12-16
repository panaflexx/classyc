#!/usr/bin/env python3
"""reduce-mir.py — shrink a .mir module while a test still holds.

Usage: reduce-mir.py in.mir out.mir 'test command with {} for the file' [FUNC]
With FUNC, only that function's body is reduced (pass 1 is skipped).
The test passes (= still interesting) when the command exits 0.
Pass 1 drops whole functions; then ddmin over instruction lines (lines
starting with a tab, not 'func'/'endfunc'/'local' headers kept).
"""
import subprocess, sys, os, tempfile
src, dst, cmd = sys.argv[1], sys.argv[2], sys.argv[3]
only = sys.argv[4] if len(sys.argv) > 4 else None
lines = open(src).read().split('\n')
tmpd = tempfile.mkdtemp()
ntest = 0
def ok(ls):
    global ntest
    ntest += 1
    p = os.path.join(tmpd, 't.mir')
    open(p, 'w').write('\n'.join(ls))
    return subprocess.run(cmd.replace('{}', p), shell=True,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
assert ok(lines), "the test does not hold on the input"
# pass 1: whole functions
i = 0 if only is None else len(lines)
while i < len(lines):
    l = lines[i]
    if '\tfunc\t' in l or l.endswith('\tfunc'):
        j = i
        while j < len(lines) and 'endfunc' not in lines[j]: j += 1
        trial = lines[:i] + lines[j + 1:]
        if ok(trial):
            lines = trial; continue
        i = j + 1
    else:
        i += 1
print("functions done:", len(lines), "lines,", ntest, "tests", flush=True)
# pass 2: ddmin over body lines
def span(ls):
    if only is None: return 0, len(ls)
    a = next(k for k, l in enumerate(ls) if l.startswith(only + ':\t'))
    b = next(k for k in range(a, len(ls)) if 'endfunc' in ls[k])
    return a, b
def body(ls):
    a, b = span(ls)
    return [k for k, l in enumerate(ls) if a <= k < b
            and l.startswith('\t') and not l.startswith('\tlocal') and 'endfunc' not in l
            and '\tfunc' not in l and not l.startswith('\timport') and not l.startswith('\texport')]
n = 2
while True:
    idx = body(lines)
    if len(idx) < 2 or n > len(idx): break
    chunk = (len(idx) + n - 1) // n
    reduced = False
    for s in range(0, len(idx), chunk):
        drop = set(idx[s:s + chunk])
        trial = [l for k, l in enumerate(lines) if k not in drop]
        if ok(trial):
            lines = trial; n = max(n - 1, 2); reduced = True; break
    if not reduced:
        if n >= len(idx): break
        n = min(n * 2, len(idx))
    print(len(body(lines)), "body lines,", ntest, "tests", flush=True)
open(dst, 'w').write('\n'.join(lines))
print("done:", len(lines), "lines,", ntest, "tests")
