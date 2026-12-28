"""the skins' fonts, only the letters songs are written with:

    python tools/skins/fonts.py <folder with the full fonts>

the folder has RobotoCondensed.ttf, RobotoSerif.ttf, RobotoMono.ttf,
PatrickHand (Hand.ttf) and DancingScript (Script.ttf) from
github.com/google/fonts, all under the open font license (fonts/OFL-skins.txt).
"""
import os
import sys

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "fonts")
FROM = sys.argv[1]
FONTS = {
    "condensed": ("RobotoCondensed.ttf", {"wght": 800}),
    "serif": ("RobotoSerif.ttf", {"wght": 600, "GRAD": 0, "opsz": 28, "wdth": 100}),
    "mono": ("RobotoMono.ttf", {"wght": 600}),
    "hand": ("Hand.ttf", None),
    "script": ("Script.ttf", {"wght": 600}),
}
# latin, greek, cyrillic, and the dashes, quotes and dots around them
LETTERS = [*range(0x20, 0x180), *range(0x384, 0x3CF), *range(0x400, 0x460), *range(0x2010, 0x2027), 0x20AC, 0x2122, 0x2212]
for name, (file, at) in FONTS.items():
    f = TTFont(os.path.join(FROM, file))
    if at:
        f = instancer.instantiateVariableFont(f, at)
    o = subset.Options()
    o.hinting = False
    o.layout_features = ["kern", "mark", "ccmp"]
    s = subset.Subsetter(o)
    s.populate(unicodes=LETTERS)
    s.subset(f)
    # a changed font may not go by its old name
    for n in f["name"].names:
        if n.nameID in (1, 3, 4, 6, 16):
            n.string = "SoulSyncSkin-" + name
    out = os.path.join(HERE, "Skin-%s.ttf" % name)
    f.save(out)
    print(name, os.path.getsize(out) // 1024, "KB", len(f.getBestCmap()), "letters")
