# =============================================================================
# Module console : onglet Bilan (fonctions du fil de l'interface)
# =============================================================================

# ---------- Mode Xbox : état pour la base (« Préparer une session de jeu ») et pour l'onglet ----------
# Renvoie @{ Actif; Configure; BureauCharge; Detail }. Rapide (aucune requête CIM), ne lève jamais d'exception.
# Actif : fonction documentée IsGamingFullScreenExperienceActive ($null si absente).
# Configure : valeur GamingHomeApp du registre (source communautaire, à valider).
# BureauCharge : toujours $null, faute d'indicateur fiable ; la présence d'explorer.exe n'est citée dans Detail
# qu'à titre d'indice « à valider ».
function Get-XbmEtat {
    $resultat = @{ Actif = $null; Configure = $null; BureauCharge = $null; Detail = '' }
    try {
        $brut = Get-XbmEtatBrut
        $resultat.Actif = $brut.Actif
        $resultat.Configure = $brut.Configure
        $resultat.Detail = Get-XbmTexteEtat -Brut $brut
    } catch {
        $resultat.Detail = 'État du mode Xbox non lu : ' + $_.Exception.Message
    }
    return $resultat
}

function Get-XbmTexteEtat {
    param([hashtable]$Brut)
    $lignes = @()
    if ($Brut.Actif -eq $true) { $lignes += 'Actif en ce moment : oui (fonction Windows documentée ; lecture à valider sur la console).' }
    elseif ($Brut.Actif -eq $false) { $lignes += 'Actif en ce moment : non (bureau Windows).' }
    else { $lignes += 'Actif en ce moment : inconnu (fonction Windows absente : Windows antérieur à 24H2 ou appareil sans mode Xbox).' }
    $configure = 'non lu (valeur absente)'
    if ($Brut.Configure -eq $true) {
        $application = [string]$Brut.AppAccueil
        if ($application -match '(?i)Microsoft\.GamingApp') { $application = 'application Xbox' }
        $configure = ('oui (application d’’accueil : {0})' -f $application)
    } elseif ($Brut.Configure -eq $false) { $configure = 'non' }
    $ligne = ('Configuré : {0}. Lu dans le registre (GamingConfiguration, valeur GamingHomeApp) : emplacement relevé par une source communautaire, à valider.' -f $configure)
    if ($script:AutreCompte) { $ligne += (' Attention : valeur du compte administrateur {0}, pas du compte ouvert sur la console.' -f $script:CompteAdmin) }
    $lignes += $ligne
    $indice = 'non lu'
    if ($Brut.Explorateur -eq $true) { $indice = 'oui' } elseif ($Brut.Explorateur -eq $false) { $indice = 'non' }
    $lignes += ('Bureau chargé depuis le démarrage : aucun indicateur fiable. Indice à valider : explorer.exe en cours d’’exécution : {0}.' -f $indice)
    $lignes += ('Diagnostic technique : {0}.' -f $Brut.Diagnostic)
    return ($lignes -join "`n")
}

function Update-XbmAffichage {
    $etat = Get-XbmEtat
    $script:UI.TxtXbmEtat.Text = $etat.Detail
    $couleur = $script:BilCouleurs['Information']
    if ($etat.Actif -eq $true) { $couleur = $script:BilCouleurs['Bon'] }
    elseif (($etat.Actif -eq $false) -and ($etat.Configure -eq $true)) { $couleur = $script:BilCouleurs['À voir'] }
    $script:UI.TxtXbmEtat.Foreground = Get-BilPinceau $couleur
}

# Cible et arguments du lanceur (bibliothèque Xbox ou Armoury Crate SE), construits à partir du chemin du script
function Initialize-XbmLancement {
    $script:UI.TxtXbmCible.Text = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $chemin = [string]$script:XbmCheminScript
    if ($chemin) {
        $script:UI.TxtXbmArguments.Text = ('-NoProfile -ExecutionPolicy Bypass -STA -File "{0}"' -f $chemin)
        $script:UI.TxtXbmChemin.Visibility = [System.Windows.Visibility]::Collapsed
        $script:UI.BtnXbmCopierArguments.IsEnabled = $true
    } else {
        $script:UI.TxtXbmArguments.Text = ''
        $script:UI.TxtXbmChemin.Text = 'Chemin du script introuvable (Optimiseur lancé autrement que depuis son fichier) : arguments indisponibles.'
        $script:UI.TxtXbmChemin.Visibility = [System.Windows.Visibility]::Visible
        $script:UI.BtnXbmCopierArguments.IsEnabled = $false
    }
}

