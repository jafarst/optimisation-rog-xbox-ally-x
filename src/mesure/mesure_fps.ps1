# ---------- Images par seconde : journal d'AMD Software (format non vérifié) et PresentMon (outil tiers facultatif) ----------
# Fichier CSV le plus récent des dossiers AMD\CN de tous les profils (l'application tourne en administrateur)
function Find-MesJournalAmd {
    $dossiers = New-Object 'System.Collections.Generic.List[string]'
    foreach ($p in @(Get-RelProfils)) { $dossiers.Add((Join-Path $p.FullName $MesJournalAmdRelatif)) }
    if ($env:LOCALAPPDATA) { $dossiers.Add((Join-Path $env:LOCALAPPDATA 'AMD\CN')) }
    $meilleur = $null
    foreach ($d in @($dossiers | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $d -Filter '*.csv' -File -Recurse -Force -ErrorAction SilentlyContinue)) {
            if ((-not $meilleur) -or ($f.LastWriteTime -gt $meilleur.LastWriteTime)) { $meilleur = $f }
        }
    }
    if ($meilleur) { return $meilleur.FullName }
    return $null
}

# Séparateur le plus fréquent d'une ligne : virgule, point-virgule ou tabulation
function Get-MesSeparateur {
    param([string]$Ligne)
    $meilleur = ','
    $nombre = -1
    foreach ($s in @(',', ';', "`t")) {
        $n = $Ligne.Split([char]$s).Length - 1
        if ($n -gt $nombre) { $nombre = $n; $meilleur = $s }
    }
    return $meilleur
}

# Indice de la première colonne dont le nom correspond au motif (et pas au motif d'exclusion) ; -1 sinon
function Find-MesColonne {
    param([string[]]$Noms, [string]$Motif, [string]$Exclure)
    for ($i = 0; $i -lt $Noms.Length; $i++) {
        if (($Noms[$i] -match $Motif) -and ((-not $Exclure) -or ($Noms[$i] -notmatch $Exclure))) { return $i }
    }
    return -1
}

