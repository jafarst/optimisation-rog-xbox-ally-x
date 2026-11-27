# ---------- Module Réseau : fonctions d'interface (fil de l'interface uniquement) ----------

# Voyant : 0 = bon (vert), 1 = à voir (orange), 2 = à corriger (rouge), 3 = information (gris).
# Couleurs nommées du thème sombre ($script:Couleurs de la base, pinceau par Get-Pinceau).
function Set-ResVoyant {
    param($Controle, [string]$Texte, [int]$Niveau = 3)
    $couleurs = @('Ok', 'Attention', 'Alerte', 'TexteSecondaire')
    if (($Niveau -lt 0) -or ($Niveau -gt 3)) { $Niveau = 3 }
    $Controle.Text = $Texte
    $Controle.Foreground = Get-Pinceau $couleurs[$Niveau]
}

function New-ResDossier {
    if (-not (Test-Path -LiteralPath $script:ResDossier)) { New-Item -ItemType Directory -Path $script:ResDossier -Force | Out-Null }
}

# Lit un fichier de sauvegarde JSON du module ; $null s'il est absent ou illisible
function Read-WifiSauvegarde {
    param([string]$Fichier)
    if (-not (Test-Path -LiteralPath $Fichier)) { return $null }
    $s = $null
    try { foreach ($o in (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8 | ConvertFrom-Json)) { $s = $o } } catch { }
    return $s
}

# Ouvre une adresse par l'Explorateur : le navigateur (ou Steam) démarre avec les droits de l'utilisateur et non en
# administrateur (comportement de l'Explorateur, à valider sur la console) ; repli : Start-Process direct.
function Open-ResLien {
    param([string]$Adresse)
    if (-not $Adresse) { return }
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"{0}"' -f $Adresse) -ErrorAction Stop }
    catch { Start-Process $Adresse }
    Write-Journal ('Ouverture : ' + $Adresse)
}

function Get-WifiTexteEtat {
    param([int]$Etat)
    switch ($Etat) {
        0 { return 'pas prête' }
        1 { return 'connectée' }
        2 { return 'réseau ad hoc formé' }
        3 { return 'déconnexion en cours' }
        4 { return 'déconnectée' }
        5 { return 'association en cours' }
        6 { return 'recherche de réseaux' }
        7 { return 'authentification en cours' }
        default { return 'inconnu' }
    }
}

function Format-WifiBooleen {
    param([int]$Valeur, [string]$Oui, [string]$Non)
    if ($Valeur -eq 1) { return $Oui }
    if ($Valeur -eq 0) { return $Non }
    return 'non lu'
}

function Get-WifiNomEconomie {
    param($Valeur)
    if ($null -eq $Valeur) { return 'inconnu' }
    $v = [int]$Valeur
    if ($v -lt 0) { return 'non lu' }
    if ($script:WifiNomsEconomie.ContainsKey($v)) { return ('{0} ({1})' -f $script:WifiNomsEconomie[$v], $v) }
    return ('valeur {0}' -f $v)
}

# Débit de la lecture temps réel : unité non documentée ; on retient l'interprétation (kbit/s ou Mbit/s) la plus
# proche de la vitesse de liaison donnée par Windows, sinon un seuil [déduction, à valider sur la console]
function Get-WifiDebitTempsReelMbps {
    param([double]$Brut, [double]$ReferenceMbps)
    if ($Brut -le 0) { return -1 }
    if ($ReferenceMbps -gt 0) {
        $ecartKbps = [Math]::Abs([Math]::Log(($Brut / 1000) / $ReferenceMbps))
        $ecartMbps = [Math]::Abs([Math]::Log($Brut / $ReferenceMbps))
        if ($ecartKbps -lt $ecartMbps) { return $Brut / 1000 }
        return $Brut
    }
    if ($Brut -ge 10000) { return $Brut / 1000 }
    return $Brut
}

# ---------- Chargement de l'onglet ----------
function Initialize-ResOnglet {
    $script:UI.TxtResGuideWifi.Text = $script:ResTexteGuideWifi
    $script:UI.TxtNuageGuide.Text = $script:NuageTexteGuide
    $script:UI.TxtNuageBetterXcloud.Text = $script:NuageTexteBetterXcloud
    $script:UI.TxtNuageDistance.Text = $script:NuageTexteDistance
    $script:UI.TxtResStation.Text = $script:ResTexteStation
    $script:UI.TxtWifiPilotes.Text = 'Pilotes non encore lus.' + [Environment]::NewLine + [Environment]::NewLine + $script:WifiTextePilotes
    Initialize-NuageTiers
    Update-WifiModeFlux
    Update-WifiAlimentation
    Update-WifiBandeChoix
    if ($script:WifiErreurCompilation) {
        Write-Journal ('Réseau : lecture native du Wi-Fi indisponible (compilation C#) : ' + $script:WifiErreurCompilation)
    }
    # Lecture lente (pilotes, propriétés avancées) dans une tâche de fond, dès que la voie est libre
    Add-TacheEnAttente { Start-WifiLecture }
}

# ---------- Wi-Fi : lecture et affichage ----------
function Start-WifiLecture {
    $lancee = [bool](Start-Tache -Nom 'Lecture du Wi-Fi' -Code '$Sync.Resultat = Get-WifiEtat' -ALaFin { Show-WifiEtat -Etat $Sync.Resultat })
    if ($lancee) { Set-ResVoyant -Controle $script:UI.TxtWifiVerdict -Texte 'Lecture en cours...' -Niveau 3 }
}

function Get-WifiInterfacePrincipale {
    param([hashtable]$Etat)
    $liste = @($Etat.Interfaces)
    $w = @($liste | Where-Object { $_.EtatInterface -eq 1 }) | Select-Object -First 1
    if (-not $w) { $w = $liste | Select-Object -First 1 }
    return $w
}

