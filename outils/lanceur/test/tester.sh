#!/bin/sh
# Compile et exécute les tests de la logique de mise à jour sous Mono (aucun accès réseau).
set -e
DEPOT="$(cd "$(dirname "$0")/../../.." && pwd)"
B="$DEPOT/build/tests_lanceur"
rm -rf "$B"; mkdir -p "$B"
mcs -nologo -target:exe -codepage:utf8 -warnaserror+ -nostdlib+ -lib:/usr/lib/mono/4.8-api \
    -r:mscorlib.dll -r:System.dll -r:System.Core.dll -r:System.Runtime.Serialization.dll -r:System.Xml.dll \
    -out:"$B/tests.exe" "$DEPOT/outils/lanceur/test/TestMiseAJour.cs" "$DEPOT/outils/lanceur/MiseAJour.cs"
mono "$B/tests.exe" "$DEPOT/OptimiseurPC" "$B/essais"
