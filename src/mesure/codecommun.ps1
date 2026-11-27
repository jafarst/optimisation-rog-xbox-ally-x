# =====================================================================================================
# Module Mesure : code commun (interface et tâches de fond). Aucune écriture hors de C:\ProgramData\OptimiseurPC,
# sauf le fichier temporaire du test de débit (supprimé dans un bloc finally).
# =====================================================================================================
# ----- Noms de classes, de propriétés et de journaux NON VÉRIFIÉS : à valider sur la console (voir le relevé technique) -----
$MesClasseGpuMoteur     = 'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine'         # Name (pid_..._engtype_3D), UtilizationPercentage
$MesClasseGpuMemoire    = 'Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory'  # DedicatedUsage, SharedUsage (octets)
$MesClasseZoneThermique = 'Win32_PerfFormattedData_Counters_ThermalZoneInformation'          # Temperature (K), HighPrecisionTemperature (dixièmes de K), PercentPassiveLimit, ThrottleReasons
$MesClasseProcesseur    = 'Win32_PerfFormattedData_Counters_ProcessorInformation'            # PercentProcessorTime, PercentProcessorPerformance, ProcessorFrequency (MHz nominaux)
$MesClasseMemoire       = 'Win32_PerfFormattedData_PerfOS_Memory'                            # AvailableMBytes (déjà lue par la base)
$MesEspaceWmi           = 'root\wmi'
$MesClasseBatterie      = 'BatteryStatus'      # root\wmi : PowerOnline, Charging, Discharging, ChargeRate (mW), DischargeRate (mW), RemainingCapacity (mWh)
$MesClasseZoneAcpi      = 'MSAcpi_ThermalZoneTemperature'   # root\wmi : CurrentTemperature (dixièmes de kelvin)
$MesTempMinC = 1         # plage de vraisemblance d'une température : hors de [1 ; 110] °C, la valeur est rejetée
$MesTempMaxC = 110
$MesJournalAmdRelatif   = 'AppData\Local\AMD\CN'   # dossier par défaut du journal d'AMD Software (article AMD DH3-038)
$DiagJournalDemarrage   = 'Microsoft-Windows-Diagnostics-Performance/Operational'   # événement 100 : BootTime, MainPathBootTime, BootPostBootTime (ms)
$DiagIdDemarrage        = 100
# Identifiants ASUS relevés dans le code de G-Helper (AsusACPI.cs) ; validité sur RC73XA non vérifiée (essai n° 2)
$AsusCapteurs = @(
    @{ Id = 0x00120094; Nom = 'Température du processeur';                 Genre = 'Temperature'; Colonne = 'AsusTempCpu_C' },
    @{ Id = 0x00110013; Nom = 'Ventilateur 1 (processeur selon G-Helper)'; Genre = 'Ventilateur'; Colonne = 'AsusVentil1' },
    @{ Id = 0x00110014; Nom = 'Ventilateur 2 (graphique selon G-Helper)';  Genre = 'Ventilateur'; Colonne = 'AsusVentil2' },
    @{ Id = 0x001200A3; Nom = 'Limite de puissance soutenue (SPL)';        Genre = 'Puissance';   Colonne = '' },
    @{ Id = 0x001200A0; Nom = 'Limite de puissance lente (SPPT)';          Genre = 'Puissance';   Colonne = '' },
    @{ Id = 0x001200C1; Nom = 'Limite de puissance rapide (FPPT)';         Genre = 'Puissance';   Colonne = '' },
    @{ Id = 0x00120075; Nom = 'Mode de fonctionnement';                    Genre = 'Mode';        Colonne = '' }
)
# Valeurs du mode selon G-Helper (portables ASUS) : correspondance avec les modes d'Armoury Crate SE à valider
$AsusModes = @{ 0 = 'équilibré (Balanced selon G-Helper)'; 1 = 'Turbo (selon G-Helper)'; 2 = 'silencieux (Silent selon G-Helper)'; 3 = 'pleine vitesse (FullSpeed selon G-Helper)'; 4 = 'manuel (Manual selon G-Helper)' }
$AsusVentilMax = 120     # G-Helper rejette une valeur de ventilateur supérieure à 120 (unité probable : centaines de tr/min)
# Propriétés jamais recopiées dans le relevé (numéros de série, adresses physiques, nom du réseau)
$RelProprietesExclues = '(?i)serial|uniqueid|^IdentifyingNumber$|MacAddress|PermanentAddress|NetworkAddress|^B?SSID$|^PSComputerName$|^CimClass$|^CimInstanceProperties$|^CimSystemProperties$'

