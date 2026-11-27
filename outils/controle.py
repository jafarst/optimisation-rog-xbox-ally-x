"""Contrôles statiques d'un OptimiseurPC.ps1 assemblé (aucune exécution : pas de PowerShell ici).

Usage : python3 -I outils/controle.py build/OptimiseurPC.ps1

1. syntaxe PowerShell (tree-sitter) : script complet, code commun, codes de tâches ;
2. syntaxe C# de toutes les here-strings $CodeCSharp*, et constructions postérieures à C# 5 ;
3. XAML bien formé, noms en double, ressources ;
4. contrôles utilisés dans le code mais absents du XAML, boutons sans gestionnaire ;
5. constructions propres à PowerShell 7 ;
6. fonctions appelées sans définition (heuristique, avertissement) ;
7. apostrophes typographiques dans les chaînes à guillemets simples ;
8. here-strings imbriquées dans le code commun.
"""
import re
import sys
from lxml import etree
import tree_sitter_powershell as tsps
import tree_sitter_c_sharp as tscs
from tree_sitter import Language, Parser

chemin = sys.argv[1]
src = open(chemin, encoding="utf-8").read()
ok = True


def neutraliser(code):
    """Écarte deux faux positifs connus de la grammaire tree-sitter (constructions valides en PS 5.1)."""
    code = re.sub(r"\b(\d+)(KB|MB|GB)\b", lambda m: "(" + m.group(1) + "*1024)", code)
    code = code.replace("Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml",
                        "Add-Type -AssemblyName @('PresentationFramework','PresentationCore','WindowsBase','System.Xaml')")
    return code


def here_string(nom):
    m = re.search(r"^\$" + nom + r" = @'\n(.*?)\n'@", src, re.S | re.M)
    return m.group(1) if m else None


def erreurs_ts(langage, code, etiquette, silencieux=False):
    parser = Parser(Language(langage))
    donnees = code.encode("utf-8")
    arbre = parser.parse(donnees)
    pbs = []

    def visite(n):
        if n.type == "ERROR" or n.is_missing:
            pbs.append((n.start_point[0] + 1, n.type, donnees[n.start_byte:n.end_byte][:90].decode("utf-8", "replace")))
        for c in n.children:
            visite(c)

    visite(arbre.root_node)
    if pbs or not silencieux:
        print(f"[{etiquette}] erreurs de syntaxe : {len(pbs)}")
    for q in pbs[:20]:
        print("   ligne", q[0], q[1], repr(q[2]))
    return len(pbs) == 0


# 1. Syntaxe PowerShell
ok &= erreurs_ts(tsps.language(), neutraliser(src), "PowerShell - script complet")
commun = here_string("CodeCommun")
if commun is None:
    print("[PowerShell] here-string $CodeCommun introuvable"); ok = False; commun = ""
else:
    ok &= erreurs_ts(tsps.language(), neutraliser(commun), "PowerShell - code commun (tâches)")
m = re.search(r"\$code = @'\n(.*?)\n'@", src, re.S)
if m:
    ok &= erreurs_ts(tsps.language(), neutraliser(m.group(1)), "PowerShell - optimisation rapide")
codes = re.findall(r"-Code '((?:[^']|'')+)'", src)
mauvais = 0
for code in codes:
    if not erreurs_ts(tsps.language(), neutraliser(code.replace("''", "'")), "PowerShell - tâche : " + code[:50], silencieux=True):
        mauvais += 1
print(f"[PowerShell - codes de tâches] {len(codes)} contrôlés, en erreur : {mauvais}")
ok &= mauvais == 0

# 2. C#
blocs_cs = re.findall(r"^\$(CodeCSharp\w*) = @'\n(.*?)\n'@", src, re.S | re.M)
if not blocs_cs:
    print("[C#] aucune here-string $CodeCSharp* trouvée"); ok = False
