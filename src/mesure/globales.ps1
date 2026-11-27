# ---------- Module Mesure : dossiers, réglages et seuils ----------
# Dossiers propres au module (créés à la première écriture, jamais ailleurs que sous C:\ProgramData\OptimiseurPC)
$script:RelDossierReleves  = Join-Path $script:DossierDonnees 'releves'
$script:MesDossierMesures  = Join-Path $script:DossierDonnees 'mesures'
$script:DiagDossierRapports = Join-Path $script:DossierDonnees 'rapports'
$script:MesDossierOutils   = Join-Path $script:DossierDonnees 'outils'
# Petit fichier de réglages du module (option « Capteurs ASUS »)
$script:MesFichierReglages = Join-Path $script:DossierDonnees 'mesure_reglages.json'
# Journaux de résultats repris par le relevé technique (essais n° 2, 5 et 16)
$script:AsusFichierLectures   = Join-Path $script:MesDossierMesures 'asus_lectures.txt'
$script:StoFichierDebits      = Join-Path $script:MesDossierMesures 'debits.txt'
$script:StoFichierChargeur    = Join-Path $script:MesDossierMesures 'chargeur.txt'

# Mesure d'une session de jeu
$script:MesNomTacheSession   = 'Mesure d''une session de jeu'
$script:MesIntervalleSession = 2            # secondes entre deux relevés
$script:MesDureeMaxSession   = 4 * 3600     # arrêt automatique de sécurité (secondes)
$script:MesAsusPeriode       = 3            # capteurs ASUS lus un relevé sur trois (6 s) : seuil de saccade à valider sur la console (essai n° 2)
$script:MesSessionEnCours    = $false
$script:MesFichierSessionCourant = $null
$script:MesDebutSession      = $null
$script:MesMinuterie         = $null
# Passes d'images par seconde de la séance en cours (AMD Software ou PresentMon)
$script:MesPasses            = New-Object System.Collections.ArrayList
$script:MesDureesPresentMon  = @(60, 120, 180, 300)
$script:MesDureePresentMonDefaut = 180

# Essai « Avant / après » (un dossier par essai sous essais\ ; passages enregistrés dès leur fin)
$script:MesDossierEssais     = Join-Path $script:DossierDonnees 'essais'
$script:MesNomTachePassage   = 'Passage d''un essai avant / après'
$script:MesEssaiDurees       = @(120, 180, 300)
$script:MesEssaiDureeDefaut  = 180
$script:MesEssaiChauffes     = @(30, 45, 60)  # secondes exclues des statistiques au début de chaque passage
$script:MesEssaiChauffeDefaut = 45
$script:MesEssaiIntervalle   = 2            # secondes entre deux relevés des capteurs
$script:MesEssaiNomSession   = 'OptimiseurPC_Essai'   # session de trace de PresentMon pendant un passage
$script:MesEssai             = $null        # essai affiché (table de hachage, voir Read-MesEssai)
$script:MesEssaiPassageEnCours = $false
$script:MesEssaiPassageInfo  = $null
$script:MesEssaiMinuterie    = $null
$script:MesEssaiProchainEtat = 'Avant'      # passage conseillé (bouton vert de l'encadré « En bref »), tenu à jour par Update-MesEssaiEtape

# PresentMon : téléchargement sur demande seulement, version épinglée et vérifiée (taille, SHA-256, signature d'Intel)
$script:MesPmUrl             = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.0/PresentMon-2.6.0-x64.exe'
$script:MesPmNomFichier      = 'PresentMon-2.6.0-x64.exe'
$script:MesPmTaille          = 980320
$script:MesPmSha256          = 'b2a706bc6ad475749e3b7e3409263aa1e6906d45bdcf993f6dbc0f660188f1af'
$script:MesPmEditeur         = 'Intel Corporation'

# Relevé technique
$script:RelDernierFichier    = $null

# Couleurs des voyants : couleurs nommées du thème sombre de la base (guide, section 9), jamais écrites en dur
$script:MesCouleurs = @{ ok = $script:Couleurs.Ok; attention = $script:Couleurs.Attention; alerte = $script:Couleurs.Alerte; neutre = $script:Couleurs.TexteSecondaire }
# Fin des messages d'échec : ce que l'utilisateur peut faire
$script:MesTexteReessayer = ' Réessayez ; si cela recommence, lancez « Vérifier que tout fonctionne » (page Aide) et envoyez son rapport.'

# Diagnostic
$script:DiagDureeEnergie     = 60           # secondes (powercfg /energy)
$script:DiagJoursBatterie    = 14           # jours couverts par le rapport de batterie

# Chargeur et stockage
$script:StoDureeChargeur     = 180          # secondes (3 minutes)
$script:StoIntervalleChargeur = 10          # secondes
$script:StoTailleTestMo      = 256          # taille du fichier temporaire du test de débit
$script:StoMargeLibreMo      = 1024         # espace libre exigé en plus du fichier de test
$script:StoRepereCarteMoS    = 97           # débit relevé par un utilisateur sur le lecteur intégré (forum ROG, déc. 2025)
$script:StoLecteursLus       = @{}          # lettre -> @{ Amovible; Fs } (dernière lecture des lecteurs)

# Capteurs ASUS (expérimental, désactivé par défaut ; état relu dans $script:MesFichierReglages)
$script:AsusActif            = $false
