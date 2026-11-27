# ---------- Module Mesure : fonctions d'interface (fil de l'interface uniquement) ----------
# Niveau ('ok', 'attention', 'alerte', 'neutre') -> couleur nommée du thème ($script:MesCouleurs), pinceau figé par Get-Pinceau
function Set-MesCouleur {
    param($Controle, [string]$Niveau)
    $code = $script:MesCouleurs[$Niveau]
    if (-not $code) { $code = $script:MesCouleurs['neutre'] }
    $Controle.Foreground = Get-Pinceau ([string]$code)
}

# Ouvre un dossier du module dans l'Explorateur (créé s'il manque), en sélectionnant un fichier si possible
function Open-MesDossier {
    param([string]$Dossier, [string]$Selection)
    if (-not (Test-Path -LiteralPath $Dossier)) { [void](New-Item -ItemType Directory -Path $Dossier -Force) }
    if ($Selection -and (Test-Path -LiteralPath $Selection)) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $Selection) }
    else { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $Dossier) }
}

function Get-MesHorodatage {
    return (Get-Date).ToString('yyyy-MM-dd_HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture)
}

# ---------- Réglages du module (petit fichier JSON) ----------
function Read-MesReglages {
    $r = @{ AsusActif = $false }
    try {
        if (Test-Path -LiteralPath $script:MesFichierReglages) {
            $j = (Get-Content -LiteralPath $script:MesFichierReglages -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($j -and ($null -ne $j.AsusActif)) { $r.AsusActif = [bool]$j.AsusActif }
        }
    } catch { Write-Journal ('Réglages du module Mesure illisibles, valeurs par défaut utilisées (' + $_.Exception.Message + ').') }
    return $r
}

function Save-MesReglages {
    $json = @{ AsusActif = [bool]$script:AsusActif } | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($script:MesFichierReglages, $json, [Text.Encoding]::UTF8)
}

# ---------- Chargement de l'onglet (première ouverture) ----------
function Initialize-MesOnglet {
    $reglages = Read-MesReglages
    $script:AsusActif = [bool]$reglages.AsusActif
    $script:UI.ChkAsusActiver.IsChecked = $script:AsusActif
    Update-AsusEtat
    Update-MesListeSessions
    Initialize-MesDurees
    Update-MesPresentMon
    Update-MesListeProcessus
    Update-MesPasses
    $script:UI.TxtStoAlerte.Text = 'Appuyez sur « Lire les lecteurs » pour afficher le tableau.'
    Set-MesCouleur $script:UI.TxtStoAlerte 'neutre'
    if (@($script:MesErreursCompilation).Count -gt 0) {
        Write-Journal ('Module Mesure : composant(s) non compilé(s), fonctions concernées indisponibles : ' + (@($script:MesErreursCompilation) -join ' | '))
    }
    # Essai avant / après : en dernier, pour qu'une erreur de lecture d'un ancien essai n'empêche pas le reste de l'onglet
    try { Initialize-MesEssai } catch { Write-Journal ('Essai avant / après : chargement impossible (' + $_.Exception.Message + ').') }
}

# ---------- Relevé technique ----------
function Start-RelReleve {
    $jeuxParLecteur = @{}
    foreach ($j in @($script:JeuxDetectes)) {
        $l = Get-StoLettreJeu -Jeu $j
        if (-not $l) { $l = '?' }
        $jeuxParLecteur[$l] = 1 + [int]$jeuxParLecteur[$l]
    }
    $entree = @{
        Version = [string]$script:AppVersion; Dossier = $script:RelDossierReleves; DossierDonnees = $script:DossierDonnees
        DossierMesures = $script:MesDossierMesures; DossierRapports = $script:DiagDossierRapports; DossierOutils = $script:MesDossierOutils
        FichierDebits = $script:StoFichierDebits; FichierChargeur = $script:StoFichierChargeur; FichierAsus = $script:AsusFichierLectures
        AutreCompte = [bool]$script:AutreCompte; SidSession = [string](Get-SidSessionInteractive)
        ModeConsole = [bool]$script:ModeConsole; EstConsole = [bool]$script:Appareil.EstConsole; Modele = [string]$script:Appareil.Modele
        Onglets = @($script:OngletsCharges.Keys | ForEach-Object { [string]$_ }); NbJeux = @($script:JeuxDetectes).Count
        JeuxParLecteur = ((@($jeuxParLecteur.Keys | Sort-Object | ForEach-Object { '{0}: {1}' -f $_, $jeuxParLecteur[$_] })) -join ', ')
        AsusActif = [bool]$script:AsusActif; ErreursCompilation = @($script:MesErreursCompilation)
    }
    $ok = Start-Tache -Nom 'Relevé technique' -Code 'Get-RelReleveTechnique -Entree $Entree' -Entree $entree -ALaFin { Show-RelResultat }
    if ($ok) {
        $script:UI.TxtRelEtat.Text = 'Relevé en cours (une à trois minutes). Vous pouvez suivre son avancement dans le journal.'
        Set-MesCouleur $script:UI.TxtRelEtat 'neutre'
    }
}

function Show-RelResultat {
    $r = $Sync.Resultat
    if ((-not ($r -is [hashtable])) -or (-not $r.Fichier)) {
        $script:UI.TxtRelEtat.Text = 'Le relevé n''a pas pu être enregistré.' + $script:MesTexteReessayer
        Set-MesCouleur $script:UI.TxtRelEtat 'alerte'
        return
    }
    $script:RelDernierFichier = [string]$r.Fichier
    $script:UI.TxtRelEtat.Text = ('Relevé enregistré : {0} ({1}). Relisez-le avant de l''envoyer et répondez aux questions de sa dernière partie.' -f $r.Fichier, (Format-Taille ([double]$r.Octets)))
    Set-MesCouleur $script:UI.TxtRelEtat 'ok'
}

function Copy-RelChemin {
    $chemin = $script:RelDernierFichier
    if (-not $chemin) {
        # Aucun relevé pendant cette séance : le plus récent du dossier, sinon le dossier lui-même
        $chemin = $script:RelDossierReleves
        if (Test-Path -LiteralPath $script:RelDossierReleves) {
            $dernier = @(Get-ChildItem -LiteralPath $script:RelDossierReleves -Filter 'releve_*.txt' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending | Select-Object -First 1)
            if ($dernier.Count -gt 0) { $chemin = $dernier[0].FullName }
        }
    }
    Set-PressePapiers $chemin
    Write-Journal ('Chemin copié dans le presse-papiers : ' + $chemin)
}

# ---------- Mesure d'une session ----------
function Start-MesSession {
    if ($script:MesSessionEnCours) { Show-Message 'Une mesure est déjà en cours.'; return }
    if ($script:Tache) { Show-Message ('Une tâche est déjà en cours : {0}. Attendez sa fin avant de démarrer la mesure.' -f $script:Tache.Nom) -Avertissement; return }
    $texte = "La mesure relève toutes les 2 secondes les zones thermiques, le processeur, la mémoire et la batterie, et toutes les 10 secondes l'occupation du circuit graphique (lecture plus coûteuse), jusqu'à ce que vous appuyiez sur « Terminer » (4 heures au plus).`n`nPendant la mesure, les autres fonctions qui travaillent en arrière-plan (relevé, rapports, vérification du chargeur, test de débit, PresentMon) sont refusées jusqu'à la fin de la mesure : l'application n'exécute qu'une tâche de fond à la fois. La détection des jeux lancés continue."
    if ($script:AsusActif) { $texte += "`n`nOption Capteurs ASUS active : la température et les ventilateurs ASUS seront aussi relevés (toutes les 6 secondes, lecture seule)." }
    if (-not (Confirm-Action ($texte + "`n`nDémarrer la mesure ?"))) { return }
    $fichier = Join-Path $script:MesDossierMesures ('session_{0}.csv' -f (Get-MesHorodatage))
    $Sync.MesArret = $false
    $Sync.MesDirect = ''
    $entree = @{ Fichier = $fichier; Intervalle = $script:MesIntervalleSession; DureeMax = $script:MesDureeMaxSession; AsusActif = [bool]$script:AsusActif; AsusPeriode = $script:MesAsusPeriode }
    $ok = Start-Tache -Nom $script:MesNomTacheSession -Code 'Invoke-MesSession -Entree $Entree' -Entree $entree -ALaFin { Complete-MesSession }
    if (-not $ok) { return }
    $script:MesSessionEnCours = $true
    $script:MesFichierSessionCourant = $fichier
    $script:MesDebutSession = Get-Date
    $script:UI.BtnMesDemarrer.IsEnabled = $false
    $script:UI.BtnMesTerminer.IsEnabled = $true
    $script:UI.TxtMesEtat.Text = 'Mesure démarrée : lancez le jeu, puis revenez appuyer sur « Terminer ».'
    Set-MesCouleur $script:UI.TxtMesEtat 'ok'
    $script:UI.TxtMesDirect.Text = ''
    if (-not $script:MesMinuterie) {
        $script:MesMinuterie = New-Object System.Windows.Threading.DispatcherTimer
        $script:MesMinuterie.Interval = [TimeSpan]::FromSeconds(1)
        # Le corps de Update-MesDirect est entièrement protégé (try/catch) : pas de boîte de message répétée chaque seconde
        $script:MesMinuterie.Add_Tick({ Update-MesDirect })
    }
    $script:MesMinuterie.Start()
}

function Stop-MesSession {
    if (-not $script:MesSessionEnCours) { return }
    # La tâche n'est plus en cours (annulée, minuterie d'affichage arrêtée) : remise en état directe
    if (-not ($script:Tache -and ($script:Tache.Nom -eq $script:MesNomTacheSession))) { Complete-MesSession; return }
    $Sync.MesArret = $true
    $script:UI.BtnMesTerminer.IsEnabled = $false
    $script:UI.TxtMesEtat.Text = 'Arrêt demandé : enregistrement du dernier relevé et calcul du résumé...'
    Set-MesCouleur $script:UI.TxtMesEtat 'neutre'
}

# Minuterie de l'interface : affiche le dernier relevé ; détecte aussi une mesure annulée (bouton « Annuler la tâche »)
function Update-MesDirect {
    try {
        if (-not $script:MesSessionEnCours) {
            if ($script:MesMinuterie) { $script:MesMinuterie.Stop() }
            return
        }
        $enCours = $script:Tache -and ($script:Tache.Nom -eq $script:MesNomTacheSession)
        if (-not $enCours) { Complete-MesSession; return }
        if (-not $Sync.MesArret) {
            $duree = (Get-Date) - $script:MesDebutSession
            $script:UI.TxtMesEtat.Text = ('Mesure en cours depuis {0} h {1:00} min {2:00} s. Appuyez sur « Terminer » à la fin de la partie.' -f [math]::Floor($duree.TotalHours), $duree.Minutes, $duree.Seconds)
        }
        $direct = [string]$Sync.MesDirect
        if ($direct) { $script:UI.TxtMesDirect.Text = $direct }
    } catch {
        if ($script:MesMinuterie) { $script:MesMinuterie.Stop() }
        Write-Journal ('Mesure : affichage en direct interrompu (' + $_.Exception.Message + '). La mesure continue.')
    }
}

# Fin de mesure (normale ou annulée) : boutons, résumé, liste des sessions. Exécutée une seule fois.
function Complete-MesSession {
    if (-not $script:MesSessionEnCours) { return }
    $script:MesSessionEnCours = $false
    if ($script:MesMinuterie) { $script:MesMinuterie.Stop() }
    $script:UI.BtnMesDemarrer.IsEnabled = $true
    $script:UI.BtnMesTerminer.IsEnabled = $false
    $fichier = $script:MesFichierSessionCourant
    $r = $Sync.Resultat
    $resume = ''
    if (($r -is [hashtable]) -and $r.Resume -and ([string]$r.Fichier -eq [string]$fichier)) {
        $resume = [string]$r.Resume
        $script:UI.TxtMesEtat.Text = ('Mesure terminée : {0} relevé(s) enregistrés dans {1}.' -f $r.Releves, $fichier)
        Set-MesCouleur $script:UI.TxtMesEtat 'ok'
    } elseif ($fichier -and (Test-Path -LiteralPath $fichier)) {
        $script:UI.TxtMesEtat.Text = 'Mesure interrompue. Les relevés déjà enregistrés sont conservés et résumés ci-dessous : ' + $fichier
        Set-MesCouleur $script:UI.TxtMesEtat 'attention'
        try { $resume = Get-MesResumeSession -Fichier $fichier } catch { $resume = 'Résumé impossible : ' + $_.Exception.Message }
    } else {
        $script:UI.TxtMesEtat.Text = 'Mesure interrompue avant le premier relevé : aucun fichier enregistré.'
        Set-MesCouleur $script:UI.TxtMesEtat 'attention'
    }
    if ($resume) { $script:UI.TxtMesResume.Text = $resume }
    Update-MesListeSessions
}

function Update-MesListeSessions {
    $fichiers = @()
    if (Test-Path -LiteralPath $script:MesDossierMesures) {
        $fichiers = @(Get-ChildItem -LiteralPath $script:MesDossierMesures -Filter 'session_*.csv' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending)
    }
    $combos = @($script:UI.ComboMesSessionA, $script:UI.ComboMesSessionB)
    foreach ($combo in $combos) { $combo.Items.Clear() }
    foreach ($f in $fichiers) {
        foreach ($combo in $combos) {
            # Un élément WPF ne peut appartenir qu'à une seule liste : un élément par liste
            $ci = New-Object System.Windows.Controls.ComboBoxItem
            $ci.Content = ('{0}   ({1})' -f $f.Name, (Format-Taille ([double]$f.Length)))
            $ci.Tag = $f.FullName
            [void]$combo.Items.Add($ci)
        }
    }
    if ($fichiers.Count -ge 1) { $script:UI.ComboMesSessionB.SelectedIndex = 0; $script:UI.ComboMesSessionA.SelectedIndex = 0 }
    if ($fichiers.Count -ge 2) { $script:UI.ComboMesSessionA.SelectedIndex = 1 }
    if ($fichiers.Count -eq 0) { $script:UI.TxtMesComparaison.Text = 'Aucune session enregistrée pour l''instant.' }
    else { $script:UI.TxtMesComparaison.Text = ('{0} session(s) enregistrée(s). Par défaut : A = l''avant-dernière, B = la dernière.' -f $fichiers.Count) }
}

function Format-MesEcartTexte {
    param($Ecart)
    if ($null -eq $Ecart) { return 'n.d.' }
    $d = [double]$Ecart
    $t = $d.ToString('+0.0;-0.0;0.0') + ' %'
    if ([math]::Abs($d) -lt 3) { $t += ' (non significatif)' }
    return $t
}

function Show-MesComparaison {
    $a = $script:UI.ComboMesSessionA.SelectedItem
    $b = $script:UI.ComboMesSessionB.SelectedItem
    if ((-not $a) -or (-not $b)) { Show-Message 'Choisissez deux sessions (A et B).'; return }
    if ([string]$a.Tag -eq [string]$b.Tag) { Show-Message 'Choisissez deux sessions différentes.'; return }
    $c = Get-MesComparaison -FichierA ([string]$a.Tag) -FichierB ([string]$b.Tag)
    $items = @(foreach ($l in @($c.Lignes)) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = [string]$l.Libelle
        $item.Description = Format-MesAffichage $l.MedA
        $item.Etat = Format-MesAffichage $l.MedB
        $item.Info = Format-MesEcartTexte $l.EcartMed
        $item.Avis = Format-MesAffichage $l.MaxA
        $item.Source = Format-MesAffichage $l.MaxB
        $item.Cle = Format-MesEcartTexte $l.EcartMax
        $item
    })
    $script:UI.GrilleMesComparaison.ItemsSource = @($items)
    $texte = ('A : {0} ({1}, {2} relevés). B : {3} ({4}, {5} relevés).' -f [IO.Path]::GetFileName([string]$a.Tag), (Format-MesDuree $c.DureeA), $c.NA, [IO.Path]::GetFileName([string]$b.Tag), (Format-MesDuree $c.DureeB), $c.NB)
    if ((-not [double]::IsNaN($c.DureeA)) -and (-not [double]::IsNaN($c.DureeB)) -and ([math]::Max($c.DureeA, $c.DureeB) -gt 0)) {
        if ([math]::Abs($c.DureeA - $c.DureeB) / [math]::Max($c.DureeA, $c.DureeB) -gt 0.2) { $texte += ' Attention : durées très différentes, la comparaison des maximums et des températures est moins fiable.' }
    }
    $script:UI.TxtMesComparaison.Text = $texte
    Write-Journal ('Comparaison de sessions : ' + $texte)
}

# ---------- Images par seconde : journal AMD ----------
function Start-MesAnalyseAmd {
    param([string]$Fichier)
    if (-not $Fichier) { $Fichier = Find-MesJournalAmd }
    if (-not $Fichier) {
        $script:UI.TxtMesAmdResultat.Text = "Aucun journal (fichier .csv) trouvé dans les dossiers AMD\CN des comptes de cette console.`nVérifiez que l'enregistrement a bien été démarré puis arrêté dans AMD Software, ou choisissez le fichier avec « Choisir un fichier… » si vous avez changé le dossier d'enregistrement."
        return
    }
    $r = Get-MesAnalyseJournalAmd -Fichier $Fichier
    if ($r.Reconnu) {
        $script:UI.TxtMesAmdResultat.Text = [string]$r.Texte
        if ($null -ne $r.Moyenne) { Add-MesPasse -Source 'AMD Software' -Moyenne $r.Moyenne -BasUnPourCent $r.Bas1 -Fichier $Fichier }
        Write-Journal ('Journal AMD analysé : ' + $Fichier)
    } else {
        $script:UI.TxtMesAmdResultat.Text = ([string]$r.Texte + "`n`nFichier : " + $Fichier + "`nLigne d'en-tête : " + [string]$r.EnTete + "`n`nLe format de ce journal n'est pas encore connu de l'application. Créez un relevé technique (sous-onglet Relevé technique) : il contient la première ligne de ce fichier. Joignez si possible le fichier lui-même au relevé.")
        Write-Journal ('Journal AMD non reconnu : ' + $Fichier)
    }
}

function Select-MesFichierAmd {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Journal de performances d''AMD Software'
    $dlg.Filter = 'Journaux CSV (*.csv)|*.csv|Tous les fichiers (*.*)|*.*'
    $dernier = Find-MesJournalAmd
    if ($dernier) { $dlg.InitialDirectory = Split-Path -Path $dernier -Parent }
    elseif ($env:LOCALAPPDATA -and (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'AMD\CN'))) { $dlg.InitialDirectory = Join-Path $env:LOCALAPPDATA 'AMD\CN' }
    if ($dlg.ShowDialog($script:Fenetre)) { Start-MesAnalyseAmd -Fichier $dlg.FileName }
}

