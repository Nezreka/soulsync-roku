"""flag = / <> comparisons between two roSGNode-looking operands (a crash on roku)."""
import glob, re, sys
ROOT = sys.argv[1]
NODEISH = re.compile(r'^(m\.top|m\.base\w+|m\.homeScreen|m\.activeNode|m\.\w*(Task|Node|Screen|Group|Btn|Spinner|Keyboard|Label|Poster|Row|List)\w*(\[[^\]]*\])?|(\w+\.)*node|node|task|t|child|focused|screen|n|\w*\.getRoSGNode\(\)|\w+\.focusedChild|m\.screenStack\[.*\]\.node|entry\.node)$', re.I)
OPER = r'([\w\.\[\]\(\)\- ]+?)'
CMP = re.compile(r'(?<![<>=])\s(=|<>)\s')
hits = 0
for f in sorted(glob.glob(ROOT + '/components/**/*.brs', recursive=True) + glob.glob(ROOT + '/source/**/*.brs', recursive=True)):
    for i, line in enumerate(open(f, encoding='utf-8', errors='replace'), 1):
        code = line.split("'")[0] if '"' not in line else line
        if not re.search(r'\b(if|while|and|or|not|return)\b', code, re.I):
            continue
        cond = re.sub(r'"[^"]*"', '""', code)
        cond = re.split(r'\bthen\b', cond, flags=re.I)[0]
        for part in re.split(r'\b(?:if|elseif|else if|while|and|or|not|return)\b', cond, flags=re.I):
            m = re.match(r'^\s*\(?\s*(.+?)\s*(=|<>)\s*(.+?)\s*\)?\s*$', part)
            if not m:
                continue
            a, b = m.group(1).strip(), m.group(3).strip()
            if 'invalid' in (a.lower(), b.lower()):
                continue
            if NODEISH.match(a) and NODEISH.match(b):
                hits += 1
                print(f"{f[len(ROOT)+1:]}:{i}: {line.strip()[:150]}")
print("hits", hits)
