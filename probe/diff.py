"""diff.py A B: the words, labels, sizes and accessibility findings that differ, screen by screen."""
import re, sys, pathlib
from collections import Counter
a, b = map(pathlib.Path, sys.argv[1:3])
def load(p):
    t = {"TEXT": [], "TREE": [], "AUDIT": []}
    for l in p.read_text(errors="replace").splitlines():
        k, _, r = l.partition("|")
        if k in t: t[k].append(r)
    tree = Counter()
    for l in t["TREE"]:
        m = re.match(r"(\w+), 0x\w+, \{\{([-\d.]+), ([-\d.]+)\}, \{([-\d.]+), ([-\d.]+)\}\}(.*)", l)
        if m and ("label:" in m[6] or "identifier:" in m[6] or m[1] in ("NavigationBar", "TabBar")):
            tree[f"{m[1]} {m[6].strip(', ')[:110]} @{round(float(m[2]))},{round(float(m[3]))} {round(float(m[4]))}x{round(float(m[5]))}"] += 1
    return t["TEXT"], tree, Counter(t["AUDIT"])
for p in sorted(a.glob("*.txt")):
    q = b / p.name
    if not q.exists(): print(f"CMP {p.stem}: only in the old build"); continue
    (ta, ra, ua), (tb, rb, ub) = load(p), load(q)
    print(f"CMP == {p.stem}: elements {sum(ra.values())}/{sum(rb.values())}, words {len(ta)}/{len(tb)}, audit {sum(ua.values())}/{sum(ub.values())}")
    for name, x, y, cap in (("element", ra, rb, 14), ("audit", ua, ub, 14)):
        for sign, d in (("-", x - y), ("+", y - x)):
            for k in list(d)[:cap]: print(f"CMP   {sign}{name} {k}")
for q in sorted(b.glob("*.txt")):
    if not (a / q.name).exists(): print(f"CMP {q.stem}: only in the new build")
