"""Liste les couleurs écrites en dur (#RRGGBB, #AARRGGBB, White, Black…) dans src/, par fichier et par ligne,
en indiquant si elles sont claires ou foncées (toutes sont à remplacer par les couleurs nommées du thème). Aide à la refonte : n'échoue jamais.
Usage : python3 -I outils/couleurs.py [dossier_ou_fichier ...]"""
import re
import sys
from pathlib import Path

depot = Path(__file__).resolve().parent.parent
cibles = [Path(a).resolve() for a in sys.argv[1:]] or [depot / "src"]
nommees = {"white": "FFFFFF", "black": "000000", "whitesmoke": "F5F5F5", "lightgray": "D3D3D3", "gainsboro": "DCDCDC",
           "lightgreen": "90EE90", "lightyellow": "FFFFE0", "beige": "F5F5DC", "ivory": "FFFFF0", "snow": "FFFAFA"}
motif = re.compile(r"#(?:[0-9A-Fa-f]{8}|[0-9A-Fa-f]{6})\b|(?<=[\"' =])(?:White|Black|WhiteSmoke|LightGray|Gainsboro|LightGreen|LightYellow|Beige|Ivory|Snow)(?=[\"'\s])")

def luminance(hexa):
    h = hexa[-6:]
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

fichiers = []
for c in cibles:
    fichiers += sorted(c.rglob("*")) if c.is_dir() else [c]
total = claires = 0
for f in fichiers:
    if f.suffix not in (".ps1", ".xml", ".xaml") or not f.is_file():
        continue
    for n, ligne in enumerate(f.read_text(encoding="utf-8-sig").splitlines(), 1):
        for m in motif.finditer(ligne):
            v = m.group(0)
            hexa = nommees.get(v.lower(), v.lstrip("#"))
            lum = luminance(hexa)
            total += 1
            nature = "claire" if lum > 0.55 else "foncée"
            if lum > 0.55:
                claires += 1
            print(f"{f.relative_to(depot)}:{n}: {v} ({nature}, luminance {lum:.2f}) : {ligne.strip()[:110]}")
print(f"\n{total} couleur(s) en dur, dont {claires} claire(s).")