function Invoke-XbmRedemarrage {
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Patientez jusqu’’à la fin avant de redémarrer.' -f $script:Tache.Nom) -Avertissement; return }
    $texte = "Redémarrer la console maintenant ?`n`nEnregistrez d’abord votre travail et quittez vos jeux : les programmes ouverts seront fermés. Si l’entrée en mode Xbox au démarrage est activée (Paramètres > Jeux > Mode Xbox), la console revient au mode Xbox avec ses optimisations."
    if (-not (Confirm-Action $texte)) { return }
    Write-Journal 'Redémarrage demandé depuis l’’onglet Bilan (mode Xbox).'
    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\shutdown.exe') -ArgumentList '/r /t 5'
}

# ---------- Affichage des lignes de contrôle ----------
function Get-BilPinceau {
    param([string]$Couleur)
    if (-not $script:BilPinceaux) { $script:BilPinceaux = @{} }
    if (-not $script:BilPinceaux.ContainsKey($Couleur)) {
        $pinceau = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($Couleur)
        $pinceau.Freeze()
        $script:BilPinceaux[$Couleur] = $pinceau
    }
    return $script:BilPinceaux[$Couleur]
}

function Get-BilCouleurEtat {
    param([string]$Etat)
    if ($Etat -and $script:BilCouleurs.ContainsKey($Etat)) { return $script:BilCouleurs[$Etat] }
    return $script:BilCouleurs['Information']
}

# Une ligne : état coloré, nom et détail, bouton d'action facultatif.
# -Systeme : onglet Système (action propre à cet onglet si elle existe ; pas de renvoi vers l'onglet lui-même).
function Add-BilLigne {
    param($Panneau, [hashtable]$Ligne, [switch]$Systeme)
    $action = [string]$Ligne.Action
    $libelle = [string]$Ligne.ActionLibelle
    if ($Systeme) {
        if ($Ligne.ActionSysteme) { $action = [string]$Ligne.ActionSysteme; $libelle = [string]$Ligne.ActionSystemeLibelle }
        elseif ($action -eq 'OngletSys') { $action = '' }
    }
    $bord = New-Object System.Windows.Controls.Border
    $bord.BorderBrush = Get-BilPinceau '#E5E7EB'
    $bord.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 0, 0, 0, 1
    $bord.Padding = New-Object System.Windows.Thickness -ArgumentList 0, 8, 0, 8
    $grille = New-Object System.Windows.Controls.Grid
    $colonne0 = New-Object System.Windows.Controls.ColumnDefinition
    $colonne0.Width = New-Object System.Windows.GridLength -ArgumentList 110
    $colonne1 = New-Object System.Windows.Controls.ColumnDefinition
    $colonne1.Width = New-Object System.Windows.GridLength -ArgumentList 1, ([System.Windows.GridUnitType]::Star)
    $colonne2 = New-Object System.Windows.Controls.ColumnDefinition
    $colonne2.Width = [System.Windows.GridLength]::Auto
    $grille.ColumnDefinitions.Add($colonne0)
    $grille.ColumnDefinitions.Add($colonne1)
    $grille.ColumnDefinitions.Add($colonne2)

    $texteEtat = New-Object System.Windows.Controls.TextBlock
    $texteEtat.Text = [string]$Ligne.Etat
    $texteEtat.Foreground = Get-BilPinceau (Get-BilCouleurEtat ([string]$Ligne.Etat))
    $texteEtat.FontWeight = [System.Windows.FontWeights]::SemiBold
    $texteEtat.TextWrapping = [System.Windows.TextWrapping]::Wrap
    $texteEtat.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 10, 0
    [System.Windows.Controls.Grid]::SetColumn($texteEtat, 0)
    [void]$grille.Children.Add($texteEtat)

    $textes = New-Object System.Windows.Controls.StackPanel
    $texteNom = New-Object System.Windows.Controls.TextBlock
    $texteNom.Text = [string]$Ligne.Nom
    $texteNom.FontWeight = [System.Windows.FontWeights]::SemiBold
    $texteNom.TextWrapping = [System.Windows.TextWrapping]::Wrap
    [void]$textes.Children.Add($texteNom)
    if ($Ligne.Detail) {
        $texteDetail = New-Object System.Windows.Controls.TextBlock
        $texteDetail.Text = [string]$Ligne.Detail
        $texteDetail.TextWrapping = [System.Windows.TextWrapping]::Wrap
        $texteDetail.Foreground = Get-BilPinceau '#374151'
        $texteDetail.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 2, 0, 0
        [void]$textes.Children.Add($texteDetail)
    }
    [System.Windows.Controls.Grid]::SetColumn($textes, 1)
    [void]$grille.Children.Add($textes)

    if ($action) {
        $bouton = New-Object System.Windows.Controls.Button
        if ($libelle) { $bouton.Content = $libelle } else { $bouton.Content = 'Ouvrir' }
        $bouton.Tag = $action
        $bouton.Margin = New-Object System.Windows.Thickness -ArgumentList 10, 0, 0, 0
        $bouton.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        # L'action passe par une variable de script : le bloc ne dépend d'aucune variable locale de cette fonction
        $bouton.Add_Click({
            param($expediteur, $e)
            $script:BilActionDemandee = [string]$expediteur.Tag
            Invoke-Securise { Invoke-BilAction -Action $script:BilActionDemandee }
        })
        [System.Windows.Controls.Grid]::SetColumn($bouton, 2)
        [void]$grille.Children.Add($bouton)
    }
    $bord.Child = $grille
    [void]$Panneau.Children.Add($bord)
}

