# =====================================================================================================
# Module autotest : code commun (interface et tâches de fond ; aucun accès à l'interface ici).
# LECTURE SEULE : aucune fonction de ce fichier n'écrit ailleurs que dans le fichier de rapport de l'autotest
# (C:\ProgramData\OptimiseurPC\autotest). Les fonctions testées ont été relues une à une (voir NOTES.md).
# Exécution : chaque test tourne dans un espace d'exécution PowerShell séparé, chargé avec le code commun comme
# une tâche de fond de l'application, et attendu au plus « Delai » secondes. Un test bloqué (requête WMI, pilote,
# réseau) est abandonné ; les suivants continuent dans un nouvel espace.
# Convention des blocs de test : param($AutoR, $AutoC) ; $AutoR = résultat (Statut, Lignes, Exception),
# $AutoC = contexte (données simples lues dans l'interface). Aucune variable d'un bloc ne doit s'appeler $autor ni
# $autoc (PowerShell ne distingue pas la casse : elle écraserait le résultat ou le contexte).
# =====================================================================================================

# ---------- Résultat d'un test ----------
function New-AutoResultat {
    $res = [hashtable]::Synchronized(@{})
    $res.Statut = ''
    $res.Lignes = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
    $res.Exception = ''
    return $res
}

# Rang d'un statut : seul un statut plus grave remplace le statut courant
function Get-AutoRangStatut {
    param([string]$Statut)
    switch ($Statut) {
        'OK' { return 1 }
        'Non applicable' { return 2 }
        'Avertissement' { return 3 }
        'Échec' { return 4 }
    }
    return 0
}

function Set-AutoStatut {
    param($Resultat, [string]$Statut)
    if ($null -eq $Resultat) { return }
    if ((Get-AutoRangStatut $Statut) -gt (Get-AutoRangStatut ([string]$Resultat.Statut))) { $Resultat.Statut = $Statut }
}

function Add-AutoLigne {
    param($Resultat, [string]$Texte)
    if ($null -eq $Resultat) { return }
    [void]$Resultat.Lignes.Add($Texte)
}

# ---------- Mise en forme ----------
function Format-AutoDuree {
    param([double]$Ms)
    if ($Ms -lt 1000) { return ('{0:N0} ms' -f $Ms) }
    if ($Ms -lt 60000) { return ('{0:N1} s' -f ($Ms / 1000)) }
    return ('{0} min {1:00} s' -f [math]::Floor($Ms / 60000), [math]::Floor(($Ms % 60000) / 1000))
}

function Format-AutoValeur {
    param($Valeur)
    if ($null -eq $Valeur) { return 'non lu' }
    if ($Valeur -is [bool]) { if ($Valeur) { return 'oui' } else { return 'non' } }
    if ($Valeur -is [datetime]) { return $Valeur.ToString('dd/MM/yyyy HH:mm') }
    if (($Valeur -is [double]) -or ($Valeur -is [single])) {
        if ([double]::IsNaN([double]$Valeur)) { return 'n.d.' }
        return ([double]$Valeur).ToString('0.##')
    }
    if ($Valeur -is [System.Collections.IDictionary]) { return ('{ ' + (Format-AutoTable $Valeur) + ' }') }
    if (($Valeur -is [Array]) -or ($Valeur -is [System.Collections.IList])) {
        $elements = @($Valeur)
        $texte = (@($elements | Select-Object -First 12 | ForEach-Object { Format-AutoValeur $_ }) -join ', ')
        if ($elements.Count -gt 12) { $texte += (' ... ({0} éléments)' -f $elements.Count) }
        return ('[' + $texte + ']')
    }
    return [string]$Valeur
}

# « clé = valeur ; ... » d'une table de hachage (toutes les clés triées, ou la liste donnée)
function Format-AutoTable {
    param($Table, [string[]]$Cles)
    if ($null -eq $Table) { return '(aucune donnée)' }
    $noms = $Cles
    if (-not $noms) { $noms = @($Table.Keys | ForEach-Object { [string]$_ } | Sort-Object) }
    return ((@($noms | ForEach-Object { '{0} = {1}' -f $_, (Format-AutoValeur $Table[$_]) })) -join ' ; ')
}

function Format-AutoMo {
    param($Mo)
    if ($null -eq $Mo) { return 'non lu' }
    return (Format-Taille ([double]$Mo * 1MB))
}

# Masque le nom des comptes Windows : chemins \Users\<nom> et noms isolés (3 caractères au moins)
function Protect-AutoTexte {
    param([string]$Texte, [string[]]$Masques)
    if (-not $Texte) { return $Texte }
    $t = $Texte -replace '(?i)\\Users\\[^\\\r\n"'';,()|<>]+', '\Users\<profil>'
    foreach ($m in @($Masques)) {
        if ($m -and ($m.Length -ge 3)) { $t = [regex]::Replace($t, ('(?i)(?<![\w])' + [regex]::Escape($m) + '(?![\w])'), '<compte>') }
    }
    return $t
}

# Ligne ajoutée au fichier de rapport en cours (utile si l'application se ferme pendant l'autotest)
function Add-AutoTrace {
    param($Contexte, [string]$Texte)
    if ((-not $Contexte) -or (-not $Contexte.FichierRapport)) { return }
    try {
        $t = Protect-AutoTexte -Texte $Texte -Masques @($Contexte.Masques)
        [IO.File]::AppendAllText([string]$Contexte.FichierRapport, ($t + [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($true)))
    } catch { }
}

# Position d'une erreur : fichier du script, ou ligne du code commun convertie en ligne d'OptimiseurPC.ps1
function Get-AutoTexteLigne {
    param([string]$Script, [int]$Ligne, $Repere)
    if ($Ligne -le 0) { return 'Ligne : inconnue' }
    if ($Script) { return ('Ligne : {0} du fichier {1}' -f $Ligne, (Split-Path -Path $Script -Leaf)) }
    if ($Repere -and ([int]$Repere.DebutCommun -gt 0) -and ($Ligne -le [int]$Repere.NbLignesCommun)) {
        return ('Ligne : {0} du code commun, soit la ligne {1} d''OptimiseurPC.ps1' -f $Ligne, ([int]$Repere.DebutCommun + $Ligne))
    }
    return ('Ligne : {0} (code créé dynamiquement)' -f $Ligne)
}

# Description complète d'une erreur : type, message, causes, commande, ligne, position, pile d'appels
function Format-AutoErreur {
    param($Erreur, $Repere, [switch]$Court)
    $l = New-Object System.Collections.Generic.List[string]
    try {
        $enreg = $Erreur
        $ex = $null
        if ($enreg -is [System.Exception]) { $ex = $enreg; $enreg = $null } else { $ex = $enreg.Exception }
        if ($ex) {
            $l.Add(('Exception : {0} : {1}' -f $ex.GetType().FullName, $ex.Message))
            $interne = $ex.InnerException
            $n = 0
            while ($interne -and ($n -lt 4)) {
                $l.Add(('  cause : {0} : {1}' -f $interne.GetType().FullName, $interne.Message))
                $interne = $interne.InnerException
                $n++
            }
        } elseif ($enreg) { $l.Add('Erreur : ' + [string]$enreg) }
        if ($enreg) {
            if ((-not $Court) -and $enreg.FullyQualifiedErrorId) { $l.Add('Identifiant : ' + [string]$enreg.FullyQualifiedErrorId) }
            $ii = $enreg.InvocationInfo
            if ($ii) {
                $commande = ''
                if ($ii.MyCommand) { $commande = [string]$ii.MyCommand.Name }
                if ($commande) { $l.Add('Commande : ' + $commande) }
                $l.Add((Get-AutoTexteLigne -Script ([string]$ii.ScriptName) -Ligne ([int]$ii.ScriptLineNumber) -Repere $Repere))
                if ($ii.PositionMessage) {
                    $pos = @(([string]$ii.PositionMessage) -split "`r?`n" | Where-Object { $_.Trim() })
                    if ($Court) { $pos = @($pos | Select-Object -First 2) }
                    foreach ($p in $pos) { $l.Add('  ' + $p.TrimEnd()) }
                }
            }
            if ((-not $Court) -and $enreg.ScriptStackTrace) {
                $l.Add('Pile d''appels :')
                foreach ($p in @(([string]$enreg.ScriptStackTrace) -split "`r?`n" | Select-Object -First 8)) { $l.Add('  ' + $p) }
            }
        }
    } catch { $l.Add('Erreur non détaillée : ' + [string]$Erreur) }
    return ($l -join "`n")
}

# Détail d'un échec de requête web : état, code HTTP, en-têtes utiles, début du contenu renvoyé (page HTML d'un pare-feu...)
function Get-AutoDetailWeb {
    param($Erreur)
    $l = New-Object System.Collections.Generic.List[string]
    $ex = $Erreur.Exception
    $l.Add(('Erreur : {0} : {1}' -f $ex.GetType().FullName, $ex.Message))
    while ($ex -and (-not ($ex -is [System.Net.WebException])) -and $ex.InnerException) { $ex = $ex.InnerException }
    if ($ex -is [System.Net.WebException]) {
        $l.Add('État de la requête (WebExceptionStatus) : ' + [string]$ex.Status)
        $reponse = $ex.Response
        if ($reponse) {
            try { $l.Add(('Réponse HTTP : {0} ({1})' -f [int]$reponse.StatusCode, [string]$reponse.StatusDescription)) } catch { }
            try {
                foreach ($nomEntete in @('Server', 'Content-Type', 'CF-RAY', 'Retry-After')) {
                    $valeur = $reponse.Headers[$nomEntete]
                    if ($valeur) { $l.Add(('  en-tête {0} : {1}' -f $nomEntete, $valeur)) }
                }
            } catch { }
            try {
                $lecteur = New-Object IO.StreamReader($reponse.GetResponseStream())
                $corps = $lecteur.ReadToEnd()
                $lecteur.Dispose()
                $corps = ($corps -replace '\s+', ' ').Trim()
                if ($corps.Length -gt 300) { $corps = $corps.Substring(0, 300) + ' ...' }
                if ($corps) { $l.Add('  début du contenu renvoyé : ' + $corps) }
            } catch { }
        }
    }
    return @($l)
}

# TLS 1.2 ajouté si .NET s'en tient à d'anciens protocoles (même règle que Find-RalPages et le lanceur)
function Set-AutoTls {
    try {
        $p = [Net.ServicePointManager]::SecurityProtocol
        if (([int]$p -ne 0) -and (([int]$p -band 3072) -eq 0)) { [Net.ServicePointManager]::SecurityProtocol = $p -bor [Net.SecurityProtocolType]::Tls12 }
    } catch { }
}

# Contenu texte d'une réponse Invoke-WebRequest (chaîne ou octets)
function Get-AutoTexteReponse {
    param($Reponse)
    $contenu = $Reponse.Content
    if ($contenu -is [byte[]]) { return [Text.Encoding]::UTF8.GetString($contenu) }
    return [string]$contenu
}

# Résultat final d'un test (données simples, transmissibles par $Sync) ; noms de comptes masqués
function Complete-AutoResultat {
    param($Resultat, [string]$Module, [string]$Nom, [double]$DureeMs, [string]$Phase, [string[]]$Masques)
    $statut = [string]$Resultat.Statut
    if (-not $statut) { $statut = 'OK' }
    $parties = New-Object System.Collections.Generic.List[string]
    if ($Resultat.Exception) { $parties.Add([string]$Resultat.Exception) }
    foreach ($ligne in @($Resultat.Lignes.ToArray())) { $parties.Add([string]$ligne) }
    $detail = Protect-AutoTexte -Texte ($parties -join "`n") -Masques $Masques
    $resume = ''
    foreach ($ligne in ([string]$detail -split "`n")) { if ($ligne.Trim()) { $resume = $ligne.Trim(); break } }
    if ($resume.Length -gt 240) { $resume = $resume.Substring(0, 237) + '...' }
    return @{ Module = $Module; Nom = $Nom; Statut = $statut; DureeMs = $DureeMs; Resume = $resume; Detail = [string]$detail; Phase = $Phase }
}

# Texte d'un résultat dans le rapport : statut, nom, durée, puis le détail en retrait
function Format-AutoResultatTexte {
    param($Enregistrement, [switch]$AvecModule)
    $sb = New-Object System.Text.StringBuilder
    $nom = [string]$Enregistrement.Nom
    if ($AvecModule) { $nom = [string]$Enregistrement.Module + ' / ' + $nom }
    [void]$sb.Append(('[{0}] {1} ({2})' -f $Enregistrement.Statut, $nom, (Format-AutoDuree ([double]$Enregistrement.DureeMs))))
    foreach ($ligne in ([string]$Enregistrement.Detail -split "`n")) {
        if ($ligne.Trim()) { [void]$sb.Append([Environment]::NewLine + '    ' + $ligne.TrimEnd()) }
    }
    return $sb.ToString()
}

# ---------- Outils des tests ----------
# Fonction absente (module modifié depuis l'écriture de l'autotest) : erreur claire
function Test-AutoFonction {
    param([string[]]$Noms)
    foreach ($n in $Noms) {
        if (-not (Get-Command -Name $n -CommandType Function -ErrorAction SilentlyContinue)) { throw ('Fonction absente de cette version de l''application : ' + $n) }
    }
}

# Fonctions déclarées en début de ligne dans un texte de code
function Get-AutoFonctionsCommun {
    param([string]$Code)
    $noms = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($Code, '(?m)^function\s+([A-Za-z][\w-]*)')) { $noms.Add($m.Groups[1].Value) }
    return @($noms)
}