function Open-MesDossierAmd {
    $dernier = Find-MesJournalAmd
    if ($dernier) { Open-MesDossier -Dossier (Split-Path -Path $dernier -Parent) -Selection $dernier; return }
    $defaut = $null
    if ($env:LOCALAPPDATA) { $defaut = Join-Path $env:LOCALAPPDATA 'AMD\CN' }
    if ($defaut -and (Test-Path -LiteralPath $defaut)) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $defaut); return }
    Show-Message "Aucun dossier AMD\CN trouvé pour l'instant : il est créé par AMD Software au premier enregistrement."
}

# ---------- Passes (AMD ou PresentMon) ----------
function Add-MesPasse {
    param([string]$Source, $Moyenne, $BasUnPourCent, [string]$Fichier)
    [void]$script:MesPasses.Add(@{ Heure = Get-Date; Source = $Source; Moyenne = $Moyenne; Bas1 = $BasUnPourCent; Fichier = [IO.Path]::GetFileName($Fichier) })
    Update-MesPasses
}

function Update-MesPasses {
    $n = $script:MesPasses.Count
    if ($n -eq 0) { $script:UI.TxtMesPasses.Text = 'Aucune passe.'; return }
    $lignes = New-Object 'System.Collections.Generic.List[string]'
    for ($i = 0; $i -lt $n; $i++) {
        $p = $script:MesPasses[$i]
        $lignes.Add(('Passe {0} ({1:HH:mm}, {2}) : moyenne {3} fps ; 1 % bas {4} fps ; {5}' -f ($i + 1), $p.Heure, $p.Source, (Format-MesAffichage $p.Moyenne), (Format-MesAffichage $p.Bas1), $p.Fichier))
    }
    if ($n -ge 2) {
        $ecart = Get-MesEcart -A $script:MesPasses[$n - 2].Moyenne -B $script:MesPasses[$n - 1].Moyenne
        $lignes.Add('Écart de la dernière passe par rapport à la précédente (moyenne) : ' + (Format-MesEcartTexte $ecart))
    }
    if ($n -ge 3) {
        $moy = Get-MesStatistiques -Valeurs @($script:MesPasses[$n - 3].Moyenne, $script:MesPasses[$n - 2].Moyenne, $script:MesPasses[$n - 1].Moyenne)
        $bas = Get-MesStatistiques -Valeurs @($script:MesPasses[$n - 3].Bas1, $script:MesPasses[$n - 2].Bas1, $script:MesPasses[$n - 1].Bas1)
        $med = 'n.d.'
        $medBas = 'n.d.'
        if ($moy) { $med = Format-MesAffichage $moy.Mediane }
        if ($bas) { $medBas = Format-MesAffichage $bas.Mediane }
        $lignes.Add(('Médiane des trois dernières passes : moyenne {0} fps ; 1 % bas {1} fps (à comparer à la médiane de trois passes d''un autre réglage).' -f $med, $medBas))
    }
    $script:UI.TxtMesPasses.Text = ($lignes -join [Environment]::NewLine)
}