for nom, cs in blocs_cs:
    ok &= erreurs_ts(tscs.language(), cs, "C# - $" + nom)
    for motif, libelle in [(r"\$\"", "chaîne interpolée"), (r"\bnameof\b", "nameof"), (r"=>", "expression =>"),
                           (r"\bout var\b", "out var"), (r"\?\.", "opérateur ?."), (r"\?\?", "opérateur ??"),
                           (r"\bis not\b", "is not"), (r"\bswitch\s*\{", "expression switch")]:
        if re.search(motif, cs):
            print(f"   C# - ${nom} : construction postérieure à C# 5 : {libelle}"); ok = False

# 3. XAML
xaml = here_string("Xaml")
noms = []
try:
    racine = etree.fromstring(xaml.encode("utf-8"))
    print("[XAML] bien formé")
    NSX = "{http://schemas.microsoft.com/winfx/2006/xaml}"
    noms = [e.get(NSX + "Name") for e in racine.iter() if isinstance(e.tag, str) and e.get(NSX + "Name")]
    cles = {e.get(NSX + "Key") for e in racine.iter() if isinstance(e.tag, str) and e.get(NSX + "Key")}
    doublons = {n for n in noms if noms.count(n) > 1}
    print(f"[XAML] {len(noms)} contrôles nommés, doublons : {doublons or 'aucun'}")
    ok &= not doublons
    for ref in sorted(set(re.findall(r"(?:Static|Dynamic)Resource (\w+)\}", xaml))):
        if ref not in cles:
            print("   ressource introuvable :", ref); ok = False
    # Une StaticResource doit être définie AVANT son premier usage dans le document
    for ref in sorted(set(re.findall(r"StaticResource (\w+)\}", xaml))):
        m_def = re.search(r'x:Key="' + re.escape(ref) + '"', xaml)
        m_use = re.search(r"StaticResource " + re.escape(ref) + r"\}", xaml)
        if m_def and m_use and m_use.start() < m_def.start():
            print("   ressource utilisée avant sa définition :", ref); ok = False
    # Ressources appelées depuis le code PowerShell (FindResource / TryFindResource / Resources['…'])
    for ref in sorted(set(re.findall(r"(?:Try)?FindResource\(\s*'(\w+)'\s*\)", src))):
        if ref not in cles:
            print("   ressource introuvable (code) :", ref); ok = False
    for e in racine.iter():
        if isinstance(e.tag, str) and e.get("Name") and not e.get(NSX + "Name"):
            print("   attribut Name sans préfixe x: sur", e.tag.split('}')[-1], e.get("Name"), "(utiliser x:Name)"); ok = False
except Exception as ex:  # noqa
    print("[XAML] MAL FORMÉ :", ex); ok = False

# 4. Contrôles utilisés dans le code
utilises = set(re.findall(r"\$(?:script:)?UI\.(\w+)", src)) - {"ContainsKey", "Keys", "Values", "Count"}
manquants = utilises - set(noms)
print(f"[Contrôles] utilisés dans le code : {len(utilises)}, absents du XAML : {sorted(manquants) or 'aucun'}")
ok &= not manquants
boutons = {n for n in noms if n.startswith("Btn")}
sans_action = {b for b in boutons if not re.search(r"\$(?:script:)?UI\." + b + r"\.Add_Click", src)}
print(f"[Boutons] {len(boutons)} boutons, sans gestionnaire : {sorted(sans_action) or 'aucun'}")
ok &= not sans_action

