# =====================================================================================================
# Module autotest : fonctions du fil de l'interface (carte « Autotest de l'Optimiseur », onglet Maintenance)
# Déroulement : 1. étapes du fil de l'interface, une par passage de minuterie (chargement et affichage de chaque
# onglet, contrôles, fonctions d'interface en lecture) ; 2. tâche de fond « Autotest » (Start-Tache, mise en file
# derrière les tâches lancées par l'ouverture des onglets) ; 3. contrôles finaux et rapport.
# Convention des tests d'interface : param($AutoR, $AutoC, $AutoEtape), comme les blocs du code commun.
# =====================================================================================================

# Ligne d'avancement sous le résultat. $Couleur : nom d'une couleur du thème ($script:Couleurs : 'Ok', 'Attention',
# 'Alerte', 'Info', 'TexteSecondaire'...) ; un code « #RRGGBB » reste accepté par Get-Pinceau.
function Set-AutoTexteEtat {
    param([string]$Texte, [string]$Couleur = 'TexteSecondaire')
    $script:UI.TxtAutoEtat.Text = $Texte
    $script:UI.TxtAutoEtat.Foreground = Get-Pinceau $Couleur
}

# Résultat global en mots simples (encadré au-dessus du détail). $Niveau : 'Info' (en cours), 'Ok', 'Attention', 'Alerte'.
# Le dernier résultat est aussi gardé dans $script:AutoResultatSimple (lisible par la page Aide de la base).
function Set-AutoResultatSimple {
    param([string]$Niveau, [string]$Titre, [string]$Conseil = '')
    # Icônes Segoe Fluent Icons / MDL2 : Info, CheckMark (coche), Warning (triangle), Error (cercle barré)
    $icones = @{ Info = [string][char]0xE946; Ok = [string][char]0xE73E; Attention = [string][char]0xE7BA; Alerte = [string][char]0xE783 }
    if (-not $icones.ContainsKey($Niveau)) { $Niveau = 'Info' }
    $script:UI.TxtAutoResultatIcone.Text = $icones[$Niveau]
    $script:UI.TxtAutoResultatIcone.Foreground = Get-Pinceau $Niveau
    $script:UI.TxtAutoResultat.Text = $Titre
    $script:UI.TxtAutoResultat.Foreground = Get-Pinceau $Niveau
    $script:UI.TxtAutoResultatConseil.Text = $Conseil
    $script:UI.BrdAutoResultat.BorderBrush = Get-Pinceau $Niveau
    $script:UI.BrdAutoResultat.Visibility = [System.Windows.Visibility]::Visible
    $script:AutoResultatSimple = @{ Niveau = $Niveau; Titre = $Titre; Conseil = $Conseil; Fichier = [string]$script:AutoFichier; Date = Get-Date }
}

# Pluriel simple : « 1 problème trouvé », « 3 problèmes trouvés »
function Format-AutoNombre {
    param([int]$Nombre, [string]$Singulier, [string]$Pluriel)
    if ($Nombre -le 1) { return ('{0} {1}' -f $Nombre, $Singulier) }
    return ('{0} {1}' -f $Nombre, $Pluriel)
}

# Phrase simple du résultat final, d'après les comptes (aucune règle de statut modifiée : seuls Échec et Avertissement comptent)
function Get-AutoResultatFinal {
    param([hashtable]$Compte, [string]$Interrompu = '')
    $echecs = [int]$Compte['Echec']
    $avertissements = [int]$Compte['Avertissement']
    if ($Interrompu) {
        return @{ Niveau = 'Alerte'; Titre = 'L’’autotest s’’est arrêté avant la fin.'; Conseil = 'Envoyez quand même le rapport : appuyez sur « Copier le rapport », puis collez-le dans votre message au développeur.' }
    }
    if ($echecs -gt 0) {
        $titre = (Format-AutoNombre $echecs 'problème trouvé' 'problèmes trouvés') + ' : envoyez le rapport.'
        $conseil = 'Appuyez sur « Copier le rapport », puis collez-le dans votre message au développeur.'
        if ($avertissements -gt 0) { $conseil = ('Il y a aussi {0}. ' -f (Format-AutoNombre $avertissements 'point à vérifier' 'points à vérifier')) + $conseil }
        return @{ Niveau = 'Alerte'; Titre = $titre; Conseil = $conseil }
    }
    if ($avertissements -gt 0) {
        return @{ Niveau = 'Attention'; Titre = ('Pas de panne, mais {0} : envoyez le rapport.' -f (Format-AutoNombre $avertissements 'point à vérifier' 'points à vérifier')); Conseil = 'Appuyez sur « Copier le rapport », puis collez-le dans votre message au développeur.' }
    }
    return @{ Niveau = 'Ok'; Titre = 'Tout fonctionne.'; Conseil = 'Aucun problème trouvé. Envoyez le rapport seulement si le développeur vous le demande.' }
}

# =====================================================================================================
# POINT D'ENTRÉE PUBLIC pour la page Aide (agent principal, src/base.ps1) : « Un souci ? Aide ».
# Affiche la carte de l'autotest (onglet Maintenance) puis lance l'autotest, exactement comme le bouton
# « Lancer l'autotest » (Start-Autotest, inchangée). Aucun paramètre. Renvoie $true si l'autotest vient de démarrer,
# $false sinon (déjà en cours, ou une autre tâche occupe la voie : un message l'explique alors à l'utilisateur).
# Le résultat simple de la dernière exécution reste lisible dans $script:AutoResultatSimple
# (@{ Niveau; Titre; Conseil; Fichier; Date }, $null tant qu'aucun autotest n'a été lancé pendant la séance).
# =====================================================================================================
function Start-AutoTestDepuisAide {
    try {
        Select-AutoMaintenance $null
        # Mise en page immédiate de l'onglet affiché, pour que la carte puisse être amenée à l'écran
        if ($script:Fenetre) { $script:Fenetre.UpdateLayout() }
        Show-AutoCarte $null
    } catch { Write-Journal ('Autotest : affichage de la carte impossible depuis l''aide (' + $_.Exception.Message + ').') }
    $dejaEnCours = [bool]$script:AutoEtat
    # Aucune sortie parasite : la fonction ne renvoie que le booléen
    $null = Start-Autotest
    return ((-not $dejaEnCours) -and [bool]$script:AutoEtat)
}

# Noms de comptes à masquer dans le rapport (en plus des chemins \Users\<profil>)
function Get-AutoMasques {
    $noms = New-Object System.Collections.Generic.List[string]
    if ($env:USERNAME) { $noms.Add([string]$env:USERNAME) }
    if ($env:COMPUTERNAME) { $noms.Add([string]$env:COMPUTERNAME) }
    $compte = [string]$script:CompteAdmin
    if ($compte -match '\\([^\\]+)$') { $noms.Add([string]$matches[1]) } elseif ($compte) { $noms.Add($compte) }
    return @($noms | Where-Object { $_ -and ($_.Length -ge 3) } | Select-Object -Unique)
}