# ---------- Images par seconde : PresentMon (outil déposé par l'utilisateur) ----------
function Get-MesExePresentMon {
    if (-not (Test-Path -LiteralPath $script:MesDossierOutils)) { return $null }
    $f = @(Get-ChildItem -LiteralPath $script:MesDossierOutils -Filter 'PresentMon*.exe' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending)
    if ($f.Count -gt 0) { return $f[0].FullName }
    return $null
}

function Initialize-MesDurees {
    $combo = $script:UI.ComboMesPmDuree
    $combo.Items.Clear()
    foreach ($d in $script:MesDureesPresentMon) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = ('{0} min ({1} s)' -f ($d / 60), $d)
        $ci.Tag = $d
        [void]$combo.Items.Add($ci)
        if ($d -eq $script:MesDureePresentMonDefaut) { $combo.SelectedItem = $ci }
    }
}

function Update-MesPresentMon {
    $exe = Get-MesExePresentMon
    $actif = [bool]$exe
    $script:UI.ComboMesPmProcessus.IsEnabled = $actif
    $script:UI.ComboMesPmDuree.IsEnabled = $actif
    $script:UI.BtnMesPmLancer.IsEnabled = $actif
    if ($actif) {
        $script:UI.TxtMesPmEtat.Text = 'PresentMon est prêt (' + [IO.Path]::GetFileName($exe) + '). Lancez le jeu, choisissez-le dans la liste, puis appuyez sur « Lancer la capture ».'
        Set-MesCouleur $script:UI.TxtMesPmEtat 'ok'
    } else {
        $script:UI.TxtMesPmEtat.Text = ('PresentMon n’’est pas encore présent. Appuyez sur « Télécharger PresentMon (Intel) » : téléchargement vérifié, après votre accord. Vous pouvez aussi déposer vous-même l’’exécutable console (PresentMon*.exe) dans {0}, puis appuyer sur « Actualiser la liste ».' -f $script:MesDossierOutils)
        Set-MesCouleur $script:UI.TxtMesPmEtat 'neutre'
    }
    # Même information dans l'essai avant / après
    try { Update-MesEssaiPm } catch { }
}

