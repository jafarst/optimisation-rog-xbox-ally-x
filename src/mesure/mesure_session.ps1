# ---------- Mesure d'une session de jeu (tâche de fond, drapeau d'arrêt $Sync.MesArret) ----------
# Disponibilité de chaque source, testée une fois au début (évite de relancer toutes les 2 s une requête qui échoue)
function Initialize-MesDispo {
    param($Cim)
    $d = @{ Gpu = $false; GpuMem = $false; Zones = $false; RequeteZones = ''; ColonnesZones = @{}; Cpu = $false; RequeteCpu = ''; Mem = $false; Batterie = $false }
    try { [void](Get-MesInstancesCim -Cim $Cim -Requete ('SELECT Name FROM ' + $MesClasseGpuMoteur) -Strict); $d.Gpu = $true }
    catch { Write-Log ('Mesure : occupation du circuit graphique non disponible (' + $_.Exception.Message + ').') }
    try { [void](Get-MesInstancesCim -Cim $Cim -Requete ('SELECT Name FROM ' + $MesClasseGpuMemoire) -Strict); $d.GpuMem = $true }
    catch { Write-Log ('Mesure : mémoire graphique non disponible (' + $_.Exception.Message + ').') }
    # Zones thermiques : avec la température haute précision si Windows la fournit, sinon sans
    $zones = $null
    foreach ($requete in @(('SELECT Name, Temperature, HighPrecisionTemperature, PercentPassiveLimit, ThrottleReasons FROM ' + $MesClasseZoneThermique),
                           ('SELECT Name, Temperature, PercentPassiveLimit, ThrottleReasons FROM ' + $MesClasseZoneThermique))) {
        try { $zones = @(Get-MesInstancesCim -Cim $Cim -Requete $requete -Strict); $d.RequeteZones = $requete; break } catch { $zones = $null }
    }
    if (($null -ne $zones) -and ($zones.Count -gt 0)) {
        $d.Zones = $true
        foreach ($z in $zones) {
            $nom = [string]$z.Name
            if ($d.ColonnesZones.ContainsKey($nom)) { continue }
            $base = 'Zone_' + ($nom -replace '[^A-Za-z0-9]', '')
            if ($base -eq 'Zone_') { $base = 'Zone_' + ($d.ColonnesZones.Count + 1) }
            $colonne = $base + '_C'
            $k = 2
            while (@($d.ColonnesZones.Values) -contains $colonne) { $colonne = $base + '_' + $k + '_C'; $k++ }
            $d.ColonnesZones[$nom] = $colonne
        }
    } else { Write-Log 'Mesure : aucune zone thermique exposée par Windows.' }
    foreach ($requete in @(("SELECT PercentProcessorTime, PercentProcessorPerformance, ProcessorFrequency FROM " + $MesClasseProcesseur + " WHERE Name='_Total'"),
                           "SELECT PercentProcessorTime FROM Win32_PerfFormattedData_PerfOS_Processor WHERE Name='_Total'")) {
        try { [void](Get-MesInstancesCim -Cim $Cim -Requete $requete -Strict); $d.Cpu = $true; $d.RequeteCpu = $requete; break } catch { }
    }
    if (-not $d.Cpu) { Write-Log 'Mesure : charge du processeur non disponible.' }
    try { [void](Get-MesInstancesCim -Cim $Cim -Requete ('SELECT AvailableMBytes FROM ' + $MesClasseMemoire) -Strict); $d.Mem = $true } catch { }
    $d.Batterie = [bool](Get-MesEtatBatterie -Cim $Cim)
    return $d
}

