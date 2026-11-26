# ---------- Détection des jeux installés (lecture seule) ----------
# Valeurs issues de projets libres ou de connaissances générales, NON vérifiées sur la console (à valider sur la console) :
# - SteamBitsMaj : bits de StateFlags des manifestes Steam signalant une mise à jour (2 requise, 512 en pause, 1024 commencée)
# - GamingRootSignature : en-tête du fichier .GamingRoot (0x58424752, octets « RGBX »), décrit par GameFinder
# - CleUbisoft : clé des installations Ubisoft Connect (Playnite), lue dans les vues 32 et 64 bits du registre
# - PrefixeUbisoftDesinstallation : entrée de désinstallation « Uplay Install <id> » donnant le nom du jeu (non documenté)
# - MotifBattleNet : expression appliquée à UninstallString (Playnite) pour reconnaître un jeu Battle.net
$script:JeuxDetectionReglages = @{
    SteamBitsMaj                  = @(2, 512, 1024)
    GamingRootSignature           = [uint32]1480738642
    CleUbisoft                    = 'SOFTWARE\Ubisoft\Launcher\Installs'
    PrefixeUbisoftDesinstallation = 'Uplay Install '
    MotifBattleNet                = 'Battle\.net.*--uid=(.*?)\s'
    CleDesinstallation            = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
}

function Get-NomNormalise {
    param([string]$Texte)
    if (-not $Texte) { return '' }
    $t = $Texte.ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $t.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -eq [Globalization.UnicodeCategory]::NonSpacingMark) { continue }
        if ([char]::IsLetterOrDigit($c)) { [void]$sb.Append($c) }
    }
    return $sb.ToString()
}

# Racine du lecteur d'un dossier (par exemple « D:\ »), chaîne vide si inconnue
function Get-LecteurJeu {
    param([string]$Chemin)
    if (-not $Chemin) { return '' }
    try {
        $racine = [IO.Path]::GetPathRoot($Chemin)
        if ($racine) { return $racine.ToUpperInvariant() }
    } catch { }
    return ''
}

# Table de hachage d'un jeu détecté : clés de la version 1.2 (Nom, Plateforme, Dossier, AppId, Octets) + Lecteur, MajEnAttente, DerniereMaj
function New-JeuDetecte {
    param([string]$Nom, [string]$Plateforme, [string]$Dossier, [string]$AppId = '', [double]$Octets = 0, $MajEnAttente = $null, $DerniereMaj = $null)
    return @{ Nom = $Nom; Plateforme = $Plateforme; Dossier = $Dossier; AppId = $AppId; Octets = $Octets
              Lecteur = (Get-LecteurJeu $Dossier); MajEnAttente = $MajEnAttente; DerniereMaj = $DerniereMaj }
}

