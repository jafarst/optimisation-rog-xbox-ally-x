"""Génère optimiseur.ico (icône générique : jauge et aiguille, sans logo de marque).
Usage : python3 -I outils/lanceur/icone.py"""
from pathlib import Path
from PIL import Image, ImageDraw

T = 1024
img = Image.new("RGBA", (T, T), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.rounded_rectangle((40, 40, T - 40, T - 40), radius=200, fill=(24, 28, 34, 255))
# Jauge : arc gris puis arc vert sur les deux tiers
boite = (190, 230, T - 190, T - 150)
d.arc(boite, start=150, end=390, fill=(70, 78, 90, 255), width=90)
d.arc(boite, start=150, end=310, fill=(46, 204, 113, 255), width=90)
# Aiguille vers le haut à droite
cx, cy = T // 2, (boite[1] + boite[3]) // 2
d.line((cx, cy, cx + 210, cy - 200), fill=(240, 240, 240, 255), width=56)
d.ellipse((cx - 70, cy - 70, cx + 70, cy + 70), fill=(240, 240, 240, 255))
sortie = Path(__file__).resolve().parent / "optimiseur.ico"
img.save(sortie, sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (40, 40), (48, 48), (64, 64), (128, 128), (256, 256)])
print("Icône :", sortie)