# Types C# déclarés dans les here-strings $CodeCSharp* du script, par module (repérés par les commentaires de l'assembleur)
function Get-AutoTypesAttendus {
    param([string]$CheminScript)
    $res = @{}
    if ((-not $CheminScript) -or (-not (Test-Path -LiteralPath $CheminScript))) { return $res }
    $module = 'base'
    $moduleBloc = 'base'
    $dedans = $false
    foreach ($ligne in [IO.File]::ReadLines($CheminScript)) {
        if (-not $dedans) {
            $m = [regex]::Match($ligne, '^# ===== module (\w+) : d.finitions C#')
            if ($m.Success) { $module = $m.Groups[1].Value; continue }
            $m = [regex]::Match($ligne, '^\$(CodeCSharp\w*) = @''\s*$')
            if ($m.Success) {
                $dedans = $true
                if ($m.Groups[1].Value -eq 'CodeCSharp') { $moduleBloc = 'base' } else { $moduleBloc = $module }
            }
            continue
        }
        if ($ligne.StartsWith("'@")) { $dedans = $false; continue }
        $m = [regex]::Match($ligne, '^\s*public\s+(?:(?:static|sealed|abstract|partial)\s+)*(?:class|struct|enum|interface)\s+(\w+)')
        if ($m.Success) {
            if (-not $res.ContainsKey($moduleBloc)) { $res[$moduleBloc] = New-Object System.Collections.ArrayList }
            if (-not $res[$moduleBloc].Contains($m.Groups[1].Value)) { [void]$res[$moduleBloc].Add($m.Groups[1].Value) }
        }
    }
    return $res
}

# Types de l'espace de noms OptimiseurPC chargés dans le processus (assemblages compilés en mémoire par Add-Type)
function Get-AutoTypesCharges {
    $noms = New-Object System.Collections.Generic.List[string]
    foreach ($assemblage in [AppDomain]::CurrentDomain.GetAssemblies()) {
        try {
            if ($assemblage.IsDynamic -or $assemblage.GlobalAssemblyCache) { continue }
            foreach ($t in $assemblage.GetExportedTypes()) { if ($t.Namespace -eq 'OptimiseurPC') { $noms.Add($t.Name) } }
        } catch { }
    }
    return @($noms | Sort-Object -Unique)
}

function Test-AutoTypesModule {
    param($Resultat, $Contexte, [string]$Module)
    $attendus = $Contexte.Memo['TypesAttendus']
    if (-not $attendus) {
        $attendus = Get-AutoTypesAttendus -CheminScript ([string]$Contexte.CheminScript)
        $Contexte.Memo['TypesAttendus'] = $attendus
    }
    if ($attendus.Count -eq 0) {
        Set-AutoStatut $Resultat 'Avertissement'
        Add-AutoLigne $Resultat 'Script illisible ou sans code C# : liste des types attendus inconnue.'
        return
    }
    $noms = @()
    if ($attendus.ContainsKey($Module)) { $noms = @($attendus[$Module]) }
    if ($noms.Count -eq 0) {
        Set-AutoStatut $Resultat 'Non applicable'
        Add-AutoLigne $Resultat 'Aucun type C# déclaré par ce module.'
        return
    }
    $presents = New-Object System.Collections.Generic.List[string]
    $absents = New-Object System.Collections.Generic.List[string]
    # Simple recherche du type par son nom : rien n'est instancié, aucun constructeur n'est exécuté
    foreach ($n in $noms) { if (('OptimiseurPC.' + $n) -as [type]) { $presents.Add($n) } else { $absents.Add($n) } }
    Add-AutoLigne $Resultat ('Types déclarés : {0} ; présents : {1}' -f $noms.Count, (($presents | ForEach-Object { $_ }) -join ', '))
    if ($absents.Count -gt 0) {
        Set-AutoStatut $Resultat 'Échec'
        Add-AutoLigne $Resultat ('Types ABSENTS (compilation du module en échec : voir « Compilation des composants C# ») : ' + ($absents -join ', '))
    }
}

# Une source de détection des jeux : nombre, échantillon, contrôles de forme
function Test-AutoSourceJeux {
    param($Resultat, [string]$Fonction)
    Test-AutoFonction @($Fonction)
    $jeux = @(& $Fonction)
    Add-AutoLigne $Resultat ('{0} jeu(x) trouvé(s).' -f $jeux.Count)
    foreach ($j in @($jeux | Select-Object -First 15)) {
        $maj = ''
        if ($j.MajEnAttente -eq $true) { $maj = ', mise à jour en attente' }
        Add-AutoLigne $Resultat ('  {0} ({1}, lecteur « {2} »{3})' -f $j.Nom, $j.Plateforme, $j.Lecteur, $maj)
    }
    if ($jeux.Count -gt 15) { Add-AutoLigne $Resultat ('  ... et {0} autre(s).' -f ($jeux.Count - 15)) }
    $sansNom = @($jeux | Where-Object { (-not $_) -or (-not $_.Nom) })
    if ($sansNom.Count -gt 0) { Set-AutoStatut $Resultat 'Avertissement'; Add-AutoLigne $Resultat ('{0} entrée(s) sans nom.' -f $sansNom.Count) }
    $sansCles = @($jeux | Where-Object { $_ -and (-not ($_ -is [System.Collections.IDictionary])) })
    if ($sansCles.Count -gt 0) { Set-AutoStatut $Resultat 'Avertissement'; Add-AutoLigne $Resultat ('{0} entrée(s) qui ne sont pas des tables de hachage (format attendu par les autres modules).' -f $sansCles.Count) }
}

# ---------- Liste des tests exécutés en tâche de fond ----------
function Add-AutoTest {
    param($Liste, [string]$Id, [string]$Module, [string]$Nom, [int]$Delai, [bool]$Internet, [scriptblock]$Bloc)
    [void]$Liste.Add(@{ Id = $Id; Module = $Module; Nom = $Nom; Delai = $Delai; Internet = $Internet; Bloc = $Bloc })
}