function Show-BilLignes {
    param($Panneau, [object[]]$Lignes, [switch]$Systeme)
    if (-not $Panneau) { return }
    $Panneau.Children.Clear()
    $choisies = @($Lignes | Where-Object { $null -ne $_ } | Sort-Object -Property { [int]$_.Ordre })
    if ($choisies.Count -eq 0) {
        $vide = New-Object System.Windows.Controls.TextBlock
        $vide.Text = 'Aucune donnée : lancez « Actualiser ».'
        $vide.Foreground = Get-BilPinceau $script:BilCouleurs['Information']
        [void]$Panneau.Children.Add($vide)
        return
    }
    foreach ($l in $choisies) {
        try { Add-BilLigne -Panneau $Panneau -Ligne $l -Systeme:$Systeme }
        catch { Write-Journal ('Bilan : ligne « {0} » non affichée ({1}).' -f $l.Nom, $_.Exception.Message) }
    }
}

function Get-BilLignesGroupe {
    param([object[]]$Lignes, [string]$Groupe)
    return @($Lignes | Where-Object { $_ -and (@($_.Groupes) -contains $Groupe) })
}

function Get-BilLigneParId {
    param([string]$Id)
    if (-not $script:BilResultat) { return $null }
    foreach ($l in @($script:BilResultat.Lignes)) { if ($l -and ([string]$l.Id -eq $Id)) { return $l } }
    return $null
}

# ---------- Navigation et actions des boutons de ligne ----------
function Select-BilSousOnglet {
    param([string]$Nom)
    $onglet = $script:UI[$Nom]
    if ($onglet) { $script:UI.OngletsBil.SelectedItem = $onglet }
}

function Select-BilOngletPrincipal {
    param([string]$Nom)
    $onglet = $script:UI[$Nom]
    if ($onglet) { $script:UI.Onglets.SelectedItem = $onglet }
    else { Show-Message 'Cet onglet n’’est pas disponible dans cette version de l’’Optimiseur.' }
}

function Invoke-BilAction {
    param([string]$Action)
    switch ($Action) {
        'OngletXbm'         { Select-BilSousOnglet 'OngletXbm'; return }
        'OngletBatVei'      { Select-BilSousOnglet 'OngletBatVei'; return }
        'OngletSys'         { Select-BilSousOnglet 'OngletSys'; return }
        'OngletEcr'         { Select-BilSousOnglet 'OngletEcr'; return }
        'OngletJeux'        { Select-BilOngletPrincipal 'OngletJeux'; return }
        'OngletConsole'     { Select-BilOngletPrincipal 'OngletConsole'; return }
        'Redemarrer'        { Invoke-XbmRedemarrage; return }
        'SysFichierEchange' { Invoke-SysRetourUsine -Quoi 'FichierEchange'; return }
        'SysCompression'    { Invoke-SysRetourUsine -Quoi 'Compression'; return }
        'SysSysMain'        { Invoke-SysRetourUsine -Quoi 'SysMain'; return }
    }
    $adresse = $null
    if ($Action -and $script:BilAdresses.ContainsKey($Action)) { $adresse = $script:BilAdresses[$Action] }
    if ($adresse) {
        # Liens https ouverts par l'Explorateur : le navigateur démarre avec les droits normaux, pas en administrateur
        if ($adresse -match '^(?i)https?://') { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $adresse) }
        else { Start-Process $adresse }
        Write-Journal ('Ouverture : ' + $adresse)
    } else {
        Write-Journal ('Bilan : action inconnue (' + $Action + ').')
    }
}

# ---------- Bilan : lancement de la tâche de fond et affichage ----------
function Initialize-BilModule {
    if ($script:XbmErreurCSharp) { Write-Journal ('Bilan : lecture du mode Xbox indisponible (compilation C# impossible : {0}). Son état sera affiché « inconnu ».' -f $script:XbmErreurCSharp) }
    if ($script:VeiErreurCSharp) { Write-Journal ('Bilan : lecture directe de l’’alimentation indisponible (compilation C# impossible : {0}) ; repli sur les classes CIM.' -f $script:VeiErreurCSharp) }
}

