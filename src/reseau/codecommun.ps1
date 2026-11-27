# ---------- Module Réseau : fonctions communes (interface et tâches de fond ; aucun accès à l'interface ici) ----------

# Texte d'un code Win32 rendu par l'API Wi-Fi
function Get-WifiTexteCode {
    param([int]$Code)
    switch ($Code) {
        0       { return 'réussi' }
        5       { return 'accès refusé' }
        50      { return 'non pris en charge' }
        87      { return 'non reconnu par cette version de Windows ou du pilote' }
        1062    { return 'service de configuration automatique WLAN arrêté' }
        5023    { return 'Wi-Fi non connecté' }
        -1      { return 'erreur inattendue' }
        -2      { return 'lecture native indisponible (compilation)' }
        -3      { return 'réponse de taille inattendue' }
        default { return ('code {0}' -f $Code) }
    }
}

# Norme Wi-Fi d'après DOT11_PHY_TYPE (valeurs vérifiées sur Microsoft Learn, 26/11/2026)
function Get-WifiNorme {
    param([int]$Phy)
    switch ($Phy) {
        4       { return '802.11a' }
        5       { return '802.11b' }
        6       { return '802.11g' }
        7       { return 'Wi-Fi 4 (802.11n)' }
        8       { return 'Wi-Fi 5 (802.11ac)' }
        9       { return '802.11ad' }
        10      { return 'Wi-Fi 6 ou 6E (802.11ax)' }
        11      { return 'Wi-Fi 7 (802.11be)' }
        default { return '' }
    }
}

# Bande déduite de la fréquence centrale (prioritaire) ou, à défaut, du canal et de la norme [déduction].
# Les numéros de canaux 6 GHz recouvrent ceux du 2,4 et du 5 GHz : le canal seul peut rester ambigu.
function Get-WifiBande {
    param([long]$FrequenceBrute = -1, [long]$Canal = -1, [int]$Phy = -1)
    $r = @{ Bande = ''; FrequenceMhz = -1; Source = ''; Note = '' }
    if ($FrequenceBrute -gt 0) {
        $f = [double]$FrequenceBrute
        # Le nom du champ indique des MHz, le texte de la documentation des kHz : les deux unités sont acceptées
        if ($f -gt 100000) { $f = $f / 1000 }
        $r.FrequenceMhz = [int][Math]::Round($f)
        if (($f -ge 2400) -and ($f -le 2500)) { $r.Bande = '2,4' }
        elseif (($f -ge 5150) -and ($f -le 5895)) { $r.Bande = '5' }
        elseif (($f -ge 5925) -and ($f -le 7125)) { $r.Bande = '6' }
        if ($r.Bande) { $r.Source = 'fréquence'; return $r }
    }
    if ($Canal -le 0) { return $r }
    $c = [int]$Canal
    # Normes antérieures au 802.11ax : jamais en 6 GHz ; 802.11b et g : uniquement en 2,4 GHz
    $avantAx = (($Phy -ge 1) -and ($Phy -le 9))
    $r.Source = 'canal'
    if ($c -le 14) {
        if ((($c % 4) -ne 1) -or $avantAx) { $r.Bande = '2,4' }
        else { $r.Note = ('canal {0} : 2,4 ou 6 GHz' -f $c) }
    } elseif ((($c % 2) -eq 0) -and ($c -ge 32) -and ($c -le 177)) {
        $r.Bande = '5'
    } elseif ((($c % 4) -eq 1) -and ($c -ge 149) -and ($c -le 177)) {
        if ($avantAx) { $r.Bande = '5' } else { $r.Note = ('canal {0} : 5 ou 6 GHz' -f $c) }
    } elseif ((($c % 4) -eq 1) -and ($c -le 233)) {
        $r.Bande = '6'
    } else {
        $r.Note = ('canal {0} non reconnu' -f $c)
    }
    return $r
}

# Copie les champs publics d'un objet C# dans une table de hachage (données simples pour $Sync)
function ConvertTo-WifiTable {
    param($Objet)
    $t = @{}
    if ($null -eq $Objet) { return $t }
    foreach ($champ in $Objet.GetType().GetFields()) { $t[$champ.Name] = $champ.GetValue($Objet) }
    return $t
}