# 5. Constructions propres à PowerShell 7 (interdites en 5.1)
code_ps = re.sub(r"@'\n.*?\n'@", "", src, flags=re.S)  # hors here-strings
code_ps += "\n" + commun
pb7 = []
for motif, nom in [(r"\?\?", "opérateur ??"), (r"\s&&\s", "&&"), (r"\s\|\|\s", "||"),
                   (r"-Parallel\b", "ForEach -Parallel"), (r"\$\w+\s\?\s[^:\n]+\s:\s", "ternaire"),
                   (r"-AsHashtable", "ConvertFrom-Json -AsHashtable"), (r"AutomaticDelayedStart", "Set-Service AutomaticDelayedStart"),
                   (r"\?\.\w", "opérateur ?."), (r"Get-Error\b", "Get-Error"), (r"-SkipCertificateCheck", "-SkipCertificateCheck"),
                   (r"Join-String\b", "Join-String"), (r"-Depth\s+\d+\s*\|\s*ConvertFrom-Json|ConvertFrom-Json\s+-Depth", "ConvertFrom-Json -Depth")]:
    if re.search(motif, code_ps):
        pb7.append(nom)
print(f"[PS 5.1] constructions PS 7 détectées : {pb7 or 'aucune'}")
ok &= not pb7

# 6. Fonctions appelées mais non définies (heuristique : avertissement seulement)
definies = set(re.findall(r"^\s*function ([\w-]+)", src, re.M))
appelees = set(re.findall(r"(?<![\w.:\[-])((?:Get|Set|Update|Invoke|Start|Stop|Complete|Receive|Show|Confirm|Write|Format|Test|Remove|Clear|Measure|New|Add|Read|Save|Disable|Enable|Restore|Initialize|Find|Export|Import|Register|Open|Copy|Select|Search|Convert|Compare|Resolve|Backup|Watch|Reset|Repair|Close|Exit|Enter|Send|Split|Join|Out|Wait)-[A-Z]\w*)", code_ps))
natives = set("""Get-Process Get-Service Get-CimInstance Get-CimClass Get-WmiObject Get-ChildItem Get-Item Get-ItemProperty Get-ItemPropertyValue
Get-Content Get-Date Get-Command Get-Volume Get-Partition Get-Disk Get-PhysicalDisk Get-StorageReliabilityCounter Get-AppxPackage
Get-AppxProvisionedPackage Get-ComputerRestorePoint Get-WinEvent Get-Counter Get-NetAdapter Get-MMAgent Get-Tpm Get-Member Get-Random
Get-Variable Get-PSDrive Get-FileHash Get-Acl Get-ScheduledTask Get-WindowsOptionalFeature Get-Culture Get-UICulture Get-Host Get-Unique
Get-Location Get-PnpDevice Get-NetConnectionProfile Get-DnsClientServerAddress Get-ExecutionPolicy Get-Job Get-EventLog Get-HotFix
Set-ItemProperty Set-Content Set-StrictMode Set-Service Set-Variable Set-Location Set-CimInstance Set-Clipboard
Start-Process Start-Service Start-Sleep Start-Job Stop-Process Stop-Service Stop-Job Remove-Item Remove-ItemProperty Remove-AppxPackage
Remove-Variable Remove-Job Clear-RecycleBin Clear-DnsClientCache Clear-Content Clear-Variable New-Object New-Item New-ItemProperty
New-TimeSpan New-CimInstance Add-Type Add-Content Add-Member Test-Path Test-Connection Test-NetConnection Write-Host Write-Verbose
Write-Output Write-Error Write-Warning Write-Debug Restore-Computer Invoke-Expression Invoke-CimMethod Invoke-Command Invoke-WmiMethod
Invoke-WebRequest Invoke-Item Enable-ComputerRestore Enable-MMAgent Disable-MMAgent Disable-WindowsOptionalFeature Enable-WindowsOptionalFeature
Confirm-SecureBootUEFI Measure-Object Measure-Command Select-Object Select-String Select-Xml Export-Csv Import-Csv Export-Clixml Import-Clixml
ConvertTo-Json ConvertFrom-Json ConvertTo-Csv ConvertFrom-Csv ConvertTo-Html Convert-Path Compare-Object Resolve-Path Split-Path Join-Path
Out-Null Out-File Out-String Out-Default Copy-Item Register-CimIndicationEvent Register-ObjectEvent Register-WmiEvent Wait-Process Wait-Job
Wait-Event Receive-Job Format-List Format-Table Optimize-Volume Checkpoint-Computer Rename-Item Move-Item Sort-Object Group-Object
Where-Object ForEach-Object Tee-Object Unregister-Event Get-Event Remove-Event Import-Module Get-Module Repair-Volume Get-NetIPConfiguration
Get-NetAdapterAdvancedProperty Get-NetAdapterPowerManagement New-CimSession New-CimSessionOption Remove-CimSession Set-NetAdapterAdvancedProperty Get-NetRoute Get-NetIPAddress Get-NetIPInterface Get-PnpDeviceProperty Get-Printer Get-SmbShare Get-TimeZone Get-LocalUser Get-BitLockerVolume""".split())
inconnues = sorted(appelees - definies - natives)
print(f"[Fonctions] appelées sans définition dans le script (à vérifier une par une) : {inconnues or 'aucune'}")

