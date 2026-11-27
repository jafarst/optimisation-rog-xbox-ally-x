# =============================================================================
# Module console : bilan « Avant de jouer », mode Xbox, batterie et veille, système, écran
# Code commun : utilisable dans l'interface ET dans les tâches de fond (aucun accès à l'interface ici).
# Lecture seule, sauf : bouton d'alimentation (Set/Restore-VeiBoutonAlimentation), trois retours au réglage
# d'usine de la mémoire (Reset-SysFichierEchange, Reset-SysCompression, Reset-SysMain, annulés par
# Restore-SysMemoire) et réparation de Gaming Services.
# =============================================================================

# Paramètres du module regroupés ici : références datées, emplacements, seuils.
# « À valider » : non vérifié sur la console (aucun essai possible lors de l'écriture).
function Get-BilParametres {
    return @{
        DateReferences         = '26/11/2026'
        BuildMinimum           = 26100                    # Windows 11 24H2 (mode Xbox, shaders précompilés)
        AcseMinimum            = '2.2.6.0'                # corrige des réglages SPL du mode Manuel (PauseHardware, source secondaire)
        AcseReference          = 'version 3 présentée par ASUS le 15/10/2026 (numéro 3.1.5.0 relevé dans un titre, non confirmé)'
        BiosMinimum            = 317                      # 30/04/2026 : réglage des cœurs P et E (source secondaire)
        BiosReference          = 'BIOS 319 du 14/10/2026 (source secondaire)'
        PiloteDateReference    = [datetime]'2026-10-10'   # pilote graphique officiel ASUS (source secondaire)
        PiloteShadersMinimum   = '26.6.1'                 # shaders précompilés, pilote AMD (Microsoft, 21/10/2026)
        PiloteShadersDateMin   = [datetime]'2026-05-01'   # déduction : numérotation AMD année.mois.n
        # Noms de paquets (à valider sur la console pour Armoury Crate SE)
        PaquetAcse             = '*ArmouryCrateSE*'
        PaquetAcsePrefere      = '(?i)ArmouryCrateSE$'
        LogicielAcse           = '(?i)Armoury ?Crate ?SE'   # repli : clés de désinstallation (à valider)
        PaquetXbox             = 'Microsoft.GamingApp'
        PaquetGameBar          = 'Microsoft.XboxGamingOverlay'
        # Registre : emplacements communautaires (à valider), sauf mention
        CleModeXbox            = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\GamingConfiguration'
        CleModeJeu             = 'HKEY_CURRENT_USER\Software\Microsoft\GameBar'
        CleHags                = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
        CleDirectX             = 'HKEY_CURRENT_USER\Software\Microsoft\DirectX\UserGpuPreferences'
        CleMemoire             = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
        CleHvci                = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'
        CleAlimentation        = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Power'
        # Classe « Cartes graphiques » ; la valeur RadeonSoftwareVersion est à valider
        CleClasseAffichage     = 'SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        # Bouton d'alimentation : GUID vérifiés dans la documentation Microsoft le 26/11/2026
        GuidSousGroupeBoutons  = '4f971e89-eebd-4455-a8de-9e59040e7347'
        GuidBoutonAlimentation = '7648efa3-dd9c-4e3e-b566-50f929386280'
        # Seuils : déduction, sans source (à ajuster après usage)
        DisqueSystemeCritiqueGo = 10
        DisqueSystemeAvertGo    = 30
        AutreDisqueAvertGo      = 10
        LimiteChargeBas         = 78
        LimiteChargeHaut        = 82
        ChargePleine            = 98
        FrequenceAttendue       = 120
        ChargeValidationAlerte  = 90                      # Microsoft : le fichier géré grossit à 90 % de la limite
    }
}

# ---------- Outils ----------
# Conseil : ce qu'il faut faire, en mots simples (synthèse « Avant de jouer ») ; renseigné pour les états À voir et À corriger
function New-BilLigne {
    param([string]$Id, [string]$Nom, [string]$Etat, [string]$Detail, [string[]]$Groupes, [int]$Ordre,
          [string]$Action = '', [string]$ActionLibelle = '', [string]$ActionSysteme = '', [string]$ActionSystemeLibelle = '',
          [string]$Conseil = '')
    return @{ Id = $Id; Nom = $Nom; Etat = $Etat; Detail = $Detail; Groupes = @($Groupes); Ordre = $Ordre
              Action = $Action; ActionLibelle = $ActionLibelle; ActionSysteme = $ActionSysteme; ActionSystemeLibelle = $ActionSystemeLibelle
              Conseil = $Conseil }
}

# Rang d'un état, pour retenir le plus grave de plusieurs contrôles
function Get-BilRangEtat {
    param([string]$Etat)
    switch ($Etat) {
        'À corriger' { return 3 }
        'À voir' { return 2 }
        'Bon' { return 1 }
    }
    return 0
}

function Get-BilNoteCompte {
    param([hashtable]$Contexte)
    if ($Contexte -and $Contexte.AutreCompte) {
        return (" Attention : valeur du compte administrateur {0}, pas du compte ouvert sur la console." -f $Contexte.CompteAdmin)
    }
    return ''
}

function Test-BilConsole {
    param([hashtable]$Contexte)
    return ([bool]$Contexte.EstConsole -or [bool]$Contexte.ModeConsole)
}

# Accès à un champ d'une table de hachage ou d'un objet (jeux détectés par le module Jeux)
function Test-BilChamp {
    param($Objet, [string]$Nom)
    if ($null -eq $Objet) { return $false }
    if ($Objet -is [System.Collections.IDictionary]) { return $Objet.Contains($Nom) }
    return ($null -ne $Objet.PSObject.Properties[$Nom])
}

function Get-BilChamp {
    param($Objet, [string]$Nom)
    if (-not (Test-BilChamp $Objet $Nom)) { return $null }
    if ($Objet -is [System.Collections.IDictionary]) { return $Objet[$Nom] }
    return $Objet.$Nom
}

# Valeur MajEnAttente : booléen, nombre d'octets ou texte selon la version du module Jeux
function Test-BilMajEnAttente {
    param($Valeur)
    if ($null -eq $Valeur) { return $false }
    if ($Valeur -is [bool]) { return $Valeur }
    $nombre = 0.0
    if ([double]::TryParse([string]$Valeur, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$nombre)) { return ($nombre -gt 0) }
    $t = ([string]$Valeur).Trim().ToLowerInvariant()
    return (($t -ne '') -and ($t -ne 'false') -and ($t -ne 'faux') -and ($t -ne 'non'))
}

# ---------- Mode Xbox ----------
# Actif : fonction documentée (type C# OptimiseurPC.XbmEtat). Configuré : valeur GamingHomeApp (source communautaire).
# explorer.exe : simple indice, non validé comme signe d'un bureau chargé.
function Get-XbmEtatBrut {
    $p = Get-BilParametres
    $e = @{ Actif = $null; Diagnostic = 'non lu'; Configure = $null; AppAccueil = $null; Explorateur = $null }
    # Signature non publiée : si un appel natif fermait brutalement l'application, le fichier témoin resterait en place
    # et l'appel ne serait plus tenté aux lancements suivants (le supprimer pour réessayer).
    $temoin = Join-Path $env:ProgramData 'OptimiseurPC\xbm_appel_en_cours.tmp'
    $appelInterrompu = $false
    if (Test-Path -LiteralPath $temoin) {
        $contenu = ''
        try { $contenu = ([IO.File]::ReadAllText($temoin)).Trim() } catch { }
        $appelInterrompu = ($contenu -ne [string]$PID)
    }
    if ($appelInterrompu) {
        $e.Diagnostic = ("lecture désactivée : un appel précédent ne s’est pas terminé (fermeture brutale ?). Supprimez le fichier {0} pour réessayer" -f $temoin)
    } elseif ('OptimiseurPC.XbmEtat' -as [type]) {
        try {
            try { [IO.File]::WriteAllText($temoin, [string]$PID) } catch { }
            $v = [OptimiseurPC.XbmEtat]::Lire()
            if ($v -eq 1) { $e.Actif = $true } elseif ($v -eq 0) { $e.Actif = $false }
            $e.Diagnostic = [string][OptimiseurPC.XbmEtat]::Diagnostic
        } catch {
            $e.Diagnostic = 'erreur : ' + $_.Exception.Message
        } finally {
            Remove-Item -LiteralPath $temoin -Force -ErrorAction SilentlyContinue
        }
    } else {
        $e.Diagnostic = 'code C# non compilé'
    }
    try {
        $valeur = [Microsoft.Win32.Registry]::GetValue($p.CleModeXbox, 'GamingHomeApp', $null)
        if ($null -ne $valeur) {
            $e.AppAccueil = [string]$valeur
            $e.Configure = (-not [string]::IsNullOrWhiteSpace($e.AppAccueil))
        }
    } catch { }
    try {
        $session = (Get-Process -Id $PID -ErrorAction Stop).SessionId
        $e.Explorateur = (@(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $session }).Count -gt 0)
    } catch { }
    return $e
}

# ---------- Batterie ----------
# Valeurs en mW ou mWh converties en W ou Wh ; les valeurs « inconnues » des pilotes (0x80000000, 0xFFFFFFFF) sont écartées
function ConvertTo-BatUnite {
    param($Valeur, [double]$Maximum)
    if ($null -eq $Valeur) { return $null }
    $d = 0.0
    try { $d = [double]$Valeur } catch { return $null }
    if (($d -le 0) -or ($d -ge $Maximum)) { return $null }
    return ($d / 1000)
}

# État de la batterie : GetSystemPowerStatus (Windows Forms), puis classes root\wmi BatteryStatus,
# BatteryFullChargedCapacity, BatteryStaticData (classes standard, à valider sur la console)
function Get-BatEtat {
    $b = @{ Presente = $null; Secteur = $null; EnCharge = $null; Decharge = $null; Pourcentage = $null
            ChargeW = $null; DechargeW = $null; RestanteWh = $null; PleineWh = $null; OrigineWh = $null }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $etatAlim = [System.Windows.Forms.SystemInformation]::PowerStatus
        $indicateurs = [int]$etatAlim.BatteryChargeStatus
        # 255 = inconnu ; 128 = aucune batterie ; 8 = en charge
        if ($indicateurs -ne 255) {
            $b.Presente = (($indicateurs -band 128) -eq 0)
            if ($b.Presente) { $b.EnCharge = (($indicateurs -band 8) -ne 0) }
        }
        $ligne = [string]$etatAlim.PowerLineStatus
        if ($ligne -eq 'Online') { $b.Secteur = $true } elseif ($ligne -eq 'Offline') { $b.Secteur = $false }
        $part = [double]$etatAlim.BatteryLifePercent
        if ($b.Presente -and ($part -ge 0) -and ($part -le 1)) { $b.Pourcentage = [int][math]::Round($part * 100) }
    } catch { }
    try {
        $s = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'BatteryStatus' -ErrorAction Stop) | Select-Object -First 1
        if ($s) {
            if ($null -eq $b.Presente) { $b.Presente = $true }
            if ($null -ne $s.PowerOnline) { $b.Secteur = [bool]$s.PowerOnline }
            if ($null -ne $s.Charging) { $b.EnCharge = [bool]$s.Charging }
            if ($null -ne $s.Discharging) { $b.Decharge = [bool]$s.Discharging }
            $b.ChargeW = ConvertTo-BatUnite $s.ChargeRate 500000
            $b.DechargeW = ConvertTo-BatUnite $s.DischargeRate 500000
            $b.RestanteWh = ConvertTo-BatUnite $s.RemainingCapacity 10000000
        }
    } catch { }
    try {
        $f = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'BatteryFullChargedCapacity' -ErrorAction Stop) | Select-Object -First 1
        if ($f) { $b.PleineWh = ConvertTo-BatUnite $f.FullChargedCapacity 10000000 }
    } catch { }
    $statique = $null
    try { $statique = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'BatteryStaticData' -ErrorAction Stop) | Select-Object -First 1 } catch { }
    if (-not $statique) {
        try { $statique = @(Get-WmiObject -Namespace 'root\wmi' -Class 'BatteryStaticData' -ErrorAction Stop) | Select-Object -First 1 } catch { }
    }
    if ($statique) { $b.OrigineWh = ConvertTo-BatUnite $statique.DesignedCapacity 10000000 }
    if (($null -eq $b.Pourcentage) -and $b.RestanteWh -and $b.PleineWh) { $b.Pourcentage = [int][math]::Round(100 * $b.RestanteWh / $b.PleineWh) }
    if (($null -ne $b.Pourcentage) -and ($b.Pourcentage -gt 100)) { $b.Pourcentage = 100 }
    if (($null -eq $b.Decharge) -and ($b.Secteur -eq $false) -and $b.Presente) { $b.Decharge = $true }
    return $b
}

