# ---------- Jeux : priorités, fiches, notes, sauvegarde des réglages, fiche au lancement ----------
function Initialize-Priorites {
    $script:UI.ComboPriorite.Items.Clear()
    foreach ($cle in $script:Priorites.Keys) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $script:Priorites[$cle].Libelle
        $ci.Tag = $cle
        [void]$script:UI.ComboPriorite.Items.Add($ci)
        if ($cle -eq $script:PrioriteParDefaut) { $script:UI.ComboPriorite.SelectedItem = $ci }
    }
}

function Get-PrioriteCourante {
    $ci = $script:UI.ComboPriorite.SelectedItem
    if ($ci -and $ci.Tag) { return [string]$ci.Tag }
    return $script:PrioriteParDefaut
}

function Find-FicheJeu {
    param([hashtable]$Jeu)
    if ($Jeu.AppId) {
        foreach ($f in $script:BaseJeux) {
            if (($null -ne $f.steamAppId) -and ([string]$f.steamAppId -eq [string]$Jeu.AppId)) { return $f }
        }
    }
    $n = Get-NomNormalise $Jeu.Nom
    $d = ''
    if ($Jeu.Dossier) { try { $d = Get-NomNormalise (Split-Path -Path $Jeu.Dossier -Leaf) } catch { } }
    # 1. Égalité exacte (nom ou dossier) ; 2. l'alias le plus long qui débute le nom ; 3. l'alias le plus long contenu dans le nom
    $meilleur = $null; $longueur = 0; $niveau = 9
    foreach ($f in $script:BaseJeux) {
        foreach ($c in (@([string]$f.nom) + @($f.alias))) {
            $a = Get-NomNormalise ([string]$c)
            if ($a.Length -lt 4) { continue }
            $niv = 9
            if (($n -eq $a) -or ($d -eq $a)) { $niv = 1 }
            elseif (($a.Length -ge 8) -and $n.StartsWith($a)) { $niv = 2 }
            elseif (($a.Length -ge 10) -and $n.Contains($a)) { $niv = 3 }
            if ($niv -eq 9) { continue }
            if (($niv -lt $niveau) -or (($niv -eq $niveau) -and ($a.Length -gt $longueur))) { $meilleur = $f; $niveau = $niv; $longueur = $a.Length }
        }
    }
    return $meilleur
}

function Add-Lignes {
    param([System.Text.StringBuilder]$Sb, [string]$Titre, $Valeurs, [string]$Retrait = '  ')
    $liste = @($Valeurs | Where-Object { $_ })
    if ($liste.Count -eq 0) { return }
    if ($Titre) { [void]$Sb.AppendLine($Titre) }
    foreach ($v in $liste) { [void]$Sb.AppendLine($Retrait + '- ' + [string]$v) }
}

# Vrai si la fiche (objet lu dans le JSON) possède ce champ, même vide : distingue une fiche ancienne d'une valeur inconnue
function Test-ProprieteFiche {
    param($Fiche, [string]$Nom)
    if ($null -eq $Fiche) { return $false }
    return [bool]($Fiche.PSObject.Properties[$Nom])
}

# Ligne « libellé : valeur », omise si la valeur est vide (fiche externe incomplète)
function Add-ChampFiche {
    param([System.Text.StringBuilder]$Sb, [string]$Libelle, $Valeur)
    $t = [string]$Valeur
    if ($t) { [void]$Sb.AppendLine('  ' + $Libelle + ' : ' + $t) }
}