# Valeur d'une clé de premier niveau d'un manifeste Steam (.acf), chaîne vide si absente
function Get-ValeurAcfJeu {
    param([string]$Texte, [string]$Cle)
    $m = [regex]::Match($Texte, '(?im)^\s*"' + [regex]::Escape($Cle) + '"\s+"([^"]*)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

function ConvertFrom-DateUnixJeu {
    param([string]$Valeur)
    $n = [long]0
    if ((-not [long]::TryParse($Valeur, [ref]$n)) -or ($n -le 0)) { return $null }
    try { return [DateTimeOffset]::FromUnixTimeSeconds($n).LocalDateTime } catch { return $null }
}

# Mise à jour Steam en attente : $true, $false, ou $null si le manifeste ne le dit pas
function Test-MajSteamJeu {
    param([string]$Texte)
    $maj = $null
    $etat = Get-ValeurAcfJeu -Texte $Texte -Cle 'StateFlags'
    $f = [long]0
    if ($etat -and [long]::TryParse($etat, [ref]$f)) {
        $maj = $false
        foreach ($bit in $script:JeuxDetectionReglages.SteamBitsMaj) { if (($f -band $bit) -ne 0) { $maj = $true } }
    }
    $aTelecharger = [double]0; $telecharges = [double]0
    $t1 = Get-ValeurAcfJeu -Texte $Texte -Cle 'BytesToDownload'
    $t2 = Get-ValeurAcfJeu -Texte $Texte -Cle 'BytesDownloaded'
    if ($t1 -and [double]::TryParse($t1, [ref]$aTelecharger) -and [double]::TryParse($t2, [ref]$telecharges) -and ($aTelecharger -gt $telecharges)) { $maj = $true }
    $cible = Get-ValeurAcfJeu -Texte $Texte -Cle 'TargetBuildId'
    $build = Get-ValeurAcfJeu -Texte $Texte -Cle 'buildid'
    if ($cible -and $build -and ($cible -ne '0') -and ($cible -ne $build)) { $maj = $true }
    return $maj
}

function Get-JeuxSteam {
    $res = @()
    $steam = $null
    try { $steam = [string][Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Valve\Steam', 'SteamPath', $null) } catch { }
    if (-not $steam) { try { $steam = [string][Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam', 'InstallPath', $null) } catch { } }
    if (-not $steam) { return $res }
    $steam = $steam.Replace('/', '\')
    $bibliotheques = New-Object System.Collections.Generic.List[string]
    $bibliotheques.Add($steam)
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        $contenu = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if ($contenu) {
            foreach ($m in [regex]::Matches($contenu, '"path"\s+"([^"]+)"')) {
                $chemin = $m.Groups[1].Value.Replace('\\', '\')
                if ($bibliotheques -notcontains $chemin) { $bibliotheques.Add($chemin) }
            }
        }
    }
    foreach ($b in $bibliotheques) {
        $dossierApps = Join-Path $b 'steamapps'
        if (-not (Test-Path -LiteralPath $dossierApps)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $dossierApps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue)) {
            $t = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
            if (-not $t) { continue }
            $appid = ''; $nom = ''; $dossier = ''; $taille = [double]0
            if ($t -match '"appid"\s+"(\d+)"') { $appid = $matches[1] }
            if ($t -match '"name"\s+"([^"]+)"') { $nom = $matches[1] }
            if ($t -match '"installdir"\s+"([^"]+)"') { $dossier = Join-Path $dossierApps ('common\' + $matches[1]) }
            if ($t -match '"SizeOnDisk"\s+"(\d+)"') { $taille = [double]$matches[1] }
            if ((-not $nom) -or ($nom -match '(?i)Steamworks|Redistributable|Proton|Steam Linux Runtime|SteamVR|Soundtrack|Dedicated Server|\bSDK\b|Benchmark') -or ($appid -eq '228980')) { continue }
            $derniere = ConvertFrom-DateUnixJeu (Get-ValeurAcfJeu -Texte $t -Cle 'LastUpdated')
            $res += New-JeuDetecte -Nom $nom -Plateforme 'Steam' -Dossier $dossier -AppId $appid -Octets $taille -MajEnAttente (Test-MajSteamJeu -Texte $t) -DerniereMaj $derniere
        }
    }
    return $res
}

function Get-JeuxEpic {
    $res = @()
    $dossier = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    if (-not (Test-Path -LiteralPath $dossier)) { return $res }
    foreach ($f in @(Get-ChildItem -LiteralPath $dossier -Filter '*.item' -File -ErrorAction SilentlyContinue)) {
        try {
            $j = (Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8) | ConvertFrom-Json
            if ((-not $j.DisplayName) -or (-not $j.InstallLocation)) { continue }
            if ([string]$j.DisplayName -match '(?i)Unreal Engine') { continue }
            if (-not (Test-Path -LiteralPath ([string]$j.InstallLocation))) { continue }
            $res += New-JeuDetecte -Nom ([string]$j.DisplayName) -Plateforme 'Epic Games' -Dossier ([string]$j.InstallLocation) -Octets ([double]$j.InstallSize)
        } catch { }
    }
    return $res
}

function Get-NomConfigXbox {
    param([string]$Fichier, [string]$Defaut)
    $nom = $null
    try {
        [xml]$x = Get-Content -LiteralPath $Fichier -Raw -ErrorAction Stop
        $nom = [string]$x.Game.ShellVisuals.DefaultDisplayName
    } catch { }
    if ((-not $nom) -or ($nom -like 'ms-resource*')) { $nom = $Defaut }
    return $nom
}

# Nom d'affichage lu dans appxmanifest.xml (Package > Properties > DisplayName), sinon la valeur par défaut
function Get-NomManifesteXboxJeu {
    param([string]$Fichier, [string]$Defaut)
    $nom = $null
    try {
        [xml]$x = Get-Content -LiteralPath $Fichier -Raw -ErrorAction Stop
        $nom = [string]$x.Package.Properties.DisplayName
    } catch { }
    if ((-not $nom) -or ($nom -like 'ms-resource*')) { $nom = $Defaut }
    return $nom
}

# Dossiers de jeux Xbox d'un lecteur : ceux listés par .GamingRoot (format décrit par GameFinder), puis XboxGames
function Get-DossiersXboxLecteurJeu {
    param([string]$Racine)
    $dossiers = New-Object System.Collections.Generic.List[string]
    $fichier = Join-Path $Racine '.GamingRoot'
    if (Test-Path -LiteralPath $fichier -PathType Leaf) {
        try {
            $b = [IO.File]::ReadAllBytes($fichier)
            if (($b.Length -ge 8) -and ([BitConverter]::ToUInt32($b, 0) -eq $script:JeuxDetectionReglages.GamingRootSignature)) {
                $nb = [BitConverter]::ToUInt32($b, 4)
                $k = 0
                foreach ($n in ([Text.Encoding]::Unicode.GetString($b, 8, $b.Length - 8).Split([char]0))) {
                    if ($k -ge $nb) { break }
                    if (-not $n) { continue }
                    $k++
                    $d = Join-Path $Racine ($n.Trim().TrimStart('\'))
                    if (($dossiers -notcontains $d) -and (Test-Path -LiteralPath $d -PathType Container)) { $dossiers.Add($d) }
                }
            } else { Write-Log ('Fichier .GamingRoot non reconnu sur ' + $Racine) }
        } catch { Write-Log ('Lecture de .GamingRoot impossible sur {0} : {1}' -f $Racine, $_.Exception.Message) }
    }
    $defaut = Join-Path $Racine 'XboxGames'
    if (($dossiers -notcontains $defaut) -and (Test-Path -LiteralPath $defaut -PathType Container)) { $dossiers.Add($defaut) }
    return $dossiers.ToArray()
}

# Jeu Xbox contenu dans un dossier : nom lu dans MicrosoftGame.config ou appxmanifest.xml, $null si ce n'est pas un jeu
function Get-JeuDossierXbox {
    param([string]$Dossier, [string]$Defaut)
    foreach ($rel in @('Content\MicrosoftGame.config', 'MicrosoftGame.config')) {
        $cfg = Join-Path $Dossier $rel
        if (Test-Path -LiteralPath $cfg -PathType Leaf) { return (Get-NomConfigXbox -Fichier $cfg -Defaut $Defaut) }
    }
    foreach ($rel in @('appxmanifest.xml', 'Content\appxmanifest.xml')) {
        $man = Join-Path $Dossier $rel
        if (Test-Path -LiteralPath $man -PathType Leaf) { return (Get-NomManifesteXboxJeu -Fichier $man -Defaut $Defaut) }
    }
    return $null
}

function Get-JeuxXbox {
    $res = @()
    $vus = @{}
    # Tous les lecteurs prêts, fixes ou amovibles (carte microSD comprise) : .GamingRoot puis dossier XboxGames
    foreach ($lecteur in @([IO.DriveInfo]::GetDrives())) {
        $pret = $false
        try { $pret = (($lecteur.DriveType -eq [IO.DriveType]::Fixed) -or ($lecteur.DriveType -eq [IO.DriveType]::Removable)) -and $lecteur.IsReady } catch { }
        if (-not $pret) { continue }
        $racine = $lecteur.RootDirectory.FullName
        foreach ($racineJeux in @(Get-DossiersXboxLecteurJeu -Racine $racine)) {
            foreach ($d in @(Get-ChildItem -LiteralPath $racineJeux -Directory -ErrorAction SilentlyContinue)) {
                $nom = Get-JeuDossierXbox -Dossier $d.FullName -Defaut $d.Name
                if (-not $nom) { continue }
                $cle = $d.FullName.ToLowerInvariant()
                if ($vus.ContainsKey($cle)) { continue }
                $vus[$cle] = $true
                $vus[(Join-Path $d.FullName 'Content').ToLowerInvariant()] = $true
                $res += New-JeuDetecte -Nom $nom -Plateforme 'Xbox / Game Pass' -Dossier $d.FullName
            }
        }
    }
    # Paquets installés contenant MicrosoftGame.config (jeux installés ailleurs que dans les dossiers ci-dessus)
    foreach ($p in @(Get-AppxPackage -ErrorAction SilentlyContinue)) {
        if ($p.IsFramework -or (-not $p.InstallLocation)) { continue }
        $emplacement = [string]$p.InstallLocation
        if ($vus.ContainsKey($emplacement.TrimEnd('\').ToLowerInvariant())) { continue }
        $cfg = Join-Path $emplacement 'MicrosoftGame.config'
        $existe = $false
        try { $existe = Test-Path -LiteralPath $cfg } catch { }
        if (-not $existe) { continue }
        $res += New-JeuDetecte -Nom (Get-NomConfigXbox -Fichier $cfg -Defaut $p.Name) -Plateforme 'Xbox / Game Pass' -Dossier $emplacement
    }
    return $res
}

# Nom d'un jeu Ubisoft lu dans l'entrée de désinstallation « Uplay Install <id> » (à valider), sinon la valeur par défaut
function Get-NomUbisoftJeu {
    param([string]$Id, [string]$Defaut)
    $sousCle = $script:JeuxDetectionReglages.CleDesinstallation + '\' + $script:JeuxDetectionReglages.PrefixeUbisoftDesinstallation + $Id
    foreach ($vue in @([Microsoft.Win32.RegistryView]::Registry32, [Microsoft.Win32.RegistryView]::Registry64)) {
        $base = $null; $k = $null
        try {
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $vue)
            $k = $base.OpenSubKey($sousCle, $false)
            if ($k) {
                $nom = [string]$k.GetValue('DisplayName')
                if ($nom) { return $nom }
            }
        } catch { } finally {
            if ($k) { $k.Close() }
            if ($base) { $base.Close() }
        }
    }
    return $Defaut
}

# Ubisoft Connect : clés propres du lanceur (vue 32 bits d'abord, puis 64 bits), dossier InstallDir existant
function Get-JeuxUbisoft {
    $res = @()
    $vus = @{}
    foreach ($vue in @([Microsoft.Win32.RegistryView]::Registry32, [Microsoft.Win32.RegistryView]::Registry64)) {
        $base = $null; $k = $null
        try {
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $vue)
            $k = $base.OpenSubKey($script:JeuxDetectionReglages.CleUbisoft, $false)
            if (-not $k) { continue }
            foreach ($id in $k.GetSubKeyNames()) {
                $s = $k.OpenSubKey($id, $false)
                if (-not $s) { continue }
                $dir = ''
                try { $dir = ([string]$s.GetValue('InstallDir')).Replace('/', '\').TrimEnd('\') } finally { $s.Close() }
                if ((-not $dir) -or $vus.ContainsKey($dir.ToLowerInvariant())) { continue }
                if (-not (Test-Path -LiteralPath $dir)) { continue }
                $vus[$dir.ToLowerInvariant()] = $true
                $res += New-JeuDetecte -Nom (Get-NomUbisoftJeu -Id $id -Defaut (Split-Path -Path $dir -Leaf)) -Plateforme 'Ubisoft Connect' -Dossier $dir
            }
        } finally {
            if ($k) { $k.Close() }
            if ($base) { $base.Close() }
        }
    }
    return $res
}

# Entrées de désinstallation de la machine (vues 64 et 32 bits) : Nom, Editeur, Dossier, Desinstallation
function Get-EntreesDesinstallationJeux {
    $res = @()
    foreach ($racine in @(@{ R = [Microsoft.Win32.Registry]::LocalMachine; S = $script:JeuxDetectionReglages.CleDesinstallation },
                          @{ R = [Microsoft.Win32.Registry]::LocalMachine; S = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' })) {
        $base = $racine.R.OpenSubKey($racine.S, $false)
        if (-not $base) { continue }
        try {
            foreach ($n in $base.GetSubKeyNames()) {
                $s = $base.OpenSubKey($n, $false)
                if (-not $s) { continue }
                try {
                    $nom = [string]$s.GetValue('DisplayName')
                    if (-not $nom) { continue }
                    $res += @{ Nom = $nom.Trim(); Editeur = [string]$s.GetValue('Publisher'); Dossier = ([string]$s.GetValue('InstallLocation')).Trim().Trim('"')
                               Desinstallation = [string]$s.GetValue('UninstallString') }
                } finally { $s.Close() }
            }
        } finally { $base.Close() }
    }
    return $res
}

# Battle.net : identifiant « --uid= » dans UninstallString (méthode de Playnite), noms en Test ou Beta écartés, dossier existant
function Test-EntreeBattleNetJeu {
    param([hashtable]$Entree)
    return [bool](($Entree.Desinstallation + ' ') -match $script:JeuxDetectionReglages.MotifBattleNet)
}

function Get-JeuxBattleNet {
    $res = @()
    foreach ($e in @(Get-EntreesDesinstallationJeux)) {
        if (-not (Test-EntreeBattleNetJeu -Entree $e)) { continue }
        if ($e.Nom -match '(?i)(Test|Beta)\s*$') { continue }
        if ($e.Nom -match '(?i)^Battle\.net') { continue }
        if ((-not $e.Dossier) -or (-not (Test-Path -LiteralPath $e.Dossier))) { continue }
        $res += New-JeuDetecte -Nom $e.Nom -Plateforme 'Battle.net' -Dossier $e.Dossier
    }
    return $res
}

# GOG, application EA (méthode de la version 1.2 conservée) et autres éditeurs : entrées de désinstallation
function Get-JeuxAutres {
    $res = @()
    # GOG
    $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SOFTWARE\WOW6432Node\GOG.com\Games', $false)
    if ($k) {
        foreach ($id in $k.GetSubKeyNames()) {
            $s = $k.OpenSubKey($id, $false)
            if (-not $s) { continue }
            $nom = [string]$s.GetValue('gameName'); $dir = [string]$s.GetValue('path')
            $s.Close()
            if ($nom -and $dir -and (Test-Path -LiteralPath $dir)) { $res += New-JeuDetecte -Nom $nom -Plateforme 'GOG' -Dossier $dir }
        }
        $k.Close()
    }
    # Ubisoft (clés propres) et Battle.net (identifiant --uid) sont traités par leurs fonctions dédiées
    $editeurs = '(?i)Electronic Arts|Blizzard|CD PROJEKT|Bandai|Capcom|Square Enix|SEGA|Bethesda|\b2K\b|Rockstar|Warner Bros|Activision|Deep Silver|Focus Entertainment|Paradox|THQ|Konami|Koei|NetEase|HoYoverse|miHoYo|Larian|Remedy|PlayStation|Sony Interactive|Xbox Game Studios|Microsoft Studios|Pearl Abyss|Warhorse|Saber|Gearbox'
    $lanceurs = '(?i)^EA app|Ubisoft Connect|Battle\.net|Epic Games Launcher|Rockstar Games Launcher|^Origin$|^Steam$|GOG Galaxy'
    foreach ($e in @(Get-EntreesDesinstallationJeux)) {
        if (($e.Editeur -notmatch $editeurs) -or ($e.Nom -match $lanceurs)) { continue }
        if (Test-EntreeBattleNetJeu -Entree $e) { continue }
        if ($e.Nom -match '(?i)Redistributable|Runtime|Anti-?Cheat|Update|Driver|Launcher|Helper|Social Club|PlayStation (App|PC)|Soundtrack') { continue }
        $plateforme = 'Autre'
        if ($e.Editeur -match '(?i)Electronic Arts') { $plateforme = 'EA app' } elseif ($e.Editeur -match '(?i)Blizzard') { $plateforme = 'Battle.net' }
        $res += New-JeuDetecte -Nom $e.Nom -Plateforme $plateforme -Dossier $e.Dossier
    }
    return $res
}

function Get-JeuxInstalles {
    $tous = @()
    foreach ($source in @('Get-JeuxSteam', 'Get-JeuxXbox', 'Get-JeuxEpic', 'Get-JeuxUbisoft', 'Get-JeuxBattleNet', 'Get-JeuxAutres')) {
        try {
            $trouves = @(& $source)
            Write-Log ('Détection {0} : {1} jeu(x).' -f $source.Replace('Get-Jeux', ''), $trouves.Count)
            $tous += $trouves
        } catch { Write-Log ('Détection {0} impossible : {1}' -f $source, $_.Exception.Message) }
    }
    # Doublons (même nom ou même dossier vus par deux sources) : la première source l'emporte
    $vus = @{}
    $dossiersVus = @{}
    $res = @()
    foreach ($j in $tous) {
        $cle = Get-NomNormalise $j.Nom
        if ((-not $cle) -or $vus.ContainsKey($cle)) { continue }
        $cleDossier = ''
        if ($j.Dossier) { $cleDossier = ([string]$j.Dossier).TrimEnd('\').ToLowerInvariant() }
        if ($cleDossier -and $dossiersVus.ContainsKey($cleDossier)) { continue }
        $vus[$cle] = $true
        if ($cleDossier) { $dossiersVus[$cleDossier] = $true }
        $res += $j
    }
    return $res
}

# ---------- ROG Ally Life (rogallylife.com) : pages de réglages d'un jeu ----------
# Interroge l'interface publique WordPress du site : seuls les titres, adresses et dates sont lus, rien n'est copié.
# Résultat : Ok, Erreur, Requete (dernière recherche faite), Pages (Titre, Lien, Date, Appareil, Rang, Correspond, Reglages)
function Get-RalAppareil {
    param([string]$Titre)
    if ($Titre -match '(?i)xbox\s*ally\s*x\s*20') { return @{ Libelle = 'ROG Xbox Ally X20'; Rang = 2 } }
    if ($Titre -match '(?i)xbox\s*ally\s*x\b') { return @{ Libelle = 'ROG Xbox Ally X'; Rang = 1 } }
    if ($Titre -match '(?i)xbox\s*ally\b') { return @{ Libelle = 'ROG Xbox Ally'; Rang = 3 } }
    if ($Titre -match '(?i)\bally\s*x\b') { return @{ Libelle = 'ROG Ally X'; Rang = 3 } }
    if ($Titre -match '(?i)rog\s*ally\b') { return @{ Libelle = 'ROG Ally'; Rang = 4 } }
    return @{ Libelle = ''; Rang = 9 }
}

function Find-RalPages {
    param([string[]]$Requetes, [string[]]$NomsJeu)
    $res = @{ Ok = $false; Erreur = ''; Requete = ''; Pages = @() }
    # TLS 1.2 ajouté si .NET s'en tient à d'anciens protocoles (aucun effet si Windows choisit déjà)
    try {
        $p = [Net.ServicePointManager]::SecurityProtocol
        if (([int]$p -ne 0) -and (([int]$p -band 3072) -eq 0)) { [Net.ServicePointManager]::SecurityProtocol = $p -bor [Net.SecurityProtocolType]::Tls12 }
    } catch { }
    # Premier nom = nom complet nettoyé (référence du « même jeu ») ; les suivants = variantes raccourcies
    $normeComplete = ''
    if (@($NomsJeu).Count -gt 0) { $normeComplete = Get-NomNormalise ([string]@($NomsJeu)[0]) }
    $normes = @($NomsJeu | Where-Object { $_ } | ForEach-Object { Get-NomNormalise $_ } | Where-Object { $_.Length -ge 3 })
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $pages = New-Object System.Collections.Generic.List[object]
    $liens = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
    foreach ($requete in @($Requetes | Where-Object { $_ })) {
        $res.Requete = $requete
        $url = 'https://rogallylife.com/wp-json/wp/v2/posts?search={0}&orderby=relevance&per_page=50&_fields=title,link,date' -f [Uri]::EscapeDataString($requete)
        $brut = $null
        $erreur = ''
        try { $brut = Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 12 -UserAgent 'OptimiseurPC (Windows PowerShell)' -UseBasicParsing -ErrorAction Stop }
        catch { $erreur = $_.Exception.Message }
        # Page HTML au lieu de JSON (protection anti-robots, maintenance) : traitée comme une erreur
        if ((-not $erreur) -and ($brut -is [string])) { $erreur = 'réponse inattendue du site (page web au lieu de données)' }
        if ($erreur) {
            $res.Erreur = $erreur
            # Les pages déjà trouvées par une requête précédente sont gardées
            if ($pages.Count -eq 0) { $res.Ok = $false; return $res }
            break
        }
        $res.Ok = $true
        foreach ($e in @($brut)) {
            if (-not $e -or -not $e.link) { continue }
            $lien = [string]$e.link
            if ($lien -notmatch '^https://rogallylife\.com/') { continue }
            if (-not $liens.Add($lien)) { continue }
            $titre = [Net.WebUtility]::HtmlDecode([string]$e.title.rendered)
            $app = Get-RalAppareil $titre
            $normeTitre = Get-NomNormalise $titre
            # Nom du jeu isolé dans le titre : « <Jeu> ROG Xbox Ally X Game Settings », « The Best Settings For <Jeu> On The ROG Xbox Ally X »
            $partie = $titre -replace '(?i)^the best settings for\s+', ''
            $partie = $partie -replace '(?i)\s+(on\s+the\s+)?(rog\s+)?(xbox\s+)?ally\b.*$', ''
            $partie = $partie -replace '\([^)]*\)|\[[^\]]*\]', ' '
            $normePartie = Get-NomNormalise $partie
            $variante = $false
            foreach ($n in $normes) { if ($normeTitre.Contains($n)) { $variante = $true; break } }
            # Niveau 0 : même jeu ; 1 : titre contenant le nom complet (suite, extension) ; 2 : variante courte seulement ; 3 : autre
            if ($normeComplete -and ($normePartie -eq $normeComplete)) { $niveau = 0 }
            elseif ($normeComplete -and $normeTitre.Contains($normeComplete)) { $niveau = 1 }
            elseif ($variante) { $niveau = 2 }
            else { $niveau = 3 }
            $reglages = $titre -match '(?i)settings|r.glages'
            $date = $null
            try { $date = [datetime]::Parse([string]$e.date, $ci) } catch { }
            $score = $niveau * 100 + $app.Rang * 10
            if (-not $reglages) { $score += 50 }
            # Correspond (ouverture automatique) : seulement le même jeu
            $pages.Add([pscustomobject]@{ Titre = $titre; Lien = $lien; Date = $date; Appareil = $app.Libelle; Rang = $app.Rang; Niveau = $niveau; Correspond = ($niveau -eq 0); Reglages = $reglages; Score = $score })
        }
        # Requête suivante (nom raccourci) seulement si aucune page de réglages du même jeu n'a été trouvée
        if (@($pages | Where-Object { $_.Correspond -and $_.Reglages }).Count -gt 0) { break }
    }
    $res.Pages = @($pages | Sort-Object -Property @{ Expression = 'Score'; Ascending = $true }, @{ Expression = 'Date'; Descending = $true })
    return $res
}