# Processus ayant une fenêtre (jeux en cours), hors composants protégés de Windows.
# -Combo (facultatif) : liste à remplir ; par défaut celle de la carte PresentMon.
function Update-MesListeProcessus {
    param($Combo = $null)
    # Les noms de variables ne distinguent pas la casse : $combo est le paramètre $Combo
    if ($null -eq $combo) { $combo = $script:UI.ComboMesPmProcessus }
    $saisi = [string]$combo.Text
    $combo.Items.Clear()
    $vus = @{}
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.MainWindowHandle -ne [IntPtr]::Zero) -and ($script:ProcessusProteges -notcontains $_.ProcessName) } | Sort-Object -Property WorkingSet64 -Descending)) {
        $nom = $p.ProcessName + '.exe'
        if ($vus.ContainsKey($nom)) { continue }
        $vus[$nom] = $true
        [void]$combo.Items.Add($nom)
    }
    if ($saisi) { $combo.Text = $saisi }
    elseif ($combo.Items.Count -gt 0) { $combo.SelectedIndex = 0 }
}

function Start-MesPresentMon {
    $exe = Get-MesExePresentMon
    if (-not $exe) { Update-MesPresentMon; Show-Message ('PresentMon est introuvable dans {0}. Appuyez d’’abord sur « Télécharger PresentMon (Intel) ».' -f $script:MesDossierOutils) -Avertissement; return }
    $processus = ([string]$script:UI.ComboMesPmProcessus.Text).Trim()
    if (-not $processus) { Show-Message 'Choisissez ou saisissez le processus du jeu (par exemple jeu.exe).'; return }
    if ($processus -notmatch '(?i)\.exe$') { $processus += '.exe' }
    # Nom de fichier seul : aucun chemin ni guillemet (il est passé en argument à PresentMon)
    if ($processus -notmatch '^[^\\/:*?"<>|]+$') { Show-Message 'Nom de processus invalide : indiquez seulement le nom du fichier, par exemple jeu.exe.' -Avertissement; return }
    $duree = $script:MesDureePresentMonDefaut
    $sel = $script:UI.ComboMesPmDuree.SelectedItem
    if ($sel -and $sel.Tag) { $duree = [int]$sel.Tag }
    $texte = ("PresentMon (outil tiers d'Intel, licence MIT) va observer {0} pendant {1} secondes, sans fenêtre.`n`nAprès avoir confirmé, revenez tout de suite dans le jeu, sur la scène de test. Pendant la capture, les autres tâches de fond attendent.`n`nLancer la capture ?" -f $processus, $duree)
    if (-not (Confirm-Action $texte)) { return }
    $fichier = Join-Path $script:MesDossierMesures ('presentmon_{0}.csv' -f (Get-MesHorodatage))
    $entree = @{ Exe = $exe; Processus = $processus; Duree = $duree; Fichier = $fichier; NomSession = 'OptimiseurPC_PresentMon' }
    $ok = Start-Tache -Nom 'Capture PresentMon' -Code 'Invoke-MesPresentMon -Entree $Entree' -Entree $entree -ALaFin { Show-MesResultatPresentMon }
    if ($ok) { $script:UI.TxtMesPmResultat.Text = ('Capture en cours ({0} s) : revenez dans le jeu.' -f $duree) }
}