# Un relevé : table colonne -> valeur (NaN si la valeur manque). Ne lève pas d'exception.
function Get-MesEchantillon {
    param($Cim, [hashtable]$Dispo, [bool]$Asus, [bool]$Gpu = $true)
    $e = @{}
    # Les compteurs du circuit graphique (une instance par moteur et par processus) sont coûteux : lus moins souvent
    if ($Dispo.Gpu -and $Gpu) {
        $instances = @(Get-MesInstancesCim -Cim $Cim -Requete ('SELECT Name, UtilizationPercentage FROM ' + $MesClasseGpuMoteur + " WHERE Name LIKE '%engtype_3D%'"))
        $somme = [double]0
        foreach ($i in $instances) { $somme += [double]$i.UtilizationPercentage }
        # Somme des moteurs 3D de tous les processus, plafonnée à 100 %
        $e['Gpu3D_Pct'] = [math]::Min([double]100, $somme)
    }
    if ($Dispo.GpuMem -and $Gpu) {
        $instances = @(Get-MesInstancesCim -Cim $Cim -Requete ('SELECT Name, DedicatedUsage, SharedUsage FROM ' + $MesClasseGpuMemoire))
        if ($instances.Count -gt 0) {
            $dediee = [double]0
            $partagee = [double]0
            foreach ($i in $instances) { $dediee += [double]$i.DedicatedUsage; $partagee += [double]$i.SharedUsage }
            $e['GpuMemDediee_Mo'] = $dediee / 1MB
            $e['GpuMemPartagee_Mo'] = $partagee / 1MB
        }
    }
    if ($Dispo.Zones) {
        $requete = $Dispo.RequeteZones
        if (-not $requete) { $requete = 'SELECT Name, Temperature, PercentPassiveLimit, ThrottleReasons FROM ' + $MesClasseZoneThermique }
        $max = [double]::NaN
        $limite = [double]::NaN
        $raisons = [double]::NaN
        foreach ($z in @(Get-MesInstancesCim -Cim $Cim -Requete $requete)) {
            $c = ConvertTo-MesCelsiusZone $z
            $nom = [string]$z.Name
            if ($Dispo.ColonnesZones -and $Dispo.ColonnesZones.ContainsKey($nom)) { $e[$Dispo.ColonnesZones[$nom]] = $c }
            if ((-not [double]::IsNaN($c)) -and ([double]::IsNaN($max) -or ($c -gt $max))) { $max = $c }
            if ($null -ne $z.PercentPassiveLimit) {
                $p = [double]$z.PercentPassiveLimit
                if ([double]::IsNaN($limite) -or ($p -lt $limite)) { $limite = $p }
            }
            if ($null -ne $z.ThrottleReasons) {
                $r = [double]$z.ThrottleReasons
                if ([double]::IsNaN($raisons) -or ($r -gt $raisons)) { $raisons = $r }
            }
        }
        $e['ZoneMax_C'] = $max
        $e['ZoneLimiteMin_Pct'] = $limite
        $e['ZoneRaisons'] = $raisons
    }
    if ($Dispo.Cpu) {
        $requete = $Dispo.RequeteCpu
        if (-not $requete) { $requete = "SELECT PercentProcessorTime, PercentProcessorPerformance, ProcessorFrequency FROM " + $MesClasseProcesseur + " WHERE Name='_Total'" }
        $p = @(Get-MesInstancesCim -Cim $Cim -Requete $requete)
        if ($p.Count -gt 0) {
            $e['CpuCharge_Pct'] = [double]$p[0].PercentProcessorTime
            $perf = $p[0].PercentProcessorPerformance
            if ($null -ne $perf) {
                $e['CpuPerf_Pct'] = [double]$perf
                # Fréquence réelle estimée = fréquence nominale x performance / 100 (méthode non vérifiée)
                if ($null -ne $p[0].ProcessorFrequency) { $e['CpuFreqEstimee_MHz'] = [double]$p[0].ProcessorFrequency * [double]$perf / 100 }
            }
        }
    }
    if ($Dispo.Mem) {
        $m = @(Get-MesInstancesCim -Cim $Cim -Requete ('SELECT AvailableMBytes FROM ' + $MesClasseMemoire))
        if ($m.Count -gt 0) { $e['MemDispo_Mo'] = [double]$m[0].AvailableMBytes }
    }
    if ($Dispo.Batterie) {
        $b = Get-MesEtatBatterie -Cim $Cim
        if ($b) {
            $e['Secteur'] = [double][int]$b.Secteur
            $e['Batterie_W'] = $b.PuissanceW
            $e['BatterieCapacite_mWh'] = $b.CapaciteMwh
        }
    }
    if ($Asus) {
        foreach ($r in @(Get-AsusCapteurs -Identifiants @([uint32]0x00120094, [uint32]0x00110013, [uint32]0x00110014))) {
            if ($r.Colonne) { $e[$r.Colonne] = $r.Valeur }
        }
    }
    return $e
}

