"""no raw type() outside rkType.

a real roku reports values read out of parsed json as boxed types ("roInt",
"roFloat", "roBoolean"); the desktop harness says "Integer", "Float",
"Boolean". a check written against type() passes every test and drops the
value on the tv (the whole video catalog decoded to nothing, dec 11). every
check goes through rkType (source/player/nodeutil.brs).

usage: python tools/rawtype.py [repo]   (exit 1 on hits)
"""
import re, sys, pathlib
root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
hits = 0
for f in sorted(list(root.glob("source/**/*.brs")) + list(root.glob("components/**/*.brs"))):
    text = f.read_text(encoding="utf-8", errors="replace")
    if f.name == "nodeutil.brs":
        a = text.find("function rkType(")
        b = text.find("end function", a)
        text = text[:a] + " " * (b - a) + text[b:]
    for n, line in enumerate(text.splitlines(), 1):
        code = line.split("'", 1)[0]
        if re.search(r"(?<![\w.])type\(", code):
            print(f"{f.relative_to(root)}:{n}: raw type(): use rkType()")
            hits += 1
print("hits", hits)
sys.exit(1 if hits else 0)