# ---------- Nombres (culture invariante pour les fichiers) ----------
# Lit un nombre écrit avec un point ou une virgule décimale (fichiers d'outils) ; NaN si aucun nombre
function ConvertTo-MesNombre {
    param([string]$Texte)
    if ([string]::IsNullOrWhiteSpace($Texte)) { return [double]::NaN }
    $m = [regex]::Match($Texte, '-?\d+(?:[.,]\d+)?(?:[eE][-+]?\d+)?')
    if (-not $m.Success) { return [double]::NaN }
    $d = [double]0
    if ([double]::TryParse($m.Value.Replace(',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    return [double]::NaN
}

# Valeur écrite dans un CSV : point décimal, champ vide si la valeur manque
function Format-MesInvariant {
    param($Valeur)
    if ($null -eq $Valeur) { return '' }
    if ($Valeur -is [string]) { return $Valeur }
    $d = [double]$Valeur
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return '' }
    return $d.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
}

# Valeur affichée à l'utilisateur (culture de Windows) ; « n.d. » si elle manque
function Format-MesAffichage {
    param($Valeur, [string]$Format = 'N1')
    if ($null -eq $Valeur) { return 'n.d.' }
    $d = [double]$Valeur
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return 'n.d.' }
    return $d.ToString($Format)
}

# Médiane, maximum, minimum, moyenne d'une série (NaN ignorés) ; $null si la série est vide
function Get-MesStatistiques {
    param($Valeurs)
    $l = New-Object 'System.Collections.Generic.List[double]'
    foreach ($v in $Valeurs) {
        if ($null -eq $v) { continue }
        $d = [double]$v
        if (-not [double]::IsNaN($d)) { $l.Add($d) }
    }
    if ($l.Count -eq 0) { return $null }
    $t = $l.ToArray()
    [Array]::Sort($t)
    $n = $t.Length
    $somme = [double]0
    foreach ($d in $t) { $somme += $d }
    $milieu = [int][math]::Floor($n / 2)
    $mediane = $t[$milieu]
    if (($n % 2) -eq 0) { $mediane = ($t[$milieu - 1] + $t[$milieu]) / 2 }
    return @{ N = $n; Mediane = $mediane; Max = $t[$n - 1]; Min = $t[0]; Moyenne = $somme / $n; Trie = $t }
}

# Centile par interpolation linéaire sur une série déjà triée ; $null si elle est vide
function Get-MesCentile {
    param([double[]]$Trie, [double]$Pourcentage)
    if (($null -eq $Trie) -or ($Trie.Length -eq 0)) { return $null }
    $pos = ($Pourcentage / 100) * ($Trie.Length - 1)
    $bas = [int][math]::Floor($pos)
    $haut = [int][math]::Ceiling($pos)
    if ($bas -eq $haut) { return $Trie[$bas] }
    return $Trie[$bas] + ($Trie[$haut] - $Trie[$bas]) * ($pos - $bas)
}

# Lit les lignes d'un fichier peut-être ouvert par un autre programme (journal AMD en cours d'écriture)
function Read-MesLignesFichier {
    param([string]$Chemin, [int]$Max = 400000)
    $lignes = New-Object 'System.Collections.Generic.List[string]'
    $flux = $null
    $lecteur = $null
    try {
        $flux = New-Object IO.FileStream($Chemin, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $lecteur = New-Object IO.StreamReader($flux, [Text.Encoding]::UTF8, $true)
        $l = $lecteur.ReadLine()
        while (($null -ne $l) -and ($lignes.Count -lt $Max)) {
            $lignes.Add($l)
            $l = $lecteur.ReadLine()
        }
    } finally {
        if ($lecteur) { $lecteur.Dispose() } elseif ($flux) { $flux.Dispose() }
    }
    return ,$lignes
}

# ---------- CIM : une session réutilisée, requêtes limitées aux propriétés utiles ----------
# Session CIM locale (DCOM, sans WinRM) ; $null si impossible : les requêtes passent alors sans session
function New-MesSessionCim {
    try { return (New-CimSession -SessionOption (New-CimSessionOption -Protocol Dcom) -ErrorAction Stop) } catch { }
    try { return (New-CimSession -ErrorAction Stop) } catch { }
    return $null
}

function Remove-MesSessionCim {
    param($Cim)
    if (-not $Cim) { return }
    try { Remove-CimSession -CimSession $Cim -ErrorAction Stop } catch { try { $Cim.Dispose() } catch { } }
}

# Requête WQL ; tableau vide en cas d'échec (sauf -Strict, qui laisse passer l'erreur)
function Get-MesInstancesCim {
    param($Cim, [string]$Requete, [string]$Espace = 'root\cimv2', [switch]$Strict)
    try {
        if ($Cim) { return @(Get-CimInstance -CimSession $Cim -Namespace $Espace -Query $Requete -OperationTimeoutSec 10 -ErrorAction Stop) }
        return @(Get-CimInstance -Namespace $Espace -Query $Requete -OperationTimeoutSec 10 -ErrorAction Stop)
    } catch {
        if ($Strict) { throw }
        return @()
    }
}

# Température d'une zone thermique en °C : dixièmes de kelvin si disponibles, sinon kelvins ; NaN si invraisemblable
function ConvertTo-MesCelsiusZone {
    param($Zone)
    $c = [double]::NaN
    $hp = $null
    try { $hp = $Zone.HighPrecisionTemperature } catch { }
    if (($null -ne $hp) -and ([double]$hp -gt 0)) { $c = [double]$hp / 10 - 273.15 }
    elseif (($null -ne $Zone.Temperature) -and ([double]$Zone.Temperature -gt 0)) { $c = [double]$Zone.Temperature - 273.15 }
    if ((-not [double]::IsNaN($c)) -and (($c -lt $MesTempMinC) -or ($c -gt $MesTempMaxC))) { $c = [double]::NaN }
    return $c
}

# État de la batterie (root\wmi) ; $null si la classe est absente. PuissanceW : + en charge, - en décharge.
function Get-MesEtatBatterie {
    param($Cim)
    $b = @(Get-MesInstancesCim -Cim $Cim -Espace $MesEspaceWmi -Requete ('SELECT PowerOnline, Charging, Discharging, ChargeRate, DischargeRate, RemainingCapacity, Voltage FROM ' + $MesClasseBatterie))
    if ($b.Count -eq 0) { return $null }
    $s = $b[0]
    $etat = @{ Secteur = [bool]$s.PowerOnline; Charge = [bool]$s.Charging; Decharge = [bool]$s.Discharging
               ChargeMw = [double]::NaN; DechargeMw = [double]::NaN; CapaciteMwh = [double]::NaN; TensionMv = [double]::NaN; PuissanceW = [double]::NaN }
    # Valeurs hors plage (débit inconnu codé 0x80000000, etc.) ignorées
    foreach ($paire in @(@('ChargeMw', $s.ChargeRate), @('DechargeMw', $s.DischargeRate), @('CapaciteMwh', $s.RemainingCapacity), @('TensionMv', $s.Voltage))) {
        if ($null -eq $paire[1]) { continue }
        $d = [double]$paire[1]
        if (($d -ge 0) -and ($d -lt 1000000)) { $etat[$paire[0]] = $d }
    }
    if ($etat.Decharge -and ($etat.DechargeMw -gt 0)) { $etat.PuissanceW = -$etat.DechargeMw / 1000 }
    elseif ($etat.ChargeMw -gt 0) { $etat.PuissanceW = $etat.ChargeMw / 1000 }
    elseif ((-not [double]::IsNaN($etat.ChargeMw)) -or (-not [double]::IsNaN($etat.DechargeMw))) { $etat.PuissanceW = 0 }
    return $etat
}

# ---------- Capteurs ASUS : lecture seule (méthode DSTS uniquement), jamais d'exception ----------
function Get-AsusTexteErreur {
    param([int]$Code)
    if ($Code -eq 2) { return 'périphérique \\.\ATKACPI absent (pilote ASUS non installé ou autre appareil)' }
    if ($Code -eq 5) { return 'accès refusé par Windows' }
    if ($Code -le 0) { return 'échec sans code d''erreur' }
    try { return ('refus du pilote (code Windows {0} : {1})' -f $Code, (New-Object ComponentModel.Win32Exception($Code)).Message) } catch { return ('refus du pilote (code Windows {0})' -f $Code) }
}

# Résultats décodés : valeur = entier lu moins 65536 (protocole G-Helper) ; ventilateurs : 16 bits de poids faible, rejet au-delà de 120
function Get-AsusCapteurs {
    param([uint32[]]$Identifiants)
    $liste = @($AsusCapteurs)
    if ($Identifiants) { $liste = @($AsusCapteurs | Where-Object { $Identifiants -contains [uint32]$_.Id }) }
    $res = New-Object 'System.Collections.Generic.List[hashtable]'
    if (-not ('OptimiseurPC.AsusAcpi' -as [type])) {
        foreach ($c in $liste) { $res.Add(@{ Nom = $c.Nom; Id = [uint32]$c.Id; Colonne = $c.Colonne; Brut = $null; Valeur = [double]::NaN; Texte = 'non disponible'; Statut = 'composant de lecture non compilé' }) }
        return $res.ToArray()
    }
    [uint32[]]$ids = @($liste | ForEach-Object { [uint32]$_.Id })
    $lectures = $null
    try { $lectures = [OptimiseurPC.AsusAcpi]::Lire($ids) } catch { $lectures = $null }
    for ($i = 0; $i -lt $liste.Count; $i++) {
        $c = $liste[$i]
        $r = @{ Nom = $c.Nom; Id = [uint32]$c.Id; Colonne = $c.Colonne; Brut = $null; Valeur = [double]::NaN; Texte = 'lecture impossible'; Statut = '' }
        $l = $null
        if ($lectures -and ($i -lt $lectures.Length)) { $l = $lectures[$i] }
        if ((-not $l) -or (-not $l.Reussi)) {
            $code = -1
            if ($l) { $code = [int]$l.CodeErreur }
            $r.Statut = Get-AsusTexteErreur -Code $code
            $res.Add($r)
            continue
        }
        $r.Brut = [int]$l.Brut
        $v = [long]$l.Brut - 65536
        $r.Statut = 'lu (à valider)'
        switch ($c.Genre) {
            'Ventilateur' {
                $f = $v -band 0xFFFF
                if (($f -gt $AsusVentilMax) -or (($f -eq 0) -and ($v -lt 0))) { $r.Texte = 'non exposé (valeur hors plage)' }
                else { $r.Valeur = [double]$f; $r.Texte = ('{0} (soit {1} tr/min si l''unité est la centaine de tours : à valider)' -f $f, ($f * 100)) }
            }
            'Temperature' {
                if (($v -ge $MesTempMinC) -and ($v -le $MesTempMaxC)) { $r.Valeur = [double]$v; $r.Texte = ('{0} °C' -f $v) }
                else { $r.Texte = ('non exposée (valeur décodée {0})' -f $v) }
            }
            'Puissance' {
                if (($v -gt 0) -and ($v -le 100)) { $r.Valeur = [double]$v; $r.Texte = ('{0} W' -f $v) }
                else { $r.Texte = ('non exposée par le micrologiciel (valeur décodée {0})' -f $v) }
            }
            default {
                if (($v -ge 0) -and $AsusModes.ContainsKey([int]$v)) { $r.Valeur = [double]$v; $r.Texte = ('{0} : {1}' -f $v, $AsusModes[[int]$v]) }
                else { $r.Texte = ('valeur {0} non répertoriée' -f $v) }
            }
        }
        $res.Add($r)
    }
    return $res.ToArray()
}

# Tâche « Lire les capteurs ASUS » : présence du périphérique, lectures, trace dans asus_lectures.txt (reprise par le relevé)
function Invoke-AsusLecture {
    param([hashtable]$Entree)
    $presence = -1
    if ('OptimiseurPC.AsusAcpi' -as [type]) { try { $presence = [OptimiseurPC.AsusAcpi]::TesterPresence() } catch { $presence = -1 } }
    $mesures = @()
    if ($presence -eq 0) { $mesures = @(Get-AsusCapteurs) }
    try {
        [void](New-Item -ItemType Directory -Path (Split-Path -Path $Entree.Journal -Parent) -Force)
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine(('{0} - présence : {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture), $presence))
        foreach ($m in $mesures) { [void]$sb.AppendLine(('  0x{0:X8} {1} : brut {2} ; {3}' -f $m.Id, $m.Nom, $m.Brut, $m.Texte)) }
        [IO.File]::AppendAllText($Entree.Journal, $sb.ToString(), [Text.Encoding]::UTF8)
    } catch { Write-Log ('Capteurs ASUS : trace non enregistrée (' + $_.Exception.Message + ').') }
    $Sync.Resultat = @{ Presence = $presence; Mesures = $mesures }
}

# =====================================================================================================
# Relevé technique : un fichier texte qui répond aux essais n° 1 à 19 (vérification, section 5)
# =====================================================================================================
function Format-RelValeur {
    param($Valeur)
    if ($null -eq $Valeur) { return '(vide)' }
    $ci = [Globalization.CultureInfo]::InvariantCulture
    if ($Valeur -is [byte[]]) {
        $octets = @($Valeur | Select-Object -First 64 | ForEach-Object { $_.ToString('X2') })
        $texte = $octets -join ' '
        if ($Valeur.Length -gt 64) { $texte += (' ... ({0} octets)' -f $Valeur.Length) }
        return $texte
    }
    if ($Valeur -is [DateTime]) { return $Valeur.ToString('yyyy-MM-dd HH:mm:ss', $ci) }
    if ($Valeur -is [string]) { return $Valeur }
    if ($Valeur -is [Array]) {
        $elements = @($Valeur)
        $texte = (@($elements | Select-Object -First 48 | ForEach-Object { Format-RelValeur $_ }) -join ', ')
        if ($elements.Count -gt 48) { $texte += (' ... ({0} éléments)' -f $elements.Count) }
        return '[' + $texte + ']'
    }
    if (($Valeur -is [double]) -or ($Valeur -is [single]) -or ($Valeur -is [decimal])) { return ([double]$Valeur).ToString('R', $ci) }
    return [string]$Valeur
}

# Lignes « propriété = valeur » d'un objet (toutes ses propriétés ou la liste donnée), hors propriétés exclues
function Format-RelObjet {
    param($Objet, [string[]]$Proprietes, [string]$Retrait = '  ')
    if ($null -eq $Objet) { return ($Retrait + '(aucun objet)') }
    $noms = $Proprietes
    if (-not $noms) {
        if ($Objet.CimInstanceProperties) { $noms = @($Objet.CimInstanceProperties | ForEach-Object { $_.Name }) }
        else { $noms = @($Objet.PSObject.Properties | ForEach-Object { $_.Name }) }
    }
    foreach ($n in $noms) {
        if ($n -match $RelProprietesExclues) { continue }
        $v = $null
        try { $v = $Objet.$n } catch { }
        ('{0}{1} = {2}' -f $Retrait, $n, (Format-RelValeur $v))
    }
}

# Valeurs d'une clé du registre (vue 64 bits) : nom, type, valeur brute (octets en hexadécimal)
function Get-RelCleRegistre {
    param([string]$Ruche, [string]$Chemin, [string[]]$Noms, [string]$Motif, [switch]$SousCles, [switch]$NomsSeulement, [switch]$Silencieux)
    $hive = [Microsoft.Win32.RegistryHive]::Users
    if ($Ruche -eq 'HKLM') { $hive = [Microsoft.Win32.RegistryHive]::LocalMachine }
    elseif ($Ruche -eq 'HKCU') { $hive = [Microsoft.Win32.RegistryHive]::CurrentUser }
    $affiche = $Chemin
    if ($Ruche -eq 'HKU') { $affiche = $Chemin -replace '^S-1-[\d-]+', '<SID de la session>' }
    $base = $null
    $cle = $null
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
        $cle = $base.OpenSubKey($Chemin, $false)
        if (-not $cle) {
            if (-not $Silencieux) { ('  {0}\{1} : clé absente' -f $Ruche, $affiche) }
            return
        }
        ('  {0}\{1}' -f $Ruche, $affiche)
        $tous = @($cle.GetValueNames() | Sort-Object)
        $retenus = $tous
        if ($Noms) { $retenus = @($Noms) }
        if ($Motif) { $retenus = @($tous | Where-Object { $_ -match $Motif }) }
        if ($retenus.Count -eq 0) { '    (aucune valeur retenue)' }
        foreach ($n in $retenus) {
            $nomAffiche = $n
            if ($n -eq '') { $nomAffiche = '(par défaut)' }
            if ($tous -notcontains $n) { ('    {0} : absente' -f $nomAffiche); continue }
            if ($NomsSeulement) { ('    ' + $nomAffiche); continue }
            $type = $cle.GetValueKind($n)
            $v = $cle.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            ('    {0} ({1}) = {2}' -f $nomAffiche, $type, (Format-RelValeur $v))
        }
        if ($SousCles) { foreach ($s in @($cle.GetSubKeyNames())) { ('    [sous-clé] ' + $s) } }
    } catch {
        # Accès refusé ou valeur illisible : signalé sans interrompre le bloc du relevé
        ('  {0}\{1} : lecture impossible ({2})' -f $Ruche, $affiche, $_.Exception.Message)
    } finally {
        if ($cle) { $cle.Close() }
        if ($base) { $base.Close() }
    }
}

# Sortie brute d'une commande Windows : texte éventuellement traduit, recopié sans être analysé
function Get-RelSortieCommande {
    param([string]$Commande, [string[]]$Arguments)
    $ErrorActionPreference = 'Continue'
    $sortie = & $Commande @Arguments 2>&1
    $code = $LASTEXITCODE
    foreach ($l in @($sortie)) { ('  | ' + [string]$l) }
    ('  (code de sortie : {0})' -f $code)
}

# Dernières lignes d'un fichier texte du module (résultats des essais précédents)
function Get-RelFinFichier {
    param([string]$Chemin, [int]$Lignes = 20)
    if ((-not $Chemin) -or (-not (Test-Path -LiteralPath $Chemin))) { return '  (aucun résultat enregistré)' }
    foreach ($l in @(Get-Content -LiteralPath $Chemin -Encoding UTF8 -Tail $Lignes -ErrorAction SilentlyContinue)) { ('  ' + $l) }
}

# Première ligne d'un fichier (journal AMD) : 400 caractères au plus, rien si le contenu est binaire
function Get-RelPremiereLigne {
    param([string]$Chemin)
    $flux = $null
    $lecteur = $null
    try {
        $flux = New-Object IO.FileStream($Chemin, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $lecteur = New-Object IO.StreamReader($flux, [Text.Encoding]::UTF8, $true)
        $l = $lecteur.ReadLine()
        if ($null -eq $l) { return '(fichier vide)' }
        if ($l -match '[\x00-\x08\x0E-\x1F]') { return '(contenu binaire : première ligne non recopiée)' }
        if ($l.Length -gt 400) { $l = $l.Substring(0, 400) + ' ...' }
        return $l
    } catch {
        return ('(lecture impossible : ' + $_.Exception.Message + ')')
    } finally {
        if ($lecteur) { $lecteur.Dispose() } elseif ($flux) { $flux.Dispose() }
    }
}

# Dossiers de profil (C:\Users\<compte>), hors profils système ; les noms ne sont jamais recopiés dans le relevé
function Get-RelProfils {
    $racine = Join-Path $env:SystemDrive 'Users'
    @(Get-ChildItem -LiteralPath $racine -Directory -Force -ErrorAction SilentlyContinue | Where-Object { @('Public', 'Default', 'Default User', 'All Users') -notcontains $_.Name } | Sort-Object Name)
}

# Masque le nom du réseau Wi-Fi et les adresses physiques dans une sortie brute (repérage par le mot technique SSID)
function Protect-RelTexteReseau {
    param([string[]]$Lignes)
    $secrets = New-Object 'System.Collections.Generic.List[string]'
    foreach ($l in $Lignes) {
        $m = [regex]::Match([string]$l, '^\s*\|?\s*SSID\s*:\s*(.+?)\s*$')
        if ($m.Success -and ($m.Groups[1].Value.Length -gt 0)) { $secrets.Add($m.Groups[1].Value) }
    }
    foreach ($l in $Lignes) {
        $t = [string]$l -replace '(?i)\b([0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b', 'xx:xx:xx:xx:xx:xx'
        foreach ($s in $secrets) { $t = $t.Replace($s, '<réseau masqué>') }
        $t
    }
}

# Exécute un bloc du relevé : titre, lignes produites, erreur éventuelle, durée. Un bloc en échec n'arrête pas les autres.
function Add-RelBloc {
    param([System.Text.StringBuilder]$Sb, [string]$Titre, [scriptblock]$Bloc)
    Write-Log ('Relevé technique : ' + $Titre)
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine(('=' * 100))
    [void]$Sb.AppendLine($Titre)
    [void]$Sb.AppendLine(('=' * 100))
    $chrono = [Diagnostics.Stopwatch]::StartNew()
    $ErrorActionPreference = 'Stop'
    try {
        & $Bloc | ForEach-Object { [void]$Sb.AppendLine([string]$_) }
    } catch {
        [void]$Sb.AppendLine('  ERREUR : ' + $_.Exception.Message)
    }
    [void]$Sb.AppendLine(('  (bloc lu en {0} ms)' -f $chrono.ElapsedMilliseconds))
}

#@@INCLURE:releve_blocs.ps1@@
#@@INCLURE:mesure_session.ps1@@
#@@INCLURE:mesure_fps.ps1@@
#@@INCLURE:mesure_essai.ps1@@
#@@INCLURE:diag_stockage.ps1@@