# Texte « en direct » affiché par l'interface pendant la mesure (culture de Windows)
function Format-MesDirect {
    param([hashtable]$E, [int]$N)
    $parties = New-Object 'System.Collections.Generic.List[string]'
    $t = [TimeSpan]::FromSeconds([double]$E['Secondes'])
    $parties.Add(('Relevé n° {0}, {1:hh\:mm\:ss} depuis le début' -f $N, $t))
    if ($E.ContainsKey('Gpu3D_Pct')) { $parties.Add('Occupation 3D du circuit graphique : ' + (Format-MesAffichage $E['Gpu3D_Pct'] 'N0') + ' %') }
    if ($E.ContainsKey('GpuMemDediee_Mo')) { $parties.Add('Mémoire graphique : ' + (Format-MesAffichage $E['GpuMemDediee_Mo'] 'N0') + ' Mo dédiée, ' + (Format-MesAffichage $E['GpuMemPartagee_Mo'] 'N0') + ' Mo partagée') }
    if ($E.ContainsKey('ZoneMax_C')) { $parties.Add('Zone thermique la plus chaude (à valider) : ' + (Format-MesAffichage $E['ZoneMax_C']) + ' °C ; limitation passive : ' + (Format-MesAffichage $E['ZoneLimiteMin_Pct'] 'N0') + ' % (100 = aucune)') }
    if ($E.ContainsKey('CpuCharge_Pct')) { $parties.Add('Processeur : charge ' + (Format-MesAffichage $E['CpuCharge_Pct'] 'N0') + ' % ; performance ' + (Format-MesAffichage $E['CpuPerf_Pct'] 'N0') + ' % du nominal') }
    if ($E.ContainsKey('MemDispo_Mo')) { $parties.Add('Mémoire disponible : ' + (Format-MesAffichage $E['MemDispo_Mo'] 'N0') + ' Mo') }
    if ($E.ContainsKey('Batterie_W')) {
        $w = [double]$E['Batterie_W']
        $texte = 'n.d.'
        if (-not [double]::IsNaN($w)) { $texte = $w.ToString('+0.0;-0.0;0.0') + ' W' }
        $secteur = 'sur batterie'
        if ([double]$E['Secteur'] -eq 1) { $secteur = 'secteur branché' }
        $parties.Add('Batterie : ' + $texte + ' (+ charge, - décharge), ' + $secteur)
    }
    if ($E.ContainsKey('AsusTempCpu_C')) { $parties.Add('Capteurs ASUS (à valider) : ' + (Format-MesAffichage $E['AsusTempCpu_C'] 'N0') + ' °C ; ventilateurs ' + (Format-MesAffichage $E['AsusVentil1'] 'N0') + ' / ' + (Format-MesAffichage $E['AsusVentil2'] 'N0')) }
    return ($parties -join [Environment]::NewLine)
}

