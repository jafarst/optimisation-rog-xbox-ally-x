# Module autotest – notes (version 1.5, 27/11/2026)

> Refonte 1.6 (carte simplifiée, résultat en mots simples, fonction pour la page Aide) : voir la section 9.

Agent développeur A. Rien n'a pu être exécuté (pas de PowerShell ici) : le module passe les contrôles statiques,
rien n'a été essayé sur la console.

## 1. Ce qui est fait

Carte « Autotest de l'Optimiseur » en bas de l'onglet Maintenance (`xaml_cartes_maintenance.xml`) : texte
d'explication (lecture seule, durée 1 à 3 minutes, quoi faire du rapport, que faire si l'application se ferme),
case « Inclure les tests Internet (GitHub, rogallylife.com) » décochée par défaut, bouton principal « Lancer
l'autotest », zone d'état colorée et barre de progression, grille des résultats (Module, Test, Résultat, Durée,
Détail ; classe `OptimiseurPC.Item` : Source, Nom, Etat, Info, Description, détail complet dans Avis ; lignes
rouges, orange ou grises selon le résultat), détail complet de la ligne touchée, boutons « Copier le rapport » et
« Ouvrir le dossier ». Boutons au style par défaut avec `MinHeight="40"`, lignes de la grille de 32 points au moins.

| Fichier | Contenu |
|---|---|
| `globales.ps1` | dossier `C:\ProgramData\OptimiseurPC\autotest`, chemin du script (`$PSCommandPath`), adresse de version.json, état et minuterie |
| `codecommun.ps1` | outils (résultat, statut, mise en forme, masquage des comptes, erreurs détaillées), liste des 53 tests de fond + 4 tests Internet (`Get-AutoTests`), exécuteur à délai borné |
| `ui.ps1` | lancement, étapes du fil de l'interface (minuterie de 200 ms), 25 tests d'interface, 2 contrôles finaux, rapport, copie, dossier |
| `handlers.ps1` | 3 boutons et la sélection de la grille, tous dans `Invoke-Securise` |
| `xaml_cartes_maintenance.xml` | la carte (préfixe des contrôles : `Auto` ; `BrdAuto`, `TxtAutoEtat`, `ChkAutoInternet`, `BarAuto`, `BtnAutoLancer`, `BtnAutoCopier`, `BtnAutoDossier`, `GrilleAuto`, `TxtAutoDetail`) |

Préfixe des fonctions et variables : `Auto` (`Start-Autotest`, `Get-AutoTests`, `$script:AutoEtat`...).

### Déroulement

1. Clic : refus si l'autotest ou une autre tâche est en cours (message). Création du dossier `autotest`, du fichier
   `autotest_aaaa-MM-jj_HH-mm-ss.txt` et du contexte (données simples lues dans l'interface : version, appareil,
   compte, erreurs de compilation des modules, option ASUS, GUID Wi-Fi, culture, repère des numéros de ligne...).
2. Fil de l'interface, une étape par passage de minuterie (l'écran se redessine entre deux étapes) : chaque onglet
   principal est chargé (bloc `$script:InitOnglets`, exécuté directement dans un `try` pour récupérer l'exception
   avec sa ligne, puis marqué chargé comme le fait `Invoke-InitOnglet`) et affiché ; retour à Maintenance ; tests
   d'interface. Les tâches mises en file par l'ouverture des onglets (bilan, lecture du Wi-Fi) partent normalement.
3. `Add-TacheEnAttente { Start-AutoFond }` : la tâche « Autotest de l'Optimiseur » part derrière ces tâches
   (`Start-Tache`, code `'$Sync.Resultat = Invoke-AutoTests -Entree $Entree'`). Progression « test 12 / 80 : … »
   par `$Sync.AutoProgression`, résultats ajoutés au fil de l'eau dans `$Sync.AutoResultats` (ArrayList synchronisée)
   et affichés par la minuterie.
4. Fin (`-ALaFin`, ou annulation détectée par la minuterie) : deux contrôles finaux, rapport, résumé coloré, journal.

### Délai maximal par test

Chaque test de fond tourne dans un espace d'exécution PowerShell séparé (`[runspacefactory]`, STA, chargé avec
`$CodeCommun` exactement comme une tâche de l'application), lancé par `BeginInvoke` et attendu au plus « Delai »
secondes (20 à 180 s selon le test) par une boucle `Start-Sleep -Milliseconds 40` (le bouton « Annuler la tâche »
reste efficace). Délai dépassé : statut « Échec » avec le motif, `BeginStop` sans attendre, espace abandonné ; le
test suivant part dans un nouvel espace. L'espace de test a son propre `$Sync` : les `Write-Log` des fonctions
testées sont recopiés dans le détail du test (12 lignes au plus), et `$Sync.Resultat` des fonctions écrites pour une
tâche (`Get-DiagSanteSsd`, `Get-StoLecteurs`) ne touche pas celui de l'application.