# Carte réseau connectée : état numérique MediaConnectState (1 = connectée), sinon propriété Status
function Test-ResAdaptateurConnecte {
    param($Adaptateur)
    $etat = $null
    try { $etat = $Adaptateur.MediaConnectState } catch { }
    if ($null -ne $etat) {
        try { return ([int]$etat -eq 1) } catch { }
    }
    return ([string]$Adaptateur.Status -eq 'Up')
}

# Type de support physique (NdisPhysicalMedium : 9 = Wi-Fi natif 802.11, 14 = Ethernet 802.3 ; Microsoft Learn)
function Get-ResSupport {
    param($Adaptateur)
    try { return [int]$Adaptateur.NdisPhysicalMedium } catch { }
    $texte = [string]$Adaptateur.PhysicalMediaType
    if ($texte -match '802\.11') { return 9 }
    if ($texte -match '802\.3') { return 14 }
    return -1
}

# Route IPv4 par défaut (métrique la plus basse) : passerelle (box) et interface utilisée
function Get-ResRouteParDefaut {
    $res = @{ Passerelle = ''; Interface = ''; Index = -1 }
    try {
        $routes = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop | Where-Object { $_.NextHop -and ([string]$_.NextHop -ne '0.0.0.0') })
        $meilleure = $routes | Sort-Object -Property @{ Expression = {
            $mi = $_.InterfaceMetric
            if ($null -eq $mi) { $mi = $_.ifMetric }
            [int]$_.RouteMetric + [int]$mi
        } } | Select-Object -First 1
        if ($meilleure) {
            $res.Passerelle = [string]$meilleure.NextHop
            $res.Interface = [string]$meilleure.InterfaceAlias
            $res.Index = [int]$meilleure.InterfaceIndex
        }
    } catch { }
    if (-not $res.Passerelle) {
        # Repli .NET (indépendant du module NetTCPIP)
        try {
            foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
                if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
                foreach ($gw in $ni.GetIPProperties().GatewayAddresses) {
                    $adresse = $gw.Address
                    if (($adresse.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) -and ([string]$adresse -ne '0.0.0.0')) {
                        $res.Passerelle = [string]$adresse
                        $res.Interface = [string]$ni.Name
                        return $res
                    }
                }
            }
        } catch { }
    }
    return $res
}