function Get-AutoTests {
    $liste = New-Object System.Collections.ArrayList

    # ===================== Environnement =====================
    Add-AutoTest $liste 'K1' 'Environnement' 'Code commun chargé dans un espace de tâche' 30 $false {
        param($AutoR, $AutoC)
        $chargement = $AutoC.Memo['ChargementCommun']
        if ($chargement) { Add-AutoLigne $AutoR ('Chargement du code commun, comme pour une tâche de fond de l''application : {0}' -f (Format-AutoDuree ([double]$chargement.DureeMs))) }
        $noms = @(Get-AutoFonctionsCommun -Code ([string]$AutoC.CodeCommun))
        $uniques = @($noms | Sort-Object -Unique)
        $absentes = @($uniques | Where-Object { -not (Get-Command -Name $_ -CommandType Function -ErrorAction SilentlyContinue) })
        Add-AutoLigne $AutoR ('{0} fonction(s) déclarée(s) dans le code commun ; absentes après chargement : {1}' -f $uniques.Count, $absentes.Count)
        if ($absentes.Count -gt 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Absentes : ' + (@($absentes | Select-Object -First 40) -join ', ')) }
        $doublons = @($noms | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
        if ($doublons.Count -gt 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Fonctions définies deux fois dans le code commun (la dernière l''emporte) : ' + ($doublons -join ', ')) }
        if ($chargement -and $chargement.Avertissements) {
            Set-AutoStatut $AutoR 'Avertissement'
            foreach ($a in @($chargement.Avertissements)) { Add-AutoLigne $AutoR ('Erreur au chargement : ' + $a) }
        }
    }

    Add-AutoTest $liste 'E1' 'Environnement' 'Windows PowerShell' 20 $false {
        param($AutoR, $AutoC)
        $v = $PSVersionTable.PSVersion
        Add-AutoLigne $AutoR ('Version {0} ; édition {1} ; CLR {2} ; build {3}' -f $v, $PSVersionTable.PSEdition, $PSVersionTable.CLRVersion, $PSVersionTable.BuildVersion)
        $mode = [string]$ExecutionContext.SessionState.LanguageMode
        Add-AutoLigne $AutoR ('Mode de langage : ' + $mode)
        if (($v.Major -ne 5) -or ($v.Minor -ne 1)) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Windows PowerShell 5.1 attendu.' }
        if ($mode -ne 'FullLanguage') { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Mode de langage restreint (stratégie de sécurité ?) : l''application ne peut pas fonctionner normalement.' }
    }

    Add-AutoTest $liste 'E2' 'Environnement' 'Droits, processus et compte' 20 $false {
        param($AutoR, $AutoC)
        $identite = [Security.Principal.WindowsIdentity]::GetCurrent()
        $admin = (New-Object Security.Principal.WindowsPrincipal $identite).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $proc = [Diagnostics.Process]::GetCurrentProcess()
        Add-AutoLigne $AutoR ('Administrateur : {0} ; processus 64 bits : {1} ; Windows 64 bits : {2}' -f (Format-AutoValeur $admin), (Format-AutoValeur ([Environment]::Is64BitProcess)), (Format-AutoValeur ([Environment]::Is64BitOperatingSystem)))
        Add-AutoLigne $AutoR ('Fil de l''interface en mode STA : {0}' -f (Format-AutoValeur ([bool]$AutoC.StaInterface)))
        Add-AutoLigne $AutoR ('Processus {0} démarré le {1:dd/MM/yyyy HH:mm:ss} ; mémoire utilisée : {2}' -f $proc.Id, $proc.StartTime, (Format-Taille ([double]$proc.WorkingSet64)))
        Add-AutoLigne $AutoR ('Session administrateur d''un autre compte : {0} ; PC géré (domaine ou MDM) : {1}' -f (Format-AutoValeur ([bool]$AutoC.AutreCompte)), (Format-AutoValeur ([bool]$AutoC.PcGere)))
        if (-not $admin) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Droits administrateur absents.' }
        if (-not [Environment]::Is64BitProcess) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Processus 32 bits : la relance en 64 bits n''a pas eu lieu.' }
        if (-not $AutoC.StaInterface) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Fil de l''interface hors du mode STA.' }
        if ($AutoC.AutreCompte) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Les lectures de HKEY_CURRENT_USER et de %LOCALAPPDATA% concernent le compte administrateur, pas celui de la session.' }
    }

    Add-AutoTest $liste 'E3' 'Environnement' 'Windows : version et édition' 40 $false {
        param($AutoR, $AutoC)
        $cv = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        $build = [string][Microsoft.Win32.Registry]::GetValue($cv, 'CurrentBuild', '')
        $ubr = [Microsoft.Win32.Registry]::GetValue($cv, 'UBR', $null)
        $affichee = [string][Microsoft.Win32.Registry]::GetValue($cv, 'DisplayVersion', '')
        $edition = [string][Microsoft.Win32.Registry]::GetValue($cv, 'EditionID', '')
        $produit = [string][Microsoft.Win32.Registry]::GetValue($cv, 'ProductName', '')
        $typeInstallation = [string][Microsoft.Win32.Registry]::GetValue($cv, 'InstallationType', '')
        Add-AutoLigne $AutoR ('Build {0}.{1} ; version {2} ; édition {3} ; ProductName (registre) « {4} » ; type {5}' -f $build, $ubr, $affichee, $edition, $produit, $typeInstallation)
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 20 -ErrorAction Stop
        Add-AutoLigne $AutoR ('Win32_OperatingSystem : {0} {1} ; langue {2} ; démarré le {3:dd/MM/yyyy HH:mm}' -f $os.Caption, $os.Version, $os.OSLanguage, $os.LastBootUpTime)
        $numero = 0
        if ([int]::TryParse($build, [ref]$numero) -and ($numero -lt 26100)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Build antérieur à 26100 (Windows 11 24H2) : mode Xbox et shaders précompilés indisponibles.' }
    }

    Add-AutoTest $liste 'E4' 'Environnement' '.NET Framework' 20 $false {
        param($AutoR, $AutoC)
        $release = [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full', 'Release', $null)
        $version = 'inconnue'
        if ($null -ne $release) {
            $num = [int]$release
            if ($num -ge 533320) { $version = '4.8.1 ou plus récent' }
            elseif ($num -ge 528040) { $version = '4.8' }
            elseif ($num -ge 461808) { $version = '4.7.2' }
            else { $version = 'antérieure à 4.7.2' }
        }
        Add-AutoLigne $AutoR ('Release = {0} : .NET Framework {1} ; CLR chargé : {2}' -f (Format-AutoValeur $release), $version, [Environment]::Version)
        if ($null -eq $release) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Valeur Release absente du registre.' }
    }

    Add-AutoTest $liste 'E5' 'Environnement' 'Langue et formats' 20 $false {
        param($AutoR, $AutoC)
        $culture = [Globalization.CultureInfo]::CurrentCulture
        Add-AutoLigne $AutoR ('Interface : culture {0}, langue d''affichage {1} ; tâche de fond : culture {2}, langue {3}' -f $AutoC.CultureInterface, $AutoC.LangueInterface, $culture.Name, [Globalization.CultureInfo]::CurrentUICulture.Name)
        Add-AutoLigne $AutoR ('Séparateur décimal « {0} » ; date courte {1}' -f $culture.NumberFormat.NumberDecimalSeparator, $culture.DateTimeFormat.ShortDatePattern)
        if ([string]$AutoC.CultureInterface -notmatch '^fr') { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Windows n''est pas réglé en français : les textes des commandes Windows peuvent différer de ceux attendus.' }
    }

    Add-AutoTest $liste 'E6' 'Environnement' 'Modèle de l''appareil' 60 $false {
        param($AutoR, $AutoC)
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -OperationTimeoutSec 20 -ErrorAction Stop
        Add-AutoLigne $AutoR ('Win32_ComputerSystem : fabricant « {0} », modèle « {1} », famille « {2} », référence « {3} » ; mémoire physique {4}' -f $cs.Manufacturer, $cs.Model, $cs.SystemFamily, $cs.SystemSKUNumber, (Format-Taille ([double]$cs.TotalPhysicalMemory)))
        try {
            $carteMere = @(Get-CimInstance -ClassName Win32_BaseBoard -OperationTimeoutSec 20 -ErrorAction Stop) | Select-Object -First 1
            Add-AutoLigne $AutoR ('Win32_BaseBoard : fabricant « {0} », produit « {1} », version « {2} »' -f $carteMere.Manufacturer, $carteMere.Product, $carteMere.Version)
        } catch { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Win32_BaseBoard illisible : ' + $_.Exception.Message) }
        try {
            $bios = @(Get-CimInstance -ClassName Win32_BIOS -OperationTimeoutSec 20 -ErrorAction Stop) | Select-Object -First 1
            Add-AutoLigne $AutoR ('Win32_BIOS : version « {0} », date {1}' -f $bios.SMBIOSBIOSVersion, (Format-AutoValeur $bios.ReleaseDate))
        } catch { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Win32_BIOS illisible : ' + $_.Exception.Message) }
        try {
            $cpu = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 20 -ErrorAction Stop) | Select-Object -First 1
            Add-AutoLigne $AutoR ('Processeur : {0} ({1} cœurs, {2} processeurs logiques)' -f (([string]$cpu.Name) -replace '\s+', ' ').Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
        } catch { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Win32_Processor illisible : ' + $_.Exception.Message) }
    }

    Add-AutoTest $liste 'E7' 'Environnement' 'Profil console' 10 $false {
        param($AutoR, $AutoC)
        Add-AutoLigne $AutoR ('Appareil vu par l''application : « {0} {1} » (famille « {2} »)' -f $AutoC.Fabricant, $AutoC.Modele, $AutoC.Famille)
        Add-AutoLigne $AutoR ('Console ROG Ally reconnue : {0} ; profil console actif : {1}' -f (Format-AutoValeur ([bool]$AutoC.EstConsole)), (Format-AutoValeur ([bool]$AutoC.ModeConsole)))
        $texte = [string]$AutoC.Modele + ' ' + [string]$AutoC.Famille
        if (($texte -match '(?i)RC73') -and (-not $AutoC.EstConsole)) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Modèle RC73 lu mais console non reconnue : défaut de Get-InfoAppareil.' }
        if ((-not $AutoC.EstConsole) -and (-not $AutoC.ModeConsole)) { Set-AutoStatut $AutoR 'Non applicable'; Add-AutoLigne $AutoR 'Appareil autre qu''une ROG Ally : contrôles propres à la console sans objet.' }
        if ($AutoC.EstConsole -and (-not $AutoC.ModeConsole)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Console reconnue mais profil console décoché à la main (onglet Console).' }
    }

    Add-AutoTest $liste 'E8' 'Environnement' 'Version et fichiers de l''application' 40 $false {
        param($AutoR, $AutoC)
        Add-AutoLigne $AutoR ('Version déclarée par le script : ' + $AutoC.AppVersion)
        $chemin = [string]$AutoC.CheminScript
        if ((-not $chemin) -or (-not (Test-Path -LiteralPath $chemin))) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Chemin du script inconnu : fichiers voisins non vérifiés.'; return }
        $fichier = New-Object IO.FileInfo $chemin
        # SHA-256 par .NET : Get-FileHash (fonction de module) peut manquer dans un espace créé par CreateDefault()
        $sha = [Security.Cryptography.SHA256]::Create()
        $flux = [IO.File]::Open($chemin, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try { $empreinte = ([BitConverter]::ToString($sha.ComputeHash($flux)) -replace '-', '').ToLowerInvariant() } finally { $flux.Dispose(); $sha.Dispose() }
        Add-AutoLigne $AutoR ('Script : {0} ({1} octets, modifié le {2:dd/MM/yyyy HH:mm}) ; SHA-256 {3}' -f $chemin, $fichier.Length, $fichier.LastWriteTime, $empreinte)
        $dossier = Split-Path -Path $chemin -Parent
        $manifeste = Join-Path $dossier 'version.json'
        if (Test-Path -LiteralPath $manifeste) {
            $json = $null
            foreach ($o in ((Get-Content -LiteralPath $manifeste -Raw -Encoding UTF8) | ConvertFrom-Json)) { $json = $o }
            Add-AutoLigne $AutoR ('version.json présent : version {0} du {1} ; lanceur {2}' -f $json.version, $json.date, $json.lanceur.version)
            if ([string]$json.version -ne [string]$AutoC.AppVersion) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('version.json annonce la version {0}, le script déclare {1}.' -f $json.version, $AutoC.AppVersion) }
            $entree = @($json.fichiers | Where-Object { [string]$_.nom -eq 'OptimiseurPC.ps1' }) | Select-Object -First 1
            if ($entree) {
                if ([string]$entree.sha256 -ieq $empreinte) { Add-AutoLigne $AutoR 'Empreinte du script conforme à version.json.' }
                else { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Empreinte du script différente de celle de version.json (script modifié à la main, ou version.json d''une autre version).' }
            }
        } else {
            Set-AutoStatut $AutoR 'Avertissement'
            Add-AutoLigne $AutoR 'version.json absent à côté du script (application installée sans le lanceur ?).'
        }
        $exe = Join-Path $dossier 'OptimiseurXboxAllyX.exe'
        if (Test-Path -LiteralPath $exe) {
            $infos = (Get-Item -LiteralPath $exe -ErrorAction Stop).VersionInfo
            Add-AutoLigne $AutoR ('OptimiseurXboxAllyX.exe présent : version de fichier {0} ; {1} octets' -f $infos.FileVersion, (New-Object IO.FileInfo $exe).Length)
        } else {
            Set-AutoStatut $AutoR 'Avertissement'
            Add-AutoLigne $AutoR 'OptimiseurXboxAllyX.exe absent à côté du script : pas de recherche de mise à jour au lancement.'
        }
        foreach ($nomFichier in @('Lancer_OptimiseurPC.bat', 'LISEZMOI.txt', 'jeux.json')) {
            Add-AutoLigne $AutoR ('{0} : {1}' -f $nomFichier, $(if (Test-Path -LiteralPath (Join-Path $dossier $nomFichier)) { 'présent' } else { 'absent' }))
        }
    }

    Add-AutoTest $liste 'E9' 'Environnement' 'Journal du lanceur (recherche de mise à jour)' 30 $false {
        param($AutoR, $AutoC)
        $candidats = New-Object System.Collections.Generic.List[string]
        if ($env:LOCALAPPDATA) { $candidats.Add((Join-Path $env:LOCALAPPDATA 'OptimiseurPC\lanceur.log')) }
        # Le lanceur tourne avec les droits de l'utilisateur : son journal peut être dans un autre profil que celui de l'administrateur
        foreach ($profil in @(Get-ChildItem -LiteralPath (Join-Path ($env:SystemDrive + '\') 'Users') -Directory -ErrorAction SilentlyContinue)) {
            $candidats.Add((Join-Path $profil.FullName 'AppData\Local\OptimiseurPC\lanceur.log'))
        }
        $trouves = @($candidats | Select-Object -Unique | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | ForEach-Object { Get-Item -LiteralPath $_ } | Sort-Object -Property LastWriteTime -Descending)
        if ($trouves.Count -eq 0) {
            Set-AutoStatut $AutoR 'Non applicable'
            Add-AutoLigne $AutoR 'Aucun journal du lanceur : application ouverte autrement que par OptimiseurXboxAllyX.exe (fichier .bat ?).'
            return
        }
        $journal = $trouves[0]
        Add-AutoLigne $AutoR ('Journal : {0} (modifié le {1:dd/MM/yyyy HH:mm})' -f $journal.FullName, $journal.LastWriteTime)
        $lignes = @(Get-Content -LiteralPath $journal.FullName -Encoding UTF8 -Tail 15 -ErrorAction Stop)
        foreach ($ligne in $lignes) { Add-AutoLigne $AutoR ('  ' + $ligne) }
        $recherche = @($lignes | Where-Object { $_ -match '(?i)mise à jour|à jour|délai dépassé' }) | Select-Object -Last 1
        if ($recherche -and ($recherche -match '(?i)impossible|délai dépassé|échec')) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'La dernière recherche de mise à jour du lanceur a échoué (voir la ligne ci-dessus).' }
    }

    Add-AutoTest $liste 'E10' 'Environnement' 'Dossier de données et sauvegardes' 30 $false {
        param($AutoR, $AutoC)
        $dossier = [string]$AutoC.DossierDonnees
        if (-not (Test-Path -LiteralPath $dossier)) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Dossier de données absent : ' + $dossier); return }
        $fichiers = @(Get-ChildItem -LiteralPath $dossier -File -ErrorAction Stop | Sort-Object -Property Name)
        $sousDossiers = @(Get-ChildItem -LiteralPath $dossier -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
        Add-AutoLigne $AutoR ('{0} : {1} fichier(s) ; sous-dossiers : {2}' -f $dossier, $fichiers.Count, ($sousDossiers -join ', '))
        foreach ($f in $fichiers) { Add-AutoLigne $AutoR ('  {0} ({1}, {2:dd/MM/yyyy HH:mm})' -f $f.Name, (Format-Taille ([double]$f.Length)), $f.LastWriteTime) }
        $sauvegardes = @($fichiers | Where-Object { $_.Name -like 'sauvegarde_*' })
        if ($sauvegardes.Count -gt 0) { Add-AutoLigne $AutoR ('Sauvegardes présentes (modifications de l''Optimiseur restaurables) : ' + (@($sauvegardes | ForEach-Object { $_.Name }) -join ', ')) }
        if (Test-Path -LiteralPath (Join-Path $dossier 'xbm_appel_en_cours.tmp')) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Fichier témoin xbm_appel_en_cours.tmp présent : la lecture du mode Xbox a été interrompue par une fermeture brutale.' }
    }

    Add-AutoTest $liste 'E11' 'Environnement' 'Journal de l''application' 30 $false {
        param($AutoR, $AutoC)
        $fichier = [string]$AutoC.FichierJournal
        if (-not (Test-Path -LiteralPath $fichier)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Journal du mois absent : ' + $fichier); return }
        $lignes = @(Get-Content -LiteralPath $fichier -Encoding UTF8 -ErrorAction Stop)
        $erreurs = @($lignes | Where-Object { $_ -match '(?i)erreur' })
        Add-AutoLigne $AutoR ('{0} : {1} ligne(s), dont {2} contenant « erreur »' -f $fichier, $lignes.Count, $erreurs.Count)
        foreach ($ligne in @($erreurs | Select-Object -Last 5)) { Add-AutoLigne $AutoR ('  ' + $ligne) }
    }

    # ===================== Composants C# =====================
    Add-AutoTest $liste 'C1' 'Composants C#' 'Compilation des composants C#' 60 $false {
        param($AutoR, $AutoC)
        if ($AutoC.ErreurCompilationGroupee) {
            Set-AutoStatut $AutoR 'Avertissement'
            Add-AutoLigne $AutoR ('Compilation groupée impossible ; chaque module a été recompilé séparément. Détail : ' + $AutoC.ErreurCompilationGroupee)
        } else { Add-AutoLigne $AutoR 'Compilation groupée des types C# des modules : réussie.' }
        foreach ($paire in @(@('Console (mode Xbox)', $AutoC.XbmErreurCSharp), @('Console (alimentation)', $AutoC.VeiErreurCSharp), @('Réseau (Wi-Fi)', $AutoC.WifiErreurCompilation))) {
            if ($paire[1]) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('{0} : compilation impossible : {1}' -f $paire[0], $paire[1]) }
        }
        foreach ($message in @($AutoC.MesErreursCompilation)) { if ($message) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Mesure : compilation impossible : ' + $message) } }
        $charges = @(Get-AutoTypesCharges)
        Add-AutoLigne $AutoR ('Types OptimiseurPC chargés dans le processus ({0}) : {1}' -f $charges.Count, ($charges -join ', '))
    }
    Add-AutoTest $liste 'C2' 'Composants C#' 'Types C# : base' 30 $false { param($AutoR, $AutoC); Test-AutoTypesModule $AutoR $AutoC 'base' }
    Add-AutoTest $liste 'C3' 'Composants C#' 'Types C# : console' 30 $false { param($AutoR, $AutoC); Test-AutoTypesModule $AutoR $AutoC 'console' }
    Add-AutoTest $liste 'C4' 'Composants C#' 'Types C# : jeux' 30 $false { param($AutoR, $AutoC); Test-AutoTypesModule $AutoR $AutoC 'jeux' }
    Add-AutoTest $liste 'C5' 'Composants C#' 'Types C# : mesure' 30 $false { param($AutoR, $AutoC); Test-AutoTypesModule $AutoR $AutoC 'mesure' }
    Add-AutoTest $liste 'C6' 'Composants C#' 'Types C# : réseau' 30 $false { param($AutoR, $AutoC); Test-AutoTypesModule $AutoR $AutoC 'reseau' }

    # ===================== Base (code commun) =====================
    Add-AutoTest $liste 'B1' 'Base' 'Mémoire (Get-InfoMemoire)' 40 $false {
        param($AutoR, $AutoC)
        $m = Get-InfoMemoire
        Add-AutoLigne $AutoR ('Total {0} ; disponible {1} ; en attente {2} ; libre {3} ; modifiée {4}' -f (Format-AutoMo $m.TotalMo), (Format-AutoMo $m.DisponibleMo), (Format-AutoMo $m.EnAttenteMo), (Format-AutoMo $m.LibreMo), (Format-AutoMo $m.ModifieeMo))
        Add-AutoLigne $AutoR ('Mémoire engagée {0} sur une limite de {1} ; lectures de pages : {2} par seconde' -f (Format-AutoMo $m.EngageeMo), (Format-AutoMo $m.LimiteEngagementMo), (Format-AutoValeur $m.LecturesPages))
        if ([double]$m.TotalMo -le 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Mémoire totale non lue (Win32_OperatingSystem).' }
        if ($null -eq $m.EnAttenteMo) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Compteurs Win32_PerfFormattedData_PerfOS_Memory non lus : détail du cache indisponible.' }
        if ($null -eq $m.EngageeMo) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Charge de validation non lue.' }
    }

    Add-AutoTest $liste 'B2' 'Base' 'État de session (Get-EtatSession)' 40 $false {
        param($AutoR, $AutoC)
        $s = Get-EtatSession
        Add-AutoLigne $AutoR ('Mémoire disponible {0} ; processus {1} ; charge du processeur {2} %' -f (Format-AutoMo $s.DisponibleMo), $s.Processus, (Format-AutoValeur $s.ChargeCpu))
        if ([int]$s.Processus -le 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Liste des processus non lue.' }
        if ($null -eq $s.ChargeCpu) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Charge du processeur non lue (Win32_PerfFormattedData_PerfOS_Processor) : bilan de « Préparer une session de jeu » incomplet.' }
    }

    Add-AutoTest $liste 'B3' 'Base' 'Sécurité : VBS, intégrité de la mémoire, Secure Boot, TPM (Get-EtatSecuriteJeu)' 150 $false {
        param($AutoR, $AutoC)
        $s = Get-EtatSecuriteJeu
        Add-AutoLigne $AutoR (Format-AutoTable $s)
        if ([string]$s.Vmp -eq 'inconnu') { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Plateforme de machine virtuelle non lue (Get-WindowsOptionalFeature).' }
        if ($null -eq $s.SecureBoot) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Secure Boot non lu (Confirm-SecureBootUEFI).' }
        if ($null -eq $s.TpmPresent) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'TPM non lu (Get-Tpm).' }
        if ($null -eq $s.HvciActive) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Classe Win32_DeviceGuard non lue : état actif de l''intégrité de la mémoire inconnu.' }
    }

    Add-AutoTest $liste 'B4' 'Base' 'Point de restauration (Get-DernierPointRestauration)' 60 $false {
        param($AutoR, $AutoC)
        $numero = Get-DernierPointRestauration
        if ([long]$numero -lt 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Aucun point de restauration trouvé : protection du système désactivée ou aucun point créé.' }
        else { Add-AutoLigne $AutoR ('Dernier point de restauration : numéro {0}.' -f $numero) }
    }

    Add-AutoTest $liste 'B5' 'Base' 'Mise à jour Windows en cours (Test-MiseAJourEnCours)' 30 $false {
        param($AutoR, $AutoC)
        Add-AutoLigne $AutoR ('Mise à jour en cours ou redémarrage en attente : ' + (Format-AutoValeur ([bool](Test-MiseAJourEnCours))))
    }

    Add-AutoTest $liste 'B6' 'Base' 'Cibles du nettoyage (Get-CiblesNettoyage)' 40 $false {
        param($AutoR, $AutoC)
        $cibles = @(Get-CiblesNettoyage)
        Add-AutoLigne $AutoR ('{0} cible(s) de nettoyage définie(s).' -f $cibles.Count)
        foreach ($cible in $cibles) {
            $dossiers = @($cible.Dossiers | Where-Object { $_ })
            $presents = @($dossiers | Where-Object { Test-Path -LiteralPath $_ })
            $demande = ''
            if ($cible.ALaDemande) { $demande = ', à la demande' }
            Add-AutoLigne $AutoR ('  {0} : {1} dossier(s) présent(s) sur {2}{3}' -f $cible.Cle, $presents.Count, $dossiers.Count, $demande)
        }
        if ($cibles.Count -eq 0) { Set-AutoStatut $AutoR 'Échec' }
    }

    Add-AutoTest $liste 'B7' 'Base' 'Analyse de l''espace récupérable (Invoke-Nettoyage en simulation)' 180 $false {
        param($AutoR, $AutoC)
        $cles = @('TempUtilisateur', 'TempWindows', 'WindowsUpdate', 'Optimisation', 'Rapports', 'Miniatures')
        if ($AutoC.AutreCompte) { $cles = @($cles | Where-Object { @('TempUtilisateur', 'Miniatures') -notcontains $_ }) }
        # -Simulation $true : chaque fichier est seulement mesuré ; aucun fichier supprimé, aucun service arrêté
        $tailles = Invoke-Nettoyage -Cles $cles -Simulation $true
        foreach ($cle in $cles) {
            if ($tailles.ContainsKey($cle)) { Add-AutoLigne $AutoR ('  {0} : {1}' -f $cle, (Format-Taille ([double]$tailles[$cle]))) }
            else { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('  {0} : non mesuré' -f $cle) }
        }
        Add-AutoLigne $AutoR ('Total estimé : {0} (simulation : rien n''a été supprimé).' -f (Format-Taille ([double]$tailles['__TOTAL__'])))
    }

    # ===================== Console =====================
    Add-AutoTest $liste 'X1' 'Console' 'Mode Xbox (Get-XbmEtatBrut)' 40 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-XbmEtatBrut')
        $x = Get-XbmEtatBrut
        $AutoC.Memo['Bil.Xbox'] = $x
        Add-AutoLigne $AutoR ('Actif : {0} ; configuré : {1} ; application d''accueil : {2} ; explorer.exe présent : {3}' -f (Format-AutoValeur $x.Actif), (Format-AutoValeur $x.Configure), (Format-AutoValeur $x.AppAccueil), (Format-AutoValeur $x.Explorateur))
        Add-AutoLigne $AutoR ('Diagnostic de l''appel natif : ' + [string]$x.Diagnostic)
        Add-AutoLigne $AutoR 'Note : la fonction écrit puis supprime aussitôt son fichier témoin xbm_appel_en_cours.tmp (garde-fou prévu par le module).'
        if ([string]$x.Diagnostic -match '(?i)lecture d.sactiv') { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Lecture désactivée par le fichier témoin resté après une fermeture brutale : le supprimer pour réessayer.' }
        elseif (($null -eq $x.Actif) -and $AutoC.EstConsole) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'État du mode Xbox non lu sur la console : voir le diagnostic ci-dessus.' }
    }

    Add-AutoTest $liste 'X2' 'Console' 'Batterie (Get-BatEtat)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-BatEtat')
        $b = Get-BatEtat
        $AutoC.Memo['Bil.Batterie'] = $b
        Add-AutoLigne $AutoR (Format-AutoTable $b @('Presente', 'Secteur', 'EnCharge', 'Decharge', 'Pourcentage', 'ChargeW', 'DechargeW', 'RestanteWh', 'PleineWh', 'OrigineWh'))
        if ($AutoC.EstConsole -and ($b.Presente -ne $true)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Batterie non détectée sur la console.' }
        if (($b.Presente -eq $true) -and ($null -eq $b.PleineWh)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Capacité non lue (classes root\wmi BatteryFullChargedCapacity / BatteryStatus).' }
        if (($b.Presente -eq $true) -and ($null -eq $b.OrigineWh)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Capacité d''origine non lue (BatteryStaticData).' }
    }

    Add-AutoTest $liste 'X3' 'Console' 'Veille et bouton d''alimentation (Get-VeiEtat)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-VeiEtat')
        $v = Get-VeiEtat
        $AutoC.Memo['Bil.Veille'] = $v
        Add-AutoLigne $AutoR (Format-AutoTable $v @('Source', 'Schema', 'BoutonSecteur', 'BoutonBatterie', 'Hibernation', 'FichierPresent', 'FichierOctets', 'VeilleModerne'))
        if ([string]$v.Source -eq 'non lue') { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Réglage du bouton d''alimentation non lu (API powrprof et classes CIM).' }
    }

    Add-AutoTest $liste 'X4' 'Console' 'Mémoire système (Get-SysMemoireEtat)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-SysMemoireEtat')
        $m = Get-SysMemoireEtat
        $AutoC.Memo['Bil.Memoire'] = $m
        Add-AutoLigne $AutoR ('Fichier d''échange géré par le système : {0} ; fichiers : {1} ; réglages : {2} ; PagingFiles : {3}' -f (Format-AutoValeur $m.FichierAuto), @($m.Fichiers).Count, @($m.Reglages).Count, (Format-AutoValeur $m.PagingFiles))
        Add-AutoLigne $AutoR ('Mémoire engagée {0} sur {1}' -f (Format-AutoMo $m.EngageeMo), (Format-AutoMo $m.LimiteMo))
        Add-AutoLigne $AutoR ('Compression mémoire : {0} (source : {1}) ; SysMain : existe {2}, en cours {3}, démarrage {4}' -f (Format-AutoValeur $m.Compression), $m.CompressionSource, (Format-AutoValeur $m.SysMainExiste), (Format-AutoValeur $m.SysMainEnCours), (Format-AutoValeur $m.SysMainStart))
        if ($null -eq $m.FichierAuto) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Gestion du fichier d''échange non lue (Win32_ComputerSystem).' }
        if ([string]$m.CompressionSource -ne 'Get-MMAgent') { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Get-MMAgent non lu : état de la compression déduit d''un indice.' }
    }

    Add-AutoTest $liste 'X5' 'Console' 'Réglages Windows pour le jeu (Get-SysReglagesJeu)' 30 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-SysReglagesJeu')
        $g = Get-SysReglagesJeu
        $AutoC.Memo['Bil.Reglages'] = $g
        Add-AutoLigne $AutoR (Format-AutoTable $g @('ModeJeu', 'Hags', 'FenetreOptim', 'Vrr', 'DirectX'))
    }

    Add-AutoTest $liste 'X6' 'Console' 'Versions : Windows, Armoury Crate SE, BIOS, pilote (Get-SysVersions)' 120 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-SysVersions')
        $v = Get-SysVersions
        $AutoC.Memo['Bil.Versions'] = $v
        Add-AutoLigne $AutoR ('Windows : {0} {1}, build {2}' -f $v.Systeme, $v.VersionAffichee, $v.BuildComplet)
        Add-AutoLigne $AutoR ('BIOS : « {0} » (numéro lu : {1})' -f $v.Bios, (Format-AutoValeur $v.BiosNumero))
        Add-AutoLigne $AutoR ('Armoury Crate SE : {0} ; application Xbox : {1} ; Game Bar : {2}' -f (Format-AutoValeur $v.Acse), (Format-AutoValeur $v.Xbox), (Format-AutoValeur $v.GameBar))
        Add-AutoLigne $AutoR ('Version AMD Software (RadeonSoftwareVersion) : ' + (Format-AutoValeur $v.Radeon))
        if ($AutoC.EstConsole) {
            if (-not $v.Acse) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Armoury Crate SE non trouvé : nom de paquet à corriger (Get-BilParametres, PaquetAcse).' }
            if ($null -eq $v.BiosNumero) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Numéro de BIOS non reconnu : forme à corriger (trois derniers chiffres attendus).' }
            if (-not $v.Radeon) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Valeur RadeonSoftwareVersion absente : emplacement à corriger.' }
        }
    }

    Add-AutoTest $liste 'X7' 'Console' 'Cartes graphiques et écran (Get-EcrCartes)' 40 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-EcrCartes', 'Get-EcrCartePrincipale')
        $cartes = @(Get-EcrCartes)
        $AutoC.Memo['Bil.Cartes'] = $cartes
        foreach ($carte in $cartes) { Add-AutoLigne $AutoR ('  {0} : pilote {1} du {2} ; {3} Hz ; {4} x {5} ; AMD : {6}' -f $carte.Nom, $carte.Version, (Format-AutoValeur $carte.Date), (Format-AutoValeur $carte.Frequence), $carte.Largeur, $carte.Hauteur, (Format-AutoValeur $carte.Amd)) }
        $principale = Get-EcrCartePrincipale -Cartes $cartes
        if ($principale) { Add-AutoLigne $AutoR ('Carte retenue comme principale : ' + $principale.Nom) }
        if ($cartes.Count -eq 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Aucune carte graphique lue (Win32_VideoController).' }
        elseif (-not $principale.Frequence) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Fréquence de l''écran non lue (CurrentRefreshRate).' }
    }

    Add-AutoTest $liste 'X8' 'Console' 'Lecteurs et carte microSD (Get-BilDisques)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-BilDisques')
        $disques = @(Get-BilDisques)
        $AutoC.Memo['Bil.Disques'] = $disques
        foreach ($d in $disques) { Add-AutoLigne $AutoR ('  {0} : type {1}, {2}, {3} libres sur {4}, bus « {5} », système : {6}, carte : {7}' -f $d.Lettre, $d.Type, $d.Fs, (Format-Taille $d.Libre), (Format-Taille $d.Taille), $d.Bus, (Format-AutoValeur $d.Systeme), (Format-AutoValeur $d.Carte)) }
        if (@($disques | Where-Object { $_.Systeme }).Count -eq 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Disque système non trouvé.' }
    }

    Add-AutoTest $liste 'X9' 'Console' 'Intégrité de la mémoire (Get-BilHvci)' 40 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-BilHvci')
        $h = Get-BilHvci
        $AutoC.Memo['Bil.Hvci'] = $h
        Add-AutoLigne $AutoR (Format-AutoTable $h @('Config', 'Active'))
        if ($null -eq $h.Active) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Classe Win32_DeviceGuard non lue.' }
    }

    Add-AutoTest $liste 'X10' 'Console' 'Lignes du bilan (Get-BilControles sur les lectures ci-dessus)' 30 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-BilControles')
        $donnees = @{ Date = (Get-Date); Ecrans = $null; Erreurs = @() }
        $manquantes = New-Object System.Collections.Generic.List[string]
        foreach ($paire in @(@('Xbox', 'Bil.Xbox'), @('Batterie', 'Bil.Batterie'), @('Veille', 'Bil.Veille'), @('Memoire', 'Bil.Memoire'), @('Reglages', 'Bil.Reglages'), @('Versions', 'Bil.Versions'), @('Hvci', 'Bil.Hvci'))) {
            $valeur = $AutoC.Memo[$paire[1]]
            if ($null -eq $valeur) { $valeur = @{}; $manquantes.Add($paire[0]) }
            $donnees[$paire[0]] = $valeur
        }
        $donnees.Cartes = @($AutoC.Memo['Bil.Cartes'] | Where-Object { $_ })
        $donnees.Disques = @($AutoC.Memo['Bil.Disques'] | Where-Object { $_ })
        $contexteBilan = @{ ModeConsole = [bool]$AutoC.ModeConsole; EstConsole = [bool]$AutoC.EstConsole; AutreCompte = [bool]$AutoC.AutreCompte; CompteAdmin = [string]$AutoC.CompteAdmin }
        $lignes = @(Get-BilControles -Donnees $donnees -Contexte $contexteBilan)
        $compte = @{}
        foreach ($ligne in $lignes) { $compte[[string]$ligne.Etat] = 1 + [int]$compte[[string]$ligne.Etat] }
        Add-AutoLigne $AutoR ('{0} ligne(s) de contrôle : {1}' -f $lignes.Count, (Format-AutoTable $compte))
        foreach ($ligne in @($lignes | Sort-Object -Property { [int]$_.Ordre } | Select-Object -First 45)) { Add-AutoLigne $AutoR ('  {0} : {1}' -f $ligne.Etat, $ligne.Nom) }
        if ($manquantes.Count -gt 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Lectures manquantes (test précédent en échec ou abandonné) : ' + ($manquantes -join ', ')) }
        $enErreur = @($lignes | Where-Object { ([string]$_.Id).StartsWith('Erreur') })
        if ($enErreur.Count -gt 0) {
            Set-AutoStatut $AutoR 'Échec'
            foreach ($ligne in $enErreur) { Add-AutoLigne $AutoR ('Contrôle en erreur : {0} : {1}' -f $ligne.Nom, $ligne.Detail) }
        }
    }

    # ===================== Jeux =====================
    Add-AutoTest $liste 'J1' 'Jeux' 'Détection Steam (Get-JeuxSteam)' 60 $false { param($AutoR, $AutoC); Test-AutoSourceJeux $AutoR 'Get-JeuxSteam' }
    Add-AutoTest $liste 'J2' 'Jeux' 'Détection Xbox / Game Pass (Get-JeuxXbox)' 120 $false { param($AutoR, $AutoC); Test-AutoSourceJeux $AutoR 'Get-JeuxXbox' }
    Add-AutoTest $liste 'J3' 'Jeux' 'Détection Epic Games (Get-JeuxEpic)' 60 $false { param($AutoR, $AutoC); Test-AutoSourceJeux $AutoR 'Get-JeuxEpic' }
    Add-AutoTest $liste 'J4' 'Jeux' 'Détection Ubisoft Connect (Get-JeuxUbisoft)' 60 $false { param($AutoR, $AutoC); Test-AutoSourceJeux $AutoR 'Get-JeuxUbisoft' }
    Add-AutoTest $liste 'J5' 'Jeux' 'Détection Battle.net (Get-JeuxBattleNet)' 60 $false { param($AutoR, $AutoC); Test-AutoSourceJeux $AutoR 'Get-JeuxBattleNet' }
    Add-AutoTest $liste 'J6' 'Jeux' 'Détection GOG, EA et autres éditeurs (Get-JeuxAutres)' 60 $false { param($AutoR, $AutoC); Test-AutoSourceJeux $AutoR 'Get-JeuxAutres' }

    # ===================== Mesure =====================
    Add-AutoTest $liste 'M1' 'Mesure' 'Sources de mesure et un relevé (Initialize-MesDispo, Get-MesEchantillon)' 90 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('New-MesSessionCim', 'Remove-MesSessionCim', 'Initialize-MesDispo', 'Get-MesEchantillon', 'Format-MesAffichage')
        $cim = New-MesSessionCim
        try {
            if ($cim) { Add-AutoLigne $AutoR 'Session CIM locale ouverte.' } else { Add-AutoLigne $AutoR 'Session CIM locale non ouverte : requêtes directes.' }
            $dispo = Initialize-MesDispo -Cim $cim
            Add-AutoLigne $AutoR ('Sources : GPU {0} ; mémoire GPU {1} ; zones thermiques {2} ({3} zone(s)) ; processeur {4} ; mémoire {5} ; batterie {6}' -f (Format-AutoValeur ([bool]$dispo.Gpu)), (Format-AutoValeur ([bool]$dispo.GpuMem)), (Format-AutoValeur ([bool]$dispo.Zones)), @($dispo.ColonnesZones.Keys).Count, (Format-AutoValeur ([bool]$dispo.Cpu)), (Format-AutoValeur ([bool]$dispo.Mem)), (Format-AutoValeur ([bool]$dispo.Batterie)))
            if ($dispo.RequeteCpu) { Add-AutoLigne $AutoR ('Requête processeur retenue : ' + $dispo.RequeteCpu) }
            # Capteurs ASUS lus seulement si l'utilisateur a déjà activé l'option (onglet Mesure)
            $echantillon = Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus ([bool]$AutoC.AsusActif)
            Add-AutoLigne $AutoR ('Relevé ({0} valeur(s), capteurs ASUS : {1}) :' -f $echantillon.Count, (Format-AutoValeur ([bool]$AutoC.AsusActif)))
            foreach ($cle in @($echantillon.Keys | Sort-Object)) { Add-AutoLigne $AutoR ('  {0} = {1}' -f $cle, (Format-MesAffichage $echantillon[$cle] 'N1')) }
            if ($echantillon.Count -eq 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Relevé vide : aucune source disponible.' }
            if (-not $dispo.Zones) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Aucune zone thermique exposée par Windows.' }
            if (-not $dispo.Gpu) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Occupation du circuit graphique non disponible.' }
        } finally { Remove-MesSessionCim -Cim $cim }
    }

    Add-AutoTest $liste 'M2' 'Mesure' 'Batterie root\wmi (Get-MesEtatBatterie)' 40 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-MesEtatBatterie')
        $b = Get-MesEtatBatterie -Cim $null
        if (-not $b) {
            if ($AutoC.EstConsole) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Classe root\wmi BatteryStatus non lue sur la console.' }
            else { Set-AutoStatut $AutoR 'Non applicable'; Add-AutoLigne $AutoR 'Classe BatteryStatus absente (appareil sans batterie ?).' }
            return
        }
        Add-AutoLigne $AutoR (Format-AutoTable $b)
    }

    Add-AutoTest $liste 'M3' 'Mesure' 'Capteurs ASUS (option de l''onglet Mesure)' 40 $false {
        param($AutoR, $AutoC)
        if (-not $AutoC.AsusActif) {
            Set-AutoStatut $AutoR 'Non applicable'
            Add-AutoLigne $AutoR 'Option « Capteurs ASUS » inactive (onglet Mesure) : interface ASUS non lue, comme prévu.'
            return
        }
        Test-AutoFonction @('Get-AsusCapteurs', 'Get-AsusTexteErreur')
        $type = 'OptimiseurPC.AsusAcpi' -as [type]
        if (-not $type) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Type OptimiseurPC.AsusAcpi absent (compilation).'; return }
        $presence = $type::TesterPresence()
        Add-AutoLigne $AutoR ('Périphérique \\.\ATKACPI : code {0} ({1})' -f $presence, $(if ($presence -eq 0) { 'ouvert' } else { Get-AsusTexteErreur -Code $presence }))
        if ($presence -ne 0) { Set-AutoStatut $AutoR 'Avertissement'; return }
        foreach ($capteur in @(Get-AsusCapteurs)) { Add-AutoLigne $AutoR ('  0x{0:X8} {1} : brut {2} ; {3} ({4})' -f $capteur.Id, $capteur.Nom, (Format-AutoValeur $capteur.Brut), $capteur.Texte, $capteur.Statut) }
    }

    Add-AutoTest $liste 'M4' 'Mesure' 'Santé des disques (Get-DiagSanteSsd)' 90 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-DiagSanteSsd')
        $Sync.Resultat = $null
        Get-DiagSanteSsd
        $disques = @($Sync.Resultat | Where-Object { $_ })
        foreach ($d in $disques) { Add-AutoLigne $AutoR ('  {0} : {1}, bus {2}, {3}, santé {4} ; usure {5} % ; température {6} °C ; heures {7}' -f $d.Nom, $d.Type, $d.Bus, (Format-Taille $d.Taille), $d.Sante, (Format-AutoValeur $d.Usure), (Format-AutoValeur $d.Temperature), (Format-AutoValeur $d.Heures)) }
        if ($disques.Count -eq 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Aucun disque physique lu (Get-PhysicalDisk).' }
        elseif (@($disques | Where-Object { $null -ne $_.Usure }).Count -eq 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Compteurs de fiabilité non communiqués (Get-StorageReliabilityCounter).' }
    }

    Add-AutoTest $liste 'M5' 'Mesure' 'TRIM (Get-DiagTrim)' 30 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-DiagTrim')
        $t = Get-DiagTrim
        Add-AutoLigne $AutoR ('Code de sortie de fsutil : {0} ; valeurs : {1}' -f $t.Code, (Format-AutoValeur @($t.Valeurs)))
        if (@($t.Valeurs).Count -eq 0) {
            Set-AutoStatut $AutoR 'Avertissement'
            Add-AutoLigne $AutoR 'Aucune valeur DisableDeleteNotify reconnue ; sortie brute :'
            foreach ($ligne in @(([string]$t.Brut) -split "`r?`n" | Select-Object -First 4)) { Add-AutoLigne $AutoR ('  | ' + $ligne) }
        }
    }

    Add-AutoTest $liste 'M6' 'Mesure' 'Durée des démarrages (Get-DiagDemarrages)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-DiagDemarrages')
        try { $demarrages = @(Get-DiagDemarrages -Max 5) }
        catch {
            if ([string]$_.FullyQualifiedErrorId -match 'NoMatchingEventsFound') { Set-AutoStatut $AutoR 'Non applicable'; Add-AutoLigne $AutoR 'Aucun événement 100 dans le journal Diagnostics-Performance.'; return }
            throw
        }
        foreach ($d in $demarrages) { Add-AutoLigne $AutoR ('  {0} : total {1} ms ; jusqu''au bureau {2} ms ; après l''ouverture de session {3} ms' -f (Format-AutoValeur $d.Date), (Format-AutoValeur $d.Total), (Format-AutoValeur $d.Principal), (Format-AutoValeur $d.Apres)) }
        if ($demarrages.Count -eq 0) { Set-AutoStatut $AutoR 'Non applicable'; Add-AutoLigne $AutoR 'Aucun démarrage enregistré.' }
    }

    Add-AutoTest $liste 'M7' 'Mesure' 'Lecteurs (Get-StoLecteurs)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-StoLecteurs')
        $Sync.Resultat = $null
        Get-StoLecteurs
        $lecteurs = @($Sync.Resultat | Where-Object { $_ })
        foreach ($l in $lecteurs) { Add-AutoLigne $AutoR ('  {0}: {1}, prêt {2}, {3}, {4} libres sur {5}, bus « {6} »' -f $l.Lettre, $l.TypeLecteur, (Format-AutoValeur $l.Pret), $l.Fs, (Format-Taille $l.Libre), (Format-Taille $l.Taille), $l.Bus) }
        if ($lecteurs.Count -eq 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Aucun lecteur lu.' }
        elseif (@($lecteurs | Where-Object { $_.Bus }).Count -eq 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Type de bus non lu (Get-Partition / Get-Disk).' }
    }

    Add-AutoTest $liste 'M8' 'Mesure' 'Journal d''AMD Software (Find-MesJournalAmd)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Find-MesJournalAmd', 'Get-MesAnalyseJournalAmd')
        $fichier = Find-MesJournalAmd
        if (-not $fichier) { Set-AutoStatut $AutoR 'Non applicable'; Add-AutoLigne $AutoR 'Aucun journal CSV d''AMD Software trouvé (enregistrement jamais lancé).'; return }
        $analyse = Get-MesAnalyseJournalAmd -Fichier $fichier
        Add-AutoLigne $AutoR ('Fichier : {0} ; format reconnu : {1}' -f $fichier, (Format-AutoValeur ([bool]$analyse.Reconnu)))
        foreach ($ligne in @(([string]$analyse.Texte) -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 8)) { Add-AutoLigne $AutoR ('  ' + $ligne) }
        if (-not $analyse.Reconnu) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('En-tête lu : ' + [string]$analyse.EnTete) }
    }

    Add-AutoTest $liste 'M9' 'Mesure' 'Essai avant / après : JSON et statistiques d''images (données de synthèse)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Save-MesJson', 'Read-MesJson', 'Get-MesStatsImages')
        # Seule écriture : un sous-dossier temporaire du dossier de l'autotest, supprimé à la fin
        $dossier = Join-Path (Join-Path ([string]$AutoC.DossierDonnees) 'autotest') ('essai_synthese_' + [DateTime]::Now.Ticks)
        [void][IO.Directory]::CreateDirectory($dossier)
        try {
            $ci = [Globalization.CultureInfo]::InvariantCulture
            $objet = @{ Nom = 'Essai é à « test »'; Valeurs = @(1.5); Liste = @(@{ A = 1 }); Decimal = 59.25 }
            $cheminJson = Join-Path $dossier 'essai.json'
            Save-MesJson -Chemin $cheminJson -Objet $objet
            $relu = Read-MesJson -Chemin $cheminJson
            $okJson = ($relu.Nom -eq $objet.Nom) -and (@($relu.Valeurs).Count -eq 1) -and ([double]@($relu.Valeurs)[0] -eq 1.5) -and (@($relu.Liste).Count -eq 1) -and ([double]$relu.Decimal -eq 59.25)
            Add-AutoLigne $AutoR ('Aller-retour JSON (accents, tableau à un élément, décimaux) : ' + (Format-AutoValeur $okJson))
            if (-not $okJson) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Relu : ' + [IO.File]::ReadAllText($cheminJson)) }
            # CSV au format PresentMon 2.x : 1200 images à 16,667 ms dont une sur cent à 33,333 ms (attendu : environ 59,4 images/s)
            $sb = New-Object Text.StringBuilder
            [void]$sb.AppendLine('Application,ProcessID,SwapChainAddress,TimeInMs,MsBetweenPresents,MsBetweenDisplayChange')
            $t = [double]0
            for ($i = 1; $i -le 1200; $i++) {
                $ms = 16.667
                if (($i % 100) -eq 0) { $ms = 33.333 }
                $t += $ms
                [void]$sb.AppendLine(('autotest.exe,1234,0x1,{0},{1},{1}' -f $t.ToString('0.###', $ci), $ms.ToString('0.###', $ci)))
            }
            $cheminCsv = Join-Path $dossier 'presentmon.csv'
            [IO.File]::WriteAllText($cheminCsv, $sb.ToString(), (New-Object Text.UTF8Encoding($false)))
            $img = Get-MesStatsImages -Fichier $cheminCsv -Processus 'autotest.exe' -Chauffe 0
            Add-AutoLigne $AutoR ('Statistiques : reconnu {0} ; images {1} ; moyenne {2} img/s ; 1 % bas {3} ; colonne {4}' -f (Format-AutoValeur ([bool]$img.Reconnu)), $img.Images, ([double]$img.FpsMoy).ToString('0.0', $ci), ([double]$img.Bas1).ToString('0.0', $ci), $img.Colonne)
            if ((-not $img.Reconnu) -or ([double]$img.FpsMoy -lt 59) -or ([double]$img.FpsMoy -gt 60)) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Note : ' + [string]$img.Note) }
        } finally {
            try { [IO.Directory]::Delete($dossier, $true) } catch { }
        }
    }

    # ===================== Réseau =====================
    Add-AutoTest $liste 'R1' 'Réseau' 'API Wi-Fi native ([OptimiseurPC.WifiNatif]::Lire)' 40 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-WifiTexteCode', 'Get-WifiNorme')
        $type = 'OptimiseurPC.WifiNatif' -as [type]
        if (-not $type) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Type OptimiseurPC.WifiNatif absent (compilation du module Réseau).'; return }
        $lecture = $type::Lire()
        Add-AutoLigne $AutoR ('Code de l''API : {0} ({1}) {2}' -f $lecture.Code, (Get-WifiTexteCode ([int]$lecture.Code)), $lecture.Message)
        $interfaces = @($lecture.Interfaces)
        # Nom du réseau (SSID) et profil volontairement non recopiés
        foreach ($w in $interfaces) {
            Add-AutoLigne $AutoR ('  « {0} » : état {1} ; connexion : {2} ; norme {3} ; qualité {4} % ; débits {5} / {6} kbit/s' -f $w.Description, $w.EtatInterface, (Get-WifiTexteCode ([int]$w.CodeConnexion)), (Get-WifiNorme ([int]$w.Phy)), $w.QualiteSignal, $w.DebitReceptionKbps, $w.DebitEmissionKbps)
            Add-AutoLigne $AutoR ('    temps réel : {0} (norme {1}, qualité {2} %, liens {3}, fréquence brute {4}, RSSI {5}) ; canal {6} ({7}) ; RSSI {8} dBm ({9}) ; balayage {10} ; mode diffusion {11}' -f (Get-WifiTexteCode ([int]$w.CodeTempsReel)), (Get-WifiNorme ([int]$w.TempsReelPhy)), $w.TempsReelQualite, $w.TempsReelNbLiens, $w.TempsReelFrequenceBrute, $w.TempsReelRssi, $w.Canal, (Get-WifiTexteCode ([int]$w.CodeCanal)), $w.Rssi, (Get-WifiTexteCode ([int]$w.CodeRssi)), $w.BalayageActif, $w.ModeDiffusion)
        }
        if ([int]$lecture.Code -ne 0) { Set-AutoStatut $AutoR 'Avertissement' }
        if ($interfaces.Count -eq 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Aucune interface Wi-Fi lue.' }
        if (@($interfaces | Where-Object { [int]$_.CodeConnexion -eq 5 }).Count -gt 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Connexion en cours non lue (code 5) : autorisation de localisation absente pour les applications de bureau (attendu depuis Windows 11 24H2).' }
    }

    Add-AutoTest $liste 'R2' 'Réseau' 'État du Wi-Fi et des cartes réseau (Get-WifiEtat)' 90 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-WifiEtat')
        $w = Get-WifiEtat
        Add-AutoLigne $AutoR ('API : code {0} ; {1} carte(s) physique(s) ; carte Wi-Fi « {2} » ; {3} propriété(s) avancée(s) ; {4} pilote(s) MediaTek' -f $w.ApiCode, @($w.Adaptateurs).Count, $w.NomWifi, @($w.Proprietes).Count, @($w.Pilotes).Count)
        foreach ($a in @($w.Adaptateurs)) { Add-AutoLigne $AutoR ('  carte « {0} » ({1}) : support {2}, connectée {3}, réception {4} Mbit/s, pilote {5} du {6} ({7}), économie d''énergie autorisée : {8}' -f $a.Nom, $a.Description, $a.Support, (Format-AutoValeur $a.Connecte), ([double]$a.Reception / 1000000), $a.Pilote, $a.DatePilote, $a.Fournisseur, $a.CaseEconomie) }
        foreach ($p in @($w.Pilotes)) { Add-AutoLigne $AutoR ('  pilote {0} ({1}) : version {2} du {3}' -f $p.Nom, $p.Classe, $p.Version, $p.Date) }
        $motsCles = @($w.Proprietes | ForEach-Object { [string]$_.MotCle } | Where-Object { $_ })
        if ($motsCles.Count -gt 0) { Add-AutoLigne $AutoR ('Mots-clés des propriétés avancées : ' + ($motsCles -join ', ')) }
        if ($AutoC.WifiMotifBande) {
            $bande = @($motsCles | Where-Object { $_ -match [string]$AutoC.WifiMotifBande })
            Add-AutoLigne $AutoR ('Propriété « bande préférée » reconnue : ' + $(if ($bande.Count -gt 0) { $bande -join ', ' } else { 'aucune' }))
        }
        $route = $w.Route
        if ($route) { Add-AutoLigne $AutoR ('Route par défaut : interface « {0} », passerelle {1}' -f $route.Interface, $(if ($route.Passerelle) { 'lue' } else { 'non lue' })) }
        Add-AutoLigne $AutoR ('Service de géolocalisation (lfsvc), démarrage : ' + $w.Geolocalisation)
        foreach ($champ in @('ErreurAdaptateurs', 'ErreurPilotes', 'ErreurProprietes')) {
            if ($w[$champ]) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('{0} : {1}' -f $champ, $w[$champ]) }
        }
        if (@($w.Adaptateurs).Count -eq 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Aucune carte réseau physique lue (Get-NetAdapter).' }
    }

    Add-AutoTest $liste 'R3' 'Réseau' 'Économie d''énergie de la carte Wi-Fi (Get-WifiAlimentationValeurs)' 40 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-WifiAlimentationValeurs')
        if ((-not $AutoC.WifiGuidSousGroupe) -or (-not $AutoC.WifiGuidEconomie)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'GUID du réglage inconnus (variables du module Réseau absentes).'; return }
        $v = Get-WifiAlimentationValeurs -SousGroupe ([string]$AutoC.WifiGuidSousGroupe) -Reglage ([string]$AutoC.WifiGuidEconomie)
        Add-AutoLigne $AutoR (Format-AutoTable $v @('Code', 'Source', 'Schema', 'Secteur', 'Batterie', 'Message'))
        if (([int]$v.Code -ne 0) -or ([long]$v.Secteur -lt 0)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Réglage introuvable dans le mode d''alimentation actif.' }
    }

    Add-AutoTest $liste 'R4' 'Réseau' 'Trafic de fond (Get-ResTraficFond, 3 s)' 60 $false {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Get-ResTraficFond')
        $t = Get-ResTraficFond -DureeSecondes 3
        Add-AutoLigne $AutoR ('Optimisation de la distribution : {0} téléchargement(s) {1} ; BITS : {2} transfert(s) {3} ; débit reçu {4} Mbit/s ; lanceurs ouverts : {5}' -f (Format-AutoValeur $t.Do), $t.DoDetail, (Format-AutoValeur $t.Bits), $t.BitsDetail, (Format-AutoValeur $t.Mbps), (@($t.Lanceurs) -join ', '))
        foreach ($champ in @('DoErreur', 'BitsErreur', 'TraficErreur')) {
            if ($t[$champ]) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('{0} : {1}' -f $champ, $t[$champ]) }
        }
    }

    # ===================== Internet (seulement si la case est cochée) =====================
    Add-AutoTest $liste 'I1' 'Internet' 'Manifeste publié sur GitHub (version.json)' 40 $true {
        param($AutoR, $AutoC)
        $ProgressPreference = 'SilentlyContinue'
        Set-AutoTls
        Add-AutoLigne $AutoR ('Adresse : ' + $AutoC.UrlVersion)
        try { $reponse = Invoke-WebRequest -Uri ([string]$AutoC.UrlVersion) -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop }
        catch { Set-AutoStatut $AutoR 'Échec'; foreach ($ligne in @(Get-AutoDetailWeb $_)) { Add-AutoLigne $AutoR $ligne }; return }
        $texte = Get-AutoTexteReponse $reponse
        Add-AutoLigne $AutoR ('HTTP {0} ; {1} octets ; type « {2} »' -f [int]$reponse.StatusCode, $texte.Length, $reponse.Headers['Content-Type'])
        $json = $null
        foreach ($o in ($texte | ConvertFrom-Json)) { $json = $o }
        Add-AutoLigne $AutoR ('Version publiée : {0} (du {1}) ; version installée : {2} ; lanceur publié : {3}' -f $json.version, $json.date, $AutoC.AppVersion, $json.lanceur.version)
        $publiee = $null; $installee = $null
        try { $publiee = [version][string]$json.version; $installee = [version][string]$AutoC.AppVersion } catch { }
        if ((-not $publiee) -or (-not $installee)) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Numéros de version non comparables.' }
        elseif ($publiee -gt $installee) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Une version plus récente est publiée : le lanceur aurait dû la proposer (voir « Journal du lanceur »).' }
        elseif ($publiee -lt $installee) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Version installée plus récente que la version publiée (version de développement ?).' }
        else { Add-AutoLigne $AutoR 'Version installée identique à la version publiée.' }
    }

    Add-AutoTest $liste 'I2' 'Internet' 'rogallylife.com : réponse brute de l''interface WordPress' 50 $true {
        param($AutoR, $AutoC)
        $ProgressPreference = 'SilentlyContinue'
        Set-AutoTls
        $requete = @($AutoC.RalRequetes | Where-Object { $_ }) | Select-Object -First 1
        if (-not $requete) { $requete = 'Elden Ring' }
        $adresse = 'https://rogallylife.com/wp-json/wp/v2/posts?search={0}&orderby=relevance&per_page=50&_fields=title,link,date' -f [Uri]::EscapeDataString([string]$requete)
        Add-AutoLigne $AutoR ('Adresse (même requête que Find-RalPages) : ' + $adresse)
        $agents = @(@('agent de l''application', 'OptimiseurPC (Windows PowerShell)'), @('agent d''un navigateur', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36'))
        foreach ($agent in $agents) {
            try {
                $reponse = Invoke-WebRequest -Uri $adresse -Method Get -UseBasicParsing -TimeoutSec 15 -UserAgent $agent[1] -ErrorAction Stop
                $texte = Get-AutoTexteReponse $reponse
                $debut = ($texte -replace '\s+', ' ').Trim()
                if ($debut.Length -gt 200) { $debut = $debut.Substring(0, 200) + ' ...' }
                Add-AutoLigne $AutoR ('Avec l''{0} : HTTP {1} ; type « {2} » ; {3} caractères ; serveur « {4} »' -f $agent[0], [int]$reponse.StatusCode, $reponse.Headers['Content-Type'], $texte.Length, $reponse.Headers['Server'])
                Add-AutoLigne $AutoR ('  début du contenu : ' + $debut)
                if ($texte.TrimStart().StartsWith('[')) {
                    $pages = @($texte | ConvertFrom-Json)
                    $nb = @($pages | ForEach-Object { $_ }).Count
                    Add-AutoLigne $AutoR ('  JSON exploitable : {0} article(s).' -f $nb)
                } else {
                    Set-AutoStatut $AutoR 'Échec'
                    Add-AutoLigne $AutoR '  Réponse non JSON (page HTML d''une protection anti-robots ?).'
                }
            } catch {
                Set-AutoStatut $AutoR 'Échec'
                Add-AutoLigne $AutoR ('Avec l''{0} :' -f $agent[0])
                foreach ($ligne in @(Get-AutoDetailWeb $_)) { Add-AutoLigne $AutoR ('  ' + $ligne) }
            }
        }
    }

    Add-AutoTest $liste 'I3' 'Internet' 'Recherche ROG Ally Life (Find-RalPages)' 60 $true {
        param($AutoR, $AutoC)
        $ProgressPreference = 'SilentlyContinue'
        Test-AutoFonction @('Find-RalPages')
        $requetes = @($AutoC.RalRequetes | Where-Object { $_ })
        if ($requetes.Count -eq 0) { $requetes = @('Elden Ring') }
        Add-AutoLigne $AutoR ('Requêtes : ' + ($requetes -join ' | '))
        $resultat = Find-RalPages -Requetes $requetes -NomsJeu $requetes
        $pages = @($resultat.Pages)
        Add-AutoLigne $AutoR ('Ok : {0} ; erreur : « {1} » ; dernière requête : « {2} » ; pages : {3}' -f (Format-AutoValeur ([bool]$resultat.Ok)), $resultat.Erreur, $resultat.Requete, $pages.Count)
        foreach ($p in @($pages | Select-Object -First 5)) { Add-AutoLigne $AutoR ('  niveau {0}, {1}, réglages {2} : {3} ({4})' -f $p.Niveau, $p.Appareil, (Format-AutoValeur ([bool]$p.Reglages)), $p.Titre, $p.Lien) }
        $retenue = @($pages | Where-Object { $_.Correspond -and $_.Reglages }) | Select-Object -First 1
        if ($retenue) { Add-AutoLigne $AutoR ('Page retenue (ouverture automatique) : {0} ({1})' -f $retenue.Titre, $retenue.Lien) }
        if (-not $resultat.Ok) { Set-AutoStatut $AutoR 'Échec' }
        elseif ($pages.Count -eq 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Réponse correcte mais aucune page trouvée.' }
        elseif (-not $retenue) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Aucune page de réglages du même jeu retenue : classement à vérifier.' }
    }

    Add-AutoTest $liste 'I4' 'Internet' 'Latence vers la box et Internet (Measure-ResConnexion, 5 s)' 60 $true {
        param($AutoR, $AutoC)
        Test-AutoFonction @('Measure-ResConnexion')
        $mesure = Measure-ResConnexion -DureeSecondes 5 -PeriodeMs 200 -DelaiMaxMs 1000 -CiblesInternet @('1.1.1.1', '8.8.8.8', '9.9.9.9')
        foreach ($ligne in @($mesure.Lignes | Select-Object -First 4)) { if ($ligne) { Add-AutoLigne $AutoR ([string]$ligne -replace '\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}', '<adresse>') } }
        Add-AutoLigne $AutoR ('Niveau : {0} (0 = bon, 1 = à voir, 2 = à corriger)' -f $mesure.Niveau)
        if ([int]$mesure.Niveau -ge 2) { Set-AutoStatut $AutoR 'Avertissement' }
    }

    return $liste.ToArray()
}

# ---------- Exécution isolée, avec délai maximal ----------
# Espace d'exécution PowerShell séparé, chargé avec le code commun (même environnement qu'une tâche de fond)
function New-AutoEspace {
    param($Contexte)
    $espace = @{ RS = $null; Sync = $null; Erreur = ''; Avertissements = @(); DureeMs = 0 }
    $chrono = [Diagnostics.Stopwatch]::StartNew()
    $rs = $null
    $ps = $null
    $termine = $false
    try {
        $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        try { $iss.ExecutionPolicy = [Microsoft.PowerShell.ExecutionPolicy]::Bypass } catch { }
        $rs = [runspacefactory]::CreateRunspace($iss)
        $rs.ApartmentState = [Threading.ApartmentState]::STA
        $rs.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
        $rs.Open()
        # $Sync propre à l'espace de test : les messages Write-Log des fonctions testées sont recueillis dans le rapport
        $syncTest = [hashtable]::Synchronized(@{})
        $syncTest.File = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        $syncTest.Resultat = $null
        $rs.SessionStateProxy.SetVariable('Sync', $syncTest)
        $rs.SessionStateProxy.SetVariable('Entree', @{})
        $rs.SessionStateProxy.SetVariable('AutoCodeCommun', [string]$Contexte.CodeCommun)
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript('. ([scriptblock]::Create($AutoCodeCommun))', $false)
        $h = $ps.BeginInvoke()
        while ((-not $h.IsCompleted) -and ($chrono.ElapsedMilliseconds -lt 60000)) { Start-Sleep -Milliseconds 40 }
        if (-not $h.IsCompleted) { throw 'chargement du code commun : délai de 60 s dépassé' }
        $termine = $true
        [void]$ps.EndInvoke($h)
        $espace.Avertissements = @($ps.Streams.Error | Select-Object -First 5 | ForEach-Object { Format-AutoErreur -Erreur $_ -Repere $Contexte.Repere -Court })
        $espace.RS = $rs
        $espace.Sync = $syncTest
    } catch {
        $espace.Erreur = Format-AutoErreur -Erreur $_ -Repere $Contexte.Repere
        if ($rs) { try { $rs.CloseAsync() } catch { } }
    } finally {
        if ($ps) {
            if ($termine) { try { $ps.Dispose() } catch { } }
            else { try { [void]$ps.BeginStop($null, $null) } catch { } }
        }
    }
    $espace.DureeMs = $chrono.ElapsedMilliseconds
    return $espace
}

function Close-AutoEspace {
    param($Espace)
    if ((-not $Espace) -or (-not $Espace.RS)) { return }
    try {
        if ([string]$Espace.RS.RunspaceAvailability -eq 'Available') { $Espace.RS.Close(); $Espace.RS.Dispose() }
        else { $Espace.RS.CloseAsync() }
    } catch { }
}

# Script envoyé à l'espace de test : recharge le code commun s'il a disparu, puis exécute le test demandé
function Get-AutoTexteEnveloppe {
    return ('if (-not (Get-Command -Name ''Invoke-AutoBloc'' -CommandType Function -ErrorAction SilentlyContinue)) { . ([scriptblock]::Create($AutoCodeCommun)) }' + "`n" + 'Invoke-AutoBloc -Id $AutoId -Resultat $AutoR -Contexte $AutoE')
}

# Exécuté DANS l'espace de test : une exception devient un « Échec » détaillé (ligne, position, pile)
function Invoke-AutoBloc {
    param([string]$Id, $Resultat, $Contexte)
    $test = @(Get-AutoTests | Where-Object { $_.Id -eq $Id }) | Select-Object -First 1
    if (-not $test) { Set-AutoStatut $Resultat 'Échec'; $Resultat.Exception = 'Test introuvable : ' + $Id; return }
    try {
        $null = & $test.Bloc $Resultat $Contexte
    } catch {
        Set-AutoStatut $Resultat 'Échec'
        $Resultat.Exception = Format-AutoErreur -Erreur $_ -Repere $Contexte.Repere
    }
}

# Un test en tâche de fond : délai maximal, erreurs non bloquantes, messages du journal recueillis
function Invoke-AutoTestIsole {
    param($Test, $Espace, $Contexte, [System.Collections.ArrayList]$Abandonnes)
    $res = New-AutoResultat
    $chrono = [Diagnostics.Stopwatch]::StartNew()
    $abandon = $false
    $termine = $false
    $ps = $null
    try {
        if ((-not $Espace) -or (-not $Espace.RS)) {
            Set-AutoStatut $res 'Échec'
            $res.Exception = 'Espace d''exécution des tests indisponible : ' + [string]$Contexte.Memo['EspaceImpossible']
            $termine = $true
        } else {
            $file = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
            $Espace.Sync.File = $file
            $Espace.Sync.Resultat = $null
            $Espace.RS.SessionStateProxy.SetVariable('AutoR', $res)
            $Espace.RS.SessionStateProxy.SetVariable('AutoE', $Contexte)
            $Espace.RS.SessionStateProxy.SetVariable('AutoId', [string]$Test.Id)
            $ps = [powershell]::Create()
            $ps.Runspace = $Espace.RS
            [void]$ps.AddScript((Get-AutoTexteEnveloppe), $false)
            $h = $ps.BeginInvoke()
            $limiteMs = 1000 * [double]$Test.Delai
            while ((-not $h.IsCompleted) -and ($chrono.ElapsedMilliseconds -lt $limiteMs)) { Start-Sleep -Milliseconds 40 }
            if ($h.IsCompleted) {
                $termine = $true
                try { [void]$ps.EndInvoke($h) }
                catch {
                    Set-AutoStatut $res 'Échec'
                    if (-not $res.Exception) { $res.Exception = Format-AutoErreur -Erreur $_ -Repere $Contexte.Repere }
                }
                $nbErreurs = 0
                foreach ($erreur in @($ps.Streams.Error)) {
                    $nbErreurs++
                    if ($nbErreurs -le 8) { Add-AutoLigne $res ('Erreur non bloquante : ' + (Format-AutoErreur -Erreur $erreur -Repere $Contexte.Repere -Court)) }
                }
                if ($nbErreurs -gt 0) {
                    Set-AutoStatut $res 'Avertissement'
                    if ($nbErreurs -gt 8) { Add-AutoLigne $res ('... {0} autre(s) erreur(s) non bloquante(s).' -f ($nbErreurs - 8)) }
                }
                foreach ($avert in @($ps.Streams.Warning | Select-Object -First 5)) { Add-AutoLigne $res ('Avertissement PowerShell : ' + [string]$avert.Message) }
                try { $ps.Dispose() } catch { }
                $ps = $null
            } else {
                $abandon = $true
                Set-AutoStatut $res 'Échec'
                $res.Exception = ('Délai de {0} s dépassé : appel bloqué (requête WMI/CIM, pilote ou réseau ?). Test abandonné ; les tests suivants continuent dans un nouvel espace d''exécution.' -f $Test.Delai)
            }
            $message = $null
            $messages = New-Object System.Collections.Generic.List[string]
            while ($file.TryDequeue([ref]$message)) { $messages.Add([string]$message) }
            if ($messages.Count -gt 0) {
                Add-AutoLigne $res ('Journal écrit par la fonction ({0} ligne(s)) :' -f $messages.Count)
                foreach ($ligne in @($messages | Select-Object -First 12)) { Add-AutoLigne $res ('  > ' + $ligne) }
            }
        }
    } catch {
        # Annulation de la tâche : jamais interceptée (le bloc finally arrête le test en cours)
        if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { throw }
        # Défaut de l'exécuteur lui-même : le test est en échec, l'espace d'exécution sera recréé
        $abandon = $true
        Set-AutoStatut $res 'Échec'
        $res.Exception = 'Erreur de l''exécuteur de l''autotest (pas de la fonction testée) : ' + (Format-AutoErreur -Erreur $_ -Repere $Contexte.Repere)
    } finally {
        # Test bloqué, ou tâche annulée pendant l'attente : arrêt demandé sans attendre, espace abandonné
        if ($ps -and (-not $termine)) {
            try { [void]$ps.BeginStop($null, $null) } catch { }
            if (($null -ne $Abandonnes) -and $Espace) { [void]$Abandonnes.Add(@{ PS = $ps; RS = $Espace.RS }) }
        }
    }
    $chrono.Stop()
    $enregistrement = Complete-AutoResultat -Resultat $res -Module $Test.Module -Nom $Test.Nom -DureeMs $chrono.ElapsedMilliseconds -Phase 'Tâche de fond' -Masques @($Contexte.Masques)
    return @{ Resultat = $enregistrement; Abandon = $abandon }
}

# Corps de la tâche de fond « Autotest » : tous les tests, un par un ; résultats ajoutés au fil de l'eau à $Sync.AutoResultats
function Invoke-AutoTests {
    param($Entree)
    $ctx = $Entree.Contexte
    if (-not $ctx.Memo) { $ctx.Memo = [hashtable]::Synchronized(@{}) }
    $tests = @(Get-AutoTests | Where-Object { $ctx.Internet -or (-not $_.Internet) })
    $abandonnes = New-Object System.Collections.ArrayList
    $espace = $null
    $chrono = [Diagnostics.Stopwatch]::StartNew()
    $rang = [int]$ctx.RangDepart
    Add-AutoTrace -Contexte $ctx -Texte ''
    Add-AutoTrace -Contexte $ctx -Texte ('---- Tests en tâche de fond : {0} ----' -f $tests.Count)
    try {
        foreach ($t in $tests) {
            $rang++
            $Sync.AutoProgression = @{ Rang = $rang; Texte = ('{0} / {1}' -f $t.Module, $t.Nom) }
            Add-AutoTrace -Contexte $ctx -Texte ('EN COURS : {0} / {1}' -f $t.Module, $t.Nom)
            if ((-not $espace) -and (-not $ctx.Memo['EspaceImpossible'])) {
                $espace = New-AutoEspace -Contexte $ctx
                if (-not $ctx.Memo['ChargementCommun']) { $ctx.Memo['ChargementCommun'] = @{ DureeMs = $espace.DureeMs; Avertissements = @($espace.Avertissements) } }
                if ($espace.Erreur) { $ctx.Memo['EspaceImpossible'] = $espace.Erreur }
            }
            try {
                $sortie = Invoke-AutoTestIsole -Test $t -Espace $espace -Contexte $ctx -Abandonnes $abandonnes
            } catch {
                if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { throw }
                $secours = New-AutoResultat
                Set-AutoStatut $secours 'Échec'
                $secours.Exception = 'Erreur de l''exécuteur de l''autotest : ' + (Format-AutoErreur -Erreur $_ -Repere $ctx.Repere)
                $sortie = @{ Resultat = (Complete-AutoResultat -Resultat $secours -Module $t.Module -Nom $t.Nom -DureeMs 0 -Phase 'Tâche de fond' -Masques @($ctx.Masques)); Abandon = $true }
            }
            if ($sortie.Abandon) {
                # Espace bloqué ou douteux : il n'est plus utilisé ; un nouvel espace est créé au test suivant.
                # Un espace libre est fermé tout de suite ; un espace occupé (test bloqué) est fermé à la fin.
                if ($espace -and $espace.RS -and ([string]$espace.RS.RunspaceAvailability -eq 'Available')) { Close-AutoEspace -Espace $espace }
                $espace = $null
            }
            [void]$Sync.AutoResultats.Add($sortie.Resultat)
            Add-AutoTrace -Contexte $ctx -Texte (Format-AutoResultatTexte $sortie.Resultat -AvecModule)
        }
    } finally {
        # Appels de méthodes d'abord : ils s'exécutent même si la tâche est en cours d'arrêt
        foreach ($a in @($abandonnes)) { try { $a.RS.CloseAsync() } catch { } }
        if ($espace -and $espace.RS) { try { $espace.RS.CloseAsync() } catch { } }
        Add-AutoTrace -Contexte $ctx -Texte ('---- Fin des tests en tâche de fond ({0}) ----' -f (Format-AutoDuree $chrono.ElapsedMilliseconds))
    }
    Write-Log ('Autotest : {0} test(s) en tâche de fond terminés en {1}.' -f $tests.Count, (Format-AutoDuree $chrono.ElapsedMilliseconds))
    return @{ Nombre = $tests.Count; Abandonnes = $abandonnes.Count; DureeMs = $chrono.ElapsedMilliseconds }
}
