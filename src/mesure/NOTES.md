# Module Mesure – notes de l'agent n° 2 (version 1.3)

## 1. Ce qui est fait

Nouvel onglet principal « Mesure » (`OngletMesure`, chargé à sa première ouverture par
`$script:InitOnglets['OngletMesure'] = { Initialize-MesOnglet }`), six sous-onglets :

| Sous-onglet | Proposition | Contenu |
|---|---|---|
| Relevé technique | C1 | Tâche de fond : `C:\ProgramData\OptimiseurPC\releves\releve_<date>_<heure>.txt` (UTF-8), 27 blocs indépendants (try/catch par bloc dans `Add-RelBloc`), chacun titré et repéré par les numéros d'essai [essai n] ; dernier bloc = questions à compléter à la main (essais 1, 2, 3, 5, 7, 8, 11, 12, 13, 16, 19). Boutons « Ouvrir le dossier », « Copier le chemin ». |
| Session | C3 | Relevé toutes les 2 s (tâche de fond, drapeau `$Sync.MesArret`, arrêt automatique à 4 h), CSV culture invariante dans `mesures\session_*.csv`, affichage en direct, résumé (médiane, maximum, durée au-dessus de 85 °C, dérive 10 premières minutes / suite), comparaison de deux sessions (médiane, maximum, écart %). |
| Images par seconde | C4, E2 | Protocole ; assistant AMD Software (sans clavier) et « Analyser le dernier journal » (séparateur et colonnes détectés par leur nom, moyenne, 1 % bas, températures, puissances ; en-tête affiché si non reconnu) ; PresentMon facultatif (actif seulement si `outils\PresentMon*.exe` existe), capture en tâche de fond, analyse `MsBetweenPresents` ou `FrameTime` ; liste des passes avec médiane de trois. |
| Diagnostic | C5 | Rapports powercfg batterie (14 j), énergie (60 s, tâche), veille → `rapports\` puis ouverts ; santé des disques (Get-PhysicalDisk + Get-StorageReliabilityCounter) ; TRIM (chiffres seuls) ; événement 100 (10 derniers démarrages). |
| Chargeur et stockage | C7, C8, E5 | Vérification du chargeur (BatteryStatus toutes les 10 s pendant 3 min, verdict, décharges brèves tolérées, traces `mesures\chargeur_*.csv` et `chargeur.txt`) ; tableau des lecteurs (type, bus, système de fichiers, taille, libre, jeux de `$script:JeuxDetectes`, avis, alerte carte amovible non NTFS) ; test de débit 256 Mo écrit puis relu sans cache (C#, `FILE_FLAG_NO_BUFFERING`, tampon aligné), supprimé dans un `finally`, refus si moins de 1,25 Go libres, avertissement d'usure, repère 97 Mo/s. |
| Capteurs ASUS | E1 | Désactivé par défaut ; case mémorisée dans `C:\ProgramData\OptimiseurPC\mesure_reglages.json` ; confirmation avec avertissement ; lecture (tâche de fond) de 7 identifiants par `\\.\ATKACPI`, IOCTL 0x0022240C, méthode DSTS seulement ; valeur = entier lu − 65536 ; chaque ligne « à comparer au moniteur du Command Center » ; périphérique absent ou lecture refusée : message, aucune exception. La méthode d'écriture DEVS n'existe pas dans le code. |

Fichiers : `csharp.ps1` (3 types C# indépendants : `AsusAcpi`/`AsusLecture`, `StoDebit`, `RelModeXbox`,
chacun compilé dans son propre try/catch), `globales.ps1`, `codecommun.ps1` (en-tête des noms non vérifiés,
utilitaires, ASUS, relevé) qui inclut `releve_blocs.ps1`, `mesure_session.ps1`, `mesure_fps.ps1`,
`diag_stockage.ps1` par `#@@INCLURE:…@@`, `xaml_onglet_mesure.xml`, `ui.ps1`, `handlers.ps1`.