function Show-WifiEtat {
    param($Etat)
    if (-not $Etat) {
        Set-ResVoyant -Controle $script:UI.TxtWifiVerdict -Texte 'Lecture impossible. Appuyez sur « Relire l’’état du Wi-Fi » ; si cela recommence, lancez l’’autotest (onglet Maintenance) et envoyez son rapport.' -Niveau 3
        return
    }
    $script:WifiDernierEtat = $Etat
    $nl = [Environment]::NewLine
    $w = Get-WifiInterfacePrincipale -Etat $Etat
    $adapt = $null
    if ($w) { $adapt = @($Etat.Adaptateurs | Where-Object { $_.Guid -eq ([string]$w.Guid).ToLowerInvariant() }) | Select-Object -First 1 }
    if (-not $adapt) { $adapt = @($Etat.Adaptateurs | Where-Object { $_.Support -eq 9 }) | Select-Object -First 1 }
    $ethernet = @($Etat.Adaptateurs | Where-Object { ($_.Support -eq 14) -and $_.Connecte })
    $route = $Etat.Route
    $routeEthernet = $false
    if ($route -and ($route.Index -ge 0)) { $routeEthernet = (@($ethernet | Where-Object { $_.Index -eq $route.Index }).Count -gt 0) }

    $lignes = New-Object System.Collections.ArrayList
    $localisation = $false
    $bande = $null
    $qualite = -1
    $rssi = $null
    $connecte = $false
    $refMbps = 0
    if ($adapt -and ($adapt.Reception -gt 0)) { $refMbps = $adapt.Reception / 1000000 }

    if ($w) {
        $connecte = ($w.EtatInterface -eq 1)
        $nomWindows = ''
        if ($adapt) { $nomWindows = ' (nom Windows : « ' + $adapt.Nom + ' »)' }
        [void]$lignes.Add('Carte Wi-Fi : ' + $w.Description + $nomWindows)
        [void]$lignes.Add('État : ' + (Get-WifiTexteEtat $w.EtatInterface))
    } elseif ($adapt) {
        $connecte = [bool]$adapt.Connecte
        [void]$lignes.Add(('Carte Wi-Fi : {0} (nom Windows : « {1} »), {2}' -f $adapt.Description, $adapt.Nom, $(if ($connecte) { 'connectée' } else { 'non connectée' })))
    }

    if ($w -and $connecte) {
        # Réseau, norme et débits : connexion en cours (autorisation de localisation exigée depuis Windows 11 24H2)
        if ($w.CodeConnexion -eq 0) {
            [void]$lignes.Add(('Réseau : {0} (profil « {1} »)' -f $w.Ssid, $w.Profil))
        } elseif ($w.CodeConnexion -eq 5) {
            $localisation = $true
            [void]$lignes.Add('Réseau, norme et débits de la connexion : non lus. Windows exige l''autorisation de localisation : bouton « Autoriser la localisation » (Paramètres > Confidentialité et sécurité > Localisation), puis « Relire l''état du Wi-Fi ».')
        } else {
            [void]$lignes.Add('Réseau : non lu (' + (Get-WifiTexteCode $w.CodeConnexion) + ').')
        }
        # Bande : fréquence de la lecture temps réel, sinon canal et norme
        $frequence = -1
        if ($w.CodeTempsReel -eq 0) { $frequence = [long]$w.TempsReelFrequenceBrute }
        $phy = [int]$w.Phy
        if (($phy -le 0) -and ($w.CodeTempsReel -eq 0)) { $phy = [int]$w.TempsReelPhy }
        $canal = -1
        if ($w.CodeCanal -eq 0) { $canal = [long]$w.Canal }
        $bande = Get-WifiBande -FrequenceBrute $frequence -Canal $canal -Phy $phy
        if ($bande.Bande) {
            if ($bande.Source -eq 'fréquence') { [void]$lignes.Add(('Bande : {0} GHz (fréquence {1} MHz, lecture temps réel)' -f $bande.Bande, $bande.FrequenceMhz)) }
            else { [void]$lignes.Add(('Bande : {0} GHz (déduite du canal {1} et de la norme)' -f $bande.Bande, $canal)) }
        } elseif ($bande.Note) {
            [void]$lignes.Add('Bande : indéterminée (' + $bande.Note + ').')
        } else {
            [void]$lignes.Add(('Bande : non lue (lecture temps réel : {0} ; canal : {1}).' -f (Get-WifiTexteCode $w.CodeTempsReel), (Get-WifiTexteCode $w.CodeCanal)))
        }
        if ($canal -gt 0) { [void]$lignes.Add('Canal : ' + $canal) }
        $norme = Get-WifiNorme $phy
        if ($norme) { [void]$lignes.Add('Norme : ' + $norme) }
        # Signal : qualité 0-100 % (0 % = -100 dBm, 100 % = -50 dBm selon Microsoft) et RSSI
        if ($w.CodeConnexion -eq 0) { $qualite = [int]$w.QualiteSignal }
        elseif ($w.CodeTempsReel -eq 0) { $qualite = [int]$w.TempsReelQualite }
        if ($w.TempsReelRssiLu) { $rssi = [int]$w.TempsReelRssi } elseif ($w.CodeRssi -eq 0) { $rssi = [int]$w.Rssi }
        $texteSignal = 'Signal : '
        if ($qualite -ge 0) { $texteSignal += ('{0} % (environ {1:N0} dBm)' -f $qualite, (-100 + $qualite / 2.0)) } else { $texteSignal += 'qualité non lue' }
        if ($null -ne $rssi) { $texteSignal += ('; RSSI lu : {0} dBm' -f $rssi) }
        [void]$lignes.Add($texteSignal)
        # Débits de liaison
        if (($w.CodeConnexion -eq 0) -and ($w.DebitReceptionKbps -ge 0)) {
            [void]$lignes.Add(('Débits de liaison (API Wi-Fi) : réception {0:N0} Mbit/s, émission {1:N0} Mbit/s' -f ($w.DebitReceptionKbps / 1000), ($w.DebitEmissionKbps / 1000)))
        } elseif (($w.CodeTempsReel -eq 0) -and ($w.TempsReelReception -gt 0)) {
            $rx = Get-WifiDebitTempsReelMbps -Brut $w.TempsReelReception -ReferenceMbps $refMbps
            $tx = Get-WifiDebitTempsReelMbps -Brut $w.TempsReelEmission -ReferenceMbps $refMbps
            [void]$lignes.Add(('Débits de liaison (lecture temps réel, unité déduite, à valider) : réception {0:N0} Mbit/s, émission {1:N0} Mbit/s' -f $rx, $tx))
        }
        if ($w.TempsReelLargeurBrute -gt 0) { [void]$lignes.Add('Largeur de canal (valeur brute, unité non documentée) : ' + $w.TempsReelLargeurBrute) }
        [void]$lignes.Add(('Balayage en arrière-plan : {0} ; mode diffusion multimédia : {1} (relus par l''API)' -f (Format-WifiBooleen $w.BalayageActif 'actif' 'coupé'), (Format-WifiBooleen $w.ModeDiffusion 'actif' 'inactif')))
    }
    if ($adapt) {
        if ($adapt.Reception -gt 0) { [void]$lignes.Add(('Vitesse de liaison (carte réseau Windows) : réception {0:N0} Mbit/s, émission {1:N0} Mbit/s' -f ($adapt.Reception / 1000000), ($adapt.Emission / 1000000))) }
        $case = switch ([string]$adapt.CaseEconomie) {
            'Enabled'     { 'cochée' }
            'Disabled'    { 'décochée' }
            'Unsupported' { 'non proposée par le pilote' }
            default       { 'non lue (onglet souvent absent sur les appareils en veille moderne)' }
        }
        [void]$lignes.Add('Case « Autoriser l''ordinateur à éteindre ce périphérique » (lecture seule) : ' + $case)
    }
    if ($route -and $route.Passerelle) { [void]$lignes.Add(('Route par défaut : passerelle {0} via « {1} »' -f $route.Passerelle, $route.Interface)) }
    if ($ethernet.Count -gt 0) {
        $t = 'Ethernet connecté : ' + (($ethernet | ForEach-Object { $_.Nom }) -join ', ')
        if ($routeEthernet) { $t += ' ; la route par défaut passe par lui : priorité au câble.' } else { $t += ' ; la route par défaut ne passe pas par lui.' }
        [void]$lignes.Add($t)
    }
    if ($Etat.Geolocalisation -eq 'Disabled') { [void]$lignes.Add('Service de géolocalisation (lfsvc) désactivé : la lecture du Wi-Fi pourrait en souffrir (non documenté). Il n''est pas conseillé de le désactiver.') }
    if ($Etat.ApiCode -ne 0) {
        $raison = Get-WifiTexteCode $Etat.ApiCode
        if ($Etat.ApiCode -eq -2) { $raison += ' ' + $script:WifiErreurCompilation }
        [void]$lignes.Add('API Wi-Fi native : non disponible (' + $raison + ' ' + $Etat.ApiMessage + '). Repli : carte réseau Windows.')
    } elseif ($w) {
        [void]$lignes.Add(('Lecture du {0}. Codes de l''API : connexion en cours {1}, temps réel {2}, canal {3}, RSSI {4}.' -f $Etat.Date, $w.CodeConnexion, $w.CodeTempsReel, $w.CodeCanal, $w.CodeRssi))
    }
    if ($Etat.ErreurAdaptateurs) { [void]$lignes.Add('Cartes réseau non lues : ' + $Etat.ErreurAdaptateurs) }

    # Verdict
    $niveau = 3
    $verdict = ''
    # Verdict en mots simples : « Votre Wi-Fi : bon / moyen / faible », puis pourquoi et que faire (règles et niveaux inchangés)
    if ($routeEthernet) {
        $niveau = 0; $verdict = 'Votre connexion : bonne. Elle passe par le câble Ethernet, conseillé par Microsoft.'
    } elseif ((-not $w) -and (-not $adapt)) {
        $verdict = 'Aucune carte Wi-Fi détectée sur cet appareil.'
    } elseif (-not $connecte) {
        $verdict = 'Votre Wi-Fi : non connecté. Connectez-vous à votre box, puis appuyez sur « Relire l’’état du Wi-Fi ».'
    } else {
        $signalFaible = ((($qualite -ge 0) -and ($qualite -lt $script:WifiSeuilsSignal.QualiteFaible)) -or (($qualite -lt 0) -and ($null -ne $rssi) -and ($rssi -lt $script:WifiSeuilsSignal.RssiFaible)))
        $texteQualite = 'non lu'
        if ($qualite -ge 0) { $texteQualite = [string]$qualite + ' %' } elseif ($null -ne $rssi) { $texteQualite = [string]$rssi + ' dBm' }
        $texteSignal = 'signal non lu'
        if ($texteQualite -ne 'non lu') { $texteSignal = 'signal de ' + $texteQualite }
        if ($bande -and ($bande.Bande -eq '2,4')) {
            $niveau = 2; $verdict = 'Votre Wi-Fi : faible pour jouer en ligne. Pourquoi : la console est en 2,4 GHz ; Microsoft conseille le 5 GHz pour le jeu en nuage. Que faire : connectez-la au réseau 5 GHz ou 6 GHz de la box (guide : « Optimiser le Wi-Fi »).'
        } elseif ($signalFaible) {
            $niveau = 1; $verdict = ('Votre Wi-Fi : moyen. Pourquoi : le signal est faible ({0}). Que faire : rapprochez-vous de la box ou du point d’’accès principal.' -f $texteQualite)
        } elseif ($bande -and (@('5', '6') -contains $bande.Bande)) {
            $niveau = 0; $verdict = ('Votre Wi-Fi : bon. Bande {0} GHz (conseillée) et {1}.' -f $bande.Bande, $texteSignal)
        } else {
            $niveau = 1; $verdict = 'Votre Wi-Fi : à vérifier. La bande utilisée (2,4, 5 ou 6 GHz) n’’a pas pu être lue : voir « Pour aller plus loin » ci-dessous.'
        }
    }
    if ($localisation) { $verdict += ' Certaines informations manquent : appuyez sur « Autoriser la localisation ».' }
    Set-ResVoyant -Controle $script:UI.TxtWifiVerdict -Texte $verdict -Niveau $niveau
    $script:UI.TxtWifiDetails.Text = ($lignes -join $nl)
    Write-Journal ('Wi-Fi : ' + $verdict)

    # Liaison utilisée, rappelée dans l'onglet Lecture à distance (P4-13)
    if ($routeEthernet) { Set-ResVoyant -Controle $script:UI.TxtResEthernet -Texte 'Câble Ethernet actif : la connexion passe par le câble (route par défaut).' -Niveau 0 }
    elseif ($ethernet.Count -gt 0) { Set-ResVoyant -Controle $script:UI.TxtResEthernet -Texte 'Câble Ethernet branché, mais la connexion ne passe pas par lui (route par défaut) : vérifiez la station d’’accueil.' -Niveau 1 }
    else { Set-ResVoyant -Controle $script:UI.TxtResEthernet -Texte 'Aucun câble Ethernet : la connexion passe par le Wi-Fi.' -Niveau 3 }

    # Pilotes MediaTek
    $p = New-Object System.Collections.ArrayList
    if (@($Etat.Pilotes).Count -gt 0) {
        foreach ($d in @($Etat.Pilotes)) { [void]$p.Add(('{0} ({1}) : version {2} du {3}' -f $d.Nom, $d.Classe, $d.Version, $d.Date)) }
    } else {
        if ($Etat.ErreurPilotes) { [void]$p.Add('Pilotes non lus : ' + $Etat.ErreurPilotes) } else { [void]$p.Add('Aucun pilote MediaTek trouvé (carte d''une autre marque, ou console non concernée).') }
        if ($adapt -and $adapt.Pilote) { [void]$p.Add(('Pilote de la carte Wi-Fi (Windows) : {0} {1} du {2}' -f $adapt.Fournisseur, $adapt.Pilote, $adapt.DatePilote)) }
    }
    $script:UI.TxtWifiPilotes.Text = ($p -join $nl) + $nl + $nl + $script:WifiTextePilotes

    Show-WifiProprietes -Etat $Etat
}