# Mode d'économie d'énergie de la carte Wi-Fi dans le plan actif : API powrprof (valeurs numériques) ; repli :
# powercfg /query, dont on ne lit que les deux valeurs hexadécimales « 0x… » (secteur puis batterie), jamais les libellés.
function Get-WifiAlimentationValeurs {
    param([string]$SousGroupe, [string]$Reglage)
    $res = @{ Code = -1; Schema = ''; Secteur = -1; Batterie = -1; Source = ''; Message = '' }
    $type = 'OptimiseurPC.WifiAlimentation' -as [type]
    if ($type) {
        try {
            $v = $type::Lire($SousGroupe, $Reglage)
            $res.Code = [int]$v.Code; $res.Schema = [string]$v.Schema; $res.Secteur = [long]$v.Secteur
            $res.Batterie = [long]$v.Batterie; $res.Message = [string]$v.Message; $res.Source = 'API'
            if ($res.Code -eq 0) { return $res }
        } catch { $res.Message = $_.Exception.Message }
    }
    try {
        $sortie = @(& powercfg.exe /query SCHEME_CURRENT $SousGroupe $Reglage 2>&1)
        if ($LASTEXITCODE -eq 0) {
            $valeurs = @([regex]::Matches(($sortie -join "`n"), '0x([0-9a-fA-F]{8})') | ForEach-Object { [Convert]::ToInt64($_.Groups[1].Value, 16) })
            if ($valeurs.Count -ge 2) {
                $res.Secteur = $valeurs[0]; $res.Batterie = $valeurs[1]; $res.Code = 0; $res.Source = 'powercfg'
                $m = [regex]::Match(($sortie -join "`n"), '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
                if ((-not $res.Schema) -and $m.Success) { $res.Schema = $m.Value }
            }
        }
    } catch { }
    return $res
}

# Lecture complète, en lecture seule : API Wi-Fi native, cartes physiques, pilotes MediaTek, propriétés avancées
# de la carte Wi-Fi, route par défaut, service de géolocalisation. Aucune écriture.
function Get-WifiEtat {
    $r = @{ Date = (Get-Date).ToString('dd/MM/yyyy HH:mm'); ApiCode = -2; ApiMessage = ''; Interfaces = @(); Adaptateurs = @()
            Pilotes = @(); ErreurPilotes = ''; ErreurAdaptateurs = ''; Proprietes = @(); NomWifi = ''; ErreurProprietes = ''
            Route = $null; Geolocalisation = '' }
    # 1. API Wi-Fi native (wlanapi.dll)
    $type = 'OptimiseurPC.WifiNatif' -as [type]
    if ($type) {
        try {
            $l = $type::Lire()
            $r.ApiCode = [int]$l.Code
            $r.ApiMessage = [string]$l.Message
            $r.Interfaces = @(foreach ($w in $l.Interfaces) { ConvertTo-WifiTable $w })
        } catch { $r.ApiCode = -1; $r.ApiMessage = $_.Exception.Message }
    }
    # 2. Cartes réseau physiques (module NetAdapter)
    try {
        foreach ($a in @(Get-NetAdapter -Physical -ErrorAction Stop)) {
            $r.Adaptateurs += @{
                Nom = [string]$a.Name; Description = [string]$a.InterfaceDescription
                Guid = ([string]$a.InterfaceGuid).Trim('{', '}').ToLowerInvariant()
                Support = (Get-ResSupport $a); Connecte = (Test-ResAdaptateurConnecte $a)
                Reception = [double]$a.ReceiveLinkSpeed; Emission = [double]$a.TransmitLinkSpeed
                Pilote = [string]$a.DriverVersionString; DatePilote = [string]$a.DriverDate; Fournisseur = [string]$a.DriverProvider
                Index = [int]$a.InterfaceIndex; CaseEconomie = ''
            }
        }
    } catch { $r.ErreurAdaptateurs = $_.Exception.Message }
    # Carte Wi-Fi : celle dont le GUID correspond à l'interface connectée de l'API, sinon la première carte 802.11
    $wifi = $null
    $connectee = @($r.Interfaces | Where-Object { $_.EtatInterface -eq 1 }) | Select-Object -First 1
    if ($connectee) { $wifi = @($r.Adaptateurs | Where-Object { $_.Guid -eq ([string]$connectee.Guid).ToLowerInvariant() }) | Select-Object -First 1 }
    if (-not $wifi) { $wifi = @($r.Adaptateurs | Where-Object { $_.Support -eq 9 }) | Select-Object -First 1 }
    if ($wifi) {
        $r.NomWifi = $wifi.Nom
        # Case « Autoriser l'ordinateur à éteindre ce périphérique » : lecture seule
        try { $wifi.CaseEconomie = [string](Get-NetAdapterPowerManagement -Name $wifi.Nom -ErrorAction Stop).AllowComputerToTurnOffDevice } catch { }
        # Propriétés avancées : mot-clé de registre et valeurs brutes (indépendants de la langue)
        try {
            $r.Proprietes = @(Get-NetAdapterAdvancedProperty -Name $wifi.Nom -ErrorAction Stop | ForEach-Object {
                @{ Nom = [string]$_.DisplayName; Valeur = [string]$_.DisplayValue; MotCle = [string]$_.RegistryKeyword
                   ValeurRegistre = @($_.RegistryValue | ForEach-Object { [string]$_ })
                   Affichages = @($_.ValidDisplayValues | ForEach-Object { [string]$_ })
                   ValeursRegistre = @($_.ValidRegistryValues | ForEach-Object { [string]$_ }) }
            })
        } catch { $r.ErreurProprietes = $_.Exception.Message }
    }
    # 3. Pilotes MediaTek (Wi-Fi et Bluetooth) : version et date
    try {
        $r.Pilotes = @(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass='NET' OR DeviceClass='BLUETOOTH'" -ErrorAction Stop |
            Where-Object { ([string]$_.Manufacturer + ' ' + [string]$_.DeviceName + ' ' + [string]$_.DriverProviderName) -match '(?i)MediaTek|MT79' } |
            ForEach-Object {
                $date = ''
                try { $date = ([datetime]$_.DriverDate).ToString('dd/MM/yyyy') } catch { }
                @{ Nom = [string]$_.DeviceName; Classe = [string]$_.DeviceClass; Version = [string]$_.DriverVersion; Date = $date }
            })
    } catch { $r.ErreurPilotes = $_.Exception.Message }
    # 4. Route par défaut (Ethernet ou Wi-Fi)
    $r.Route = Get-ResRouteParDefaut
    # 5. Service de géolocalisation (sa désactivation pourrait empêcher la lecture du Wi-Fi : non documenté)
    try { $r.Geolocalisation = [string](Get-Service -Name 'lfsvc' -ErrorAction Stop).StartType } catch { }
    return $r
}

# Écrit la bande préférée de la carte Wi-Fi (mot-clé de registre) après sauvegarde de la valeur d'origine.
# La première valeur d'origine est conservée : un second réglage n'écrase pas la sauvegarde.
function Set-WifiBandePreferee {
    param([string]$Nom, [string]$MotCle, [string]$Valeur, [string]$Fichier)
    $p = Get-NetAdapterAdvancedProperty -Name $Nom -RegistryKeyword $MotCle -ErrorAction Stop
    if (-not (Test-Path -LiteralPath $Fichier)) {
        $dossier = Split-Path -Path $Fichier -Parent
        if (-not (Test-Path -LiteralPath $dossier)) { New-Item -ItemType Directory -Path $dossier -Force | Out-Null }
        $sauvegarde = @{ Adaptateur = $Nom; Description = [string]$p.InterfaceDescription; MotCle = $MotCle; Libelle = [string]$p.DisplayName
                         Valeur = @($p.RegistryValue | ForEach-Object { [string]$_ }); Affichage = [string]$p.DisplayValue; Date = (Get-Date).ToString('s') }
        [IO.File]::WriteAllText($Fichier, ($sauvegarde | ConvertTo-Json -Depth 6), [Text.Encoding]::UTF8)
        Write-Log ('Bande préférée : valeur d''origine sauvegardée ({0} = {1}) dans {2}' -f $MotCle, [string]$p.DisplayValue, $Fichier)
    }
    Set-NetAdapterAdvancedProperty -Name $Nom -RegistryKeyword $MotCle -RegistryValue $Valeur -ErrorAction Stop
    $apres = Get-NetAdapterAdvancedProperty -Name $Nom -RegistryKeyword $MotCle -ErrorAction SilentlyContinue
    Write-Log ('Bande préférée réglée : {0} = {1} (carte « {2} », redémarrée par Windows : coupure de quelques secondes).' -f $MotCle, [string]$apres.DisplayValue, $Nom)
}

# Rétablit la bande préférée sauvegardée puis supprime la sauvegarde
function Restore-WifiBandePreferee {
    param([string]$Fichier)
    if (-not (Test-Path -LiteralPath $Fichier)) { Write-Log 'Bande préférée : aucune sauvegarde à rétablir.'; return }
    $s = $null
    foreach ($o in (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8 | ConvertFrom-Json)) { $s = $o }
    if ((-not $s) -or (-not $s.MotCle) -or (-not $s.Adaptateur)) { throw "Sauvegarde de la bande préférée illisible : $Fichier" }
    $valeur = @($s.Valeur | ForEach-Object { [string]$_ })
    $nom = [string]$s.Adaptateur
    # La carte a pu être renommée : on la retrouve par sa description
    if (-not (Get-NetAdapter -Name $nom -ErrorAction SilentlyContinue)) {
        $a = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { [string]$_.InterfaceDescription -eq [string]$s.Description }) | Select-Object -First 1
        if ($a) { $nom = [string]$a.Name }
    }
    Set-NetAdapterAdvancedProperty -Name $nom -RegistryKeyword ([string]$s.MotCle) -RegistryValue $valeur -ErrorAction Stop
    Remove-Item -LiteralPath $Fichier -Force -ErrorAction SilentlyContinue
    Write-Log ('Bande préférée : valeur d''origine rétablie ({0} = {1}, carte « {2} »).' -f [string]$s.MotCle, [string]$s.Affichage, $nom)
}