# Correspondance des numéros de ligne : la ligne N du code commun est la ligne DebutCommun + N d'OptimiseurPC.ps1
function Get-AutoRepere {
    $repere = @{ DebutCommun = 0; NbLignesCommun = 0 }
    try { $repere.NbLignesCommun = @(([string]$script:CodeCommun) -split "`n").Count } catch { }
    try {
        if ($script:AutoCheminScript -and (Test-Path -LiteralPath $script:AutoCheminScript)) {
            # Lecture complète (pas de ReadLines interrompu : le fichier du script ne reste pas ouvert)
            $lignes = [IO.File]::ReadAllLines($script:AutoCheminScript)
            for ($i = 0; $i -lt $lignes.Length; $i++) {
                if ($lignes[$i] -eq '$CodeCommun = @''') { $repere.DebutCommun = $i + 1; break }
            }
        }
    } catch { }
    return $repere
}

# Option « Capteurs ASUS » déjà activée par l'utilisateur (onglet Mesure) : seule condition pour lire l'interface ASUS
function Get-AutoAsusActif {
    if ($script:AsusActif) { return $true }
    try {
        if (Get-Command -Name 'Read-MesReglages' -CommandType Function -ErrorAction SilentlyContinue) { return [bool](Read-MesReglages).AsusActif }
    } catch { }
    return $false
}