function Show-MesResultatPresentMon {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtMesPmResultat.Text = 'Aucun résultat.' + $script:MesTexteReessayer; return }
    $script:UI.TxtMesPmResultat.Text = [string]$r.Texte
    if ($r.Reconnu -and ($null -ne $r.Moyenne)) { Add-MesPasse -Source 'PresentMon' -Moyenne $r.Moyenne -BasUnPourCent $r.Bas1 -Fichier ([string]$r.Fichier) }
}

#@@INCLURE:ui_essai.ps1@@

# ---------- Diagnostic ----------
function Start-DiagRapport {
    param([string]$Genre)
    $duree = 0
    $libelle = 'Rapport de veille'
    if ($Genre -eq 'batterie') { $duree = $script:DiagJoursBatterie; $libelle = 'Rapport de batterie' }
    elseif ($Genre -eq 'energie') {
        $duree = $script:DiagDureeEnergie
        $libelle = 'Rapport d''énergie'
        if (-not (Confirm-Action "Le rapport d'énergie observe la console pendant 60 secondes. Fermez le jeu et laissez la console au repos pendant ce temps.`n`nLancer le rapport ?")) { return }
    }
    $fichier = Join-Path $script:DiagDossierRapports ('{0}_{1}.html' -f $Genre, (Get-MesHorodatage))
    $ok = Start-Tache -Nom $libelle -Code 'Invoke-DiagRapport -Entree $Entree' -Entree @{ Genre = $Genre; Fichier = $fichier; Duree = $duree } -ALaFin { Show-DiagRapport }
    if ($ok) {
        $script:UI.TxtDiagEtat.Text = $libelle + ' en cours...'
        Set-MesCouleur $script:UI.TxtDiagEtat 'neutre'
    }
}

function Show-DiagRapport {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtDiagEtat.Text = 'Aucun résultat.' + $script:MesTexteReessayer; return }
    if ($r.Existe) {
        $script:UI.TxtDiagEtat.Text = 'Rapport enregistré et ouvert : ' + $r.Fichier
        Set-MesCouleur $script:UI.TxtDiagEtat 'ok'
        Write-Journal ('Rapport enregistré : ' + $r.Fichier)
        try { Start-Process -FilePath ([string]$r.Fichier) } catch { Write-Journal ('Ouverture du rapport impossible : ' + $_.Exception.Message) }
    } else {
        $script:UI.TxtDiagEtat.Text = ('Le rapport n''a pas été produit (code {0}). Réponse de Windows : {1}' -f $r.Code, $r.Sortie)
        Set-MesCouleur $script:UI.TxtDiagEtat 'attention'
    }
}

function Start-DiagSsd {
    $ok = Start-Tache -Nom 'Santé des disques' -Code 'Get-DiagSanteSsd' -ALaFin { Show-DiagSsd }
    if ($ok) { $script:UI.TxtDiagSsd.Text = 'Lecture en cours...'; Set-MesCouleur $script:UI.TxtDiagSsd 'neutre' }
}

function Get-DiagLibelle {
    param($Valeur, [hashtable]$Codes)
    if ($null -eq $Valeur) { return '' }
    $n = 0
    if ([int]::TryParse([string]$Valeur, [ref]$n) -and $Codes.ContainsKey($n)) { return $Codes[$n] }
    return [string]$Valeur
}