# 7. Apostrophes typographiques dans les chaînes à guillemets simples
SQ = "'\u2018\u2019\u201a\u201b"
DQ = '"\u201c\u201d\u201e'


def scan(text):
    i = 0; n = len(text); hits = []

    def ln(k):
        return text.count("\n", 0, k) + 1

    while i < n:
        c = text[i]
        if c == "#":
            j = text.find("\n", i); i = n if j < 0 else j; continue
        if text.startswith("<#", i):
            j = text.find("#>", i); i = n if j < 0 else j + 2; continue
        if c == "@" and i + 1 < n and (text[i + 1] in SQ or text[i + 1] in DQ) and text[i + 2:i + 3] == "\n":
            isq = text[i + 1] in SQ
            j = i + 3
            while True:
                k = text.find("\n", j)
                if k < 0:
                    i = n; break
                if k + 2 < n and ((text[k + 1] in SQ) if isq else (text[k + 1] in DQ)) and text[k + 2] == "@":
                    i = k + 3; break
                j = k + 1
            continue
        if c in SQ:
            start = i; j = i + 1
            while j < n:
                if text[j] in SQ:
                    if j + 1 < n and text[j + 1] in SQ:
                        j += 2; continue
                    break
                j += 1
            if j < n and text[j] != "'":
                hits.append((ln(j), "chaîne fermée par U+%04X" % ord(text[j]), text[start:j + 1][:70]))
            if text[start] != "'":
                hits.append((ln(start), "chaîne ouverte par U+%04X" % ord(text[start]), text[start:j + 1][:70]))
            i = j + 1; continue
        if c in DQ:
            j = i + 1
            while j < n:
                if text[j] == "`":
                    j += 2; continue
                if text[j] in DQ:
                    if j + 1 < n and text[j + 1] in DQ:
                        j += 2; continue
                    break
                j += 1
            i = j + 1; continue
        i += 1
    return hits


for etiquette, texte, decalage in [("script principal", src, 0), ("code commun", commun, src.count("\n", 0, src.find("$CodeCommun = @'\n")) + 1)]:
    hits = scan(texte)
    print(f"[Apostrophes] {etiquette} : {len(hits)} anomalie(s)")
    for h in hits[:20]:
        print("   ligne", h[0] + decalage, ":", h[1], "|", repr(h[2]))
    ok &= not hits

# 8. Here-strings imbriquées dans le code commun (elles termineraient la here-string englobante)
imbriquees = [i + 1 for i, l in enumerate(commun.split("\n")) if l.startswith("'@") or re.search(r"@'\s*$", l)]
print(f"[Code commun] here-strings à guillemets simples imbriquées : {imbriquees or 'aucune'}")
ok &= not imbriquees

print("\nRÉSULTAT :", "OK" if ok else "PROBLÈMES À CORRIGER")
sys.exit(0 if ok else 1)