# Données simples transmises à la tâche de fond (aucun objet WPF)
function New-AutoContexte {
    param([bool]$Internet)
    $ctx = [hashtable]::Synchronized(@{})
    $ctx.Internet = $Internet
    $ctx.CodeCommun = [string]$script:CodeCommun
    $ctx.CheminScript = [string]$script:AutoCheminScript
    $ctx.AppVersion = [string]$script:AppVersion
    $ctx.DossierDonnees = [string]$script:DossierDonnees
    $ctx.FichierJournal = [string]$script:FichierJournal
    $ctx.ModeConsole = [bool]$script:ModeConsole
    $ctx.EstConsole = [bool]$script:Appareil.EstConsole
    $ctx.Modele = [string]$script:Appareil.Modele
    $ctx.Fabricant = [string]$script:Appareil.Fabricant
    $ctx.Famille = [string]$script:Appareil.Famille
    $ctx.AutreCompte = [bool]$script:AutreCompte
    $ctx.CompteAdmin = [string]$script:CompteAdmin
    $ctx.PcGere = [bool]$script:PcGere
    $ctx.ErreurCompilationGroupee = [string]$script:ErreurCompilationGroupee
    $ctx.XbmErreurCSharp = [string]$script:XbmErreurCSharp
    $ctx.VeiErreurCSharp = [string]$script:VeiErreurCSharp
    $ctx.WifiErreurCompilation = [string]$script:WifiErreurCompilation
    $ctx.MesErreursCompilation = @(@($script:MesErreursCompilation) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $ctx.AsusActif = [bool](Get-AutoAsusActif)
    $ctx.WifiGuidSousGroupe = [string]$script:WifiGuidSousGroupe
    $ctx.WifiGuidEconomie = [string]$script:WifiGuidEconomie
    $ctx.WifiMotifBande = [string]$script:WifiMotifBande
    $ctx.CultureInterface = [string](Get-Culture).Name
    $ctx.LangueInterface = [string](Get-UICulture).Name
    $ctx.StaInterface = ([Threading.Thread]::CurrentThread.GetApartmentState() -eq [Threading.ApartmentState]::STA)
    $ctx.DemarrageProcessus = [Diagnostics.Process]::GetCurrentProcess().StartTime
    $ctx.Masques = @(Get-AutoMasques)
    $ctx.Repere = Get-AutoRepere
    $ctx.UrlVersion = [string]$script:AutoUrlVersion
    $ctx.RalRequetes = @([string]$script:AutoJeuRal)
    $ctx.FichierRapport = ''
    $ctx.Total = 0
    $ctx.RangDepart = 0
    $ctx.Memo = [hashtable]::Synchronized(@{})
    return $ctx
}

# Module affiché pour un onglet principal
function Get-AutoModuleOnglet {
    param([string]$Nom)
    switch ($Nom) {
        'OngletBilan' { return 'Console' }
        'OngletJeux' { return 'Jeux' }
        'OngletMesure' { return 'Mesure' }
        'OngletReseau' { return 'Réseau' }
    }
    return 'Base'
}

# Étapes du fil de l'interface, exécutées une par passage de minuterie
function Get-AutoEtapesInterface {
    $etapes = New-Object System.Collections.ArrayList
    foreach ($onglet in @($script:UI.Onglets.Items)) {
        if (-not ($onglet -is [System.Windows.Controls.TabItem])) { continue }
        $nom = [string]$onglet.Name
        if (-not $nom) { continue }
        [void]$etapes.Add(@{ Type = 'Test'; Module = (Get-AutoModuleOnglet $nom); Nom = ('Onglet « {0} » : chargement et affichage' -f [string]$onglet.Header); Fonction = 'Test-AutoOnglet'; Onglet = $nom })
    }
    [void]$etapes.Add(@{ Type = 'Action'; Nom = 'Retour à l''onglet Maintenance'; Fonction = 'Select-AutoMaintenance' })
    [void]$etapes.Add(@{ Type = 'Action'; Nom = 'Carte de l''autotest visible'; Fonction = 'Show-AutoCarte' })
    $tests = @(
        @('Interface', 'Thème graphique chargé en entier', 'Test-AutoTheme'),
        @('Interface', 'Contrôles nommés de la fenêtre', 'Test-AutoControles'),
        @('Interface', 'Onglets des modules présents', 'Test-AutoOngletsModules'),
        @('Interface', 'Fonctions du script toutes définies', 'Test-AutoFonctionsScript'),
        @('Base', 'Tableau de bord (Update-TableauDeBord)', 'Test-AutoTableauDeBord'),
        @('Base', 'Éléments à rétablir (Get-ElementsARetablir)', 'Test-AutoRetablir'),
        @('Base', 'Jeux à anti-triche sensible (Get-JeuxAntiTricheSensibles)', 'Test-AutoAntiTriche'),
        @('Base', 'Textes des profils de puissance (Get-TexteProfils)', 'Test-AutoTexteProfils'),
        @('Console', 'Mode Xbox vu par la base (Get-XbmEtat)', 'Test-AutoXbmEtat'),
        @('Jeux', 'Base de fiches intégrée', 'Test-AutoBaseFiches'),
        @('Jeux', 'Recherche de fiche (Find-FicheJeu)', 'Test-AutoFindFiche'),
        @('Jeux', 'Jeux détectés au démarrage', 'Test-AutoJeuxDetectes'),
        @('Jeux', 'Fiches des jeux (Get-TexteFiche)', 'Test-AutoFichesJeux'),
        @('Jeux', 'Requêtes ROG Ally Life (Get-RalRequetes)', 'Test-AutoRalRequetes'),
        @('Mesure', 'Réglages du module (Read-MesReglages)', 'Test-AutoMesReglages')
    )
    foreach ($t in $tests) { [void]$etapes.Add(@{ Type = 'Test'; Module = $t[0]; Nom = $t[1]; Fonction = $t[2] }) }
    return ,$etapes
}

# ---------- Lancement ----------
function Start-Autotest {
    if ($script:AutoEtat) { Show-Message 'L''autotest est déjà en cours : attendez sa fin.'; return }
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Attendez sa fin, puis relancez l''autotest.' -f $script:Tache.Nom) -Avertissement; return }
    if (-not (Test-Path -LiteralPath $script:AutoDossier)) { [void](New-Item -ItemType Directory -Path $script:AutoDossier -Force -ErrorAction Stop) }
    $script:AutoDebut = Get-Date
    $script:AutoFichier = Join-Path $script:AutoDossier ('autotest_{0}.txt' -f $script:AutoDebut.ToString('yyyy-MM-dd_HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture))
    $script:AutoRapportTexte = ''
    $ctx = New-AutoContexte -Internet ([bool]$script:UI.ChkAutoInternet.IsChecked)
    $ctx.FichierRapport = $script:AutoFichier
    $script:AutoContexte = $ctx
    $script:AutoCollection = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
    $script:UI.GrilleAuto.ItemsSource = $script:AutoCollection
    $script:UI.TxtAutoDetail.Text = ''
    $script:AutoNbAffiches = 0
    $Sync.AutoResultats = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
    $Sync.AutoProgression = $null
    $script:AutoEtapes = Get-AutoEtapesInterface
    $script:AutoIndexEtape = 0
    $nbInterface = @($script:AutoEtapes | Where-Object { $_.Type -eq 'Test' }).Count
    $nbFond = @(Get-AutoTests | Where-Object { $ctx.Internet -or (-not $_.Internet) }).Count
    # + 2 contrôles finaux (tâches lancées par les onglets, journal pendant l'autotest)
    $ctx.Total = $nbInterface + $nbFond + 2
    $ctx.RangDepart = $nbInterface
    Add-AutoTrace -Contexte $ctx -Texte 'AUTOTEST DE L''OPTIMISEUR PC : rapport en cours d''écriture. Si l''application s''est fermée pendant l''autotest, envoyez ce fichier tel quel : la dernière ligne « EN COURS » indique le test qui l''a fermée.'
    Add-AutoTrace -Contexte $ctx -Texte ('Début : {0:dd/MM/yyyy HH:mm:ss} ; version {1} ; {2} tests prévus ; tests Internet : {3}' -f $script:AutoDebut, $ctx.AppVersion, $ctx.Total, (Format-AutoValeur ([bool]$ctx.Internet)))
    Add-AutoTrace -Contexte $ctx -Texte '---- Tests du fil de l''interface ----'
    $script:UI.BtnAutoLancer.IsEnabled = $false
    $script:UI.BarAuto.Value = 0
    $script:UI.BarAuto.Visibility = [System.Windows.Visibility]::Visible
    Set-AutoResultatSimple -Niveau 'Info' -Titre 'Vérification en cours…' -Conseil 'Patientez 1 à 3 minutes. Chaque onglet s’’ouvre un instant au début : c’’est normal.'
    Set-AutoTexteEtat 'Autotest en cours : contrôle de l''interface (chaque onglet s''ouvre un instant)...'
    Write-Journal ('Autotest : démarrage, {0} tests prévus. Rapport : {1}' -f $ctx.Total, $script:AutoFichier)
    $script:AutoEtat = 'Interface'
    if (-not $script:AutoMinuterie) {
        $script:AutoMinuterie = New-Object System.Windows.Threading.DispatcherTimer
        $script:AutoMinuterie.Interval = [TimeSpan]::FromMilliseconds($script:AutoDelaiInterfaceMs)
        $script:AutoMinuterie.add_Tick({ Invoke-AutoTic })
    }
    $script:AutoMinuterie.Start()
}

# Passage de minuterie : pas d'Invoke-Securise ici (une boîte de message à chaque passage serait bloquante) ;
# toute erreur interne termine proprement l'autotest et l'écrit dans le journal.
function Invoke-AutoTic {
    try {
        if ($script:AutoEtat -eq 'Interface') {
            if ($script:AutoIndexEtape -lt $script:AutoEtapes.Count) {
                $etape = $script:AutoEtapes[$script:AutoIndexEtape]
                $script:AutoIndexEtape++
                Invoke-AutoEtape -Etape $etape
            } else {
                $script:AutoEtat = 'AttenteFond'
                Add-TacheEnAttente { Start-AutoFond }
                Update-AutoAttente
            }
        } elseif ($script:AutoEtat -eq 'AttenteFond') {
            Update-AutoAttente
        } elseif ($script:AutoEtat -eq 'Fond') {
            Update-AutoGrille
            Update-AutoProgression
            # Tâche terminée sans passer par -ALaFin : elle a été annulée (bouton « Annuler la tâche »)
            if ((-not $script:Tache) -or ([string]$script:Tache.Nom -ne $script:AutoNomTache)) {
                Complete-Autotest -Interrompu 'tâche de fond arrêtée avant la fin (bouton « Annuler la tâche » ?)'
            }
        }
    } catch {
        $message = $_.Exception.Message
        Write-Journal ('Autotest : erreur interne : ' + $message)
        try { Complete-Autotest -Interrompu ('erreur interne de l''autotest : ' + $message) }
        catch {
            if ($script:AutoMinuterie) { $script:AutoMinuterie.Stop() }
            $script:AutoEtat = ''
            $script:UI.BtnAutoLancer.IsEnabled = $true
        }
    }
}

function Invoke-AutoEtape {
    param([hashtable]$Etape)
    if ($Etape.Type -eq 'Action') {
        try { & $Etape.Fonction $Etape } catch { Write-Journal ('Autotest : étape « {0} » impossible : {1}' -f $Etape.Nom, $_.Exception.Message) }
        return
    }
    $rang = $Sync.AutoResultats.Count + 1
    Set-AutoTexteEtat ('Autotest en cours : test {0} / {1} : {2} / {3}' -f $rang, $script:AutoContexte.Total, $Etape.Module, $Etape.Nom)
    Set-AutoBarre $rang
    [void](Invoke-AutoTestInterface -Module $Etape.Module -Nom $Etape.Nom -Fonction $Etape.Fonction -Etape $Etape)
    Update-AutoGrille
}

# Un test du fil de l'interface : exception = « Échec » détaillé ; erreur non bloquante = « Avertissement »
function Invoke-AutoTestInterface {
    param([string]$Module, [string]$Nom, [string]$Fonction, [hashtable]$Etape)
    $ctx = $script:AutoContexte
    $res = New-AutoResultat
    $chrono = [Diagnostics.Stopwatch]::StartNew()
    Add-AutoTrace -Contexte $ctx -Texte ('EN COURS : {0} / {1}' -f $Module, $Nom)
    try {
        $sortie = & $Fonction $res $ctx $Etape 2>&1
        $nbErreurs = 0
        foreach ($element in @($sortie)) {
            if ($element -is [System.Management.Automation.ErrorRecord]) {
                $nbErreurs++
                if ($nbErreurs -le 8) { Add-AutoLigne $res ('Erreur non bloquante : ' + (Format-AutoErreur -Erreur $element -Repere $ctx.Repere -Court)) }
            }
        }
        if ($nbErreurs -gt 0) {
            Set-AutoStatut $res 'Avertissement'
            if ($nbErreurs -gt 8) { Add-AutoLigne $res ('... {0} autre(s) erreur(s) non bloquante(s).' -f ($nbErreurs - 8)) }
        }
    } catch {
        Set-AutoStatut $res 'Échec'
        $res.Exception = Format-AutoErreur -Erreur $_ -Repere $ctx.Repere
    }
    $chrono.Stop()
    $enregistrement = Complete-AutoResultat -Resultat $res -Module $Module -Nom $Nom -DureeMs $chrono.ElapsedMilliseconds -Phase 'Interface' -Masques @($ctx.Masques)
    [void]$Sync.AutoResultats.Add($enregistrement)
    Add-AutoTrace -Contexte $ctx -Texte (Format-AutoResultatTexte $enregistrement -AvecModule)
    return $enregistrement
}

function Set-AutoBarre {
    param([int]$Rang)
    $total = [int]$script:AutoContexte.Total
    if ($total -gt 0) { $script:UI.BarAuto.Value = [math]::Min(100, 100 * $Rang / $total) }
}

function Update-AutoAttente {
    if ($script:Tache) { Set-AutoTexteEtat ('Autotest : en attente de la fin de la tâche « {0} » (lancée par l''ouverture d''un onglet), puis tests en tâche de fond.' -f $script:Tache.Nom) }
    else { Set-AutoTexteEtat 'Autotest : démarrage des tests en tâche de fond...' }
}

function Update-AutoProgression {
    $p = $Sync.AutoProgression
    if (-not $p) { return }
    Set-AutoTexteEtat ('Autotest en cours (tâche de fond) : test {0} / {1} : {2}' -f $p.Rang, $script:AutoContexte.Total, $p.Texte)
    Set-AutoBarre ([int]$p.Rang)
}

# Ajoute à la grille les résultats arrivés depuis le dernier passage
function Update-AutoGrille {
    if (-not $script:AutoCollection) { return }
    $liste = $Sync.AutoResultats
    if (-not $liste) { return }
    $dernier = $null
    while ($script:AutoNbAffiches -lt $liste.Count) {
        $enregistrement = $liste[$script:AutoNbAffiches]
        $script:AutoNbAffiches++
        $item = New-Object OptimiseurPC.Item
        $item.Id = [string]$script:AutoNbAffiches
        $item.Source = [string]$enregistrement.Module
        $item.Nom = [string]$enregistrement.Nom
        $item.Etat = [string]$enregistrement.Statut
        $item.Info = Format-AutoDuree ([double]$enregistrement.DureeMs)
        $item.Description = [string]$enregistrement.Resume
        $item.Avis = [string]$enregistrement.Detail
        $item.Valeur = [double]$enregistrement.DureeMs
        $script:AutoCollection.Add($item)
        $dernier = $item
    }
    # Pas de ScrollIntoView : il ferait défiler toute la page Maintenance pendant l'autotest
}

function Start-AutoFond {
    if ($script:AutoEtat -ne 'AttenteFond') { return }
    try {
        $ok = Start-Tache -Nom $script:AutoNomTache -Code '$Sync.Resultat = Invoke-AutoTests -Entree $Entree' -Entree @{ Contexte = $script:AutoContexte } -ALaFin { Complete-Autotest }
        if ($ok) { $script:AutoEtat = 'Fond'; Set-AutoTexteEtat 'Autotest en cours : tests en tâche de fond...' }
        else { Complete-Autotest -Interrompu 'tâche de fond non lancée (une autre tâche était en cours)' }
    } catch {
        Complete-Autotest -Interrompu ('tâche de fond non lancée : ' + $_.Exception.Message)
    }
}

# ---------- Fin : contrôles finaux, rapport, affichage ----------
function Get-AutoComptes {
    param([object[]]$Resultats)
    $compte = @{ Total = 0; OK = 0; Echec = 0; Avertissement = 0; NonApplicable = 0 }
    foreach ($x in $Resultats) {
        $compte['Total'] = $compte['Total'] + 1
        switch ([string]$x.Statut) {
            'OK' { $compte['OK'] = $compte['OK'] + 1 }
            'Échec' { $compte['Echec'] = $compte['Echec'] + 1 }
            'Avertissement' { $compte['Avertissement'] = $compte['Avertissement'] + 1 }
            'Non applicable' { $compte['NonApplicable'] = $compte['NonApplicable'] + 1 }
        }
    }
    return $compte
}

function Complete-Autotest {
    param([string]$Interrompu = '')
    if ((-not $script:AutoEtat) -or ($script:AutoEtat -eq 'Fin')) { return }
    $script:AutoEtat = 'Fin'
    try {
        Update-AutoGrille
        if (-not $Interrompu) {
            Set-AutoTexteEtat 'Autotest : contrôles finaux et rédaction du rapport...'
            [void](Invoke-AutoTestInterface -Module 'Interface' -Nom 'Tâches lancées par l''ouverture des onglets' -Fonction 'Test-AutoTachesOnglets' -Etape @{})
        }
        [void](Invoke-AutoTestInterface -Module 'Interface' -Nom 'Erreurs écrites dans le journal pendant l''autotest' -Fonction 'Test-AutoJournalPendant' -Etape @{})
        Update-AutoGrille
        $texte = New-AutoRapport -Interrompu $Interrompu
        $script:AutoRapportTexte = $texte
        try { [IO.File]::WriteAllText($script:AutoFichier, $texte, (New-Object System.Text.UTF8Encoding($true))) }
        catch { Write-Journal ('Autotest : rapport non enregistré : ' + $_.Exception.Message) }
        $compte = Get-AutoComptes -Resultats @($Sync.AutoResultats.ToArray())
        $resume = ('Détail : {0} test(s) : {1} réussi(s), {2} échec(s), {3} avertissement(s), {4} non applicable(s). Rapport enregistré : {5}' -f $compte['Total'], $compte['OK'], $compte['Echec'], $compte['Avertissement'], $compte['NonApplicable'], $script:AutoFichier)
        $couleur = 'Ok'
        if ($compte['Echec'] -gt 0) { $couleur = 'Alerte' } elseif ($compte['Avertissement'] -gt 0) { $couleur = 'Attention' }
        if ($Interrompu) {
            $couleur = 'Alerte'
            $resume = ('Autotest interrompu ({0}) : résultats partiels. {1}' -f $Interrompu, $resume)
        } else { $resume = 'Autotest terminé. ' + $resume }
        $simple = Get-AutoResultatFinal -Compte $compte -Interrompu $Interrompu
        Set-AutoResultatSimple -Niveau $simple.Niveau -Titre $simple.Titre -Conseil $simple.Conseil
        Set-AutoTexteEtat $resume $couleur
        Write-Journal ('Autotest : {0} test(s), {1} échec(s), {2} avertissement(s). Rapport : {3}' -f $compte['Total'], $compte['Echec'], $compte['Avertissement'], $script:AutoFichier)
    } catch {
        Write-Journal ('Autotest : finalisation impossible : ' + $_.Exception.Message)
        Set-AutoTexteEtat ('Autotest : finalisation impossible ({0}). Le rapport partiel reste dans {1}.' -f $_.Exception.Message, $script:AutoDossier) 'Alerte'
        try { Set-AutoResultatSimple -Niveau 'Alerte' -Titre 'L’’autotest n’’a pas pu se terminer.' -Conseil 'Envoyez quand même le rapport partiel : appuyez sur « Copier le rapport », puis collez-le dans votre message au développeur.' } catch { }
    } finally {
        if ($script:AutoMinuterie) { $script:AutoMinuterie.Stop() }
        $script:UI.BtnAutoLancer.IsEnabled = $true
        $script:UI.BarAuto.Visibility = [System.Windows.Visibility]::Collapsed
        $script:AutoEtat = ''
    }
}

# Version de Windows pour l'en-tête du rapport (registre, lecture seule)
function Get-AutoTexteWindows {
    $cv = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    try {
        return ('{0} {1}, build {2}.{3}' -f [Microsoft.Win32.Registry]::GetValue($cv, 'EditionID', ''), [Microsoft.Win32.Registry]::GetValue($cv, 'DisplayVersion', ''), [Microsoft.Win32.Registry]::GetValue($cv, 'CurrentBuild', ''), [Microsoft.Win32.Registry]::GetValue($cv, 'UBR', ''))
    } catch { return 'non lue' }
}

# Dernières lignes du journal de l'application (mois courant, complété par le mois précédent si besoin)
function Get-AutoFinJournal {
    param([int]$Nombre = 80)
    $lignes = New-Object System.Collections.Generic.List[string]
    $fichiers = @(Get-ChildItem -LiteralPath $script:DossierDonnees -Filter 'journal_*.log' -File -ErrorAction SilentlyContinue | Sort-Object -Property Name -Descending | Select-Object -First 2)
    foreach ($f in $fichiers) {
        $contenu = @(Get-Content -LiteralPath $f.FullName -Encoding UTF8 -Tail $Nombre -ErrorAction SilentlyContinue | ForEach-Object { [string]$_ })
        if ($contenu.Count -gt 0) { $lignes.InsertRange(0, [string[]]$contenu) }
        if ($lignes.Count -ge $Nombre) { break }
    }
    $debut = [math]::Max(0, $lignes.Count - $Nombre)
    return @($lignes.GetRange($debut, $lignes.Count - $debut))
}

# Lignes du journal écrites depuis une date et correspondant à un motif (motif appliqué au message seul)
function Get-AutoLignesJournal {
    param([datetime]$Depuis, [string]$Motif, [string]$Exclure = '')
    $res = New-Object System.Collections.Generic.List[string]
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $limite = $Depuis.AddMilliseconds(-$Depuis.Millisecond)
    foreach ($f in @(Get-ChildItem -LiteralPath $script:DossierDonnees -Filter 'journal_*.log' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $limite } | Sort-Object -Property Name)) {
        foreach ($ligne in @(Get-Content -LiteralPath $f.FullName -Encoding UTF8 -ErrorAction SilentlyContinue)) {
            $m = [regex]::Match([string]$ligne, '^(\d{4}-\d{2}-\d{2}) \[(\d{2}:\d{2}:\d{2})\] (.*)$')
            if (-not $m.Success) { continue }
            $quand = [datetime]::MinValue
            if (-not [datetime]::TryParseExact(($m.Groups[1].Value + ' ' + $m.Groups[2].Value), 'yyyy-MM-dd HH:mm:ss', $ci, [Globalization.DateTimeStyles]::None, [ref]$quand)) { continue }
            if ($quand -lt $limite) { continue }
            $message = $m.Groups[3].Value
            if ($message -notmatch $Motif) { continue }
            if ($Exclure -and ($message -match $Exclure)) { continue }
            $res.Add([string]$ligne)
        }
    }
    return @($res)
}

function New-AutoRapport {
    param([string]$Interrompu = '')
    $ctx = $script:AutoContexte
    $resultats = @($Sync.AutoResultats.ToArray())
    $compte = Get-AutoComptes -Resultats $resultats
    $sb = New-Object System.Text.StringBuilder
    $duree = Format-AutoDuree (((Get-Date) - $script:AutoDebut).TotalMilliseconds)
    [void]$sb.AppendLine('AUTOTEST DE L''OPTIMISEUR PC')
    [void]$sb.AppendLine(('Date : {0:dd/MM/yyyy HH:mm:ss} (durée : {1})' -f $script:AutoDebut, $duree))
    [void]$sb.AppendLine('Version de l''application : ' + $ctx.AppVersion)
    [void]$sb.AppendLine(('Appareil : {0} {1} ; console reconnue : {2} ; profil console : {3}' -f $ctx.Fabricant, $ctx.Modele, (Format-AutoValeur ([bool]$ctx.EstConsole)), (Format-AutoValeur ([bool]$ctx.ModeConsole))))
    [void]$sb.AppendLine('Windows : ' + (Get-AutoTexteWindows))
    [void]$sb.AppendLine(('Windows PowerShell {0} ; culture {1}' -f $PSVersionTable.PSVersion, $ctx.CultureInterface))
    if ($ctx.Internet) { [void]$sb.AppendLine('Tests Internet : inclus (GitHub, rogallylife.com, latence).') }
    else { [void]$sb.AppendLine('Tests Internet : non inclus (case décochée).') }
    if ($Interrompu) { [void]$sb.AppendLine(('ATTENTION : autotest interrompu ({0}) : résultats partiels.' -f $Interrompu)) }
    [void]$sb.AppendLine(('Résumé : {0} test(s) : {1} OK, {2} échec(s), {3} avertissement(s), {4} non applicable(s).' -f $compte['Total'], $compte['OK'], $compte['Echec'], $compte['Avertissement'], $compte['NonApplicable']))
    if ([int]$ctx.Repere.DebutCommun -gt 0) {
        [void]$sb.AppendLine(('Numéros de ligne : la ligne N du code commun (pile « <Aucun fichier> » ou « <No file> ») est la ligne N + {0} d''OptimiseurPC.ps1 (code commun de {1} lignes).' -f $ctx.Repere.DebutCommun, $ctx.Repere.NbLignesCommun))
    }
    [void]$sb.AppendLine('Fichier : ' + $script:AutoFichier)
    [void]$sb.AppendLine('Confidentialité : noms de compte remplacés par <profil> ou <compte> ; ni nom de réseau Wi-Fi, ni adresse physique, ni numéro de série.')
    [void]$sb.AppendLine('À faire : envoyer ce rapport tel quel au développeur (bouton « Copier le rapport », carte Autotest de l''onglet Maintenance).')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('ÉCHECS ET AVERTISSEMENTS')
    $problemes = @($resultats | Where-Object { @('Échec', 'Avertissement') -contains [string]$_.Statut })
    if ($problemes.Count -eq 0) { [void]$sb.AppendLine('  (aucun)') }
    foreach ($p in $problemes) { [void]$sb.AppendLine(('  - [{0}] {1} / {2} : {3}' -f $p.Statut, $p.Module, $p.Nom, $p.Resume)) }
    [void]$sb.AppendLine('')
    $ordre = New-Object System.Collections.Generic.List[string]
    foreach ($m in @('Environnement', 'Composants C#', 'Interface', 'Base', 'Console', 'Jeux', 'Mesure', 'Réseau', 'Internet')) { $ordre.Add($m) }
    foreach ($x in $resultats) { if (-not $ordre.Contains([string]$x.Module)) { $ordre.Add([string]$x.Module) } }
    foreach ($module in $ordre) {
        $duModule = @($resultats | Where-Object { [string]$_.Module -eq $module })
        if ($duModule.Count -eq 0) { continue }
        [void]$sb.AppendLine(('==== {0} ====' -f $module))
        foreach ($x in $duModule) { [void]$sb.AppendLine((Format-AutoResultatTexte $x)) }
        [void]$sb.AppendLine('')
    }
    [void]$sb.AppendLine(('==== Journal de l''application : {0} dernières lignes ====' -f $script:AutoLignesJournal))
    foreach ($ligne in @(Get-AutoFinJournal -Nombre $script:AutoLignesJournal)) { [void]$sb.AppendLine($ligne) }
    return (Protect-AutoTexte -Texte $sb.ToString() -Masques @($ctx.Masques))
}

# ---------- Boutons et sélection ----------
function Get-AutoDernierRapport {
    if ($script:AutoFichier -and (Test-Path -LiteralPath $script:AutoFichier)) { return (Get-Item -LiteralPath $script:AutoFichier) }
    if (-not (Test-Path -LiteralPath $script:AutoDossier)) { return $null }
    return (@(Get-ChildItem -LiteralPath $script:AutoDossier -Filter 'autotest_*.txt' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending) | Select-Object -First 1)
}

function Copy-AutoRapport {
    $texte = $script:AutoRapportTexte
    if ((-not $texte) -or $script:AutoEtat) {
        # Autotest en cours ou lancé lors d'une séance précédente : contenu du dernier fichier (éventuellement partiel)
        $dernier = Get-AutoDernierRapport
        if ($dernier) { $texte = [IO.File]::ReadAllText($dernier.FullName, [Text.Encoding]::UTF8) }
    }
    if (-not $texte) { Show-Message 'Aucun rapport pour l''instant : lancez d''abord l''autotest.'; return }
    Set-PressePapiers $texte
    Write-Journal 'Autotest : rapport copié dans le presse-papiers.'
    if ($script:AutoEtat) { Show-Message 'Rapport PARTIEL copié dans le presse-papiers (autotest encore en cours).' }
    else { Show-Message 'Rapport copié dans le presse-papiers : collez-le dans votre message au développeur.' }
}

function Open-AutoDossier {
    if (-not (Test-Path -LiteralPath $script:AutoDossier)) { [void](New-Item -ItemType Directory -Path $script:AutoDossier -Force -ErrorAction Stop) }
    $dernier = Get-AutoDernierRapport
    if ($dernier) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $dernier.FullName) }
    else { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $script:AutoDossier) }
}