function Show-DiagSsd {
    $liste = @($Sync.Resultat)
    $alertes = New-Object 'System.Collections.Generic.List[string]'
    $items = @(foreach ($d in $liste) {
        if (-not ($d -is [hashtable])) { continue }
        $type = Get-DiagLibelle $d.Type @{ 0 = 'non précisé'; 3 = 'HDD'; 4 = 'SSD'; 5 = 'SCM' }
        $sante = Get-DiagLibelle $d.Sante @{ 0 = 'Healthy'; 1 = 'Warning'; 2 = 'Unhealthy'; 5 = 'Unknown' }
        $item = New-Object OptimiseurPC.Item
        $item.Nom = [string]$d.Nom
        $item.Description = ('{0}, {1}, {2}' -f $type, $d.Bus, (Format-Taille ([double]$d.Taille)))
        $item.Etat = $sante
        if ($sante -eq 'Healthy') { $item.Etat = 'Bon' } elseif ($sante -eq 'Warning') { $item.Etat = 'À surveiller' } elseif ($sante -eq 'Unhealthy') { $item.Etat = 'Mauvais' }
        $item.Info = 'n.c.'
        if ($null -ne $d.Usure) { $item.Info = ('{0} %' -f $d.Usure); if ([double]$d.Usure -ge 90) { $alertes.Add(('{0} : usure de {1} % de la durée de vie prévue.' -f $d.Nom, $d.Usure)) } }
        $item.Avis = 'n.c.'
        if (($null -ne $d.Temperature) -and ([double]$d.Temperature -gt 0)) {
            $item.Avis = ('{0} °C' -f $d.Temperature)
            if (($null -ne $d.TemperatureMax) -and ([double]$d.TemperatureMax -gt 0)) { $item.Avis += (' (seuil {0} °C)' -f $d.TemperatureMax) }
        }
        $item.Source = 'n.c.'
        if ($null -ne $d.Heures) { $item.Source = [string]$d.Heures }
        $item.Cle = ('lecture {0}, écriture {1}' -f $(if ($null -ne $d.ErreursLecture) { $d.ErreursLecture } else { 'n.c.' }), $(if ($null -ne $d.ErreursEcriture) { $d.ErreursEcriture } else { 'n.c.' }))
        if (([double]$d.ErreursLecture -gt 0) -or ([double]$d.ErreursEcriture -gt 0)) { $alertes.Add(('{0} : erreurs non corrigées signalées par le disque.' -f $d.Nom)) }
        if ($item.Etat -eq 'Mauvais' -or $item.Etat -eq 'À surveiller') { $alertes.Add(('{0} : état « {1} » selon Windows.' -f $d.Nom, $item.Etat)) }
        $item
    })
    $script:UI.GrilleDiagSsd.ItemsSource = @($items)
    if (@($items).Count -eq 0) { $script:UI.TxtDiagSsd.Text = 'Aucun disque lu.' + $script:MesTexteReessayer; Set-MesCouleur $script:UI.TxtDiagSsd 'attention' }
    elseif ($alertes.Count -gt 0) { $script:UI.TxtDiagSsd.Text = ($alertes -join ' ') + ' Sauvegardez vos données importantes.'; Set-MesCouleur $script:UI.TxtDiagSsd 'alerte' }
    else { $script:UI.TxtDiagSsd.Text = 'Aucune anomalie signalée par les compteurs disponibles.'; Set-MesCouleur $script:UI.TxtDiagSsd 'ok' }
}

function Show-DiagTrim {
    $t = Get-DiagTrim
    $lignes = New-Object 'System.Collections.Generic.List[string]'
    $niveau = 'ok'
    foreach ($v in @($t.Valeurs)) {
        $fs = [string]$v.Fs
        if (-not $fs) { $fs = 'Système de fichiers non précisé' }
        if ($v.Valeur -eq 0) { $lignes.Add(('{0} : TRIM actif (DisableDeleteNotify = 0).' -f $fs)) }
        elseif ($v.Valeur -eq 1) {
            $lignes.Add(('{0} : TRIM désactivé (DisableDeleteNotify = 1). Sur un SSD, le TRIM est normalement actif ; un autre outil a pu le couper.' -f $fs))
            if ($fs -ne 'ReFS') { $niveau = 'attention' }
        }
        else { $lignes.Add(('{0} : valeur {1} non répertoriée.' -f $fs, $v.Valeur)); $niveau = 'attention' }
    }
    if ($lignes.Count -eq 0) {
        $lignes.Add('Réponse de Windows sans valeur chiffrée reconnue. Réponse brute : ' + $t.Brut)
        $niveau = 'neutre'
    }
    $script:UI.TxtDiagTrim.Text = ($lignes -join [Environment]::NewLine)
    Set-MesCouleur $script:UI.TxtDiagTrim $niveau
}

# Millisecondes de l'événement 100 -> texte en secondes (« n.d. » si absent)
function Format-DiagSecondes {
    param($Millisecondes)
    $t = Format-MesAffichage ([double]$Millisecondes / 1000) 'N1'
    if ($t -ne 'n.d.') { $t += ' s' }
    return $t
}

function Show-DiagDemarrages {
    $liste = @()
    try { $liste = @(Get-DiagDemarrages -Max 10) }
    catch {
        $script:UI.GrilleDiagDemarrages.ItemsSource = @()
        $script:UI.TxtDiagDemarrages.Text = 'Aucun événement lu : ' + $_.Exception.Message
        return
    }
    $totaux = New-Object 'System.Collections.Generic.List[double]'
    $items = @(foreach ($d in $liste) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = ([DateTime]$d.Date).ToString('dd/MM/yyyy HH:mm')
        $item.Info = Format-DiagSecondes $d.Total
        $item.Etat = Format-DiagSecondes $d.Principal
        $item.Description = Format-DiagSecondes $d.Apres
        if (-not [double]::IsNaN([double]$d.Total)) { $totaux.Add([double]$d.Total / 1000) }
        $item
    })
    $script:UI.GrilleDiagDemarrages.ItemsSource = @($items)
    $s = Get-MesStatistiques -Valeurs $totaux
    if ($s) { $script:UI.TxtDiagDemarrages.Text = ('{0} démarrage(s) lu(s) ; durée totale médiane : {1} s. Comparez avant et après une modification des programmes au démarrage.' -f $s.N, (Format-MesAffichage $s.Mediane)) }
    else { $script:UI.TxtDiagDemarrages.Text = 'Aucune durée lisible dans les événements.' }
}

# ---------- Chargeur et stockage ----------
function Start-StoChargeur {
    $texte = "La vérification dure 3 minutes. Lancez-la pendant une partie exigeante, en mode Turbo, chargeur branché : après avoir confirmé, revenez tout de suite dans le jeu. Pendant ce temps, les autres tâches de fond attendent.`n`nLancer la vérification ?"
    if (-not (Confirm-Action $texte)) { return }
    $entree = @{ Duree = $script:StoDureeChargeur; Intervalle = $script:StoIntervalleChargeur; Journal = $script:StoFichierChargeur }
    $ok = Start-Tache -Nom 'Vérification du chargeur' -Code 'Invoke-StoVerifChargeur -Entree $Entree' -Entree $entree -ALaFin { Show-StoChargeur }
    if ($ok) {
        $script:UI.TxtStoChargeur.Text = 'Vérification en cours (3 minutes) : revenez dans le jeu.'
        Set-MesCouleur $script:UI.TxtStoChargeur 'neutre'
    }
}

