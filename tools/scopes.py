"""give every roku component the source/ scripts its calls reach (transitively).

a roku component sees only the scripts its xml lists: a call into source/ from a
screen or task without its script tag crashes on the device, and the desktop
harness never notices (brs runs every file in one scope). run after adding a
source/ function or a call to one:

    python3 tools/scopes.py .            # dry run: lists components that need changes
    python3 tools/scopes.py . --write    # rewrites the source/ script tags

then compile with brighterscript (bsconfig.json) to confirm: npx bsc --project bsconfig.json
"""
import glob, os, re, sys

ROOT = sys.argv[1]
WRITE = "--write" in sys.argv
DEF = re.compile(r'^\s*(?:function|sub)\s+([A-Za-z_]\w*)\s*\(', re.I | re.M)
CALL = re.compile(r'\b([A-Za-z_]\w*)\s*\(')


def strip_comments(src):
    out = []
    for line in src.split('\n'):
        # drop ' comments outside strings, and rem lines
        res, in_str = '', False
        for ch in line:
            if ch == '"':
                in_str = not in_str
            if ch == "'" and not in_str:
                break
            res += ch
        if re.match(r'^\s*rem\b', res, re.I):
            res = ''
        # blank out string literals so "foo(" inside strings doesn't count
        res = re.sub(r'"[^"]*"', '""', res)
        out.append(res)
    return '\n'.join(out)


def read(p):
    return open(p, encoding='utf-8', errors='replace').read()


src_files = sorted(glob.glob(os.path.join(ROOT, 'source', '**', '*.brs'), recursive=True))
src_files = [f for f in src_files if os.path.basename(f) != 'main.brs']
defs = {}      # lower name -> file
calls = {}     # file -> set of lower names called
for f in src_files:
    s = strip_comments(read(f))
    for n in DEF.findall(s):
        if n.lower() in defs and defs[n.lower()] != f:
            print("DUP in source:", n, f, defs[n.lower()])
        defs[n.lower()] = f
    calls[f] = {c.lower() for c in CALL.findall(s)}


def closure(names):
    need, todo = set(), [n for n in names if n in defs]
    while todo:
        f = defs[todo.pop()]
        if f in need:
            continue
        need.add(f)
        todo.extend(n for n in calls[f] if n in defs and defs[n] not in need)
    return need


changed = 0
for xml in sorted(glob.glob(os.path.join(ROOT, 'components', '**', '*.xml'), recursive=True)):
    x = read(xml)
    raw = re.findall(r'<script[^>]*uri="([^"]+)"', x)
    uris = []
    for u in raw:
        if u.startswith('pkg:/'):
            uris.append(u[5:])
        else:  # relative to the xml's folder
            uris.append(os.path.relpath(os.path.join(os.path.dirname(xml), u), ROOT).replace(os.sep, '/'))
    own = [os.path.join(ROOT, u) for u in uris if not u.startswith('source/')]
    own_defs, own_calls = set(), set()
    for f in own:
        s = strip_comments(read(f))
        own_defs |= {n.lower() for n in DEF.findall(s)}
        own_calls |= {c.lower() for c in CALL.findall(s)}
    need = closure(own_calls - own_defs)
    # a source function the component also defines would clash
    for f in need:
        clash = own_defs & {n.lower() for n in DEF.findall(strip_comments(read(f)))}
        if clash:
            print("CLASH", os.path.relpath(xml, ROOT), os.path.relpath(f, ROOT), sorted(clash)[:5])
    want = sorted(os.path.relpath(f, ROOT).replace(os.sep, '/') for f in need)
    have = sorted(u for u in uris if u.startswith('source/'))
    print(f"{os.path.relpath(xml, ROOT)}: {len(want)} source files" + ("" if want == have else "  (changes)"))
    if WRITE and want != have:
        crlf = '\r\n' in x
        nl = '\r\n' if crlf else '\n'
        body = x
        for u in have:  # drop stale generated tags
            body = re.sub(r'[ \t]*<script[^>]*uri="pkg:/' + re.escape(u) + r'"[^>]*/>\r?\n', '', body)
        m = list(re.finditer(r'([ \t]*)<script[^>]*/>\r?\n', body))
        if not m:
            print("  NO SCRIPT TAG", xml); continue
        last, indent = m[-1], m[-1].group(1)
        tags = ''.join(f'{indent}<script type="text/brightscript" uri="pkg:/{u}" />{nl}' for u in want)
        body = body[:last.end()] + tags + body[last.end():]
        open(xml, 'w', encoding='utf-8', newline='').write(body)
        changed += 1
print("changed", changed)
