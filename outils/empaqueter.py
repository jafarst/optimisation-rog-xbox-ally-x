"""Prépare le dossier OptimiseurPC/ du dépôt pour Windows et la mise à jour automatique.

- OptimiseurPC.ps1 et LISEZMOI.txt : UTF-8 avec BOM (requis par PowerShell 5.1 pour les accents), fins de ligne CRLF ;
- Lancer_OptimiseurPC.bat : ASCII strict, CRLF ;
- OptimiseurXboxAllyX.exe : compilé à part par outils/construire_lanceur.sh (non modifié ici) ;
- version.json : manifeste lu par le lanceur (version, date, nouveautés, tailles et empreintes SHA-256) ;
- archive build/OptimiseurPC.zip.

Usage : python3 -I outils/empaqueter.py   (après outils/assembler.py et outils/controle.py)
"""
import datetime
import hashlib
import json
import os
import re
import struct
import zipfile
from pathlib import Path

depot = Path(__file__).resolve().parent.parent
dst = depot / "OptimiseurPC"
dst.mkdir(exist_ok=True)
sources = {
    "OptimiseurPC.ps1": (depot / "build" / "OptimiseurPC.ps1", True, False),
    "LISEZMOI.txt": (depot / "src" / "LISEZMOI.txt", True, False),
    "Lancer_OptimiseurPC.bat": (depot / "src" / "Lancer_OptimiseurPC.bat", False, True),
}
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

def empreinte(p):
    d = p.read_bytes()
    return {"nom": p.name, "sha256": hashlib.sha256(d).hexdigest(), "taille": len(d)}

script = (depot / "build" / "OptimiseurPC.ps1").read_text(encoding="utf-8-sig")
m = re.search(r"^\$script:AppVersion\s*=\s*'([0-9][0-9.]*)'", script, re.M)
if not m:
    raise SystemExit("$script:AppVersion introuvable dans build/OptimiseurPC.ps1")
version_appli = m.group(1)
source_lanceur = (depot / "outils" / "lanceur" / "Lanceur.cs").read_text(encoding="utf-8")
version_lanceur = re.search(r'const string VersionTexte = "([0-9.]+)"', source_lanceur).group(1)
exe = dst / "OptimiseurXboxAllyX.exe"
if not exe.exists():
    raise SystemExit("OptimiseurXboxAllyX.exe absent : lancer d'abord outils/construire_lanceur.sh")
# Garde-fou : la version inscrite dans l'exe (VS_FIXEDFILEINFO) doit être celle de Lanceur.cs, sinon chaque
# lanceur installé se « mettrait à jour » avec lui-même à chaque lancement
octets_exe = exe.read_bytes()
j = octets_exe.find(b"\xbd\x04\xef\xfe")
if j < 0:
    raise SystemExit("OptimiseurXboxAllyX.exe : informations de version introuvables")
ms = struct.unpack_from("<I", octets_exe, j + 8)[0]
if f"{ms >> 16}.{ms & 0xffff}" != version_lanceur:
    raise SystemExit(f"OptimiseurXboxAllyX.exe est en version {ms >> 16}.{ms & 0xffff}, Lanceur.cs en {version_lanceur} : relancer outils/construire_lanceur.sh")
nouveautes = [l[2:].strip() for l in (depot / "src" / "nouveautes.txt").read_text(encoding="utf-8").splitlines() if l.startswith("- ")]

manifeste = {
    "version": version_appli,
    "date": datetime.date.today().isoformat(),
    "nouveautes": nouveautes,
    "fichiers": [empreinte(dst / n) for n in ("OptimiseurPC.ps1", "LISEZMOI.txt", "Lancer_OptimiseurPC.bat")],
    "lanceur": dict(empreinte(exe), version=version_lanceur),
}
(dst / "version.json").write_text(json.dumps(manifeste, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"version.json : application {version_appli}, lanceur {version_lanceur}, {len(nouveautes)} nouveauté(s)")

archive = depot / "build" / "OptimiseurPC.zip"
archive.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
    for nom in sorted(os.listdir(dst)):
        z.write(dst / nom, arcname="OptimiseurPC/" + nom)
print("Archive :", archive, os.path.getsize(archive), "octets")
