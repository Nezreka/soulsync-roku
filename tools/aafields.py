"""find node fields set on an assocarray.

a builder that returns {group: node, ...} hands back an assocarray. setting
.translation (or any node field) on it just adds a key: brightscript raises
nothing, the node never moves. this finds `x = fn(...)` where fn returns an
assocarray literal, then any `x.<nodefield> =` in the same function.

usage: python tools/aafields.py [repo]   (exit 1 on hits)
"""
import re, sys, pathlib

NODE_FIELDS = {"translation", "visible", "opacity", "width", "height", "color",
               "uri", "text", "scale", "rotation", "clippingRect", "font",
               "horizAlign", "vertAlign", "loadDisplayMode", "blendColor"}
root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
files = list(root.glob("components/**/*.brs")) + list(root.glob("source/**/*.brs"))

func_re = re.compile(r"^\s*(?:function|sub)\s+(\w+)\s*\(", re.I | re.M)
end_re = re.compile(r"^\s*end\s+(?:function|sub)\b", re.I | re.M)

def bodies(text):
    out = []
    for m in func_re.finditer(text):
        e = end_re.search(text, m.end())
        out.append((m.group(1), m.start(), text[m.end(): e.start() if e else len(text)]))
    return out

returns_aa = {}
all_bodies = []
for f in files:
    t = f.read_text(encoding="utf-8", errors="replace")
    for name, pos, body in bodies(t):
        all_bodies.append((f, t, name, pos, body))
        rets = re.findall(r"^\s*return\s+(.*)$", body, re.M)
        lits = [r for r in rets if r.strip().startswith("{")]
        if lits:
            keys = set()
            for r in lits:
                keys |= set(re.findall(r"(\w+)\s*:", r))
            returns_aa[name.lower()] = keys

hits = 0
for f, t, name, pos, body in all_bodies:
    aa_vars = {}
    for m in re.finditer(r"^\s*(\w+)\s*=\s*(\w+)\s*\(", body, re.M):
        if m.group(2).lower() in returns_aa:
            aa_vars[m.group(1).lower()] = m.group(2)
    for m in re.finditer(r"^\s*(\w+)\.(\w+)\s*=", body, re.M):
        v, fld = m.group(1).lower(), m.group(2)
        if v in aa_vars and fld in NODE_FIELDS and fld not in returns_aa[aa_vars[v].lower()]:
            line = t[:pos].count("\n") + body[:m.start()].count("\n") + 2
            print(f"{f.relative_to(root)}:{line}: {m.group(1)}.{fld} set on the assocarray from {aa_vars[v]}()")
            hits += 1
print("hits", hits)
sys.exit(1 if hits else 0)