function Show-StoChargeur {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtStoChargeur.Text = 'Aucun résultat.' + $script:MesTexteReessayer; return }
    $script:UI.TxtStoChargeur.Text = [string]$r.Verdict
    $niveau = 'ok'
    if ($r.Niveau -eq 'alerte') { $niveau = 'alerte' } elseif ($r.Niveau -eq 'info') { $niveau = 'attention' }
    Set-MesCouleur $script:UI.TxtStoChargeur $niveau
    Write-Journal ('Vérification du chargeur : ' + $r.Verdict)
}

# Lettre du lecteur d'un jeu détecté : champ Lecteur (format exact non connu) ou, à défaut, dossier d'installation
function Get-StoLettreJeu {
    param($Jeu)
    if ($null -eq $Jeu) { return $null }
    $lecteur = [string]$Jeu.Lecteur
    if ($lecteur -match '([A-Za-z]):') { return $matches[1].ToUpperInvariant() }
    if ($lecteur -match '^\s*([A-Za-z])\s*$') { return $matches[1].ToUpperInvariant() }
    $dossier = [string]$Jeu.Dossier
    if ($dossier -match '^\s*([A-Za-z]):') { return $matches[1].ToUpperInvariant() }
    return $null
}

function Start-StoLecteurs {
    $ok = Start-Tache -Nom 'Lecture des lecteurs' -Code 'Get-StoLecteurs' -ALaFin { Show-StoLecteurs }
    if ($ok) { $script:UI.TxtStoAlerte.Text = 'Lecture en cours...'; Set-MesCouleur $script:UI.TxtStoAlerte 'neutre' }
}

function Show-StoLecteurs {
    $liste = @(@($Sync.Resultat) | Where-Object { $_ -is [hashtable] })
    $jeux = @{}
    foreach ($j in @($script:JeuxDetectes)) {
        $l = Get-StoLettreJeu -Jeu $j
        if ($l) { $jeux[$l] = 1 + [int]$jeux[$l] }
    }
    $systeme = ([string]$env:SystemDrive).Substring(0, 1).ToUpperInvariant()
    $alertes = New-Object 'System.Collections.Generic.List[string]'
    $script:StoLecteursLus = @{}
    $combo = $script:UI.ComboStoLecteur
    $combo.Items.Clear()
    $items = @(foreach ($d in $liste) {
        $amovible = ($d.TypeLecteur -eq 'Removable') -or (@('SD', 'MMC', 'USB') -contains [string]$d.Bus)
        $script:StoLecteursLus[$d.Lettre] = @{ Amovible = $amovible; Fs = $d.Fs }
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $d.Lettre + ':'
        if ($d.Etiquette) { $item.Nom += ' (' + $d.Etiquette + ')' }
        $genre = 'fixe'
        if ($amovible) { $genre = 'amovible' }
        $item.Description = $genre
        if ($d.Bus) { $item.Description += ', bus ' + $d.Bus }
        if ($d.Disque) { $item.Description += ', ' + $d.Disque }
        $item.Etat = [string]$d.Fs
        $item.Cle = [string][int]$jeux[$d.Lettre]
        if (-not $d.Pret) {
            $item.Info = ''
            $item.Source = ''
            $item.Avis = 'Lecteur non prêt (carte absente ?).'
            $item
            continue
        }
        $item.Info = Format-Taille ([double]$d.Taille)
        $item.Source = Format-Taille ([double]$d.Libre)
        if ([double]$d.Taille -gt 0) { $item.Source += (' ({0:N0} %)' -f (100 * [double]$d.Libre / [double]$d.Taille)) }
        if ($amovible -and ($d.Fs -ne 'NTFS')) {
            $item.Avis = 'Pas en NTFS : ASUS l’’exige pour installer des jeux sur la carte.'
            $alertes.Add(('Le lecteur {0}: (amovible) est en {1} : ASUS impose NTFS pour y installer des jeux. Le formatage efface tout son contenu ; l’’Optimiseur ne le fait pas.' -f $d.Lettre, $d.Fs))
        } elseif ($amovible) {
            $item.Avis = 'NTFS : conforme. Préférez la carte pour les jeux légers.'
        } elseif ($d.Lettre -eq $systeme) {
            $item.Avis = 'SSD interne (lecteur système) : à préférer pour les gros jeux AAA.'
        } else {
            $item.Avis = 'Lecteur fixe.'
        }
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = ('{0}:  {1}, {2}, {3} libres' -f $d.Lettre, $genre, $d.Fs, (Format-Taille ([double]$d.Libre)))
        $ci.Tag = $d.Lettre
        [void]$combo.Items.Add($ci)
        $item
    })
    $script:UI.GrilleStoLecteurs.ItemsSource = @($items)
    if ($combo.Items.Count -gt 0) { $combo.SelectedIndex = 0 }
    if ($alertes.Count -gt 0) {
        $script:UI.TxtStoAlerte.Text = ($alertes -join ' ')
        Set-MesCouleur $script:UI.TxtStoAlerte 'alerte'
    } else {
        $texte = 'Aucune carte amovible hors NTFS. Conseil : gros jeux AAA sur le SSD interne, jeux légers sur la carte.'
        if (@($script:JeuxDetectes).Count -eq 0) { $texte += ' (Jeux non encore détectés : ouvrez l’’onglet Jeux puis relisez les lecteurs.)' }
        $script:UI.TxtStoAlerte.Text = $texte
        Set-MesCouleur $script:UI.TxtStoAlerte 'ok'
    }
}

