# ----- Module Jeux : fichiers, état et réglages de la surveillance -----
# Notes personnelles par jeu (réglages validés, fps constatés, profil retenu après l'essai 35 W / 30 W)
$script:FichierNotesJeux = Join-Path $script:DossierDonnees 'mes_jeux.json'
$script:NotesJeux = @{}
$script:NotesJeuxInvalide = $false
$script:JeuxFicheAuto = $false
$script:JeuxNotesCleAffichee = $null
# Base de fiches externe : nom du fichier cherché à côté du script puis dans C:\ProgramData\OptimiseurPC
$script:NomBaseJeuxExterne = 'jeux.json'
# Copies horodatées des réglages graphiques des jeux
$script:DossierSauvegardesJeux = Join-Path $script:DossierDonnees 'sauvegardes\jeux'
# Fiche affichée au lancement d'un jeu : intervalle de la minuterie en secondes (20 au minimum)
$script:JeuxIntervalleSurveillanceS = 20
# Nombre maximal de nouveaux processus examinés par passage (borne le coût d'un passage)
$script:JeuxMaxProcessusParPassage = 40
$script:MinuterieJeux = $null
$script:JeuxPidsVus = New-Object 'System.Collections.Generic.HashSet[int]'
$script:JeuxPrefixesSurveilles = @()
$script:JeuxExecutablesSurveilles = @{}
$script:JeuxInitEnCours = $false
$script:JeuxSessionCourante = -1
# Complété à l'activation de la surveillance avec la liste ci-dessous et $script:ProcessusProteges de la base
$script:JeuxProcessusIgnoresSet = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
# Processus jamais examinés par la surveillance (système, lanceurs, outils ASUS / AMD / Xbox) : économie de temps processeur
$script:JeuxProcessusIgnores = @('System', 'Idle', 'Registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass',
    'svchost', 'explorer', 'dwm', 'sihost', 'taskhostw', 'ctfmon', 'conhost', 'RuntimeBroker', 'dllhost', 'SearchHost',
    'StartMenuExperienceHost', 'ShellExperienceHost', 'TextInputHost', 'ApplicationFrameHost', 'SystemSettings', 'smartscreen',
    'fontdrvhost', 'audiodg', 'WmiPrvSE', 'powershell', 'cmd', 'msedge', 'msedgewebview2', 'backgroundTaskHost', 'Widgets',
    'WidgetService', 'steam', 'steamwebhelper', 'steamservice', 'EpicGamesLauncher', 'EpicWebHelper', 'EADesktop',
    'EABackgroundService', 'Battle.net', 'Agent', 'upc', 'UbisoftConnect', 'UplayWebCore', 'GalaxyClient', 'XboxPcApp',
    'XboxPcAppFT', 'GameBar', 'GameBarFTServer', 'GameBarPresenceWriter', 'gamingservices', 'gamingservicesnet',
    'ArmouryCrateSE', 'ArmouryCrateSE.Service', 'AsusOptimization', 'RadeonSoftware', 'AMDRSServ', 'AMDRSSrcExt', 'atieclxx')
# Texte affiché quand la session administrateur appartient à un autre compte que celui de l'utilisateur
$script:TexteAutreCompteJeux = 'Session administrateur ouverte avec un autre compte que le vôtre : les dossiers %LOCALAPPDATA% et Documents désignent ceux de ce compte administrateur, pas les vôtres. Sauvegarde et restauration des réglages de jeux désactivées. Relancez l''Optimiseur depuis votre propre compte (administrateur) pour les utiliser.'
# ROG Ally Life (site indépendant de réglages par jeu) : liste des jeux Xbox Ally X et recherche du site
$script:RalAdresseListe = 'https://rogallylife.com/rog-xbox-ally-x-game-settings/'
$script:RalAdresseRecherche = 'https://rogallylife.com/?s={0}'
$script:RalPages = @()
$script:RalEntreeEnAttente = $null
$script:RalJeuAffiche = $null