function Show-AutoDetail {
    $item = $script:UI.GrilleAuto.SelectedItem
    if (-not $item) { return }
    $script:UI.TxtAutoDetail.Text = ('[{0}] {1} / {2} ({3})' -f $item.Etat, $item.Source, $item.Nom, $item.Info) + [Environment]::NewLine + [string]$item.Avis
}

# ---------- Actions des étapes ----------
function Select-AutoMaintenance {
    param($Etape)
    if ($script:UI.OngletMaintenance) { $script:UI.Onglets.SelectedItem = $script:UI.OngletMaintenance }
}

function Show-AutoCarte {
    param($Etape)
    if ($script:UI.BrdAuto) { $script:UI.BrdAuto.BringIntoView() }
}

# ---------- Tests du fil de l'interface ----------
# Onglet principal : bloc de chargement différé (comme à la première ouverture par l'utilisateur), puis affichage
function Test-AutoOnglet {
    param($AutoR, $AutoC, $AutoEtape)
    $nom = [string]$AutoEtape.Onglet
    $onglet = $script:UI[$nom]
    if (-not $onglet) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Onglet introuvable dans la fenêtre : ' + $nom); return }
    $bloc = $script:InitOnglets[$nom]
    if (-not $bloc) {
        Add-AutoLigne $AutoR 'Aucun chargement différé déclaré pour cet onglet (contenu prêt dès l''ouverture de la fenêtre).'
    } elseif ($script:OngletsCharges.ContainsKey($nom)) {
        Add-AutoLigne $AutoR 'Onglet déjà ouvert pendant cette séance : chargement non relancé.'
        $erreurs = @(Get-AutoLignesJournal -Depuis ([datetime]$AutoC.DemarrageProcessus) -Motif ('^Chargement de l.onglet impossible \(' + [regex]::Escape($nom) + '\)'))
        if ($erreurs.Count -gt 0) { Set-AutoStatut $AutoR 'Échec'; foreach ($ligne in $erreurs) { Add-AutoLigne $AutoR ('Journal : ' + $ligne) } }
        else { Add-AutoLigne $AutoR 'Aucune erreur de chargement de cet onglet dans le journal.' }
    } else {
        # Marqué chargé avant exécution, comme Invoke-InitOnglet : un échec n'est pas retenté à chaque ouverture
        $script:OngletsCharges[$nom] = $true
        $chrono = [Diagnostics.Stopwatch]::StartNew()
        $sortie = & $bloc 2>&1
        $chrono.Stop()
        foreach ($element in @($sortie)) {
            if ($element -is [System.Management.Automation.ErrorRecord]) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Erreur non bloquante au chargement : ' + (Format-AutoErreur -Erreur $element -Repere $AutoC.Repere -Court)) }
        }
        Add-AutoLigne $AutoR ('Chargement exécuté en {0} sur le fil de l''interface.' -f (Format-AutoDuree $chrono.ElapsedMilliseconds))
        if ($chrono.ElapsedMilliseconds -gt 3000) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Chargement lent : l''interface reste figée pendant ce temps.' }
    }
    $script:UI.Onglets.SelectedItem = $onglet
    Add-AutoLigne $AutoR 'Onglet affiché (une erreur d''affichage éventuelle apparaîtrait au contrôle final du journal).'
}