function Start-StoDebit {
    $sel = $script:UI.ComboStoLecteur.SelectedItem
    if (-not $sel) { Show-Message 'Lisez d''abord les lecteurs (bouton « Lire les lecteurs »), puis choisissez-en un.'; return }
    $lettre = [string]$sel.Tag
    $amovible = $false
    if ($script:StoLecteursLus -and $script:StoLecteursLus.ContainsKey($lettre)) { $amovible = [bool]$script:StoLecteursLus[$lettre].Amovible }
    $texte = ("Le test écrit un fichier temporaire de {0} Mo à la racine de {1}:, le relit sans passer par le cache de Windows, puis le supprime. Il est refusé si l'espace libre est insuffisant. Durée : quelques secondes à une minute." -f $script:StoTailleTestMo, $lettre)
    if ($amovible) { $texte += "`n`nAttention : chaque écriture use un peu une carte mémoire. Ne répétez pas ce test sans raison." }
    if (-not (Confirm-Action ($texte + "`n`nLancer le test ?"))) { return }
    $entree = @{ Lettre = $lettre; TailleMo = $script:StoTailleTestMo; MargeMo = $script:StoMargeLibreMo; Journal = $script:StoFichierDebits }
    $ok = Start-Tache -Nom 'Test de débit' -Code 'Invoke-StoTestDebit -Entree $Entree' -Entree $entree -ALaFin { Show-StoDebit }
    if ($ok) { $script:UI.TxtStoDebit.Text = ('Test en cours sur {0}:...' -f $lettre); Set-MesCouleur $script:UI.TxtStoDebit 'neutre' }
}

function Show-StoDebit {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtStoDebit.Text = 'Aucun résultat.' + $script:MesTexteReessayer; return }
    if ($r.Refus) { $script:UI.TxtStoDebit.Text = [string]$r.Refus; Set-MesCouleur $script:UI.TxtStoDebit 'attention'; return }
    $texte = ('{0} ({1}, {2}) : écriture {3} Mo/s ; lecture {4} Mo/s (fichier de {5} Mo, sans cache, supprimé après le test).' -f $r.Lettre, $r.TypeLecteur, $r.Fs, (Format-MesAffichage $r.Ecriture), (Format-MesAffichage $r.Lecture), $script:StoTailleTestMo)
    if ($r.TypeLecteur -eq 'Removable') {
        $texte += (' Repère : environ {0} Mo/s relevés par un utilisateur du forum ROG sur le lecteur de carte intégré (mesure communautaire, non confirmée par ASUS).' -f $script:StoRepereCarteMoS)
    }
    $script:UI.TxtStoDebit.Text = $texte
    Set-MesCouleur $script:UI.TxtStoDebit 'ok'
    Write-Journal ('Test de débit : ' + $texte)
}

# ---------- Capteurs ASUS (expérimental, lecture seule) ----------
function Update-AsusEtat {
    $compile = [bool]('OptimiseurPC.AsusAcpi' -as [type])
    $script:UI.ChkAsusActiver.IsEnabled = $compile
    $script:UI.BtnAsusLire.IsEnabled = ($compile -and $script:AsusActif)
    if (-not $compile) {
        $script:UI.TxtAsusEtat.Text = 'Option indisponible : le composant de lecture n’’a pas pu être compilé (détail dans le journal).'
        Set-MesCouleur $script:UI.TxtAsusEtat 'neutre'
    } elseif ($script:AsusActif) {
        $script:UI.TxtAsusEtat.Text = 'Option active : lecture seule, valeurs à valider. Appuyez sur « Lire les capteurs ».'
        Set-MesCouleur $script:UI.TxtAsusEtat 'attention'
    } else {
        $script:UI.TxtAsusEtat.Text = 'Option inactive (réglage par défaut).'
        Set-MesCouleur $script:UI.TxtAsusEtat 'neutre'
    }
}

function Set-AsusOption {
    $coche = [bool]$script:UI.ChkAsusActiver.IsChecked
    if ($coche -and (-not $script:AsusActif)) {
        $texte = "Option expérimentale.`n`nLa lecture passe par une interface ASUS non documentée, décrite par le projet libre G-Helper. L'Optimiseur n'y fait que des lectures et n'écrit jamais dans le matériel. Les valeurs ne sont pas validées sur la ROG Xbox Ally X : comparez chacune au moniteur du Command Center.`n`nActiver la lecture des capteurs ASUS ?"
        if (-not (Confirm-Action $texte)) { $script:UI.ChkAsusActiver.IsChecked = $false; return }
    }
    $script:AsusActif = $coche
    try { Save-MesReglages } catch { Write-Journal ('Réglage non enregistré (' + $_.Exception.Message + ') : il vaudra pour cette séance seulement.') }
    Update-AsusEtat
    if ($coche) { Write-Journal 'Capteurs ASUS : option activée (lecture seule). Pour revenir en arrière, décochez la case.' }
    else { Write-Journal 'Capteurs ASUS : option désactivée.' }
}

function Start-AsusLecture {
    if (-not $script:AsusActif) { Show-Message 'Cochez d''abord « Activer la lecture des capteurs ASUS ».'; return }
    $ok = Start-Tache -Nom 'Lecture des capteurs ASUS' -Code 'Invoke-AsusLecture -Entree $Entree' -Entree @{ Journal = $script:AsusFichierLectures } -ALaFin { Show-AsusResultat }
    if ($ok) { $script:UI.TxtAsusEtat.Text = 'Lecture en cours...' }
}

function Show-AsusResultat {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtAsusEtat.Text = 'Aucun résultat.' + $script:MesTexteReessayer; return }
    if ([int]$r.Presence -ne 0) {
        $script:UI.GrilleAsusCapteurs.ItemsSource = @()
        $script:UI.TxtAsusEtat.Text = 'Lecture impossible : ' + (Get-AsusTexteErreur -Code ([int]$r.Presence)) + '. Aucune valeur n’’est affichée.'
        Set-MesCouleur $script:UI.TxtAsusEtat 'attention'
        return
    }
    $items = @(foreach ($m in @($r.Mesures)) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = [string]$m.Nom
        $item.Info = [string]$m.Texte
        $item.Description = ''
        if ($null -ne $m.Brut) { $item.Description = ('0x{0:X8}' -f [int]$m.Brut) }
        $item.Etat = [string]$m.Statut
        $item.Avis = 'À comparer au moniteur du Command Center'
        $item
    })
    $script:UI.GrilleAsusCapteurs.ItemsSource = @($items)
    $script:UI.TxtAsusEtat.Text = ('Lecture faite à {0:HH:mm:ss} (lecture seule). Valeurs à valider : comparez chacune au moniteur du Command Center.' -f (Get-Date))
    Set-MesCouleur $script:UI.TxtAsusEtat 'attention'
}