Contrôles : `assembler.py --modules mesure` puis `controle.py` → **RÉSULTAT : OK** ; tous modules présents → OK.
Avertissement « fonctions sans définition » : `New-CimSession`, `New-CimSessionOption`, `Remove-CimSession` sont des
commandes natives (module CimCmdlets de Windows PowerShell 5.1) ; `Add-Lignes`, `Get-XbmEtat` ne viennent pas de ce module.

## 2. Choix et écarts à connaître

- Un `ScrollViewer` par sous-onglet (et non autour du `TabControl` interne) pour éviter deux défilements imbriqués.
- Paramètre `-Bas1` renommé `-BasUnPourCent` : l'analyseur tree-sitter prend un paramètre finissant par un chiffre
  pour une redirection (`1>`). Construction valide en PowerShell, simplifiée comme le demande le guide.
- La minuterie d'affichage en direct (`DispatcherTimer`, 1 s) appelle `Update-MesDirect`, dont tout le corps est
  dans un try/catch : pas d'`Invoke-Securise` ici, qui ouvrirait une boîte de message à chaque seconde en cas
  d'erreur. Elle détecte aussi la fin d'une mesure annulée (« Annuler la tâche » n'exécute pas `-ALaFin`) et le
  résumé est alors calculé sur les relevés déjà enregistrés. « Terminer » remet l'interface en état si la tâche n'existe plus.
- Résumé de fin de session calculé dans la tâche ; comparaison de sessions, analyse du journal AMD, TRIM et
  durées de démarrage dans le fil de l'interface (lecture de fichiers ou commande rapide) pour rester utilisables
  pendant une mesure. Toute lecture matérielle (CIM, batterie, disques, ASUS, débit) passe par une tâche de fond.
- Sortie de `netsh wlan show interfaces` recopiée brute mais avec le nom du réseau (repéré par le mot technique
  SSID) et les adresses physiques masqués ; propriétés « serial », « UniqueID », « NetworkAddress » jamais recopiées ;
  noms des profils remplacés par `<profil n>`, SID par `<SID de la session>`.
- Les clés HKCU sont lues pour le compte administrateur ET, si le SID de la session est connu, sous
  `HKEY_USERS\<SID>` (essai 18). Les dossiers AMD et D3DSCache sont lus pour tous les profils de `C:\Users`.
- Occupation 3D : somme des moteurs `engtype_3D` de tous les processus, plafonnée à 100 % (pas de filtre par PID).
- Écart « non significatif » sous 3 % appliqué à toutes les lignes de la comparaison (règle du protocole fps).
- Ouverture de `\\.\ATKACPI` : d'abord en lecture seule, puis en lecture-écriture du descripteur comme G-Helper si
  le pilote refuse (cela n'écrit rien dans le matériel ; seule DSTS est envoyée).
- PresentMon : options vérifiées dans le README officiel de l'application console (26/11/2026) :
  `--process_name --output_file --timed --terminate_after_timed --no_console_stats --stop_existing_session
  --session_name --terminate_on_proc_exit` ; arrêt forcé suivi de `--terminate_existing_session`. Pas de
  `--v1_metrics` (la colonne `MsBetweenPresents` existe en v2). Le README ne dit rien des droits requis.

## 3. Hypothèses non vérifiées (regroupées en tête de `codecommun.ps1` quand ce sont des noms)

1. Classes CIM : `Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine` (`UtilizationPercentage`),
   `…_GPUAdapterMemory` (`DedicatedUsage`, `SharedUsage`), `Win32_PerfFormattedData_Counters_ThermalZoneInformation`
   (`Temperature` en K, `HighPrecisionTemperature` en dixièmes de K, `PercentPassiveLimit`, `ThrottleReasons`),
   `Win32_PerfFormattedData_Counters_ProcessorInformation` (`PercentProcessorPerformance`, `ProcessorFrequency`).
   Repli prévu : requête sans `HighPrecisionTemperature`, processeur par `Win32_PerfFormattedData_PerfOS_Processor`.
2. `root\wmi\BatteryStatus` en mW / mWh / mV ; valeurs hors [0 ; 1 000 000] ignorées.
3. Session CIM locale : `New-CimSession` avec l'option DCOM, puis sans option, puis requêtes directes.
4. Fréquence processeur estimée = `ProcessorFrequency` × `PercentProcessorPerformance` / 100.
5. Mémoire graphique : somme des instances `GPUAdapterMemory` (une instance NPU éventuelle pourrait s'ajouter).
6. ASUS : disposition du tampon (méthode, longueur 8, identifiant, mot nul ; réponse entier signé sur 4 octets),
   unité des ventilateurs (centaines de tr/min ?), lecture des limites de puissance par DSTS (non attestée : la
   valeur est affichée « non exposée » si elle sort de 1 à 100 W), correspondance des modes 0 à 4 (G-Helper,
   portables) avec ceux d'Armoury Crate SE.
7. Journal AMD : dossier `AppData\Local\AMD\CN`, fichiers `.csv`, noms de colonnes (« Frame Rate », « Frame Time »,
   « 99th% FPS » d'après l'article DH3-038, libellés de l'interface en anglais).
8. `IsGamingFullScreenExperienceActive` (api-ms-win-gaming-experience-l1-1-0), valeur lue sur un octet.
9. Événement 100 : champs `BootTime`, `MainPathBootTime`, `BootPostBootTime` (ms).
10. Champ `Lecteur` de `$script:JeuxDetectes` : format inconnu ; lettre cherchée sous la forme `X:` ou `X`, sinon tirée de `Dossier`.
11. Classe de bus des cartes : SD (12), MMC (13) ou USB (7) ; type `Removable` de `[IO.DriveInfo]`.

## 4. Essais à faire sur la console

1. Créer un relevé technique (sur secteur, AMD Software ouvert une fois, option ASUS activée si l'utilisateur
   l'accepte) et me l'envoyer complété : il couvre les 19 essais de la vérification, section 5.
2. Session de 15 minutes en jeu : fichier CSV non vide, colonnes présentes, durée d'un relevé (< 2 s), absence de
   saccade avec l'option ASUS (lecture toutes les 6 s), « Terminer » et « Annuler la tâche » tous deux propres.
3. Zones thermiques et capteur ASUS comparés au moniteur du Command Center (écart, valeurs aberrantes).
4. Journal AMD : démarrage au doigt, fichier trouvé, colonnes reconnues ; sinon envoyer l'en-tête.
5. Vérification du chargeur avec le chargeur d'origine en Turbo, puis avec un chargeur plus faible si disponible.
6. Test de débit sur le SSD et la carte microSD ; présence et suppression du fichier temporaire après annulation.
7. Rapports batterie, énergie, veille : fichiers produits et ouverts.
8. Capteurs ASUS : présence du périphérique, valeurs plausibles, aucune erreur si le pilote refuse.
9. PresentMon (si l'utilisateur dépose l'exécutable) : capture de 60 s, CSV produit, résultat affiché.

## 5. Lignes à ajouter au LISEZMOI

- Onglet Mesure (lecture seule) : relevé technique à envoyer au développeur, mesure d'une session de jeu et
  comparaison de deux sessions, images par seconde (journal d'AMD Software ; PresentMon seulement si vous déposez
  vous-même l'exécutable dans `C:\ProgramData\OptimiseurPC\outils`), rapports Windows, santé du SSD, TRIM, durée
  des démarrages, vérification du chargeur, lecteurs et débit, capteurs ASUS (expérimental, désactivé par défaut).
- Fichiers créés : `C:\ProgramData\OptimiseurPC\releves`, `mesures`, `rapports`, `outils`, `mesure_reglages.json`.
  Le test de débit écrit un fichier temporaire de 256 Mo à la racine du lecteur choisi et le supprime aussitôt.
- Une seule tâche de fond à la fois : pendant la mesure d'une session, les autres fonctions en arrière-plan attendent.
- Les températures des « zones thermiques » et les valeurs ASUS sont à valider : comparez-les au moniteur du Command Center.
- Rien n'est écrit dans le matériel ; l'option Capteurs ASUS ne fait que des lectures (interface non documentée par ASUS).