# ---------- Veille et bouton d'alimentation ----------
function Get-VeiLibelleAction {
    param($Valeur)
    if ($null -eq $Valeur) { return 'non lu' }
    switch ([int]$Valeur) {
        0 { return 'ne rien faire' }
        1 { return 'veille' }
        2 { return 'veille prolongée' }
        3 { return 'arrêter' }
    }
    return ('valeur {0} (non documentée)' -f $Valeur)
}

# Lecture par GUID : API powrprof (type C# OptimiseurPC.VeiAlimentation), repli sur les classes CIM du plan
function Get-VeiEtat {
    $p = Get-BilParametres
    $v = @{ Schema = $null; BoutonSecteur = $null; BoutonBatterie = $null; Hibernation = $null; FichierPresent = $null
            FichierOctets = $null; VeilleModerne = $null; Source = 'non lue' }
    if ('OptimiseurPC.VeiAlimentation' -as [type]) {
        try {
            $v.Schema = [OptimiseurPC.VeiAlimentation]::SchemaActif()
            if ($v.Schema) {
                $ac = [OptimiseurPC.VeiAlimentation]::LireIndex($v.Schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, $true)
                $dc = [OptimiseurPC.VeiAlimentation]::LireIndex($v.Schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, $false)
                if ($ac -ge 0) { $v.BoutonSecteur = [int]$ac }
                if ($dc -ge 0) { $v.BoutonBatterie = [int]$dc }
                $v.Source = 'API Windows powrprof'
            }
            $cap = [OptimiseurPC.VeiAlimentation]::Capacites()
            if ($cap) {
                $v.Hibernation = ($cap[6] -ne 0)
                $v.FichierPresent = ($cap[8] -ne 0)
                $v.VeilleModerne = ($cap[20] -ne 0)
            }
        } catch { }
    }
    if (($null -eq $v.BoutonSecteur) -or ($null -eq $v.BoutonBatterie)) {
        try {
            if (-not $v.Schema) {
                $plan = @(Get-CimInstance -Namespace 'root\cimv2\power' -ClassName 'Win32_PowerPlan' -ErrorAction Stop | Where-Object { $_.IsActive }) | Select-Object -First 1
                if ($plan) { $v.Schema = ([string]$plan.InstanceID -replace '^.*\{(.*)\}.*$', '$1') }
            }
            if ($v.Schema) {
                $filtre = "InstanceID LIKE '%{0}%'" -f $p.GuidBoutonAlimentation
                foreach ($i in @(Get-CimInstance -Namespace 'root\cimv2\power' -ClassName 'Win32_PowerSettingDataIndex' -Filter $filtre -ErrorAction Stop)) {
                    $id = [string]$i.InstanceID
                    if ($id.IndexOf([string]$v.Schema, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
                    if (($id -match '\\AC\\') -and ($null -eq $v.BoutonSecteur)) { $v.BoutonSecteur = [int]$i.SettingIndexValue }
                    if (($id -match '\\DC\\') -and ($null -eq $v.BoutonBatterie)) { $v.BoutonBatterie = [int]$i.SettingIndexValue }
                }
                $v.Source = "classes CIM du plan d’alimentation (à valider)"
            }
        } catch { }
    }
    try {
        $fichier = New-Object IO.FileInfo (Join-Path ($env:SystemDrive + '\') 'hiberfil.sys')
        if ($fichier.Exists) {
            $v.FichierOctets = [double]$fichier.Length
            if ($null -eq $v.FichierPresent) { $v.FichierPresent = $true }
        } elseif ($null -eq $v.FichierPresent) { $v.FichierPresent = $false }
    } catch { }
    if ($null -eq $v.Hibernation) {
        try {
            $h = [Microsoft.Win32.Registry]::GetValue($p.CleAlimentation, 'HibernateEnabled', $null)
            if ($null -ne $h) { $v.Hibernation = ([int]$h -ne 0) }
        } catch { }
    }
    return $v
}

# powercfg.exe appelé uniquement avec des GUID ; aucune sortie texte (traduite) n'est analysée
function Invoke-VeiPowercfg {
    param([string[]]$Arguments)
    $exe = Join-Path $env:SystemRoot 'System32\powercfg.exe'
    $sortie = & $exe @Arguments 2>&1
    if ($LASTEXITCODE -eq 0) { return $true }
    Write-Log ('powercfg {0} : échec (code {1}) {2}' -f ($Arguments -join ' '), $LASTEXITCODE, (($sortie | Out-String).Trim()))
    return $false
}

# Bouton d'alimentation = veille prolongée (2). Valeurs d'origine sauvegardées une seule fois, avant toute écriture.
# Ne touche jamais à la veille prolongée elle-même (jamais de powercfg /hibernate).
function Set-VeiBoutonAlimentation {
    param([bool]$Batterie = $true, [bool]$Secteur = $false, [string]$Fichier)
    $p = Get-BilParametres
    $etat = Get-VeiEtat
    if (-not $etat.Schema) { Write-Log "Bouton d’alimentation : plan d’alimentation actif non lu ; rien n’est modifié."; return $false }
    if ($etat.Hibernation -eq $false) { Write-Log "Bouton d’alimentation : la veille prolongée n’est pas disponible sur cet appareil ; rien n’est modifié."; return $false }
    if (-not (Test-Path -LiteralPath $Fichier)) {
        if (($null -eq $etat.BoutonSecteur) -or ($null -eq $etat.BoutonBatterie)) {
            Write-Log "Bouton d’alimentation : valeurs d’origine illisibles, sauvegarde impossible ; rien n’est modifié."
            return $false
        }
        $origine = @{ Schema = [string]$etat.Schema; Secteur = [int]$etat.BoutonSecteur; Batterie = [int]$etat.BoutonBatterie; Date = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
        try {
            [IO.File]::WriteAllText($Fichier, (ConvertTo-Json -InputObject $origine -Depth 6), [Text.Encoding]::UTF8)
        } catch {
            Write-Log ("Bouton d’alimentation : sauvegarde impossible ({0}) ; rien n’est modifié." -f $_.Exception.Message)
            return $false
        }
        Write-Log ("Bouton d’alimentation : valeurs d’origine sauvegardées (secteur : {0} ; batterie : {1})." -f (Get-VeiLibelleAction $etat.BoutonSecteur), (Get-VeiLibelleAction $etat.BoutonBatterie))
    } else {
        # Sauvegarde existante : elle doit concerner le plan actif, sinon le retour en arrière serait faussé
        $existante = $null
        try { $existante = (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8) | ConvertFrom-Json } catch { }
        if ((-not $existante) -or ([string]$existante.Schema -ine [string]$etat.Schema)) {
            Write-Log "Bouton d’alimentation : la sauvegarde existante est illisible ou concerne un autre plan d’alimentation ; rien n’est modifié. Rétablissez d’abord le réglage d’origine."
            return $false
        }
    }
    $ok = $true
    if ($Batterie) { $ok = (Invoke-VeiPowercfg -Arguments @('/setdcvalueindex', $etat.Schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, '2')) -and $ok }
    if ($Secteur) { $ok = (Invoke-VeiPowercfg -Arguments @('/setacvalueindex', $etat.Schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, '2')) -and $ok }
    $ok = (Invoke-VeiPowercfg -Arguments @('/setactive', $etat.Schema)) -and $ok
    $apres = Get-VeiEtat
    Write-Log ("Bouton d’alimentation : sur secteur = {0} ; sur batterie = {1}. Retour en arrière : « Rétablir le réglage d’origine » (onglet Bilan, Batterie et veille) ou « Tout rétablir »." -f (Get-VeiLibelleAction $apres.BoutonSecteur), (Get-VeiLibelleAction $apres.BoutonBatterie))
    return $ok
}

function Restore-VeiBoutonAlimentation {
    param([string]$Fichier)
    $p = Get-BilParametres
    if (-not (Test-Path -LiteralPath $Fichier)) { Write-Log "Bouton d’alimentation : aucune sauvegarde, rien à rétablir."; return $false }
    $o = $null
    try { $o = (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8) | ConvertFrom-Json } catch { }
    if ((-not $o) -or (-not $o.Schema) -or ($null -eq $o.Secteur) -or ($null -eq $o.Batterie)) {
        Write-Log "Bouton d’alimentation : sauvegarde illisible ; rien n’est modifié. Réglage à la main : Paramètres > Système > Alimentation."
        return $false
    }
    $schema = [string]$o.Schema
    $ok = Invoke-VeiPowercfg -Arguments @('/setacvalueindex', $schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, ([string][int]$o.Secteur))
    $ok = (Invoke-VeiPowercfg -Arguments @('/setdcvalueindex', $schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, ([string][int]$o.Batterie))) -and $ok
    $actif = Get-VeiEtat
    if ($actif.Schema -and ([string]$actif.Schema -ieq $schema)) { $ok = (Invoke-VeiPowercfg -Arguments @('/setactive', $schema)) -and $ok }
    if ($ok) {
        Remove-Item -LiteralPath $Fichier -Force -ErrorAction SilentlyContinue
        Write-Log ("Bouton d’alimentation : réglage d’origine rétabli (secteur : {0} ; batterie : {1})." -f (Get-VeiLibelleAction ([int]$o.Secteur)), (Get-VeiLibelleAction ([int]$o.Batterie)))
    } else {
        Write-Log "Bouton d’alimentation : rétablissement incomplet ; la sauvegarde est conservée pour un nouvel essai."
    }
    return $ok
}

# ---------- Mémoire : fichier d'échange, charge de validation, compression, SysMain ----------
function Get-SysTexteDemarrage {
    param($Start, $Delayed)
    switch ([int]$Start) {
        2 { if ([int]$Delayed -eq 1) { return 'automatique (différé)' } else { return 'automatique' } }
        3 { return 'manuel' }
        4 { return 'désactivé' }
    }
    return 'inconnu'
}

function Get-SysMemoireEtat {
    $p = Get-BilParametres
    $m = @{ FichierAuto = $null; Fichiers = @(); Reglages = @(); PagingFiles = $null; TotalMo = $null; EngageeMo = $null; LimiteMo = $null
            Compression = $null; CompressionSource = ''; SysMainExiste = $null; SysMainEnCours = $null; SysMainStart = $null; SysMainDelayed = $null }
    try { $m.FichierAuto = [bool](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).AutomaticManagedPagefile } catch { }
    try {
        foreach ($u in @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction Stop)) {
            $m.Fichiers += @{ Nom = [string]$u.Name; AlloueMo = [double]$u.AllocatedBaseSize; UtiliseMo = [double]$u.CurrentUsage; PicMo = [double]$u.PeakUsage }
        }
    } catch { }
    try {
        foreach ($s in @(Get-CimInstance -ClassName Win32_PageFileSetting -ErrorAction Stop)) {
            $m.Reglages += @{ Nom = [string]$s.Name; InitialMo = [double]$s.InitialSize; MaximumMo = [double]$s.MaximumSize }
        }
    } catch { }
    try {
        $pf = [Microsoft.Win32.Registry]::GetValue($p.CleMemoire, 'PagingFiles', $null)
        if ($null -ne $pf) { $m.PagingFiles = @(@($pf) | ForEach-Object { [string]$_ }) }
    } catch { }
    try {
        $info = Get-InfoMemoire
        $m.TotalMo = $info.TotalMo
        $m.EngageeMo = $info.EngageeMo
        $m.LimiteMo = $info.LimiteEngagementMo
    } catch { }
    try {
        $agent = Get-MMAgent -ErrorAction Stop
        if ($null -ne $agent.MemoryCompression) { $m.Compression = [bool]$agent.MemoryCompression; $m.CompressionSource = 'Get-MMAgent' }
    } catch { }
    if ($null -eq $m.Compression) {
        try {
            $m.Compression = (@(Get-Process -Name 'MemCompression' -ErrorAction SilentlyContinue).Count -gt 0)
            $m.CompressionSource = 'présence du processus MemCompression (indice à valider)'
        } catch { }
    }
    try {
        $svc = Get-Service -Name 'SysMain' -ErrorAction Stop
        $m.SysMainExiste = $true
        $m.SysMainEnCours = ([string]$svc.Status -eq 'Running')
        $conf = Get-ConfigDemarrageService -Nom 'SysMain'
        if ($conf.Start -ge 0) { $m.SysMainStart = [int]$conf.Start; $m.SysMainDelayed = [int]$conf.Delayed }
    } catch { $m.SysMainExiste = $false }
    return $m
}

function Read-SysSauvegarde {
    param([string]$Fichier)
    $h = @{}
    if ($Fichier -and (Test-Path -LiteralPath $Fichier)) {
        try {
            $o = (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($o) { foreach ($prop in $o.PSObject.Properties) { $h[$prop.Name] = $prop.Value } }
        } catch { Write-Log ('Sauvegarde des réglages mémoire illisible : ' + $_.Exception.Message) }
    }
    return $h
}

function Save-SysSauvegarde {
    param([hashtable]$Sauvegarde, [string]$Fichier)
    if ($Sauvegarde.Count -eq 0) { Remove-Item -LiteralPath $Fichier -Force -ErrorAction SilentlyContinue; return }
    [IO.File]::WriteAllText($Fichier, (ConvertTo-Json -InputObject $Sauvegarde -Depth 6), [Text.Encoding]::UTF8)
}

# Retour au réglage d'usine n° 1 : fichier d'échange géré par le système (effet complet après redémarrage)
function Reset-SysFichierEchange {
    param([string]$Fichier)
    $p = Get-BilParametres
    try {
        $s = Read-SysSauvegarde -Fichier $Fichier
        if (-not $s.ContainsKey('FichierEchange')) {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            $pf = [Microsoft.Win32.Registry]::GetValue($p.CleMemoire, 'PagingFiles', $null)
            $s['FichierEchange'] = @{ Auto = [bool]$cs.AutomaticManagedPagefile; PagingFilesExiste = ($null -ne $pf)
                                      PagingFiles = @(@($pf) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ }) }
            Save-SysSauvegarde -Sauvegarde $s -Fichier $Fichier
            Write-Log ("Fichier d’échange : configuration d’origine sauvegardée ({0})." -f $Fichier)
        }
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop
        Write-Log "Fichier d’échange : gestion automatique par Windows rétablie (réglage d’usine). Effet complet au prochain redémarrage."
        return $true
    } catch {
        Write-Log ("Fichier d’échange : échec du retour au réglage d’usine ({0}). Rien d’autre n’a été modifié." -f $_.Exception.Message)
        return $false
    }
}

# Retour au réglage d'usine n° 2 : compression mémoire activée
function Reset-SysCompression {
    param([string]$Fichier)
    try {
        $s = Read-SysSauvegarde -Fichier $Fichier
        if (-not $s.ContainsKey('Compression')) {
            $actuel = $null
            try { $actuel = [bool](Get-MMAgent -ErrorAction Stop).MemoryCompression } catch { }
            if ($null -eq $actuel) { Write-Log "Compression mémoire : état d’origine illisible, sauvegarde impossible ; rien n’est modifié."; return $false }
            $s['Compression'] = @{ Active = $actuel }
            Save-SysSauvegarde -Sauvegarde $s -Fichier $Fichier
            Write-Log ("Compression mémoire : état d’origine sauvegardé ({0})." -f $Fichier)
        }
        Enable-MMAgent -MemoryCompression -ErrorAction Stop
        Write-Log "Compression mémoire : réactivée (réglage par défaut de Windows). Effet complet après redémarrage (indication communautaire)."
        return $true
    } catch {
        Write-Log ("Compression mémoire : échec de la réactivation ({0})." -f $_.Exception.Message)
        return $false
    }
}

# Retour au réglage d'usine n° 3 : service SysMain en démarrage automatique, démarré
function Reset-SysMain {
    param([string]$Fichier)
    try {
        $s = Read-SysSauvegarde -Fichier $Fichier
        if (-not $s.ContainsKey('SysMain')) {
            $conf = Get-ConfigDemarrageService -Nom 'SysMain'
            if ($conf.Start -lt 0) { Write-Log "Service SysMain introuvable ; rien n’est modifié."; return $false }
            $s['SysMain'] = @{ Start = [int]$conf.Start; Delayed = [int]$conf.Delayed }
            Save-SysSauvegarde -Sauvegarde $s -Fichier $Fichier
            Write-Log ("Service SysMain : configuration d’origine sauvegardée ({0})." -f $Fichier)
        }
        $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
        $sortie = & $sc config SysMain start= auto 2>&1
        if ($LASTEXITCODE -ne 0) { Write-Log ('Service SysMain : échec du changement de démarrage ({0}).' -f (($sortie | Out-String).Trim())); return $false }
        try { Start-Service -Name 'SysMain' -ErrorAction Stop } catch { Write-Log ('Service SysMain : démarrage différé au prochain redémarrage ({0}).' -f $_.Exception.Message) }
        Write-Log "Service SysMain : démarrage automatique rétabli (réglage par défaut de Windows)."
        return $true
    } catch {
        Write-Log ("Service SysMain : échec du retour au réglage d’usine ({0})." -f $_.Exception.Message)
        return $false
    }
}

# Annule les retours au réglage d'usine : remet chaque élément sauvegardé dans son état d'avant l'Optimiseur
function Restore-SysMemoire {
    param([string]$Fichier)
    $p = Get-BilParametres
    $s = Read-SysSauvegarde -Fichier $Fichier
    if ($s.Count -eq 0) { Write-Log 'Mémoire : aucune sauvegarde, rien à rétablir.'; return $false }
    $echecs = 0
    if ($s.ContainsKey('FichierEchange')) {
        $o = $s['FichierEchange']
        try {
            if (-not [bool]$o.Auto) {
                $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
                Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $false } -ErrorAction Stop
                if ([bool]$o.PagingFilesExiste) {
                    $valeurs = [string[]]@(@($o.PagingFiles) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
                    [Microsoft.Win32.Registry]::SetValue($p.CleMemoire, 'PagingFiles', $valeurs, [Microsoft.Win32.RegistryValueKind]::MultiString)
                }
                Write-Log "Fichier d’échange : configuration d’origine rétablie (effet au prochain redémarrage)."
            } else {
                Write-Log "Fichier d’échange : la gestion automatique était déjà la configuration d’origine."
            }
            $s.Remove('FichierEchange')
        } catch { $echecs++; Write-Log ("Fichier d’échange : rétablissement impossible ({0})." -f $_.Exception.Message) }
    }
    if ($s.ContainsKey('Compression')) {
        try {
            if (-not [bool]$s['Compression'].Active) {
                Disable-MMAgent -MemoryCompression -ErrorAction Stop
                Write-Log "Compression mémoire : état d’origine rétabli (désactivée)."
            } else {
                Write-Log "Compression mémoire : elle était déjà active à l’origine."
            }
            $s.Remove('Compression')
        } catch { $echecs++; Write-Log ("Compression mémoire : rétablissement impossible ({0})." -f $_.Exception.Message) }
    }
    if ($s.ContainsKey('SysMain')) {
        $o = $s['SysMain']
        $mode = $null
        switch ([int]$o.Start) {
            2 { if ([int]$o.Delayed -eq 1) { $mode = 'delayed-auto' } else { $mode = 'auto' } }
            3 { $mode = 'demand' }
            4 { $mode = 'disabled' }
        }
        if ($mode) {
            $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
            $sortie = & $sc config SysMain start= $mode 2>&1
            if ($LASTEXITCODE -eq 0) {
                if ($mode -eq 'disabled') { Stop-Service -Name 'SysMain' -Force -ErrorAction SilentlyContinue }
                Write-Log ("Service SysMain : démarrage d’origine rétabli ({0})." -f $mode)
                $s.Remove('SysMain')
            } else { $echecs++; Write-Log ('Service SysMain : rétablissement impossible ({0}).' -f (($sortie | Out-String).Trim())) }
        } else { $echecs++; Write-Log 'Service SysMain : configuration sauvegardée non reconnue ; rien n''est modifié.' }
    }
    try { Save-SysSauvegarde -Sauvegarde $s -Fichier $Fichier } catch { Write-Log ('Sauvegarde mémoire non mise à jour : ' + $_.Exception.Message) }
    Write-Log 'Redémarrez la console pour appliquer complètement ces changements.'
    return ($echecs -eq 0)
}

# ---------- Réglages Windows pour le jeu (lecture seule, emplacements communautaires à valider) ----------
function Get-SysReglagesJeu {
    $p = Get-BilParametres
    $r = @{ ModeJeu = $null; Hags = $null; DirectX = $null; FenetreOptim = $null; Vrr = $null }
    try { $v = [Microsoft.Win32.Registry]::GetValue($p.CleModeJeu, 'AutoGameModeEnabled', $null); if ($null -ne $v) { $r.ModeJeu = [int]$v } } catch { }
    try { $v = [Microsoft.Win32.Registry]::GetValue($p.CleHags, 'HwSchMode', $null); if ($null -ne $v) { $r.Hags = [int]$v } } catch { }
    try {
        $v = [Microsoft.Win32.Registry]::GetValue($p.CleDirectX, 'DirectXUserGlobalSettings', $null)
        if ($null -ne $v) {
            $r.DirectX = [string]$v
            if ($r.DirectX -match 'SwapEffectUpgradeEnable=(\d)') { $r.FenetreOptim = [int]$matches[1] }
            if ($r.DirectX -match 'VRROptimizeEnable=(\d)') { $r.Vrr = [int]$matches[1] }
        }
    } catch { }
    return $r
}

# ---------- Versions ----------
function Get-BilVersionPaquet {
    param([string]$Nom, [string]$Prefere = '')
    $paquets = @()
    try { $paquets = @(Get-AppxPackage -Name $Nom -ErrorAction Stop) } catch { }
    # Paquet installé pour un autre compte (session administrateur différente) : recherche pour tous les comptes
    if ($paquets.Count -eq 0) { try { $paquets = @(Get-AppxPackage -Name $Nom -AllUsers -ErrorAction Stop) } catch { } }
    if ($Prefere) {
        $exacts = @($paquets | Where-Object { [string]$_.Name -match $Prefere })
        if ($exacts.Count -gt 0) { $paquets = $exacts }
    }
    $meilleur = $null
    $meilleureVersion = $null
    foreach ($pk in $paquets) {
        $ver = $null
        try { $ver = [version][string]$pk.Version } catch { }
        if (($null -eq $meilleur) -or ($ver -and $meilleureVersion -and ($ver -gt $meilleureVersion))) { $meilleur = $pk; $meilleureVersion = $ver }
    }
    if ($meilleur) { return @{ Nom = [string]$meilleur.Name; Version = [string]$meilleur.Version } }
    return $null
}

# Repli : logiciel classique déclaré dans les clés de désinstallation (64 et 32 bits)
function Get-BilVersionLogiciel {
    param([string]$Motif)
    foreach ($sousCle in @('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        $cle = $null
        try {
            $cle = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sousCle, $false)
            if (-not $cle) { continue }
            foreach ($n in $cle.GetSubKeyNames()) {
                $sous = $null
                try {
                    $sous = $cle.OpenSubKey($n, $false)
                    if (-not $sous) { continue }
                    $nom = [string]$sous.GetValue('DisplayName', '')
                    $version = [string]$sous.GetValue('DisplayVersion', '')
                    if ($nom -and $version -and ($nom -match $Motif)) { return @{ Nom = $nom; Version = $version } }
                } catch { } finally { if ($sous) { $sous.Close() } }
            }
        } catch { } finally { if ($cle) { $cle.Close() } }
    }
    return $null
}

# Version « AMD Software » écrite par le pilote dans la classe des cartes graphiques (valeur à valider sur la console)
function Get-BilVersionRadeon {
    $p = Get-BilParametres
    $resultat = $null
    $cle = $null
    try {
        $cle = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($p.CleClasseAffichage, $false)
        if ($cle) {
            foreach ($n in $cle.GetSubKeyNames()) {
                if ($n -notmatch '^\d{4}$') { continue }
                $sous = $null
                try {
                    $sous = $cle.OpenSubKey($n, $false)
                    if ($sous) {
                        $valeur = $sous.GetValue('RadeonSoftwareVersion', $null)
                        if ($valeur) { $resultat = ([string]$valeur).Trim() }
                    }
                } catch { } finally { if ($sous) { $sous.Close() } }
                if ($resultat) { break }
            }
        }
    } catch { } finally { if ($cle) { $cle.Close() } }
    return $resultat
}

function Get-SysVersions {
    $p = Get-BilParametres
    $v = @{ Build = $null; BuildComplet = ''; VersionAffichee = ''; Systeme = 'Windows'; Acse = $null; Xbox = $null; GameBar = $null
            Bios = ''; BiosNumero = $null; Radeon = $null }
    $cv = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    try {
        $b = [Microsoft.Win32.Registry]::GetValue($cv, 'CurrentBuild', $null)
        if ($b) { $v.Build = [int]$b }
        $u = [Microsoft.Win32.Registry]::GetValue($cv, 'UBR', $null)
        $v.VersionAffichee = [string][Microsoft.Win32.Registry]::GetValue($cv, 'DisplayVersion', '')
        if ($null -ne $v.Build) {
            $v.BuildComplet = [string]$v.Build
            if ($null -ne $u) { $v.BuildComplet += ('.' + [string]$u) }
        }
    } catch { }
    if ($null -eq $v.Build) { try { $v.Build = [int][Environment]::OSVersion.Version.Build; $v.BuildComplet = [string]$v.Build } catch { } }
    try { $v.Systeme = [string](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption } catch { }
    try {
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
        $v.Bios = ([string]$bios.SMBIOSBIOSVersion).Trim()
        # Forme attendue « RC73XA.317 » (à valider) : numéro = trois derniers chiffres
        if ($v.Bios -match '(\d{3})\s*$') { $v.BiosNumero = [int]$matches[1] }
    } catch { }
    $v.Acse = Get-BilVersionPaquet -Nom $p.PaquetAcse -Prefere $p.PaquetAcsePrefere
    if (-not $v.Acse) { $v.Acse = Get-BilVersionLogiciel -Motif $p.LogicielAcse }
    $v.Xbox = Get-BilVersionPaquet -Nom $p.PaquetXbox
    $v.GameBar = Get-BilVersionPaquet -Nom $p.PaquetGameBar
    $v.Radeon = Get-BilVersionRadeon
    return $v
}

# ---------- Écran et cartes graphiques ----------
function Get-EcrCartes {
    $liste = @()
    foreach ($c in @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)) {
        $date = $null
        try { if ($c.DriverDate) { $date = [datetime]$c.DriverDate } } catch { }
        $frequence = $null
        if ($c.CurrentRefreshRate) { $frequence = [int]$c.CurrentRefreshRate }
        $liste += @{ Nom = ([string]$c.Name).Trim(); Version = [string]$c.DriverVersion; Date = $date; Frequence = $frequence
                     Largeur = $c.CurrentHorizontalResolution; Hauteur = $c.CurrentVerticalResolution
                     Amd = ([string]$c.Name -match '(?i)AMD|Radeon') }
    }
    return $liste
}

# Carte graphique principale : AMD active en priorité, sinon la première carte active, sinon la première
function Get-EcrCartePrincipale {
    param([object[]]$Cartes)
    $cartes = @($Cartes | Where-Object { $null -ne $_ })
    $choix = @($cartes | Where-Object { $_.Amd -and $_.Frequence }) | Select-Object -First 1
    if (-not $choix) { $choix = @($cartes | Where-Object { $_.Frequence }) | Select-Object -First 1 }
    if (-not $choix) { $choix = @($cartes | Where-Object { $_.Amd }) | Select-Object -First 1 }
    if (-not $choix) { $choix = $cartes | Select-Object -First 1 }
    return $choix
}

# ---------- Lecteurs ----------
function Get-BilDisques {
    $liste = @()
    $systeme = [string]$env:SystemDrive
    foreach ($d in @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=2 OR DriveType=3' -ErrorAction Stop)) {
        $e = @{ Lettre = [string]$d.DeviceID; Type = [int]$d.DriveType; Fs = [string]$d.FileSystem; Libre = [double]$d.FreeSpace
                Taille = [double]$d.Size; Nom = [string]$d.VolumeName; Systeme = ([string]$d.DeviceID -ieq $systeme); Bus = ''; Carte = $false }
        # Un lecteur de carte peut se déclarer « fixe » : type de bus lu pour les lecteurs fixes autres que le système
        if ((-not $e.Systeme) -and ($e.Type -eq 3) -and $e.Lettre) {
            try { $e.Bus = [string](Get-Partition -DriveLetter ($e.Lettre.TrimEnd(':')) -ErrorAction Stop | Get-Disk -ErrorAction Stop | Select-Object -First 1).BusType } catch { }
        }
        $e.Carte = ($e.Type -eq 2) -or (@('SD', '12', 'MMC', '13') -contains $e.Bus)
        $liste += $e
    }
    return $liste
}

# ---------- Intégrité de la mémoire (information neutre) ----------
function Get-BilHvci {
    $p = Get-BilParametres
    $h = @{ Config = $null; Active = $null }
    try { $v = [Microsoft.Win32.Registry]::GetValue($p.CleHvci, 'Enabled', $null); if ($null -ne $v) { $h.Config = ([int]$v -eq 1) } } catch { }
    try {
        $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        $h.Active = (@($dg.SecurityServicesRunning) -contains 2)
    } catch { }
    return $h
}

# ---------- Collecte complète (tâche de fond du bilan) ----------
function Get-BilDonnees {
    $d = @{ Date = (Get-Date); Xbox = @{}; Batterie = @{}; Veille = @{}; Memoire = @{}; Reglages = @{}; Versions = @{}
            Cartes = @(); Ecrans = $null; Disques = @(); Hvci = @{}; Erreurs = @() }
    try { $d.Xbox = Get-XbmEtatBrut } catch { $d.Erreurs += ('mode Xbox : ' + $_.Exception.Message) }
    try { $d.Batterie = Get-BatEtat } catch { $d.Erreurs += ('batterie : ' + $_.Exception.Message) }
    try { $d.Veille = Get-VeiEtat } catch { $d.Erreurs += ('veille : ' + $_.Exception.Message) }
    try { $d.Memoire = Get-SysMemoireEtat } catch { $d.Erreurs += ('mémoire : ' + $_.Exception.Message) }
    try { $d.Reglages = Get-SysReglagesJeu } catch { $d.Erreurs += ('réglages : ' + $_.Exception.Message) }
    try { $d.Versions = Get-SysVersions } catch { $d.Erreurs += ('versions : ' + $_.Exception.Message) }
    try { $d.Cartes = @(Get-EcrCartes) } catch { $d.Erreurs += ('cartes graphiques : ' + $_.Exception.Message) }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $d.Ecrans = @([System.Windows.Forms.Screen]::AllScreens).Count
    } catch { }
    try { $d.Disques = @(Get-BilDisques) } catch { $d.Erreurs += ('lecteurs : ' + $_.Exception.Message) }
    try { $d.Hvci = Get-BilHvci } catch { $d.Erreurs += ('intégrité de la mémoire : ' + $_.Exception.Message) }
    foreach ($erreur in $d.Erreurs) { Write-Log ('Bilan : lecture impossible, ' + $erreur) }
    return $d
}

# ---------- Contrôles (lignes affichées) ----------
function Get-BilLignesXbox {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $x = $Donnees.Xbox
    if (-not $x) { $x = @{} }
    $console = Test-BilConsole $Contexte
    $conf = 'non lue'
    if ($x.Configure -eq $true) { $conf = 'oui' } elseif ($x.Configure -eq $false) { $conf = 'non' }
    $suite = (" Mode configuré (registre, emplacement relevé par une source communautaire, à valider) : {0}.{1}" -f $conf, (Get-BilNoteCompte $Contexte))
    if ($x.Actif -eq $true) {
        return (New-BilLigne -Id 'XboxMode' -Nom 'Mode Xbox' -Etat 'Bon' -Detail ("Actif en ce moment (fonction Windows documentée ; lecture à valider sur la console)." + $suite) -Groupes @('Avant') -Ordre 10 -Action 'OngletXbm' -ActionLibelle 'Voir le mode Xbox')
    }
    if ($x.Actif -eq $false) {
        if ($x.Configure -eq $true) {
            return (New-BilLigne -Id 'XboxMode' -Nom 'Mode Xbox' -Etat 'À voir' -Detail ("Configuré mais inactif en ce moment (bureau Windows). Pour retrouver ses optimisations (jusqu’à 2 Go de mémoire rendus aux jeux selon ASUS), redémarrez la console avant une longue session." + $suite) -Groupes @('Avant') -Ordre 10 -Action 'Redemarrer' -ActionLibelle 'Redémarrer' -Conseil "Redémarrez la console avant une longue session : le mode Xbox rend de la mémoire aux jeux.")
        }
        $etat = 'Information'
        if ($console) { $etat = 'À voir' }
        return (New-BilLigne -Id 'XboxMode' -Nom 'Mode Xbox' -Etat $etat -Detail ("Inactif. Réglage : Paramètres > Jeux > Mode Xbox (application d’accueil, entrée en mode Xbox au démarrage)." + $suite) -Groupes @('Avant') -Ordre 10 -Action 'OngletXbm' -ActionLibelle 'Voir le mode Xbox' -Conseil 'Activez le mode Xbox : Paramètres > Jeux > Mode Xbox.')
    }
    return (New-BilLigne -Id 'XboxMode' -Nom 'Mode Xbox' -Etat 'Information' -Detail ("État non lisible : la fonction Windows du mode Xbox est absente (Windows antérieur à 24H2 ou appareil sans mode Xbox)." + $suite) -Groupes @('Avant') -Ordre 10 -Action 'OngletXbm' -ActionLibelle 'Voir le mode Xbox')
}

function Get-BilLignesBatterie {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $b = $Donnees.Batterie
    if (-not $b) { $b = @{} }
    $console = Test-BilConsole $Contexte
    $lignes = @()
    if ($b.Presente -eq $false) {
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat 'Information' -Detail 'Aucune batterie détectée : contrôle sans objet.' -Groupes @('Avant') -Ordre 20
        $lignes += New-BilLigne -Id 'LimiteCharge' -Nom 'Limite de charge à 80 %' -Etat 'Information' -Detail 'Aucune batterie détectée.' -Groupes @('Avant') -Ordre 21
        return $lignes
    }
    $niveau = 'niveau non lu'
    if ($null -ne $b.Pourcentage) { $niveau = ('{0} %' -f [int]$b.Pourcentage) }
    $flux = ''
    if ($b.Decharge -eq $true) {
        if ($b.DechargeW) { $flux = (', décharge de {0:N1} W' -f $b.DechargeW) } else { $flux = ', en décharge' }
    } elseif ($b.EnCharge -eq $true) {
        if ($b.ChargeW) { $flux = (', charge à {0:N1} W' -f $b.ChargeW) } else { $flux = ', en charge' }
    } elseif ($b.Secteur -eq $true) { $flux = ', ni en charge ni en décharge' }
    # Secteur et décharge
    if (($b.Secteur -eq $true) -and ($b.Decharge -eq $true)) {
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat 'À corriger' -Detail ("Sur secteur, mais la batterie se décharge ({0}{1}) : le chargeur ou la station ne fournit pas assez. Utilisez le chargeur 65 W d’origine ou une alimentation USB-PD d’au moins 65 W (conseil ASUS). Relevé instantané : refaites le bilan pendant une partie pour confirmer." -f $niveau, $flux) -Groupes @('Avant') -Ordre 20 -Action 'OngletBatVei' -ActionLibelle 'Voir la batterie' -Conseil "Le chargeur ne suffit pas. Utilisez le chargeur 65 W d’origine, ou un chargeur USB-PD (norme de charge USB) d’au moins 65 W."
    } elseif ($b.Secteur -eq $true) {
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat 'Bon' -Detail ("Sur secteur ({0}{1})." -f $niveau, $flux) -Groupes @('Avant') -Ordre 20
    } elseif ($b.Secteur -eq $false) {
        $etat = 'Information'
        $texte = ("Sur batterie ({0}{1})." -f $niveau, $flux)
        if ($console) { $etat = 'À voir'; $texte += " Le palier de 35 W du mode Turbo n’existe que sur secteur ; branchez la console pour une longue session." }
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat $etat -Detail $texte -Groupes @('Avant') -Ordre 20 -Conseil "Branchez la console pour une longue session : le palier de 35 W du mode Turbo n’existe que sur secteur."
    } else {
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat 'Information' -Detail ("État du secteur non lu ({0})." -f $niveau) -Groupes @('Avant') -Ordre 20
    }
    # Limite de charge : déduction sur un relevé instantané (aucune lecture directe du réglage ASUS)
    $pct = $b.Pourcentage
    $etat = 'Information'
    $action = 'OngletBatVei'
    $conseilLimite = "Si la console reste presque toujours branchée, activez la limite à 80 % dans Armoury Crate SE (conseil ASUS)."
    if (($null -eq $pct) -or ($null -eq $b.Secteur)) {
        $texte = 'Niveau ou secteur non lu : conclusion impossible.'
    } elseif ($b.Secteur -eq $false) {
        $texte = 'Sur batterie : conclusion impossible. Refaites le bilan sur secteur.'
    } elseif (($b.EnCharge -ne $true) -and ($pct -ge $p.LimiteChargeBas) -and ($pct -le $p.LimiteChargeHaut)) {
        $etat = 'Bon'
        $texte = ("Limite probablement active (déduction : sur secteur, {0} %, pas de charge en cours)." -f $pct)
    } elseif ($pct -ge $p.ChargePleine) {
        $etat = 'À voir'
        $texte = ("Batterie à {0} % sur secteur : la limite à 80 % (Battery Care Mode) semble inactive, sauf charge complète ponctuelle demandée (24 h). Pour un usage presque toujours branché, ASUS conseille cette limite." -f $pct)
    } elseif (($b.EnCharge -eq $true) -and ($pct -gt $p.LimiteChargeHaut)) {
        $etat = 'À voir'
        $texte = ("En charge au-delà de 80 % ({0} %) : la limite semble inactive." -f $pct)
    } else {
        $texte = ("Sur secteur, {0} %{1} : conclusion impossible pour l’instant (la limite se reconnaît à une batterie stable vers 80 %, sans charge)." -f $pct, $flux)
    }
    if (-not $console) { $etat = 'Information'; $texte += ' Réglage propre aux consoles ROG Ally (Armoury Crate SE).' }
    $lignes += New-BilLigne -Id 'LimiteCharge' -Nom 'Limite de charge à 80 %' -Etat $etat -Detail $texte -Groupes @('Avant') -Ordre 21 -Action $action -ActionLibelle 'Voir la batterie' -Conseil $conseilLimite
    return $lignes
}

function Get-BilLignesVersions {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $v = $Donnees.Versions
    if (-not $v) { $v = @{} }
    $console = Test-BilConsole $Contexte
    $reference = (" Référence au {0} : une version plus récente peut exister." -f $p.DateReferences)
    $groupes = @('Avant', 'SysVersions')
    $lignes = @()
    # Windows
    if ($null -ne $v.Build) {
        $nom = ('{0} {1}, build {2}' -f $v.Systeme, $v.VersionAffichee, $v.BuildComplet).Trim()
        if ([int]$v.Build -ge $p.BuildMinimum) {
            $lignes += New-BilLigne -Id 'VerWindows' -Nom 'Windows' -Etat 'Bon' -Detail ($nom + ' : au moins 24H2, minimum demandé par le mode Xbox et les shaders précompilés.' + $reference) -Groupes $groupes -Ordre 30 -Action 'WindowsUpdate' -ActionLibelle 'Ouvrir Windows Update'
        } else {
            $lignes += New-BilLigne -Id 'VerWindows' -Nom 'Windows' -Etat 'À corriger' -Detail ($nom + ' : antérieur à 24H2. Le mode Xbox et les shaders précompilés demandent Windows 11 24H2 au moins : passez par Windows Update.') -Groupes $groupes -Ordre 30 -Action 'WindowsUpdate' -ActionLibelle 'Ouvrir Windows Update' -Conseil 'Mettez Windows à jour (24H2 au minimum) avec Windows Update.'
        }
    } else {
        $lignes += New-BilLigne -Id 'VerWindows' -Nom 'Windows' -Etat 'Information' -Detail 'Version de Windows non lue.' -Groupes $groupes -Ordre 30
    }
    # Armoury Crate SE (version du paquet Windows : correspondance avec le numéro affiché par ASUS à valider)
    $notePaquet = ' Version lue : celle du paquet Windows (correspondance avec le numéro affiché par ASUS à valider).'
    if ($v.Acse) {
        $verA = $null
        try { $verA = [version]$v.Acse.Version } catch { }
        if ($verA -and ($verA -lt [version]$p.AcseMinimum)) {
            $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'À corriger' -Detail (("Version {0} : antérieure à 2.2.6.0, qui corrige des réglages SPL du mode Manuel mal appliqués (source secondaire). Mise à jour : Armoury Crate SE > Centre de mise à jour." -f $v.Acse.Version) + $notePaquet) -Groupes $groupes -Ordre 31 -Conseil 'Mettez à jour Armoury Crate SE : Armoury Crate SE > Centre de mise à jour.'
        } elseif ($verA) {
            $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'Bon' -Detail (("Version {0} : au moins 2.2.6.0 (correctif des réglages SPL du mode Manuel). Référence : {1}." -f $v.Acse.Version, $p.AcseReference) + $notePaquet + $reference) -Groupes $groupes -Ordre 31
        } else {
            $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'Information' -Detail ("Version « {0} » : format non reconnu." -f $v.Acse.Version) -Groupes $groupes -Ordre 31
        }
    } elseif ($console) {
        $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'À voir' -Detail 'Non trouvé parmi les applications installées (nom de paquet à valider sur la console). Il pilote la puissance, la ventilation et les mises à jour de la console.' -Groupes $groupes -Ordre 31 -Conseil "Vérifiez qu’Armoury Crate SE est installé : il pilote la puissance, la ventilation et les mises à jour."
    } else {
        $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'Information' -Detail 'Non trouvé (sans objet hors console ROG).' -Groupes $groupes -Ordre 31
    }
    # BIOS
    if ($v.Bios) {
        if (-not $console) {
            $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'Information' -Detail ("Version {0} (références de la ROG Xbox Ally X sans objet sur cet appareil)." -f $v.Bios) -Groupes $groupes -Ordre 32
        } elseif ($null -ne $v.BiosNumero) {
            if ([int]$v.BiosNumero -lt $p.BiosMinimum) {
                $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'À voir' -Detail ("Version {0} : antérieure au BIOS 317 (30/04/2026), qui améliore le réglage des cœurs P et E (source secondaire) ; prérequis avant d’essayer de désactiver des cœurs. Mise à jour : Armoury Crate SE > Centre de mise à jour, chargeur branché, sans éteindre la console." -f $v.Bios) -Groupes $groupes -Ordre 32 -Conseil 'Mettez à jour le BIOS (logiciel interne de la console), chargeur branché : Armoury Crate SE > Centre de mise à jour.'
            } else {
                $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'Bon' -Detail (("Version {0} : au moins 317. Référence : {1}." -f $v.Bios, $p.BiosReference) + $reference) -Groupes $groupes -Ordre 32
            }
        } else {
            $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'Information' -Detail ("Version « {0} » : numéro non reconnu (forme à valider sur la console)." -f $v.Bios) -Groupes $groupes -Ordre 32
        }
    } else {
        $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'Information' -Detail 'Version du BIOS non lue.' -Groupes $groupes -Ordre 32
    }
    # Pilote graphique
    $carte = Get-EcrCartePrincipale -Cartes @($Donnees.Cartes)
    if ($carte) {
        $date = ''
        if ($carte.Date) { $date = (', daté du {0:dd/MM/yyyy}' -f $carte.Date) }
        $radeon = ''
        if ($v.Radeon) { $radeon = (' ; version AMD Software lue dans le registre : {0} (emplacement à valider)' -f $v.Radeon) }
        $texte = ('{0} : version {1}{2}{3}.' -f $carte.Nom, $carte.Version, $date, $radeon)
        if ($console -and $carte.Amd -and $carte.Date -and ($carte.Date -lt $p.PiloteDateReference)) {
            $lignes += New-BilLigne -Id 'VerPilote' -Nom 'Pilote graphique' -Etat 'À voir' -Detail ($texte + ' Antérieur à la référence (pilote officiel daté du 10/10/2026, source secondaire) : vérifiez Armoury Crate SE > Centre de mise à jour.' + $reference) -Groupes $groupes -Ordre 33 -Conseil 'Cherchez un pilote graphique plus récent : Armoury Crate SE > Centre de mise à jour.'
        } elseif ($console -and $carte.Amd) {
            $lignes += New-BilLigne -Id 'VerPilote' -Nom 'Pilote graphique' -Etat 'Information' -Detail ($texte + " Référence : pilote officiel daté du 10/10/2026 (source secondaire) ; pilote d’aperçu avec FSR 4.1 proposé depuis le 23/10/2026 (Centre de mise à jour, mises à jour en aperçu)." + $reference) -Groupes $groupes -Ordre 33
        } else {
            $lignes += New-BilLigne -Id 'VerPilote' -Nom 'Pilote graphique' -Etat 'Information' -Detail $texte -Groupes $groupes -Ordre 33
        }
    } else {
        $lignes += New-BilLigne -Id 'VerPilote' -Nom 'Pilote graphique' -Etat 'Information' -Detail 'Pilote graphique non lu.' -Groupes $groupes -Ordre 33
    }
    # Application Xbox et Game Bar (onglet Système seulement)
    $applis = @(
        @{ Id = 'VerXbox'; Nom = 'Application Xbox'; Valeur = $v.Xbox; Ordre = 34 },
        @{ Id = 'VerGameBar'; Nom = 'Game Bar'; Valeur = $v.GameBar; Ordre = 35 }
    )
    foreach ($a in $applis) {
        if ($a.Valeur) {
            $lignes += New-BilLigne -Id $a.Id -Nom $a.Nom -Etat 'Information' -Detail ('Version {0} (Microsoft Store ; aucun numéro de référence publié). Mises à jour : Microsoft Store, Bibliothèque.' -f $a.Valeur.Version) -Groupes @('SysVersions') -Ordre $a.Ordre -Action 'StoreMaj' -ActionLibelle 'Ouvrir le Microsoft Store'
        } else {
            $etat = 'Information'
            if ($console) { $etat = 'À voir' }
            $lignes += New-BilLigne -Id $a.Id -Nom $a.Nom -Etat $etat -Detail "Non trouvée parmi les applications installées. Le mode Xbox, le Game Pass et le Command Center d’Armoury Crate (widget de la Game Bar) en dépendent." -Groupes @('SysVersions') -Ordre $a.Ordre -Action 'StoreMaj' -ActionLibelle 'Ouvrir le Microsoft Store'
        }
    }
    return $lignes
}

function Get-BilLignesDisques {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $disques = @($Donnees.Disques | Where-Object { $null -ne $_ })
    $lignes = @()
    $sys = @($disques | Where-Object { $_.Systeme }) | Select-Object -First 1
    if ($sys -and ($sys.Taille -gt 0)) {
        $libreGo = $sys.Libre / 1GB
        $texte = ('{0} : {1} libres sur {2} ({3:N0} %).' -f $sys.Lettre, (Format-Taille $sys.Libre), (Format-Taille $sys.Taille), (100 * $sys.Libre / $sys.Taille))
        if ($libreGo -lt $p.DisqueSystemeCritiqueGo) {
            $lignes += New-BilLigne -Id 'DisqueSysteme' -Nom 'Disque système' -Etat 'À corriger' -Detail ($texte + " Trop peu de place pour les mises à jour de Windows et des jeux : libérez de l’espace (onglet Nettoyage, Paramètres > Stockage).") -Groupes @('Avant') -Ordre 40 -Action 'ParamStockage' -ActionLibelle 'Ouvrir le stockage' -Conseil "Libérez de l’espace sur le disque système : onglet Nettoyage ou Paramètres > Stockage."
        } elseif ($libreGo -lt $p.DisqueSystemeAvertGo) {
            $lignes += New-BilLigne -Id 'DisqueSysteme' -Nom 'Disque système' -Etat 'À voir' -Detail ($texte + ' Espace à surveiller (seuil indicatif de 30 Go, sans source).') -Groupes @('Avant') -Ordre 40 -Action 'ParamStockage' -ActionLibelle 'Ouvrir le stockage' -Conseil 'Il reste peu de place sur le disque système : pensez à en libérer.'
        } else {
            $lignes += New-BilLigne -Id 'DisqueSysteme' -Nom 'Disque système' -Etat 'Bon' -Detail $texte -Groupes @('Avant') -Ordre 40
        }
    } else {
        $lignes += New-BilLigne -Id 'DisqueSysteme' -Nom 'Disque système' -Etat 'Information' -Detail 'Espace libre non lu.' -Groupes @('Avant') -Ordre 40
    }
    $n = 0
    foreach ($e in @($disques | Where-Object { (-not $_.Systeme) -and ($_.Taille -gt 0) })) {
        $n++
        if ($n -gt 6) { break }
        $type = 'disque'
        if ($e.Carte) { $type = 'carte ou lecteur amovible' } elseif (($e.Bus -eq 'USB') -or ($e.Bus -eq '7')) { $type = 'disque USB' }
        $texte = ('{0} ({1}, {2}) : {3} libres sur {4}.' -f $e.Lettre, $type, $e.Fs, (Format-Taille $e.Libre), (Format-Taille $e.Taille))
        if (($e.Libre / 1GB) -lt $p.AutreDisqueAvertGo) {
            $lignes += New-BilLigne -Id ('Disque' + $e.Lettre) -Nom ('Lecteur ' + $e.Lettre) -Etat 'À voir' -Detail ($texte + ' Peu de place pour installer ou mettre à jour des jeux.') -Groupes @('Avant') -Ordre (40 + $n) -Action 'ParamStockage' -ActionLibelle 'Ouvrir le stockage' -Conseil "Libérez de l’espace sur ce lecteur pour installer ou mettre à jour des jeux."
        } else {
            $lignes += New-BilLigne -Id ('Disque' + $e.Lettre) -Nom ('Lecteur ' + $e.Lettre) -Etat 'Bon' -Detail $texte -Groupes @('Avant') -Ordre (40 + $n)
        }
    }
    # Carte microSD : NTFS exigé par ASUS pour y installer des jeux (13/10/2026)
    $cartes = @($disques | Where-Object { $_.Carte -and ($_.Taille -gt 0) })
    if ($cartes.Count -eq 0) {
        $lignes += New-BilLigne -Id 'CarteNtfs' -Nom 'Carte microSD' -Etat 'Information' -Detail 'Aucune carte microSD ni lecteur amovible détecté.' -Groupes @('Avant') -Ordre 48
    } else {
        foreach ($c in $cartes) {
            if ($c.Fs -eq 'NTFS') {
                $lignes += New-BilLigne -Id ('Carte' + $c.Lettre) -Nom ('Carte ' + $c.Lettre) -Etat 'Bon' -Detail 'Système de fichiers NTFS : format exigé par ASUS pour installer des jeux sur carte microSD.' -Groupes @('Avant') -Ordre 48
            } else {
                $lignes += New-BilLigne -Id ('Carte' + $c.Lettre) -Nom ('Carte ' + $c.Lettre) -Etat 'À voir' -Detail ("Système de fichiers {0} : ASUS exige NTFS pour y installer des jeux. Le formatage efface toute la carte : sauvegardez son contenu avant." -f $c.Fs) -Groupes @('Avant') -Ordre 48 -Action 'ParamDisques' -ActionLibelle 'Ouvrir Disques et volumes' -Conseil "Pour y installer des jeux, formatez-la en NTFS (format de disque de Windows). Le formatage efface tout : sauvegardez d’abord son contenu."
            }
        }
    }
    return $lignes
}

function Get-BilLignesMemoire {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $m = $Donnees.Memoire
    if (-not $m) { $m = @{} }
    $lignes = @()
    # Fichier d'échange (Microsoft, 12/02/2026 : géré par le système = réglage d'usine ; ne jamais le désactiver)
    $fichiers = @($m.Fichiers | Where-Object { $null -ne $_ })
    $reglages = @($m.Reglages | Where-Object { $null -ne $_ })
    $detailFichiers = ''
    if ($fichiers.Count -gt 0) {
        $detailFichiers = ' Fichiers : ' + (@($fichiers | ForEach-Object { "{0} ({1} alloués, pic d’utilisation {2})" -f $_.Nom, (Format-Taille ($_.AlloueMo * 1MB)), (Format-Taille ($_.PicMo * 1MB)) }) -join ' ; ') + '.'
    }
    $groupes = @('Avant', 'SysMemoire')
    if ($m.FichierAuto -eq $true) {
        $lignes += New-BilLigne -Id 'FichierEchange' -Nom "Fichier d’échange" -Etat 'Bon' -Detail ("Géré par le système (réglage d’usine)." + $detailFichiers) -Groupes $groupes -Ordre 50
    } elseif ($m.FichierAuto -eq $false) {
        $desactive = (($fichiers.Count -eq 0) -and ($reglages.Count -eq 0))
        $petits = @($reglages | Where-Object { ($_.MaximumMo -gt 0) -and $m.TotalMo -and ($_.MaximumMo -lt $m.TotalMo) })
        if ($desactive) {
            $etat = 'À corriger'
            $texte = 'Désactivé : si la charge de validation atteint sa limite, le système et les programmes peuvent se figer ou planter (Microsoft).'
        } elseif ($petits.Count -gt 0) {
            $etat = 'À corriger'
            $texte = ('Taille fixée sous la mémoire visible par Windows ({0}) : risque de blocage ou de plantage quand la mémoire manque.' -f (Format-Taille ($m.TotalMo * 1MB))) + $detailFichiers
        } else {
            $etat = 'À voir'
            $texte = 'Réglé à la main (gestion automatique désactivée).' + $detailFichiers
        }
        $lignes += New-BilLigne -Id 'FichierEchange' -Nom "Fichier d’échange" -Etat $etat -Detail $texte -Groupes $groupes -Ordre 50 -Action 'OngletSys' -ActionLibelle 'Voir dans Système' -ActionSysteme 'SysFichierEchange' -ActionSystemeLibelle 'Rétablir la gestion automatique' -Conseil "Rétablissez la gestion automatique du fichier d’échange (sous-onglet Système)."
    } else {
        $lignes += New-BilLigne -Id 'FichierEchange' -Nom "Fichier d’échange" -Etat 'Information' -Detail 'Configuration non lue.' -Groupes $groupes -Ordre 50
    }
    # Charge de validation
    if (($m.LimiteMo -gt 0) -and ($null -ne $m.EngageeMo)) {
        $pctV = 100 * $m.EngageeMo / $m.LimiteMo
        $texte = ("Mémoire engagée : {0} sur une limite de {1} ({2:N0} %). La limite est la somme de la mémoire physique et des fichiers d’échange (Microsoft)." -f (Format-Taille ($m.EngageeMo * 1MB)), (Format-Taille ($m.LimiteMo * 1MB)), $pctV)
        if ($pctV -ge $p.ChargeValidationAlerte) {
            $lignes += New-BilLigne -Id 'ChargeValidation' -Nom 'Charge de validation' -Etat 'À voir' -Detail ($texte + " Au-delà de 90 %, fermez des programmes ; ne désactivez jamais le fichier d’échange.") -Groupes @('SysMemoire') -Ordre 51
        } else {
            $lignes += New-BilLigne -Id 'ChargeValidation' -Nom 'Charge de validation' -Etat 'Bon' -Detail $texte -Groupes @('SysMemoire') -Ordre 51
        }
    } else {
        $lignes += New-BilLigne -Id 'ChargeValidation' -Nom 'Charge de validation' -Etat 'Information' -Detail 'Non lue.' -Groupes @('SysMemoire') -Ordre 51
    }
    # Compression mémoire
    if ($m.Compression -eq $true) {
        $ligneC = New-BilLigne -Id 'Compression' -Nom 'Compression mémoire' -Etat 'Bon' -Detail ('Active (réglage par défaut). Source : {0}.' -f $m.CompressionSource) -Groupes @('SysMemoire') -Ordre 52
    } elseif ($m.Compression -eq $false) {
        $ligneC = New-BilLigne -Id 'Compression' -Nom 'Compression mémoire' -Etat 'À corriger' -Detail ("Désactivée, probablement par un autre optimiseur. Aucune documentation Microsoft consultée ne conseille de la désactiver pour le jeu ; elle retarde le recours au fichier d’échange quand la mémoire manque (déduction). Source : {0}." -f $m.CompressionSource) -Groupes @('SysMemoire') -Ordre 52 -ActionSysteme 'SysCompression' -ActionSystemeLibelle 'Réactiver'
    } else {
        $ligneC = New-BilLigne -Id 'Compression' -Nom 'Compression mémoire' -Etat 'Information' -Detail 'État non lu.' -Groupes @('SysMemoire') -Ordre 52
    }
    $lignes += $ligneC
    # SysMain
    if ($m.SysMainExiste -eq $false) {
        $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'Information' -Detail 'Service introuvable.' -Groupes @('SysMemoire') -Ordre 53
    } elseif ($null -eq $m.SysMainStart) {
        $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'Information' -Detail 'État non lu.' -Groupes @('SysMemoire') -Ordre 53
    } else {
        $marche = 'arrêté'
        if ($m.SysMainEnCours) { $marche = 'en cours' }
        $texte = ('Service {0}, démarrage {1}.' -f $marche, (Get-SysTexteDemarrage $m.SysMainStart $m.SysMainDelayed))
        if (([int]$m.SysMainStart -eq 2) -and $m.SysMainEnCours) {
            $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'Bon' -Detail ($texte + ' Réglage par défaut.') -Groupes @('SysMemoire') -Ordre 53
        } elseif ([int]$m.SysMainStart -eq 4) {
            $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'À corriger' -Detail ($texte + " Microsoft déconseille de le désactiver ; trace probable d’un autre optimiseur.") -Groupes @('SysMemoire') -Ordre 53 -ActionSysteme 'SysSysMain' -ActionSystemeLibelle 'Rétablir'
        } else {
            $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'À voir' -Detail ($texte + ' Par défaut, SysMain démarre automatiquement.') -Groupes @('SysMemoire') -Ordre 53 -ActionSysteme 'SysSysMain' -ActionSystemeLibelle 'Rétablir'
        }
    }
    $lignes += $ligneS
    # Ligne combinée pour « Avant de jouer »
    $pire = $ligneC.Etat
    if ((Get-BilRangEtat $ligneS.Etat) -gt (Get-BilRangEtat $pire)) { $pire = $ligneS.Etat }
    $etatC = 'non lue'
    if ($m.Compression -eq $true) { $etatC = 'active' } elseif ($m.Compression -eq $false) { $etatC = 'désactivée' }
    $action = ''
    $conseilMemoire = ''
    if (($pire -eq 'À voir') -or ($pire -eq 'À corriger')) { $action = 'OngletSys'; $conseilMemoire = 'Remettez la compression mémoire et le service SysMain à leur réglage par défaut (sous-onglet Système).' }
    $lignes += New-BilLigne -Id 'CompressionSysMain' -Nom 'Compression mémoire et SysMain' -Etat $pire -Detail ('Compression mémoire : {0}. SysMain : {1}' -f $etatC, $ligneS.Detail) -Groupes @('Avant') -Ordre 51 -Action $action -ActionLibelle 'Voir dans Système' -Conseil $conseilMemoire
    return $lignes
}

function Get-BilLignesReglages {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $r = $Donnees.Reglages
    if (-not $r) { $r = @{} }
    $console = Test-BilConsole $Contexte
    $note = Get-BilNoteCompte $Contexte
    $lignes = @()
    # Mode Jeu : HKCU\Software\Microsoft\GameBar, AutoGameModeEnabled (emplacement communautaire)
    if ($r.ModeJeu -eq 0) {
        $lignes += New-BilLigne -Id 'ModeJeu' -Nom 'Mode Jeu' -Etat 'À voir' -Detail ("Désactivé (valeur de registre AutoGameModeEnabled = 0, à valider). Windows l’active par défaut ; aucun test chiffré récent sur cette console n’a été trouvé." + $note) -Groupes @('Avant', 'SysReglages') -Ordre 60 -Action 'ParamModeJeu' -ActionLibelle 'Ouvrir les paramètres' -Conseil 'Réactivez le Mode Jeu, actif par défaut dans Windows : Paramètres > Jeux > Mode Jeu.'
    } elseif ($null -ne $r.ModeJeu) {
        $lignes += New-BilLigne -Id 'ModeJeu' -Nom 'Mode Jeu' -Etat 'Bon' -Detail ('Activé (valeur de registre, à valider).' + $note) -Groupes @('Avant', 'SysReglages') -Ordre 60 -Action 'ParamModeJeu' -ActionLibelle 'Ouvrir les paramètres'
    } else {
        $lignes += New-BilLigne -Id 'ModeJeu' -Nom 'Mode Jeu' -Etat 'Information' -Detail ("Valeur absente : Windows l’active par défaut (à valider). Vérification : Paramètres > Jeux > Mode Jeu." + $note) -Groupes @('Avant', 'SysReglages') -Ordre 60 -Action 'ParamModeJeu' -ActionLibelle 'Ouvrir les paramètres'
    }
    # Planification GPU à accélération matérielle : HwSchMode (2 = activée, 1 = désactivée)
    $recommande = ' Windows Central la recommande sur cette console (source secondaire, sans mesure).'
    if ($r.Hags -eq 2) {
        $lignes += New-BilLigne -Id 'Hags' -Nom 'Planification GPU à accélération matérielle' -Etat 'Bon' -Detail ('Activée (HwSchMode = 2, à valider).' + $recommande) -Groupes @('SysReglages') -Ordre 61 -Action 'ParamGraphiques' -ActionLibelle 'Ouvrir les paramètres'
    } elseif ($r.Hags -eq 1) {
        $lignes += New-BilLigne -Id 'Hags' -Nom 'Planification GPU à accélération matérielle' -Etat 'À voir' -Detail ('Désactivée (HwSchMode = 1, à valider).' + $recommande) -Groupes @('SysReglages') -Ordre 61 -Action 'ParamGraphiques' -ActionLibelle 'Ouvrir les paramètres'
    } else {
        $lignes += New-BilLigne -Id 'Hags' -Nom 'Planification GPU à accélération matérielle' -Etat 'Information' -Detail 'Valeur absente ou non reconnue : réglage par défaut du pilote, non lu.' -Groupes @('SysReglages') -Ordre 61 -Action 'ParamGraphiques' -ActionLibelle 'Ouvrir les paramètres'
    }
    # Optimisations pour les jeux en fenêtre et fréquence variable : DirectXUserGlobalSettings (HKCU)
    $elements = @(
        @{ Id = 'FenetreOptim'; Nom = 'Optimisations pour les jeux en fenêtre'; Valeur = $r.FenetreOptim; Cle = 'SwapEffectUpgradeEnable'; Ordre = 62 },
        @{ Id = 'Vrr'; Nom = "Fréquence d’actualisation variable"; Valeur = $r.Vrr; Cle = 'VRROptimizeEnable'; Ordre = 63 }
    )
    foreach ($e in $elements) {
        if ($e.Valeur -eq 1) {
            $lignes += New-BilLigne -Id $e.Id -Nom $e.Nom -Etat 'Bon' -Detail (('Activée ({0}=1, à valider).' -f $e.Cle) + $recommande + $note) -Groupes @('SysReglages') -Ordre $e.Ordre -Action 'ParamGraphiques' -ActionLibelle 'Ouvrir les paramètres'
        } elseif ($e.Valeur -eq 0) {
            $lignes += New-BilLigne -Id $e.Id -Nom $e.Nom -Etat 'À voir' -Detail (('Désactivée ({0}=0, à valider).' -f $e.Cle) + $recommande + $note) -Groupes @('SysReglages') -Ordre $e.Ordre -Action 'ParamGraphiques' -ActionLibelle 'Ouvrir les paramètres'
        } else {
            $lignes += New-BilLigne -Id $e.Id -Nom $e.Nom -Etat 'Information' -Detail ('Valeur absente : réglage par défaut de Windows, non lu. Vérification : Paramètres > Système > Affichage > Graphiques.' + $note) -Groupes @('SysReglages') -Ordre $e.Ordre -Action 'ParamGraphiques' -ActionLibelle 'Ouvrir les paramètres'
        }
    }
    # Fréquence de l'écran (Win32_VideoController.CurrentRefreshRate, à valider)
    $carte = Get-EcrCartePrincipale -Cartes @($Donnees.Cartes)
    if ($carte -and $carte.Frequence) {
        $definition = ''
        if ($carte.Largeur -and $carte.Hauteur) { $definition = (' en {0} x {1}' -f $carte.Largeur, $carte.Hauteur) }
        $texte = ('{0} Hz{1}.' -f $carte.Frequence, $definition)
        if (-not $console) {
            $lignes += New-BilLigne -Id 'Frequence' -Nom "Fréquence de l’écran" -Etat 'Information' -Detail $texte -Groupes @('Avant', 'SysReglages') -Ordre 64 -Action 'ParamAffichage' -ActionLibelle 'Ouvrir les paramètres'
        } elseif ([int]$carte.Frequence -ge ($p.FrequenceAttendue - 1)) {
            $lignes += New-BilLigne -Id 'Frequence' -Nom "Fréquence de l’écran" -Etat 'Bon' -Detail ($texte + " Attendu sur l’écran intégré : 120 Hz avec FreeSync (les plafonds de 30 et 40 images par seconde divisent 120).") -Groupes @('Avant', 'SysReglages') -Ordre 64 -Action 'ParamAffichage' -ActionLibelle 'Ouvrir les paramètres'
        } else {
            $lignes += New-BilLigne -Id 'Frequence' -Nom "Fréquence de l’écran" -Etat 'À voir' -Detail ($texte + " L’écran intégré accepte 120 Hz : réglez-le dans Paramètres > Affichage > Affichage avancé. Sur un téléviseur, la fréquence dépend de l’écran externe.") -Groupes @('Avant', 'SysReglages') -Ordre 64 -Action 'ParamAffichage' -ActionLibelle 'Ouvrir les paramètres' -Conseil "Réglez l’écran intégré sur 120 Hz : Paramètres > Affichage > Affichage avancé."
        }
    } else {
        $lignes += New-BilLigne -Id 'Frequence' -Nom "Fréquence de l’écran" -Etat 'Information' -Detail 'Fréquence non lue.' -Groupes @('Avant', 'SysReglages') -Ordre 64 -Action 'ParamAffichage' -ActionLibelle 'Ouvrir les paramètres'
    }
    return $lignes
}

function Get-BilLignesDivers {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $v = $Donnees.Versions
    if (-not $v) { $v = @{} }
    $lignes = @()
    # Shaders précompilés (Microsoft, blog DirectX du 21/10/2026)
    $conditions = " Conditions (Microsoft, 21/10/2026) : Windows 11 24H2 et pilote AMD 26.6.1 ou plus ; jeux du Microsoft Store et de l’application Xbox seulement (Steam et Epic annoncés plus tard) ; installez l’application Xbox avant de télécharger le jeu."
    $carte = @($Donnees.Cartes | Where-Object { $_ -and $_.Amd }) | Select-Object -First 1
    $versionAmd = $null
    $conseil = ''
    if ($v.Radeon) { try { $versionAmd = [version](([string]$v.Radeon) -replace '[^0-9.].*$', '') } catch { } }
    if ($null -eq $v.Build) {
        $etat = 'Information'; $texte = 'Version de Windows non lue.'
    } elseif ([int]$v.Build -lt $p.BuildMinimum) {
        $etat = 'À corriger'; $texte = 'Windows antérieur à 24H2 : condition non remplie.'
        $conseil = 'Mettez Windows à jour (24H2 au minimum) pour recevoir les shaders précompilés.'
    } elseif (-not $carte) {
        $etat = 'Information'; $texte = 'Windows : condition remplie. Aucun circuit graphique AMD détecté.'
    } elseif ($versionAmd) {
        if ($versionAmd -ge [version]$p.PiloteShadersMinimum) {
            $etat = 'Bon'; $texte = ('Conditions remplies : Windows 24H2 ou plus, version AMD Software {0} (lue dans le registre, emplacement à valider).' -f $v.Radeon)
        } else {
            $etat = 'À voir'; $texte = ('Version AMD Software {0}, antérieure à 26.6.1 (lue dans le registre, à valider) : mettez à jour le pilote par Armoury Crate SE > Centre de mise à jour.' -f $v.Radeon)
            $conseil = 'Mettez à jour le pilote graphique : Armoury Crate SE > Centre de mise à jour.'
        }
    } elseif ($carte.Date -and ($carte.Date -lt $p.PiloteShadersDateMin)) {
        $etat = 'À voir'; $texte = ('Pilote daté du {0:dd/MM/yyyy} : probablement antérieur à 26.6.1 (déduction sur la numérotation AMD année.mois). Comparez dans Armoury Crate SE > Centre de mise à jour.' -f $carte.Date)
        $conseil = 'Vérifiez la version du pilote graphique : Armoury Crate SE > Centre de mise à jour.'
    } else {
        $etat = 'Information'; $texte = ("Windows : condition remplie. Pilote {0} : sa correspondance avec le numéro AMD 26.6.1 n’est pas documentée ; vérifiez dans Armoury Crate SE > Centre de mise à jour." -f $carte.Version)
    }
    $lignes += New-BilLigne -Id 'Shaders' -Nom 'Shaders précompilés' -Etat $etat -Detail ($texte + $conditions) -Groupes @('Avant') -Ordre 70 -Conseil $conseil
    # Intégrité de la mémoire : information neutre (son réglage dépend des jeux et de leurs anti-triches)
    $h = $Donnees.Hvci
    if (-not $h) { $h = @{} }
    $conf = 'non configurée'
    if ($h.Config -eq $true) { $conf = 'activée' } elseif ($h.Config -eq $false) { $conf = 'désactivée' }
    $active = 'non lu'
    if ($h.Active -eq $true) { $active = 'oui' } elseif ($h.Active -eq $false) { $active = 'non' }
    $lignes += New-BilLigne -Id 'Hvci' -Nom 'Intégrité de la mémoire' -Etat 'Information' -Detail ("Configuration : {0} ; active en ce moment : {1}. Information neutre : le bon réglage dépend de vos jeux (Riot Vanguard peut l’exiger) ; voir la carte « Sécurité contre performances » de l’onglet Console." -f $conf, $active) -Groupes @('Avant') -Ordre 80 -Action 'OngletConsole' -ActionLibelle "Ouvrir l’onglet Console"
    return $lignes
}

# Liste complète des contrôles (tables de hachage) ; chaque ligne porte ses groupes d'affichage
function Get-BilControles {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    if (-not $Contexte) { $Contexte = @{} }
    if (-not $Donnees) { $Donnees = @{} }
    $lignes = @()
    foreach ($bloc in @('Xbox', 'Batterie', 'Versions', 'Disques', 'Memoire', 'Reglages', 'Divers')) {
        try {
            switch ($bloc) {
                'Xbox'     { $lignes += @(Get-BilLignesXbox -Donnees $Donnees -Contexte $Contexte) }
                'Batterie' { $lignes += @(Get-BilLignesBatterie -Donnees $Donnees -Contexte $Contexte) }
                'Versions' { $lignes += @(Get-BilLignesVersions -Donnees $Donnees -Contexte $Contexte) }
                'Disques'  { $lignes += @(Get-BilLignesDisques -Donnees $Donnees -Contexte $Contexte) }
                'Memoire'  { $lignes += @(Get-BilLignesMemoire -Donnees $Donnees -Contexte $Contexte) }
                'Reglages' { $lignes += @(Get-BilLignesReglages -Donnees $Donnees -Contexte $Contexte) }
                'Divers'   { $lignes += @(Get-BilLignesDivers -Donnees $Donnees -Contexte $Contexte) }
            }
        } catch {
            $lignes += New-BilLigne -Id ('Erreur' + $bloc) -Nom ('Contrôles : ' + $bloc) -Etat 'Information' -Detail ('Contrôle impossible : ' + $_.Exception.Message) -Groupes @('Avant') -Ordre 99
        }
    }
    return $lignes
}

# Mises à jour Steam en attente, d'après $script:JeuxDetectes (module Jeux) ; appelé dans l'interface
function Get-BilControleSteam {
    param([object[]]$Jeux)
    $jeux = @($Jeux | Where-Object { $null -ne $_ })
    $nom = 'Mises à jour Steam en attente'
    if ($jeux.Count -eq 0) {
        return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'Information' -Detail 'Détection des jeux pas encore faite, ou aucun jeu trouvé (onglet Jeux).' -Groupes @('Avant') -Ordre 49 -Action 'OngletJeux' -ActionLibelle "Ouvrir l’onglet Jeux")
    }
    $steam = @($jeux | Where-Object { [string](Get-BilChamp $_ 'Plateforme') -match '(?i)Steam' })
    if ($steam.Count -eq 0) {
        return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'Information' -Detail 'Aucun jeu Steam détecté.' -Groupes @('Avant') -Ordre 49)
    }
    $connus = @($steam | Where-Object { $null -ne (Get-BilChamp $_ 'MajEnAttente') })
    if ($connus.Count -eq 0) {
        return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'Information' -Detail 'La détection des jeux ne fournit pas cette information.' -Groupes @('Avant') -Ordre 49 -Action 'OngletJeux' -ActionLibelle "Ouvrir l’onglet Jeux")
    }
    $attente = @($connus | Where-Object { Test-BilMajEnAttente (Get-BilChamp $_ 'MajEnAttente') })
    if ($attente.Count -gt 0) {
        $noms = (@($attente | Select-Object -First 5 | ForEach-Object { [string](Get-BilChamp $_ 'Nom') }) -join ', ')
        if ($attente.Count -gt 5) { $noms += ', ...' }
        return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'À voir' -Detail ('{0} jeu(x) Steam avec une mise à jour en attente : {1}. Un téléchargement en fond pénalise le jeu : laissez-le se terminer avant de jouer, ou mettez-le en pause dans Steam.' -f $attente.Count, $noms) -Groupes @('Avant') -Ordre 49 -Action 'OngletJeux' -ActionLibelle "Ouvrir l’onglet Jeux" -Conseil 'Laissez les mises à jour Steam se terminer avant de jouer, ou mettez-les en pause dans Steam.')
    }
    return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'Bon' -Detail ('Aucune mise à jour en attente parmi {0} jeu(x) Steam (lors de la dernière détection des jeux).' -f $connus.Count) -Groupes @('Avant') -Ordre 49)
}