# Tâche : relève toutes les $Entree.Intervalle secondes jusqu'au drapeau d'arrêt ou à la durée maximale
function Invoke-MesSession {
    param([hashtable]$Entree)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $fichier = [string]$Entree.Fichier
    [void](New-Item -ItemType Directory -Path (Split-Path -Path $fichier -Parent) -Force)
    $intervalle = [math]::Max([double]1, [double]$Entree.Intervalle)
    $dureeMax = [double]$Entree.DureeMax
    $asus = [bool]$Entree.AsusActif -and [bool]('OptimiseurPC.AsusAcpi' -as [type])
    $periodeAsus = [math]::Max(1, [int]$Entree.AsusPeriode)
    $cim = $null
    $ecrivain = $null
    $n = 0
    try {
        $cim = New-MesSessionCim
        $dispo = Initialize-MesDispo -Cim $cim
        if ($asus) {
            $presence = -1
            try { $presence = [OptimiseurPC.AsusAcpi]::TesterPresence() } catch { }
            if ($presence -ne 0) { $asus = $false; Write-Log 'Mesure : périphérique ASUS non disponible, capteurs ASUS non relevés.' }
        }
        # Préchauffage : la première lecture des compteurs « formatés » renvoie souvent 0
        [void](Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus $false)
        $colonnes = New-Object 'System.Collections.Generic.List[string]'
        $colonnes.Add('Horodatage')
        $colonnes.Add('Secondes')
        $colonnes.Add('DureeReleve_ms')
        if ($dispo.Gpu) { $colonnes.Add('Gpu3D_Pct') }
        if ($dispo.GpuMem) { $colonnes.Add('GpuMemDediee_Mo'); $colonnes.Add('GpuMemPartagee_Mo') }
        if ($dispo.Zones) {
            foreach ($c in @('ZoneMax_C', 'ZoneLimiteMin_Pct', 'ZoneRaisons')) { $colonnes.Add($c) }
            foreach ($c in @($dispo.ColonnesZones.Values | Sort-Object)) { $colonnes.Add([string]$c) }
        }
        if ($dispo.Cpu) { foreach ($c in @('CpuCharge_Pct', 'CpuPerf_Pct', 'CpuFreqEstimee_MHz')) { $colonnes.Add($c) } }
        if ($dispo.Mem) { $colonnes.Add('MemDispo_Mo') }
        if ($dispo.Batterie) { foreach ($c in @('Secteur', 'Batterie_W', 'BatterieCapacite_mWh')) { $colonnes.Add($c) } }
        if ($asus) { foreach ($c in @('AsusTempCpu_C', 'AsusVentil1', 'AsusVentil2')) { $colonnes.Add($c) } }
        $ecrivain = New-Object IO.StreamWriter($fichier, $false, (New-Object Text.UTF8Encoding($false)))
        $ecrivain.WriteLine(($colonnes -join ','))
        $ecrivain.Flush()
        # Circuit graphique : un relevé toutes les 10 s environ (cellules vides entre deux lectures)
        $periodeGpu = [math]::Max(1, [int][math]::Ceiling(10 / $intervalle))
        $dernierGpu = @{}
        Write-Log ('Mesure de session : un relevé toutes les {0} s (circuit graphique : toutes les {1} s), fichier {2}' -f $intervalle, ($periodeGpu * $intervalle), $fichier)
        $chrono = [Diagnostics.Stopwatch]::StartNew()
        while (-not $Sync.MesArret) {
            if ($chrono.Elapsed.TotalSeconds -ge $dureeMax) { Write-Log 'Mesure de session : durée maximale atteinte, arrêt automatique.'; break }
            $lireAsus = $asus -and (($n % $periodeAsus) -eq 0)
            $lireGpu = (($n % $periodeGpu) -eq 0)
            $debutReleve = $chrono.Elapsed.TotalMilliseconds
            $e = Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus $lireAsus -Gpu $lireGpu
            $e['DureeReleve_ms'] = [math]::Round($chrono.Elapsed.TotalMilliseconds - $debutReleve, 0)
            $e['Horodatage'] = (Get-Date).ToString('s', $ci)
            $e['Secondes'] = [math]::Round($chrono.Elapsed.TotalSeconds, 1)
            $champs = foreach ($c in $colonnes) { Format-MesInvariant $e[$c] }
            $ecrivain.WriteLine(($champs -join ','))
            $ecrivain.Flush()
            $n++
            # Affichage en direct : dernières valeurs du circuit graphique conservées entre deux lectures
            foreach ($c in @('Gpu3D_Pct', 'GpuMemDediee_Mo', 'GpuMemPartagee_Mo')) { if ($e.ContainsKey($c)) { $dernierGpu[$c] = $e[$c] } }
            $direct = @{}
            foreach ($k in $e.Keys) { $direct[$k] = $e[$k] }
            foreach ($k in $dernierGpu.Keys) { if (-not $direct.ContainsKey($k)) { $direct[$k] = $dernierGpu[$k] } }
            $Sync.MesDirect = Format-MesDirect -E $direct -N $n
            # Attente jusqu'au relevé suivant, par pas de 250 ms pour réagir vite au bouton « Terminer »
            while ((-not $Sync.MesArret) -and ($chrono.Elapsed.TotalSeconds -lt ($n * $intervalle))) { Start-Sleep -Milliseconds 250 }
        }
    } finally {
        if ($ecrivain) { try { $ecrivain.Dispose() } catch { } }
        Remove-MesSessionCim -Cim $cim
    }
    Write-Log ('Mesure de session terminée : {0} relevé(s).' -f $n)
    $resume = ''
    try { $resume = Get-MesResumeSession -Fichier $fichier } catch { $resume = 'Résumé impossible : ' + $_.Exception.Message }
    $Sync.Resultat = @{ Fichier = $fichier; Releves = $n; Resume = $resume }
}