# Premier affichage de l'onglet : rien de long ici (les lectures se font dans la tâche de fond)
function Initialize-BilOnglet {
    Initialize-XbmLancement
    Update-XbmAffichage
    Update-SysCompte
    Update-SysSauvegarde
    $script:UI.TxtBilResume.Text = 'Analyse en cours : les contrôles s’’affichent dans quelques secondes.'
    $script:UI.TxtVeiEtat.Text = 'Lecture en cours...'
    $script:UI.TxtBatEtat.Text = 'Lecture en cours...'
    Request-BilAnalyse
}

# Met le bilan en file d'attente : il démarre dès qu'aucune autre tâche n'est en cours
function Request-BilAnalyse {
    if ($script:BilAnalyseEnAttente) { return }
    $script:BilAnalyseEnAttente = $true
    Add-TacheEnAttente { $script:BilAnalyseEnAttente = $false; Start-BilAnalyse }
    if ($script:Tache) { Set-Statut ('Bilan : actualisation à la fin de la tâche en cours ({0}).' -f $script:Tache.Nom) }
}

function Start-BilAnalyse {
    $entree = @{ ModeConsole = [bool]$script:ModeConsole; EstConsole = [bool]$script:Appareil.EstConsole
                 AutreCompte = [bool]$script:AutreCompte; CompteAdmin = [string]$script:CompteAdmin }
    $script:UI.TxtBilResume.Text = 'Analyse en cours...'
    $script:UI.TxtBilResume.Foreground = Get-BilPinceau $script:BilCouleurs['Information']
    [void](Start-Tache -Nom 'Bilan de la console' -Entree $entree -Code '$d = Get-BilDonnees; $Sync.Resultat = @{ Donnees = $d; Lignes = @(Get-BilControles -Donnees $d -Contexte $Entree) }' -ALaFin { Show-BilResultat -Resultat $Sync.Resultat })
}

function Show-BilResultat {
    param($Resultat)
    if ((-not $Resultat) -or (-not ($Resultat -is [System.Collections.IDictionary]))) {
        $script:UI.TxtBilResume.Text = 'Bilan indisponible : la tâche n’’a rien renvoyé (voir le journal).'
        return
    }
    $script:BilResultat = $Resultat
    $etapes = @(
        @{ Nom = 'avant de jouer'; Action = { Update-BilAvant } },
        @{ Nom = 'mode Xbox'; Action = { Update-XbmAffichage } },
        @{ Nom = 'batterie'; Action = { Update-BatAffichage } },
        @{ Nom = 'veille'; Action = { Update-VeiAffichage -Etat $script:BilResultat.Donnees.Veille } },
        @{ Nom = 'système'; Action = { Update-SysAffichage } },
        @{ Nom = 'écran'; Action = { Update-EcrAffichage } }
    )
    foreach ($etape in $etapes) {
        try { & $etape.Action } catch { Write-Journal ('Bilan : affichage « {0} » impossible ({1}).' -f $etape.Nom, $_.Exception.Message) }
    }
    if ($script:BilResumeTexte) { Write-Journal $script:BilResumeTexte }
}

function Update-BilAvant {
    $lignes = @()
    if ($script:BilResultat -and $script:BilResultat.Lignes) { $lignes = @($script:BilResultat.Lignes) }
    # Mises à jour Steam : lues dans le résultat de la détection du module Jeux (fil de l'interface)
    try { $lignes += Get-BilControleSteam -Jeux @($script:JeuxDetectes) } catch { Write-Journal ('Bilan : contrôle Steam impossible (' + $_.Exception.Message + ').') }
    $avant = Get-BilLignesGroupe -Lignes $lignes -Groupe 'Avant'
    Show-BilLignes -Panneau $script:UI.PanBilControles -Lignes $avant
    $compte = @{ 'À corriger' = 0; 'À voir' = 0; 'Bon' = 0; 'Information' = 0 }
    foreach ($l in $avant) { $cle = [string]$l.Etat; if ($compte.ContainsKey($cle)) { $compte[$cle] = $compte[$cle] + 1 } }
    $date = Get-Date
    if ($script:BilResultat -and $script:BilResultat.Donnees -and $script:BilResultat.Donnees.Date) { $date = [datetime]$script:BilResultat.Donnees.Date }
    $texte = ('Bilan du {0:dd/MM/yyyy} à {0:HH:mm} : {1} à corriger, {2} à voir, {3} bon(s), {4} pour information.' -f $date, $compte['À corriger'], $compte['À voir'], $compte['Bon'], $compte['Information'])
    $couleur = $script:BilCouleurs['Bon']
    if ($compte['À corriger'] -gt 0) { $couleur = $script:BilCouleurs['À corriger'] } elseif ($compte['À voir'] -gt 0) { $couleur = $script:BilCouleurs['À voir'] }
    $script:UI.TxtBilResume.Text = $texte
    $script:UI.TxtBilResume.Foreground = Get-BilPinceau $couleur
    $script:BilResumeTexte = $texte
}