# Grille des propriétés avancées et repérage de la bande préférée par mot-clé de registre
function Show-WifiProprietes {
    param($Etat)
    $script:WifiProprieteBande = $null
    $items = foreach ($pr in @($Etat.Proprietes)) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $pr.Nom
        $item.Info = $pr.Valeur
        $item.Cle = $pr.MotCle
        $item.Description = (@($pr.Affichages) -join ' | ')
        if ($pr.MotCle -match $script:WifiMotifBande) {
            $item.Avis = 'Bande préférée : réglage guidé possible ci-dessous.'
            if (-not $script:WifiProprieteBande) { $script:WifiProprieteBande = $pr }
        } elseif ($pr.MotCle -match $script:WifiMotifItinerance) {
            $item.Avis = 'Itinérance : non modifiée (aucune valeur conseillée par MediaTek ou ASUS).'
        } elseif ($pr.MotCle -match $script:WifiMotifMimo) {
            $item.Avis = 'Économie d''énergie MIMO : non modifiée. MSI conseille « No SMPS » sur d''autres portables (2023), sans source MediaTek.'
        }
        $item
    }
    $script:UI.GrilleWifiProprietes.ItemsSource = @($items | Where-Object { $_ })
    Update-WifiBandeChoix
}

function Update-WifiBandeChoix {
    $combo = $script:UI.ComboWifiBande
    $combo.Items.Clear()
    $combo.IsEnabled = $false
    $script:UI.BtnWifiBandeAppliquer.IsEnabled = $false
    $sauvegarde = Read-WifiSauvegarde -Fichier $script:WifiFichierBande
    $script:UI.BtnWifiBandeRestaurer.IsEnabled = [bool]$sauvegarde
    $suite = ''
    if ($sauvegarde) { $suite = (' Valeur d''origine sauvegardée le {0} : « {1} ».' -f ([string]$sauvegarde.Date).Replace('T', ' '), [string]$sauvegarde.Affichage) }
    $p = $script:WifiProprieteBande
    if (-not $p) {
        if (-not $script:WifiDernierEtat) { $script:UI.TxtWifiBande.Text = 'Bande préférée : lisez d''abord l''état du Wi-Fi.' + $suite; return }
        if ($script:WifiDernierEtat.ErreurProprietes) { $script:UI.TxtWifiBande.Text = 'Propriétés avancées non lues : ' + $script:WifiDernierEtat.ErreurProprietes + $suite; return }
        $script:UI.TxtWifiBande.Text = 'Bande préférée : aucune propriété reconnue sur ce pilote (mot-clé de registre attendu, à valider sur la console). Rien n''est réglable ici : créez plutôt un réseau 5 ou 6 GHz distinct sur la box.' + $suite
        return
    }
    $affichages = @($p.Affichages)
    $valeurs = @($p.ValeursRegistre)
    if (($valeurs.Count -eq 0) -or ($valeurs.Count -ne $affichages.Count)) {
        $script:UI.TxtWifiBande.Text = ('Bande préférée trouvée (« {0} », mot-clé {1}) mais sans liste de valeurs : non réglable ici.' -f $p.Nom, $p.MotCle) + $suite
        return
    }
    for ($i = 0; $i -lt $valeurs.Count; $i++) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = [string]$affichages[$i]
        $ci.Tag = [string]$valeurs[$i]
        [void]$combo.Items.Add($ci)
        if (@($p.ValeurRegistre) -contains [string]$valeurs[$i]) { $combo.SelectedItem = $ci }
    }
    $combo.IsEnabled = $true
    $script:UI.BtnWifiBandeAppliquer.IsEnabled = $true
    $script:UI.TxtWifiBande.Text = ('Bande préférée trouvée : « {0} » (mot-clé {1}), valeur actuelle « {2} ». Choisissez la valeur qui mentionne 6 GHz si la box le propose, sinon 5 GHz.' -f $p.Nom, $p.MotCle, $p.Valeur) + $suite
}