# ---------- Lecture et résumé d'un fichier de mesure ----------
function Read-MesCsv {
    param([string]$Fichier)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $style = [Globalization.NumberStyles]::Float
    $lignes = Read-MesLignesFichier -Chemin $Fichier
    $res = @{ Colonnes = @(); Series = @{}; N = 0 }
    if ($lignes.Count -lt 1) { return $res }
    $colonnes = @($lignes[0].Split(','))
    $series = @{}
    foreach ($c in $colonnes) { $series[$c] = New-Object 'System.Collections.Generic.List[double]' }
    $n = 0
    for ($i = 1; $i -lt $lignes.Count; $i++) {
        if ([string]::IsNullOrWhiteSpace($lignes[$i])) { continue }
        $champs = $lignes[$i].Split(',')
        for ($j = 0; $j -lt $colonnes.Count; $j++) {
            $d = [double]::NaN
            if ($j -lt $champs.Length) {
                $x = [double]0
                if ([double]::TryParse($champs[$j], $style, $ci, [ref]$x)) { $d = $x }
            }
            $series[$colonnes[$j]].Add($d)
        }
        $n++
    }
    $res.Colonnes = $colonnes
    $res.Series = $series
    $res.N = $n
    return $res
}

function Get-MesLibelleColonne {
    param([string]$Colonne)
    switch -Regex ($Colonne) {
        '^DureeReleve_ms$'       { return 'Durée d''un relevé par l''Optimiseur (ms)' }
        '^Gpu3D_Pct$'            { return 'Occupation 3D du circuit graphique, tous processus (%)' }
        '^GpuMemDediee_Mo$'      { return 'Mémoire graphique dédiée (Mo)' }
        '^GpuMemPartagee_Mo$'    { return 'Mémoire graphique partagée (Mo)' }
        '^ZoneMax_C$'            { return 'Zone thermique la plus chaude, à valider (°C)' }
        '^ZoneLimiteMin_Pct$'    { return 'Limitation passive la plus forte (%, 100 = aucune)' }
        '^ZoneRaisons$'          { return 'Motif de limitation (0 aucun, 1 thermique, 2 courant)' }
        '^Zone_(.+)_C$'          { return ('Zone thermique {0}, à valider (°C)' -f $matches[1]) }
        '^CpuCharge_Pct$'        { return 'Charge du processeur (%)' }
        '^CpuPerf_Pct$'          { return 'Performance du processeur (% du nominal)' }
        '^CpuFreqEstimee_MHz$'   { return 'Fréquence estimée du processeur (MHz)' }
        '^MemDispo_Mo$'          { return 'Mémoire disponible (Mo)' }
        '^Secteur$'              { return 'Secteur branché (1 = oui)' }
        '^Batterie_W$'           { return 'Batterie (W : + charge, - décharge)' }
        '^BatterieCapacite_mWh$' { return 'Capacité restante de la batterie (mWh)' }
        '^AsusTempCpu_C$'        { return 'Température processeur ASUS, à valider (°C)' }
        '^AsusVentil1$'          { return 'Ventilateur 1 ASUS, valeur décodée à valider' }
        '^AsusVentil2$'          { return 'Ventilateur 2 ASUS, valeur décodée à valider' }
    }
    return $Colonne
}

function Format-MesDuree {
    param([double]$Secondes)
    if ([double]::IsNaN($Secondes) -or ($Secondes -lt 0)) { return 'n.d.' }
    $t = [TimeSpan]::FromSeconds($Secondes)
    if ($t.TotalHours -ge 1) { return ('{0} h {1:00} min' -f [math]::Floor($t.TotalHours), $t.Minutes) }
    if ($t.TotalMinutes -ge 1) { return ('{0} min {1:00} s' -f [math]::Floor($t.TotalMinutes), $t.Seconds) }
    return ('{0} s' -f [math]::Round($Secondes))
}

