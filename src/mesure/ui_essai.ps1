# ---------- Essai « Avant / après » (fil de l'interface) ----------
# L'essai affiché est $script:MesEssai ; chaque passage est une tâche de fond (Invoke-MesPassageEssai) qui écrit
# passage_NN.json dès sa fin. essai.json (description, verdict) est réécrit par l'interface.
function Get-MesComboValeur {
    param($Combo, [int]$Defaut)
    $sel = $Combo.SelectedItem
    if (($null -ne $sel) -and ($null -ne $sel.Tag)) { return [int]$sel.Tag }
    return $Defaut
}

function Set-MesComboValeur {
    param($Combo, [int]$Valeur)
    foreach ($ci in @($Combo.Items)) { if ([int]$ci.Tag -eq $Valeur) { $Combo.SelectedItem = $ci; return } }
}

function Initialize-MesEssaiCombos {
    $combo = $script:UI.ComboMesEssaiDuree
    $combo.Items.Clear()
    foreach ($d in $script:MesEssaiDurees) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = ('{0} min ({1} s)' -f ($d / 60), $d)
        $ci.Tag = $d
        [void]$combo.Items.Add($ci)
    }
    Set-MesComboValeur $combo $script:MesEssaiDureeDefaut
    $combo = $script:UI.ComboMesEssaiChauffe
    $combo.Items.Clear()
    foreach ($d in $script:MesEssaiChauffes) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = ('{0} s' -f $d)
        $ci.Tag = $d
        [void]$combo.Items.Add($ci)
    }
    Set-MesComboValeur $combo $script:MesEssaiChauffeDefaut
}

# Dossiers d'essais, du plus récent au plus ancien
function Get-MesDossiersEssais {
    if (-not (Test-Path -LiteralPath $script:MesDossierEssais)) { return @() }
    return @(Get-ChildItem -LiteralPath $script:MesDossierEssais -Directory -Filter 'essai_*' -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending)
}

function New-MesEssaiDefaut {
    $e = New-MesEssaiVide
    $e.DureeS = $script:MesEssaiDureeDefaut
    $e.ChauffeS = $script:MesEssaiChauffeDefaut
    $e.VersionApplication = [string]$script:AppVersion
    return $e
}

# Chargement à la première ouverture de l'onglet : le dernier essai est rouvert (passages conservés entre deux lancements)
function Initialize-MesEssai {
    Initialize-MesEssaiCombos
    Update-MesListeProcessus -Combo $script:UI.ComboMesEssaiProcessus
    $script:MesEssai = $null
    $dernier = @(Get-MesDossiersEssais | Select-Object -First 1)
    if ($dernier.Count -gt 0) {
        try { $script:MesEssai = Read-MesEssai -Dossier $dernier[0].FullName }
        catch { Write-Journal ('Essai avant / après : dernier essai illisible (' + $_.Exception.Message + ').') }
    }
    if ($null -eq $script:MesEssai) { $script:MesEssai = New-MesEssaiDefaut }
    Set-MesEssaiFormulaire
    Update-MesEssaiListe
    Update-MesEssaiPm
    Update-MesEssaiAffichage
    if (@($script:MesEssai.Passages).Count -gt 0) {
        $script:UI.TxtMesEssaiEtat.Text = ('Dernier essai rouvert : « {0} » ({1} passage(s) enregistré(s)). Pour en commencer un autre : « Commencer un nouvel essai », en bas de la page.' -f $script:MesEssai.Nom, @($script:MesEssai.Passages).Count)
    } else {
        $script:UI.TxtMesEssaiEtat.Text = 'Aucun passage pour l''instant.'
    }
    Set-MesCouleur $script:UI.TxtMesEssaiEtat 'neutre'
}

# Essai -> formulaire
function Set-MesEssaiFormulaire {
    $e = $script:MesEssai
    $script:UI.TxtMesEssaiNom.Text = [string]$e.Nom
    $script:UI.TxtMesEssaiAvant.Text = [string]$e.Avant
    $script:UI.TxtMesEssaiApres.Text = [string]$e.Apres
    if ($e.Processus) { $script:UI.ComboMesEssaiProcessus.Text = [string]$e.Processus }
    Set-MesComboValeur $script:UI.ComboMesEssaiDuree ([int]$e.DureeS)
    Set-MesComboValeur $script:UI.ComboMesEssaiChauffe ([int]$e.ChauffeS)
}