# Analyse du journal d'AMD Software : colonnes reconnues par leur nom, moyenne et 1 % bas. Ne lève pas d'exception.
function Get-MesAnalyseJournalAmd {
    param([string]$Fichier)
    $r = @{ Fichier = $Fichier; Reconnu = $false; EnTete = ''; Texte = ''; Moyenne = $null; Bas1 = $null }
    $lignes = $null
    try { $lignes = Read-MesLignesFichier -Chemin $Fichier } catch { $r.Texte = 'Lecture impossible : ' + $_.Exception.Message; return $r }
    if ($lignes.Count -lt 2) { $r.Texte = 'Le fichier ne contient pas de données (moins de deux lignes).'; return $r }
    # Ligne d'en-tête : parmi les 40 premières, celle qui nomme les fps ou les temps d'image, sinon la première ligne de texte à 3 champs ou plus
    $iEnTete = -1
    $sep = ','
    for ($i = 0; $i -lt [math]::Min(40, $lignes.Count); $i++) {
        $s = Get-MesSeparateur -Ligne $lignes[$i]
        if (($lignes[$i].Split([char]$s).Length -ge 3) -and ($lignes[$i] -match '[A-Za-z]')) {
            if ($iEnTete -lt 0) { $iEnTete = $i; $sep = $s }
            if ($lignes[$i] -match '(?i)fps|frame') { $iEnTete = $i; $sep = $s; break }
        }
    }
    if ($iEnTete -lt 0) {
        $r.EnTete = $lignes[0]
        $r.Texte = 'Format non reconnu : aucune ligne d''en-tête trouvée.'
        return $r
    }
    $r.EnTete = $lignes[$iEnTete]
    $noms = @($lignes[$iEnTete].Split([char]$sep) | ForEach-Object { $_.Trim().Trim('"').Trim() })
    $iFps = Find-MesColonne -Noms $noms -Motif '(?i)\bfps\b|frame ?rate|framerate|images par seconde|fr.quence d.images' -Exclure '(?i)99|1 ?%|0[.,]1|low|bas|min|max|time|temps'
    $iTemps = Find-MesColonne -Noms $noms -Motif '(?i)frame ?time|frametime|temps d.image|msbetweenpresents'
    $i99 = Find-MesColonne -Noms $noms -Motif '(?i)99'
    $iTemperatures = @(for ($i = 0; $i -lt $noms.Length; $i++) { if ($noms[$i] -match '(?i)temp') { $i } })
    $iPuissances = @(for ($i = 0; $i -lt $noms.Length; $i++) { if ($noms[$i] -match '(?i)power|puissance|\bTBP\b|watt') { $i } })
    if (($iFps -lt 0) -and ($iTemps -lt 0)) {
        $r.Texte = 'Colonnes non reconnues (aucune colonne de fps ni de temps d''image).'
        return $r
    }
    $indices = @(@($iFps, $iTemps, $i99) + $iTemperatures + $iPuissances | Where-Object { $_ -ge 0 } | Select-Object -Unique)
    $series = @{}
    foreach ($k in $indices) { $series[$k] = New-Object 'System.Collections.Generic.List[double]' }
    for ($i = $iEnTete + 1; $i -lt $lignes.Count; $i++) {
        if ([string]::IsNullOrWhiteSpace($lignes[$i])) { continue }
        $champs = $lignes[$i].Split([char]$sep)
        if ($champs.Length -lt [math]::Min(3, $noms.Length)) { continue }
        foreach ($k in $indices) {
            $v = [double]::NaN
            if ($k -lt $champs.Length) { $v = ConvertTo-MesNombre -Texte $champs[$k] }
            $series[$k].Add($v)
        }
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Fichier : ' + $Fichier)
    $reconnues = New-Object 'System.Collections.Generic.List[string]'
    if ($iFps -ge 0) { $reconnues.Add('images par seconde = « ' + $noms[$iFps] + ' »') }
    if ($iTemps -ge 0) { $reconnues.Add('temps d''image = « ' + $noms[$iTemps] + ' »') }
    if ($i99 -ge 0) { $reconnues.Add('99e centile = « ' + $noms[$i99] + ' »') }
    [void]$sb.AppendLine('Colonnes reconnues : ' + ($reconnues -join ' ; '))
    # Moyenne des fps : relevés à 0 (écrans de chargement, jeu en pause) ignorés
    if ($iFps -ge 0) {
        $positifs = New-Object 'System.Collections.Generic.List[double]'
        $zeros = 0
        foreach ($v in $series[$iFps]) { if ($v -gt 0) { $positifs.Add($v) } elseif ($v -eq 0) { $zeros++ } }
        $s = Get-MesStatistiques -Valeurs $positifs
        if ($s) {
            $r.Moyenne = $s.Moyenne
            [void]$sb.AppendLine(('Relevés : {0} (relevés à 0 ignorés : {1})' -f $s.N, $zeros))
            [void]$sb.AppendLine('Images par seconde moyennes : ' + (Format-MesAffichage $s.Moyenne))
            if ($iTemps -lt 0) {
                $r.Bas1 = Get-MesCentile -Trie $s.Trie -Pourcentage 1
                [void]$sb.AppendLine('1 % bas (approximation : 1er centile des relevés de fps) : ' + (Format-MesAffichage $r.Bas1))
            }
        } else { [void]$sb.AppendLine('Aucune valeur de fps exploitable.') }
    }
    if ($iTemps -ge 0) {
        $positifs = New-Object 'System.Collections.Generic.List[double]'
        foreach ($v in $series[$iTemps]) { if ($v -gt 0) { $positifs.Add($v) } }
        $s = Get-MesStatistiques -Valeurs $positifs
        if ($s) {
            $p99 = Get-MesCentile -Trie $s.Trie -Pourcentage 99
            if ($p99 -gt 0) { $r.Bas1 = 1000 / $p99 }
            if (($null -eq $r.Moyenne) -and ($s.Moyenne -gt 0)) { $r.Moyenne = 1000 / $s.Moyenne; [void]$sb.AppendLine('Images par seconde moyennes (1000 / temps d''image moyen) : ' + (Format-MesAffichage $r.Moyenne)) }
            [void]$sb.AppendLine('1 % bas (1000 / 99e centile des temps d''image, en ms) : ' + (Format-MesAffichage $r.Bas1))
        }
    }
    if ($i99 -ge 0) {
        $s = Get-MesStatistiques -Valeurs $series[$i99]
        if ($s) { [void]$sb.AppendLine('99e centile fourni par AMD Software (médiane des relevés) : ' + (Format-MesAffichage $s.Mediane)) }
    }
    foreach ($groupe in @(@('Températures', $iTemperatures), @('Puissances', $iPuissances))) {
        $parties = New-Object 'System.Collections.Generic.List[string]'
        foreach ($k in @($groupe[1])) {
            if ($k -eq $iFps -or $k -eq $iTemps -or $k -eq $i99) { continue }
            $s = Get-MesStatistiques -Valeurs $series[$k]
            if ($s) { $parties.Add(('{0} : {1} / {2}' -f $noms[$k], (Format-MesAffichage $s.Moyenne), (Format-MesAffichage $s.Max))) }
        }
        if ($parties.Count -gt 0) { [void]$sb.AppendLine($groupe[0] + ' (moyenne / maximum) : ' + ($parties -join ' ; ')) }
    }
    [void]$sb.AppendLine('Le journal d''AMD Software note une valeur par intervalle (0,25 à 5 s) : le 1 % bas en est une approximation.')
    $r.Reconnu = $true
    $r.Texte = $sb.ToString()
    return $r
}

# Analyse d'un CSV de PresentMon : colonne MsBetweenPresents (ou FrameTime), images du processus choisi
function Get-MesAnalysePresentMon {
    param([string]$Fichier, [string]$Processus)
    $r = @{ Fichier = $Fichier; Reconnu = $false; Texte = ''; Moyenne = $null; Bas1 = $null }
    $lignes = Read-MesLignesFichier -Chemin $Fichier
    if ($lignes.Count -lt 2) { $r.Texte = 'Aucune image capturée. Le jeu tournait-il, au premier plan, et le nom du processus est-il exact ?'; return $r }
    $noms = @($lignes[0].Split(',') | ForEach-Object { $_.Trim().Trim('"') })
    $iMs = [array]::IndexOf($noms, 'MsBetweenPresents')
    if ($iMs -lt 0) { $iMs = [array]::IndexOf($noms, 'FrameTime') }
    $iApp = [array]::IndexOf($noms, 'Application')
    if ($iMs -lt 0) { $r.Texte = 'Colonnes MsBetweenPresents et FrameTime absentes. En-tête : ' + $lignes[0]; return $r }
    $cible = ([string]$Processus).ToLowerInvariant()
    $tous = New-Object 'System.Collections.Generic.List[double]'
    $filtres = New-Object 'System.Collections.Generic.List[double]'
    for ($i = 1; $i -lt $lignes.Count; $i++) {
        $c = $lignes[$i].Split(',')
        if ($c.Length -le $iMs) { continue }
        $v = ConvertTo-MesNombre -Texte $c[$iMs]
        if ([double]::IsNaN($v) -or ($v -le 0)) { continue }
        $tous.Add($v)
        if (($iApp -ge 0) -and ($iApp -lt $c.Length) -and ($c[$iApp].Trim().Trim('"').ToLowerInvariant() -eq $cible)) { $filtres.Add($v) }
    }
    $serie = $filtres
    $note = ''
    if ($filtres.Count -eq 0) {
        $serie = $tous
        if ($tous.Count -gt 0) { $note = 'Aucune image attribuée à ' + $Processus + ' : toutes les images capturées sont prises en compte.' }
    }
    $s = Get-MesStatistiques -Valeurs $serie
    if (-not $s) { $r.Texte = 'Aucune image exploitable dans le fichier.'; return $r }
    $somme = [double]0
    foreach ($v in $serie) { $somme += $v }
    $p99 = Get-MesCentile -Trie $s.Trie -Pourcentage 99
    $r.Moyenne = 1000 / $s.Moyenne
    if ($p99 -gt 0) { $r.Bas1 = 1000 / $p99 }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Fichier : ' + $Fichier)
    [void]$sb.AppendLine(('Images analysées : {0} sur {1} de capture ; colonne {2}' -f $s.N, (Format-MesDuree ($somme / 1000)), $noms[$iMs]))
    if ($note) { [void]$sb.AppendLine($note) }
    [void]$sb.AppendLine('Images par seconde moyennes (1000 / temps moyen entre deux images) : ' + (Format-MesAffichage $r.Moyenne))
    [void]$sb.AppendLine('1 % bas (1000 / 99e centile du temps entre deux images) : ' + (Format-MesAffichage $r.Bas1))
    [void]$sb.AppendLine('Temps entre deux images : médiane ' + (Format-MesAffichage $s.Mediane 'N2') + ' ms ; maximum ' + (Format-MesAffichage $s.Max 'N1') + ' ms')
    $r.Reconnu = $true
    $r.Texte = $sb.ToString()
    return $r
}

# Tâche : lance PresentMon (déposé par l'utilisateur) pour une durée fixe, sans fenêtre, puis analyse le CSV
function Invoke-MesPresentMon {
    param([hashtable]$Entree)
    # Exécutable lancé en administrateur : signature d'Intel exigée (le dossier « outils » est inscriptible sans élévation)
    $controle = Test-MesPresentMonSigne -Chemin ([string]$Entree.Exe)
    if (-not $controle.Ok) {
        Write-Log ('PresentMon non lancé : ' + $controle.Raison)
        $Sync.Resultat = @{ Reconnu = $false; Texte = ('PresentMon n''a pas été lancé : {0}. Supprimez ce fichier du dossier « outils », puis utilisez « Télécharger PresentMon (Intel) ».' -f $controle.Raison) }
        return
    }
    [void](New-Item -ItemType Directory -Path (Split-Path -Path $Entree.Fichier -Parent) -Force)
    $duree = [int]$Entree.Duree
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = [string]$Entree.Exe
    # Options vérifiées dans le README officiel de l'application console (26/11/2026)
    $info.Arguments = ('--process_name "{0}" --output_file "{1}" --timed {2} --terminate_after_timed --no_console_stats --stop_existing_session --session_name {3} --terminate_on_proc_exit' -f $Entree.Processus, $Entree.Fichier, $duree, $Entree.NomSession)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    Write-Log ('PresentMon : capture de {0} s sur {1}.' -f $duree, $Entree.Processus)
    $p = $null
    $force = $false
    $code = $null
    try {
        $p = [Diagnostics.Process]::Start($info)
        $limite = [DateTime]::Now.AddSeconds($duree + 90)
        # Attente par pas de 500 ms : le bouton « Annuler la tâche » reste efficace
        while (-not $p.WaitForExit(500)) {
            if ([DateTime]::Now -gt $limite) { Write-Log 'PresentMon ne s''est pas arrêté à temps : arrêt forcé.'; $force = $true; break }
        }
    } finally {
        if ($p) {
            try { if (-not $p.HasExited) { $p.Kill(); $force = $true; [void]$p.WaitForExit(5000) } } catch { }
            try { $code = $p.ExitCode } catch { }
            try { $p.Dispose() } catch { }
        }
        if ($force) {
            # Ferme la session de trace laissée ouverte par un arrêt forcé
            try {
                $arret = New-Object Diagnostics.ProcessStartInfo
                $arret.FileName = [string]$Entree.Exe
                $arret.Arguments = '--terminate_existing_session --session_name ' + $Entree.NomSession
                $arret.UseShellExecute = $false
                $arret.CreateNoWindow = $true
                $q = [Diagnostics.Process]::Start($arret)
                if ($q) { try { [void]$q.WaitForExit(10000) } finally { $q.Dispose() } }
            } catch { }
        }
    }
    if (-not [IO.File]::Exists($Entree.Fichier)) {
        $Sync.Resultat = @{ Reconnu = $false; Texte = ('PresentMon n''a produit aucun fichier (code de sortie : {0}). Vérifiez que le jeu tourne et que le nom du processus est exact.' -f $code); Moyenne = $null; Bas1 = $null }
        return
    }
    $Sync.Resultat = Get-MesAnalysePresentMon -Fichier $Entree.Fichier -Processus $Entree.Processus
}
