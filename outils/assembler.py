"""Assemble OptimiseurPC.ps1 à partir de src/base.ps1 et des modules (src/<module>/<region>.*).

Usage : python3 -I outils/assembler.py [--modules jeux,console,mesure] [--out chemin.ps1]

Chaque ligne-marqueur de la base, de la forme  #@@NOM@@  ou  <!--@@NOM@@-->, est remplacée par le
contenu des fichiers src/<module>/<nom en minuscules>.<extension> de chaque module, dans l'ordre des
modules. Dans un fichier de région, une ligne  #@@INCLURE:fichier@@  est remplacée par le contenu brut
du fichier (chemin relatif au dossier du module).
"""
import argparse
from pathlib import Path
import os
import re
import sys

DEPOT = Path(__file__).resolve().parent.parent
RACINE = str(DEPOT / "src")
ORDRE = ["jeux", "console", "mesure", "reseau", "autotest"]
# Régions insérées à l'intérieur d'une here-string à guillemets simples de la base
DANS_HERE_STRING = {"codecommun"}

p = argparse.ArgumentParser()
p.add_argument("--modules", default=",".join(ORDRE))
p.add_argument("--out", default=str(DEPOT / "build" / "OptimiseurPC.ps1"))
a = p.parse_args()
modules = [m for m in a.modules.split(",") if m]

base = open(os.path.join(RACINE, "base.ps1"), encoding="utf-8").read().split("\n")
marqueur = re.compile(r"^\s*(?:#|<!--)@@([A-Z_]+)@@(?:-->)?\s*$")
inclure = re.compile(r"^\s*#@@INCLURE:(.+?)@@\s*$")
erreurs = []
noms_marqueurs = set()
utilises = set()


def lire_region(module, nom):
    dossier = os.path.join(RACINE, module)
    if not os.path.isdir(dossier):
        return None
    for f in sorted(os.listdir(dossier)):
        if os.path.splitext(f)[0] == nom:
            chemin = os.path.join(dossier, f)
            utilises.add(chemin)
            lignes = open(chemin, encoding="utf-8").read().rstrip("\n").split("\n")
            sortie = []
            for l in lignes:
                m = inclure.match(l)
                if m:
                    inc = os.path.join(dossier, m.group(1))
                    utilises.add(inc)
                    contenu = open(inc, encoding="utf-8").read().rstrip("\n").split("\n")
                    for c in contenu:
                        if c.startswith("'@"):
                            erreurs.append(f"{inc} : une ligne commence par '@ (interdit dans un fichier inclus)")
                    sortie.extend(contenu)
                else:
                    sortie.append(l)
            if nom in DANS_HERE_STRING or nom.startswith("xaml_"):
                for i, l in enumerate(sortie, 1):
                    if l.startswith("'@"):
                        erreurs.append(f"{chemin}:{i} : ligne commençant par '@ interdite (région insérée dans une here-string)")
                    if nom in DANS_HERE_STRING and re.search(r"@'\s*$", l):
                        erreurs.append(f"{chemin}:{i} : here-string à guillemets simples interdite dans le code commun")
            return sortie
    return None


resultat = []
for ligne in base:
    m = marqueur.match(ligne)
    if not m:
        resultat.append(ligne)
        continue
    nom = m.group(1).lower()
    noms_marqueurs.add(nom)
    xaml = nom.startswith("xaml_")
    if nom == "csharp":
        # Définitions C# de tous les modules d'abord, puis une compilation groupée, puis les gardes de chaque module
        definitions, restes = [], []
        for mod in modules:
            contenu = lire_region(mod, nom)
            if contenu is None:
                continue
            defs, reste, dedans = [], [], False
            for l in contenu:
                if re.match(r"^\$CodeCSharp\w* = @'\s*$", l):
                    dedans = True
                if dedans:
                    defs.append(l)
                    if l.startswith("'@"):
                        dedans = False
                else:
                    reste.append(l)
            if dedans:
                erreurs.append(f"{mod}/csharp : here-string C# non fermée")
            definitions += [f"# ===== module {mod} : définitions C# ====="] + defs
            restes += [f"# ===== module {mod} : compilation de secours et suite ====="] + reste
        if definitions:
            resultat.extend(definitions)
            resultat.extend(open(os.path.join(RACINE, "csharp_groupe.ps1"), encoding="utf-8").read().rstrip("\n").split("\n"))
            resultat.extend(restes)
        continue
    for mod in modules:
        contenu = lire_region(mod, nom)
        if contenu is None:
            continue
        resultat.append(f"<!-- module {mod} -->" if xaml else f"# ===== module {mod} : {nom} =====")
        resultat.extend(contenu)

# Fichiers de module qui ne correspondent à aucun marqueur (oubli ou faute de nom)
for mod in modules:
    dossier = os.path.join(RACINE, mod)
    if not os.path.isdir(dossier):
        continue
    for f in sorted(os.listdir(dossier)):
        chemin = os.path.join(dossier, f)
        if os.path.isfile(chemin) and chemin not in utilises and not f.lower().startswith(("notes", "lisez", "readme")):
            if os.path.splitext(f)[0] not in noms_marqueurs:
                print(f"AVERTISSEMENT : {chemin} ne correspond à aucun marqueur ({sorted(noms_marqueurs)}) et n'est pas inclus.")

texte = "\n".join(resultat)
if re.search(r"@@[A-Z_]+@@", texte) or "@@INCLURE:" in texte:
    erreurs.append("marqueur non remplacé dans le résultat")
if erreurs:
    print("ASSEMBLAGE REFUSÉ :")
    for e in erreurs:
        print("  -", e)
    sys.exit(1)
open(a.out, "w", encoding="utf-8").write(texte)
print(f"Assemblé : {a.out} ({texte.count(chr(10)) + 1} lignes, modules : {', '.join(modules)})")