# Formulaire -> essai (durée et chauffe ne changent plus après le premier passage)
function Read-MesEssaiFormulaire {
    $e = $script:MesEssai
    $e.Nom = ([string]$script:UI.TxtMesEssaiNom.Text).Trim()
    $e.Avant = ([string]$script:UI.TxtMesEssaiAvant.Text).Trim()
    $e.Apres = ([string]$script:UI.TxtMesEssaiApres.Text).Trim()
    $processus = ([string]$script:UI.ComboMesEssaiProcessus.Text).Trim()
    if ($processus) { $e.Processus = $processus }
    if (@($e.Passages).Count -eq 0) {
        $e.DureeS = Get-MesComboValeur $script:UI.ComboMesEssaiDuree $script:MesEssaiDureeDefaut
        $e.ChauffeS = Get-MesComboValeur $script:UI.ComboMesEssaiChauffe $script:MesEssaiChauffeDefaut
    }
}

function Save-MesEssaiCourant {
    if ($null -eq $script:MesEssai) { return }
    Read-MesEssaiFormulaire
    if ($script:MesEssai.Dossier) {
        try { Save-MesEssai -Essai $script:MesEssai } catch { Write-Journal ('Essai avant / après : enregistrement impossible (' + $_.Exception.Message + ').') }
    }
}

function Get-MesEssaiProchainNumero {
    $max = 0
    foreach ($p in @($script:MesEssai.Passages)) { if ([int]$p.Numero -gt $max) { $max = [int]$p.Numero } }
    return ($max + 1)
}

# Alimentation actuelle, lue par WPF sans tâche de fond : $true chargeur branché, $false batterie, $null inconnu (à valider sur la console)
function Get-MesEssaiSecteur {
    try {
        $etat = [System.Windows.SystemParameters]::PowerLineStatus
        if ($etat -eq [System.Windows.PowerLineStatus]::Online) { return $true }
        if ($etat -eq [System.Windows.PowerLineStatus]::Offline) { return $false }
    } catch { }
    return $null
}

function Format-MesEssaiSecteur {
    param($Secteur)
    if ($null -eq $Secteur) { return 'alimentation inconnue' }
    if ([bool]$Secteur) { return 'chargeur branché' }
    return 'sur batterie'
}

# Dernier passage non écarté (pour comparer l'état du chargeur)
function Get-MesEssaiDernierPassage {
    param([int]$Avant = 0)
    $dernier = $null
    foreach ($p in @($script:MesEssai.Passages)) {
        if ([bool]$p.Exclu) { continue }
        if (($Avant -gt 0) -and ([int]$p.Numero -ge $Avant)) { continue }
        if (($null -eq $dernier) -or ([int]$p.Numero -gt [int]$dernier.Numero)) { $dernier = $p }
    }
    return $dernier
}