function Test-AutoTheme {
    param($AutoR, $AutoC, $AutoEtape)
    if ($script:ErreurTheme) {
        Set-AutoStatut $AutoR 'Échec'
        Add-AutoLigne $AutoR 'Le thème complet n''a pas pu être chargé : la fenêtre s''est ouverte avec les modèles standard de Windows (affichage simplifié).'
        Add-AutoLigne $AutoR ('Erreur : ' + [string]$script:ErreurTheme)
    } else {
        Add-AutoLigne $AutoR 'Thème sombre complet chargé (aucun modèle graphique refusé).'
    }
}

function Test-AutoControles {
    param($AutoR, $AutoC, $AutoEtape)
    $noms = @($script:UI.Keys | ForEach-Object { [string]$_ } | Sort-Object)
    $nuls = @($noms | Where-Object { $null -eq $script:UI[$_] })
    Add-AutoLigne $AutoR ('{0} contrôle(s) nommé(s) dans la fenêtre ; introuvable(s) : {1}' -f $noms.Count, $nuls.Count)
    if ($nuls.Count -gt 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Introuvables (FindName) : ' + (@($nuls | Select-Object -First 40) -join ', ')) }
    $boutons = @($noms | Where-Object { $_ -like 'Btn*' })
    Add-AutoLigne $AutoR ('Dont {0} bouton(s).' -f $boutons.Count)
    foreach ($n in @('BrdAuto', 'TxtAutoEtat', 'ChkAutoInternet', 'BtnAutoLancer', 'BtnAutoCopier', 'BtnAutoDossier', 'GrilleAuto', 'TxtAutoDetail', 'BarAuto')) {
        if ($null -eq $script:UI[$n]) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Contrôle de l''autotest absent : ' + $n) }
    }
}

function Test-AutoOngletsModules {
    param($AutoR, $AutoC, $AutoEtape)
    $attendus = [ordered]@{ OngletBilan = 'Console (Bilan)'; OngletJeux = 'Jeux'; OngletMesure = 'Mesure'; OngletReseau = 'Réseau'; OngletMaintenance = 'Base (Maintenance)' }
    foreach ($cle in $attendus.Keys) {
        $onglet = $script:UI[$cle]
        if ($onglet -and $script:UI.Onglets.Items.Contains($onglet)) { Add-AutoLigne $AutoR ('{0} : onglet présent.' -f $attendus[$cle]) }
        else { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('{0} : onglet {1} ABSENT de la fenêtre (module non assemblé ?).' -f $attendus[$cle], $cle) }
    }
    Add-AutoLigne $AutoR ('Chargements différés déclarés : ' + (@($script:InitOnglets.Keys | ForEach-Object { [string]$_ } | Sort-Object) -join ', '))
    Add-AutoLigne $AutoR ('Blocs de démarrage des modules : {0} ; restaurations déclarées pour « Tout rétablir » : {1}' -f @($script:InitDemarrage).Count, @($script:Restaurations).Count)
}

# Toutes les fonctions écrites dans le script doivent exister ; une fonction définie deux fois est signalée
function Test-AutoFonctionsScript {
    param($AutoR, $AutoC, $AutoEtape)
    $chemin = [string]$AutoC.CheminScript
    if ((-not $chemin) -or (-not (Test-Path -LiteralPath $chemin))) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Chemin du script inconnu : contrôle impossible.'; return }
    $noms = New-Object System.Collections.Generic.List[string]
    foreach ($ligne in [IO.File]::ReadLines($chemin)) {
        $m = [regex]::Match($ligne, '^\s*function\s+([A-Za-z][\w-]*)')
        if ($m.Success) { $noms.Add($m.Groups[1].Value) }
    }
    $uniques = @($noms | Sort-Object -Unique)
    $absentes = @($uniques | Where-Object { -not (Test-Path -LiteralPath ('function:\' + $_)) })
    Add-AutoLigne $AutoR ('{0} fonction(s) écrite(s) dans le script ; absente(s) de la session : {1}' -f $uniques.Count, $absentes.Count)
    if ($absentes.Count -gt 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Absentes : ' + (@($absentes | Select-Object -First 40) -join ', ')) }
    $doublons = @($noms | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
    if ($doublons.Count -gt 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Fonctions définies plusieurs fois (la dernière définition l''emporte) : ' + ($doublons -join ', ')) }
}

function Test-AutoTableauDeBord {
    param($AutoR, $AutoC, $AutoEtape)
    Update-TableauDeBord
    Add-AutoLigne $AutoR ('Système : ' + (([string]$script:UI.TxtSysteme.Text) -replace "`r?`n", ' | '))
    Add-AutoLigne $AutoR ('Mémoire : ' + (([string]$script:UI.TxtRam.Text) -replace "`r?`n", ' | '))
    Add-AutoLigne $AutoR ('Disque : ' + (([string]$script:UI.TxtDisque.Text) -replace "`r?`n", ' | '))
    if (-not $script:UI.TxtDisque.Text) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Disque système non affiché.' }
}

function Test-AutoRetablir {
    param($AutoR, $AutoC, $AutoEtape)
    $elements = @(Get-ElementsARetablir)
    if ($elements.Count -eq 0) { Add-AutoLigne $AutoR 'Aucune modification de l''Optimiseur à rétablir.'; return }
    Add-AutoLigne $AutoR ('{0} élément(s) que « Tout rétablir » proposerait (rien n''est rétabli ici) :' -f $elements.Count)
    foreach ($x in $elements) { Add-AutoLigne $AutoR ('  ' + [string]$x.Nom) }
}

function Test-AutoAntiTriche {
    param($AutoR, $AutoC, $AutoEtape)
    $jeux = @(Get-JeuxAntiTricheSensibles)
    if ($jeux.Count -eq 0) { Add-AutoLigne $AutoR 'Aucun jeu à anti-triche sensible détecté.' }
    else { Add-AutoLigne $AutoR ('Détecté(s) : ' + ($jeux -join ', ')) }
}

function Test-AutoTexteProfils {
    param($AutoR, $AutoC, $AutoEtape)
    $texte = [string](Get-TexteProfils)
    Add-AutoLigne $AutoR ('{0} caractères produits.' -f $texte.Length)
    if ($texte -notmatch 'PROFIL 1') { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Profil 1 absent du texte.' }
}

function Test-AutoXbmEtat {
    param($AutoR, $AutoC, $AutoEtape)
    if (-not (Get-Command -Name 'Get-XbmEtat' -CommandType Function -ErrorAction SilentlyContinue)) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Fonction Get-XbmEtat absente : la base ne peut pas proposer le retour au mode Xbox.'; return }
    $etat = Get-XbmEtat
    Add-AutoLigne $AutoR ('Actif : {0} ; configuré : {1} ; bureau chargé : {2}' -f (Format-AutoValeur $etat.Actif), (Format-AutoValeur $etat.Configure), (Format-AutoValeur $etat.BureauCharge))
    foreach ($ligne in @(([string]$etat.Detail) -split "`n")) { if ($ligne.Trim()) { Add-AutoLigne $AutoR ('  ' + $ligne.Trim()) } }
    if ([string]$etat.Detail -match '(?i)non lu :') { Set-AutoStatut $AutoR 'Avertissement' }
}

function Test-AutoBaseFiches {
    param($AutoR, $AutoC, $AutoEtape)
    $fiches = @($script:BaseJeux)
    Add-AutoLigne $AutoR ('{0} fiche(s) chargée(s) ; priorités : {1}' -f $fiches.Count, (@($script:Priorites.Keys) -join ', '))
    if ($fiches.Count -eq 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR 'Base de fiches vide : JSON intégré illisible ?'; return }
    $sansNom = @($fiches | Where-Object { (-not $_) -or (-not ([string]$_.nom).Trim()) })
    if ($sansNom.Count -gt 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('{0} fiche(s) sans nom.' -f $sansNom.Count) }
    $doublons = @($fiches | Where-Object { $_ -and $_.nom } | ForEach-Object { Get-NomNormalise ([string]$_.nom) } | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
    if ($doublons.Count -gt 0) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('Noms en double : ' + ($doublons -join ', ')) }
    $externes = @($fiches | Where-Object { $_ -and $_.PSObject.Properties['origine'] })
    Add-AutoLigne $AutoR ('Fiches venant d''une base externe (jeux.json) : {0} ; fiches « données insuffisantes » : {1}' -f $externes.Count, @($fiches | Where-Object { $_ -and ($_.donneesInsuffisantes -eq $true) }).Count)
}

function Test-AutoFindFiche {
    param($AutoR, $AutoC, $AutoEtape)
    $cas = @(
        @{ Nom = 'Cyberpunk 2077'; AppId = '1091500'; Attendu = $true },
        @{ Nom = 'Forza Horizon 5'; AppId = ''; Attendu = $true },
        @{ Nom = 'Jeu inexistant de l''autotest'; AppId = ''; Attendu = $false }
    )
    foreach ($exemple in $cas) {
        $fiche = Find-FicheJeu -Jeu @{ Nom = $exemple.Nom; AppId = $exemple.AppId; Dossier = '' }
        $trouve = [bool]$fiche
        $nomFiche = ''
        if ($fiche) { $nomFiche = [string]$fiche.nom }
        Add-AutoLigne $AutoR ('« {0} » : fiche {1}' -f $exemple.Nom, $(if ($trouve) { '« ' + $nomFiche + ' »' } else { 'aucune' }))
        if ($trouve -ne $exemple.Attendu) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR '  résultat inattendu.' }
    }
}

function Test-AutoJeuxDetectes {
    param($AutoR, $AutoC, $AutoEtape)
    $jeux = @($script:JeuxDetectes | Where-Object { $_ })
    if ($jeux.Count -eq 0) {
        Set-AutoStatut $AutoR 'Avertissement'
        Add-AutoLigne $AutoR 'Aucun jeu détecté (normal seulement si aucun jeu n''est installé ; sinon voir les tests « Détection » du module Jeux).'
        return
    }
    $parPlateforme = @($jeux | Group-Object -Property { [string]$_.Plateforme } | ForEach-Object { '{0} : {1}' -f $_.Name, $_.Count })
    Add-AutoLigne $AutoR ('{0} jeu(x) : {1}' -f $jeux.Count, ($parPlateforme -join ' ; '))
    Add-AutoLigne $AutoR ('Avec fiche répertoriée : {0} ; mise à jour Steam en attente : {1}' -f @($jeux | Where-Object { $_.Fiche }).Count, @($jeux | Where-Object { $_.MajEnAttente -eq $true }).Count)
}

# Fiche de chaque jeu détecté (60 au plus) et d'un exemple dans chaque priorité : aucune exception attendue
function Test-AutoFichesJeux {
    param($AutoR, $AutoC, $AutoEtape)
    $priorite = [string]$script:PrioriteParDefaut
    $exemple = @{ Nom = 'Cyberpunk 2077'; Plateforme = 'Steam'; Dossier = ''; AppId = '1091500'; Octets = 0; Lecteur = ''; MajEnAttente = $null; DerniereMaj = $null }
    $exemple.Fiche = Find-FicheJeu -Jeu $exemple
    foreach ($cle in @($script:Priorites.Keys)) {
        $texte = [string](Get-TexteFiche -Jeu $exemple -Priorite ([string]$cle))
        Add-AutoLigne $AutoR ('Exemple « Cyberpunk 2077 », priorité {0} : {1} caractères.' -f $cle, $texte.Length)
    }
    $jeux = @($script:JeuxDetectes | Where-Object { $_ } | Select-Object -First 60)
    $ok = 0
    $echecs = New-Object System.Collections.Generic.List[string]
    foreach ($j in $jeux) {
        try {
            $texte = [string](Get-TexteFiche -Jeu $j -Priorite $priorite)
            if ($texte.Length -gt 50) { $ok++ } else { $echecs.Add(([string]$j.Nom) + ' : fiche vide') }
        } catch { $echecs.Add(([string]$j.Nom) + ' : ' + (Format-AutoErreur -Erreur $_ -Repere $AutoC.Repere -Court)) }
    }
    Add-AutoLigne $AutoR ('Jeux détectés : {0} fiche(s) produite(s) sans erreur sur {1}.' -f $ok, $jeux.Count)
    if ($echecs.Count -gt 0) {
        Set-AutoStatut $AutoR 'Échec'
        foreach ($ligne in @($echecs | Select-Object -First 10)) { Add-AutoLigne $AutoR ('  ' + $ligne) }
    }
}

function Test-AutoRalRequetes {
    param($AutoR, $AutoC, $AutoEtape)
    $requetes = @(Get-RalRequetes -Nom ([string]$script:AutoJeuRal))
    $AutoC.RalRequetes = $requetes
    Add-AutoLigne $AutoR ('« {0} » : {1}' -f $script:AutoJeuRal, ($requetes -join ' | '))
    $autres = @(Get-RalRequetes -Nom 'Cyberpunk 2077: Ultimate Edition')
    Add-AutoLigne $AutoR ('« Cyberpunk 2077: Ultimate Edition » : ' + ($autres -join ' | '))
    if ($requetes.Count -eq 0) { Set-AutoStatut $AutoR 'Échec'; $AutoC.RalRequetes = @([string]$script:AutoJeuRal) }
}

function Test-AutoMesReglages {
    param($AutoR, $AutoC, $AutoEtape)
    if (-not (Get-Command -Name 'Read-MesReglages' -CommandType Function -ErrorAction SilentlyContinue)) { Set-AutoStatut $AutoR 'Non applicable'; Add-AutoLigne $AutoR 'Fonction Read-MesReglages absente de cette version.'; return }
    $reglages = Read-MesReglages
    Add-AutoLigne $AutoR ('Option « Capteurs ASUS » : {0} ; lecture ASUS par l''autotest : {1}' -f (Format-AutoValeur ([bool]$reglages.AsusActif)), (Format-AutoValeur ([bool]$AutoC.AsusActif)))
    $erreurs = @(@($script:MesErreursCompilation) | Where-Object { $_ })
    if ($erreurs.Count -gt 0) { Set-AutoStatut $AutoR 'Échec'; Add-AutoLigne $AutoR ('Composants non compilés : ' + ($erreurs -join ' | ')) }
}

# Contrôle final : résultats des tâches mises en file par l'ouverture des onglets (bilan, Wi-Fi)
function Test-AutoTachesOnglets {
    param($AutoR, $AutoC, $AutoEtape)
    if ($script:OngletsCharges.ContainsKey('OngletBilan')) {
        $bilan = $script:BilResultat
        if ($bilan -and ($bilan -is [System.Collections.IDictionary]) -and $bilan.Lignes) {
            Add-AutoLigne $AutoR ('Console : bilan affiché ({0} ligne(s) de contrôle).' -f @($bilan.Lignes).Count)
            foreach ($erreur in @($bilan.Donnees.Erreurs | Where-Object { $_ })) { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR ('  lecture du bilan en erreur : ' + $erreur) }
        } else { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Console : le bilan lancé par l''ouverture de l''onglet n''a rien produit (voir le journal).' }
    }
    if ($script:OngletsCharges.ContainsKey('OngletReseau')) {
        $wifi = $script:WifiDernierEtat
        if ($wifi) { Add-AutoLigne $AutoR ('Réseau : état du Wi-Fi affiché (code de l''API {0}, {1} carte(s)).' -f $wifi.ApiCode, @($wifi.Adaptateurs).Count) }
        else { Set-AutoStatut $AutoR 'Avertissement'; Add-AutoLigne $AutoR 'Réseau : la lecture du Wi-Fi lancée par l''ouverture de l''onglet n''a rien produit (voir le journal).' }
    }
    Add-AutoLigne $AutoR ('Jeux : {0} jeu(x) issus de la détection lancée au démarrage.' -f @($script:JeuxDetectes | Where-Object { $_ }).Count)
}

# Contrôle final : erreurs et avertissements écrits dans le journal depuis le début de l'autotest (tâches des
# onglets, erreurs d'affichage captées par la fenêtre). Les lignes de l'autotest lui-même sont exclues.
function Test-AutoJournalPendant {
    param($AutoR, $AutoC, $AutoEtape)
    $lignes = @(Get-AutoLignesJournal -Depuis $script:AutoDebut -Motif '(?i)erreur|avertissement|impossible|échec|refus' -Exclure '^Autotest')
    if ($lignes.Count -eq 0) { Add-AutoLigne $AutoR 'Aucune erreur ni avertissement écrit dans le journal pendant l''autotest.'; return }
    Set-AutoStatut $AutoR 'Avertissement'
    Add-AutoLigne $AutoR ('{0} ligne(s) d''erreur ou d''avertissement :' -f $lignes.Count)
    foreach ($ligne in @($lignes | Select-Object -First 40)) { Add-AutoLigne $AutoR ('  ' + $ligne) }
}
