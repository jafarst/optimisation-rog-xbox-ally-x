# ---------- Module Réseau : dossiers, sauvegardes, seuils et adresses ----------
# Dossier du module (créé à la première écriture) et fichiers de sauvegarde des valeurs d'origine
$script:ResDossier              = Join-Path $script:DossierDonnees 'reseau'
$script:WifiFichierAlimentation = Join-Path $script:ResDossier 'sauvegarde_wifi_alimentation.json'
$script:WifiFichierBande        = Join-Path $script:ResDossier 'sauvegarde_wifi_bande.json'
$script:ResFichierTests         = Join-Path $script:ResDossier 'tests_connexion.txt'

# Plan d'alimentation : « Paramètres de la carte sans fil > Mode économie d'énergie » (source secondaire, GUID
# repris par plusieurs sites ; à valider sur la console : la lecture renvoie une erreur si le réglage est absent).
# Valeurs : 0 = performances maximales, 1 = économie faible, 2 = moyenne, 3 = maximale.
$script:WifiGuidSousGroupe = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'
$script:WifiGuidEconomie   = '12bbebe6-58d6-4636-95bb-3217ef867c1a'
$script:WifiNomsEconomie   = @{ 0 = 'performances maximales'; 1 = 'économie d''énergie faible'; 2 = 'économie d''énergie moyenne'; 3 = 'économie d''énergie maximale' }

# Propriété avancée « bande préférée » : repérée par son mot-clé de registre, jamais par son libellé traduit.
# Aucune source ne donne le mot-clé du pilote MediaTek MT7922 : motif à valider sur la console (essai n° 4 de NOTES.md).
$script:WifiMotifBande    = '(?i)^\*?(Roaming)?Prefer(red)?_?Band(Type)?$|^\*?BandPref(erence)?$'
# Mots-clés seulement commentés dans la grille (rien n'est écrit) : itinérance et économie d'énergie MIMO
$script:WifiMotifItinerance = '(?i)Roam'
$script:WifiMotifMimo       = '(?i)MIMO|SMPS'

# Seuils indicatifs du signal [déduction, non sourcés ; à valider sur la console]
$script:WifiSeuilsSignal = @{ QualiteFaible = 60; QualiteBonne = 80; RssiFaible = -70 }

# Test de connexion (P4-02) : 60 s, une requête d'écho par cible toutes les 200 ms, délai maximal 1 s
$script:ResNomTacheTest   = 'Test de connexion (60 s)'
$script:ResTestDureeS     = 60
$script:ResTestPeriodeMs  = 200
$script:ResTestDelaiMaxMs = 1000
# Cibles Internet essayées dans l'ordre (adresses publiques répondant à l'écho ; aucun changement de DNS)
$script:ResCiblesInternet = @('1.1.1.1', '8.8.8.8', '9.9.9.9')
# Seuils indicatifs du rapport [déduction, non publiés par Microsoft] : box en Wi-Fi médiane < 5 ms, pics < 20 ms,
# pertes nulles ; Internet pertes < 1 %, gigue < 5 ms. EcartPicMs : écart à la médiane au-delà duquel une mesure est un pic.
$script:ResSeuils = @{ PasserelleMedianeMs = 5; PasserellePicMs = 20; InternetPertesPct = 1; InternetGigueMs = 5; EcartPicMs = 20 }

# Avant une session de streaming : trafic reçu jugé notable sans flux en cours [déduction, à valider]
$script:ResSeuilTraficMbps = 2
$script:ResDureeTraficS    = 5

# Textes des derniers tests de connexion de la séance (comparaison avant / après)
$script:ResTestsPrecedents = New-Object System.Collections.ArrayList
# Mode flux : heure d'activation (affichage)
$script:WifiModeFluxDepuis = $null
# Dernière lecture du Wi-Fi (table de hachage rendue par Get-WifiEtat) et propriété « bande préférée » trouvée
$script:WifiDernierEtat = $null
$script:WifiProprieteBande = $null

# Adresses officielles (ouvertes dans le navigateur ; l'application ne télécharge rien)
$script:ResLiens = @{
    Fast          = 'https://fast.com'
    Speedtest     = 'https://www.speedtest.net'
    XboxPlay      = 'https://www.xbox.com/play'
    RemotePlay    = 'https://www.xbox.com/remoteplay'
    BetterXcloud  = 'https://better-xcloud.github.io/'
    XStreaming    = 'https://github.com/Geocld/XStreaming-desktop'
    Greenlight    = 'https://github.com/unknownskl/greenlight'
}
# Paquet de l'application Xbox pour PC (à valider sur la console)
$script:NuagePaquetXbox = 'Microsoft.GamingApp'
