# Makes plain fonts from the website's one, because Windows apps can't use a font that changes its weight.
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
import os
os.makedirs("fonts", exist_ok=True)
for name, weight in [("Regular", 400), ("Medium", 500), ("SemiBold", 600), ("Bold", 700)]:
    f = instantiateVariableFont(TTFont("tools/funnel-display.woff2"), {"wght": weight})
    f.flavor = None
    f["OS/2"].usWeightClass = weight
    f["OS/2"].fsSelection = (f["OS/2"].fsSelection & ~0x61) | (0x20 if weight == 700 else 0x40 if weight == 400 else 0)
    f["head"].macStyle = 1 if weight == 700 else 0
    names = f["name"]
    for n in list(names.names):
        if n.nameID in (1, 2, 3, 4, 6, 16, 17, 21, 22, 25): names.removeNames(nameID=n.nameID)
    for i, s in {1: "Funnel Display" if weight in (400, 700) else "Funnel Display " + name, 2: name if weight in (400, 700) else "Regular", 3: "iMutter Funnel Display " + name, 4: "Funnel Display " + name, 6: "FunnelDisplay-" + name, 16: "Funnel Display", 17: name}.items():
        names.setName(s, i, 3, 1, 0x409)
    f.save(f"fonts/FunnelDisplay-{name}.ttf")
    print(name, os.path.getsize(f"fonts/FunnelDisplay-{name}.ttf"), "fvar" in f)
