# =====================================================================================================
# Essai « Avant / après » : passages (tâche de fond), statistiques hors chauffe, verdict, enregistrement JSON.
# L'Optimiseur ne modifie rien : l'utilisateur applique lui-même son changement entre les passages.
# =====================================================================================================
# Règle du verdict (voir NOTES.md) : un écart compte s'il atteint le seuil fixe de la mesure ; si au moins un état a
# deux passages ou plus, il doit EN PLUS dépasser $MesEssaiFacteurBruit fois l'écart type intra-état (regroupé).
$MesEssaiFacteurBruit = 2
$MesEssaiImagesMin    = 1000     # en dessous, 1 % bas fragile et 0,1 % bas non calculé
$MesEssaiMesureeMinS  = 90       # durée mesurée (hors chauffe) en dessous de laquelle un passage est jugé court
$MesEssaiDispersionPct = 5       # dispersion des images par seconde entre passages d'un même état jugée élevée
$MesEssaiTolerance    = 0.000001  # tolérance des comparaisons aux seuils (erreurs d'arrondi des nombres à virgule)
# Sens : 1 = plus haut est mieux, -1 = plus bas est mieux, 0 = neutre. Phrase : mesure citée dans la phrase du verdict.
$MesEssaiMesures = @(
    @{ Cle = 'FpsMoy';        Libelle = 'Images par seconde moyennes';                       Court = 'images par seconde moyennes'; Unite = 'img/s';  SeuilPct = 3;  SeuilAbs = 0;   Sens = 1;  Decimales = 1; Ecart = 'Pct'; Phrase = $true },
    @{ Cle = 'Bas1';          Libelle = '1 % bas (1000 / 99e centile du temps d''image)';    Court = '1 % bas';               Unite = 'img/s';  SeuilPct = 5;  SeuilAbs = 0;   Sens = 1;  Decimales = 1; Ecart = 'Pct'; Phrase = $true },
    @{ Cle = 'Bas01';         Libelle = '0,1 % bas (1000 / 99,9e centile)';                  Court = '0,1 % bas';             Unite = 'img/s';  SeuilPct = 10; SeuilAbs = 0;   Sens = 1;  Decimales = 1; Ecart = 'Pct'; Phrase = $true },
    @{ Cle = 'TempsImageMs';  Libelle = 'Temps d''image moyen';                              Court = 'temps d''image moyen';  Unite = 'ms';     SeuilPct = 3;  SeuilAbs = 0;   Sens = -1; Decimales = 2; Ecart = 'Pct'; Phrase = $false },
    @{ Cle = 'PuissanceW';    Libelle = 'Consommation (décharge de la batterie)';            Court = 'consommation';          Unite = 'W';      SeuilPct = 3;  SeuilAbs = 0.5; Sens = -1; Decimales = 1; Ecart = 'Abs'; Phrase = $true },
    @{ Cle = 'ImagesParWatt'; Libelle = 'Images par seconde par watt';                       Court = 'images par watt';       Unite = 'img/s/W'; SeuilPct = 3; SeuilAbs = 0;   Sens = 1;  Decimales = 2; Ecart = 'Pct'; Phrase = $false },
    @{ Cle = 'TempMoy';       Libelle = 'Température moyenne (zone la plus chaude, à valider)'; Court = 'température moyenne'; Unite = '°C';    SeuilPct = 0;  SeuilAbs = 2;   Sens = -1; Decimales = 1; Ecart = 'Abs'; Phrase = $false },
    @{ Cle = 'TempMax';       Libelle = 'Température maximale (zone la plus chaude, à valider)'; Court = 'température max';   Unite = '°C';     SeuilPct = 0;  SeuilAbs = 2;   Sens = -1; Decimales = 1; Ecart = 'Abs'; Phrase = $true },
    @{ Cle = 'AsusTempMoy';   Libelle = 'Température moyenne du capteur ASUS (à valider)';   Court = 'température ASUS moyenne'; Unite = '°C';  SeuilPct = 0;  SeuilAbs = 2;   Sens = -1; Decimales = 1; Ecart = 'Abs'; Phrase = $false },
    @{ Cle = 'AsusTempMax';   Libelle = 'Température maximale du capteur ASUS (à valider)';  Court = 'température ASUS max';  Unite = '°C';     SeuilPct = 0;  SeuilAbs = 2;   Sens = -1; Decimales = 1; Ecart = 'Abs'; Phrase = $false },
    @{ Cle = 'CpuMoy';        Libelle = 'Charge moyenne du processeur';                      Court = 'charge du processeur';  Unite = '%';      SeuilPct = 0;  SeuilAbs = 5;   Sens = 0;  Decimales = 0; Ecart = 'Abs'; Phrase = $false },
    @{ Cle = 'GpuMoy';        Libelle = 'Occupation 3D moyenne du circuit graphique';        Court = 'occupation graphique';  Unite = '%';      SeuilPct = 0;  SeuilAbs = 5;   Sens = 0;  Decimales = 0; Ecart = 'Abs'; Phrase = $false }
)
$MesEssaiRegle = 'Règle du verdict : moyenne des passages Avant contre moyenne des passages Après (passages écartés exclus, période de chauffe exclue de chaque passage). Avec un seul passage dans chaque état, un écart compte s''il atteint un seuil fixe : images par seconde moyennes 3 %, 1 % bas 5 %, 0,1 % bas 10 %, consommation 3 % et 0,5 W, températures 2 °C, occupations 5 points. Dès qu''un état a au moins deux passages, l''écart doit en plus dépasser 2 fois l''écart type entre passages du même état (dispersion regroupée des deux états).'

# ---------- Petits outils ----------
# Valeur prête pour ConvertTo-Json : NaN et infini -> $null, nombres arrondis, tables et tableaux parcourus
function ConvertTo-MesJsonPropre {
    param($Valeur)
    if ($null -eq $Valeur) { return $null }
    if ($Valeur -is [hashtable]) {
        $t = @{}
        foreach ($k in @($Valeur.Keys)) { $t[[string]$k] = ConvertTo-MesJsonPropre $Valeur[$k] }
        return $t
    }
    if (($Valeur -is [double]) -or ($Valeur -is [single]) -or ($Valeur -is [decimal])) {
        $d = [double]$Valeur
        if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $null }
        return [math]::Round($d, 4)
    }
    if ($Valeur -is [string]) { return $Valeur }
    if (($Valeur -is [Array]) -or ($Valeur -is [System.Collections.IList])) {
        $l = New-Object System.Collections.ArrayList
        foreach ($e in $Valeur) { [void]$l.Add((ConvertTo-MesJsonPropre $e)) }
        return ,($l.ToArray())
    }
    return $Valeur
}

# Objet lu par ConvertFrom-Json -> tables de hachage (nombres décimaux convertis en double)
function ConvertTo-MesTableJson {
    param($Objet)
    if ($null -eq $Objet) { return $null }
    if ($Objet -is [System.Management.Automation.PSCustomObject]) {
        $t = @{}
        foreach ($p in $Objet.PSObject.Properties) { $t[$p.Name] = ConvertTo-MesTableJson $p.Value }
        return $t
    }
    if ($Objet -is [decimal]) { return [double]$Objet }
    if ($Objet -is [string]) { return $Objet }
    if ($Objet -is [Array]) {
        $l = New-Object System.Collections.ArrayList
        foreach ($e in $Objet) { [void]$l.Add((ConvertTo-MesTableJson $e)) }
        return ,($l.ToArray())
    }
    return $Objet
}

# Écriture d'un JSON en UTF-8 par un fichier temporaire (un fichier à moitié écrit ne remplace jamais le bon)
function Save-MesJson {
    param([string]$Chemin, $Objet)
    $json = ConvertTo-Json -InputObject (ConvertTo-MesJsonPropre $Objet) -Depth 10
    $temp = $Chemin + '.tmp'
    [IO.File]::WriteAllText($temp, $json, [Text.Encoding]::UTF8)
    [IO.File]::Copy($temp, $Chemin, $true)
    [IO.File]::Delete($temp)
}