# ---------- Batterie et veille ----------
function Update-BatAffichage {
    $b = $null
    if ($script:BilResultat -and $script:BilResultat.Donnees) { $b = $script:BilResultat.Donnees.Batterie }
    if (-not $b) { $script:UI.TxtBatEtat.Text = 'État non lu.'; return }
    if ($b.Presente -eq $false) { $script:UI.TxtBatEtat.Text = 'Aucune batterie détectée sur cet appareil.'; return }
    $lignes = @()
    $niveau = 'non lu'
    if ($null -ne $b.Pourcentage) { $niveau = ('{0} %' -f [int]$b.Pourcentage) }
    $secteur = 'non lu'
    if ($b.Secteur -eq $true) { $secteur = 'oui' } elseif ($b.Secteur -eq $false) { $secteur = 'non' }
    $flux = 'ni en charge ni en décharge'
    if ($b.Decharge -eq $true) {
        $flux = 'en décharge'
        if ($b.DechargeW) { $flux = ('en décharge ({0:N1} W)' -f $b.DechargeW) }
    } elseif ($b.EnCharge -eq $true) {
        $flux = 'en charge'
        if ($b.ChargeW) { $flux = ('en charge ({0:N1} W)' -f $b.ChargeW) }
    } elseif ($null -eq $b.Secteur) { $flux = 'état de charge non lu' }
    $lignes += ('Niveau : {0} ; sur secteur : {1} ; {2}.' -f $niveau, $secteur, $flux)
    if ($b.PleineWh -and $b.OrigineWh) {
        $lignes += ('Capacité actuelle : {0:N1} Wh sur {1:N1} Wh d’’origine ({2:N0} %).' -f $b.PleineWh, $b.OrigineWh, (100 * $b.PleineWh / $b.OrigineWh))
    } elseif ($b.PleineWh) {
        $lignes += ('Capacité actuelle : {0:N1} Wh (capacité d’’origine non lue).' -f $b.PleineWh)
    }
    $limite = Get-BilLigneParId 'LimiteCharge'
    if ($limite) { $lignes += ('Limite de charge à 80 % : ' + $limite.Detail) }
    $alim = Get-BilLigneParId 'Alimentation'
    if ($alim -and ($alim.Etat -eq 'À corriger')) { $lignes += $alim.Detail }
    $lignes += 'Sources : API Windows (état du secteur) et classes root\wmi BatteryStatus, BatteryFullChargedCapacity, BatteryStaticData (à valider sur la console). Relevé instantané.'
    $script:UI.TxtBatEtat.Text = ($lignes -join "`n")
}

function Update-VeiAffichage {
    param($Etat)
    if (-not $Etat) { try { $Etat = Get-VeiEtat } catch { } }
    if (-not $Etat) { $script:UI.TxtVeiEtat.Text = 'État non lu.'; return }
    $veille = 'non lue'
    if ($Etat.Hibernation -eq $true) { $veille = 'disponible' } elseif ($Etat.Hibernation -eq $false) { $veille = 'désactivée sur cet appareil' }
    $fichier = 'non lu'
    if ($Etat.FichierOctets) { $fichier = Format-Taille $Etat.FichierOctets } elseif ($Etat.FichierPresent -eq $false) { $fichier = 'absent' }
    $lignes = @(('Veille prolongée : {0} ; fichier hiberfil.sys : {1}.' -f $veille, $fichier))
    if ($null -ne $Etat.VeilleModerne) {
        $moderne = 'non'
        if ($Etat.VeilleModerne) { $moderne = 'oui' }
        $lignes += ('Veille moderne (S0, faible consommation) : {0}.' -f $moderne)
    }
    $lignes += ('Bouton d’’alimentation : sur secteur, {0} ; sur batterie, {1}.' -f (Get-VeiLibelleAction $Etat.BoutonSecteur), (Get-VeiLibelleAction $Etat.BoutonBatterie))
    $lignes += ('Lecture : {0}.' -f $Etat.Source)
    $script:UI.TxtVeiEtat.Text = ($lignes -join "`n")
    $sauvegarde = Test-Path -LiteralPath $script:VeiFichierSauvegarde
    $script:UI.BtnVeiRestaurer.IsEnabled = $sauvegarde
    $script:UI.BtnVeiAppliquer.IsEnabled = ($Etat.Hibernation -ne $false)
    $note = "Réversible : les valeurs d’origine du bouton sont sauvegardées dans C:\ProgramData\OptimiseurPC avant toute modification. L’Optimiseur n’active ni ne désactive jamais la veille prolongée elle-même."
    if ($Etat.Hibernation -eq $false) {
        $note = "La veille prolongée est désactivée sur cet appareil : l’option est inactive. L’Optimiseur ne la réactive pas ; un administrateur peut le faire avec la commande powercfg /hibernate on."
    } elseif ($sauvegarde) {
        $note = "Valeurs d’origine sauvegardées : « Rétablir le réglage d’origine » ou « Tout rétablir » les remet en place."
    }
    $script:UI.TxtVeiSauvegarde.Text = $note
}