function Set-WifiBandeChoisie {
    $p = $script:WifiProprieteBande
    $ci = $script:UI.ComboWifiBande.SelectedItem
    if ((-not $p) -or (-not $ci) -or (-not $script:WifiDernierEtat) -or (-not $script:WifiDernierEtat.NomWifi)) { Show-Message 'Lisez l''état du Wi-Fi puis choisissez une valeur dans la liste.'; return }
    if (@($p.ValeurRegistre) -contains [string]$ci.Tag) { Show-Message 'Cette valeur est déjà en place.'; return }
    $texte = "Régler « {0} » sur « {1} » ?`n`nLa carte Wi-Fi redémarre : coupure de quelques secondes (le mode flux, s'il est actif, s'arrête). La valeur d'origine (« {2} ») est sauvegardée dans {3} et peut être rétablie avec « Rétablir la valeur d'origine » ou « Tout rétablir ».`n`nAucune source MediaTek ne garantit l'effet : le pilote peut ignorer ce réglage (cas signalé en 2023)." -f $p.Nom, [string]$ci.Content, $p.Valeur, $script:WifiFichierBande
    if (-not (Confirm-Action $texte)) { return }
    Write-Journal ('Bande préférée : réglage demandé ({0} = {1}).' -f $p.MotCle, [string]$ci.Content)
    $entree = @{ Nom = $script:WifiDernierEtat.NomWifi; MotCle = $p.MotCle; Valeur = [string]$ci.Tag; Fichier = $script:WifiFichierBande }
    [void](Start-Tache -Nom 'Réglage de la bande préférée' -Entree $entree -Code 'try { Set-WifiBandePreferee -Nom $Entree.Nom -MotCle $Entree.MotCle -Valeur $Entree.Valeur -Fichier $Entree.Fichier } catch { Write-Log (''Bande préférée : échec du réglage : '' + $_.Exception.Message) }; Start-Sleep -Seconds 4; $Sync.Resultat = Get-WifiEtat' -ALaFin { Show-WifiEtat -Etat $Sync.Resultat; Update-WifiModeFlux })
}

# Rétablissement de la bande d'origine (bouton ou « Tout rétablir ») : en tâche de fond, dès que la voie est libre
function Restore-WifiBande {
    param([switch]$SansConfirmation)
    if (-not (Test-Path -LiteralPath $script:WifiFichierBande)) {
        if (-not $SansConfirmation) { Show-Message 'Aucune valeur d''origine sauvegardée : rien à rétablir.' }
        return
    }
    if (-not $SansConfirmation) {
        $s = Read-WifiSauvegarde -Fichier $script:WifiFichierBande
        if (-not (Confirm-Action ('Rétablir la bande préférée d''origine (« {0} ») ? La carte Wi-Fi redémarre : coupure de quelques secondes.' -f [string]$s.Affichage))) { return }
    }
    Add-TacheEnAttente {
        [void](Start-Tache -Nom 'Rétablissement de la bande préférée' -Entree @{ Fichier = $script:WifiFichierBande } -Code 'try { Restore-WifiBandePreferee -Fichier $Entree.Fichier } catch { Write-Log (''Bande préférée : rétablissement impossible : '' + $_.Exception.Message) }; Start-Sleep -Seconds 4; $Sync.Resultat = Get-WifiEtat' -ALaFin {
            if ($script:OngletsCharges.ContainsKey('OngletReseau')) { Show-WifiEtat -Etat $Sync.Resultat; Update-WifiModeFlux }
        })
    }
}