# Durée cumulée au-dessus d'un seuil ; chaque valeur valide compte pour le temps écoulé depuis la valeur valide précédente
function Get-MesDureeAuDessus {
    param($Temps, $Valeurs, [double]$Seuil, [double]$Intervalle = 2)
    $total = [double]0
    $precedent = [double]::NaN
    $n = [math]::Min($Temps.Count, $Valeurs.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $v = [double]$Valeurs[$i]
        $t = [double]$Temps[$i]
        if ([double]::IsNaN($v) -or [double]::IsNaN($t)) { continue }
        $dt = $Intervalle
        if (-not [double]::IsNaN($precedent)) { $dt = $t - $precedent }
        if ($v -gt $Seuil) { $total += $dt }
        $precedent = $t
    }
    return $total
}

# Dérive : médiane des $Limite premières secondes contre médiane de la suite ; $null si l'une des deux est vide
function Get-MesDerive {
    param($Temps, $Valeurs, [double]$Limite = 600)
    $avant = New-Object 'System.Collections.Generic.List[double]'
    $apres = New-Object 'System.Collections.Generic.List[double]'
    $n = [math]::Min($Temps.Count, $Valeurs.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $v = [double]$Valeurs[$i]
        $t = [double]$Temps[$i]
        if ([double]::IsNaN($v) -or [double]::IsNaN($t)) { continue }
        if ($t -le $Limite) { $avant.Add($v) } else { $apres.Add($v) }
    }
    $a = Get-MesStatistiques -Valeurs $avant
    $b = Get-MesStatistiques -Valeurs $apres
    if ((-not $a) -or (-not $b)) { return $null }
    return @{ Avant = $a.Mediane; Apres = $b.Mediane; Ecart = $b.Mediane - $a.Mediane }
}