# Une requête d'écho : temps aller-retour en ms, ou -1 si pas de réponse (statut numérique, pas de texte traduit)
function Send-ResEcho {
    param($Ping, [string]$Cible, [int]$DelaiMs)
    try {
        $rep = $Ping.Send($Cible, $DelaiMs)
        if ($rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { return [double]$rep.RoundtripTime }
    } catch { }
    return -1
}

# Centile par la méthode du rang le plus proche, sur un tableau déjà trié
function Get-ResCentile {
    param([double[]]$Tri, [double]$P)
    if ($Tri.Count -eq 0) { return $null }
    $rang = [int][Math]::Ceiling($P / 100 * $Tri.Count) - 1
    if ($rang -lt 0) { $rang = 0 }
    if ($rang -ge $Tri.Count) { $rang = $Tri.Count - 1 }
    return $Tri[$rang]
}

# Statistiques d'une série de mesures (-1 = perte) : pertes, médiane, 95e centile, maximum, gigue, pics et périodicité
function Get-ResStatistiques {
    param([object[]]$Mesures, [object[]]$Instants, [double]$EcartPicMs = 20)
    $s = @{ Envoyes = 0; Recus = 0; PertesPct = 0.0; Mediane = $null; P95 = $null; Max = $null; Moyenne = $null; Gigue = $null; SeuilPic = $null; Pics = 0; Periode = $null }
    $s.Envoyes = @($Mesures).Count
    $ok = @($Mesures | Where-Object { $_ -ge 0 } | ForEach-Object { [double]$_ })
    $s.Recus = $ok.Count
    if ($s.Envoyes -gt 0) { $s.PertesPct = 100.0 * ($s.Envoyes - $s.Recus) / $s.Envoyes }
    if ($ok.Count -eq 0) { return $s }
    $tri = [double[]]@($ok | Sort-Object)
    $s.Mediane = Get-ResCentile -Tri $tri -P 50
    $s.P95 = Get-ResCentile -Tri $tri -P 95
    $s.Max = $tri[$tri.Count - 1]
    $s.Moyenne = ($ok | Measure-Object -Average).Average
    # Gigue : moyenne des écarts absolus entre deux réponses successives [déduction]
    $somme = 0.0; $n = 0; $precedent = $null
    foreach ($m in $Mesures) {
        if ($m -lt 0) { continue }
        if ($null -ne $precedent) { $somme += [Math]::Abs([double]$m - $precedent); $n++ }
        $precedent = [double]$m
    }
    if ($n -gt 0) { $s.Gigue = $somme / $n }
    # Pics : réponses au-delà de la médiane + écart ; ceux à moins d'une seconde d'intervalle forment un seul épisode
    $s.SeuilPic = $s.Mediane + $EcartPicMs
    $episodes = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt @($Mesures).Count; $i++) {
        if ([double]$Mesures[$i] -ge $s.SeuilPic) {
            $s.Pics++
            $t = [double]$Instants[$i]
            if (($episodes.Count -eq 0) -or (($t - [double]$episodes[$episodes.Count - 1]) -gt 1.0)) { [void]$episodes.Add($t) }
        }
    }
    # Pics réguliers (au moins 4 épisodes à intervalles proches) : piste d'un balayage Wi-Fi en arrière-plan [déduction]
    if ($episodes.Count -ge 4) {
        $ecarts = New-Object System.Collections.ArrayList
        for ($k = 1; $k -lt $episodes.Count; $k++) { [void]$ecarts.Add([double]$episodes[$k] - [double]$episodes[$k - 1]) }
        $moy = ($ecarts | Measure-Object -Average).Average
        $variance = 0.0
        foreach ($e in $ecarts) { $variance += ($e - $moy) * ($e - $moy) }
        $ecartType = [Math]::Sqrt($variance / $ecarts.Count)
        if (($moy -ge 2) -and ($moy -le 120) -and (($ecartType / $moy) -le 0.25)) { $s.Periode = $moy }
    }
    return $s
}

