# ---------- Diagnostic : rapports Windows, santé du SSD, TRIM, durée des démarrages ----------
# Tâche : rapport powercfg (batterie, énergie ou veille) enregistré dans C:\ProgramData\OptimiseurPC\rapports
function Invoke-DiagRapport {
    param([hashtable]$Entree)
    [void](New-Item -ItemType Directory -Path (Split-Path -Path $Entree.Fichier -Parent) -Force)
    $pc = Join-Path $env:SystemRoot 'System32\powercfg.exe'
    $arguments = @('/sleepstudy', '/output', [string]$Entree.Fichier)
    if ($Entree.Genre -eq 'batterie') { $arguments = @('/batteryreport', '/output', [string]$Entree.Fichier, '/duration', [string]$Entree.Duree) }
    elseif ($Entree.Genre -eq 'energie') { $arguments = @('/energy', '/output', [string]$Entree.Fichier, '/duration', [string]$Entree.Duree) }
    $ErrorActionPreference = 'Continue'
    $sortie = & $pc @arguments 2>&1
    $code = $LASTEXITCODE
    $texte = (@($sortie) | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    $Sync.Resultat = @{ Fichier = [string]$Entree.Fichier; Existe = [IO.File]::Exists([string]$Entree.Fichier); Code = $code; Sortie = $texte }
}

# Tâche : santé des disques physiques (Get-PhysicalDisk et Get-StorageReliabilityCounter)
function Get-DiagSanteSsd {
    $res = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
        $r = $null
        try { $r = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { Write-Log ('Santé du disque : compteurs illisibles pour ' + [string]$d.FriendlyName + '.') }
        $l = @{ Nom = [string]$d.FriendlyName; Type = [string]$d.MediaType; Bus = (Get-StoLibelleBus $d.BusType); Taille = [double]$d.Size; Sante = [string]$d.HealthStatus
                Usure = $null; Temperature = $null; TemperatureMax = $null; Heures = $null; ErreursLecture = $null; ErreursEcriture = $null }
        if ($r) {
            $l.Usure = $r.Wear
            $l.Temperature = $r.Temperature
            $l.TemperatureMax = $r.TemperatureMax
            $l.Heures = $r.PowerOnHours
            $l.ErreursLecture = $r.ReadErrorsUncorrected
            $l.ErreursEcriture = $r.WriteErrorsUncorrected
        }
        $res.Add($l)
    }
    $Sync.Resultat = $res.ToArray()
}

# TRIM : chiffres de « fsutil behavior query DisableDeleteNotify » (0 = TRIM actif) ; libellés traduits ignorés
function Get-DiagTrim {
    $fs = Join-Path $env:SystemRoot 'System32\fsutil.exe'
    $ErrorActionPreference = 'Continue'
    $sortie = @(& $fs behavior query DisableDeleteNotify 2>&1 | ForEach-Object { [string]$_ })
    $valeurs = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($l in $sortie) {
        $m = [regex]::Match($l, '(NTFS|ReFS)\D*?DisableDeleteNotify\s*=\s*(\d+)')
        if ($m.Success) { $valeurs.Add(@{ Fs = $m.Groups[1].Value; Valeur = [int]$m.Groups[2].Value }) }
    }
    if ($valeurs.Count -eq 0) {
        foreach ($l in $sortie) {
            $m = [regex]::Match($l, 'DisableDeleteNotify\s*=\s*(\d+)')
            if ($m.Success) { $valeurs.Add(@{ Fs = ''; Valeur = [int]$m.Groups[1].Value }) }
        }
    }
    return @{ Valeurs = $valeurs.ToArray(); Brut = ($sortie -join [Environment]::NewLine); Code = $LASTEXITCODE }
}

# Durée des derniers démarrages : événement 100 du journal Diagnostics-Performance (valeurs en ms, champs nommés)
function Get-DiagDemarrages {
    param([int]$Max = 10)
    $res = New-Object 'System.Collections.Generic.List[hashtable]'
    $evenements = @(Get-WinEvent -LogName $DiagJournalDemarrage -FilterXPath ('*[System[EventID={0}]]' -f $DiagIdDemarrage) -MaxEvents $Max -ErrorAction Stop)
    foreach ($ev in $evenements) {
        $donnees = @{}
        try {
            $x = [xml]$ev.ToXml()
            foreach ($d in @($x.Event.EventData.Data)) {
                $nom = [string]$d.GetAttribute('Name')
                if ($nom) { $donnees[$nom] = [string]$d.InnerText }
            }
        } catch { }
        $res.Add(@{ Date = $ev.TimeCreated; Total = (ConvertTo-MesNombre $donnees['BootTime']); Principal = (ConvertTo-MesNombre $donnees['MainPathBootTime']); Apres = (ConvertTo-MesNombre $donnees['BootPostBootTime']) })
    }
    return $res.ToArray()
}

# ---------- Chargeur et stockage ----------
# Libellé du type de bus d'un disque (code numérique STORAGE_BUS_TYPE ou texte déjà converti)
function Get-StoLibelleBus {
    param($Bus)
    if ($null -eq $Bus) { return '' }
    $codes = @{ 1 = 'SCSI'; 2 = 'ATAPI'; 3 = 'ATA'; 4 = '1394'; 5 = 'SSA'; 6 = 'Fibre Channel'; 7 = 'USB'; 8 = 'RAID'; 9 = 'iSCSI'; 10 = 'SAS'; 11 = 'SATA'; 12 = 'SD'; 13 = 'MMC'; 14 = 'Virtual'; 15 = 'File Backed Virtual'; 16 = 'Storage Spaces'; 17 = 'NVMe' }
    $n = 0
    if ([int]::TryParse([string]$Bus, [ref]$n)) {
        if ($codes.ContainsKey($n)) { return $codes[$n] }
        return ('code ' + $n)
    }
    return [string]$Bus
}

# Tâche : lecteurs (lettre, type, système de fichiers, taille, espace libre, bus) ; lecteurs réseau et optiques exclus
function Get-StoLecteurs {
    $bus = @{}
    try {
        foreach ($p in @(Get-Partition -ErrorAction Stop | Where-Object { $_.DriveLetter })) {
            try {
                $d = Get-Disk -Number $p.DiskNumber -ErrorAction Stop
                $bus[([string]$p.DriveLetter).ToUpperInvariant()] = @{ Bus = (Get-StoLibelleBus $d.BusType); Disque = [string]$d.FriendlyName }
            } catch { }
        }
    } catch { Write-Log ('Stockage : type de bus non lu (' + $_.Exception.Message + ').') }
    $res = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($dr in [IO.DriveInfo]::GetDrives()) {
        $type = [string]$dr.DriveType
        if (@('Network', 'CDRom', 'NoRootDirectory') -contains $type) { continue }
        $lettre = $dr.Name.Substring(0, 1).ToUpperInvariant()
        $l = @{ Lettre = $lettre; Pret = [bool]$dr.IsReady; TypeLecteur = $type; Fs = ''; Etiquette = ''; Taille = [double]0; Libre = [double]0; Bus = ''; Disque = '' }
        if ($bus.ContainsKey($lettre)) { $l.Bus = $bus[$lettre].Bus; $l.Disque = $bus[$lettre].Disque }
        if ($dr.IsReady) {
            try { $l.Fs = [string]$dr.DriveFormat; $l.Etiquette = [string]$dr.VolumeLabel; $l.Taille = [double]$dr.TotalSize; $l.Libre = [double]$dr.AvailableFreeSpace } catch { }
        }
        $res.Add($l)
    }
    $Sync.Resultat = $res.ToArray()
}

# État de Win32_Battery (repli si root\wmi ne répond pas) : BatteryStatus 2 = secteur, 1 = décharge
function Get-StoEtatWin32Batterie {
    param($Cim)
    $b = @(Get-MesInstancesCim -Cim $Cim -Requete 'SELECT BatteryStatus, EstimatedChargeRemaining FROM Win32_Battery')
    if ($b.Count -eq 0) { return $null }
    return @{ Statut = [int]$b[0].BatteryStatus; Pourcentage = [double]$b[0].EstimatedChargeRemaining }
}

# Tâche : relevé de la batterie toutes les 10 s pendant 3 min, puis verdict (décharge sur secteur, décharges brèves tolérées)
function Invoke-StoVerifChargeur {
    param([hashtable]$Entree)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $intervalle = [math]::Max(1, [int]$Entree.Intervalle)
    $nombre = [int][math]::Floor([double]$Entree.Duree / $intervalle) + 1
    $releves = New-Object 'System.Collections.Generic.List[hashtable]'
    $cim = New-MesSessionCim
    try {
        for ($i = 0; $i -lt $nombre; $i++) {
            if ($i -gt 0) { Start-Sleep -Seconds $intervalle }
            $b = Get-MesEtatBatterie -Cim $cim
            $w = Get-StoEtatWin32Batterie -Cim $cim
            $releves.Add(@{ T = $i * $intervalle; B = $b; W = $w })
            if (($i -gt 0) -and ((($i * $intervalle) % 60) -eq 0)) { Write-Log ('Vérification du chargeur : {0} min écoulée(s).' -f (($i * $intervalle) / 60)) }
        }
    } finally { Remove-MesSessionCim -Cim $cim }
    # Comptes : secteur présent, décharge pendant que le secteur est présent
    $avecSecteur = 0
    $decharges = 0
    $charges = 0
    $sommeDecharge = [double]0
    $sommeCharge = [double]0
    $sourceRoot = $false
    foreach ($r in $releves) {
        $secteur = $false
        $decharge = $false
        if ($r.B) {
            $sourceRoot = $true
            $secteur = [bool]$r.B.Secteur
            $decharge = [bool]$r.B.Decharge -or ([double]$r.B.DechargeMw -gt 0)
            if ($decharge -and ([double]$r.B.DechargeMw -gt 0)) { $sommeDecharge += [double]$r.B.DechargeMw / 1000 }
            if ([double]$r.B.ChargeMw -gt 0) { $charges++; $sommeCharge += [double]$r.B.ChargeMw / 1000 }
        } elseif ($r.W) {
            $secteur = ($r.W.Statut -ne 1)
            $decharge = ($r.W.Statut -eq 1)
        } else { continue }
        if ($secteur) { $avecSecteur++; if ($decharge) { $decharges++ } }
    }
    $sansDonnees = @($releves | Where-Object { (-not $_.B) -and (-not $_.W) }).Count
    $premier = $null
    $dernier = $null
    foreach ($r in $releves) {
        if ($r.B -and (-not [double]::IsNaN([double]$r.B.CapaciteMwh))) {
            if ($null -eq $premier) { $premier = [double]$r.B.CapaciteMwh }
            $dernier = [double]$r.B.CapaciteMwh
        }
    }
    $variation = ''
    if (($null -ne $premier) -and ($null -ne $dernier)) { $variation = (' ; capacité restante : {0} mWh entre le premier et le dernier relevé' -f ($dernier - $premier).ToString('+0;-0;0', $ci)) }
    $niveau = 'ok'
    if ($sansDonnees -eq $releves.Count) {
        $niveau = 'info'
        $verdict = 'Aucune batterie lisible : vérification impossible sur cet appareil.'
    } elseif ($avecSecteur -lt ($releves.Count / 2)) {
        $niveau = 'info'
        $verdict = ('Le secteur n''est détecté que sur {0} relevé(s) sur {1} : branchez le chargeur pendant la partie, puis relancez la vérification.' -f $avecSecteur, $releves.Count)
    } elseif ($decharges -gt ($avecSecteur / 2)) {
        $niveau = 'alerte'
        $moyenne = ''
        if ($decharges -gt 0 -and $sommeDecharge -gt 0) { $moyenne = (' (décharge moyenne {0} W)' -f ($sommeDecharge / $decharges).ToString('0.0')) }
        $verdict = ('La batterie se décharge alors que le secteur est branché : {0} relevé(s) sur {1}{2}{3}. Le chargeur ou la station ne fournit pas assez : utilisez le chargeur 65 W d''origine ou une station USB-PD d''au moins 65 W, branchée sur le port prévu ; avec un chargeur plus puissant, vérifiez que le « Travel Mode » d''Armoury Crate SE (qui plafonne la charge à 65 W) est désactivé.' -f $decharges, $avecSecteur, $moyenne, $variation)
    } elseif ($decharges -gt 0) {
        $verdict = ('Le chargeur suffit : décharges brèves sur {0} relevé(s) sur {1}, tolérées (pointes de puissance de quelques secondes){2}.' -f $decharges, $avecSecteur, $variation)
    } elseif ($charges -gt 0) {
        $verdict = ('Le chargeur suffit : la batterie ne se décharge pas et se recharge (en moyenne {0} W){1}.' -f ($sommeCharge / $charges).ToString('0.0'), $variation)
    } else {
        $verdict = ('Le chargeur suffit : la batterie ne se décharge pas ; elle ne se recharge pas non plus (limite de charge atteinte ou passage direct du courant, probablement){0}.' -f $variation)
    }
    if (-not $sourceRoot) { $verdict += ' Mesure faite avec Win32_Battery (moins précise : pas de puissance).' }
    # Traces : relevés (CSV) et verdict (repris par le relevé technique)
    try {
        $dossier = Split-Path -Path $Entree.Journal -Parent
        [void](New-Item -ItemType Directory -Path $dossier -Force)
        $csv = New-Object System.Text.StringBuilder
        [void]$csv.AppendLine('Secondes,Secteur,EnCharge,EnDecharge,Charge_mW,Decharge_mW,Capacite_mWh,StatutWin32,Pourcentage')
        foreach ($r in $releves) {
            $champs = @([string]$r.T, '', '', '', '', '', '', '', '')
            if ($r.B) { $champs[1] = [string][int]$r.B.Secteur; $champs[2] = [string][int]$r.B.Charge; $champs[3] = [string][int]$r.B.Decharge; $champs[4] = Format-MesInvariant $r.B.ChargeMw; $champs[5] = Format-MesInvariant $r.B.DechargeMw; $champs[6] = Format-MesInvariant $r.B.CapaciteMwh }
            if ($r.W) { $champs[7] = [string]$r.W.Statut; $champs[8] = Format-MesInvariant $r.W.Pourcentage }
            [void]$csv.AppendLine(($champs -join ','))
        }
        $nom = 'chargeur_{0}.csv' -f (Get-Date).ToString('yyyy-MM-dd_HH-mm-ss', $ci)
        [IO.File]::WriteAllText((Join-Path $dossier $nom), $csv.ToString(), (New-Object Text.UTF8Encoding($false)))
        [IO.File]::AppendAllText($Entree.Journal, ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $ci) + ' - ' + $verdict + [Environment]::NewLine), [Text.Encoding]::UTF8)
    } catch { Write-Log ('Vérification du chargeur : trace non enregistrée (' + $_.Exception.Message + ').') }
    $Sync.Resultat = @{ Niveau = $niveau; Verdict = $verdict; Releves = $releves.Count }
}