function Format-DateNoteJeu {
    param([string]$Texte)
    try {
        $d = [datetime]::ParseExact($Texte, 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
        return $d.ToString('dd/MM/yyyy à HH:mm')
    } catch { return $Texte }
}

function Add-EnteteFiche {
    param([System.Text.StringBuilder]$Sb, [hashtable]$Jeu, [string]$Libelle)
    [void]$Sb.AppendLine(([string]$Jeu.Nom).ToUpperInvariant())
    $ligne = 'Plateforme : ' + [string]$Jeu.Plateforme
    if ($Jeu.Lecteur) { $ligne += '   |   Lecteur : ' + [string]$Jeu.Lecteur }
    if ([double]$Jeu.Octets -gt 0) { $ligne += '   |   Taille : ' + (Format-Taille ([double]$Jeu.Octets)) }
    [void]$Sb.AppendLine($ligne)
    $infos = @()
    if ($Jeu.DerniereMaj -is [datetime]) { $infos += ('Dernière mise à jour : ' + $Jeu.DerniereMaj.ToString('dd/MM/yyyy')) }
    if ($Jeu.MajEnAttente -eq $true) { $infos += 'Mise à jour en attente : oui (laissez-la se terminer avant de jouer : un téléchargement en cours pénalise le jeu)' }
    elseif ($Jeu.MajEnAttente -eq $false) { $infos += 'Mise à jour en attente : non' }
    if ($infos.Count -gt 0) { [void]$Sb.AppendLine($infos -join '   |   ') }
    [void]$Sb.AppendLine('Priorité : ' + $Libelle)
    [void]$Sb.AppendLine('')
}

# Notes personnelles affichées en tête de la fiche
function Add-NotesFiche {
    param([System.Text.StringBuilder]$Sb, [hashtable]$Jeu)
    $n = Get-NoteJeu -Jeu $Jeu
    if (-not $n) { return }
    [void]$Sb.AppendLine('MES NOTES (enregistrées le ' + (Format-DateNoteJeu $n.Date) + ')')
    if ($n.Profil) { [void]$Sb.AppendLine('  Profil retenu après l''essai 35 W / 30 W : ' + $n.Profil) }
    if ($n.Fps) { [void]$Sb.AppendLine('  Images par seconde constatées : ' + $n.Fps) }
    if ($n.Reglages) {
        [void]$Sb.AppendLine('  Réglages validés :')
        foreach ($l in ([string]$n.Reglages -split "`r?`n")) { if ($l.Trim()) { [void]$Sb.AppendLine('    ' + $l.Trim()) } }
    }
    [void]$Sb.AppendLine('')
}

# Section « mesure et informations » : champs de la version 1.3, omis s'ils sont absents de la fiche
function Add-MesureFiche {
    param([System.Text.StringBuilder]$Sb, [hashtable]$Jeu)
    $f = $Jeu.Fiche
    $lignes = New-Object System.Collections.Generic.List[string]
    if (Test-ProprieteFiche $f 'mesureDirecte') {
        if ($f.mesureDirecte -eq $true) {
            $t = 'Relevé direct sur Xbox Ally X : oui'
            if ($null -ne $f.mesurePuissanceW) { $t += (', à {0} W' -f $f.mesurePuissanceW) } else { $t += ', puissance non précisée' }
            if ($f.mesureDate) { $t += (', test publié le ' + [string]$f.mesureDate) }
            $lignes.Add($t + ' (détail : images par seconde et remarques).')
        } else {
            $lignes.Add('Relevé direct sur Xbox Ally X : non ; chiffres d''un autre appareil ou transposés, à confirmer par une mesure (onglet Mesure).')
        }
    }
    if (Test-ProprieteFiche $f 'profilXboxParDefaut') {
        $v = $script:TexteProfilXboxFicheJeux.Inconnu
        if ($f.profilXboxParDefaut -eq $true) { $v = $script:TexteProfilXboxFicheJeux.Oui }
        elseif ($f.profilXboxParDefaut -eq $false) { $v = $script:TexteProfilXboxFicheJeux.Non }
        $lignes.Add('Profil de jeu par défaut Xbox : ' + $v + ' ; ' + $script:TexteProfilXboxFicheJeux.Mention)
    }
    if (Test-ProprieteFiche $f 'asd') {
        $v = 'inconnu'
        if ($f.asd -eq $true) { $v = 'oui' } elseif ($f.asd -eq $false) { $v = 'non' }
        $lignes.Add('Shaders précompilés (Advanced Shader Delivery) : ' + $v + ' ; ' + $script:TexteAsdFicheJeux)
    }
    $cfg = Resolve-FichierConfigJeu -Jeu $Jeu
    if ($cfg) {
        if ($script:AutreCompte) { $lignes.Add('Fichier de réglages : non vérifiable (session administrateur d''un autre compte).') }
        elseif ($cfg.Aucun) { $lignes.Add('Fichier de réglages : emplacement inconnu pour la plateforme ' + [string]$Jeu.Plateforme + '.') }
        elseif ($cfg.Existe) { $lignes.Add('Fichier de réglages : ' + $cfg.Chemin + ' (présent ; sauvegarde et restauration dans le sous-onglet « Sauvegarde des réglages »).') }
        else { $lignes.Add('Fichier de réglages : ' + $cfg.Chemin + ' (introuvable : jeu jamais lancé ou autre emplacement).') }
    }
    if ($lignes.Count -eq 0) { return }
    [void]$Sb.AppendLine('MESURE ET INFORMATIONS XBOX ALLY X')
    foreach ($l in $lignes) { [void]$Sb.AppendLine('  ' + $l) }
    [void]$Sb.AppendLine('')
}

# Réglages génériques d'une priorité (jeu non répertorié ou fiche « données insuffisantes »)
function Add-BlocGeneriqueFiche {
    param([System.Text.StringBuilder]$Sb, [hashtable]$Priorite)
    $g = $Priorite.Generique
    [void]$Sb.AppendLine('DANS ARMOURY CRATE SE')
    [void]$Sb.AppendLine('  Mode : ' + $g.Mode)
    [void]$Sb.AppendLine('  Mémoire vidéo : ' + $g.Vram)
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine('DANS LE JEU')
    [void]$Sb.AppendLine('  Résolution : ' + $g.Resolution)
    [void]$Sb.AppendLine('  Mise à l''échelle : ' + $g.Upscaler)
    [void]$Sb.AppendLine('  ' + $script:TexteFsr41FicheJeux)
    [void]$Sb.AppendLine('  Préréglage : ' + $g.Preset)
    Add-Lignes -Sb $Sb -Titre '  Réglages clés :' -Valeurs $g.Reglages -Retrait '    '
    [void]$Sb.AppendLine('  Images par seconde : ' + $g.Fps)
    [void]$Sb.AppendLine('  ' + $script:TexteVrrFicheJeux)
    [void]$Sb.AppendLine('')
    Add-Lignes -Sb $Sb -Titre 'DANS AMD SOFTWARE (profil du jeu)' -Valeurs $g.Amd
    [void]$Sb.AppendLine('')
    Add-Lignes -Sb $Sb -Titre 'MÉTHODE SI LE JEU DESCEND SOUS L''OBJECTIF' -Valeurs $Priorite.Methode
    [void]$Sb.AppendLine('')
}

# Essai 35 W / 30 W et étapes de mise en place (communs à toutes les fiches)
function Add-EssaiEtapesFiche {
    param([System.Text.StringBuilder]$Sb)
    [void]$Sb.AppendLine('ESSAI 35 W / 30 W (10 minutes, console branchée)')
    foreach ($l in $script:EssaiPuissanceJeux) { [void]$Sb.AppendLine('  ' + $l) }
    [void]$Sb.AppendLine('  ' + $script:NoteEssaiPuissanceJeux)
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine('ÉTAPES')
    foreach ($l in $script:EtapesFicheJeux) { [void]$Sb.AppendLine('  ' + $l) }
    [void]$Sb.AppendLine('')
}

function Add-RemarquesFiche {
    param([System.Text.StringBuilder]$Sb, $Fiche)
    if ($Fiche.remarques) { [void]$Sb.AppendLine('REMARQUES'); [void]$Sb.AppendLine('  ' + [string]$Fiche.remarques); [void]$Sb.AppendLine('') }
    if ($Fiche.repliNuage -eq $true) { [void]$Sb.AppendLine('SOLUTION DE REPLI'); [void]$Sb.AppendLine('  ' + $script:TexteRepliNuageFicheJeux); [void]$Sb.AppendLine('') }
}

function Get-TexteFiche {
    param([hashtable]$Jeu, [string]$Priorite)
    if (-not $script:Priorites.Contains($Priorite)) { $Priorite = $script:PrioriteParDefaut }
    $p = $script:Priorites[$Priorite]
    $f = $Jeu.Fiche
    $sb = New-Object System.Text.StringBuilder
    Add-EnteteFiche -Sb $sb -Jeu $Jeu -Libelle $p.Libelle
    Add-NotesFiche -Sb $sb -Jeu $Jeu
    if ($f -and ($f.donneesInsuffisantes -ne $true)) {
        # Présentation 1.6 : les réglages à appliquer d'abord, la fiabilité et les mesures ensuite (textes inchangés)
        [void]$sb.AppendLine('DANS ARMOURY CRATE SE')
        Add-ChampFiche -Sb $sb -Libelle 'Mode' -Valeur $f.mode
        Add-ChampFiche -Sb $sb -Libelle 'Mémoire vidéo' -Valeur $f.vram
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('DANS LE JEU')
        Add-ChampFiche -Sb $sb -Libelle 'Résolution' -Valeur $f.resolution
        Add-ChampFiche -Sb $sb -Libelle 'Mise à l''échelle' -Valeur $f.upscaler
        [void]$sb.AppendLine('  ' + $script:TexteFsr41FicheJeux)
        Add-ChampFiche -Sb $sb -Libelle 'Préréglage' -Valeur $f.preset
        Add-Lignes -Sb $sb -Titre '  Réglages clés :' -Valeurs $f.reglagesCles -Retrait '    '
        $fps = [string]$f.planFps
        if ($f.fpsAttendus) { $fps += '   (attendu : ' + [string]$f.fpsAttendus + ')' }
        Add-ChampFiche -Sb $sb -Libelle 'Images par seconde' -Valeur $fps
        [void]$sb.AppendLine('  ' + $script:TexteVrrFicheJeux)
        [void]$sb.AppendLine('')
        Add-Lignes -Sb $sb -Titre 'DANS AMD SOFTWARE (profil du jeu)' -Valeurs $f.amd
        if ($Priorite -ne $script:PrioriteParDefaut) {
            [void]$sb.AppendLine('')
            Add-Lignes -Sb $sb -Titre ('ADAPTATION À LA PRIORITÉ « ' + $p.Libelle + ' »') -Valeurs $p.Adaptation
        }
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('FIABILITÉ DE CETTE FICHE')
        [void]$sb.AppendLine('  Base : fiche répertoriée (fiabilité : ' + [string]$f.fiabilite + ') ; objectif : 30 fps minimum sur secteur, avec les graphismes les plus hauts possibles. Valeurs « déduction » : à confirmer avec le compteur d''images du Command Center.')
        if ($f.origine) { [void]$sb.AppendLine('  Origine : base de fiches externe ' + [string]$f.origine) }
        [void]$sb.AppendLine('')
        Add-MesureFiche -Sb $sb -Jeu $Jeu
        Add-RemarquesFiche -Sb $sb -Fiche $f
        Add-EssaiEtapesFiche -Sb $sb
        Add-Lignes -Sb $sb -Titre 'SOURCES' -Valeurs $f.sources
    } elseif ($f) {
        # Fiche « données insuffisantes » : réglages génériques de la priorité, renvoi à la mesure
        [void]$sb.AppendLine($script:TexteDonneesInsuffisantesJeux)
        if ($f.origine) { [void]$sb.AppendLine('Origine : base de fiches externe ' + [string]$f.origine) }
        [void]$sb.AppendLine('')
        Add-BlocGeneriqueFiche -Sb $sb -Priorite $p
        Add-MesureFiche -Sb $sb -Jeu $Jeu
        Add-RemarquesFiche -Sb $sb -Fiche $f
        Add-EssaiEtapesFiche -Sb $sb
        Add-Lignes -Sb $sb -Titre 'SOURCES DE LA FICHE' -Valeurs $f.sources
        Add-Lignes -Sb $sb -Titre 'SOURCES DES RÈGLES GÉNÉRALES' -Valeurs $script:SourcesGenerales
    } else {
        [void]$sb.AppendLine('Base : recommandation générale (jeu non répertorié). Point de départ à ajuster en jeu avec le compteur d''images du Command Center.')
        [void]$sb.AppendLine('')
        Add-BlocGeneriqueFiche -Sb $sb -Priorite $p
        Add-EssaiEtapesFiche -Sb $sb
        Add-Lignes -Sb $sb -Titre 'SOURCES DES RÈGLES GÉNÉRALES' -Valeurs $script:SourcesGenerales
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('AUTRE SOURCE : réglages testés jeu par jeu sur rogallylife.com (site indépendant, en anglais) : bouton vert « Réglages ROG Ally Life » en haut de la page, ou sous-onglet du même nom.')
    return $sb.ToString()
}

# Jeu sélectionné dans la liste (table de hachage de $script:JeuxDetectes), $null sinon
function Get-JeuSelectionne {
    $item = $script:UI.GrilleJeux.SelectedItem
    if (-not $item) { return $null }
    $i = -1
    if (-not [int]::TryParse([string]$item.Id, [ref]$i)) { return $null }
    if (($i -lt 0) -or ($i -ge @($script:JeuxDetectes).Count)) { return $null }
    return $script:JeuxDetectes[$i]
}

function Show-FicheSelectionnee {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { return }
    $script:UI.TxtFicheJeu.Text = Get-TexteFiche -Jeu $jeu -Priorite (Get-PrioriteCourante)
    $script:UI.TxtFicheJeu.ScrollToHome()
    # Les champs de notes ne sont rechargés que si le jeu change (un changement de priorité garde la saisie en cours)
    if ((Get-CleNoteJeu -Jeu $jeu) -ne $script:JeuxNotesCleAffichee) { Update-PanneauNotesJeu -Jeu $jeu }
    Update-PanneauReglagesJeu -Jeu $jeu
    # Onglet ROG Ally Life : nom du jeu prérempli, résultats précédents effacés si le jeu change
    $cle = Get-CleNoteJeu -Jeu $jeu
    if ($cle -ne $script:RalJeuAffiche) { $script:RalJeuAffiche = $cle; Update-PanneauRal -Jeu $jeu }
}

function Update-GrilleJeux {
    param($Jeux)
    $script:JeuxDetectes = @()
    $items = New-Object System.Collections.Generic.List[object]
    $i = 0
    foreach ($j in @($Jeux | Where-Object { $_ } | Sort-Object -Property { $_.Nom })) {
        $j.Fiche = Find-FicheJeu -Jeu $j
        $script:JeuxDetectes += $j
        $item = New-Object OptimiseurPC.Item
        $item.Id = [string]$i
        $item.Nom = $j.Nom
        $item.Source = $j.Plateforme
        $item.Chemin = $j.Dossier
        $item.Info = ([string]$j.Lecteur).TrimEnd('\')
        if ($j.MajEnAttente -eq $true) { $item.Avis = 'en attente' } elseif ($j.MajEnAttente -eq $false) { $item.Avis = 'non' } else { $item.Avis = '' }
        # Sous-titre de la liste : plateforme, lecteur, mise à jour Steam en attente ; colonne « Réglages » : fiche propre au jeu ou générale
        $details = @([string]$j.Plateforme)
        if ($item.Info) { $details += ('lecteur ' + $item.Info) }
        if ($j.MajEnAttente -eq $true) { $details += 'mise à jour en attente' }
        $item.Description = (@($details | Where-Object { $_ }) -join ' · ')
        if (-not $j.Fiche) { $item.Etat = 'Généraux' }
        elseif ($j.Fiche.donneesInsuffisantes -eq $true) { $item.Etat = 'À mesurer' }
        else { $item.Etat = 'Propres au jeu' }
        $items.Add($item)
        $i++
    }
    $script:UI.GrilleJeux.ItemsSource = @($items.ToArray())
    $nbVerifiees = @($script:JeuxDetectes | Where-Object { $_.Fiche }).Count
    $nbMaj = @($script:JeuxDetectes | Where-Object { $_.MajEnAttente -eq $true }).Count
    Write-Journal ('Jeux détectés : {0} (dont {1} avec fiche répertoriée, {2} avec une mise à jour Steam en attente).' -f $script:JeuxDetectes.Count, $nbVerifiees, $nbMaj)
    Update-SurveillanceIndexJeux
    if ($script:JeuxDetectes.Count -gt 0) { $script:UI.GrilleJeux.SelectedIndex = 0 }
    else {
        $script:UI.TxtFicheJeu.Text = "Aucun jeu trouvé.`n`nSont reconnus les jeux de Steam, Xbox / Game Pass (y compris sur carte microSD), Epic, EA, Ubisoft, GOG et Battle.net. Les jeux installés hors de ces lanceurs ne sont pas listés.`n`nAprès l’installation d’un jeu, appuyez sur « Rechercher mes jeux »."
        Update-PanneauNotesJeu -Jeu $null
        Update-PanneauReglagesJeu -Jeu $null
    }
}

function Start-DetectionJeux {
    [void](Start-Tache -Nom 'Détection des jeux installés' -Code '$Sync.Resultat = @(Get-JeuxInstalles)' -ALaFin { Update-GrilleJeux -Jeux $Sync.Resultat })
}

function Export-FichesJeux {
    if (-not $script:JeuxDetectes -or $script:JeuxDetectes.Count -eq 0) { Show-Message 'Aucun jeu dans la liste : appuyez d’’abord sur « Rechercher mes jeux ».'; return }
    $priorite = Get-PrioriteCourante
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Fiches de réglages - Optimiseur PC</title>')
    # Couleurs du thème sombre de l'application ; à l'impression, couleurs système du navigateur (texte foncé sur papier)
    $c = $script:Couleurs
    $style = ('body{{font-family:Segoe UI,Arial,sans-serif;margin:24px;background:{0};color:{1}}}pre{{white-space:pre-wrap;font-family:Segoe UI,Arial,sans-serif;font-size:14px;line-height:1.45;background:{2};border:1px solid {3};border-radius:8px;padding:16px}}h1{{font-size:20px;color:{4}}}' -f $c.Fond, $c.Texte, $c.Carte, $c.Bordure, $c.Accent)
    $style += '@media print{body,pre,h1{background:Canvas;color:CanvasText}pre{border-color:GrayText}}'
    [void]$sb.AppendLine('<style>' + $style + '</style></head><body>')
    [void]$sb.AppendLine('<h1>Fiches de réglages - ' + [System.Net.WebUtility]::HtmlEncode($script:Priorites[$priorite].Libelle) + '</h1>')
    foreach ($j in $script:JeuxDetectes) {
        [void]$sb.AppendLine('<pre>' + [System.Net.WebUtility]::HtmlEncode((Get-TexteFiche -Jeu $j -Priorite $priorite)) + '</pre>')
    }
    [void]$sb.AppendLine('</body></html>')
    $fichier = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Fiches de réglages - Optimiseur PC.html'
    [IO.File]::WriteAllText($fichier, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
    Write-Journal ('Fiches exportées : ' + $fichier)
    Start-Process -FilePath $fichier
}

# ---------- Notes personnelles (C:\ProgramData\OptimiseurPC\mes_jeux.json) ----------
function Get-CleNoteJeu {
    param($Jeu)
    if (-not $Jeu) { return '' }
    return (Get-NomNormalise ([string]$Jeu.Nom))
}

function Get-NoteJeu {
    param($Jeu)
    $cle = Get-CleNoteJeu -Jeu $Jeu
    if ($cle -and $script:NotesJeux.ContainsKey($cle)) { return $script:NotesJeux[$cle] }
    return $null
}

function Read-NotesJeux {
    $script:NotesJeux = @{}
    $script:NotesJeuxInvalide = $false
    if (-not (Test-Path -LiteralPath $script:FichierNotesJeux -PathType Leaf)) { return }
    try {
        $texte = Get-Content -LiteralPath $script:FichierNotesJeux -Raw -Encoding UTF8 -ErrorAction Stop
        if ((-not $texte) -or (-not $texte.Trim())) { return }
        $doc = $texte | ConvertFrom-Json
        $script:JeuxFicheAuto = ($doc.ficheAuto -eq $true)
        foreach ($e in @($doc.jeux)) {
            if ((-not $e) -or (-not $e.cle)) { continue }
            $script:NotesJeux[[string]$e.cle] = @{ Nom = [string]$e.nom; Profil = [string]$e.profilRetenu; Fps = [string]$e.fps
                                                   Reglages = [string]$e.reglages; Date = [string]$e.date }
        }
        if ($script:NotesJeux.Count -gt 0) { Write-Journal ('Notes personnelles de jeux chargées : {0} jeu(x).' -f $script:NotesJeux.Count) }
    } catch {
        $script:NotesJeuxInvalide = $true
        Write-Journal ('Notes personnelles de jeux illisibles ({0}) : {1}. Le fichier sera conservé sous un autre nom au prochain enregistrement.' -f $script:FichierNotesJeux, $_.Exception.Message)
    }
}

function Save-NotesJeux {
    # Un fichier illisible n'est jamais écrasé : il est d'abord copié sous un autre nom
    if ($script:NotesJeuxInvalide -and (Test-Path -LiteralPath $script:FichierNotesJeux -PathType Leaf)) {
        $copie = $script:FichierNotesJeux + '.illisible_' + (Get-Date).ToString('yyyyMMdd_HHmmss', [Globalization.CultureInfo]::InvariantCulture)
        Copy-Item -LiteralPath $script:FichierNotesJeux -Destination $copie -Force -ErrorAction Stop
        Write-Journal ('Ancien fichier de notes illisible conservé : ' + $copie)
        $script:NotesJeuxInvalide = $false
    }
    $liste = @(foreach ($cle in @($script:NotesJeux.Keys | Sort-Object)) {
        $n = $script:NotesJeux[$cle]
        [ordered]@{ cle = [string]$cle; nom = [string]$n.Nom; profilRetenu = [string]$n.Profil; fps = [string]$n.Fps; reglages = [string]$n.Reglages; date = [string]$n.Date }
    })
    $doc = [ordered]@{ version = 1; ficheAuto = [bool]$script:JeuxFicheAuto; jeux = $liste }
    $json = ConvertTo-Json -InputObject $doc -Depth 6
    [IO.File]::WriteAllText($script:FichierNotesJeux, $json, [Text.Encoding]::UTF8)
}

function Update-PanneauNotesJeu {
    param($Jeu)
    $script:UI.ComboJeuxProfilRetenu.SelectedIndex = 0
    if (-not $Jeu) {
        $script:JeuxNotesCleAffichee = $null
        $script:UI.TxtJeuxNoteJeu.Text = 'Choisissez un jeu dans la liste.'
        $script:UI.TxtJeuxNoteFps.Text = ''
        $script:UI.TxtJeuxNoteReglages.Text = ''
        $script:UI.TxtJeuxNoteEtat.Text = ''
        $script:UI.BtnJeuxEnregistrerNote.IsEnabled = $false
        return
    }
    $script:JeuxNotesCleAffichee = Get-CleNoteJeu -Jeu $Jeu
    $n = Get-NoteJeu -Jeu $Jeu
    $script:UI.TxtJeuxNoteJeu.Text = 'Mes notes : ' + [string]$Jeu.Nom
    $script:UI.BtnJeuxEnregistrerNote.IsEnabled = $true
    $profil = ''; $fps = ''; $reglages = ''
    if ($n) { $profil = [string]$n.Profil; $fps = [string]$n.Fps; $reglages = [string]$n.Reglages }
    $script:UI.TxtJeuxNoteFps.Text = $fps
    $script:UI.TxtJeuxNoteReglages.Text = $reglages
    foreach ($ci in $script:UI.ComboJeuxProfilRetenu.Items) {
        if ([string]$ci.Tag -eq $profil) { $script:UI.ComboJeuxProfilRetenu.SelectedItem = $ci }
    }
    if ($n) { $script:UI.TxtJeuxNoteEtat.Text = 'Dernier enregistrement : ' + (Format-DateNoteJeu $n.Date) + '. Pour effacer ces notes : videz les champs, puis enregistrez.' }
    else { $script:UI.TxtJeuxNoteEtat.Text = 'Aucune note pour ce jeu pour l’’instant.' }
}

function Save-NoteJeuSelectionne {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { Show-Message 'Choisissez d’’abord un jeu dans la liste.'; return }
    $cle = Get-CleNoteJeu -Jeu $jeu
    if (-not $cle) { Show-Message 'Le nom de ce jeu ne permet pas d''enregistrer des notes.' -Avertissement; return }
    $profil = ''
    $ci = $script:UI.ComboJeuxProfilRetenu.SelectedItem
    if ($ci -and $ci.Tag) { $profil = [string]$ci.Tag }
    $fps = ([string]$script:UI.TxtJeuxNoteFps.Text).Trim()
    $reglages = ([string]$script:UI.TxtJeuxNoteReglages.Text).Trim()
    if ((-not $profil) -and (-not $fps) -and (-not $reglages)) {
        if (-not $script:NotesJeux.ContainsKey($cle)) { Show-Message 'Rien à enregistrer : remplissez au moins un champ.'; return }
        if (-not (Confirm-Action ('Effacer les notes enregistrées pour {0} ?' -f $jeu.Nom))) { return }
        $script:NotesJeux.Remove($cle)
        $action = 'Notes effacées : '
    } else {
        $script:NotesJeux[$cle] = @{ Nom = [string]$jeu.Nom; Profil = $profil; Fps = $fps; Reglages = $reglages
                                     Date = (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture) }
        $action = 'Notes enregistrées : '
    }
    Save-NotesJeux
    Write-Journal ($action + [string]$jeu.Nom + ' (' + $script:FichierNotesJeux + ')')
    $script:JeuxNotesCleAffichee = $null
    Show-FicheSelectionnee
}

# ---------- Base de fiches externe (jeux.json à côté du script ou dans C:\ProgramData\OptimiseurPC) ----------
function Import-FichierFichesJeux {
    param([string]$Chemin)
    $entrees = @()
    try {
        $texte = Get-Content -LiteralPath $Chemin -Raw -Encoding UTF8 -ErrorAction Stop
        if ((-not $texte) -or (-not $texte.Trim())) { throw 'fichier vide' }
        foreach ($e in ($texte | ConvertFrom-Json)) { $entrees += $e }
    } catch {
        Write-Journal ('Base de fiches externe ignorée ({0}) : JSON invalide ou illisible : {1}' -f $Chemin, $_.Exception.Message)
        return
    }
    # Forme acceptée aussi : { "jeux": [ ... ] }
    if (($entrees.Count -eq 1) -and $entrees[0] -and $entrees[0].PSObject.Properties['jeux']) { $entrees = @($entrees[0].jeux) }
    $ajoutees = 0; $remplacees = 0; $ignorees = 0
    foreach ($e in $entrees) {
        if ((-not $e) -or (-not $e.PSObject.Properties['nom']) -or (-not ([string]$e.nom).Trim())) { $ignorees++; continue }
        $e | Add-Member -NotePropertyName 'origine' -NotePropertyValue $Chemin -Force
        $cle = Get-NomNormalise ([string]$e.nom)
        $index = -1
        for ($i = 0; $i -lt $script:BaseJeux.Count; $i++) {
            if ((Get-NomNormalise ([string]$script:BaseJeux[$i].nom)) -eq $cle) { $index = $i; break }
        }
        if ($index -ge 0) { $script:BaseJeux[$index] = $e; $remplacees++ }
        else { $script:BaseJeux += $e; $ajoutees++ }
    }
    $msg = 'Base de fiches externe chargée ({0}) : {1} ajoutée(s), {2} remplacée(s)' -f $Chemin, $ajoutees, $remplacees
    if ($ignorees -gt 0) { $msg += (', {0} entrée(s) sans « nom » ignorée(s)' -f $ignorees) }
    Write-Journal ($msg + '.')
}

function Import-FichesJeuxExternes {
    $fichiers = New-Object System.Collections.Generic.List[string]
    try { if ($PSScriptRoot) { $fichiers.Add((Join-Path $PSScriptRoot $script:NomBaseJeuxExterne)) } } catch { }
    $fichiers.Add((Join-Path $script:DossierDonnees $script:NomBaseJeuxExterne))
    $vus = @{}
    # Ordre : dossier du script puis C:\ProgramData\OptimiseurPC (une fiche de ce dernier l'emporte à nom égal)
    foreach ($f in $fichiers) {
        $cle = $f.ToLowerInvariant()
        if ($vus.ContainsKey($cle)) { continue }
        $vus[$cle] = $true
        if (Test-Path -LiteralPath $f -PathType Leaf) { Import-FichierFichesJeux -Chemin $f }
    }
}

# ---------- Sauvegarde et restauration des réglages graphiques d'un jeu (copie seule, jamais d'écriture automatique) ----------
# %DOCUMENTS% désigne le dossier Documents réel (déplacé vers OneDrive le cas échéant)
function Expand-CheminJeu {
    param([string]$Chemin)
    if (-not $Chemin) { return '' }
    $documents = ''
    try { $documents = [Environment]::GetFolderPath('MyDocuments') } catch { }
    if ($documents) { $Chemin = $Chemin.Replace('%DOCUMENTS%', $documents) }
    return [Environment]::ExpandEnvironmentVariables($Chemin)
}

# Fichier (ou dossier) de réglages d'un jeu selon sa plateforme : $null si la fiche n'en connaît pas
function Resolve-FichierConfigJeu {
    param([hashtable]$Jeu)
    $f = $Jeu.Fiche
    if (-not (Test-ProprieteFiche $f 'configFichier')) { return $null }
    $entrees = @($f.configFichier | Where-Object { $_ })
    if ($entrees.Count -eq 0) { return $null }
    $candidats = @()
    foreach ($e in $entrees) {
        # Forme complète { magasin, type, chemin } ; une simple chaîne (base externe) vaut pour tous les magasins
        if ($e -is [string]) { $magasin = 'tous'; $brut = $e; $type = '' }
        else { $magasin = [string]$e.magasin; $brut = [string]$e.chemin; $type = [string]$e.type }
        if ($magasin -and ($magasin -ne 'tous') -and ($magasin -ne [string]$Jeu.Plateforme)) { continue }
        $chemin = Expand-CheminJeu $brut
        if ($chemin) { $candidats += @{ Chemin = $chemin; Type = $type } }
    }
    if ($candidats.Count -eq 0) { return @{ Chemin = ''; Existe = $false; EstDossier = $false; Aucun = $true } }
    foreach ($c in $candidats) {
        $existe = $false
        try { $existe = Test-Path -LiteralPath $c.Chemin } catch { }
        if ($existe) { return @{ Chemin = $c.Chemin; Existe = $true; EstDossier = (Test-Path -LiteralPath $c.Chemin -PathType Container); Aucun = $false } }
    }
    return @{ Chemin = $candidats[0].Chemin; Existe = $false; EstDossier = ($candidats[0].Type -eq 'dossier'); Aucun = $false }
}

function Get-DossierSauvegardesJeu {
    param([hashtable]$Jeu)
    $nom = [string]$Jeu.Nom
    foreach ($c in [IO.Path]::GetInvalidFileNameChars()) { $nom = $nom.Replace([string]$c, '_') }
    $nom = $nom.Replace('[', '_').Replace(']', '_').Trim().TrimEnd('.')
    if ($nom.Length -gt 60) { $nom = $nom.Substring(0, 60).Trim() }
    if (-not $nom) { $nom = 'jeu' }
    return (Join-Path $script:DossierSauvegardesJeux $nom)
}

# Sauvegardes d'un jeu, de la plus récente à la plus ancienne : @{ Libelle; Chemin; Nom }
function Get-SauvegardesJeu {
    param([hashtable]$Jeu)
    $dossier = Get-DossierSauvegardesJeu -Jeu $Jeu
    $res = @()
    if (-not (Test-Path -LiteralPath $dossier -PathType Container)) { return $res }
    foreach ($d in @(Get-ChildItem -LiteralPath $dossier -Directory -ErrorAction SilentlyContinue | Sort-Object -Property Name -Descending)) {
        $libelle = $d.Name
        $m = [regex]::Match($d.Name, '^(\d{4})-(\d{2})-(\d{2})_(\d{2})-(\d{2})-(\d{2})(_avant_restauration)?$')
        if ($m.Success) {
            $libelle = '{0}/{1}/{2} à {3}:{4}:{5}' -f $m.Groups[3].Value, $m.Groups[2].Value, $m.Groups[1].Value, $m.Groups[4].Value, $m.Groups[5].Value, $m.Groups[6].Value
            if ($m.Groups[7].Success) { $libelle += ' (état avant une restauration)' }
        }
        $res += @{ Libelle = $libelle; Chemin = $d.FullName; Nom = $d.Name }
    }
    return $res
}

# Copie horodatée du fichier ou du dossier de réglages ; renvoie le dossier de la sauvegarde
function Backup-ReglagesJeu {
    param([hashtable]$Jeu, [hashtable]$Config, [string]$Suffixe = '')
    $nom = (Get-Date).ToString('yyyy-MM-dd_HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture)
    if ($Suffixe) { $nom += '_' + $Suffixe }
    $dest = Join-Path (Get-DossierSauvegardesJeu -Jeu $Jeu) $nom
    [void][IO.Directory]::CreateDirectory($dest)
    Copy-Item -LiteralPath $Config.Chemin -Destination $dest -Recurse -Force -ErrorAction Stop
    return $dest
}

# Noms d'exécutables (normalisés) cités dans les alias d'une fiche
function Get-ExecutablesFicheJeu {
    param($Fiche)
    $res = @()
    if (-not $Fiche) { return $res }
    foreach ($a in @($Fiche.alias)) {
        $t = [string]$a
        if ($t -and $t.EndsWith('.exe', [StringComparison]::OrdinalIgnoreCase)) {
            $n = Get-NomNormalise $t
            if ($n.Length -ge 5) { $res += $n }
        }
    }
    return $res
}

# Dossier assez précis pour reconnaître les processus d'un jeu (ni racine de lecteur, ni dossier système commun)
function Test-DossierSurveillableJeu {
    param([string]$Dossier)
    if ((-not $Dossier) -or ($Dossier.Length -le 3)) { return $false }
    $d = $Dossier.TrimEnd('\').ToLowerInvariant()
    $communs = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:SystemRoot, $env:ProgramData, $env:USERPROFILE,
                 $env:LOCALAPPDATA, $env:APPDATA, ([string]$env:ProgramFiles + '\WindowsApps'))
    foreach ($c in $communs) { if ($c -and ($d -eq ([string]$c).TrimEnd('\').ToLowerInvariant())) { return $false } }
    return $true
}

# Noms de processus jamais examinés (liste du module et processus protégés de la base), construite une fois
function Get-ProcessusIgnoresJeux {
    if ($script:JeuxProcessusIgnoresSet.Count -eq 0) {
        foreach ($n in @($script:JeuxProcessusIgnores) + @($script:ProcessusProteges)) { if ($n) { [void]$script:JeuxProcessusIgnoresSet.Add([string]$n) } }
    }
    return ,$script:JeuxProcessusIgnoresSet
}

# Jeu en cours d'exécution ? EnCours : trouvé ; Verifiable : faux si ni dossier ni exécutable connu
function Test-JeuEnCours {
    param([hashtable]$Jeu)
    $prefixe = ''
    if (Test-DossierSurveillableJeu ([string]$Jeu.Dossier)) { $prefixe = ([string]$Jeu.Dossier).TrimEnd('\').ToLowerInvariant() + '\' }
    $exes = @(Get-ExecutablesFicheJeu -Fiche $Jeu.Fiche)
    $resultat = @{ EnCours = $false; Verifiable = [bool]($prefixe -or ($exes.Count -gt 0)) }
    if (-not $resultat.Verifiable) { return $resultat }
    $session = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    $ignores = Get-ProcessusIgnoresJeux
    $procs = [System.Diagnostics.Process]::GetProcesses()
    try {
        foreach ($p in $procs) {
            if ($p.SessionId -ne $session) { continue }
            if ($exes -contains (Get-NomNormalise ($p.ProcessName + '.exe'))) { $resultat.EnCours = $true; break }
            if ($prefixe -and (-not $ignores.Contains($p.ProcessName))) {
                $c = $null
                try { $c = $p.MainModule.FileName } catch { }
                if ($c -and $c.ToLowerInvariant().StartsWith($prefixe, [StringComparison]::Ordinal)) { $resultat.EnCours = $true; break }
            }
        }
    } finally { foreach ($p in $procs) { try { $p.Dispose() } catch { } } }
    return $resultat
}

function Update-PanneauReglagesJeu {
    param($Jeu)
    $script:UI.BtnJeuxSauverReglages.IsEnabled = $false
    $script:UI.BtnJeuxRestaurerReglages.IsEnabled = $false
    $script:UI.BtnJeuxOuvrirConfig.IsEnabled = $false
    $script:UI.ComboJeuxSauvegardes.Items.Clear()
    if ($script:AutreCompte) { $script:UI.TxtJeuxConfigEtat.Text = $script:TexteAutreCompteJeux; return }
    if (-not $Jeu) { $script:UI.TxtJeuxConfigEtat.Text = 'Choisissez un jeu dans la liste.'; return }
    $cfg = Resolve-FichierConfigJeu -Jeu $Jeu
    if (-not $cfg) {
        $script:UI.TxtJeuxConfigEtat.Text = ('Sauvegarde non disponible pour {0}. Jeux pris en charge : Cyberpunk 2077, Red Dead Redemption 2 et Forza Horizon 5 (et les fiches personnelles qui le prévoient).' -f $Jeu.Nom)
        return
    }
    if ($cfg.Aucun) { $script:UI.TxtJeuxConfigEtat.Text = ('Sauvegarde non disponible : emplacement des réglages inconnu pour la version « {0} » de ce jeu.' -f $Jeu.Plateforme); return }
    $sauvegardes = @(Get-SauvegardesJeu -Jeu $Jeu)
    foreach ($s in $sauvegardes) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $s.Libelle
        $ci.Tag = $s.Chemin
        [void]$script:UI.ComboJeuxSauvegardes.Items.Add($ci)
    }
    if ($sauvegardes.Count -gt 0) { $script:UI.ComboJeuxSauvegardes.SelectedIndex = 0 }
    $type = 'Fichier'
    if ($cfg.EstDossier) { $type = 'Dossier' }
    if ($cfg.Existe) {
        $script:UI.TxtJeuxConfigEtat.Text = ("{0} de réglages : {1}`nSauvegardes disponibles : {2} (dans {3})." -f $type, $cfg.Chemin, $sauvegardes.Count, (Get-DossierSauvegardesJeu -Jeu $Jeu))
        $script:UI.BtnJeuxSauverReglages.IsEnabled = $true
        $script:UI.BtnJeuxOuvrirConfig.IsEnabled = $true
        $script:UI.BtnJeuxRestaurerReglages.IsEnabled = ($sauvegardes.Count -gt 0)
    } else {
        $script:UI.TxtJeuxConfigEtat.Text = ("{0} de réglages introuvable : {1}`nLancez le jeu une fois et changez un réglage pour le créer, puis revenez ici. Boutons désactivés en attendant." -f $type, $cfg.Chemin)
    }
}

function Backup-ReglagesJeuSelectionne {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { Show-Message 'Choisissez d’’abord un jeu dans la liste.'; return }
    if ($script:AutreCompte) { Show-Message $script:TexteAutreCompteJeux -Avertissement; return }
    $cfg = Resolve-FichierConfigJeu -Jeu $jeu
    if ((-not $cfg) -or (-not $cfg.Existe)) { Show-Message 'Fichier de réglages introuvable pour ce jeu : rien à sauvegarder. Lancez le jeu une fois, changez un réglage, puis recommencez.' -Avertissement; return }
    $dest = Backup-ReglagesJeu -Jeu $jeu -Config $cfg
    Write-Journal ('Réglages de {0} sauvegardés : {1}' -f $jeu.Nom, $dest)
    Update-PanneauReglagesJeu -Jeu $jeu
    Show-Message ("Réglages sauvegardés (copie seule, rien n’a été modifié dans le jeu).`n`nCopie : {0}`n`nPour revenir à cet état plus tard : jeu fermé, choisissez cette sauvegarde puis « Restaurer cette sauvegarde »." -f $dest)
}

function Restore-ReglagesJeuSelectionne {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { Show-Message 'Choisissez d’’abord un jeu dans la liste.'; return }
    if ($script:AutreCompte) { Show-Message $script:TexteAutreCompteJeux -Avertissement; return }
    $cfg = Resolve-FichierConfigJeu -Jeu $jeu
    if ((-not $cfg) -or (-not $cfg.Existe)) { Show-Message 'Fichier de réglages introuvable pour ce jeu : restauration impossible. Lancez le jeu une fois pour le recréer, puis recommencez.' -Avertissement; return }
    $ci = $script:UI.ComboJeuxSauvegardes.SelectedItem
    if ((-not $ci) -or (-not $ci.Tag)) { Show-Message 'Choisissez d''abord la sauvegarde à restaurer.'; return }
    $source = Join-Path ([string]$ci.Tag) (Split-Path -Path $cfg.Chemin -Leaf)
    if (-not (Test-Path -LiteralPath $source)) {
        Show-Message ('Cette sauvegarde ne contient pas « {0} » : restauration impossible. Choisissez une autre sauvegarde.' -f (Split-Path -Path $cfg.Chemin -Leaf)) -Avertissement
        return
    }
    $etat = Test-JeuEnCours -Jeu $jeu
    if ($etat.EnCours) { Show-Message ('{0} semble en cours d''exécution. Fermez le jeu, puis relancez la restauration.' -f $jeu.Nom) -Avertissement; return }
    $question = "Restaurer les réglages de {0} sauvegardés le {1} ?`n`nL’état actuel sera d’abord sauvegardé : vous pourrez y revenir avec le même bouton." -f $jeu.Nom, [string]$ci.Content
    if (-not $etat.Verifiable) { $question += "`n`nL’application ne peut pas vérifier que le jeu est fermé : fermez-le avant de continuer." }
    if (-not (Confirm-Action $question)) { return }
    $avant = Backup-ReglagesJeu -Jeu $jeu -Config $cfg -Suffixe 'avant_restauration'
    if ($cfg.EstDossier) {
        # Fichiers de la sauvegarde recopiés par-dessus ; aucun fichier n'est supprimé
        foreach ($enfant in @(Get-ChildItem -LiteralPath $source -Force -ErrorAction Stop)) {
            Copy-Item -LiteralPath $enfant.FullName -Destination $cfg.Chemin -Recurse -Force -ErrorAction Stop
        }
    } else {
        Copy-Item -LiteralPath $source -Destination $cfg.Chemin -Force -ErrorAction Stop
    }
    Write-Journal ('Réglages de {0} restaurés depuis {1} ; état précédent sauvegardé dans {2}' -f $jeu.Nom, [string]$ci.Tag, $avant)
    Update-PanneauReglagesJeu -Jeu $jeu
    Show-Message ("Réglages restaurés.`n`nL’état précédent a été sauvegardé dans :`n{0}`n`nPour l’annuler : choisissez la sauvegarde « état avant une restauration » la plus récente, puis « Restaurer cette sauvegarde »." -f $avant)
}

function Open-DossierConfigJeu {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { Show-Message 'Choisissez d’’abord un jeu dans la liste.'; return }
    if ($script:AutreCompte) { Show-Message $script:TexteAutreCompteJeux -Avertissement; return }
    $cfg = Resolve-FichierConfigJeu -Jeu $jeu
    if ((-not $cfg) -or (-not $cfg.Existe)) { Show-Message 'Fichier de réglages introuvable pour ce jeu. Lancez le jeu une fois, changez un réglage, puis recommencez.' -Avertissement; return }
    if ($cfg.EstDossier) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $cfg.Chemin) }
    else { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $cfg.Chemin) }
}

# ---------- Fiche affichée au lancement d'un jeu détecté (minuterie légère, désactivée par défaut) ----------
function Update-SurveillanceIndexJeux {
    $prefixes = @()
    $exes = @{}
    for ($i = 0; $i -lt @($script:JeuxDetectes).Count; $i++) {
        $j = $script:JeuxDetectes[$i]
        $d = [string]$j.Dossier
        if (Test-DossierSurveillableJeu $d) { $prefixes += @{ Prefixe = ($d.TrimEnd('\').ToLowerInvariant() + '\'); Index = $i } }
        foreach ($exe in @(Get-ExecutablesFicheJeu -Fiche $j.Fiche)) { if (-not $exes.ContainsKey($exe)) { $exes[$exe] = $i } }
    }
    # Dossier le plus précis d'abord
    $script:JeuxPrefixesSurveilles = @($prefixes | Sort-Object -Property { $_.Prefixe.Length } -Descending)
    $script:JeuxExecutablesSurveilles = $exes
}

# Index du jeu détecté auquel appartient un processus, -1 sinon (nom d'exécutable de la fiche, puis dossier du jeu)
function Find-JeuProcessus {
    param([System.Diagnostics.Process]$Processus)
    $nomExe = Get-NomNormalise ($Processus.ProcessName + '.exe')
    if ($script:JeuxExecutablesSurveilles.ContainsKey($nomExe)) { return [int]$script:JeuxExecutablesSurveilles[$nomExe] }
    if (@($script:JeuxPrefixesSurveilles).Count -eq 0) { return -1 }
    $chemin = $null
    try { $chemin = $Processus.MainModule.FileName } catch { }
    if (-not $chemin) { return -1 }
    $c = $chemin.ToLowerInvariant()
    foreach ($p in $script:JeuxPrefixesSurveilles) {
        if ($c.StartsWith($p.Prefixe, [StringComparison]::Ordinal)) { return [int]$p.Index }
    }
    return -1
}

function Show-FicheJeuLance {
    param([int]$Index, [string]$NomProcessus)
    $jeu = $script:JeuxDetectes[$Index]
    $item = $null
    foreach ($it in @($script:UI.GrilleJeux.ItemsSource)) { if ([string]$it.Id -eq [string]$Index) { $item = $it; break } }
    if (-not $item) { return }
    Write-Journal ('Jeu lancé détecté : {0} (processus {1}). Fiche affichée dans l''onglet Jeux.' -f $jeu.Nom, $NomProcessus)
    # La fenêtre n'est pas ramenée au premier plan : le jeu garde la main
    $script:UI.Onglets.SelectedItem = $script:UI.OngletJeux
    $script:UI.TabJeuxDetail.SelectedIndex = 0
    if ([object]::ReferenceEquals($script:UI.GrilleJeux.SelectedItem, $item)) { Show-FicheSelectionnee }
    else { $script:UI.GrilleJeux.SelectedItem = $item }
    $script:UI.GrilleJeux.ScrollIntoView($item)
}

# Un passage de la minuterie : seuls les processus apparus depuis le passage précédent sont examinés
function Invoke-SurveillanceJeux {
    # Suspendue pendant les tâches de fond, sauf pendant la mesure d'une session de jeu (c'est justement le moment où un jeu démarre)
    if ($script:Tache -and (-not ($script:MesNomTacheSession -and ($script:Tache.Nom -eq $script:MesNomTacheSession)))) { return }
    if (@($script:JeuxDetectes).Count -eq 0) { return }
    $procs = $null
    try {
        $ignores = Get-ProcessusIgnoresJeux
        $procs = [System.Diagnostics.Process]::GetProcesses()
        $vivants = New-Object 'System.Collections.Generic.HashSet[int]'
        $aExaminer = New-Object 'System.Collections.Generic.List[System.Diagnostics.Process]'
        foreach ($p in $procs) {
            [void]$vivants.Add($p.Id)
            if (-not $script:JeuxPidsVus.Add($p.Id)) { continue }
            if (($p.Id -le 4) -or ($p.SessionId -ne $script:JeuxSessionCourante)) { continue }
            if ($ignores.Contains($p.ProcessName)) { continue }
            if ($aExaminer.Count -lt $script:JeuxMaxProcessusParPassage) { $aExaminer.Add($p) }
        }
        $script:JeuxPidsVus.IntersectWith($vivants)
        foreach ($p in $aExaminer) {
            $index = Find-JeuProcessus -Processus $p
            if ($index -ge 0) { Show-FicheJeuLance -Index $index -NomProcessus $p.ProcessName; break }
        }
    } catch {
        Write-Journal ('Fiche au lancement d''un jeu arrêtée après une erreur : ' + $_.Exception.Message)
        $script:JeuxInitEnCours = $true
        try { $script:UI.ChkJeuxFicheAuto.IsChecked = $false } finally { $script:JeuxInitEnCours = $false }
        if ($script:MinuterieJeux) { $script:MinuterieJeux.Stop() }
    } finally {
        if ($procs) { foreach ($p in $procs) { try { $p.Dispose() } catch { } } }
    }
}

function Set-SurveillanceJeux {
    param([bool]$Actif)
    # Choix mémorisé dans mes_jeux.json, sauf pendant le rétablissement de ce choix au démarrage
    if (-not $script:JeuxInitEnCours) {
        $script:JeuxFicheAuto = $Actif
        try { Save-NotesJeux } catch { Write-Journal ('Choix « fiche au lancement » non enregistré : ' + $_.Exception.Message) }
    }
    if (-not $Actif) {
        if ($script:MinuterieJeux) { $script:MinuterieJeux.Stop() }
        Write-Journal 'Fiche au lancement d''un jeu : désactivée.'
        return
    }
    if (-not $script:MinuterieJeux) {
        $script:MinuterieJeux = New-Object System.Windows.Threading.DispatcherTimer
        $script:MinuterieJeux.Interval = [TimeSpan]::FromSeconds([Math]::Max(20, [int]$script:JeuxIntervalleSurveillanceS))
        $script:MinuterieJeux.add_Tick({ Invoke-SurveillanceJeux })
    }
    [void](Get-ProcessusIgnoresJeux)
    $script:JeuxSessionCourante = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    # Processus déjà lancés : ignorés ; seul un jeu qui démarre ensuite affiche sa fiche
    $script:JeuxPidsVus.Clear()
    $procs = [System.Diagnostics.Process]::GetProcesses()
    try { foreach ($p in $procs) { [void]$script:JeuxPidsVus.Add($p.Id) } }
    finally { foreach ($p in $procs) { try { $p.Dispose() } catch { } } }
    $script:MinuterieJeux.Start()
    Write-Journal ('Fiche au lancement d''un jeu : activée (vérification toutes les {0} s, suspendue pendant les tâches de fond).' -f [int]$script:MinuterieJeux.Interval.TotalSeconds)
}

# Démarrage du module : base externe, notes, choix « fiche au lancement » (léger, aucun accès réseau)
function Initialize-ModuleJeux {
    try { Import-FichesJeuxExternes } catch { Write-Journal ('Base de fiches externe non chargée : ' + $_.Exception.Message) }
    Read-NotesJeux
    Update-PanneauNotesJeu -Jeu $null
    Update-PanneauReglagesJeu -Jeu $null
    if ($script:JeuxFicheAuto) {
        $script:JeuxInitEnCours = $true
        try { $script:UI.ChkJeuxFicheAuto.IsChecked = $true } finally { $script:JeuxInitEnCours = $false }
    }
}

# ---------- ROG Ally Life (rogallylife.com) ----------
# Liens ouverts par l'Explorateur : le navigateur démarre avec les droits normaux, pas en administrateur
function Open-JeuxLien {
    param([string]$Adresse)
    if (-not $Adresse) { return }
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"{0}"' -f $Adresse) -ErrorAction Stop }
    catch { Start-Process $Adresse }
    Write-Journal ('Ouverture : ' + $Adresse)
}

# Nom du jeu nettoyé pour la recherche (symboles, éditions), puis variantes plus courtes
function Get-RalRequetes {
    param([string]$Nom)
    $n = [string]$Nom
    $n = $n -replace '[™®©]', ''
    $n = $n -replace '\([^)]*\)|\[[^\]]*\]', ' '
    $n = $n -replace '(?i)\b(standard|deluxe|ultimate|gold|premium|complete|definitive|digital|enhanced|anniversary|game of the year|goty)\s+edition\b', ' '
    $n = $n -replace '(?i)\b(for windows|windows edition|pc edition)\b', ' '
    $n = ($n -replace '\s+', ' ').Trim(' ', '-', ':')
    $liste = New-Object System.Collections.Generic.List[string]
    if ($n) { $liste.Add($n) }
    $court = ($n -split '\s*[:–—]\s*|\s+-\s+')[0].Trim()
    if ($court -and ($court -ne $n)) { $liste.Add($court) }
    $mots = @($court -split ' ' | Where-Object { $_ })
    if ($mots.Count -ge 4) { $liste.Add(($mots[0..2] -join ' ')) }
    return @($liste | Select-Object -Unique)
}

function Update-PanneauRal {
    param($Jeu)
    $script:RalPages = @()
    $script:UI.GrilleJeuxRal.ItemsSource = $null
    $script:UI.BtnJeuxRalOuvrir.IsEnabled = $false
    if ($Jeu) {
        $script:UI.TxtJeuxRalRecherche.Text = (@(Get-RalRequetes -Nom $Jeu.Nom) | Select-Object -First 1)
        $script:UI.TxtJeuxRalEtat.Text = 'Appuyez sur « Chercher » pour trouver la page de ce jeu.'
    } else {
        $script:UI.TxtJeuxRalEtat.Text = 'Saisissez le nom d’’un jeu, puis appuyez sur « Chercher ».'
    }
}

# $Ouvrir : ouvre directement la meilleure page (réglages du jeu, Xbox Ally X en priorité)
function Start-RalRecherche {
    param([string]$Texte, [bool]$Ouvrir = $false)
    $Texte = ([string]$Texte).Trim()
    if (-not $Texte) { Show-Message 'Saisissez le nom du jeu à chercher.'; return }
    $requetes = @(Get-RalRequetes -Nom $Texte)
    if ($requetes.Count -eq 0) { $requetes = @($Texte) }
    # Cle : jeu sélectionné au moment de la demande (les résultats d'un jeu qui n'est plus sélectionné n'ouvrent rien)
    $entree = @{ Requetes = $requetes; Noms = $requetes; Ouvrir = $Ouvrir; Texte = $Texte; Cle = $script:RalJeuAffiche }
    # Tâche de fond en cours (mesure d'une session : jusqu'à 4 h) : la recherche du site s'ouvre tout de suite
    if ($script:Tache -and $Ouvrir) {
        $adresse = $script:RalAdresseRecherche -f [Uri]::EscapeDataString($requetes[0])
        $script:UI.TxtJeuxRalEtat.Text = 'Tâche « ' + $script:Tache.Nom + ' » en cours : la recherche de « ' + $requetes[0] + ' » s''ouvre directement sur le site.'
        Open-JeuxLien $adresse
        return
    }
    $script:UI.TxtJeuxRalEtat.Text = 'Recherche de « ' + $Texte + ' » sur rogallylife.com...'
    # Recherche en attente : la dernière demande remplace la précédente (une seule recherche mise en file)
    $dejaEnFile = ($null -ne $script:RalEntreeEnAttente)
    $script:RalEntreeEnAttente = $entree
    if ($script:Tache) {
        $script:UI.TxtJeuxRalEtat.Text = 'Recherche de « ' + $Texte + ' » en attente de la fin de la tâche « ' + $script:Tache.Nom + ' ».'
        if (-not $dejaEnFile) { Add-TacheEnAttente { Start-RalRechercheEnAttente } }
    } elseif (-not $dejaEnFile) { Start-RalRechercheEnAttente }
}

function Start-RalRechercheEnAttente {
    $entree = $script:RalEntreeEnAttente
    $script:RalEntreeEnAttente = $null
    if (-not $entree) { return }
    $ok = Start-Tache -Nom 'Recherche sur ROG Ally Life' -Entree $entree -Code '$Sync.Resultat = Find-RalPages -Requetes $Entree.Requetes -NomsJeu $Entree.Noms; $Sync.Resultat.Entree = $Entree' -ALaFin { Show-RalResultats -Resultat $Sync.Resultat }
    if (-not $ok) { $script:UI.TxtJeuxRalEtat.Text = 'Recherche non lancée : une autre tâche est en cours. Attendez sa fin, puis appuyez sur « Chercher ».' }
}

function Show-RalResultats {
    param($Resultat)
    if (-not $Resultat) { $script:UI.TxtJeuxRalEtat.Text = 'Recherche interrompue.'; return }
    $entree = $Resultat.Entree
    $texte = [string]$entree.Texte
    $adresseSite = $script:RalAdresseRecherche -f [Uri]::EscapeDataString($texte)
    # Jeu changé pendant la recherche : résultats affichés pour information, rien n'est ouvert
    $perime = ([string]$entree.Cle -ne [string]$script:RalJeuAffiche)
    $prefixe = ''
    if ($perime) { $prefixe = 'Résultats pour « ' + $texte + ' » (recherche lancée avant le changement de jeu). ' }
    if (-not $Resultat.Ok) {
        Write-Journal ('ROG Ally Life : recherche impossible (' + $Resultat.Erreur + ').')
        if ($perime) { $script:UI.TxtJeuxRalEtat.Text = $prefixe + 'Le site n''a pas répondu à la recherche automatique.'; return }
        $script:UI.TxtJeuxRalEtat.Text = 'Le site n''a pas répondu à la recherche automatique (' + $Resultat.Erreur + '). La recherche du site s''ouvre dans le navigateur.'
        Open-JeuxLien $adresseSite
        return
    }
    $script:RalPages = @($Resultat.Pages)
    $items = New-Object System.Collections.Generic.List[object]
    $i = 0
    foreach ($p in $script:RalPages) {
        $item = New-Object OptimiseurPC.Item
        $item.Id = [string]$i
        $item.Nom = $p.Titre
        $item.Source = $p.Appareil
        if ($p.Date) { $item.Info = $p.Date.ToString('dd/MM/yyyy') } else { $item.Info = '' }
        $item.Chemin = $p.Lien
        $items.Add($item)
        $i++
    }
    $script:UI.GrilleJeuxRal.ItemsSource = @($items.ToArray())
    $meilleure = @($script:RalPages | Where-Object { $_.Correspond -and $_.Reglages }) | Select-Object -First 1
    if ($meilleure) {
        for ($k = 0; $k -lt $script:RalPages.Count; $k++) { if ($script:RalPages[$k].Lien -eq $meilleure.Lien) { $script:UI.GrilleJeuxRal.SelectedIndex = $k; break } }
        $script:UI.TxtJeuxRalEtat.Text = $prefixe + ('{0} page(s) trouvée(s). Page retenue : {1}{2}.' -f $script:RalPages.Count, $meilleure.Titre, $(if ($meilleure.Rang -ne 1) { ' (aucune page propre à la Xbox Ally X : réglages d''un modèle voisin, à adapter)' } else { '' }))
        if ($entree.Ouvrir -and (-not $perime)) { Open-JeuxLien $meilleure.Lien }
    } elseif ($script:RalPages.Count -gt 0) {
        $script:UI.TxtJeuxRalEtat.Text = $prefixe + ('{0} page(s) trouvée(s), aucune n''est la page de réglages de « {1} » lui-même (suite, autre jeu de la série ou autre sujet). Choisissez une page dans la liste ou utilisez « Rechercher sur le site ».' -f $script:RalPages.Count, $texte)
    } else {
        $script:UI.TxtJeuxRalEtat.Text = $prefixe + 'Aucune page trouvée pour « ' + $texte + ' ». Le jeu n''est peut-être pas encore couvert : essayez un nom plus court ou « Voir la liste des jeux Xbox Ally X ».'
        if ($entree.Ouvrir -and (-not $perime)) { Open-JeuxLien $adresseSite }
    }
    if ($Resultat.Erreur) { Write-Journal ('ROG Ally Life : requête suivante impossible (' + $Resultat.Erreur + '), pages déjà trouvées conservées.') }
    Write-Journal ('ROG Ally Life : « {0} » : {1} page(s), recherche « {2} ».' -f $texte, $script:RalPages.Count, $Resultat.Requete)
}

function Open-RalPageSelectionnee {
    $item = $script:UI.GrilleJeuxRal.SelectedItem
    if ($item -and $item.Chemin) { Open-JeuxLien $item.Chemin }
}

# Bouton de la barre de l'onglet : recherche du jeu sélectionné et ouverture directe de sa page
function Invoke-RalJeuSelectionne {
    $jeu = Get-JeuSelectionne
    $script:UI.TabJeuxDetail.SelectedItem = $script:UI.OngletJeuxRal
    if (-not $jeu) { Show-Message 'Choisissez d’’abord un jeu dans la liste, ou saisissez son nom dans le sous-onglet « ROG Ally Life ».'; return }
    $script:UI.TxtJeuxRalRecherche.Text = (@(Get-RalRequetes -Nom $jeu.Nom) | Select-Object -First 1)
    Start-RalRecherche -Texte $jeu.Nom -Ouvrir $true
}