# Ligne de résultat lisible pour une cible
function Format-ResStats {
    param([string]$Nom, [hashtable]$S)
    if ($S.Envoyes -eq 0) { return ('{0} : non mesuré.' -f $Nom) }
    if ($S.Recus -eq 0) { return ('{0} : aucune réponse sur {1} requêtes (l''écho est peut-être bloqué par l''équipement).' -f $Nom, $S.Envoyes) }
    $modele = '{0} : {1} requêtes, pertes {2:N1} % ; latence médiane {3:N0} ms, 95e centile {4:N0} ms, maximum {5:N0} ms ; gigue {6:N1} ms ; pics (au-delà de {7:N0} ms) : {8}'
    return ($modele -f $Nom, $S.Envoyes, $S.PertesPct, $S.Mediane, $S.P95, $S.Max, $S.Gigue, $S.SeuilPic, $S.Pics)
}

# Test de connexion : latence, gigue et pertes vers la box (passerelle) et vers un hôte Internet, en alternance.
# Arrêt propre possible par $Sync.ResArretTest ; l'objet Ping est libéré dans tous les cas (bloc finally).
function Measure-ResConnexion {
    param([int]$DureeSecondes = 60, [int]$PeriodeMs = 200, [int]$DelaiMaxMs = 1000, [string[]]$CiblesInternet = @('1.1.1.1'), [hashtable]$Seuils)
    if (-not $Seuils) { $Seuils = @{ PasserelleMedianeMs = 5; PasserellePicMs = 20; InternetPertesPct = 1; InternetGigueMs = 5; EcartPicMs = 20 } }
    $res = @{ Date = (Get-Date).ToString('dd/MM/yyyy HH:mm'); Passerelle = ''; Interface = ''; Cible = ''; Interrompu = $false
              StatsPasserelle = $null; StatsInternet = $null; Niveau = 0; Lignes = @(); Avis = @(); Resume = '' }
    $route = Get-ResRouteParDefaut
    $res.Passerelle = $route.Passerelle
    $res.Interface = $route.Interface
    $ping = New-Object System.Net.NetworkInformation.Ping
    $mesP = New-Object System.Collections.ArrayList; $tP = New-Object System.Collections.ArrayList
    $mesI = New-Object System.Collections.ArrayList; $tI = New-Object System.Collections.ArrayList
    try {
        # Cible Internet : la première adresse de la liste qui répond
        foreach ($c in $CiblesInternet) {
            $repond = $false
            for ($essai = 0; $essai -lt 3; $essai++) { if ((Send-ResEcho -Ping $ping -Cible $c -DelaiMs $DelaiMaxMs) -ge 0) { $repond = $true; break } }
            if ($repond) { $res.Cible = $c; break }
        }
        if ((-not $res.Passerelle) -and (-not $res.Cible)) { Write-Log 'Test de connexion : ni passerelle ni hôte Internet joignable.' }
        Write-Log ('Test de connexion : passerelle {0}, hôte Internet {1}, {2} s.' -f $(if ($res.Passerelle) { $res.Passerelle } else { 'introuvable' }), $(if ($res.Cible) { $res.Cible } else { 'sans réponse' }), $DureeSecondes)
        $chrono = [Diagnostics.Stopwatch]::StartNew()
        $finMs = [double]$DureeSecondes * 1000
        $prochainPoint = 10000
        while ($chrono.ElapsedMilliseconds -lt $finMs) {
            if ($Sync.ResArretTest) { $res.Interrompu = $true; break }
            $debut = $chrono.ElapsedMilliseconds
            if ($res.Passerelle) {
                [void]$mesP.Add((Send-ResEcho -Ping $ping -Cible $res.Passerelle -DelaiMs $DelaiMaxMs)); [void]$tP.Add($debut / 1000.0)
            }
            if ($res.Cible) {
                $t2 = $chrono.ElapsedMilliseconds
                [void]$mesI.Add((Send-ResEcho -Ping $ping -Cible $res.Cible -DelaiMs $DelaiMaxMs)); [void]$tI.Add($t2 / 1000.0)
            }
            if ((-not $res.Passerelle) -and (-not $res.Cible)) { break }
            if ($chrono.ElapsedMilliseconds -ge $prochainPoint) {
                Write-Log ('Test de connexion : {0} s sur {1}...' -f [int]($chrono.ElapsedMilliseconds / 1000), $DureeSecondes)
                $prochainPoint += 10000
            }
            $reste = $PeriodeMs - ($chrono.ElapsedMilliseconds - $debut)
            if ($reste -gt 0) { Start-Sleep -Milliseconds ([int]$reste) }
        }
    } finally {
        $ping.Dispose()
    }
    $ecart = 20.0
    if ($Seuils -and $Seuils.EcartPicMs) { $ecart = [double]$Seuils.EcartPicMs }
    $sp = Get-ResStatistiques -Mesures $mesP.ToArray() -Instants $tP.ToArray() -EcartPicMs $ecart
    $si = Get-ResStatistiques -Mesures $mesI.ToArray() -Instants $tI.ToArray() -EcartPicMs $ecart
    $res.StatsPasserelle = $sp
    $res.StatsInternet = $si
    # Interprétation avec les seuils indicatifs (0 = bon, 1 = à voir, 2 = à corriger)
    $niveau = 0
    $avis = New-Object System.Collections.ArrayList
    if ($sp.Recus -gt 0) {
        # Avis en mots simples (Refonte 1.6) ; seuils et niveaux inchangés
        if ($sp.PertesPct -gt 1) { $niveau = 2; [void]$avis.Add(('Box : {0:N1} % de réponses perdues. Le Wi-Fi est instable (distance, obstacles, 2,4 GHz, interférences).' -f $sp.PertesPct)) }
        elseif ($sp.PertesPct -gt 0) { if ($niveau -lt 1) { $niveau = 1 }; [void]$avis.Add(('Box : {0:N1} % de réponses perdues (le repère est zéro perte en Wi-Fi).' -f $sp.PertesPct)) }
        if ($sp.Mediane -ge $Seuils.PasserelleMedianeMs) { if ($niveau -lt 1) { $niveau = 1 }; [void]$avis.Add(('Box : temps de réponse habituel (médiane) de {0:N0} ms ; repère : moins de {1} ms en Wi-Fi.' -f $sp.Mediane, $Seuils.PasserelleMedianeMs)) }
        if ($sp.P95 -ge $Seuils.PasserellePicMs) { if ($niveau -lt 1) { $niveau = 1 }; [void]$avis.Add(('Box : pics de lenteur fréquents (95e centile : {0:N0} ms) ; repère : pics rares, sous {1} ms.' -f $sp.P95, $Seuils.PasserellePicMs)) }
    } elseif ($res.Passerelle) {
        if ($niveau -lt 1) { $niveau = 1 }
        [void]$avis.Add('Box : aucune réponse. Certaines box ne répondent pas à ce test, ou lentement quand elles sont chargées : jugez plutôt la ligne Internet.')
    }
    if ($si.Recus -gt 0) {
        if ($si.PertesPct -ge $Seuils.InternetPertesPct) { $niveau = 2; [void]$avis.Add(('Internet : {0:N1} % de réponses perdues ; repère : moins de {1} %.' -f $si.PertesPct, $Seuils.InternetPertesPct)) }
        if ($si.Gigue -ge $Seuils.InternetGigueMs) { if ($niveau -lt 1) { $niveau = 1 }; [void]$avis.Add(('Internet : temps de réponse irrégulier (gigue de {0:N1} ms) ; repère : moins de {1} ms.' -f $si.Gigue, $Seuils.InternetGigueMs)) }
    } else {
        $niveau = 2
        [void]$avis.Add('Internet : aucune réponse des adresses essayées. Vérifiez la connexion à Internet (ou un pare-feu qui bloque ce test).')
    }
    foreach ($st in @($sp, $si)) {
        if ($st.Periode) {
            if ($niveau -lt 1) { $niveau = 1 }
            [void]$avis.Add(('Pics réguliers, environ toutes les {0:N0} s : piste possible d''un balayage Wi-Fi en arrière-plan [déduction]. Essayez le mode flux (sous-onglet Optimiser le Wi-Fi, réglages experts), puis vérifiez de nouveau.' -f $st.Periode))
            break
        }
    }
    $res.Niveau = $niveau
    $res.Avis = @($avis.ToArray())
    $lignes = New-Object System.Collections.ArrayList
    $entete = 'Test de connexion du {0} ({1} s, une requête par cible toutes les {2} ms)' -f $res.Date, $DureeSecondes, $PeriodeMs
    if ($res.Interrompu) { $entete += ' : interrompu avant la fin' }
    [void]$lignes.Add($entete)
    if ($res.Interface) { [void]$lignes.Add(('Liaison utilisée (route par défaut) : « {0} »' -f $res.Interface)) }
    [void]$lignes.Add((Format-ResStats -Nom ('Box (passerelle {0})' -f $res.Passerelle) -S $sp))
    [void]$lignes.Add((Format-ResStats -Nom ('Internet ({0})' -f $res.Cible) -S $si))
    [void]$lignes.Add('')
    if ($avis.Count -eq 0) { [void]$lignes.Add('Interprétation : aucun seuil dépassé. Connexion adaptée au jeu en nuage et à la lecture à distance, côté latence, gigue et pertes.') }
    else { [void]$lignes.Add('Interprétation :'); foreach ($a in $avis) { [void]$lignes.Add('- ' + $a) } }
    [void]$lignes.Add('Seuils indicatifs du rapport de recherche [déduction] : Microsoft ne publie pas de seuil de latence, de gigue ni de pertes.')
    [void]$lignes.Add('Débit : non mesuré ici. Microsoft demande au moins 20 Mbit/s pour le jeu en nuage et 10 Mbit/s pour la lecture à distance ; le flux 1440p monte jusqu''à 27 Mbit/s (presse). Utilisez Fast.com ou Speedtest.')
    $res.Lignes = @($lignes.ToArray())
    $res.Resume = ('box : médiane {0} ms, pertes {1:N1} % ; Internet : médiane {2} ms, gigue {3:N1} ms, pertes {4:N1} %' -f $sp.Mediane, $sp.PertesPct, $si.Mediane, $si.Gigue, $si.PertesPct)
    Write-Log ('Test de connexion : ' + $res.Resume)
    foreach ($a in $avis) { Write-Log ('Test de connexion : ' + $a) }
    return $res
}