# ---------- Mode flux (P4-03) ----------
function Update-WifiModeFlux {
    $type = 'OptimiseurPC.WifiNatif' -as [type]
    if (-not $type) {
        Set-ResVoyant -Controle $script:UI.TxtWifiModeFlux -Texte ('Mode flux indisponible : lecture native du Wi-Fi non compilée. ' + $script:WifiErreurCompilation) -Niveau 3
        $script:UI.BtnWifiModeFluxActiver.IsEnabled = $false
        $script:UI.BtnWifiModeFluxDesactiver.IsEnabled = $false
        return
    }
    $actif = [bool]$type::ModeFluxActif
    $script:UI.BtnWifiModeFluxDesactiver.IsEnabled = $actif
    if ($actif) {
        $depuis = ''
        if ($script:WifiModeFluxDepuis) { $depuis = ' depuis ' + $script:WifiModeFluxDepuis.ToString('HH:mm') }
        # État relu : après une déconnexion, Windows a rétabli le balayage et coupé le mode diffusion
        $perdu = $false
        try {
            $relu = $type::Lire()
            if ($relu.Code -eq 0) {
                $w = @($relu.Interfaces | Where-Object { [string]$_.Guid -eq [string]$type::InterfaceModeFlux }) | Select-Object -First 1
                if ((-not $w) -or ($w.EtatInterface -ne 1) -or (($w.BalayageActif -eq 1) -and ($w.ModeDiffusion -eq 0))) { $perdu = $true }
            }
        } catch { }
        if ($perdu) {
            Set-ResVoyant -Controle $script:UI.TxtWifiModeFlux -Texte 'Mode flux : demandé, mais l''état relu montre que Windows l''a rétabli (déconnexion ou reconnexion du Wi-Fi). Appuyez sur « Activer le mode flux » pour le réappliquer.' -Niveau 1
        } else {
            Set-ResVoyant -Controle $script:UI.TxtWifiModeFlux -Texte ('Mode flux : actif{0}. Il le reste tant que l''Optimiseur est ouvert et que le Wi-Fi reste connecté ; Windows le rétablit seul à la déconnexion.' -f $depuis) -Niveau 0
        }
    } else {
        Set-ResVoyant -Controle $script:UI.TxtWifiModeFlux -Texte 'Mode flux : inactif.' -Niveau 3
    }
}

function Enable-WifiModeFlux {
    $type = 'OptimiseurPC.WifiNatif' -as [type]
    if (-not $type) { Show-Message ('Mode flux non disponible sur cet appareil (lecture native du Wi-Fi non compilée).' + [Environment]::NewLine + $script:WifiErreurCompilation) -Avertissement; return }
    $lecture = $type::Lire()
    if ($lecture.Code -ne 0) { Show-Message ('Le Wi-Fi de Windows ne répond pas ({0}). Vérifiez que le Wi-Fi est activé, puis réessayez.' -f (Get-WifiTexteCode $lecture.Code)) -Avertissement; return }
    $cible = @($lecture.Interfaces | Where-Object { $_.EtatInterface -eq 1 }) | Select-Object -First 1
    if (-not $cible) { Show-Message 'Aucune connexion Wi-Fi active : le mode flux ne s''applique qu''à une connexion en cours. Connectez-vous d''abord au Wi-Fi.'; return }
    $texte = "Activer le mode flux sur « {0} » ?`n`n- balayage Wi-Fi en arrière-plan coupé ;`n- mode « diffusion multimédia » du pilote activé.`n`nRéglages temporaires : Windows les rétablit à la déconnexion du Wi-Fi ; l'Optimiseur les rétablit avec « Désactiver le mode flux », avec « Tout rétablir » et à sa fermeture. Gain non mesuré sur la console : vérifiez la connexion avant et après (« Vérifier ma connexion »)." -f $cible.Description
    if (-not (Confirm-Action $texte)) { return }
    # Sauvegarde : état relu avant l'activation, noté dans le journal (réglage temporaire, rien n'est écrit sur le disque)
    Write-Journal ('Mode flux : état avant activation sur « {0} » : balayage en arrière-plan {1}, mode diffusion {2}.' -f $cible.Description, (Format-WifiBooleen $cible.BalayageActif 'actif' 'coupé'), (Format-WifiBooleen $cible.ModeDiffusion 'actif' 'inactif'))
    if ($type::ModeFluxActif) { [void]$type::DesactiverModeFlux() }
    $r = $type::ActiverModeFlux([string]$cible.Guid)
    if ($r.CodeOuverture -ne 0) {
        Write-Journal ('Mode flux : ouverture de l''API Wi-Fi impossible ({0}) {1}' -f (Get-WifiTexteCode $r.CodeOuverture), $r.Message)
        Show-Message ('Le mode flux n''a pas pu être activé ({0}). Vérifiez que le Wi-Fi est connecté, puis réessayez.' -f (Get-WifiTexteCode $r.CodeOuverture)) -Avertissement
        Update-WifiModeFlux
        return
    }
    Write-Journal ('Mode flux : balayage en arrière-plan coupé : {0} ; mode diffusion multimédia : {1}. {2}' -f (Get-WifiTexteCode $r.CodeBalayage), (Get-WifiTexteCode $r.CodeDiffusion), $r.Message)
    if ($type::ModeFluxActif) {
        $script:WifiModeFluxDepuis = Get-Date
        Write-Journal 'Mode flux actif pour la session. Retour : « Désactiver le mode flux », déconnexion du Wi-Fi ou fermeture de l''Optimiseur.'
        # Relecture de contrôle (l'état relu peut refléter l'ensemble des programmes clients : à valider sur la console)
        $verif = $type::Lire()
        $v = @($verif.Interfaces | Where-Object { $_.Guid -eq $cible.Guid }) | Select-Object -First 1
        if ($v) { Write-Journal ('Mode flux, relecture par l''API : balayage en arrière-plan {0}, mode diffusion {1} (à valider).' -f (Format-WifiBooleen $v.BalayageActif 'actif' 'coupé'), (Format-WifiBooleen $v.ModeDiffusion 'actif' 'inactif')) }
    } else {
        Show-Message ('Le pilote a refusé les deux réglages (balayage : {0} ; mode diffusion : {1}). Rien n''a été modifié.' -f (Get-WifiTexteCode $r.CodeBalayage), (Get-WifiTexteCode $r.CodeDiffusion)) -Avertissement
    }
    Update-WifiModeFlux
}

function Disable-WifiModeFlux {
    param([switch]$Silencieux)
    $type = 'OptimiseurPC.WifiNatif' -as [type]
    if (-not $type) { return }
    if (-not $type::ModeFluxActif) {
        if (-not $Silencieux) { Show-Message 'Le mode flux n''est pas actif.' }
        Update-WifiModeFlux
        return
    }
    $r = $type::DesactiverModeFlux()
    $texte = 'Mode flux désactivé : balayage en arrière-plan rétabli : {0} ; mode diffusion désactivé : {1}.' -f (Get-WifiTexteCode $r.CodeBalayage), (Get-WifiTexteCode $r.CodeDiffusion)
    if (($r.CodeBalayage -eq 5023) -or ($r.CodeDiffusion -eq 5023)) { $texte += ' Le Wi-Fi s''était déconnecté entre-temps : Windows avait déjà rétabli ces réglages.' }
    Write-Journal $texte
    $script:WifiModeFluxDepuis = $null
    Update-WifiModeFlux
}

