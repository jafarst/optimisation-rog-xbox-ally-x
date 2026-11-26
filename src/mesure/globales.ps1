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

# Relevé technique
$script:RelDernierFichier    = $null

# Couleurs des voyants (guide, section 4)
$script:MesCouleurs = @{ ok = '#067647'; attention = '#B54708'; alerte = '#B42318'; neutre = '#4B5563' }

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