# ---------- Réparation de Gaming Services (procédure officielle Microsoft, KB5004327) ----------
# Point de restauration d'abord ; si sa création échoue, rien n'est désinstallé.
function Invoke-SysReparationGamingServices {
    $r = @{ Point = $false; Paquets = 0; Cles = 0; Erreurs = 0 }
    Write-Log 'Réparation de Gaming Services : création du point de restauration...'
    $r.Point = [bool](New-PointRestauration)
    if (-not $r.Point) {
        Write-Log 'Réparation de Gaming Services annulée : point de restauration non créé. Rien n''a été désinstallé.'
        return $r
    }
    # Étape 1 : Get-AppxPackage *gamingservices* -allusers | Remove-AppxPackage -allusers
    $paquets = @()
    try { $paquets = @(Get-AppxPackage -Name '*gamingservices*' -AllUsers -ErrorAction Stop) } catch { $r.Erreurs++; Write-Log ('Gaming Services : liste des paquets illisible ({0}).' -f $_.Exception.Message) }
    if ($paquets.Count -eq 0) { Write-Log 'Gaming Services : aucun paquet installé trouvé.' }
    foreach ($pk in $paquets) {
        try {
            Remove-AppxPackage -Package $pk.PackageFullName -AllUsers -ErrorAction Stop
            $r.Paquets++
            Write-Log ('Gaming Services : paquet désinstallé ({0}).' -f $pk.PackageFullName)
        } catch { $r.Erreurs++; Write-Log ('Gaming Services : désinstallation impossible de {0} ({1}).' -f $pk.PackageFullName, $_.Exception.Message) }
    }
    # Étapes 2 et 3 : suppression des clés de service GamingServices et GamingServicesNet
    foreach ($nomService in @('GamingServices', 'GamingServicesNet')) {
        $chemin = 'HKLM:\System\CurrentControlSet\Services\' + $nomService
        if (Test-Path -LiteralPath $chemin) {
            try {
                Remove-Item -LiteralPath $chemin -Recurse -ErrorAction Stop
                $r.Cles++
                Write-Log ('Gaming Services : clé de service supprimée ({0}).' -f $nomService)
            } catch { $r.Erreurs++; Write-Log ('Gaming Services : clé {0} non supprimée ({1}).' -f $nomService, $_.Exception.Message) }
        } else {
            Write-Log ('Gaming Services : clé {0} absente.' -f $nomService)
        }
    }
    Write-Log 'Gaming Services : redémarrez la console, puis réinstallez Gaming Services depuis l''application Xbox (bannière « Installer ») ou le Microsoft Store.'
    return $r
}