function Invoke-VeiAppliquer {
    $etat = Get-VeiEtat
    if ($etat.Hibernation -eq $false) { Show-Message "La veille prolongée est désactivée sur cet appareil : le bouton d’alimentation ne peut pas y être réglé. Rien n’est modifié." -Avertissement; return }
    $secteur = [bool]$script:UI.ChkVeiSecteur.IsChecked
    $cible = 'sur batterie'
    if ($secteur) { $cible = 'sur batterie et sur secteur' }
    $texte = ("Régler l’appui sur le bouton d’alimentation sur « veille prolongée » ({0}) ?`n`nRéglage actuel : sur secteur, {1} ; sur batterie, {2}.`n`nUne fois en veille prolongée, la console ne consomme rien ; la reprise est plus lente qu’après une veille simple. Les valeurs d’origine sont sauvegardées et peuvent être rétablies (« Rétablir le réglage d’origine » ou « Tout rétablir »)." -f $cible, (Get-VeiLibelleAction $etat.BoutonSecteur), (Get-VeiLibelleAction $etat.BoutonBatterie))
    if (-not (Confirm-Action $texte)) { return }
    $ok = Set-VeiBoutonAlimentation -Batterie $true -Secteur $secteur -Fichier $script:VeiFichierSauvegarde
    Receive-FileMessages
    Update-VeiAffichage
    if (Get-SysResultatBool $ok) { Show-Message ("Bouton d’alimentation réglé sur la veille prolongée ({0}). Retour en arrière : « Rétablir le réglage d’origine »." -f $cible) }
    else { Show-Message 'Réglage non appliqué ou incomplet : le détail figure dans le journal.' -Avertissement }
}

function Invoke-VeiRestaurer {
    if (-not (Test-Path -LiteralPath $script:VeiFichierSauvegarde)) { Show-Message 'Aucune sauvegarde du bouton d’’alimentation : rien à rétablir.'; return }
    if (-not (Confirm-Action "Rétablir le réglage d’origine du bouton d’alimentation, sur secteur et sur batterie ?")) { return }
    $ok = Restore-VeiBoutonAlimentation -Fichier $script:VeiFichierSauvegarde
    Receive-FileMessages
    Update-VeiAffichage
    if (Get-SysResultatBool $ok) { Show-Message "Réglage d’origine du bouton d’alimentation rétabli." }
    else { Show-Message 'Rétablissement incomplet : le détail figure dans le journal ; la sauvegarde est conservée.' -Avertissement }
}

# ---------- Système ----------
function Update-SysAffichage {
    $lignes = @()
    if ($script:BilResultat -and $script:BilResultat.Lignes) { $lignes = @($script:BilResultat.Lignes) }
    Show-BilLignes -Panneau $script:UI.PanSysMemoire -Lignes (Get-BilLignesGroupe -Lignes $lignes -Groupe 'SysMemoire') -Systeme
    Show-BilLignes -Panneau $script:UI.PanSysReglages -Lignes (Get-BilLignesGroupe -Lignes $lignes -Groupe 'SysReglages') -Systeme
    Show-BilLignes -Panneau $script:UI.PanSysVersions -Lignes (Get-BilLignesGroupe -Lignes $lignes -Groupe 'SysVersions') -Systeme
    Update-SysSauvegarde
    Update-SysCompte
}