# ---------- Passage ----------
function Start-MesEssaiPassage {
    param([string]$Etat)
    if ($script:MesEssaiPassageEnCours) { Show-Message 'Un passage est déjà en cours : attendez sa fin ou appuyez sur « Arrêter le passage ».'; return }
    if ($script:Tache) { Show-Message ('Une tâche est déjà en cours : {0}. Attendez sa fin avant de lancer un passage.' -f $script:Tache.Nom) -Avertissement; return }
    Read-MesEssaiFormulaire
    $e = $script:MesEssai
    $processus = ([string]$script:UI.ComboMesEssaiProcessus.Text).Trim()
    if (-not $processus) { Show-Message 'Choisissez ou saisissez le processus du jeu (par exemple jeu.exe) : lancez le jeu, puis appuyez sur « Actualiser la liste ».'; return }
    if ($processus -notmatch '(?i)\.exe$') { $processus += '.exe' }
    # Nom de fichier seul : aucun chemin ni guillemet (il est passé en argument à PresentMon)
    if ($processus -notmatch '^[^\\/:*?"<>|]+$') { Show-Message 'Nom de processus invalide : indiquez seulement le nom du fichier, par exemple jeu.exe.' -Avertissement; return }
    $e.Processus = $processus
    $script:UI.ComboMesEssaiProcessus.Text = $processus
    $libelle = 'Avant'
    $reglage = [string]$e.Avant
    if (-not $reglage) { $reglage = 'votre réglage de départ' }
    if ($Etat -eq 'Apres') {
        $libelle = 'Après'
        $reglage = [string]$e.Apres
        if (-not $reglage) { $reglage = 'votre changement' }
    }
    $numero = Get-MesEssaiProchainNumero
    $exe = Get-MesExePresentMon
    $nomCourt = $processus -replace '(?i)\.exe$', ''
    $jeuLance = (@(Get-Process -Name $nomCourt -ErrorAction SilentlyContinue).Count -gt 0)
    $secteur = Get-MesEssaiSecteur
    $precedent = Get-MesEssaiDernierPassage
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine(('Passage n° {0} : « {1} »' -f $numero, $libelle))
    [void]$sb.AppendLine(('Réglage qui doit être en place maintenant : « {0} ».' -f $reglage))
    if (-not $jeuLance) { [void]$sb.AppendLine(('Attention : {0} n''est pas en cours d''exécution. Lancez le jeu avant le passage.' -f $processus)) }
    if (($null -ne $precedent) -and ($null -ne $secteur) -and ($null -ne $precedent.Stats.SecteurFin) -and ([bool]$precedent.Stats.SecteurFin -ne [bool]$secteur)) {
        [void]$sb.AppendLine(('ATTENTION : au passage n° {0}, la console était {1} ; elle est maintenant {2}. Remettez-la dans le même état, sinon la comparaison sera faussée.' -f $precedent.Numero, (Format-MesEssaiSecteur $precedent.Stats.SecteurFin), (Format-MesEssaiSecteur $secteur)))
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Protocole :')
    [void]$sb.AppendLine('- même passage du jeu que les autres passages (même scène, même trajet), même durée ;')
    [void]$sb.AppendLine(('- ne branchez ni ne débranchez le chargeur entre les passages (actuellement : {0}) ;' -f (Format-MesEssaiSecteur $secteur)))
    [void]$sb.AppendLine('- même luminosité, même mode d''Armoury Crate et mêmes réglages, sauf le changement testé ;')
    [void]$sb.AppendLine('- console déjà chaude (quelques minutes de jeu avant le premier passage).')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine(('Après avoir confirmé, revenez tout de suite dans le jeu : les {0} premières secondes (chauffe) ne sont pas comptées. Le passage dure {1} s ; un son système signale la fin.' -f $e.ChauffeS, $e.DureeS))
    if ($exe) { [void]$sb.AppendLine('Images par seconde : mesurées par PresentMon (' + [IO.Path]::GetFileName($exe) + ').') }
    else { [void]$sb.AppendLine('Images par seconde : non mesurées (PresentMon absent). Le verdict ne portera que sur consommation et températures.') }
    [void]$sb.AppendLine('')
    [void]$sb.Append('Lancer le passage ?')
    if (-not (Confirm-Action $sb.ToString())) { return }
    # L'essai est créé sur le disque à son premier passage
    if (-not $e.Dossier) {
        $e.Id = 'essai_' + (Get-MesHorodatage)
        $e.Dossier = Join-Path $script:MesDossierEssais $e.Id
        $e.Cree = (Get-Date).ToString('s', [Globalization.CultureInfo]::InvariantCulture)
        $e.VersionApplication = [string]$script:AppVersion
    }
    if (-not $e.Nom) {
        $e.Nom = ('Essai du {0}' -f (Get-Date).ToString('dd/MM/yyyy HH:mm'))
        $script:UI.TxtMesEssaiNom.Text = $e.Nom
    }
    Save-MesEssai -Essai $e
    $Sync.MesEssaiArret = $false
    $Sync.MesEssaiDirect = ''
    $Sync.MesEssaiDebut = $null
    $entree = @{ Dossier = $e.Dossier; Numero = $numero; Etat = $Etat; Processus = $processus; Duree = [int]$e.DureeS; Chauffe = [int]$e.ChauffeS
                 Intervalle = $script:MesEssaiIntervalle; Exe = [string]$exe; NomSession = $script:MesEssaiNomSession
                 AsusActif = [bool]$script:AsusActif; AsusPeriode = $script:MesAsusPeriode }
    $ok = Start-Tache -Nom $script:MesNomTachePassage -Code 'Invoke-MesPassageEssai -Entree $Entree' -Entree $entree -ALaFin { Complete-MesEssaiPassage }
    if (-not $ok) { return }
    $script:MesEssaiPassageEnCours = $true
    $script:MesEssaiPassageInfo = @{ Dossier = $e.Dossier; Numero = $numero; Etat = $Etat; Libelle = $libelle; Debut = (Get-Date); Duree = [int]$e.DureeS; Chauffe = [int]$e.ChauffeS }
    $script:UI.TxtMesEssaiDirect.Text = ''
    Update-MesEssaiBoutons
    Update-MesEssaiEtape
    if ($null -eq $script:MesEssaiMinuterie) {
        $script:MesEssaiMinuterie = New-Object System.Windows.Threading.DispatcherTimer
        $script:MesEssaiMinuterie.Interval = [TimeSpan]::FromSeconds(1)
        # Corps entièrement protégé (try/catch) : pas de boîte de message répétée chaque seconde
        $script:MesEssaiMinuterie.Add_Tick({ Update-MesEssaiDirect })
    }
    $script:MesEssaiMinuterie.Start()
    Update-MesEssaiDirect
}

function Stop-MesEssaiPassage {
    if (-not $script:MesEssaiPassageEnCours) { return }
    if (-not ($script:Tache -and ($script:Tache.Nom -eq $script:MesNomTachePassage))) { Complete-MesEssaiPassage; return }
    if (-not (Confirm-Action 'Arrêter le passage maintenant ? Les relevés faits après la chauffe sont gardés, mais le passage sera marqué « interrompu ». Arrêté pendant la chauffe, il n''est pas enregistré.')) { return }
    # Le passage a pu se terminer pendant la confirmation (la minuterie continue de tourner)
    if (-not $script:MesEssaiPassageEnCours) { return }
    $Sync.MesEssaiArret = $true
    $script:UI.BtnMesEssaiArreter.IsEnabled = $false
    $script:UI.TxtMesEssaiEtat.Text = 'Arrêt demandé : fin de PresentMon, puis calcul des statistiques...'
    Set-MesCouleur $script:UI.TxtMesEssaiEtat 'neutre'
}

# Minuterie de l'interface : temps restant, dernier relevé ; détecte aussi un passage annulé (« Annuler la tâche »)
function Update-MesEssaiDirect {
    try {
        if (-not $script:MesEssaiPassageEnCours) {
            if ($script:MesEssaiMinuterie) { $script:MesEssaiMinuterie.Stop() }
            return
        }
        $enCours = $script:Tache -and ($script:Tache.Nom -eq $script:MesNomTachePassage)
        if (-not $enCours) { Complete-MesEssaiPassage; return }
        $info = $script:MesEssaiPassageInfo
        # Le compte à rebours part du vrai début du comptage (publié par la tâche), pas du clic
        $debut = $info.Debut
        if ($Sync.MesEssaiDebut -is [DateTime]) { $debut = $Sync.MesEssaiDebut }
        $ecoule = ((Get-Date) - $debut).TotalSeconds
        $niveau = 'neutre'
        if ($Sync.MesEssaiArret) { $texte = 'Arrêt demandé : fin de PresentMon, puis calcul des statistiques...' }
        elseif ($ecoule -lt $info.Chauffe) {
            $texte = ('Passage n° {0} ({1}) : chauffe, encore {2} s avant le début du comptage. Revenez dans le jeu et rejoignez le point de départ de la scène.' -f $info.Numero, $info.Libelle, [math]::Ceiling($info.Chauffe - $ecoule))
            $niveau = 'attention'
        }
        elseif ($ecoule -lt $info.Duree) {
            $texte = ('Passage n° {0} ({1}) : mesure comptée, encore {2} s. Restez dans le jeu ; un son signalera la fin.' -f $info.Numero, $info.Libelle, [math]::Ceiling($info.Duree - $ecoule))
            $niveau = 'ok'
        }
        else { $texte = ('Passage n° {0} ({1}) : mesure terminée, fin de PresentMon et calcul des statistiques...' -f $info.Numero, $info.Libelle) }
        $script:UI.TxtMesEssaiEtat.Text = $texte
        Set-MesCouleur $script:UI.TxtMesEssaiEtat $niveau
        $direct = [string]$Sync.MesEssaiDirect
        if ($direct) { $script:UI.TxtMesEssaiDirect.Text = $direct }
    } catch {
        if ($script:MesEssaiMinuterie) { $script:MesEssaiMinuterie.Stop() }
        Write-Journal ('Essai avant / après : affichage en direct interrompu (' + $_.Exception.Message + '). Le passage continue.')
    }
}

# Fin d'un passage (normale, arrêtée, annulée ou en échec). Exécutée une seule fois.
function Complete-MesEssaiPassage {
    if (-not $script:MesEssaiPassageEnCours) { return }
    $script:MesEssaiPassageEnCours = $false
    if ($script:MesEssaiMinuterie) { $script:MesEssaiMinuterie.Stop() }
    $Sync.MesEssaiArret = $false
    $info = $script:MesEssaiPassageInfo
    $r = $Sync.Resultat
    $enregistre = ($r -is [hashtable]) -and $r.Fichier -and [IO.File]::Exists([string]$r.Fichier)
    # Les passages sur disque font foi : l'essai est relu, la description saisie entre-temps est gardée
    if (($null -ne $script:MesEssai) -and ($script:MesEssai.Dossier -eq $info.Dossier)) {
        Read-MesEssaiFormulaire
        $saisi = $script:MesEssai
        $relu = Read-MesEssai -Dossier $info.Dossier
        foreach ($k in @('Nom', 'Avant', 'Apres', 'Processus')) { $relu[$k] = $saisi[$k] }
        $script:MesEssai = $relu
        try { Save-MesEssai -Essai $script:MesEssai } catch { Write-Journal ('Essai avant / après : enregistrement impossible (' + $_.Exception.Message + ').') }
    }
    $niveau = 'ok'
    if ($enregistre) {
        $texte = ('Passage n° {0} ({1}) terminé à {2} et enregistré.' -f $info.Numero, $info.Libelle, (Get-Date).ToString('HH:mm'))
        $p = $null
        foreach ($x in @($script:MesEssai.Passages)) { if ([int]$x.Numero -eq [int]$info.Numero) { $p = $x } }
        if ($null -ne $p) {
            if ([bool]$p.Interrompu) { $texte += ' Interrompu : ' + [string]$p.Raison + '.'; $niveau = 'attention' }
            if (-not [bool]$p.PresentMon.Utilise) { $texte += ' Sans images par seconde (PresentMon absent).' }
            elseif ([double]::IsNaN((Get-MesNombreEssai -Table $p.Stats -Cle 'FpsMoy'))) { $texte += ' Images par seconde non mesurées : ' + [string]$p.PresentMon.Note; $niveau = 'attention' }
            $precedent = Get-MesEssaiDernierPassage -Avant ([int]$p.Numero)
            if (($null -ne $precedent) -and ($null -ne $precedent.Stats.SecteurFin) -and ($null -ne $p.Stats.SecteurDebut) -and ([bool]$precedent.Stats.SecteurFin -ne [bool]$p.Stats.SecteurDebut)) {
                $texte += ' Attention : chargeur dans un état différent du passage précédent.'
                $niveau = 'attention'
            }
            if ([bool]$p.Stats.SecteurVariable) { $texte += ' Chargeur branché ou débranché pendant le passage.'; $niveau = 'attention' }
        }
        $nApres = @(@($script:MesEssai.Passages) | Where-Object { ([string]$_.Etat -eq 'Apres') -and (-not [bool]$_.Exclu) }).Count
        if (($info.Etat -eq 'Avant') -and ($nApres -eq 0)) { $texte += ' Appliquez maintenant votre changement, puis mesurez un passage Après.' }
        else { $texte += ' Comparaison mise à jour ci-dessous.' }
    } elseif (($r -is [hashtable]) -and $r.Erreur) {
        $texte = ('Passage n° {0} ({1}) : {2}' -f $info.Numero, $info.Libelle, [string]$r.Erreur)
        $niveau = 'attention'
    } else {
        $texte = ('Passage n° {0} ({1}) annulé ou en échec : il n''est pas enregistré. Relancez-le ; si cela recommence, lancez « Vérifier que tout fonctionne » (page Aide) et envoyez son rapport.' -f $info.Numero, $info.Libelle)
        $niveau = 'attention'
    }
    Update-MesEssaiAffichage
    Update-MesEssaiListe
    $script:UI.TxtMesEssaiEtat.Text = $texte
    Set-MesCouleur $script:UI.TxtMesEssaiEtat $niveau
    Write-Journal ('Essai avant / après : ' + $texte)
}

# ---------- Affichage ----------
function Update-MesEssaiBoutons {
    $enCours = [bool]$script:MesEssaiPassageEnCours
    $sansPassage = (@($script:MesEssai.Passages).Count -eq 0)
    $script:UI.BtnMesEssaiAvant.IsEnabled = -not $enCours
    $script:UI.BtnMesEssaiApres.IsEnabled = -not $enCours
    $script:UI.BtnMesEssaiSuivant.IsEnabled = -not $enCours
    $script:UI.BtnMesEssaiEcarter.IsEnabled = -not $enCours
    $script:UI.BtnMesEssaiOuvrir.IsEnabled = -not $enCours
    $script:UI.BtnMesEssaiNouveau.IsEnabled = -not $enCours
    $script:UI.BtnMesEssaiArreter.IsEnabled = $enCours -and (-not [bool]$Sync.MesEssaiArret)
    $script:UI.ComboMesEssaiDuree.IsEnabled = (-not $enCours) -and $sansPassage
    $script:UI.ComboMesEssaiChauffe.IsEnabled = (-not $enCours) -and $sansPassage
}

function Update-MesEssaiEtape {
    $e = $script:MesEssai
    $valides = @(@($e.Passages) | Where-Object { ($_ -is [hashtable]) -and (-not [bool]$_.Exclu) })
    $nAvant = @($valides | Where-Object { [string]$_.Etat -eq 'Avant' }).Count
    $nApres = @($valides | Where-Object { [string]$_.Etat -eq 'Apres' }).Count
    $avant = [string]$e.Avant
    if (-not $avant) { $avant = 'le réglage de départ' }
    $apres = [string]$e.Apres
    if (-not $apres) { $apres = 'votre changement' }
    # Passage conseillé : même règle qu'avant (Avant tant qu'il n'y en a pas, puis Après, puis en alternant)
    $prochain = 'Avant'
    if ($script:MesEssaiPassageEnCours) { $t = 'Passage en cours : restez dans le jeu jusqu''au son de fin, puis revenez ici.' }
    elseif (($nAvant -eq 0) -and ($nApres -eq 0)) { $t = 'Prochaine étape : remplissez l’’étape 1 et lisez l’’étape 2. Puis, avec le réglage de départ en place, appuyez sur le bouton vert.' }
    elseif ($nApres -eq 0) { $prochain = 'Apres'; $t = ('Prochaine étape : faites maintenant votre changement (« {0} »). Relancez le jeu si besoin, revenez au même endroit, puis appuyez sur le bouton vert.' -f $apres) }
    elseif ($nAvant -eq 0) { $t = ('Il manque un passage Avant : remettez « {0} », puis appuyez sur le bouton vert.' -f $avant) }
    else {
        $suivant = ('Après (faites d''abord « {0} »)' -f $apres)
        $prochain = 'Apres'
        if ($nAvant -le $nApres) { $suivant = ('Avant (remettez d''abord « {0} »)' -f $avant); $prochain = 'Avant' }
        $t = ('Résultat à l’’étape 4. Pour un résultat plus sûr, ajoutez des passages en alternant Avant et Après. Passage conseillé : {0}.' -f $suivant)
    }
    $script:UI.TxtMesEssaiEtape.Text = $t
    $script:MesEssaiProchainEtat = $prochain
    if ($prochain -eq 'Apres') { $script:UI.BtnMesEssaiSuivant.Content = 'Mesurer un passage Après' }
    else { $script:UI.BtnMesEssaiSuivant.Content = 'Mesurer un passage Avant' }
}

# Bouton vert de l'encadré « En bref » : lance le passage conseillé par Update-MesEssaiEtape (Avant ou Après)
function Start-MesEssaiSuivant {
    $etat = [string]$script:MesEssaiProchainEtat
    if ($etat -ne 'Apres') { $etat = 'Avant' }
    Start-MesEssaiPassage -Etat $etat
}

function Update-MesEssaiAffichage {
    $e = $script:MesEssai
    $passages = @(@($e.Passages) | Where-Object { $_ -is [hashtable] })
    $items = @(foreach ($p in $passages) {
        $s = $p.Stats
        $item = New-Object OptimiseurPC.Item
        $item.Id = [string]$p.Numero
        $item.Etat = 'Avant'
        if ([string]$p.Etat -eq 'Apres') { $item.Etat = 'Après' }
        $item.Description = Format-MesDateEssai ([string]$p.Debut) 'dd/MM HH:mm'
        $item.Info = Format-MesAffichage (Get-MesNombreEssai $s 'FpsMoy')
        $item.Avis = (Format-MesAffichage (Get-MesNombreEssai $s 'Bas1')) + ' / ' + (Format-MesAffichage (Get-MesNombreEssai $s 'Bas01'))
        $item.Cle = Format-MesPuissancePassage $s
        $item.Chemin = (Format-MesAffichage (Get-MesNombreEssai $s 'TempMoy') 'N0') + ' / ' + (Format-MesAffichage (Get-MesNombreEssai $s 'TempMax') 'N0') + ' °C'
        $item.Source = (Format-MesAffichage (Get-MesNombreEssai $s 'CpuMoy') 'N0') + ' / ' + (Format-MesAffichage (Get-MesNombreEssai $s 'GpuMoy') 'N0') + ' %'
        $rq = New-Object 'System.Collections.Generic.List[string]'
        if ([bool]$p.Exclu) { $rq.Add('ÉCARTÉ') }
        if ([bool]$s.SecteurVariable) { $rq.Add('chargeur changé pendant le passage') }
        elseif ($null -ne $s.SecteurDebut) { $rq.Add((Format-MesEssaiSecteur $s.SecteurDebut)) }
        if (-not [bool]$p.PresentMon.Utilise) { $rq.Add('sans images par seconde') }
        foreach ($x in @($p.Remarques)) { if ($x) { $rq.Add([string]$x) } }
        $item.Nom = ($rq -join ' ; ')
        $item
    })
    $script:UI.GrilleMesEssaiPassages.ItemsSource = @($items)
    $verdict = Get-MesVerdictEssai -Passages $passages
    $phrase = [string]$verdict.Phrase
    if (@($verdict.Fragilites).Count -gt 0) { $phrase += ' Conclusion fragile : voir le détail ci-dessous.' }
    $script:UI.TxtMesEssaiVerdict.Text = $phrase
    $couleur = 'neutre'
    if ($verdict.Pret) { $couleur = $verdict.Niveau }
    Set-MesCouleur $script:UI.TxtMesEssaiVerdict $couleur
    $script:UI.TxtMesEssaiDetail.Text = Format-MesEssaiRapport -Essai $e -Verdict $verdict
    if ($e.Dossier) {
        $script:UI.TxtMesEssaiResume.Text = ('Essai affiché : « {0} », {1} passage(s) Avant et {2} Après retenus ({3} écarté(s)). Dossier : {4}' -f $e.Nom, $verdict.NAvant, $verdict.NApres, $verdict.NEcartes, $e.Dossier)
    } else {
        $script:UI.TxtMesEssaiResume.Text = 'Nouvel essai : il sera enregistré au premier passage.'
    }
    Update-MesEssaiEtape
    Update-MesEssaiBoutons
}

function Update-MesEssaiPm {
    $exe = Get-MesExePresentMon
    if ($exe) {
        $script:UI.TxtMesEssaiPm.Text = ('PresentMon trouvé ({0}) : les images par seconde du jeu seront mesurées à chaque passage.' -f [IO.Path]::GetFileName($exe))
        Set-MesCouleur $script:UI.TxtMesEssaiPm 'ok'
    } else {
        $script:UI.TxtMesEssaiPm.Text = 'PresentMon absent : l''essai fonctionne quand même, mais sans images par seconde le verdict ne porte que sur consommation et températures. Pour mesurer les images par seconde, appuyez sur « Télécharger PresentMon (Intel) » : outil gratuit d’’Intel, environ 1 Mo, téléchargé seulement après votre accord.'
        Set-MesCouleur $script:UI.TxtMesEssaiPm 'attention'
    }
}

# ---------- Passages écartés, résultat, liste des essais ----------
function Switch-MesEssaiExclusion {
    if ($script:MesEssaiPassageEnCours) { Show-Message 'Attendez la fin du passage en cours.'; return }
    $coches = @(Get-Selection $script:UI.GrilleMesEssaiPassages)
    if ($coches.Count -eq 0) { Show-Message 'Cochez d''abord le ou les passages à écarter ou à réintégrer (première colonne du tableau).'; return }
    $e = $script:MesEssai
    $numeros = @($coches | ForEach-Object { [string]$_.Id })
    $faits = New-Object 'System.Collections.Generic.List[string]'
    foreach ($p in @($e.Passages)) {
        if ($numeros -notcontains [string]$p.Numero) { continue }
        $p.Exclu = -not [bool]$p.Exclu
        if ($p.FichierJson -and $e.Dossier) { Save-MesJson -Chemin (Join-Path $e.Dossier ([string]$p.FichierJson)) -Objet (Get-MesPassagePourFichier -Passage $p) }
        $mot = 'réintégré'
        if ($p.Exclu) { $mot = 'écarté' }
        $faits.Add(('n° {0} {1}' -f $p.Numero, $mot))
    }
    Save-MesEssaiCourant
    Update-MesEssaiAffichage
    Write-Journal ('Essai avant / après : passage(s) ' + ($faits -join ', ') + '. Aucun fichier supprimé.')
}

function Copy-MesEssaiResultat {
    Save-MesEssaiCourant
    $texte = Format-MesEssaiRapport -Essai $script:MesEssai
    Set-PressePapiers $texte
    $script:UI.TxtMesEssaiDetail.Text = $texte
    Write-Journal 'Résultat de l''essai avant / après copié dans le presse-papiers.'
}

function Open-MesEssaiDossier {
    $e = $script:MesEssai
    if ($e -and $e.Dossier -and (Test-Path -LiteralPath $e.Dossier)) { Open-MesDossier -Dossier $e.Dossier; return }
    Open-MesDossier -Dossier $script:MesDossierEssais
}

function Update-MesEssaiListe {
    $combo = $script:UI.ComboMesEssaiListe
    $combo.Items.Clear()
    foreach ($d in @(Get-MesDossiersEssais | Select-Object -First 60)) {
        $texte = $d.Name
        try {
            # Lecture légère : essai.json seul ; les passages sont comptés par leurs noms de fichiers
            $x = Read-MesJson -Chemin (Join-Path $d.FullName 'essai.json')
            $nAvant = 0
            $nApres = 0
            foreach ($fp in @(Get-ChildItem -LiteralPath $d.FullName -Filter 'passage_*.json' -File -ErrorAction SilentlyContinue)) {
                $txt = [IO.File]::ReadAllText($fp.FullName)
                if ($txt -match '"Etat"\s*:\s*"Avant"') { $nAvant++ } elseif ($txt -match '"Etat"\s*:\s*"Apres"') { $nApres++ }
            }
            $nom = [string]$x.Nom
            if (-not $nom) { $nom = $d.Name }
            $texte = ('{0} - {1} ({2} Avant, {3} Après)' -f (Format-MesDateEssai ([string]$x.Cree)), $nom, $nAvant, $nApres)
        } catch { }
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $texte
        $ci.Tag = $d.FullName
        [void]$combo.Items.Add($ci)
        if (($null -ne $script:MesEssai) -and ([string]$script:MesEssai.Dossier -eq $d.FullName)) { $combo.SelectedItem = $ci }
    }
    if (($combo.SelectedIndex -lt 0) -and ($combo.Items.Count -gt 0)) { $combo.SelectedIndex = 0 }
}

function Open-MesEssaiChoisi {
    if ($script:MesEssaiPassageEnCours) { Show-Message 'Attendez la fin du passage en cours.'; return }
    $sel = $script:UI.ComboMesEssaiListe.SelectedItem
    if ($null -eq $sel) { Show-Message 'Aucun essai enregistré pour l''instant.'; return }
    Save-MesEssaiCourant
    $script:MesEssai = Read-MesEssai -Dossier ([string]$sel.Tag)
    Set-MesEssaiFormulaire
    Update-MesEssaiAffichage
    $script:UI.TxtMesEssaiEtat.Text = ('Essai rouvert : « {0} ».' -f $script:MesEssai.Nom)
    Set-MesCouleur $script:UI.TxtMesEssaiEtat 'neutre'
}

function New-MesEssaiFormulaire {
    if ($script:MesEssaiPassageEnCours) { Show-Message 'Attendez la fin du passage en cours.'; return }
    Save-MesEssaiCourant
    $script:MesEssai = New-MesEssaiDefaut
    Set-MesEssaiFormulaire
    Update-MesEssaiAffichage
    Update-MesEssaiListe
    $script:UI.TxtMesEssaiEtat.Text = 'Nouvel essai : décrivez le changement à tester. L''essai précédent reste enregistré et peut être rouvert en bas de la page.'
    Set-MesCouleur $script:UI.TxtMesEssaiEtat 'neutre'
}

# ---------- Téléchargement de PresentMon (sur demande) ----------
function Start-MesTelechargementPresentMon {
    $existant = Get-MesExePresentMon
    if ($existant) {
        Update-MesPresentMon
        $controle = Test-MesPresentMonSigne -Chemin $existant -Editeur $script:MesPmEditeur
        if ($controle.Ok) {
            Show-Message ("PresentMon est déjà présent et signé par {1} :`n{0}`n`nIl est conservé tel quel : rien n'est téléchargé. Pour le remplacer, supprimez-le de ce dossier puis recommencez." -f $existant, $script:MesPmEditeur)
        } else {
            Show-Message ("Un fichier PresentMon est présent mais ne sera pas utilisé : {1}.`n{0}`n`nSupprimez-le (bouton « Ouvrir le dossier outils » du sous-onglet Images par seconde), puis recommencez pour télécharger la version vérifiée." -f $existant, $controle.Raison) -Avertissement
        }
        return
    }
    $texte = ("Télécharger PresentMon ?`n`n- Outil gratuit d'Intel, licence MIT (code source public).`n- Environ 1 Mo : application console PresentMon 2.6.0 ({0:N0} octets).`n- Source : page officielle des versions du dépôt GitHub GameTechDev/PresentMon :`n  {1}`n`nAvant de le garder, l'Optimiseur vérifie la taille, l'empreinte SHA-256 et la signature numérique d'{2}. Le fichier est placé dans {3} ; rien n'est installé. Pour revenir en arrière, supprimez ce fichier.`n`nLancer le téléchargement ?" -f $script:MesPmTaille, $script:MesPmUrl, $script:MesPmEditeur, $script:MesDossierOutils)
    if (-not (Confirm-Action $texte)) { return }
    $entree = @{ Url = $script:MesPmUrl; Dossier = $script:MesDossierOutils; NomFichier = $script:MesPmNomFichier; Taille = $script:MesPmTaille; Sha256 = $script:MesPmSha256; Editeur = $script:MesPmEditeur }
    $ok = Start-Tache -Nom 'Téléchargement de PresentMon' -Code 'Invoke-MesTelechargementPresentMon -Entree $Entree' -Entree $entree -ALaFin { Show-MesTelechargementPresentMon }
    if ($ok) {
        foreach ($t in @($script:UI.TxtMesPmEtat, $script:UI.TxtMesEssaiPm)) { $t.Text = 'Téléchargement de PresentMon en cours (environ 1 Mo), puis vérification...'; Set-MesCouleur $t 'neutre' }
    }
}

function Show-MesTelechargementPresentMon {
    $r = $Sync.Resultat
    Update-MesPresentMon
    if (-not ($r -is [hashtable])) { Show-Message 'Téléchargement de PresentMon : aucun résultat. Aucun fichier n''a été gardé. Vérifiez la connexion à Internet, puis réessayez.' -Avertissement; return }
    Write-Journal ([string]$r.Message)
    if ($r.Ok) { Show-Message ([string]$r.Message) }
    else { Show-Message ([string]$r.Message + "`n`nAucun fichier n'a été gardé. Vous pouvez réessayer plus tard, ou déposer vous-même l'exécutable console dans " + $script:MesDossierOutils + '.') -Avertissement }
}