# Tâche : test de débit séquentiel (fichier temporaire écrit puis relu sans cache, supprimé dans le bloc finally)
function Invoke-StoTestDebit {
    param([hashtable]$Entree)
    if (-not ('OptimiseurPC.StoDebit' -as [type])) { throw 'Le composant de mesure du débit n''a pas pu être compilé : test non disponible.' }
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $racine = ([string]$Entree.Lettre).Substring(0, 1).ToUpperInvariant() + ':\'
    $lecteur = New-Object IO.DriveInfo($racine)
    if (-not $lecteur.IsReady) { $Sync.Resultat = @{ Refus = ('Le lecteur {0} n''est pas prêt.' -f $racine) }; return }
    $besoin = ([double]$Entree.TailleMo + [double]$Entree.MargeMo) * 1MB
    if ([double]$lecteur.AvailableFreeSpace -lt $besoin) {
        $Sync.Resultat = @{ Refus = ('Espace libre insuffisant sur {0} : {1} disponibles, {2} nécessaires (fichier de test et marge de sécurité). Aucun fichier n''a été écrit.' -f $racine, (Format-Taille ([double]$lecteur.AvailableFreeSpace)), (Format-Taille $besoin)) }
        return
    }
    $chemin = Join-Path $racine ('OptimiseurPC_test_debit_{0}.tmp' -f [guid]::NewGuid().ToString('N').Substring(0, 8))
    $ecriture = [double]::NaN
    $lecture = [double]::NaN
    Write-Log ('Test de débit : écriture puis lecture de {0} Mo sur {1} (fichier temporaire {2}).' -f $Entree.TailleMo, $racine, $chemin)
    try {
        $ecriture = [OptimiseurPC.StoDebit]::Ecrire($chemin, [int]$Entree.TailleMo)
        $lecture = [OptimiseurPC.StoDebit]::Lire($chemin)
    } finally {
        # Appels .NET : ils s'exécutent même si l'utilisateur annule la tâche
        try { if ([IO.File]::Exists($chemin)) { [IO.File]::Delete($chemin) } } catch { }
        if ([IO.File]::Exists($chemin)) { Write-Log ('Fichier temporaire non supprimé : ' + $chemin + ' (supprimez-le à la main).') }
    }
    $ligne = ('{0} - {1} ({2}, {3}) : écriture {4} Mo/s ; lecture {5} Mo/s ; fichier de {6} Mo' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $ci), $racine, $lecteur.DriveType, $lecteur.DriveFormat, $ecriture.ToString('0.0', $ci), $lecture.ToString('0.0', $ci), $Entree.TailleMo)
    try {
        [void](New-Item -ItemType Directory -Path (Split-Path -Path $Entree.Journal -Parent) -Force)
        [IO.File]::AppendAllText($Entree.Journal, $ligne + [Environment]::NewLine, [Text.Encoding]::UTF8)
    } catch { }
    $Sync.Resultat = @{ Lettre = $racine; Ecriture = $ecriture; Lecture = $lecture; Fs = [string]$lecteur.DriveFormat; TypeLecteur = [string]$lecteur.DriveType }
}