function Update-SysSauvegarde {
    $existe = Test-Path -LiteralPath $script:SysFichierSauvegarde
    $script:UI.BtnSysRestaurer.IsEnabled = $existe
    if ($existe) {
        $script:UI.TxtSysSauvegarde.Text = "Des réglages mémoire ont été remis au réglage d’usine par l’Optimiseur ; leur état d’avant est sauvegardé dans C:\ProgramData\OptimiseurPC. « Revenir à l’état d’avant » ou « Tout rétablir » le remet en place (redémarrage nécessaire)."
        $script:UI.TxtSysSauvegarde.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $script:UI.TxtSysSauvegarde.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

function Update-SysCompte {
    if ($script:AutreCompte) {
        $script:UI.TxtSysCompte.Text = ('Les valeurs lues dans HKEY_CURRENT_USER (Mode Jeu, jeux en fenêtre, fréquence variable, mode Xbox configuré) sont celles du compte administrateur {0}, pas celles du compte ouvert sur la console.' -f $script:CompteAdmin)
        $script:UI.TxtSysCompte.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $script:UI.TxtSysCompte.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

# Retour au réglage d'usine (seulement proposé quand un réglage anormal est détecté) : confirmation, tâche, journal
function Invoke-SysRetourUsine {
    param([string]$Quoi)
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Patientez jusqu’’à la fin.' -f $script:Tache.Nom) -Avertissement; return }
    $entree = @{ Fichier = $script:SysFichierSauvegarde }
    switch ($Quoi) {
        'FichierEchange' {
            if (-not (Confirm-Action "Rétablir la gestion automatique du fichier d’échange (réglage d’usine de Windows) ?`n`nWindows choisira lui-même sa taille ; l’effet est complet au prochain redémarrage. La configuration actuelle est sauvegardée et peut être remise avec « Revenir à l’état d’avant »." )) { return }
            [void](Start-Tache -Nom 'Fichier d’’échange : réglage d’’usine' -Entree $entree -Code '$Sync.Resultat = Reset-SysFichierEchange -Fichier $Entree.Fichier' -ALaFin { Show-SysRetour -Resultat $Sync.Resultat -Libelle 'gestion automatique du fichier d’’échange' })
        }
        'Compression' {
            if (-not (Confirm-Action "Réactiver la compression mémoire (réglage par défaut de Windows) ?`n`nL’effet est complet après redémarrage. L’état actuel est sauvegardé et peut être remis avec « Revenir à l’état d’avant »." )) { return }
            [void](Start-Tache -Nom 'Compression mémoire : réglage par défaut' -Entree $entree -Code '$Sync.Resultat = Reset-SysCompression -Fichier $Entree.Fichier' -ALaFin { Show-SysRetour -Resultat $Sync.Resultat -Libelle 'compression mémoire réactivée' })
        }
        'SysMain' {
            if (-not (Confirm-Action "Remettre le service SysMain en démarrage automatique et le démarrer (réglage par défaut de Windows) ?`n`nLa configuration actuelle est sauvegardée et peut être remise avec « Revenir à l’état d’avant »." )) { return }
            [void](Start-Tache -Nom 'Service SysMain : réglage par défaut' -Entree $entree -Code '$Sync.Resultat = Reset-SysMain -Fichier $Entree.Fichier' -ALaFin { Show-SysRetour -Resultat $Sync.Resultat -Libelle 'service SysMain en démarrage automatique' })
        }
    }
}

# Résultat d'une tâche : dernière valeur booléenne renvoyée (protection contre une sortie parasite)
function Get-SysResultatBool {
    param($Resultat)
    foreach ($r in @(@($Resultat) | Select-Object -Last 1)) { if ($r -is [bool]) { return $r } }
    return $false
}

function Show-SysRetour {
    param($Resultat, [string]$Libelle)
    if (Get-SysResultatBool $Resultat) {
        Show-Message ("Réglage d’usine rétabli : {0}.`n`nRedémarrez la console pour un effet complet. L’état d’avant est sauvegardé : « Revenir à l’état d’avant » ou « Tout rétablir » le remet en place." -f $Libelle)
    } else {
        Show-Message ("Réglage d’usine non rétabli ou incomplet : {0}. Le détail figure dans le journal." -f $Libelle) -Avertissement
    }
    Update-SysSauvegarde
    Request-BilAnalyse
}

function Invoke-SysRestaurer {
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Patientez jusqu’’à la fin.' -f $script:Tache.Nom) -Avertissement; return }
    if (-not (Test-Path -LiteralPath $script:SysFichierSauvegarde)) { Show-Message 'Aucune sauvegarde des réglages mémoire : rien à rétablir.'; Update-SysSauvegarde; return }
    $texte = "Remettre les réglages mémoire dans leur état d’avant l’Optimiseur ?`n`nSi le fichier d’échange était réglé à la main, la compression mémoire désactivée ou SysMain désactivé, ils le redeviendront : ces états sont déconseillés. Redémarrage nécessaire."
    if (-not (Confirm-Action $texte)) { return }
    [void](Start-Tache -Nom 'Réglages mémoire : état d’’avant' -Entree @{ Fichier = $script:SysFichierSauvegarde } -Code '$Sync.Resultat = Restore-SysMemoire -Fichier $Entree.Fichier' -ALaFin {
        if (Get-SysResultatBool $Sync.Resultat) { Show-Message 'Réglages mémoire remis dans leur état d’’avant. Redémarrez la console pour un effet complet.' }
        else { Show-Message 'Rétablissement incomplet : le détail figure dans le journal ; la sauvegarde restante est conservée.' -Avertissement }
        Update-SysSauvegarde
        Request-BilAnalyse
    })
}

# Réparation de Gaming Services (option avancée) : double confirmation, point de restauration, procédure Microsoft
function Invoke-SysReparationGaming {
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Patientez jusqu’’à la fin.' -f $script:Tache.Nom) -Avertissement; return }
    $xbox = Get-XbmEtat
    if ($xbox.Actif -eq $true) {
        Show-Message "Le mode Xbox est actif : son application d’accueil dépend de Gaming Services. Passez d’abord par le bureau Windows, fermez vos jeux, puis relancez la réparation." -Avertissement
        return
    }
    $texte = "Réparer Gaming Services selon la procédure officielle de Microsoft (KB5004327) ?`n`nÉtapes :`n1. création d’un point de restauration (sans lui, rien n’est fait) ;`n2. désinstallation de Gaming Services pour tous les comptes ;`n3. suppression des clés de service GamingServices et GamingServicesNet ;`n4. ensuite, vous redémarrez la console et réinstallez Gaming Services depuis l’application Xbox (bannière « Installer ») ou le Microsoft Store.`n`nJusqu’à la réinstallation, l’application Xbox, le Game Pass et le mode Xbox ne fonctionnent plus normalement. Fermez vos jeux et attendez la fin des téléchargements. Continuer ?"
    if (-not (Confirm-Action $texte)) { return }
    if (-not (Confirm-Action "Dernière confirmation : désinstaller Gaming Services maintenant ?`n`nL’opération s’annule par la réinstallation de Gaming Services (application Xbox ou Microsoft Store) ; le point de restauration rétablit les réglages du système, pas forcément l’application.")) { return }
    Write-Journal 'Réparation de Gaming Services demandée (double confirmation donnée).'
    [void](Start-Tache -Nom 'Réparation de Gaming Services' -Code '$Sync.Resultat = Invoke-SysReparationGamingServices' -ALaFin { Show-SysResultatGaming -Resultat $Sync.Resultat })
}

function Show-SysResultatGaming {
    param($Resultat)
    $r = $null
    foreach ($element in @($Resultat)) { if ($element -is [System.Collections.IDictionary]) { $r = $element } }
    if ((-not $r) -or (-not $r.Point)) {
        Show-Message "Réparation annulée : le point de restauration n’a pas pu être créé, rien n’a été désinstallé. Activez la protection du système (carte « Point de restauration » de l’onglet Maintenance), puis recommencez." -Avertissement
        return
    }
    $texte = ("Réparation de Gaming Services : {0} paquet(s) désinstallé(s), {1} clé(s) de service supprimée(s), {2} erreur(s) (détail dans le journal).`n`nÉtapes suivantes :`n1. redémarrez la console ;`n2. ouvrez l’application Xbox : une bannière propose d’installer Gaming Services, choisissez « Installer » (sinon : Microsoft Store, recherche « Gaming Services ») ;`n3. une fois l’installation terminée, relancez vos jeux.`n`nEn cas de problème, réinstallez Gaming Services (application Xbox ou Microsoft Store). Le point de restauration créé juste avant rétablit les réglages du système, pas forcément l’application (Maintenance, « Ouvrir la restauration du système »).`n`nRedémarrer maintenant ?" -f $r.Paquets, $r.Cles, $r.Erreurs)
    if (Confirm-Action $texte) {
        Write-Journal 'Redémarrage demandé après la réparation de Gaming Services.'
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\shutdown.exe') -ArgumentList '/r /t 5'
    } else {
        Write-Journal 'Gaming Services : pensez à redémarrer, puis à le réinstaller depuis l’’application Xbox ou le Microsoft Store.'
    }
}

# ---------- Écran ----------
function Update-EcrAffichage {
    $ligne = Get-BilLigneParId 'Frequence'
    if (-not $ligne) { $script:UI.TxtEcrEtat.Text = 'Fréquence non lue.'; return }
    $texte = 'Fréquence actuelle : ' + [string]$ligne.Detail
    $ecrans = $null
    if ($script:BilResultat.Donnees) { $ecrans = $script:BilResultat.Donnees.Ecrans }
    if ($ecrans -and ([int]$ecrans -gt 1)) { $texte += (' Écrans actifs : {0} (la valeur lue concerne l’’écran principal).' -f $ecrans) }
    $script:UI.TxtEcrEtat.Text = $texte
    $script:UI.TxtEcrEtat.Foreground = Get-BilPinceau (Get-BilCouleurEtat ([string]$ligne.Etat))
}
