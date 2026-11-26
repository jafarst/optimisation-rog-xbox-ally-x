"""Prépare les fichiers pour Windows dans le dossier OptimiseurPC/ du dépôt : UTF-8 avec BOM
(requis par PowerShell 5.1 pour les accents), fins de ligne CRLF, .bat en ASCII strict,
puis archive build/OptimiseurPC.zip.

Usage : python3 -I outils/empaqueter.py   (après outils/assembler.py et outils/controle.py)
"""
import os
import zipfile
from pathlib import Path

depot = Path(__file__).resolve().parent.parent
sources = {
    "OptimiseurPC.ps1": (depot / "build" / "OptimiseurPC.ps1", True, False),
    "LISEZMOI.txt": (depot / "src" / "LISEZMOI.txt", True, False),
    "Lancer_OptimiseurPC.bat": (depot / "src" / "Lancer_OptimiseurPC.bat", False, True),
}
dst = depot / "OptimiseurPC"
dst.mkdir(exist_ok=True)

for nom, (chemin, bom, ascii_strict) in sources.items():
    texte = chemin.read_text(encoding="utf-8-sig")
    texte = texte.replace("\r\n", "\n").replace("\n", "\r\n")
    if ascii_strict:
        texte.encode("ascii")  # lève une erreur si un caractère non ASCII subsiste
    donnees = texte.encode("utf-8")
    if bom:
        donnees = b"\xef\xbb\xbf" + donnees
    (dst / nom).write_bytes(donnees)
    print(f"{nom}: {len(donnees)} octets, BOM={bom}")

archive = depot / "build" / "OptimiseurPC.zip"
archive.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
    for nom in sorted(os.listdir(dst)):
        z.write(dst / nom, arcname="OptimiseurPC/" + nom)
print("Archive :", archive, os.path.getsize(archive), "octets")
