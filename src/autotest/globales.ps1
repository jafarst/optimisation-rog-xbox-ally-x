# ----- Module autotest : vérification en lecture seule de toutes les fonctions de lecture de l'application -----
# Dossier des rapports (sous-dossier du dossier de données, créé au premier lancement de l'autotest)
$script:AutoDossier = Join-Path $script:DossierDonnees 'autotest'
# Chemin du script en cours : version, empreinte, correspondance des numéros de ligne du code commun
$script:AutoCheminScript = $PSCommandPath
# Manifeste publié (même adresse que celle lue par le lanceur)
$script:AutoUrlVersion = 'https://raw.githubusercontent.com/jafarst/optimisation-rog-xbox-ally-x/main/OptimiseurPC/version.json'
# Jeu connu utilisé pour valider la recherche ROG Ally Life (tests Internet seulement)
$script:AutoJeuRal = 'Elden Ring'
$script:AutoNomTache = 'Autotest de l''Optimiseur'
# État de l'autotest : '' (inactif), 'Interface', 'AttenteFond', 'Fond', 'Fin'
$script:AutoEtat = ''
# Minuterie des étapes du fil de l'interface (une étape par passage : l'écran reste réactif entre deux étapes)
$script:AutoMinuterie = $null
$script:AutoDelaiInterfaceMs = 200
$script:AutoEtapes = New-Object System.Collections.ArrayList
$script:AutoIndexEtape = 0
$script:AutoContexte = $null
$script:AutoCollection = $null
$script:AutoNbAffiches = 0
$script:AutoDebut = $null
$script:AutoFichier = ''
$script:AutoRapportTexte = ''
# Dernier résultat global en mots simples (Set-AutoResultatSimple) : @{ Niveau; Titre; Conseil; Fichier; Date } ou $null.
# Lisible par la page Aide de la base (voir Start-AutoTestDepuisAide dans ui.ps1).
$script:AutoResultatSimple = $null
# Lignes du journal de l'application recopiées en fin de rapport
$script:AutoLignesJournal = 80
