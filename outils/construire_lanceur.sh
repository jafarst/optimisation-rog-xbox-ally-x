#!/bin/sh
# Compile OptimiseurPC/OptimiseurXboxAllyX.exe (lanceur et mises à jour, .NET Framework 4.8).
# Prérequis (Ubuntu) : apt-get install mono-mcs mono-devel binutils-mingw-w64-x86-64 cpp
# À relancer seulement quand outils/lanceur/*.cs change : chaque compilation produit un fichier différent.
set -e
DEPOT="$(cd "$(dirname "$0")/.." && pwd)"
L="$DEPOT/outils/lanceur"
B="$DEPOT/build/lanceur"
mkdir -p "$B"
VERSION=$(sed -n 's/.*const string VersionTexte = "\([0-9]*\.[0-9]*\)".*/\1/p' "$L/Lanceur.cs")
V1=${VERSION%%.*}; V2=${VERSION#*.}
sed -e "s/@V1@/$V1/g" -e "s/@V2@/$V2/g" "$L/lanceur.rc.modele" > "$B/lanceur.rc"
cp "$L/optimiseur.ico" "$L/lanceur.manifest" "$B/"
(cd "$B" && x86_64-w64-mingw32-windres --preprocessor=cpp --preprocessor-arg=-xc --preprocessor-arg=-DRC_INVOKED -c 65001 -i lanceur.rc -O res -o lanceur.res)
API=/usr/lib/mono/4.8-api
mcs -nologo -target:winexe -platform:anycpu -optimize+ -codepage:utf8 -warnaserror+ \
    -nostdlib+ -lib:"$API" -r:mscorlib.dll -r:System.dll -r:System.Core.dll -r:System.Drawing.dll \
    -r:System.Windows.Forms.dll -r:System.Runtime.Serialization.dll -r:System.Xml.dll \
    -win32res:"$B/lanceur.res" -out:"$DEPOT/OptimiseurPC/OptimiseurXboxAllyX.exe" \
    "$L/Lanceur.cs" "$L/MiseAJour.cs"
echo "Lanceur $VERSION : $DEPOT/OptimiseurPC/OptimiseurXboxAllyX.exe ($(stat -c %s "$DEPOT/OptimiseurPC/OptimiseurXboxAllyX.exe") octets)"