# Avant une session de streaming : contrôle en lecture seule du trafic de fond. Rien n'est arrêté.
function Get-ResTraficFond {
    param([int]$DureeSecondes = 5)
    $r = @{ Do = $null; DoDetail = ''; DoErreur = ''; Bits = $null; BitsDetail = ''; BitsErreur = ''; Mbps = $null; DureeS = $DureeSecondes
            TraficErreur = ''; Lanceurs = @() }
    # 1. Optimisation de la distribution : téléchargements de Windows Update et du Microsoft Store (statut à valider)
    try {
        $taches = @(Get-DeliveryOptimizationStatus -ErrorAction Stop)
        $actives = @($taches | Where-Object { [string]$_.Status -match '(?i)download' })
        $r.Do = $actives.Count
        if ($actives.Count -gt 0) {
            $total = 0.0; $faits = 0.0
            foreach ($t in $actives) { $total += [double]$t.FileSize; $faits += [double]$t.TotalBytesDownloaded }
            $r.DoDetail = ('{0} téléchargement(s), {1} reçus sur {2}' -f $actives.Count, (Format-Taille $faits), (Format-Taille $total))
        }
    } catch { $r.DoErreur = $_.Exception.Message }
    # 2. Transferts BITS en cours, tous comptes (droits administrateur)
    try {
        Import-Module BitsTransfer -ErrorAction Stop
        $jobs = @(Get-BitsTransfer -AllUsers -ErrorAction Stop | Where-Object { @('Transferring', 'Connecting') -contains [string]$_.JobState })
        $r.Bits = $jobs.Count
        if ($jobs.Count -gt 0) { $r.BitsDetail = (@($jobs | Select-Object -First 5 | ForEach-Object { [string]$_.DisplayName }) -join ', ') }
    } catch { $r.BitsErreur = $_.Exception.Message }
    # 3. Débit reçu par les cartes physiques connectées (compteurs numériques, indépendants de la langue)
    try {
        $noms = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { Test-ResAdaptateurConnecte $_ } | ForEach-Object { [string]$_.Name })
        if ($noms.Count -gt 0) {
            $avant = @{}
            foreach ($st in @(Get-NetAdapterStatistics -Name $noms -ErrorAction Stop)) { $avant[[string]$st.Name] = [double]$st.ReceivedBytes }
            $chrono = [Diagnostics.Stopwatch]::StartNew()
            Start-Sleep -Seconds $DureeSecondes
            $recus = 0.0
            foreach ($st in @(Get-NetAdapterStatistics -Name $noms -ErrorAction Stop)) {
                if ($avant.ContainsKey([string]$st.Name)) { $recus += [double]$st.ReceivedBytes - $avant[[string]$st.Name] }
            }
            $r.Mbps = ($recus * 8 / 1000000) / [Math]::Max(0.5, $chrono.Elapsed.TotalSeconds)
        }
    } catch { $r.TraficErreur = $_.Exception.Message }
    # 4. Lanceurs ouverts (information : un lanceur ouvert peut télécharger une mise à jour) ; noms à valider
    $connus = [ordered]@{ 'steam' = 'Steam'; 'XboxPcApp' = 'application Xbox'; 'EpicGamesLauncher' = 'Epic Games Launcher'; 'EADesktop' = 'EA app'
                          'upc' = 'Ubisoft Connect'; 'Battle.net' = 'Battle.net'; 'GalaxyClient' = 'GOG Galaxy' }
    foreach ($nomProcessus in $connus.Keys) {
        if (Get-Process -Name $nomProcessus -ErrorAction SilentlyContinue) { $r.Lanceurs += $connus[$nomProcessus] }
    }
    return $r
}