# ---------- Économie d'énergie de la carte Wi-Fi sur secteur (P4-04) ----------
function Update-WifiAlimentation {
    $v = Get-WifiAlimentationValeurs -SousGroupe $script:WifiGuidSousGroupe -Reglage $script:WifiGuidEconomie
    $sauvegarde = Read-WifiSauvegarde -Fichier $script:WifiFichierAlimentation
    $script:UI.BtnWifiAlimRestaurer.IsEnabled = [bool]$sauvegarde
    if (($v.Code -ne 0) -or ($v.Secteur -lt 0)) {
        Set-ResVoyant -Controle $script:UI.TxtWifiAlimentation -Texte ('Réglage « Mode économie d''énergie » de la carte sans fil introuvable dans le mode d''alimentation actif ({0}) : non disponible sur cet appareil.' -f (Get-WifiTexteCode $v.Code)) -Niveau 3
        $script:UI.BtnWifiAlimAppliquer.IsEnabled = $false
        return
    }
    $script:UI.BtnWifiAlimAppliquer.IsEnabled = ($v.Secteur -ne 0)
    $texte = 'Sur secteur : {0} ; sur batterie : {1} (jamais modifié par l''Optimiseur).' -f (Get-WifiNomEconomie $v.Secteur), (Get-WifiNomEconomie $v.Batterie)
    if ($v.Source -eq 'powercfg') { $texte += ' Lecture de repli par powercfg.' }
    if ($sauvegarde) {
        $texte += (' Valeur d''origine sur secteur, sauvegardée le {0} : {1}.' -f ([string]$sauvegarde.Date).Replace('T', ' '), (Get-WifiNomEconomie $sauvegarde.Secteur))
        if ($v.Secteur -ne 0) { $texte += ' La valeur a changé depuis le réglage (changement de mode d''alimentation ou Armoury Crate ?).' }
    }
    $niveau = 1
    if ($v.Secteur -eq 0) { $niveau = 0 }
    Set-ResVoyant -Controle $script:UI.TxtWifiAlimentation -Texte $texte -Niveau $niveau
}

function Set-WifiAlimentationSecteur {
    $v = Get-WifiAlimentationValeurs -SousGroupe $script:WifiGuidSousGroupe -Reglage $script:WifiGuidEconomie
    if (($v.Code -ne 0) -or ($v.Secteur -lt 0)) { Show-Message 'Réglage introuvable dans le mode d''alimentation actif : non disponible sur cet appareil.' -Avertissement; return }
    if ($v.Secteur -eq 0) { Show-Message 'La carte Wi-Fi est déjà en performances maximales sur secteur : rien à faire.'; Update-WifiAlimentation; return }
    if ([string]$v.Schema -notmatch '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') { Show-Message 'Mode d''alimentation actif non identifié : sans lui, la valeur d''origine ne pourrait pas être rétablie. Rien n''a été modifié.' -Avertissement; return }
    # Une sauvegarde faite sur un autre mode d'alimentation ne permettrait pas de rétablir celui-ci : refus
    if (Test-Path -LiteralPath $script:WifiFichierAlimentation) {
        $existante = $null
        try { $existante = (Get-Content -LiteralPath $script:WifiFichierAlimentation -Raw -Encoding UTF8) | ConvertFrom-Json } catch { }
        if ($existante -and ([string]$existante.Schema -ine [string]$v.Schema)) {
            Show-Message 'Une valeur d''origine a été sauvegardée sur un autre mode d''alimentation Windows. Rétablissez d''abord la valeur d''origine (bouton « Rétablir la valeur d''origine » ou « Tout rétablir »), puis recommencez.' -Avertissement
            return
        }
    }
    $texte = "Régler la carte Wi-Fi sur « performances maximales » sur secteur ?`n`nValeur actuelle sur secteur : {0}. La valeur sur batterie ({1}) n'est pas modifiée.`nLa valeur d'origine est sauvegardée dans {2} et peut être rétablie avec « Rétablir la valeur d'origine » ou « Tout rétablir ».`n`nEffet attendu : latence possiblement plus régulière sur secteur, consommation un peu plus élevée ; gain non mesuré sur la console." -f (Get-WifiNomEconomie $v.Secteur), (Get-WifiNomEconomie $v.Batterie), $script:WifiFichierAlimentation
    if (-not (Confirm-Action $texte)) { return }
    # Sauvegarde AVANT l'écriture ; la première valeur d'origine est conservée (un second réglage ne l'écrase pas)
    if (-not (Test-Path -LiteralPath $script:WifiFichierAlimentation)) {
        New-ResDossier
        $sauvegarde = @{ Schema = $v.Schema; Secteur = $v.Secteur; Batterie = $v.Batterie; Date = (Get-Date).ToString('s') }
        [IO.File]::WriteAllText($script:WifiFichierAlimentation, ($sauvegarde | ConvertTo-Json -Depth 6), [Text.Encoding]::UTF8)
        Write-Journal ('Carte Wi-Fi : valeur d''origine sur secteur sauvegardée ({0}) dans {1}' -f (Get-WifiNomEconomie $v.Secteur), $script:WifiFichierAlimentation)
    }
    $sortie = & powercfg.exe /setacvalueindex SCHEME_CURRENT $script:WifiGuidSousGroupe $script:WifiGuidEconomie 0 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Journal ('Carte Wi-Fi : échec du réglage sur secteur (powercfg, code {0}) : {1}' -f $LASTEXITCODE, (($sortie | Out-String).Trim()))
        Show-Message 'Le réglage n''a pas pu être appliqué : la valeur n''a pas changé. Réessayez ; le détail est écrit dans le journal.' -Avertissement
        Update-WifiAlimentation
        return
    }
    $sortie = & powercfg.exe /setactive SCHEME_CURRENT 2>&1
    $apres = Get-WifiAlimentationValeurs -SousGroupe $script:WifiGuidSousGroupe -Reglage $script:WifiGuidEconomie
    Write-Journal ('Carte Wi-Fi : sur secteur, {0} (relu) ; sur batterie, {1} (inchangé). Retour : « Rétablir la valeur d''origine » ou « Tout rétablir ».' -f (Get-WifiNomEconomie $apres.Secteur), (Get-WifiNomEconomie $apres.Batterie))
    Update-WifiAlimentation
}

function Restore-WifiAlimentation {
    param([switch]$SansConfirmation)
    $s = Read-WifiSauvegarde -Fichier $script:WifiFichierAlimentation
    if (-not $s) {
        if (-not $SansConfirmation) { Show-Message 'Aucune valeur d''origine sauvegardée : rien à rétablir.' }
        return
    }
    $schema = [string]$s.Schema
    $valeur = -1
    try { $valeur = [int]$s.Secteur } catch { }
    # Contrôle de la sauvegarde avant de la transmettre à powercfg (GUID et valeur 0 à 3 uniquement)
    if (($schema -notmatch '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') -or ($valeur -lt 0) -or ($valeur -gt 3)) {
        Write-Journal ('Carte Wi-Fi : sauvegarde illisible, rien n''a été modifié : ' + $script:WifiFichierAlimentation)
        if (-not $SansConfirmation) { Show-Message 'Sauvegarde illisible : rien n''a été modifié (voir le journal).' -Avertissement }
        return
    }
    if (-not $SansConfirmation) {
        if (-not (Confirm-Action ('Rétablir la valeur d''origine de la carte Wi-Fi sur secteur ({0}) ?' -f (Get-WifiNomEconomie $valeur)))) { return }
    }
    $sortie = & powercfg.exe /setacvalueindex $schema $script:WifiGuidSousGroupe $script:WifiGuidEconomie $valeur 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Journal ('Carte Wi-Fi : rétablissement impossible (powercfg, code {0}) : {1}. La sauvegarde est conservée.' -f $LASTEXITCODE, (($sortie | Out-String).Trim()))
        if (-not $SansConfirmation) { Show-Message 'Rétablissement impossible pour l''instant. La sauvegarde est conservée : réessayez plus tard, ou avec « Tout rétablir ». Le détail est écrit dans le journal.' -Avertissement }
        return
    }
    $sortie = & powercfg.exe /setactive SCHEME_CURRENT 2>&1
    Remove-Item -LiteralPath $script:WifiFichierAlimentation -Force -ErrorAction SilentlyContinue
    Write-Journal ('Carte Wi-Fi : valeur d''origine rétablie sur secteur ({0}).' -f (Get-WifiNomEconomie $valeur))
    Update-WifiAlimentation
}