### Statuts et détail des erreurs

OK / Échec / Avertissement / Non applicable (le plus grave l'emporte). Exception : « Échec » avec type complet,
message, causes internes, identifiant, commande, ligne, `PositionMessage` et pile `ScriptStackTrace`. Erreur non
bloquante (flux d'erreurs du test, ou `2>&1` pour les tests d'interface) : « Avertissement » avec message et ligne.
Numéros de ligne : une erreur du code commun (sans nom de fichier) est convertie en ligne d'OptimiseurPC.ps1
(`ligne du code commun + ligne de « $CodeCommun = @' »`, repère calculé à l'exécution et rappelé en tête du rapport ;
correspondance vérifiée sur le script assemblé : début 1468, 6810 lignes au 27/11/2026).

### Rapport

UTF-8 avec BOM, `C:\ProgramData\OptimiseurPC\autotest\autotest_<date>.txt`. Écrit au fil de l'eau pendant
l'autotest (une ligne « EN COURS : module / test » avant chaque test, puis son résultat) : si l'application se
ferme, le dernier fichier montre le test fautif. Remplacé à la fin par le rapport complet : en-tête (date, durée,
version, appareil, Windows, PowerShell, tests Internet, résumé OK / Échec / Avertissement / Non applicable, repère
des lignes, confidentialité), récapitulatif des échecs et avertissements, résultats groupés par module
(Environnement, Composants C#, Interface, Base, Console, Jeux, Mesure, Réseau, Internet), puis les 80 dernières
lignes du journal (mois courant complété par le précédent ; aucune fonction de lecture du journal n'existe dans la
base : lecture faite comme le bloc 26 du relevé technique). Masquage : `\Users\<nom>` remplacé par `\Users\<profil>`
(comme le relevé technique, motif arrêté aussi aux `; , ( ) | < > "` pour les noms contenant une espace), noms
`%USERNAME%` et compte administrateur (3 caractères au moins) remplacés par `<compte>`. Ni SSID, ni nom de profil
Wi-Fi, ni adresse physique, ni numéro de série ne sont recopiés ; les adresses IP du test de latence sont masquées.

## 2. Liste complète des tests (80 sans Internet, 84 avec)

Fil de l'interface (25) :

| Module | Test | Vérifie |
|---|---|---|
| selon l'onglet | Onglet « X » : chargement et affichage (11 onglets principaux) | bloc de chargement différé sans exception (ou, si l'onglet était déjà ouvert, absence de « Chargement de l'onglet impossible (X) » au journal depuis le démarrage), durée (> 3 s = avertissement), affichage |
| Interface | Contrôles nommés de la fenêtre | aucun `$script:UI[...]` nul, contrôles de l'autotest présents |
| Interface | Onglets des modules présents | OngletBilan, OngletJeux, OngletMesure, OngletReseau, OngletMaintenance ; chargements différés, blocs de démarrage, restaurations |
| Interface | Fonctions du script toutes définies | chaque `function` du fichier existe dans la session ; fonction définie deux fois |
| Base | Tableau de bord (Update-TableauDeBord) | textes Système, Mémoire, Disque |
| Base | Éléments à rétablir (Get-ElementsARetablir) | liste de ce que « Tout rétablir » proposerait |
| Base | Jeux à anti-triche sensible | Get-JeuxAntiTricheSensibles |
| Base | Textes des profils de puissance | Get-TexteProfils (utilise Add-Lignes du module Jeux) |
| Console | Mode Xbox vu par la base | Get-XbmEtat (appelée par la base en fin de préparation de session) |
| Jeux | Base de fiches intégrée | nombre, fiches sans nom, doublons, fiches externes, « données insuffisantes » |
| Jeux | Recherche de fiche | Find-FicheJeu sur Cyberpunk 2077 (AppId), Forza Horizon 5 (nom), un jeu inexistant |
| Jeux | Jeux détectés au démarrage | `$script:JeuxDetectes` par plateforme, fiches, mises à jour en attente |
| Jeux | Fiches des jeux | Get-TexteFiche pour un exemple dans chaque priorité, puis pour chaque jeu détecté (60 au plus) |
| Jeux | Requêtes ROG Ally Life | Get-RalRequetes (« Elden Ring », « Cyberpunk 2077: Ultimate Edition ») ; requêtes reprises par les tests Internet |
| Mesure | Réglages du module | Read-MesReglages, composants non compilés |

Tâche de fond (53, délai entre parenthèses) :

| Id | Module | Test |
|---|---|---|
| K1 | Environnement | Code commun chargé dans un espace de tâche : durée, fonctions absentes, doublons (30 s) |
| E1 | Environnement | Windows PowerShell : version, édition, CLR, mode de langage (20 s) |
| E2 | Environnement | Droits, processus et compte : administrateur, 64 bits, STA, autre compte, PC géré (20 s) |
| E3 | Environnement | Windows : build, UBR, version, édition, Win32_OperatingSystem (40 s) |
| E4 | Environnement | .NET Framework : valeur Release (20 s) |
| E5 | Environnement | Langue et formats (interface et tâche) (20 s) |
| E6 | Environnement | Modèle : Win32_ComputerSystem, Win32_BaseBoard, Win32_BIOS, Win32_Processor (60 s) |
| E7 | Environnement | Profil console ($script:ModeConsole, détection RC73) (10 s) |
| E8 | Environnement | Version et fichiers : SHA-256 du script comparé à version.json local, OptimiseurXboxAllyX.exe, .bat, LISEZMOI, jeux.json (40 s) |
| E9 | Environnement | Journal du lanceur : 15 dernières lignes de `%LOCALAPPDATA%\OptimiseurPC\lanceur.log` (cherché aussi dans chaque profil de C:\Users) (30 s) |
| E10 | Environnement | Dossier de données : fichiers, sauvegardes présentes, fichier témoin du mode Xbox (30 s) |
| E11 | Environnement | Journal de l'application : taille, lignes « erreur » du mois (30 s) |
| C1 | Composants C# | Compilation groupée, erreurs de chaque module, types OptimiseurPC chargés (60 s) |
| C2-C6 | Composants C# | Types C# de base, console, jeux, mesure, réseau : liste lue dans les here-strings `$CodeCSharp*` du script, présence testée par `'OptimiseurPC.X' -as [type]` sans instanciation (30 s) |
| B1 | Base | Get-InfoMemoire (40 s) |
| B2 | Base | Get-EtatSession (40 s) |
| B3 | Base | Get-EtatSecuriteJeu : HVCI, VMP, VBS, Secure Boot, TPM (150 s) |
| B4 | Base | Get-DernierPointRestauration (60 s) |
| B5 | Base | Test-MiseAJourEnCours (30 s) |
| B6 | Base | Get-CiblesNettoyage (40 s) |
| B7 | Base | Invoke-Nettoyage -Simulation $true sur les 6 cibles par défaut (180 s) |
| X1 | Console | Get-XbmEtatBrut (40 s) |
| X2 | Console | Get-BatEtat (60 s) |
| X3 | Console | Get-VeiEtat (60 s) |
| X4 | Console | Get-SysMemoireEtat (60 s) |
| X5 | Console | Get-SysReglagesJeu (30 s) |
| X6 | Console | Get-SysVersions (120 s) |
| X7 | Console | Get-EcrCartes, Get-EcrCartePrincipale (40 s) |
| X8 | Console | Get-BilDisques (60 s) |
| X9 | Console | Get-BilHvci (40 s) |
| X10 | Console | Get-BilControles sur les lectures X1 à X9 : lignes par état, contrôles en erreur (30 s) |
| J1-J6 | Jeux | Get-JeuxSteam, Get-JeuxXbox (120 s), Get-JeuxEpic, Get-JeuxUbisoft, Get-JeuxBattleNet, Get-JeuxAutres (60 s) |
| M1 | Mesure | New-MesSessionCim, Initialize-MesDispo, un Get-MesEchantillon (ASUS seulement si l'option est déjà active), Remove-MesSessionCim (90 s) |
| M2 | Mesure | Get-MesEtatBatterie (40 s) |
| M3 | Mesure | Capteurs ASUS : `TesterPresence` puis Get-AsusCapteurs, seulement si l'option est active ; sinon « Non applicable » (40 s) |
| M4 | Mesure | Get-DiagSanteSsd (90 s) |
| M5 | Mesure | Get-DiagTrim (30 s) |
| M6 | Mesure | Get-DiagDemarrages -Max 5 (60 s) |
| M7 | Mesure | Get-StoLecteurs (60 s) |
| M8 | Mesure | Find-MesJournalAmd, Get-MesAnalyseJournalAmd (60 s) |
| R1 | Réseau | `[OptimiseurPC.WifiNatif]::Lire()` : codes de chaque opcode, norme, qualité, canal, RSSI (40 s) |
| R2 | Réseau | Get-WifiEtat : cartes, pilotes MediaTek, mots-clés des propriétés avancées, bande préférée reconnue, route, lfsvc (90 s) |
| R3 | Réseau | Get-WifiAlimentationValeurs (40 s) |
| R4 | Réseau | Get-ResTraficFond -DureeSecondes 3 (60 s) |

Internet, seulement si la case est cochée (4) : I1 version.json publié sur GitHub (HTTP, version publiée comparée à
`$script:AppVersion`, lanceur) ; I2 requête brute à l'interface WordPress de rogallylife.com, même adresse que
Find-RalPages, avec l'agent de l'application puis avec un agent de navigateur (code HTTP, type, serveur, début du
contenu, JSON ou non ; en cas d'erreur : état, code HTTP, en-têtes Server / CF-RAY, début de la page renvoyée) ;
I3 Find-RalPages (Ok, erreur, nombre de pages, 5 premières, page retenue) ; I4 Measure-ResConnexion 5 s.

Contrôles finaux (2) : « Tâches lancées par l'ouverture des onglets » (`$script:BilResultat`, ses erreurs de
lecture, `$script:WifiDernierEtat`, jeux détectés) et « Erreurs écrites dans le journal pendant l'autotest » (lignes
contenant erreur, avertissement, impossible, échec, refus, hors lignes « Autotest »).

## 3. Fonctions appelées et preuve de lecture seule (corps relus, ainsi que les fonctions qu'elles appellent)

Base (code commun) :
- Get-InfoMemoire : deux Get-CimInstance (Win32_OperatingSystem, PerfOS_Memory), calculs.
- Get-EtatSession : Get-InfoMemoire, Get-Process, Get-CimInstance PerfOS_Processor.
- Get-EtatSecuriteJeu : lectures de registre, Win32_DeviceGuard, Confirm-SecureBootUEFI, Get-Tpm, Get-WindowsOptionalFeature (lecture ; lente).
- Get-DernierPointRestauration : Get-ComputerRestorePoint.
- Test-MiseAJourEnCours : Test-Path de deux clés, Get-Service.
- Get-CiblesNettoyage : Test-Path, Get-ChildItem, lecture de registre, Win32_LogicalDisk ; construit des tables.
- Invoke-Nettoyage -Simulation $true : seule la branche `Measure-Cible` est prise ; Remove-FichierSur sort avant toute suppression (`if ($Simulation) { ... return }`), Clear-DossierRecursif ne supprime de dossier que si `-not $Simulation`, la liste des services arrêtés reste vide ; écrit seulement des Write-Log.
- Format-Taille, Get-ConfigDemarrageService (lecture de registre).

Base (fil de l'interface) :
- Update-TableauDeBord, Update-AffichageMemoire : CIM, registre, Get-Process, mise à jour de textes.
- Get-ElementsARetablir : Read-SauvegardeReglages / Services / Demarrage (lecture de JSON), registre, Test-Path, blocs `Existe` des restaurations (console : Test-Path ; réseau : type et propriété ModeFluxActif, Test-Path).
- Get-JeuxAntiTricheSensibles : Test-Path, Get-ChildItem, Get-Content.
- Get-TexteProfils : texte seulement (Add-Lignes, Format-ValeurFiabilite).
- Blocs de chargement des onglets de la base : Update-GrilleReglages (Test-ReglageApplique → Get-ValeurRegistre, ouverture en lecture), Initialize-GrilleNettoyage, Update-GrilleDemarrage (Get-ValeursRun ouvre en lecture), Update-GrilleLogiciels, Update-GrilleProcessus (Read-SessionConserves, Get-ProgrammesEnCours), Update-GrilleServices, Update-GrilleApps (Get-AppxPackage), Update-EtatArrierePlan, Update-ListeAlimentation (Win32_PowerPlan, sinon `powercfg /list`).

Console :
- Get-XbmEtatBrut : appel natif `IsGamingFullScreenExperienceActive` (lecture), registre, Get-Process. **Seule écriture : le fichier témoin `xbm_appel_en_cours.tmp` du dossier de données, écrit avant l'appel natif et supprimé aussitôt (garde-fou du module, identique à ce que fait l'ouverture de l'onglet Bilan).** Retenue malgré cela : c'est le seul moyen de valider la lecture du mode Xbox.
- Get-XbmEtat (interface) : Get-XbmEtatBrut + texte.
- Get-BatEtat : SystemInformation.PowerStatus, classes root\wmi en lecture (Get-CimInstance, repli Get-WmiObject).
- Get-VeiEtat : API powrprof en lecture (PowerGetActiveScheme, PowerRead*ValueIndex, GetPwrCapabilities), CIM du plan, FileInfo de hiberfil.sys, registre.
- Get-SysMemoireEtat : CIM (ComputerSystem, PageFileUsage, PageFileSetting), registre, Get-InfoMemoire, Get-MMAgent, Get-Service, Get-ConfigDemarrageService.
- Get-SysReglagesJeu : registre. Get-SysVersions : registre, CIM, Get-AppxPackage (-AllUsers), clés de désinstallation et classe d'affichage ouvertes en lecture.
- Get-EcrCartes, Get-EcrCartePrincipale : Win32_VideoController, tri. Get-BilDisques : Win32_LogicalDisk, Get-Partition | Get-Disk. Get-BilHvci : registre, Win32_DeviceGuard.
- Get-BilControles et Get-BilLignes* : construction de tables à partir des données (aucun appel système).
- Initialize-BilOnglet (chargement de l'onglet) : Initialize-XbmLancement, Update-XbmAffichage, Update-SysCompte, Update-SysSauvegarde (Test-Path, textes), Request-BilAnalyse (met en file la tâche « Bilan de la console » : Get-BilDonnees = les lectures ci-dessus).

Jeux :
- Get-JeuxSteam, Get-JeuxEpic, Get-JeuxXbox (DriveInfo, ReadAllBytes de .GamingRoot, Get-ChildItem, lecture XML, Get-AppxPackage), Get-JeuxUbisoft, Get-JeuxBattleNet, Get-JeuxAutres, Get-EntreesDesinstallationJeux : lectures de registre (OpenSubKey en lecture), de fichiers et Test-Path.
- Find-RalPages : Invoke-RestMethod GET ; ajoute TLS 1.2 à `ServicePointManager` (réglage du processus seulement, déjà fait par l'application).
- Find-FicheJeu, Get-TexteFiche (et Add-*Fiche, Resolve-FichierConfigJeu : Test-Path), Get-RalRequetes, Get-NomNormalise : calculs et textes.

Mesure :
- New-MesSessionCim / Remove-MesSessionCim : session CIM locale ouverte puis fermée. Initialize-MesDispo, Get-MesEchantillon, Get-MesEtatBatterie : requêtes CIM. Get-AsusCapteurs, `AsusAcpi.TesterPresence` : DeviceIoControl avec la seule méthode de lecture DSTS (le code C# n'a pas la méthode d'écriture DEVS) ; appelés seulement si l'option est déjà active.
- Get-DiagSanteSsd (Get-PhysicalDisk, Get-StorageReliabilityCounter), Get-DiagTrim (`fsutil behavior query`), Get-DiagDemarrages (Get-WinEvent), Get-StoLecteurs (Get-Partition, Get-Disk, DriveInfo), Find-MesJournalAmd (Get-ChildItem), Get-MesAnalyseJournalAmd (FileStream en lecture partagée).
- Read-MesReglages (interface) : lecture de mesure_reglages.json.
- Initialize-MesOnglet (chargement de l'onglet), version modifiée en parallèle par l'autre agent, relue le 27/11/2026 : Read-MesReglages, Update-AsusEtat, Update-MesListeSessions, Initialize-MesDurees, Update-MesPresentMon, Update-MesListeProcessus, Update-MesPasses, Initialize-MesEssai (Get-MesDossiersEssais, Read-MesEssai → Read-MesJson en lecture, mises à jour de l'affichage) : lecture seule.

Réseau :
- `WifiNatif.Lire()` : WlanOpenHandle, WlanEnumInterfaces, WlanQueryInterface, WlanCloseHandle (jamais WlanSetInterface).
- Get-WifiEtat : WifiNatif.Lire, Get-NetAdapter, Get-NetAdapterPowerManagement, Get-NetAdapterAdvancedProperty, Win32_PnPSignedDriver, Get-ResRouteParDefaut (Get-NetRoute, repli .NET), Get-Service.
- Get-WifiAlimentationValeurs : API powrprof en lecture, repli `powercfg /query` (lecture). Get-WifiTexteCode, Get-WifiNorme : textes.
- Get-ResTraficFond : Get-DeliveryOptimizationStatus, Import-Module BitsTransfer + Get-BitsTransfer, Get-NetAdapterStatistics, Get-Process ; rien n'est arrêté.
- Measure-ResConnexion (Internet seulement, 5 s) : requêtes d'écho (Ping), statistiques.
- Initialize-ResOnglet (chargement de l'onglet) : textes, Initialize-NuageTiers, Update-WifiModeFlux (lecture `Lire()`), Update-WifiAlimentation (lecture), Update-WifiBandeChoix (lecture de la sauvegarde), mise en file de « Lecture du Wi-Fi » (Get-WifiEtat).

## 4. Fonctions écartées (jamais appelées) et pourquoi

- Écritures de la base : Invoke-Nettoyage réel, Remove-FichierSur / Clear-DossierRecursif hors simulation, Invoke-LiberationMemoire (purge mémoire), New-PointRestauration (registre + point), Clear-CacheDns, Invoke-OptimisationDisques, Disable/Restore-ServicesOptionnels, Save-*, Remove-AppsPreinstallees, Invoke-DesinstallationLogiciels, Set-SecuriteJeu, Set/Remove-ValeurRegistre, Invoke-AppliquerReglage / Invoke-RestaurerReglage, Set-EtatDemarrage, Start-ProgrammeSansElevation (tâche planifiée), Invoke-PreparationSession (arrête des processus), Invoke-FinSession, Invoke-ToutRetablir, Start-Console.
- Get-SidSessionInteractive, Test-PcGere, Get-InfoAppareil : déjà exécutées au démarrage (niveau script, hors code commun) ; leurs résultats (`$script:AutreCompte`, `$script:PcGere`, `$script:Appareil`) sont rapportés.
- Console : Set/Restore-VeiBoutonAlimentation, Invoke-VeiPowercfg, Reset-SysFichierEchange / Compression / Main, Restore-SysMemoire, Save-SysSauvegarde, Invoke-SysReparationGamingServices, Invoke-XbmRedemarrage (redémarrage), Invoke-BilAction (ouvre des pages) ; Get-BilDonnees non rappelée (mêmes lectures que X1 à X9, testées une à une pour obtenir la ligne exacte d'une erreur).
- Jeux : Get-JeuxInstalles non rappelée (ses 6 sources sont testées une à une ; son résultat du démarrage est contrôlé) ; Save-NotesJeux, Save-NoteJeuSelectionne, Backup-ReglagesJeu (copie), Restore-ReglagesJeuSelectionne, Export-FichesJeux (écrit dans Documents), Set-SurveillanceJeux (écrit mes_jeux.json), Import-FichesJeuxExternes et Read-NotesJeux (modifient l'état en mémoire ; déjà exécutées au démarrage), Start-RalRecherche, Open-JeuxLien (navigateur).
- Mesure : Invoke-MesSession, Invoke-StoVerifChargeur, Invoke-StoTestDebit (fichier de 256 Mo), Invoke-DiagRapport (rapports powercfg écrits), Invoke-MesPresentMon (lance un exécutable), Get-RelReleveTechnique (écrit le relevé ; fonction distincte), Invoke-AsusLecture (écrit asus_lectures.txt), Save-MesReglages, Set-AsusOption, fonctions de l'essai avant / après qui enregistrent ou mesurent (Start-MesEssaiPassage...), Start-MesTelechargementPresentMon (téléchargement).
- Réseau : Set/Restore-WifiBandePreferee, Enable/Disable-WifiModeFlux et `WifiNatif.ActiverModeFlux / DesactiverModeFlux` (WlanSetInterface), Set-WifiAlimentationSecteur / Restore-WifiAlimentation (powercfg), Measure-ResConnexion de 60 s (remplacée par 5 s, Internet seulement), Get-NuageEmpreinte (boîte de dialogue), Start-NuageAppXbox, Open-ResLien.

## 5. Points incertains (à valider sur la console)

1. `PowerShell.AddScript(texte, $false)` : prévu pour exécuter le chargement du code commun dans la portée globale de
   l'espace de test (fonctions conservées d'un test à l'autre). Si ce n'est pas le cas, l'enveloppe de chaque test
   recharge le code commun (contrôle `Get-Command Invoke-AutoBloc`) : résultat identique, durée plus longue (environ
   0,3 s par test). À observer : durée de K1 et durée moyenne des tests courts.
2. Un appel bloqué dans du code natif (pilote, WMI) ne peut pas être interrompu : l'espace est abandonné (son fil
   reste occupé jusqu'à la fermeture de l'application) et `CloseAsync` est demandé à la fin.
3. Annulation (« Annuler la tâche ») : détectée par la minuterie de l'autotest (tâche disparue sans `-ALaFin`) ;
   rapport partiel écrit. `catch` ne doit pas intercepter `PipelineStoppedException` (relancée explicitement).
4. Tests d'interface : les erreurs non bloquantes sont captées par `& $fonction ... 2>&1` ; les erreurs d'affichage
   (rendu d'un onglet) ne sont visibles que par la ligne « Erreur inattendue » du journal (contrôle final).
5. L'appel natif du mode Xbox (Get-XbmEtatBrut) a lieu jusqu'à quatre fois (ouvertures d'onglets, puis X1 ; voir section 8).
   S'il fermait l'application, le fichier de rapport en cours l'indique (dernière ligne « EN COURS ») et le témoin
   désactive la lecture aux lancements suivants (comportement prévu par le module console).
6. Masquage des comptes : heuristique (chemins `\Users\...`, nom de session et du compte administrateur).
7. `Invoke-WebRequest -UseBasicParsing` : lecture du corps d'une réponse d'erreur par `GetResponseStream()` (usage
   courant en 5.1, non essayé). En-têtes recopiés : Server, Content-Type, CF-RAY, Retry-After.
8. Types C# attendus : repérés grâce aux commentaires `# ===== module X : définitions C# =====` que l'assembleur
   insère ; si ce format change, tous les types sont attribués au module « base » (contrôle C1 inchangé).
9. Le chargement des onglets s'exécute tel quel : si un module ajoute un jour une écriture dans son bloc
   `$script:InitOnglets`, l'autotest l'exécutera comme le ferait l'ouverture de l'onglet par l'utilisateur.

## 6. Demandes à l'agent principal

1. LISEZMOI, section Maintenance (proposition) :
   « Autotest de l'Optimiseur (onglet Maintenance) : vérifie en 1 à 3 minutes, sans rien modifier, que chaque
   fonction de lecture de l'application fonctionne sur votre console (onglets, bilan, jeux, mesure, réseau ; tests
   Internet facultatifs). Le rapport est enregistré dans C:\ProgramData\OptimiseurPC\autotest ; « Copier le
   rapport » le met dans le presse-papiers pour l'envoyer au développeur. Les noms de compte y sont masqués. »
2. `src/nouveautes.txt` (si une version est publiée avec ce module) :
   « - Maintenance : autotest en lecture seule, avec rapport à envoyer au développeur (bouton « Copier le rapport »). »
3. Tableau de bord, carte « À savoir » (facultatif) : « En cas de problème, lancez l'autotest (onglet Maintenance) et
   envoyez son rapport. »
4. `GUIDE_DEV.md`, tableau des préfixes : ajouter la ligne `autotest | …Auto… | …Auto…` et la carte du module dans
   la liste des fichiers `xaml_cartes_maintenance.xml`.
5. Règle à rappeler aux modules : un bloc `$script:InitOnglets` doit rester en lecture seule (l'autotest l'exécute).
6. Facultatif : une fonction de la base `Get-FinJournal` éviterait que le relevé technique et l'autotest lisent
   chacun le journal à leur façon.

## 7. Contrôles

- `assembler.py --out /tmp/verif_autotest.ps1` puis `controle.py` : RÉSULTAT : OK (tous modules, y compris la version
  en cours du module mesure).
- `assembler.py --modules autotest` puis `controle.py` : RÉSULTAT : OK.
- Fonctions sans définition signalées pour le module seul : toutes appartiennent aux autres modules. Dans
  l'assemblage complet, aucune ne vient de ce module (`Get-AuthenticodeSignature`, cmdlet native, vient du module
  mesure).
- Simulation en Python, sur le script assemblé, des analyses de texte de l'autotest : types C# par module, ligne de
  `$CodeCommun = @'` et correspondance ligne à ligne du code commun, absence de fonction définie deux fois.

## 8. Corrections après la vérification indépendante (27/11/2026)
- Test M9 ajouté (81 tests, 85 avec Internet) : aller-retour JSON et statistiques d'images de l'essai avant / après sur des
  données de synthèse ; seule écriture : un sous-dossier temporaire du dossier autotest, supprimé à la fin.
- E8 : SHA-256 calculé par .NET (Get-FileHash peut manquer dans un espace créé par CreateDefault()).
- Nom du PC ajouté aux masques du rapport ; plus de ScrollIntoView (la page Maintenance ne défile plus pendant l'autotest).
- Fin de la tâche de fond : fermeture des espaces par appels de méthodes en tête du bloc finally.
- L'appel natif du mode Xbox peut avoir lieu jusqu'à 4 fois pendant un autotest (test X1 et ouvertures d'onglets), pas 2.

## 9. Refonte 1.6 (27/11/2026, agent développeur 3) : carte simple, thème sombre, lancement depuis la page Aide

### Fonction de lancement pour la page Aide (agent principal)

`Start-AutoTestDepuisAide` (ui.ps1), sans paramètre :
1. affiche l'onglet Maintenance et amène la carte de l'autotest à l'écran (`Select-AutoMaintenance`, mise en page, `Show-AutoCarte`) ;
2. appelle `Start-Autotest` (inchangée : même nom, même signature, mêmes refus si l'autotest ou une autre tâche est en cours) ;
3. renvoie `$true` si l'autotest vient de démarrer, `$false` sinon (un message a alors expliqué pourquoi). Aucune autre sortie.

Exemple dans un gestionnaire de la base : `$UI.BtnAideAutotest.Add_Click({ Invoke-Securise { [void](Start-AutoTestDepuisAide) } })`.
Le dernier résultat simple est lisible dans `$script:AutoResultatSimple` : `@{ Niveau ('Info' | 'Ok' | 'Attention' | 'Alerte');
Titre; Conseil; Fichier; Date }`, `$null` tant qu'aucun autotest n'a été lancé pendant la séance (par exemple pour afficher
« Dernier autotest : tout fonctionne » sur la page Aide). Note : pendant l'autotest, chaque onglet principal s'ouvre un instant,
puis l'autotest revient de lui-même sur Maintenance (comportement inchangé).

### Carte « Autotest de l'Optimiseur » (xaml_cartes_maintenance.xml)

Dans l'ordre : titre avec icône ; « L'autotest vérifie que tout fonctionne sur votre console. Il ne change rien. Ensuite,
envoyez le rapport au développeur. » ; grand bouton `BtnAutoLancer` (52 points de haut) ; durée ; **résultat global en mots
simples** (nouveaux `BrdAutoResultat`, `TxtAutoResultatIcone`, `TxtAutoResultat`, `TxtAutoResultatConseil`, masqués jusqu'au
premier lancement) ; ligne d'avancement `TxtAutoEtat` et barre `BarAuto` ; boutons secondaires « Copier le rapport » et
« Ouvrir le dossier des rapports » ; puis, repliés : « Voir le détail des tests » (grille `GrilleAuto` et `TxtAutoDetail`) et
« Pour aller plus loin » (ce qui est vérifié et écrit, confidentialité, case `ChkAutoInternet`). Tous les x:Name d'origine
sont conservés ; le contrôle « Contrôles nommés de la fenêtre » les retrouve (les noms d'un `Expander` replié sont créés au
chargement).

Résultat global (`Get-AutoResultatFinal`, d'après les comptes existants ; aucun statut ni test modifié) :
- en cours : « Vérification en cours… » (Info) ;
- aucun échec ni avertissement : « Tout fonctionne. » (Ok) ;
- avertissements seulement : « Pas de panne, mais N point(s) à vérifier : envoyez le rapport. » (Attention) ;
- au moins un échec : « N problème(s) trouvé(s) : envoyez le rapport. », avec les points à vérifier en conseil (Alerte) ;
- interrompu ou finalisation impossible : « L'autotest s'est arrêté avant la fin. » / « … n'a pas pu se terminer. » (Alerte).
La ligne `TxtAutoEtat` garde le détail chiffré (réussis, échecs, avertissements, non applicables) et le chemin du rapport.

### Ajouts (aucun renommage, logique des tests inchangée)

- Fonctions : `Set-AutoResultatSimple`, `Get-AutoResultatFinal`, `Format-AutoNombre`, `Start-AutoTestDepuisAide`.
- Variable : `$script:AutoResultatSimple` (globales.ps1).
- Style local `AutoZoneLecture` (zone de texte en lecture seule du thème sombre), dans `BrdAuto.Resources`.
- `codecommun.ps1` n'a pas changé : libellés des tests et règles de statut identiques.

### Couleurs

Zéro couleur écrite en dur (`python3 -I outils/couleurs.py src/autotest` : 0). `Set-AutoTexteEtat` prend un nom de couleur
du thème (défaut `TexteSecondaire`) et passe par `Get-Pinceau` (un code « #RRGGBB » reste accepté) ; fin : `Ok`, `Attention`,
`Alerte`. Lignes de la grille : `PinceauAlerte` (échec), `PinceauAttention` (avertissement), `PinceauTexteDiscret` (non
applicable). Barre de progression : `PinceauAccent` sur `PinceauSaisie`.

### Tactile

Bouton principal de 52 points, autres boutons et case de 40 points, lignes de la grille de 40 points (32 auparavant).

### Points incertains (refonte)

1. Icônes Segoe Fluent Icons / MDL2 : E9D9 (titre), E946 (info), E73E (coche), E7BA (avertissement), E783 (erreur).
2. `Start-AutoTestDepuisAide` : si la base masque l'onglet Maintenance en mode simple, la sélection reste possible
   (`SelectedItem`) mais la carte peut ne pas être visible ; dans ce cas, appeler la fonction quand même : l'autotest
   tourne normalement et son résultat reste dans `$script:AutoResultatSimple`.

### Demandes à l'agent principal

1. Page Aide : appeler `Start-AutoTestDepuisAide` (voir ci-dessus) ; facultatif : afficher `$script:AutoResultatSimple.Titre`.
2. Texte de la base (ligne « En cas de problème : onglet Maintenance, carte « Autotest de l'Optimiseur » : « Lancer
   l'autotest », puis « Copier le rapport » ») : toujours exact ; le bouton « Ouvrir le dossier » s'appelle désormais
   « Ouvrir le dossier des rapports ».
3. Styles implicites sombres (`CheckBox`, `DataGridColumnHeader`, en-tête d'`Expander` de 40 points) : voir les NOTES des
   modules Mesure et Réseau.

## 10. Version 1.6
- Test d'interface ajouté : « Thème graphique chargé en entier » (lit `$script:ErreurTheme`, posé par la base quand le
  thème a dû être rechargé sans ses modèles graphiques). Total : 82 tests, 86 avec Internet.