# Résumé texte d'une session : médiane et maximum, durée au-dessus de 85 °C, dérive après 10 minutes
function Get-MesResumeSession {
    param([string]$Fichier, [double]$Seuil = 85)
    $d = Read-MesCsv -Fichier $Fichier
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Fichier : ' + [IO.Path]::GetFileName($Fichier))
    if ($d.N -eq 0) { [void]$sb.AppendLine('Aucun relevé enregistré.'); return $sb.ToString() }
    $temps = $d.Series['Secondes']
    $duree = [double]::NaN
    if ($temps) { $st = Get-MesStatistiques -Valeurs $temps; if ($st) { $duree = $st.Max } }
    [void]$sb.AppendLine(('Durée : {0} ; {1} relevé(s)' -f (Format-MesDuree $duree), $d.N))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine(('{0,-58} {1,10} {2,10}' -f 'Mesure', 'Médiane', 'Maximum'))
    foreach ($c in $d.Colonnes) {
        if (@('Horodatage', 'Secondes') -contains $c) { continue }
        $s = Get-MesStatistiques -Valeurs $d.Series[$c]
        $med = 'n.d.'
        $max = 'n.d.'
        if ($s) { $med = Format-MesAffichage $s.Mediane; $max = Format-MesAffichage $s.Max }
        [void]$sb.AppendLine(('{0,-58} {1,10} {2,10}' -f (Get-MesLibelleColonne $c), $med, $max))
    }
    [void]$sb.AppendLine('')
    $temperatures = @(@('ZoneMax_C', 'zone thermique la plus chaude, à valider'), @('AsusTempCpu_C', 'capteur ASUS, à valider'))
    foreach ($paire in $temperatures) {
        if (-not $d.Series.ContainsKey($paire[0])) { continue }
        if (-not (Get-MesStatistiques -Valeurs $d.Series[$paire[0]])) { continue }
        $au = Get-MesDureeAuDessus -Temps $temps -Valeurs $d.Series[$paire[0]] -Seuil $Seuil
        [void]$sb.AppendLine(('Durée au-dessus de {0} °C ({1}) : {2}' -f $Seuil, $paire[1], (Format-MesDuree $au)))
    }
    if ([double]::IsNaN($duree) -or ($duree -lt 720)) {
        [void]$sb.AppendLine('Dérive : session trop courte (il faut au moins 12 minutes pour comparer les 10 premières minutes à la suite).')
    } else {
        [void]$sb.AppendLine('Dérive (médiane des 10 premières minutes -> médiane de la suite) :')
        foreach ($c in @('ZoneMax_C', 'ZoneLimiteMin_Pct', 'AsusTempCpu_C', 'AsusVentil1', 'Gpu3D_Pct', 'CpuPerf_Pct', 'Batterie_W')) {
            if (-not $d.Series.ContainsKey($c)) { continue }
            $dv = Get-MesDerive -Temps $temps -Valeurs $d.Series[$c]
            if (-not $dv) { continue }
            [void]$sb.AppendLine(('  {0} : {1} -> {2} ({3})' -f (Get-MesLibelleColonne $c), (Format-MesAffichage $dv.Avant), (Format-MesAffichage $dv.Apres), ([double]$dv.Ecart).ToString('+0.0;-0.0;0.0')))
        }
        [void]$sb.AppendLine('  Une hausse de température ou une limitation passive inférieure à 100 après 10 minutes signale une dérive thermique.')
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Rappel : les zones thermiques sont des capteurs choisis par le constructeur, pas forcément le processeur. Comparez-les au')
    [void]$sb.AppendLine('moniteur du Command Center avant de conclure. Une limitation décidée par le micrologiciel ASUS peut ne pas apparaître ici.')
    return $sb.ToString()
}

function Get-MesEcart {
    param($A, $B)
    if (($null -eq $A) -or ($null -eq $B)) { return $null }
    if ([math]::Abs([double]$A) -lt 0.000001) { return $null }
    return ([double]$B - [double]$A) / [math]::Abs([double]$A) * 100
}

# Tableau de comparaison de deux sessions : médiane, maximum et écart en % pour chaque mesure présente dans l'une des deux
function Get-MesComparaison {
    param([string]$FichierA, [string]$FichierB)
    $a = Read-MesCsv -Fichier $FichierA
    $b = Read-MesCsv -Fichier $FichierB
    $colonnes = New-Object 'System.Collections.Generic.List[string]'
    foreach ($c in (@($a.Colonnes) + @($b.Colonnes))) {
        if ((@('Horodatage', 'Secondes') -notcontains $c) -and (-not $colonnes.Contains([string]$c))) { $colonnes.Add([string]$c) }
    }
    $lignes = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($c in $colonnes) {
        $sa = $null
        $sb = $null
        if ($a.Series.ContainsKey($c)) { $sa = Get-MesStatistiques -Valeurs $a.Series[$c] }
        if ($b.Series.ContainsKey($c)) { $sb = Get-MesStatistiques -Valeurs $b.Series[$c] }
        $ligne = @{ Colonne = $c; Libelle = (Get-MesLibelleColonne $c); MedA = $null; MedB = $null; MaxA = $null; MaxB = $null }
        if ($sa) { $ligne.MedA = $sa.Mediane; $ligne.MaxA = $sa.Max }
        if ($sb) { $ligne.MedB = $sb.Mediane; $ligne.MaxB = $sb.Max }
        $ligne.EcartMed = Get-MesEcart -A $ligne.MedA -B $ligne.MedB
        $ligne.EcartMax = Get-MesEcart -A $ligne.MaxA -B $ligne.MaxB
        $lignes.Add($ligne)
    }
    $dureeA = [double]::NaN
    $dureeB = [double]::NaN
    if ($a.Series.ContainsKey('Secondes')) { $s = Get-MesStatistiques -Valeurs $a.Series['Secondes']; if ($s) { $dureeA = $s.Max } }
    if ($b.Series.ContainsKey('Secondes')) { $s = Get-MesStatistiques -Valeurs $b.Series['Secondes']; if ($s) { $dureeB = $s.Max } }
    return @{ Lignes = $lignes.ToArray(); NA = $a.N; NB = $b.N; DureeA = $dureeA; DureeB = $dureeB }
}