function Read-MesJson {
    param([string]$Chemin)
    $texte = [IO.File]::ReadAllText($Chemin, [Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($texte)) { return $null }
    return (ConvertTo-MesTableJson (ConvertFrom-Json -InputObject $texte))
}

# Nombre d'une table lue en JSON : NaN si absent ou vide
function Get-MesNombreEssai {
    param($Table, [string]$Cle)
    if (-not ($Table -is [hashtable])) { return [double]::NaN }
    if ((-not $Table.ContainsKey($Cle)) -or ($null -eq $Table[$Cle])) { return [double]::NaN }
    try { return [double]$Table[$Cle] } catch { return [double]::NaN }
}

# Empreinte SHA-256 en hexadécimal minuscule (sans Get-FileHash, absent de certains contextes)
function Get-MesSha256 {
    param([string]$Chemin)
    $algo = $null
    $flux = $null
    try {
        try { $algo = [Security.Cryptography.SHA256]::Create() } catch { $algo = New-Object Security.Cryptography.SHA256CryptoServiceProvider }
        $flux = [IO.File]::OpenRead($Chemin)
        $octets = $algo.ComputeHash($flux)
        $sb = New-Object System.Text.StringBuilder
        foreach ($o in $octets) { [void]$sb.Append($o.ToString('x2')) }
        return $sb.ToString()
    } finally {
        if ($flux) { $flux.Dispose() }
        if ($algo) { $algo.Dispose() }
    }
}

# ---------- Statistiques d'un passage ----------
# Valeurs non vides d'une colonne de Read-MesCsv, aux lignes données
function Get-MesValeursFenetre {
    param($Donnees, [string]$Colonne, $Indices)
    $l = New-Object 'System.Collections.Generic.List[double]'
    if (-not $Donnees.Series.ContainsKey($Colonne)) { return ,$l }
    $serie = $Donnees.Series[$Colonne]
    foreach ($i in $Indices) {
        $v = $serie[$i]
        if (-not [double]::IsNaN($v)) { $l.Add($v) }
    }
    return ,$l
}

# Capteurs d'un passage (CSV au format de la mesure de session), période de chauffe exclue.
# Puissance : débit de décharge de la batterie, seulement sur batterie ; sur secteur elle n'est pas mesurable.
function Get-MesStatsCapteurs {
    param([string]$Fichier, [double]$Chauffe = 0)
    $s = @{ Echantillons = 0; EchantillonsTotal = 0; SecteurDebut = $null; SecteurFin = $null; SecteurVariable = $false
            PuissanceW = [double]::NaN; PuissanceReleves = 0; PuissanceRaison = ''; PuissanceCapaciteW = [double]::NaN
            TempMoy = [double]::NaN; TempMax = [double]::NaN; AsusTempMoy = [double]::NaN; AsusTempMax = [double]::NaN
            CpuMoy = [double]::NaN; GpuMoy = [double]::NaN; MemDispoMoyMo = [double]::NaN }
    if ((-not $Fichier) -or (-not [IO.File]::Exists($Fichier))) { $s.PuissanceRaison = 'absente'; return $s }
    $d = Read-MesCsv -Fichier $Fichier
    $s.EchantillonsTotal = $d.N
    if (($d.N -eq 0) -or (-not $d.Series.ContainsKey('Secondes'))) { $s.PuissanceRaison = 'absente'; return $s }
    $temps = $d.Series['Secondes']
    $tous = New-Object 'System.Collections.Generic.List[int]'
    $fenetre = New-Object 'System.Collections.Generic.List[int]'
    for ($i = 0; $i -lt $temps.Count; $i++) {
        $tous.Add($i)
        if ((-not [double]::IsNaN($temps[$i])) -and ($temps[$i] -ge $Chauffe)) { $fenetre.Add($i) }
    }
    $s.Echantillons = $fenetre.Count
    # Chargeur : observé sur tout le passage, chauffe comprise
    $secteur = Get-MesValeursFenetre -Donnees $d -Colonne 'Secteur' -Indices $tous
    if ($secteur.Count -gt 0) {
        $s.SecteurDebut = ($secteur[0] -eq 1)
        $s.SecteurFin = ($secteur[$secteur.Count - 1] -eq 1)
        $st = Get-MesStatistiques -Valeurs $secteur
        $s.SecteurVariable = ($st.Min -ne $st.Max)
    }
    foreach ($paire in @(@('ZoneMax_C', 'TempMoy', 'TempMax'), @('AsusTempCpu_C', 'AsusTempMoy', 'AsusTempMax'), @('CpuCharge_Pct', 'CpuMoy', ''), @('Gpu3D_Pct', 'GpuMoy', ''), @('MemDispo_Mo', 'MemDispoMoyMo', ''))) {
        $st = Get-MesStatistiques -Valeurs (Get-MesValeursFenetre -Donnees $d -Colonne $paire[0] -Indices $fenetre)
        if (-not $st) { continue }
        $s[$paire[1]] = $st.Moyenne
        if ($paire[2]) { $s[$paire[2]] = $st.Max }
    }
    if (-not $d.Series.ContainsKey('Batterie_W')) { $s.PuissanceRaison = 'absente'; return $s }
    $secteurFenetre = Get-MesValeursFenetre -Donnees $d -Colonne 'Secteur' -Indices $fenetre
    if ($secteurFenetre.Contains([double]1)) { $s.PuissanceRaison = 'secteur'; return $s }
    $batterie = $d.Series['Batterie_W']
    $decharge = New-Object 'System.Collections.Generic.List[double]'
    foreach ($i in $fenetre) {
        $w = $batterie[$i]
        if ((-not [double]::IsNaN($w)) -and ($w -lt 0)) { $decharge.Add(-$w) }
    }
    if ($decharge.Count -eq 0) { $s.PuissanceRaison = 'non communiquée'; return $s }
    $s.PuissanceW = (Get-MesStatistiques -Valeurs $decharge).Moyenne
    $s.PuissanceReleves = $decharge.Count
    # Contrôle : baisse de la capacité restante (mWh) sur la fenêtre, si elle dure au moins une minute
    if ($d.Series.ContainsKey('BatterieCapacite_mWh')) {
        $capacite = $d.Series['BatterieCapacite_mWh']
        $premier = -1
        $dernier = -1
        foreach ($i in $fenetre) { if (-not [double]::IsNaN($capacite[$i])) { if ($premier -lt 0) { $premier = $i }; $dernier = $i } }
        if (($premier -ge 0) -and ($dernier -gt $premier)) {
            $dt = $temps[$dernier] - $temps[$premier]
            $baisse = $capacite[$premier] - $capacite[$dernier]
            if (($dt -ge 60) -and ($baisse -gt 0)) { $s.PuissanceCapaciteW = ($baisse / 1000) / ($dt / 3600) }
        }
    }
    return $s
}

# Images par seconde d'un passage (CSV PresentMon), période de chauffe exclue. Ne lève pas d'exception.
# Colonne MsBetweenPresents (PresentMon 1.x et 2.x par défaut), sinon FrameTime (2.x avec --v2_metrics).
# Une seule chaîne d'échange retenue : celle du processus visé qui a présenté le plus d'images.
function Get-MesStatsImages {
    param([string]$Fichier, [string]$Processus, [double]$Chauffe = 0)
    $r = @{ Reconnu = $false; Note = ''; Colonne = ''; Images = 0; ImagesChauffe = 0; DureeS = [double]::NaN; FpsMoy = [double]::NaN
            TempsImageMs = [double]::NaN; Bas1 = [double]::NaN; Bas01 = [double]::NaN; FpsAffichees = [double]::NaN; ChainesEchange = 0 }
    $lignes = $null
    try { $lignes = Read-MesLignesFichier -Chemin $Fichier } catch { $r.Note = 'Lecture impossible : ' + $_.Exception.Message; return $r }
    if ($lignes.Count -lt 2) { $r.Note = 'Aucune image capturée : le jeu tournait-il, au premier plan, et le nom du processus est-il exact ?'; return $r }
    $noms = @($lignes[0].Split(',') | ForEach-Object { $_.Trim().Trim('"') })
    $iMs = Find-MesColonne -Noms $noms -Motif '^MsBetweenPresents$'
    if ($iMs -lt 0) { $iMs = Find-MesColonne -Noms $noms -Motif '^FrameTime$' }
    if ($iMs -lt 0) { $r.Note = 'Colonnes MsBetweenPresents et FrameTime absentes. En-tête : ' + $lignes[0]; return $r }
    $r.Colonne = $noms[$iMs]
    $iApp = Find-MesColonne -Noms $noms -Motif '^Application$'
    $iChaine = Find-MesColonne -Noms $noms -Motif '^SwapChainAddress$'
    $iAff = Find-MesColonne -Noms $noms -Motif '^MsBetweenDisplayChange$'
    # Temps depuis le début de la capture : TimeInMs (2.x par défaut), TimeInSeconds (1.x), CPUStartTime... (2.x)
    $iT = -1
    $facteurT = [double]1
    foreach ($c in @(@('TimeInSeconds', 1), @('TimeInMs', 0.001), @('CPUStartTimeInSeconds', 1), @('CPUStartTimeInMs', 0.001), @('CPUStartTime', 0.001))) {
        $k = Find-MesColonne -Noms $noms -Motif ('^' + $c[0] + '$')
        if ($k -ge 0) { $iT = $k; $facteurT = [double]$c[1]; break }
    }
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $style = [Globalization.NumberStyles]::Float
    $cible = (([string]$Processus).Trim().ToLowerInvariant()) -replace '\.exe$', ''
    $cibles = @{}
    $toutes = @{}
    for ($i = 1; $i -lt $lignes.Count; $i++) {
        $c = $lignes[$i].Split(',')
        if ($c.Length -le $iMs) { continue }
        $ms = [double]0
        if ((-not [double]::TryParse($c[$iMs], $style, $ci, [ref]$ms)) -or ($ms -le 0)) { continue }
        $t = [double]::NaN
        $x = [double]0
        if (($iT -ge 0) -and ($iT -lt $c.Length) -and [double]::TryParse($c[$iT], $style, $ci, [ref]$x)) { $t = $x * $facteurT }
        $aff = [double]::NaN
        if (($iAff -ge 0) -and ($iAff -lt $c.Length) -and [double]::TryParse($c[$iAff], $style, $ci, [ref]$x)) { $aff = $x }
        $chaine = ''
        if (($iChaine -ge 0) -and ($iChaine -lt $c.Length)) { $chaine = $c[$iChaine].Trim() }
        $app = ''
        if (($iApp -ge 0) -and ($iApp -lt $c.Length)) { $app = ($c[$iApp].Trim().Trim('"').ToLowerInvariant()) -replace '\.exe$', '' }
        $groupes = @($toutes)
        if ($app -eq $cible) { $groupes = @($toutes, $cibles) }
        foreach ($g in $groupes) {
            if (-not $g.ContainsKey($chaine)) {
                $g[$chaine] = @{ T = (New-Object 'System.Collections.Generic.List[double]'); Ms = (New-Object 'System.Collections.Generic.List[double]'); Aff = (New-Object 'System.Collections.Generic.List[double]') }
            }
            $g[$chaine].T.Add($t)
            $g[$chaine].Ms.Add($ms)
            $g[$chaine].Aff.Add($aff)
        }
    }
    $source = $cibles
    if ($source.Count -eq 0) {
        $source = $toutes
        if ($source.Count -gt 0) { $r.Note = 'Aucune image attribuée à ' + $Processus + ' : toutes les images capturées sont prises en compte.' }
    }
    if ($source.Count -eq 0) { $r.Note = 'Aucune image exploitable dans le fichier.'; return $r }
    $meilleure = $null
    foreach ($k in @($source.Keys)) { if (($null -eq $meilleure) -or ($source[$k].Ms.Count -gt $source[$meilleure].Ms.Count)) { $meilleure = $k } }
    $r.ChainesEchange = $source.Count
    $sel = $source[$meilleure]
    $gardes = New-Object 'System.Collections.Generic.List[double]'
    $affichees = New-Object 'System.Collections.Generic.List[double]'
    $cumul = [double]0
    $exclues = 0
    for ($j = 0; $j -lt $sel.Ms.Count; $j++) {
        $tj = $sel.T[$j]
        # Sans colonne de temps : cumul des temps d'image depuis la première image
        if ([double]::IsNaN($tj)) { $tj = $cumul / 1000 }
        $cumul += $sel.Ms[$j]
        if ($tj -lt $Chauffe) { $exclues++; continue }
        $gardes.Add($sel.Ms[$j])
        if ((-not [double]::IsNaN($sel.Aff[$j])) -and ($sel.Aff[$j] -gt 0)) { $affichees.Add($sel.Aff[$j]) }
    }
    $r.ImagesChauffe = $exclues
    if ($gardes.Count -eq 0) { $r.Note = ('Aucune image après la période de chauffe de {0} s.' -f $Chauffe); return $r }
    $s = Get-MesStatistiques -Valeurs $gardes
    $r.Images = $s.N
    $r.TempsImageMs = $s.Moyenne
    $r.DureeS = $s.Moyenne * $s.N / 1000
    $r.FpsMoy = 1000 / $s.Moyenne
    $p99 = Get-MesCentile -Trie $s.Trie -Pourcentage 99
    if ($p99 -gt 0) { $r.Bas1 = 1000 / $p99 }
    if ($s.N -ge $MesEssaiImagesMin) {
        $p999 = Get-MesCentile -Trie $s.Trie -Pourcentage 99.9
        if ($p999 -gt 0) { $r.Bas01 = 1000 / $p999 }
    }
    if ($affichees.Count -gt 0) { $r.FpsAffichees = 1000 / (Get-MesStatistiques -Valeurs $affichees).Moyenne }
    $notes = New-Object 'System.Collections.Generic.List[string]'
    if ($r.Note) { $notes.Add($r.Note) }
    if ($source.Count -gt 1) { $notes.Add(('{0} chaînes d''échange vues : seule la plus active est comptée ({1} images).' -f $source.Count, $sel.Ms.Count)) }
    if ($s.N -lt $MesEssaiImagesMin) { $notes.Add(('Seulement {0} images mesurées : 1 % bas fragile, 0,1 % bas non calculé.' -f $s.N)) }
    $r.Note = ($notes -join ' ')
    $r.Reconnu = $true
    return $r
}

# ---------- PresentMon : arrêt propre d'une capture ----------
# Fermer la session de trace nommée fait sortir PresentMon proprement (son fichier CSV est terminé)
function Invoke-MesPresentMonArretSession {
    param([string]$Exe, [string]$NomSession)
    try {
        # ::new() plutôt que New-Object : appelée aussi depuis un bloc finally pendant l'annulation d'une tâche
        $arret = [Diagnostics.ProcessStartInfo]::new()
        $arret.FileName = $Exe
        $arret.Arguments = '--terminate_existing_session --session_name ' + $NomSession
        $arret.UseShellExecute = $false
        $arret.CreateNoWindow = $true
        $q = [Diagnostics.Process]::Start($arret)
        if ($q) { try { [void]$q.WaitForExit(10000) } finally { $q.Dispose() } }
    } catch { Write-Log ('PresentMon : fermeture de la session impossible (' + $_.Exception.Message + ').') }
}

# Attend la fin de PresentMon (arrêt anticipé : fermeture de la session d'abord), force l'arrêt en dernier recours
function Stop-MesPresentMonProcessus {
    param($Processus, [string]$Exe, [string]$NomSession, [int]$AttenteS = 30, [bool]$Anticipe = $false)
    $r = @{ Code = $null; Force = $false }
    if ($null -eq $Processus) { return $r }
    try {
        if ($Anticipe -and (-not $Processus.HasExited)) { Invoke-MesPresentMonArretSession -Exe $Exe -NomSession $NomSession }
        $limite = [DateTime]::Now.AddSeconds($AttenteS)
        while (-not $Processus.WaitForExit(500)) { if ([DateTime]::Now -gt $limite) { break } }
        if (-not $Processus.HasExited) {
            Write-Log 'PresentMon ne s''est pas arrêté à temps : arrêt forcé.'
            $Processus.Kill()
            $r.Force = $true
            [void]$Processus.WaitForExit(5000)
        }
    } catch { }
    try { $r.Code = $Processus.ExitCode } catch { }
    try { $Processus.Dispose() } catch { }
    if ($r.Force) { Invoke-MesPresentMonArretSession -Exe $Exe -NomSession $NomSession }
    return $r
}

# ---------- Un passage (tâche de fond) ----------
# Entrée : Dossier, Numero, Etat ('Avant' ou 'Apres'), Processus, Duree, Chauffe, Intervalle, Exe (PresentMon, '' si absent),
# NomSession, AsusActif, AsusPeriode. Drapeau d'arrêt : $Sync.MesEssaiArret ; affichage : $Sync.MesEssaiDirect.
# Résultat : @{ Fichier = passage_NN.json ; Passage } ou @{ Fichier = '' ; Erreur }. Annulé : rien n'est enregistré.
function Invoke-MesPassageEssai {
    param([hashtable]$Entree)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $dossier = [string]$Entree.Dossier
    [void](New-Item -ItemType Directory -Path $dossier -Force)
    $numero = [int]$Entree.Numero
    $prefixe = Join-Path $dossier ('passage_{0:00}' -f $numero)
    $fichierCapteurs = $prefixe + '_capteurs.csv'
    $fichierPm = $prefixe + '_presentmon.csv'
    $fichierJson = $prefixe + '.json'
    # Un passage relancé sous le même numéro ne doit jamais relire les fichiers d'une tentative précédente
    foreach ($ancien in @($fichierPm, $fichierCapteurs)) {
        if ([IO.File]::Exists($ancien)) { try { [IO.File]::Delete($ancien) } catch { Write-Log ('Essai : ancien fichier non supprimé : ' + $ancien) } }
    }
    $duree = [math]::Max(30, [int]$Entree.Duree)
    $chauffe = [math]::Max(0, [math]::Min([int]$Entree.Chauffe, $duree - 20))
    $intervalle = [math]::Max([double]1, [double]$Entree.Intervalle)
    $processus = [string]$Entree.Processus
    $nomCourt = $processus -replace '(?i)\.exe$', ''
    $exe = [string]$Entree.Exe
    $etiquette = 'Avant'
    if ([string]$Entree.Etat -eq 'Apres') { $etiquette = 'Après' }
    $asus = [bool]$Entree.AsusActif -and [bool]('OptimiseurPC.AsusAcpi' -as [type])
    $periodeAsus = [math]::Max(1, [int]$Entree.AsusPeriode)
    $passage = @{ Format = 1; Numero = $numero; Etat = [string]$Entree.Etat; Debut = (Get-Date).ToString('s', $ci); Fin = ''
                  DureeDemandeeS = $duree; ChauffeS = $chauffe; DureeReelleS = 0; Processus = $processus
                  ProcessusTrouveDebut = $false; PidDebut = 0; ProcessusFerme = $false; Interrompu = $false; Raison = ''; Exclu = $false
                  FichierCapteurs = [IO.Path]::GetFileName($fichierCapteurs); Stats = @{}; Remarques = @()
                  PresentMon = @{ Utilise = $false; Executable = ''; Fichier = ''; Code = $null; Force = $false; Note = '' } }
    $remarques = New-Object 'System.Collections.Generic.List[string]'
    $jeu = @(Get-Process -Name $nomCourt -ErrorAction SilentlyContinue | Sort-Object -Property WorkingSet64 -Descending)
    if ($jeu.Count -gt 0) { $passage.ProcessusTrouveDebut = $true; $passage.PidDebut = [int]$jeu[0].Id }
    else { $remarques.Add(('Le processus {0} n''était pas en cours au début du passage.' -f $processus)) }
    $cim = $null
    $ecrivain = $null
    $pm = $null
    $fini = $false
    $n = 0
    $chrono = $null
    try {
        $cim = New-MesSessionCim
        $dispo = Initialize-MesDispo -Cim $cim
        if ($asus) {
            $presence = -1
            try { $presence = [OptimiseurPC.AsusAcpi]::TesterPresence() } catch { }
            if ($presence -ne 0) { $asus = $false }
        }
        # Préchauffage : la première lecture des compteurs « formatés » renvoie souvent 0
        [void](Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus $false)
        $colonnes = New-Object 'System.Collections.Generic.List[string]'
        foreach ($c in @('Horodatage', 'Secondes', 'DureeReleve_ms')) { $colonnes.Add($c) }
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
        $ecrivain = New-Object IO.StreamWriter($fichierCapteurs, $false, (New-Object Text.UTF8Encoding($false)))
        $ecrivain.WriteLine(($colonnes -join ','))
        $ecrivain.Flush()
        # PresentMon (facultatif) : processus enfant lancé juste avant la boucle, pour la même durée (options vérifiées pour la 2.6.0)
        $controlePm = $null
        if ($exe -and [IO.File]::Exists($exe)) {
            $controlePm = Test-MesPresentMonSigne -Chemin $exe
            if (-not $controlePm.Ok) {
                $passage.PresentMon.Refus = $controlePm.Raison
                Write-Log ('Essai : PresentMon non lancé : ' + $controlePm.Raison)
            }
        }
        if ($exe -and $controlePm -and $controlePm.Ok) {
            $info = New-Object Diagnostics.ProcessStartInfo
            $info.FileName = $exe
            $info.Arguments = ('--process_name "{0}" --output_file "{1}" --timed {2} --terminate_after_timed --no_console_stats --stop_existing_session --session_name {3} --terminate_on_proc_exit' -f $processus, $fichierPm, $duree, $Entree.NomSession)
            $info.UseShellExecute = $false
            $info.CreateNoWindow = $true
            try {
                $pm = [Diagnostics.Process]::Start($info)
                $passage.PresentMon.Utilise = $true
                $passage.PresentMon.Executable = [IO.Path]::GetFileName($exe)
                $passage.PresentMon.Fichier = [IO.Path]::GetFileName($fichierPm)
            } catch { $passage.PresentMon.Note = 'PresentMon n''a pas pu être lancé : ' + $_.Exception.Message }
        }
        $periodeGpu = [math]::Max(1, [int][math]::Ceiling(10 / $intervalle))
        $dernierGpu = @{}
        Write-Log ('Essai avant / après : passage n° {0} ({1}), {2} s dont {3} s de chauffe, processus {4}, PresentMon : {5}.' -f $numero, $etiquette, $duree, $chauffe, $processus, $passage.PresentMon.Utilise)
        $chrono = [Diagnostics.Stopwatch]::StartNew()
        # Début réel du comptage, lu par le compte à rebours de l'interface
        $Sync.MesEssaiDebut = [DateTime]::Now
        while (-not $Sync.MesEssaiArret) {
            if ($chrono.Elapsed.TotalSeconds -ge $duree) { break }
            $e = Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus ($asus -and (($n % $periodeAsus) -eq 0)) -Gpu (($n % $periodeGpu) -eq 0)
            $e['Horodatage'] = (Get-Date).ToString('s', $ci)
            $e['Secondes'] = [math]::Round($chrono.Elapsed.TotalSeconds, 1)
            $champs = foreach ($c in $colonnes) { Format-MesInvariant $e[$c] }
            $ecrivain.WriteLine(($champs -join ','))
            $ecrivain.Flush()
            $n++
            # Le jeu s'est-il fermé ? (vérifié toutes les 5 lectures)
            if (($passage.PidDebut -gt 0) -and (($n % 5) -eq 0) -and (-not (Get-Process -Id $passage.PidDebut -ErrorAction SilentlyContinue))) {
                $passage.ProcessusFerme = $true
                $passage.Interrompu = $true
                $passage.Raison = 'le jeu s''est fermé pendant le passage'
                Write-Log ('Essai avant / après : {0} s''est fermé, passage arrêté.' -f $processus)
                break
            }
            foreach ($c in @('Gpu3D_Pct', 'GpuMemDediee_Mo', 'GpuMemPartagee_Mo')) { if ($e.ContainsKey($c)) { $dernierGpu[$c] = $e[$c] } }
            $direct = @{}
            foreach ($k in $e.Keys) { $direct[$k] = $e[$k] }
            foreach ($k in $dernierGpu.Keys) { if (-not $direct.ContainsKey($k)) { $direct[$k] = $dernierGpu[$k] } }
            $Sync.MesEssaiDirect = Format-MesDirect -E $direct -N $n
            $prochain = [math]::Min([double]$duree, [double]($n * $intervalle))
            while ((-not $Sync.MesEssaiArret) -and ($chrono.Elapsed.TotalSeconds -lt $prochain)) { Start-Sleep -Milliseconds 250 }
        }
        $passage.DureeReelleS = [math]::Round($chrono.Elapsed.TotalSeconds, 1)
        if ($Sync.MesEssaiArret -and ($passage.DureeReelleS -lt ($duree - 1))) { $passage.Interrompu = $true; $passage.Raison = 'arrêté avant la fin à votre demande' }
        $fini = $true
        # Fin de la mesure signalée par un son système discret (l'utilisateur est dans le jeu)
        try { [System.Media.SystemSounds]::Asterisk.Play() } catch { }
        $Sync.MesEssaiDirect = 'Mesure terminée : calcul des statistiques...'
    } finally {
        if ($ecrivain) { try { $ecrivain.Dispose() } catch { } }
        if ($cim) { try { $cim.Dispose() } catch { } }
        if ($pm) {
            $arretPm = Stop-MesPresentMonProcessus -Processus $pm -Exe $exe -NomSession ([string]$Entree.NomSession) -AttenteS 30 -Anticipe ((-not $fini) -or $passage.Interrompu)
            $passage.PresentMon.Code = $arretPm.Code
            $passage.PresentMon.Force = $arretPm.Force
        }
    }
    $passage.Fin = (Get-Date).ToString('s', $ci)
    if ($n -eq 0) { $Sync.Resultat = @{ Fichier = ''; Erreur = 'Aucun relevé : le passage n''est pas enregistré.' }; return }
    if ($passage.DureeReelleS -le $chauffe) {
        $Sync.Resultat = @{ Fichier = ''; Erreur = ('Passage arrêté pendant la chauffe ({0} s sur {1} s) : rien à comparer, il n''est pas enregistré.' -f $passage.DureeReelleS, $chauffe) }
        return
    }
    $stats = Get-MesStatsCapteurs -Fichier $fichierCapteurs -Chauffe $chauffe
    if ($passage.PresentMon.Utilise) {
        if ([IO.File]::Exists($fichierPm)) {
            $img = Get-MesStatsImages -Fichier $fichierPm -Processus $processus -Chauffe $chauffe
            if ($img.Reconnu) {
                foreach ($k in @('FpsMoy', 'Bas1', 'Bas01', 'TempsImageMs', 'FpsAffichees', 'Images', 'ImagesChauffe', 'ChainesEchange')) { $stats[$k] = $img[$k] }
                $stats['DureeImagesS'] = $img.DureeS
                $stats['ColonneImages'] = $img.Colonne
            }
            if ($img.Note) { $passage.PresentMon.Note = $img.Note }
        } else {
            # PresentMon ne crée son CSV qu'à la première image du processus visé
            $passage.PresentMon.Note = ('PresentMon n''a produit aucun fichier (code de sortie : {0}) : aucune image de {1} vue. Le jeu était-il lancé, au premier plan, et le nom du processus est-il exact ?' -f $passage.PresentMon.Code, $processus)
        }
        if ($passage.PresentMon.Note) { $remarques.Add($passage.PresentMon.Note) }
    }
    $fps = Get-MesNombreEssai -Table $stats -Cle 'FpsMoy'
    $watts = Get-MesNombreEssai -Table $stats -Cle 'PuissanceW'
    if ((-not [double]::IsNaN($fps)) -and ($watts -gt 0)) { $stats['ImagesParWatt'] = $fps / $watts }
    if ($stats.SecteurVariable) { $remarques.Add('Chargeur branché ou débranché pendant le passage.') }
    if ($passage.Interrompu) { $remarques.Add('Passage interrompu : ' + $passage.Raison + '.') }
    $passage.Stats = $stats
    $passage.Remarques = $remarques.ToArray()
    Save-MesJson -Chemin $fichierJson -Objet $passage
    Write-Log ('Essai avant / après : passage n° {0} enregistré ({1}).' -f $numero, $fichierJson)
    $Sync.Resultat = @{ Fichier = $fichierJson; Passage = $passage }
}

# ---------- Essai : lecture et enregistrement ----------
function New-MesEssaiVide {
    return @{ Format = 1; Id = ''; Dossier = ''; Nom = ''; Cree = ''; Modifie = ''; Processus = ''; Avant = ''; Apres = ''
              DureeS = 180; ChauffeS = 45; VersionApplication = ''; Passages = @() }
}

# Essai d'un dossier : essai.json (description) et passage_NN.json (un fichier par passage, ils font foi)
function Read-MesEssai {
    param([string]$Dossier)
    $e = New-MesEssaiVide
    $e.Dossier = $Dossier
    $e.Id = Split-Path -Path $Dossier -Leaf
    $f = Join-Path $Dossier 'essai.json'
    if (Test-Path -LiteralPath $f) {
        try {
            $j = Read-MesJson -Chemin $f
            if ($j -is [hashtable]) {
                foreach ($k in @('Nom', 'Cree', 'Modifie', 'Processus', 'Avant', 'Apres', 'DureeS', 'ChauffeS', 'VersionApplication')) {
                    if ($j.ContainsKey($k) -and ($null -ne $j[$k])) { $e[$k] = $j[$k] }
                }
            }
        } catch { Write-Log ('Essai : description illisible (' + $f + ') : ' + $_.Exception.Message) }
    }
    $passages = New-Object System.Collections.ArrayList
    foreach ($p in @(Get-ChildItem -LiteralPath $Dossier -Filter 'passage_*.json' -File -ErrorAction SilentlyContinue)) {
        try {
            $t = Read-MesJson -Chemin $p.FullName
            if (-not ($t -is [hashtable])) { continue }
            if (-not ($t.Stats -is [hashtable])) { $t.Stats = @{} }
            $t.FichierJson = $p.Name
            [void]$passages.Add($t)
        } catch { Write-Log ('Essai : passage illisible (' + $p.FullName + ') : ' + $_.Exception.Message) }
    }
    $e.Passages = @($passages | Sort-Object -Property { [int]$_.Numero })
    return $e
}

# Copie d'un passage sans les champs propres à l'application (pour l'écrire sur disque)
function Get-MesPassagePourFichier {
    param([hashtable]$Passage)
    $t = @{}
    foreach ($k in @($Passage.Keys)) { if ([string]$k -ne 'FichierJson') { $t[[string]$k] = $Passage[$k] } }
    return $t
}

# essai.json : description, copie des passages et verdict recalculé (rien n'est perdu si un passage manque ici)
function Save-MesEssai {
    param([hashtable]$Essai)
    if (-not $Essai.Dossier) { return }
    [void](New-Item -ItemType Directory -Path $Essai.Dossier -Force)
    $Essai.Modifie = (Get-Date).ToString('s', [Globalization.CultureInfo]::InvariantCulture)
    $verdict = Get-MesVerdictEssai -Passages $Essai.Passages
    $lignes = @(foreach ($l in @($verdict.Lignes)) {
        if (-not $l.Disponible) { continue }
        @{ Cle = $l.Cle; NAvant = $l.NA; NApres = $l.NB; MoyenneAvant = $l.MoyA; MoyenneApres = $l.MoyB; EcartTypeAvant = $l.EtA; EcartTypeApres = $l.EtB
           Ecart = $l.Ecart; EcartPct = $l.EcartPct; EcartTypeRegroupe = $l.EtRegroupe; Significatif = $l.Significatif; Raison = $l.Raison }
    })
    $copie = @{ Format = 1; Id = $Essai.Id; Nom = $Essai.Nom; Cree = $Essai.Cree; Modifie = $Essai.Modifie; Processus = $Essai.Processus
                Avant = $Essai.Avant; Apres = $Essai.Apres; DureeS = $Essai.DureeS; ChauffeS = $Essai.ChauffeS; VersionApplication = $Essai.VersionApplication
                Note = 'Copie régénérée par l''Optimiseur : les fichiers passage_NN.json font foi.'
                Passages = @(foreach ($p in @($Essai.Passages)) { Get-MesPassagePourFichier -Passage $p })
                Verdict = @{ Phrase = $verdict.Phrase; Complements = @($verdict.Complements); Fragilites = @($verdict.Fragilites); Niveau = $verdict.Niveau
                             AvecImages = $verdict.AvecImages; NAvant = $verdict.NAvant; NApres = $verdict.NApres; Lignes = $lignes; Regle = $MesEssaiRegle } }
    Save-MesJson -Chemin (Join-Path $Essai.Dossier 'essai.json') -Objet $copie
}

# ---------- Verdict ----------
# Moyenne et écart type (n - 1) d'une liste ; NaN et vides ignorés
function Get-MesMoyenneEcartType {
    param($Valeurs)
    $l = New-Object 'System.Collections.Generic.List[double]'
    foreach ($v in @($Valeurs)) {
        if ($null -eq $v) { continue }
        $d = [double]$v
        if (-not ([double]::IsNaN($d) -or [double]::IsInfinity($d))) { $l.Add($d) }
    }
    $r = @{ N = $l.Count; Moyenne = [double]::NaN; EcartType = [double]::NaN }
    if ($l.Count -eq 0) { return $r }
    $somme = [double]0
    foreach ($d in $l) { $somme += $d }
    $r.Moyenne = $somme / $l.Count
    if ($l.Count -ge 2) {
        $carres = [double]0
        foreach ($d in $l) { $carres += ($d - $r.Moyenne) * ($d - $r.Moyenne) }
        $r.EcartType = [math]::Sqrt($carres / ($l.Count - 1))
    }
    return $r
}

# Nombre signé pour le verdict : « +2,1 », « -3 » (décimale omise si elle est nulle)
function Format-MesSigneEssai {
    param([double]$Valeur, [int]$Decimales = 1)
    if ([double]::IsNaN($Valeur) -or [double]::IsInfinity($Valeur)) { return 'n.d.' }
    $r = [math]::Round($Valeur, $Decimales)
    $format = 'N' + $Decimales
    if ($r -eq [math]::Round($r)) { $format = 'N0' }
    $t = ([math]::Abs($r)).ToString($format)
    if ($r -gt 0) { return '+' + $t }
    if ($r -lt 0) { return '-' + $t }
    return $t
}

# Pourcentage signé : entier à partir de 5 %, une décimale en dessous
function Format-MesPctEssai {
    param([double]$Valeur)
    $dec = 1
    if ([math]::Abs($Valeur) -ge 5) { $dec = 0 }
    $t = Format-MesSigneEssai -Valeur $Valeur -Decimales $dec
    if ($t -eq 'n.d.') { return $t }
    return $t + ' %'
}

# Écart d'une ligne du verdict : « +8 % », « +2,1 W (+9 %) », « +3 °C »
function Format-MesEcartEssai {
    param([hashtable]$Ligne)
    if ($Ligne.ModeEcart -eq 'Pct') { return (Format-MesPctEssai $Ligne.EcartPct) }
    $unite = $Ligne.Unite
    if ($unite -eq '%') { $unite = 'points' }
    $t = (Format-MesSigneEssai -Valeur $Ligne.Ecart -Decimales $Ligne.Decimales) + ' ' + $unite
    if (($Ligne.Cle -eq 'PuissanceW') -and (-not [double]::IsNaN($Ligne.EcartPct))) { $t += ' (' + (Format-MesPctEssai $Ligne.EcartPct) + ')' }
    return $t
}

function Format-MesSeuilEssai {
    param([hashtable]$Mesure)
    $parties = New-Object 'System.Collections.Generic.List[string]'
    $unite = $Mesure.Unite
    if ($unite -eq '%') { $unite = 'points' }
    if ($Mesure.SeuilAbs -gt 0) { $parties.Add(([double]$Mesure.SeuilAbs).ToString('0.#') + ' ' + $unite) }
    if ($Mesure.SeuilPct -gt 0) { $parties.Add(([double]$Mesure.SeuilPct).ToString('0.#') + ' %') }
    return ($parties -join ' et ')
}

# Valeurs d'une statistique pour une liste de passages
function Get-MesValeursPassages {
    param($Passages, [string]$Cle)
    $l = New-Object 'System.Collections.Generic.List[double]'
    foreach ($p in @($Passages)) {
        $v = Get-MesNombreEssai -Table $p.Stats -Cle $Cle
        if (-not [double]::IsNaN($v)) { $l.Add($v) }
    }
    return ,$l
}

# Comparaison des passages Avant et Après : une ligne par mesure, phrase de verdict, compléments, fragilités
function Get-MesVerdictEssai {
    param($Passages)
    $v = @{ Lignes = @(); Phrase = ''; Complements = @(); Fragilites = @(); Niveau = 'neutre'; AvecImages = $false; NAvant = 0; NApres = 0; NEcartes = 0; Pret = $false }
    $tous = @(@($Passages) | Where-Object { $_ -is [hashtable] })
    $valides = @($tous | Where-Object { -not [bool]$_.Exclu })
    $v.NEcartes = $tous.Count - $valides.Count
    $avant = @($valides | Where-Object { [string]$_.Etat -eq 'Avant' })
    $apres = @($valides | Where-Object { [string]$_.Etat -eq 'Apres' })
    $v.NAvant = $avant.Count
    $v.NApres = $apres.Count
    if (($avant.Count -eq 0) -or ($apres.Count -eq 0)) {
        $v.Phrase = 'Comparaison impossible pour l''instant : il faut au moins un passage Avant et un passage Après (non écartés).'
        return $v
    }
    $v.Pret = $true
    $lignes = New-Object System.Collections.ArrayList
    foreach ($m in $MesEssaiMesures) {
        $a = Get-MesMoyenneEcartType -Valeurs (Get-MesValeursPassages -Passages $avant -Cle $m.Cle)
        $b = Get-MesMoyenneEcartType -Valeurs (Get-MesValeursPassages -Passages $apres -Cle $m.Cle)
        $l = @{ Cle = $m.Cle; Libelle = $m.Libelle; Court = $m.Court; Unite = $m.Unite; Decimales = $m.Decimales; Sens = $m.Sens; Phrase = $m.Phrase; ModeEcart = $m.Ecart
                NA = $a.N; NB = $b.N; MoyA = $a.Moyenne; MoyB = $b.Moyenne; EtA = $a.EcartType; EtB = $b.EcartType
                Ecart = [double]::NaN; EcartPct = [double]::NaN; EtRegroupe = [double]::NaN; Disponible = $false; Significatif = $false; Raison = '' }
        if (($a.N -gt 0) -and ($b.N -gt 0)) {
            $l.Disponible = $true
            $l.Ecart = $b.Moyenne - $a.Moyenne
            if ([math]::Abs($a.Moyenne) -gt 0.000000001) { $l.EcartPct = $l.Ecart / [math]::Abs($a.Moyenne) * 100 }
            # Dispersion regroupée des états qui ont au moins deux passages
            $somme = [double]0
            $ddl = 0
            foreach ($g in @($a, $b)) { if ($g.N -ge 2) { $somme += ($g.N - 1) * $g.EcartType * $g.EcartType; $ddl += $g.N - 1 } }
            if ($ddl -gt 0) { $l.EtRegroupe = [math]::Sqrt($somme / $ddl) }
            $okPct = $true
            if ($m.SeuilPct -gt 0) { $okPct = (-not [double]::IsNaN($l.EcartPct)) -and ([math]::Abs($l.EcartPct) -ge ($m.SeuilPct - $MesEssaiTolerance)) }
            $okAbs = $true
            if ($m.SeuilAbs -gt 0) { $okAbs = ([math]::Abs($l.Ecart) -ge ($m.SeuilAbs - $MesEssaiTolerance)) }
            $okBruit = $true
            if (-not [double]::IsNaN($l.EtRegroupe)) { $okBruit = ([math]::Abs($l.Ecart) -gt ($MesEssaiFacteurBruit * $l.EtRegroupe)) }
            $l.Significatif = $okPct -and $okAbs -and $okBruit
            if (-not ($okPct -and $okAbs)) { $l.Raison = 'sous le seuil de ' + (Format-MesSeuilEssai $m) }
            elseif (-not $okBruit) {
                $unite = $m.Unite
                if ($unite -eq '%') { $unite = 'points' }
                $l.Raison = ('pas plus de {0} fois l''écart type entre passages, {0} × {1} {2}' -f $MesEssaiFacteurBruit, ([double]$l.EtRegroupe).ToString('N' + $m.Decimales), $unite)
            }
            else { $l.Raison = 'différence mesurable' }
        }
        [void]$lignes.Add($l)
    }
    $v.Lignes = $lignes.ToArray()
    $parCle = @{}
    foreach ($l in $v.Lignes) { $parCle[$l.Cle] = $l }
    $complements = New-Object 'System.Collections.Generic.List[string]'
    $significatifs = New-Object 'System.Collections.Generic.List[string]'
    $bruit = New-Object 'System.Collections.Generic.List[string]'
    foreach ($l in $v.Lignes) {
        if ((-not $l.Phrase) -or (-not $l.Disponible) -or ($l.Cle -eq 'FpsMoy')) { continue }
        $texte = $l.Court + ' ' + (Format-MesEcartEssai $l)
        if ($l.Significatif) { $significatifs.Add($texte) } else { $bruit.Add($texte + ' (' + $l.Raison + ')') }
    }
    $fps = $parCle['FpsMoy']
    $auMoinsUn = ($significatifs.Count -gt 0)
    if ($fps.Disponible) {
        $v.AvecImages = $true
        if ($fps.Significatif) {
            $auMoinsUn = $true
            $mot = 'plus'
            if ($fps.Ecart -lt 0) { $mot = 'moins' }
            $tete = ('Après est {0} fluide de {1} (images par seconde moyennes)' -f $mot, ((Format-MesPctEssai ([math]::Abs($fps.EcartPct))) -replace '^\+', ''))
            if ($significatifs.Count -gt 0) { $tete += ', ' + ($significatifs -join ', ') }
            $v.Phrase = $tete + '.'
        } else {
            $bruit.Insert(0, ('images par seconde moyennes ' + (Format-MesEcartEssai $fps) + ' (' + $fps.Raison + ')'))
            if ($significatifs.Count -gt 0) { $v.Phrase = 'Pas de différence mesurable sur les images par seconde moyennes ; en revanche : ' + ($significatifs -join ', ') + '.' }
            else { $v.Phrase = 'Pas de différence mesurable.' }
        }
    } else {
        $tete = 'Sans images par seconde, le verdict ne porte que sur consommation et températures. '
        if ($significatifs.Count -gt 0) { $v.Phrase = $tete + 'Après : ' + ($significatifs -join ', ') + '.' }
        else { $v.Phrase = $tete + 'Pas de différence mesurable.' }
    }
    if ($bruit.Count -gt 0) { $complements.Add('Écarts trop faibles pour conclure : ' + ($bruit -join ' ; ') + '.') }
    # Consommation et rapport images / watt
    $raisons = @($valides | ForEach-Object { [string]$_.Stats.PuissanceRaison } | Where-Object { $_ })
    if (-not $parCle['PuissanceW'].Disponible) {
        if ($raisons -contains 'secteur') { $complements.Add('Consommation : non mesurable sur secteur (la batterie ne se décharge pas). Pour la mesurer, faites tous les passages sur batterie.') }
        elseif ($raisons -contains 'non communiquée') { $complements.Add('Consommation : la batterie ne communique pas son débit de décharge.') }
        else { $complements.Add('Consommation : non disponible (batterie non lue).') }
    }
    $ipw = $parCle['ImagesParWatt']
    if ($ipw.Disponible) {
        $conclusion = 'dans le bruit'
        if ($ipw.Significatif) { $conclusion = 'différence mesurable' }
        $complements.Add(('Images par watt : Avant {0}, Après {1} ({2}, {3}).' -f (Format-MesAffichage $ipw.MoyA 'N2'), (Format-MesAffichage $ipw.MoyB 'N2'), (Format-MesEcartEssai $ipw), $conclusion))
    } elseif ($v.AvecImages) {
        $complements.Add('Images par watt : non calculable sans consommation mesurée sur batterie pour les deux états.')
    }
    $v.Complements = $complements.ToArray()
    $v.Fragilites = @(Get-MesFragilitesEssai -Valides $valides -Lignes $parCle)
    # Couleur : vert si le changement est favorable, rouge s'il est défavorable, orange si mitigé ou fragile
    $favorables = 0
    $defavorables = 0
    foreach ($l in $v.Lignes) {
        if ((-not $l.Disponible) -or (-not $l.Significatif) -or ([int]$l.Sens -eq 0) -or ($null -eq $l.Ecart)) { continue }
        if (([double]$l.Ecart * [int]$l.Sens) -gt 0) { $favorables++ } else { $defavorables++ }
    }
    $sensGlobal = 0
    if ($fps.Disponible -and $fps.Significatif -and ($null -ne $fps.Ecart)) {
        if ([double]$fps.Ecart -gt 0) { $sensGlobal = 1 } else { $sensGlobal = -1 }
    } elseif (($favorables -gt 0) -and ($defavorables -eq 0)) { $sensGlobal = 1 }
    elseif (($defavorables -gt 0) -and ($favorables -eq 0)) { $sensGlobal = -1 }
    $v.Sens = $sensGlobal
    if ($v.Fragilites.Count -gt 0) { $v.Niveau = 'attention' }
    elseif ($auMoinsUn) {
        if ($sensGlobal -gt 0) { $v.Niveau = 'ok' }
        elseif ($sensGlobal -lt 0) { $v.Niveau = 'alerte' }
        else { $v.Niveau = 'attention' }
    }
    return $v
}

# Raisons de prudence : un seul passage, durée courte, chargeur, processus, interruptions, images rares ou manquantes, dispersion
function Get-MesFragilitesEssai {
    param($Valides, [hashtable]$Lignes)
    $f = New-Object 'System.Collections.Generic.List[string]'
    $avant = @($Valides | Where-Object { [string]$_.Etat -eq 'Avant' })
    $apres = @($Valides | Where-Object { [string]$_.Etat -eq 'Apres' })
    if (($avant.Count -eq 1) -and ($apres.Count -eq 1)) { $f.Add('Un seul passage par état : le bruit de mesure n''est pas estimé (seuils fixes seulement). Ajoutez des passages en alternant Avant et Après (A, B, A, B).') }
    elseif ($avant.Count -eq 1) { $f.Add('Un seul passage Avant : ajoutez-en un (remettez d''abord le réglage Avant) pour mieux estimer le bruit.') }
    elseif ($apres.Count -eq 1) { $f.Add('Un seul passage Après : ajoutez-en un pour mieux estimer le bruit.') }
    $courts = New-Object 'System.Collections.Generic.List[string]'
    $interrompus = New-Object 'System.Collections.Generic.List[string]'
    $absents = New-Object 'System.Collections.Generic.List[string]'
    $fermes = New-Object 'System.Collections.Generic.List[string]'
    $chargeurPendant = New-Object 'System.Collections.Generic.List[string]'
    $peuImages = New-Object 'System.Collections.Generic.List[string]'
    $sansImages = New-Object 'System.Collections.Generic.List[string]'
    $etatsSecteur = @{}
    $processus = @{}
    $durees = New-Object 'System.Collections.Generic.List[double]'
    foreach ($p in $Valides) {
        $num = [string]$p.Numero
        $mesuree = [double]$p.DureeReelleS - [double]$p.ChauffeS
        $durees.Add([double]$p.DureeReelleS)
        if ($mesuree -lt $MesEssaiMesureeMinS) { $courts.Add($num) }
        if ([bool]$p.Interrompu) { $interrompus.Add($num) }
        if (-not [bool]$p.ProcessusTrouveDebut) { $absents.Add($num) }
        if ([bool]$p.ProcessusFerme) { $fermes.Add($num) }
        if ($p.Processus) { $processus[([string]$p.Processus).ToLowerInvariant()] = $true }
        $s = $p.Stats
        if ([bool]$s.SecteurVariable) { $chargeurPendant.Add($num) }
        elseif ($null -ne $s.SecteurDebut) { $etatsSecteur[[string][bool]$s.SecteurDebut] = $true }
        $images = Get-MesNombreEssai -Table $s -Cle 'Images'
        if (-not [double]::IsNaN((Get-MesNombreEssai -Table $s -Cle 'FpsMoy'))) { if ($images -lt $MesEssaiImagesMin) { $peuImages.Add($num) } }
        else { $sansImages.Add($num) }
    }
    if ($courts.Count -gt 0) { $f.Add(('Durée mesurée courte (moins de {0} s hors chauffe) pour le(s) passage(s) n° {1} : résultat plus sensible aux variations de la scène.' -f $MesEssaiMesureeMinS, ($courts -join ', '))) }
    $sd = Get-MesStatistiques -Valeurs $durees
    if ($sd -and ($sd.Max -gt 0) -and ((($sd.Max - $sd.Min) / $sd.Max) -gt 0.2)) { $f.Add('Durées de passage différentes : comparez des passages de même durée.') }
    if ($chargeurPendant.Count -gt 0) { $f.Add(('Chargeur branché ou débranché pendant le(s) passage(s) n° {0}.' -f ($chargeurPendant -join ', '))) }
    if ($etatsSecteur.Count -gt 1) { $f.Add('Chargeur branché pour certains passages et pas pour d''autres : la puissance disponible change, la comparaison est faussée.') }
    if ($processus.Count -gt 1) { $f.Add(('Processus différents selon les passages ({0}) : vérifiez qu''il s''agit bien du même jeu.' -f (@($processus.Keys | Sort-Object) -join ', '))) }
    if ($absents.Count -gt 0) { $f.Add(('Le jeu n''était pas en cours au début du (des) passage(s) n° {0}.' -f ($absents -join ', '))) }
    if ($fermes.Count -gt 0) { $f.Add(('Le jeu s''est fermé pendant le(s) passage(s) n° {0}.' -f ($fermes -join ', '))) }
    if ($interrompus.Count -gt 0) { $f.Add(('Passage(s) interrompu(s) avant la fin : n° {0}.' -f ($interrompus -join ', '))) }
    if (($sansImages.Count -gt 0) -and ($sansImages.Count -lt @($Valides).Count)) { $f.Add(('Images par seconde absentes pour le(s) passage(s) n° {0} : seuls les passages mesurés par PresentMon comptent pour les images par seconde.' -f ($sansImages -join ', '))) }
    if ($peuImages.Count -gt 0) { $f.Add(('Moins de {0} images mesurées au(x) passage(s) n° {1} : 1 % bas fragile, 0,1 % bas non calculé.' -f $MesEssaiImagesMin, ($peuImages -join ', '))) }
    $fps = $Lignes['FpsMoy']
    if ($fps -and $fps.Disponible) {
        foreach ($paire in @(@('Avant', $fps.MoyA, $fps.EtA), @('Après', $fps.MoyB, $fps.EtB))) {
            $et = [double]$paire[2]
            $moy = [double]$paire[1]
            if ((-not [double]::IsNaN($et)) -and ($moy -gt 0) -and (($et / $moy * 100) -gt $MesEssaiDispersionPct)) {
                $f.Add(('Dispersion élevée entre les passages {0} ({1} % des images par seconde) : la scène n''est peut-être pas reproductible.' -f $paire[0], ($et / $moy * 100).ToString('N1')))
            }
        }
    }
    return $f.ToArray()
}

# ---------- Texte du résultat (affiché et copié) ----------
function Format-MesDateEssai {
    param([string]$Texte, [string]$Format = 'dd/MM/yyyy HH:mm')
    if (-not $Texte) { return '' }
    try { return ([DateTime]::Parse($Texte, [Globalization.CultureInfo]::InvariantCulture)).ToString($Format) } catch { return $Texte }
}

# Consommation d'un passage en clair (sur secteur : non mesurable, jamais inventée)
function Format-MesPuissancePassage {
    param([hashtable]$Stats)
    $w = Get-MesNombreEssai -Table $Stats -Cle 'PuissanceW'
    if (-not [double]::IsNaN($w)) { return ($w.ToString('N1') + ' W') }
    switch ([string]$Stats.PuissanceRaison) {
        'secteur' { return 'non mesurable sur secteur' }
        'non communiquée' { return 'débit non communiqué' }
    }
    return 'n.d.'
}

function Format-MesEssaiRapport {
    param([hashtable]$Essai, $Verdict = $null)
    if ($null -eq $Verdict) { $Verdict = Get-MesVerdictEssai -Passages $Essai.Passages }
    $sb = New-Object System.Text.StringBuilder
    $nom = [string]$Essai.Nom
    if (-not $nom) { $nom = '(sans nom)' }
    [void]$sb.AppendLine('Essai avant / après : ' + $nom)
    [void]$sb.AppendLine('Jeu (processus) : ' + [string]$Essai.Processus)
    [void]$sb.AppendLine('Avant : ' + [string]$Essai.Avant)
    [void]$sb.AppendLine('Après : ' + [string]$Essai.Apres)
    $passages = @(@($Essai.Passages) | Where-Object { $_ -is [hashtable] })
    $avecPm = @($passages | Where-Object { -not [double]::IsNaN((Get-MesNombreEssai -Table $_.Stats -Cle 'FpsMoy')) }).Count
    [void]$sb.AppendLine(('Passages retenus : {0} Avant, {1} Après (écartés : {2}) ; durée prévue {3} s dont {4} s de chauffe exclue ; images par seconde mesurées par PresentMon pour {5} passage(s) sur {6}.' -f $Verdict.NAvant, $Verdict.NApres, $Verdict.NEcartes, $Essai.DureeS, $Essai.ChauffeS, $avecPm, $passages.Count))
    $cree = Format-MesDateEssai ([string]$Essai.Cree)
    [void]$sb.AppendLine(('Créé le {0} ; Optimiseur PC {1} ; dossier {2}' -f $cree, $Essai.VersionApplication, $Essai.Dossier))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('VERDICT : ' + $Verdict.Phrase)
    foreach ($c in @($Verdict.Complements)) { [void]$sb.AppendLine($c) }
    if (@($Verdict.Fragilites).Count -gt 0) {
        [void]$sb.AppendLine('Conclusion fragile :')
        foreach ($c in @($Verdict.Fragilites)) { [void]$sb.AppendLine('  - ' + $c) }
    }
    if ($Verdict.Pret) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine(('{0,-40} {1,-21} {2,-21} {3,-15} {4}' -f 'Mesure', 'Avant (moy ± é.t., n)', 'Après (moy ± é.t., n)', 'Écart', 'Conclusion'))
        foreach ($l in @($Verdict.Lignes)) {
            if (-not $l.Disponible) { continue }
            $fmt = 'N' + $l.Decimales
            $cA = (Format-MesAffichage $l.MoyA $fmt)
            if (-not [double]::IsNaN($l.EtA)) { $cA += ' ± ' + (Format-MesAffichage $l.EtA $fmt) }
            $cA += (' ({0})' -f $l.NA)
            $cB = (Format-MesAffichage $l.MoyB $fmt)
            if (-not [double]::IsNaN($l.EtB)) { $cB += ' ± ' + (Format-MesAffichage $l.EtB $fmt) }
            $cB += (' ({0})' -f $l.NB)
            $conclusion = 'dans le bruit : ' + $l.Raison
            if ($l.Significatif) { $conclusion = 'différence mesurable' }
            $nomCourt = $l.Court.Substring(0, 1).ToUpperInvariant() + $l.Court.Substring(1) + ' (' + $l.Unite + ')'
            [void]$sb.AppendLine(('{0,-40} {1,-21} {2,-21} {3,-15} {4}' -f $nomCourt, $cA, $cB, (Format-MesEcartEssai $l), $conclusion))
        }
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Détail des passages :')
    if ($passages.Count -eq 0) { [void]$sb.AppendLine('  (aucun passage enregistré)') }
    foreach ($p in $passages) {
        $s = $p.Stats
        $etat = 'Avant'
        if ([string]$p.Etat -eq 'Apres') { $etat = 'Après' }
        $secteur = 'alimentation inconnue'
        if ([bool]$s.SecteurVariable) { $secteur = 'chargeur branché ou débranché pendant le passage' }
        elseif ($null -ne $s.SecteurDebut) { if ([bool]$s.SecteurDebut) { $secteur = 'sur secteur' } else { $secteur = 'sur batterie' } }
        $valeurs = New-Object System.Collections.ArrayList
        foreach ($x in @($p.Numero, $etat, (Format-MesDateEssai ([string]$p.Debut) 'dd/MM HH:mm'), $p.DureeReelleS, $p.ChauffeS)) { [void]$valeurs.Add($x) }
        foreach ($k in @('FpsMoy', 'Bas1', 'Bas01')) { [void]$valeurs.Add((Format-MesAffichage (Get-MesNombreEssai $s $k))) }
        [void]$valeurs.Add((Format-MesAffichage (Get-MesNombreEssai $s 'TempsImageMs') 'N2'))
        [void]$valeurs.Add((Format-MesPuissancePassage $s))
        foreach ($k in @('TempMoy', 'TempMax', 'CpuMoy', 'GpuMoy')) { [void]$valeurs.Add((Format-MesAffichage (Get-MesNombreEssai $s $k) 'N0')) }
        [void]$valeurs.Add($secteur)
        $modele = '  n° {0} {1,-5} {2} ({3} s, chauffe {4} s) : {5} img/s ; 1 % bas {6} ; 0,1 % bas {7} ; temps d''image {8} ms ; {9} ; zone {10} / {11} °C ; processeur {12} % ; graphique {13} % ; {14}'
        $ligne = $modele -f $valeurs.ToArray()
        if ([bool]$p.Exclu) { $ligne += ' ; ÉCARTÉ' }
        [void]$sb.AppendLine($ligne)
        foreach ($rq in @($p.Remarques)) { if ($rq) { [void]$sb.AppendLine('       ' + [string]$rq) } }
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine($MesEssaiRegle)
    [void]$sb.AppendLine('1 % bas = 1000 / 99e centile des temps entre deux images (colonne MsBetweenPresents de PresentMon) ; 0,1 % bas = 1000 / 99,9e centile. Consommation = débit de décharge de la batterie (toute la console, écran compris), seulement sur batterie. Les zones thermiques et le capteur ASUS sont à valider (comparez au moniteur du Command Center).')
    return $sb.ToString()
}

# ---------- Téléchargement de PresentMon (sur demande, tâche de fond) ----------
# Entrée : Url, Dossier, NomFichier, Taille, Sha256, Editeur. Écrit dans un fichier temporaire du même dossier, vérifie
# taille, SHA-256 et signature Authenticode, puis renomme. En cas d'échec, le fichier temporaire est supprimé.
function Invoke-MesTelechargementPresentMon {
    param([hashtable]$Entree)
    $r = @{ Ok = $false; Message = ''; Fichier = '' }
    $dossier = [string]$Entree.Dossier
    $final = Join-Path $dossier ([string]$Entree.NomFichier)
    # Nom temporaire qui ne correspond pas au filtre PresentMon*.exe : jamais pris pour l'outil avant vérification
    $temp = Join-Path $dossier 'telechargement-presentmon.tmp.exe'
    $tailleAttendue = [long]$Entree.Taille
    $reponse = $null
    $flux = $null
    $sortie = $null
    try {
        [void](New-Item -ItemType Directory -Path $dossier -Force)
        if ([IO.File]::Exists($final)) {
            $r.Ok = $true
            $r.Fichier = $final
            $r.Message = 'PresentMon est déjà présent : ' + $final + '. Il est conservé ; rien n''a été téléchargé.'
            $Sync.Resultat = $r
            return
        }
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
        # TLS 1.2 ajouté si .NET s'en tient à d'anciens protocoles (aucun effet si Windows choisit déjà)
        try {
            $p = [Net.ServicePointManager]::SecurityProtocol
            if (([int]$p -ne 0) -and (([int]$p -band 3072) -eq 0)) { [Net.ServicePointManager]::SecurityProtocol = $p -bor [Net.SecurityProtocolType]::Tls12 }
        } catch { }
        $url = [string]$Entree.Url
        if ($url -notmatch '^https://') { throw 'adresse non chiffrée refusée' }
        Write-Log ('PresentMon : téléchargement depuis ' + $url)
        $requete = [Net.WebRequest]::Create($url)
        $requete.Method = 'GET'
        $requete.UserAgent = 'OptimiseurPC (Windows PowerShell)'
        $requete.Timeout = 30000
        $requete.ReadWriteTimeout = 30000
        $requete.AllowAutoRedirect = $true
        $requete.MaximumAutomaticRedirections = 5
        $reponse = $requete.GetResponse()
        if ($reponse.ResponseUri.Scheme -ne 'https') { throw 'redirection vers une adresse non chiffrée refusée' }
        $flux = $reponse.GetResponseStream()
        $sortie = New-Object IO.FileStream($temp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $tampon = New-Object byte[] 65536
        $total = [long]0
        $lu = $flux.Read($tampon, 0, $tampon.Length)
        while ($lu -gt 0) {
            $total += $lu
            if ($total -gt $tailleAttendue) { throw ('fichier plus grand que prévu (plus de {0} octets) : téléchargement interrompu' -f $tailleAttendue) }
            $sortie.Write($tampon, 0, $lu)
            $lu = $flux.Read($tampon, 0, $tampon.Length)
        }
        $sortie.Dispose()
        $sortie = $null
        if ($total -ne $tailleAttendue) { throw ('taille inattendue : {0} octets reçus au lieu de {1}' -f $total, $tailleAttendue) }
        $empreinte = Get-MesSha256 -Chemin $temp
        if ($empreinte -ne ([string]$Entree.Sha256).ToLowerInvariant()) { throw ('empreinte SHA-256 inattendue ({0}) : ce n''est pas la version vérifiée' -f $empreinte) }
        $signature = Get-AuthenticodeSignature -LiteralPath $temp -ErrorAction Stop
        $sujet = ''
        if ($signature.SignerCertificate) { $sujet = [string]$signature.SignerCertificate.Subject }
        if ([string]$signature.Status -ne 'Valid') { throw ('signature numérique non valide (état : {0} ; {1})' -f $signature.Status, $signature.StatusMessage) }
        $motifEditeur = '(?:^|,\s*)(?:CN|O)="?' + [regex]::Escape([string]$Entree.Editeur) + '"?\s*(?:,|$)'
        if ($sujet -notmatch $motifEditeur) { throw ('signature d''un autre éditeur que ' + $Entree.Editeur + ' : ' + $sujet) }
        [IO.File]::Move($temp, $final)
        $r.Ok = $true
        $r.Fichier = $final
        $r.Message = ('PresentMon a été téléchargé et vérifié (taille {0} octets, empreinte SHA-256 conforme, signature valide d''{1}) : {2}. Pour le retirer, supprimez ce fichier.' -f $total, $Entree.Editeur, $final)
        Write-Log ('PresentMon : ' + $r.Message)
    } catch {
        $r.Message = 'Téléchargement de PresentMon impossible : ' + $_.Exception.Message
        Write-Log $r.Message
    } finally {
        if ($sortie) { try { $sortie.Dispose() } catch { } }
        if ($flux) { try { $flux.Dispose() } catch { } }
        if ($reponse) { try { $reponse.Close() } catch { } }
        if ((-not $r.Ok) -and [IO.File]::Exists($temp)) { try { [IO.File]::Delete($temp) } catch { } }
    }
    $Sync.Resultat = $r
}

# ---------- PresentMon : contrôle avant chaque lancement ----------
# Le dossier « outils » est inscriptible sans droits administrateur : un exécutable n'est lancé (en administrateur)
# que s'il porte une signature numérique valide de l'éditeur attendu.
function Test-MesPresentMonSigne {
    param([string]$Chemin, [string]$Editeur = 'Intel Corporation')
    $r = @{ Ok = $false; Raison = '' }
    try {
        if (-not [IO.File]::Exists($Chemin)) { $r.Raison = 'fichier introuvable : ' + $Chemin; return $r }
        $signature = Get-AuthenticodeSignature -LiteralPath $Chemin -ErrorAction Stop
        if ([string]$signature.Status -ne 'Valid') { $r.Raison = ('signature numérique non valide ({0}) : {1}' -f $signature.Status, [IO.Path]::GetFileName($Chemin)); return $r }
        $sujet = ''
        if ($signature.SignerCertificate) { $sujet = [string]$signature.SignerCertificate.Subject }
        $motif = '(?:^|,\s*)(?:CN|O)="?' + [regex]::Escape($Editeur) + '"?\s*(?:,|$)'
        if ($sujet -notmatch $motif) { $r.Raison = ('signé par un autre éditeur que {0} : {1}' -f $Editeur, $sujet); return $r }
        $r.Ok = $true
    } catch { $r.Raison = 'vérification de la signature impossible : ' + $_.Exception.Message }
    return $r
}