# ---------- Test de connexion (P4-02) ----------
function Start-ResTest {
    $Sync.ResArretTest = $false
    $entree = @{ Duree = $script:ResTestDureeS; Periode = $script:ResTestPeriodeMs; Delai = $script:ResTestDelaiMaxMs; Cibles = $script:ResCiblesInternet; Seuils = $script:ResSeuils }
    $lance = [bool](Start-Tache -Nom $script:ResNomTacheTest -Entree $entree -Code '$Sync.Resultat = Measure-ResConnexion -DureeSecondes $Entree.Duree -PeriodeMs $Entree.Periode -DelaiMaxMs $Entree.Delai -CiblesInternet $Entree.Cibles -Seuils $Entree.Seuils' -ALaFin { Show-ResTest -Resultat $Sync.Resultat })
    if ($lance) {
        Set-ResVoyant -Controle $script:UI.TxtResVerdict -Texte ('Vérification en cours ({0} s) : gardez la console immobile, là où vous jouez.' -f $script:ResTestDureeS) -Niveau 3
        $script:UI.TxtResPourquoi.Text = ''
    }
}

function Stop-ResTest {
    if ($script:Tache -and ($script:Tache.Nom -eq $script:ResNomTacheTest)) {
        $Sync.ResArretTest = $true
        Write-Journal 'Test de connexion : arrêt demandé (résultat partiel affiché).'
    } else {
        Show-Message 'Aucune vérification de la connexion en cours.'
    }
}

function Show-ResTest {
    param($Resultat)
    if (-not $Resultat) { Set-ResVoyant -Controle $script:UI.TxtResVerdict -Texte 'Vérification sans résultat. Relancez-la ; si cela recommence, lancez l’’autotest (onglet Maintenance) et envoyez son rapport.' -Niveau 3; return }
    $nl = [Environment]::NewLine
    $texte = (@($Resultat.Lignes) -join $nl)
    # Résultat courant, puis les trois tests précédents de la séance (comparaison avant / après un réglage)
    $affiche = $texte
    if ($script:ResTestsPrecedents.Count -gt 0) {
        $affiche += $nl + $nl + '----- Tests précédents (comparaison avant / après) -----'
        foreach ($ancien in $script:ResTestsPrecedents) { $affiche += $nl + $nl + $ancien }
    }
    $script:UI.TxtResResultat.Text = $affiche
    $script:ResTestsPrecedents.Insert(0, $texte)
    while ($script:ResTestsPrecedents.Count -gt 3) { $script:ResTestsPrecedents.RemoveAt(3) }
    # Mêmes niveaux qu'avant (0 bon, 1 à voir, 2 à corriger), libellés en mots simples
    $libelles = @('Connexion bonne pour jouer en ligne : aucun repère dépassé.', 'Connexion moyenne : un ou plusieurs repères dépassés.', 'Connexion à corriger : des réponses se perdent, ou Internet ne répond pas.')
    $niveau = [int]$Resultat.Niveau
    if (($niveau -lt 0) -or ($niveau -gt 2)) { $niveau = 1 }
    $verdict = $libelles[$niveau]
    if ($Resultat.Interrompu) { $verdict += ' Vérification interrompue avant la fin.' }
    Set-ResVoyant -Controle $script:UI.TxtResVerdict -Texte $verdict -Niveau $niveau
    # Pourquoi : les avis de Measure-ResConnexion (champ Avis), un par ligne
    $avis = @($Resultat.Avis | Where-Object { $_ })
    if ($avis.Count -gt 0) { $script:UI.TxtResPourquoi.Text = 'Pourquoi :' + $nl + ((@($avis | ForEach-Object { '•  ' + [string]$_ })) -join $nl) }
    elseif ($niveau -eq 0) { $script:UI.TxtResPourquoi.Text = 'Temps de réponse rapides et réguliers, sans perte notable.' }
    else { $script:UI.TxtResPourquoi.Text = 'Détail dans « Pour aller plus loin » ci-dessous.' }
    try {
        New-ResDossier
        [IO.File]::AppendAllText($script:ResFichierTests, $texte + $nl + $nl, [Text.Encoding]::UTF8)
    } catch { Write-Journal ('Historique des tests non enregistré : ' + $_.Exception.Message) }
}

# ---------- Avant une session de streaming (P4-11) ----------
function Start-ResAvantSession {
    $lance = [bool](Start-Tache -Nom 'Contrôle du trafic de fond' -Entree @{ Duree = $script:ResDureeTraficS } -Code '$Sync.Resultat = Get-ResTraficFond -DureeSecondes $Entree.Duree' -ALaFin { Show-ResAvantSession -Resultat $Sync.Resultat })
    if ($lance) { Set-ResVoyant -Controle $script:UI.TxtResAvantVerdict -Texte 'Vérification en cours (quelques secondes)...' -Niveau 3 }
}

# Jeux détectés par le module Jeux dont une mise à jour est en attente (clé MajEnAttente, si elle existe)
function Get-ResJeuxMajEnAttente {
    $noms = @()
    foreach ($j in @($script:JeuxDetectes)) {
        if ($null -eq $j) { continue }
        $maj = $null
        try { $maj = $j.MajEnAttente } catch { }
        if ($maj -eq $true) { $noms += ('{0} ({1})' -f $j.Nom, $j.Plateforme) }
    }
    return $noms
}

function Show-ResAvantSession {
    param($Resultat)
    if (-not $Resultat) { Set-ResVoyant -Controle $script:UI.TxtResAvantVerdict -Texte 'Vérification sans résultat. Relancez-la ; si cela recommence, lancez l’’autotest (onglet Maintenance) et envoyez son rapport.' -Niveau 3; return }
    $nl = [Environment]::NewLine
    $niveau = 0
    $l = New-Object System.Collections.ArrayList
    [void]$l.Add(('Contrôle du {0:dd/MM/yyyy HH:mm} (lecture seule : rien n''a été arrêté)' -f (Get-Date)))
    [void]$l.Add('')
    # 1. Windows Update et Microsoft Store
    if ($null -eq $Resultat.Do) { [void]$l.Add('Windows Update et Microsoft Store (optimisation de la distribution) : non lus (' + $Resultat.DoErreur + ').') }
    elseif ($Resultat.Do -gt 0) { $niveau = 1; [void]$l.Add('À voir - Windows Update ou Microsoft Store : ' + $Resultat.DoDetail + '. Mettez Windows Update en pause (bouton « Windows Update ») ; dans l''application Xbox ou le Store, suspendez les téléchargements.') }
    else { [void]$l.Add('Windows Update et Microsoft Store : aucun téléchargement en cours (statut à valider sur la console).') }
    # 2. BITS
    if ($null -eq $Resultat.Bits) { [void]$l.Add('Transferts en arrière-plan (BITS) : non lus (' + $Resultat.BitsErreur + ').') }
    elseif ($Resultat.Bits -gt 0) { $niveau = 1; [void]$l.Add(('À voir - transferts en arrière-plan (BITS) en cours : {0} ({1}).' -f $Resultat.Bits, $Resultat.BitsDetail)) }
    else { [void]$l.Add('Transferts en arrière-plan (BITS) : aucun en cours.') }
    # 3. Mises à jour de jeux en attente (module Jeux)
    $majs = @(Get-ResJeuxMajEnAttente)
    if (@($script:JeuxDetectes).Count -eq 0) { [void]$l.Add('Mises à jour de jeux : jeux non encore détectés (onglet Jeux) : non vérifiées.') }
    elseif ($majs.Count -gt 0) {
        $niveau = 1
        $liste = (@($majs | Select-Object -First 8) -join ', ')
        if ($majs.Count -gt 8) { $liste += ', ...' }
        [void]$l.Add(('À voir - {0} jeu(x) avec une mise à jour en attente : {1}. Si Steam est ouvert, il peut la télécharger pendant la session : mettez ses téléchargements en pause (bouton « Téléchargements Steam »).' -f $majs.Count, $liste))
    } else { [void]$l.Add('Mises à jour de jeux : aucune en attente parmi les jeux détectés.') }
    # 4. Trafic reçu
    if ($null -eq $Resultat.Mbps) { [void]$l.Add('Trafic reçu : non mesuré (' + $Resultat.TraficErreur + ').') }
    elseif ($Resultat.Mbps -ge $script:ResSeuilTraficMbps) { $niveau = 1; [void]$l.Add(('À voir - {0:N1} Mbit/s reçus en moyenne pendant {1} s alors qu''aucun flux n''est lancé : un téléchargement est probablement actif (repère indicatif : {2} Mbit/s).' -f $Resultat.Mbps, $Resultat.DureeS, $script:ResSeuilTraficMbps)) }
    else { [void]$l.Add(('Trafic reçu : {0:N1} Mbit/s en moyenne pendant {1} s : trafic de fond faible.' -f $Resultat.Mbps, $Resultat.DureeS)) }
    # 5. Lanceurs ouverts
    if (@($Resultat.Lanceurs).Count -gt 0) { [void]$l.Add('Lanceurs ouverts : ' + (@($Resultat.Lanceurs) -join ', ') + '. Un lanceur ouvert peut démarrer une mise à jour : fermez ceux dont vous n''avez pas besoin.') }
    else { [void]$l.Add('Lanceurs ouverts : aucun parmi ceux reconnus.') }
    [void]$l.Add('')
    [void]$l.Add('À faire aussi :')
    [void]$l.Add('- Application Xbox : ses téléchargements de jeux passent en principe par l''optimisation de la distribution (ligne 1, à valider) ; vérifiez sa file de téléchargements.')
    [void]$l.Add('- Console Xbox : suspendez ses téléchargements (une option Insider permet de les poursuivre pendant un flux).')
    [void]$l.Add('- Puis « Préparer une partie » et « Vérifier ma connexion » (sous-onglet Ma connexion).')
    $script:UI.TxtResAvantSession.Text = ($l -join $nl)
    if ($niveau -eq 0) { Set-ResVoyant -Controle $script:UI.TxtResAvantVerdict -Texte 'Bon : aucun téléchargement notable en cours.' -Niveau 0 }
    else { Set-ResVoyant -Controle $script:UI.TxtResAvantVerdict -Texte 'À voir : un téléchargement peut gêner le jeu en ligne. Détail et conseils ci-dessous.' -Niveau 1 }
    Write-Journal ('Avant une session de streaming : ' + $script:UI.TxtResAvantVerdict.Text)
}

function Open-ResTelechargementsSteam {
    if (-not (Test-Path -LiteralPath 'Registry::HKEY_CLASSES_ROOT\steam')) { Show-Message 'Steam ne semble pas installé sur ce PC.'; return }
    Open-ResLien -Adresse 'steam://open/downloads'
}

# ---------- Jeu en nuage et lecture à distance (P4-08, P4-09, P4-10) ----------
function Initialize-NuageTiers {
    $items = foreach ($t in $script:NuageTiers) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $t.Nom
        $item.Description = $t.Forme
        $item.Etat = $t.Maintenance
        $item.Info = $t.Apport
        $item.Source = $t.Risques
        $item.Avis = $t.Avis
        $item.Chemin = [string]$script:ResLiens[$t.Lien]
        $item
    }
    $script:UI.GrilleNuageTiers.ItemsSource = @($items)
}

# Ouvre l'application Xbox pour PC par son identifiant de paquet (aucune élévation : application empaquetée)
function Start-NuageAppXbox {
    $paquet = $null
    try { $paquet = @(Get-AppxPackage -Name $script:NuagePaquetXbox -ErrorAction Stop) | Select-Object -First 1 } catch { }
    if (-not $paquet) { try { $paquet = @(Get-AppxPackage -AllUsers -Name $script:NuagePaquetXbox -ErrorAction Stop) | Select-Object -First 1 } catch { } }
    if (-not $paquet) { Show-Message 'Application Xbox introuvable : ouvrez-la depuis le menu Démarrer, ou installez-la depuis le Microsoft Store.'; return }
    $id = 'App'
    try {
        $manifeste = Get-AppxPackageManifest -Package $paquet.PackageFullName -ErrorAction Stop
        $app = @($manifeste.Package.Applications.Application) | Select-Object -First 1
        if ($app -and $app.Id) { $id = [string]$app.Id }
    } catch { }
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('shell:AppsFolder\{0}!{1}' -f $paquet.PackageFamilyName, $id)
    Write-Journal ('Application Xbox ouverte ({0}!{1}).' -f $paquet.PackageFamilyName, $id)
}

# Empreinte SHA-256 d'un fichier téléchargé, à comparer à celle publiée par le projet (lecture seule)
function Get-NuageEmpreinte {
    $dialogue = New-Object Microsoft.Win32.OpenFileDialog
    $dialogue.Title = 'Fichier téléchargé à vérifier'
    $dialogue.Filter = 'Installeurs et archives (*.exe;*.msi;*.msix;*.zip)|*.exe;*.msi;*.msix;*.zip|Tous les fichiers (*.*)|*.*'
    if (-not $dialogue.ShowDialog($script:Fenetre)) { return }
    $h = Get-FileHash -LiteralPath $dialogue.FileName -Algorithm SHA256 -ErrorAction Stop
    Write-Journal ('Empreinte SHA-256 de {0} : {1}' -f $dialogue.FileName, $h.Hash)
    try { Set-PressePapiers $h.Hash } catch { }
    Show-Message ("Empreinte SHA-256 de :`n{0}`n`n{1}`n`n(copiée dans le presse-papiers et notée dans le journal)`n`nComparez-la à celle publiée sur la page des versions du projet. Si elles diffèrent, n'installez pas le fichier." -f $dialogue.FileName, $h.Hash)
}
