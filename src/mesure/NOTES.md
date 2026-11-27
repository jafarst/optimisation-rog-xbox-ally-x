# Module Mesure – notes de l'agent n° 2 (version 1.3, complétée : essai avant / après, téléchargement de PresentMon)

> Refonte 1.6 (interface simple, thème sombre) : voir la section 11. Les fonctions décrites dans les sections 1 à 10 sont inchangées.

## 1. Ce qui est fait

Nouvel onglet principal « Mesure » (`OngletMesure`, chargé à sa première ouverture par
`$script:InitOnglets['OngletMesure'] = { Initialize-MesOnglet }`), sept sous-onglets :

| Sous-onglet | Proposition | Contenu |
|---|---|---|
| Relevé technique | C1 | Tâche de fond : `C:\ProgramData\OptimiseurPC\releves\releve_<date>_<heure>.txt` (UTF-8), 27 blocs indépendants (try/catch par bloc dans `Add-RelBloc`), chacun titré et repéré par les numéros d'essai [essai n] ; dernier bloc = questions à compléter à la main (essais 1, 2, 3, 5, 7, 8, 11, 12, 13, 16, 19). Boutons « Ouvrir le dossier », « Copier le chemin ». |
| Session | C3 | Relevé toutes les 2 s (tâche de fond, drapeau `$Sync.MesArret`, arrêt automatique à 4 h), CSV culture invariante dans `mesures\session_*.csv`, affichage en direct, résumé (médiane, maximum, durée au-dessus de 85 °C, dérive 10 premières minutes / suite), comparaison de deux sessions (médiane, maximum, écart %). |
| Avant / après | demande utilisateur | Assistant pas à pas pour comparer n'importe quel changement fait par l'utilisateur (l'application ne modifie rien) : passages Avant / Après d'une durée fixe (capteurs + images par seconde par PresentMon si présent), chauffe exclue, statistiques, verdict tenant compte du bruit, historique JSON dans `essais\`, « Copier le résultat ». Détail en section 6. |
| Images par seconde | C4, E2 | Protocole ; assistant AMD Software (sans clavier) et « Analyser le dernier journal » (séparateur et colonnes détectés par leur nom, moyenne, 1 % bas, températures, puissances ; en-tête affiché si non reconnu) ; PresentMon facultatif (actif seulement si `outils\PresentMon*.exe` existe ; bouton « Télécharger PresentMon (Intel) », section 7), capture en tâche de fond, analyse `MsBetweenPresents` ou `FrameTime` ; liste des passes avec médiane de trois. |
| Diagnostic | C5 | Rapports powercfg batterie (14 j), énergie (60 s, tâche), veille → `rapports\` puis ouverts ; santé des disques (Get-PhysicalDisk + Get-StorageReliabilityCounter) ; TRIM (chiffres seuls) ; événement 100 (10 derniers démarrages). |
| Chargeur et stockage | C7, C8, E5 | Vérification du chargeur (BatteryStatus toutes les 10 s pendant 3 min, verdict, décharges brèves tolérées, traces `mesures\chargeur_*.csv` et `chargeur.txt`) ; tableau des lecteurs (type, bus, système de fichiers, taille, libre, jeux de `$script:JeuxDetectes`, avis, alerte carte amovible non NTFS) ; test de débit 256 Mo écrit puis relu sans cache (C#, `FILE_FLAG_NO_BUFFERING`, tampon aligné), supprimé dans un `finally`, refus si moins de 1,25 Go libres, avertissement d'usure, repère 97 Mo/s. |
| Capteurs ASUS | E1 | Désactivé par défaut ; case mémorisée dans `C:\ProgramData\OptimiseurPC\mesure_reglages.json` ; confirmation avec avertissement ; lecture (tâche de fond) de 7 identifiants par `\\.\ATKACPI`, IOCTL 0x0022240C, méthode DSTS seulement ; valeur = entier lu − 65536 ; chaque ligne « à comparer au moniteur du Command Center » ; périphérique absent ou lecture refusée : message, aucune exception. La méthode d'écriture DEVS n'existe pas dans le code. |

Fichiers : `csharp.ps1` (3 types C# indépendants : `AsusAcpi`/`AsusLecture`, `StoDebit`, `RelModeXbox`,
chacun compilé dans son propre try/catch), `globales.ps1`, `codecommun.ps1` (en-tête des noms non vérifiés,
utilitaires, ASUS, relevé) qui inclut `releve_blocs.ps1`, `mesure_session.ps1`, `mesure_fps.ps1`, `mesure_essai.ps1`,
`diag_stockage.ps1` par `#@@INCLURE:…@@`, `xaml_onglet_mesure.xml`, `ui.ps1` (qui inclut `ui_essai.ps1`), `handlers.ps1`.

Contrôles (27/11/2026) : `assembler.py --modules mesure` puis `controle.py` → **RÉSULTAT : OK** ;
`--modules jeux,console,mesure,reseau` → **RÉSULTAT : OK**. Avertissement « fonctions sans définition » :
`New-CimSession`, `New-CimSessionOption`, `Remove-CimSession` (module CimCmdlets) et `Get-AuthenticodeSignature`
(module Microsoft.PowerShell.Security, chargé par `InitialSessionState.CreateDefault()` dans les tâches) sont des
commandes natives de Windows PowerShell 5.1 ; `Add-Lignes`, `Get-XbmEtat`, `Get-XbmEtatBrut` viennent du module console,
`Get-Jeux`, `Invoke-RestMethod` (native) du module jeux, `Get-AppxPackageManifest`, `Get-BitsTransfer`,
`Get-DeliveryOptimizationStatus`, `Get-NetAdapterStatistics` du module reseau.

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
- PresentMon : options vérifiées le 27/11/2026 pour la version 2.6.0 (README et code source de l'étiquette v2.6.0,
  voir section 7) : `--process_name --output_file --timed --terminate_after_timed --no_console_stats
  --stop_existing_session --session_name --terminate_on_proc_exit` ; arrêt forcé suivi de `--terminate_existing_session`.
  Pas de `--v1_metrics` (la colonne `MsBetweenPresents` est écrite par défaut en 2.6.0). Droits : administrateur ou
  groupe « Performance Log Users » (message d'erreur du code source) ; l'Optimiseur tourne en administrateur.
- Défilement au doigt : `PanningMode="VerticalFirst"` ajouté aux `ScrollViewer` des sept sous-onglets (la base n'en
  règle aucun ; sans lui, WPF ne fait pas défiler un `ScrollViewer` au toucher). À valider sur la console.
- `Update-MesListeProcessus` accepte un paramètre facultatif `-Combo` (liste à remplir, par défaut celle de PresentMon) ;
  `Update-MesPresentMon` met aussi à jour l'état PresentMon de l'essai ; `Initialize-MesOnglet` appelle `Initialize-MesEssai`
  en dernier, dans un try/catch. Aucune fonction existante renommée ou supprimée, aucune signature changée autrement.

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
9. PresentMon : capture de 60 s, CSV produit, résultat affiché.
10. Téléchargement de PresentMon : bouton, confirmation, fichier `outils\PresentMon-2.6.0-x64.exe` présent après coup,
    message « téléchargé et vérifié » ; `Get-AuthenticodeSignature` renvoie bien `Valid` et un sujet contenant
    `O=Intel Corporation` (relevé hors console : `CN=Intel Corporation, O=Intel Corporation, S=California, C=US`, émetteur
    Sectigo Public Code Signing CA R36). Essayer aussi sans réseau : message clair, aucun fichier gardé.
11. Essai avant / après complet sur un jeu, sur batterie : A, B, A, B de 180 s ; son de fin entendu dans le jeu ;
    fermer l'application entre A et B, la rouvrir : l'essai et ses passages sont rouverts ; « Copier le résultat ».
    Même essai sur secteur : « non mesurable sur secteur » ; sans PresentMon : verdict sur consommation et températures.
12. Pendant un passage : « Arrêter le passage » (passage marqué interrompu, PresentMon arrêté proprement, CSV complet),
    « Annuler la tâche » (passage non enregistré, aucune session `OptimiseurPC_Essai` laissée ouverte :
    `logman query -ets` ne doit pas la lister), fermeture du jeu pendant le passage (arrêt dans les 10 s).
13. Débit de décharge de la batterie (`BatteryStatus.DischargeRate`) : fréquence de mise à jour, cohérence avec la
    colonne de contrôle « puissance par la capacité » du passage (champ `PuissanceCapaciteW` du JSON).
14. Défilement au doigt des sous-onglets (`PanningMode`), cases à cocher du tableau des passages au doigt, clavier
    tactile qui s'ouvre dans les champs « Nom », « Avant », « Après ».

## 5. Lignes à ajouter au LISEZMOI

- Onglet Mesure (lecture seule) : relevé technique à envoyer au développeur, mesure d'une session de jeu et
  comparaison de deux sessions, essai « Avant / après » (vous appliquez vous-même un changement, l'Optimiseur mesure
  et compare), images par seconde (journal d'AMD Software ; PresentMon, outil gratuit d'Intel, téléchargé seulement
  sur votre demande et vérifié, ou déposé par vous dans `C:\ProgramData\OptimiseurPC\outils`), rapports Windows,
  santé du SSD, TRIM, durée des démarrages, vérification du chargeur, lecteurs et débit, capteurs ASUS (expérimental,
  désactivé par défaut).
- Fichiers créés : `C:\ProgramData\OptimiseurPC\releves`, `mesures`, `rapports`, `outils`, `essais`, `mesure_reglages.json`.
  Le test de débit écrit un fichier temporaire de 256 Mo à la racine du lecteur choisi et le supprime aussitôt.
- Essai avant / après : faites tout l'essai soit sur batterie (la consommation est alors mesurée), soit sur secteur
  (elle ne l'est pas), sans changer entre les passages ; au moins deux passages par état si possible (A, B, A, B).
- Internet : le bouton « Télécharger PresentMon (Intel) » télécharge, après confirmation, un seul fichier d'environ
  1 Mo depuis GitHub (dépôt officiel GameTechDev/PresentMon, version 2.6.0), vérifié par sa taille, son empreinte
  SHA-256 et la signature d'Intel. Rien n'est installé ; pour le retirer, supprimez le fichier du dossier `outils`.
- Une seule tâche de fond à la fois : pendant la mesure d'une session, les autres fonctions en arrière-plan attendent.
- Les températures des « zones thermiques » et les valeurs ASUS sont à valider : comparez-les au moniteur du Command Center.
- Rien n'est écrit dans le matériel ; l'option Capteurs ASUS ne fait que des lectures (interface non documentée par ASUS).

## 6. Essai « Avant / après » (sous-onglet ajouté le 27/11/2026)

### Fonctions ajoutées

Code commun (`mesure_essai.ps1`, utilisable dans l'interface et dans les tâches) :

| Fonction | Rôle |
|---|---|
| `Invoke-MesPassageEssai -Entree` | Tâche d'un passage : capteurs toutes les 2 s (`Initialize-MesDispo`, `Get-MesEchantillon`, même CSV que la session) et PresentMon en processus enfant pour la même durée ; drapeau `$Sync.MesEssaiArret`, affichage `$Sync.MesEssaiDirect` ; son système à la fin ; écrit `passage_NN.json`. |
| `Get-MesStatsCapteurs -Fichier -Chauffe` | Statistiques des capteurs hors chauffe (températures, charges, consommation sur batterie, état du chargeur). |
| `Get-MesStatsImages -Fichier -Processus -Chauffe` | Statistiques d'un CSV PresentMon hors chauffe (images par seconde, 1 % et 0,1 % bas, temps d'image). `Get-MesAnalysePresentMon` est inchangée. |
| `Get-MesVerdictEssai -Passages` | Comparaison : une ligne par mesure, phrase, compléments, fragilités, niveau (`ok`, `attention`, `neutre`). |
| `Get-MesFragilitesEssai`, `Get-MesMoyenneEcartType`, `Get-MesValeursPassages`, `Format-MesSigneEssai`, `Format-MesPctEssai`, `Format-MesEcartEssai`, `Format-MesSeuilEssai` | Outils du verdict. |
| `Format-MesEssaiRapport -Essai [-Verdict]` | Texte complet (affiché et copié par « Copier le résultat »). |
| `New-MesEssaiVide`, `Read-MesEssai -Dossier`, `Save-MesEssai -Essai`, `Get-MesPassagePourFichier` | Lecture et écriture d'un essai. |
| `Save-MesJson`, `Read-MesJson`, `ConvertTo-MesJsonPropre`, `ConvertTo-MesTableJson`, `Get-MesNombreEssai` | JSON : NaN -> `null`, écriture par fichier temporaire, relecture en tables de hachage (décimaux -> double). |
| `Invoke-MesPresentMonArretSession`, `Stop-MesPresentMonProcessus` | Arrêt propre de PresentMon (fermeture de la session de trace nommée, puis arrêt forcé en dernier recours). |
| `Invoke-MesTelechargementPresentMon -Entree`, `Get-MesSha256` | Téléchargement vérifié (section 7). |

Interface (`ui_essai.ps1`) : `Initialize-MesEssai`, `Initialize-MesEssaiCombos`, `Get-MesDossiersEssais`, `New-MesEssaiDefaut`,
`Set-MesEssaiFormulaire`, `Read-MesEssaiFormulaire`, `Save-MesEssaiCourant`, `Get-MesEssaiProchainNumero`, `Get-MesEssaiSecteur`,
`Format-MesEssaiSecteur`, `Get-MesEssaiDernierPassage`, `Start-MesEssaiPassage -Etat 'Avant'|'Apres'`, `Stop-MesEssaiPassage`,
`Update-MesEssaiDirect` (minuterie 1 s, détecte aussi « Annuler la tâche »), `Complete-MesEssaiPassage`, `Update-MesEssaiBoutons`,
`Update-MesEssaiEtape`, `Update-MesEssaiAffichage`, `Update-MesEssaiPm`, `Switch-MesEssaiExclusion`, `Copy-MesEssaiResultat`,
`Open-MesEssaiDossier`, `Update-MesEssaiListe`, `Open-MesEssaiChoisi`, `New-MesEssaiFormulaire`, `Start-MesTelechargementPresentMon`,
`Show-MesTelechargementPresentMon`, `Get-MesComboValeur`, `Set-MesComboValeur`. Contrôles : préfixe `…MesEssai…`, plus `BtnMesPmTelecharger`.

### Déroulement

1. Jeu (liste des processus à fenêtre, réutilisée) et description « Avant » / « Après » ; durée 120, 180 (défaut) ou 300 s ;
   chauffe exclue 30, 45 (défaut) ou 60 s. Durée et chauffe sont figées dès le premier passage.
2. Protocole affiché en permanence et rappelé dans la confirmation de chaque passage (réglage qui doit être en place,
   jeu lancé ou non, état actuel du chargeur lu par `SystemParameters.PowerLineStatus`, alerte s'il diffère du passage précédent).
3. Un passage = UNE tâche de fond (`Passage d'un essai avant / après`). L'essai est créé sur le disque au premier passage.
4. Fin : son `SystemSounds.Asterisk`, texte d'état en couleur, prochaine étape proposée (appliquer le changement, alterner A, B, A, B).
5. Comparaison recalculée après chaque passage. Un passage peut être écarté ou réintégré (cases du tableau, rien n'est supprimé).
6. Fermeture de l'application, du jeu ou redémarrage entre deux passages : chaque passage est déjà dans `passage_NN.json` ;
   à la réouverture de l'onglet, le dernier essai (dossier le plus récemment modifié) est rouvert. Les autres : liste « Essais enregistrés ».
7. « Arrêter le passage » : arrêt propre, passage marqué interrompu (non enregistré s'il est arrêté pendant la chauffe).
   « Annuler la tâche » (barre d'état) : passage non enregistré (les CSV bruts restent, le numéro sera réutilisé).

### Statistiques d'un passage (hors chauffe)

- Images (PresentMon) : colonne `MsBetweenPresents` (sinon `FrameTime`), lignes dont `Application` = processus choisi
  (casse et « .exe » ignorés ; sinon toutes les lignes, avec une note), une seule chaîne d'échange (`SwapChainAddress` la plus
  active, les autres comme une superposition sont ignorées), images dont le temps (`TimeInMs`, `TimeInSeconds`, `CPUStartTime…`,
  sinon cumul des temps d'image) est inférieur à la chauffe exclues. Images par seconde moyennes = 1000 / temps d'image moyen
  (= images / durée) ; 1 % bas = 1000 / 99e centile des temps d'image ; 0,1 % bas = 1000 / 99,9e centile (seulement à partir
  de 1 000 images) ; centiles par interpolation linéaire (`Get-MesCentile`, même méthode que l'existant). Images affichées
  (`MsBetweenDisplayChange`, « NA » ignorés) calculées pour information, pas comparées.
- Capteurs (ce que `Get-MesEchantillon` fournit réellement) : température moyenne et maximale de la zone thermique la plus chaude
  (`ZoneMax_C`, à valider), capteur ASUS si l'option est active (`AsusTempCpu_C`, à valider), charge du processeur moyenne,
  occupation 3D moyenne du circuit graphique (tous processus, lue toutes les 10 s), mémoire disponible moyenne.
- Consommation : moyenne de `-Batterie_W` (débit de décharge de `BatteryStatus`, toute la console, écran compris) sur les
  relevés hors chauffe, SEULEMENT si aucun relevé de la fenêtre n'est sur secteur. Sur secteur : `PuissanceRaison = 'secteur'`,
  affiché « non mesurable sur secteur » ; aucune valeur n'est estimée. Contrôle indépendant : baisse de la capacité restante
  (mWh) / durée, si la fenêtre dure au moins 60 s (`PuissanceCapaciteW`, détail seulement). Images par watt = images par seconde
  moyennes / consommation, quand les deux existent.

### Règle de verdict (`Get-MesVerdictEssai`)

Pour chaque mesure : moyenne des passages Avant (A) et Après (B), passages écartés exclus ; écart = B − A, écart % = écart / |A|.
- Seuil fixe (toujours exigé) : images par seconde moyennes 3 %, 1 % bas 5 %, 0,1 % bas 10 %, temps d'image 3 %, images par watt 3 %,
  consommation 3 % ET 0,5 W, températures 2 °C, charge processeur et occupation graphique 5 points. Un écart égal au seuil compte
  (« écart < 3 % = pas de différence mesurable »), avec une tolérance de 1e-6 pour les erreurs d'arrondi.
- Bruit : dès qu'un état a au moins deux passages, l'écart doit en plus être STRICTEMENT supérieur à 2 fois l'écart type intra-état
  regroupé (racine de la somme des (n − 1)·s² des états ayant au moins deux passages, divisée par la somme des n − 1). Avec deux
  Avant et un Après, le bruit est donc estimé sur les seuls passages Avant.
- Phrase : « Après est plus (ou moins) fluide de 8 % (images par seconde moyennes), 1 % bas +12 %, consommation +2,1 W (+11 %),
  température max +3 °C. » (seules les mesures citées qui dépassent le seuil et le bruit) ; sinon « Pas de différence mesurable. »
  Les autres écarts sont listés dans « Écarts trop faibles pour conclure : … (raison) ». Sans images par seconde (PresentMon absent
  ou sans résultat dans un état), la phrase commence par « Sans images par seconde, le verdict ne porte que sur consommation et
  températures. » Ligne « Images par watt » quand les deux existent, sinon raison (secteur, débit non communiqué).
- Conclusion fragile (liste, niveau « attention ») : un seul passage dans un état ; durée mesurée hors chauffe < 90 s ; durées
  différentes de plus de 20 % ; chargeur branché pour certains passages et pas d'autres, ou changé pendant un passage ;
  processus différents ; jeu absent au début ou fermé pendant un passage ; passage interrompu ; images par seconde absentes
  pour une partie des passages ; moins de 1 000 images ; dispersion des images par seconde dans un état > 5 % de la moyenne.

### Format JSON (`C:\ProgramData\OptimiseurPC\essais\essai_<aaaa-MM-jj_HH-mm-ss>\`)

- `passage_NN.json` (écrit par la tâche à la fin du passage ; fait foi) : `Format` (1), `Numero`, `Etat` (`Avant` | `Apres`),
  `Debut`, `Fin` (ISO, heure locale), `DureeDemandeeS`, `DureeReelleS`, `ChauffeS`, `Processus`, `ProcessusTrouveDebut`, `PidDebut`,
  `ProcessusFerme`, `Interrompu`, `Raison`, `Exclu`, `FichierCapteurs`, `PresentMon` { `Utilise`, `Executable`, `Fichier`, `Code`,
  `Force`, `Note` }, `Remarques` [ ], `Stats` { `FpsMoy`, `Bas1`, `Bas01`, `TempsImageMs`, `FpsAffichees`, `Images`, `ImagesChauffe`,
  `DureeImagesS`, `ColonneImages`, `ChainesEchange`, `PuissanceW`, `PuissanceRaison` ('' | `secteur` | `non communiquée` | `absente`),
  `PuissanceReleves`, `PuissanceCapaciteW`, `ImagesParWatt`, `TempMoy`, `TempMax`, `AsusTempMoy`, `AsusTempMax`, `CpuMoy`, `GpuMoy`,
  `MemDispoMoyMo`, `Echantillons`, `EchantillonsTotal`, `SecteurDebut`, `SecteurFin`, `SecteurVariable` }. Valeur absente : `null`.
- `passage_NN_capteurs.csv` (même format que `session_*.csv`, culture invariante) et `passage_NN_presentmon.csv` (brut de PresentMon).
- `essai.json` (réécrit par l'interface) : `Format`, `Id`, `Nom`, `Cree`, `Modifie`, `Processus`, `Avant`, `Apres`, `DureeS`, `ChauffeS`,
  `VersionApplication`, `Note`, `Passages` (copie), `Verdict` { `Phrase`, `Complements`, `Fragilites`, `Niveau`, `AvecImages`, `NAvant`,
  `NApres`, `Regle`, `Lignes` [ { `Cle`, `NAvant`, `NApres`, `MoyenneAvant`, `MoyenneApres`, `EcartTypeAvant`, `EcartTypeApres`, `Ecart`,
  `EcartPct`, `EcartTypeRegroupe`, `Significatif`, `Raison` } ] }. À la lecture, les passages viennent des fichiers `passage_NN.json`.

### Tests faits ici (portage Python fidèle, hors dépôt : `/tmp/tests_essai/portage.py` et `tests.py`)

Tous réussis : CSV PresentMon 2.6.0 reconstruit d'après `CsvOutput.cpp` (en-tête par défaut, valeurs `NA`, deux chaînes d'échange,
un autre processus, chauffe de 30 s par `TimeInMs`) : nombre d'images, moyenne, 1 % et 0,1 % bas identiques à `numpy.percentile` ;
sans colonne de temps (cumul) ; en-têtes `--v1_metrics` (`msBetweenPresents`, `TimeInSeconds`) et `--v2_metrics` (`FrameTime`) ;
moins de 1 000 images ; capteurs sur batterie (20 W, contrôle par la capacité 19,99 W), sur secteur, chargeur branché en cours ;
verdict : un passage par état avec gain net (phrase complète), +2 % (pas de différence), bruit fort (+3,6 % mais 2 écarts types
= 7,6 img/s : pas de différence, dispersion signalée), plusieurs passages avec gain net (non fragile), sans PresentMon, sur secteur,
chargeur, processus, durée et interruption, passage écarté, 2 Avant + 1 Après, baisse de 10 %, seuil exact de 3 % et 2,9 %.
Non testé ici (pas de PowerShell) : JSON réel de Windows PowerShell 5.1, interface, PresentMon réel, téléchargement.

## 7. PresentMon 2.6.0

- Compatibilité vérifiée dans le clone officiel (étiquette v2.6.0) : `README-ConsoleApplication.md`, `PresentMon/CommandLine.cpp`
  (toutes les options utilisées existent, `--timed` démarre au début de l'enregistrement, `--terminate_after_timed` quitte à la fin),
  `PresentMon/CsvOutput.cpp`. Sans `--v1_metrics` ni `--v2_metrics`, la 2.6.0 écrit : `Application, ProcessID, SwapChainAddress,
  PresentRuntime, SyncInterval, PresentFlags, AllowsTearing, PresentMode, TimeInMs, MsBetweenSimulationStart, MsBetweenPresents,
  MsBetweenDisplayChange ('NA' si l'image n'est pas affichée), MsInPresentAPI, MsRenderPresentLatency, MsUntilDisplayed,
  CPUStartTimeInMs, MsBetweenAppStart, MsCPUBusy, MsCPUWait, MsGPU…, MsAnimationError, AnimationTime, MsFlipDelay, Ms…Latency`.
  Le README liste ces colonnes sans le suffixe d'unité du temps (`TimeInMs`) : c'est le code qui fait foi. `--v2_metrics` remplacerait
  `MsBetweenPresents` par `FrameTime` (géré) ; `--v1_metrics` l'écrit `msBetweenPresents` (géré par `Get-MesStatsImages`, insensible
  à la casse ; `Get-MesAnalysePresentMon`, inchangée, compare avec la casse exacte, ce qui suffit sans option). Aucune correction de la
  ligne de commande d'`Invoke-MesPresentMon` n'était nécessaire.
- `Application` = nom du fichier exécutable (ou `<unknown>` sans droits) ; `--process_name` compare sans casse ni extension.
- Le CSV n'est créé qu'à la première image du processus visé (`w,ccs=UTF-8`, donc avec BOM, lu correctement par `Read-MesLignesFichier`) :
  pas de fichier = aucune image vue (message en conséquence).
- Arrêt anticipé : fermer la session nommée (`--terminate_existing_session --session_name …`) fait quitter le PresentMon en cours
  proprement (`ProcessTrace` rend la main, puis `ExitMainThread`), CSV terminé ; arrêt forcé seulement après 30 s.
- Téléchargement (`Invoke-MesTelechargementPresentMon`, tâche de fond, sur confirmation, jamais automatique) : URL épinglée
  `https://github.com/GameTechDev/PresentMon/releases/download/v2.6.0/PresentMon-2.6.0-x64.exe` ; TLS 1.2 ajouté seulement si
  `SecurityProtocol` n'est ni `SystemDefault` (0) ni déjà porteur de Tls12 (comme `Find-RalPages`) ; `HttpWebRequest` (délais 30 s,
  5 redirections au plus, adresse finale en HTTPS exigée) ; écriture dans `outils\telechargement-presentmon.tmp.exe` (nom hors du filtre
  `PresentMon*.exe`), arrêt au-delà de 980 320 octets ; puis taille exacte, SHA-256 (`[Security.Cryptography.SHA256]`, repli
  `SHA256CryptoServiceProvider`) = `b2a706bc…88f1af`, `Get-AuthenticodeSignature` : `Status = Valid` et sujet dont `CN=` ou `O=` vaut
  `Intel Corporation` ; puis renommage en `PresentMon-2.6.0-x64.exe`. Tout échec : fichier temporaire supprimé, raison affichée.
  Si un `PresentMon*.exe` existe déjà : message, il est gardé, rien n'est téléchargé. Le fichier de référence `/tmp/pm/` a bien
  980 320 octets et cette empreinte ; son certificat de signature : `C=US, ST=California, O=Intel Corporation, CN=Intel Corporation`.

## 8. Points incertains (à valider sur la console)

1. `BatteryStatus.DischargeRate` : fréquence de mise à jour et précision sur la ROG Xbox Ally X ; un débit à 0 sur batterie est ignoré.
2. `SystemParameters.PowerLineStatus` (état du chargeur dans la confirmation) : documenté par Microsoft, non essayé ici.
3. `PanningMode="VerticalFirst"` : défilement au doigt attendu, non essayé ; conflit possible avec la sélection de texte au doigt.
4. Décalage entre le temps de PresentMon (début de sa session, 1 à 2 s après son lancement) et celui des capteurs : la chauffe
   exclut donc à une ou deux secondes près les mêmes instants. Sans effet attendu sur les moyennes.
5. Coût des relevés (CIM, toutes les 2 s, circuit graphique toutes les 10 s) : identique pour A et B, mais pourrait réduire un peu
   les images par seconde ; à comparer à un passage sans l'Optimiseur au premier plan (c'est déjà le cas : il est en arrière-plan).
6. Génération d'images (FSR 3, AFMF) : `MsBetweenPresents` compte les images présentées par le jeu ; les images générées par le
   pilote (AFMF) n'y figurent pas forcément. Le verdict porte sur `MsBetweenPresents` ; `FpsAffichees` est enregistré pour information.
7. Son système : discret par conception ; peut être inaudible si le son Windows « Astérisque » est désactivé.
8. Sauts de la scène (chargement, menu) pendant un passage : comptés tels quels (temps d'image longs) ; l'utilisateur peut écarter le passage.

## 9. Demandes à l'agent principal

1. `src/GUIDE_DEV.md`, section 1, puce « Aucune dépendance… Internet n'est requis que pour… » : ajouter « et, sur demande explicite
   de l'utilisateur, le téléchargement vérifié de PresentMon 2.6.0 (onglet Mesure) ». Le module ne l'embarque toujours pas.
2. `src/LISEZMOI.txt` : reprendre les lignes de la section 5 ci-dessus (essai avant / après, dossier `essais`, téléchargement de
   PresentMon). Les lignes actuelles 99 et 283 (« dépôt facultatif de PresentMon ») ne sont plus exactes : PresentMon peut aussi
   être téléchargé par l'application, sur demande.
3. `src/nouveautes.txt` (prochaine version) : « - Onglet Mesure : essai Avant / après pour comparer un réglage (images par seconde,
   1 % bas, consommation, températures, verdict) » et « - PresentMon (Intel) téléchargeable sur demande, vérifié ».
4. Défilement tactile : la base ne règle `PanningMode` sur aucun `ScrollViewer`. Si l'essai 14 est concluant, ajouter
   `PanningMode="VerticalFirst"` aux `ScrollViewer` des onglets de la base (même effet attendu partout).
5. Pour l'agent autotest : fonctions pures utilisables sans matériel ni interface : `Get-MesStatsImages`, `Get-MesStatsCapteurs`,
   `Get-MesVerdictEssai`, `Format-MesEssaiRapport`, `Read-MesEssai`, `Save-MesJson` / `Read-MesJson`, `Get-MesSha256`.

## 10. Corrections après la vérification indépendante (27/11/2026)
- PresentMon n'est lancé (en administrateur) que si `Test-MesPresentMonSigne` confirme une signature Authenticode valide
  d'Intel Corporation, juste avant chaque lancement (essai et carte Images par seconde) : le dossier « outils » est
  inscriptible sans élévation. Un fichier présent mais non conforme est signalé et jamais exécuté.
- Début de passage : les fichiers CSV d'une tentative précédente sous le même numéro sont supprimés.
- Couleur du verdict : vert si le changement est favorable, rouge s'il est défavorable, orange si mitigé ou fragile.
- Compte à rebours calé sur le vrai début du comptage (`$Sync.MesEssaiDebut`) ; liste des essais : seul essai.json est relu.

## 11. Refonte 1.6 (27/11/2026, agent développeur 3) : interface simple, thème sombre

L'onglet Mesure sert surtout au mode avancé, mais chaque sous-onglet est désormais clair pour un débutant. Aucune fonction
retirée, aucun x:Name, gestionnaire ou fonction renommé ou supprimé ; aucun chiffre, seuil, règle de verdict ni source modifié.

### Structure (sept sous-onglets, même ordre)

Chaque sous-onglet commence par un encadré `EnBref` (1 ou 2 phrases simples + l'action principale en `BoutonPrincipal`),
puis les cartes par ordre d'utilité ; sources, listes techniques et longues explications sont dans des
`Expander Style="{StaticResource Details}"` repliés (« Pour aller plus loin »).

| Sous-onglet (x:Name ajouté) | Action principale de l'encadré « En bref » |
|---|---|
| Relevé technique (`OngletMesReleve`) | `BtnRelLancer` « Créer le relevé » ; la confidentialité (« relisez-le avant de l'envoyer ») reste visible |
| Session de jeu (`OngletMesSession`, en-tête « Session » auparavant) | `BtnMesDemarrer` ; carte « Mesure en cours » ; « Comparer deux sessions » (A = avant, B = après) |
| Avant / après (`OngletMesEssai`) | nouveau `BtnMesEssaiSuivant` : lance le passage conseillé (voir ci-dessous) |
| Images par seconde (`OngletMesImages`) | `BtnMesAmdAnalyser` « Analyser le dernier journal AMD » ; « Pour une mesure juste », méthode 1 (AMD), méthode 2 (PresentMon) |
| Diagnostic (`OngletMesDiag`) | `BtnDiagSsd` « Vérifier la santé des disques » (sa carte, juste en dessous, montre le résultat) |
| Chargeur et stockage (`OngletMesSto`) | `BtnStoChargeur` « Vérifier le chargeur (3 min) » |
| Capteurs ASUS (`OngletMesAsus`) | case `ChkAsusActiver` puis `BtnAsusLire` (désactivé tant que l'option est inactive, comme avant) |

Les x:Name des sous-onglets sont nouveaux (ils n'avaient pas de nom) : utiles pour y conduire depuis l'accueil, par
exemple `$script:UI.TabMesSous.SelectedItem = $script:UI.OngletMesEssai`.

### Essai avant / après : assistant par étapes numérotées

- Encadré « En bref » : explication, `TxtMesEssaiEtape` (« Prochaine étape : … », couleur Info) et grand bouton vert
  `BtnMesEssaiSuivant`, dont le libellé suit le passage conseillé (« Mesurer un passage Avant » / « … Après »).
- Quatre cartes à pastille verte numérotée : 1. Choisissez le jeu et décrivez le changement ; 2. Préparez la console
  (protocole en 7 puces courtes) ; 3. Mesurez (`TxtMesEssaiEtat`, direct, boutons Avant / Après / Arrêter devenus
  secondaires, tableau des passages, écarter) ; 4. Lisez le résultat (verdict, légende fps / 1 % bas / 0,1 % bas,
  « Copier le résultat », détail du calcul replié). Puis « Essais enregistrés ».
- Passage conseillé (`Update-MesEssaiEtape`, même règle qu'avant) : Avant s'il n'y a aucun passage ; Après s'il n'y a
  pas encore d'Après ; Avant s'il manque un Avant ; sinon Avant si nAvant ≤ nAprès, sinon Après. La valeur est gardée dans
  `$script:MesEssaiProchainEtat` ; `Start-MesEssaiSuivant` appelle `Start-MesEssaiPassage -Etat` avec elle (confirmation,
  protocole et contrôles inchangés). Le bouton est désactivé pendant un passage (`Update-MesEssaiBoutons`).
- Textes d'étape réécrits pour les 4 étapes (anciennement « Étapes 1 à 3 », « 4 et 5 », « 6 »).

### Ajouts (aucun renommage)

- Contrôles : `BtnMesEssaiSuivant` (gestionnaire dans `handlers.ps1`) ; x:Name des sept sous-onglets (`OngletMes…`).
- Fonction : `Start-MesEssaiSuivant` (ui_essai.ps1). Variables : `$script:MesEssaiProchainEtat`, `$script:MesTexteReessayer`.
- Styles locaux dans `OngletMesure.Resources` : `MesZoneLecture` (texte en lecture seule), `MesZoneSaisie` (nom, avant,
  après), `MesPastille` et `MesPastilleTexte` (pastilles numérotées).

### Textes

- Vouvoiement, phrases courtes, sigles expliqués à la première occurrence : fps (images par seconde), « 1 % bas (les
  moments les moins fluides) », « PresentMon, l'outil d'Intel qui compte les images par seconde », SSD, TRIM, NTFS, CSV,
  FSR, SHA-256, BIOS, médiane.
- Boutons au verbe d'action : « Comparer les deux sessions », « Créer le rapport de batterie / d'énergie / de veille »,
  « Vérifier la santé des disques », « Commencer un nouvel essai », « Analyser le dernier journal AMD », « Copier le chemin
  du fichier ». Les textes qui citaient ces libellés ont été mis à jour.
- Messages « Aucun résultat : voir le journal » remplacés par « Aucun résultat. Réessayez ; si cela recommence, lancez
  l'autotest (onglet Maintenance) et envoyez son rapport. » (`$script:MesTexteReessayer`). Messages PresentMon reformulés.
- Les textes produits par le code commun (résumés, verdict de l'essai, rapport, analyse AMD ou PresentMon, verdict du
  chargeur) sont inchangés : ils s'affichent dans les zones de détail.

### Couleurs

Zéro couleur écrite en dur (`python3 -I outils/couleurs.py src/mesure` : 0). `$script:MesCouleurs` pointe vers
`$script:Couleurs` (ok → Ok, attention → Attention, alerte → Alerte, neutre → TexteSecondaire) ; `Set-MesCouleur` passe par
`Get-Pinceau`. XAML : `{StaticResource Pinceau…}` ; `TabMesSous` sur `PinceauFond` (au lieu de #F3F4F6, clair) ; textes en
direct (`TxtMesDirect`, `TxtMesEssaiDirect`) en `PinceauTexte` ; avertissements en `PinceauAttention`.

### Tactile

Boutons, listes, zones de saisie et case ASUS d'au moins 40 points (44 à 48 pour les actions principales) ; lignes du
tableau des passages de 40 points (`MinRowHeight`) ; largeurs fixes des listes et des zones de saisie remplacées par des
`MinWidth` (seules « Avant » et « Après » gardent `Width="620"`, sous la largeur utile à 1280 points).

### Points incertains (refonte)

1. Apparence sombre des en-têtes de sous-onglets, des `ComboBox`, des en-têtes de colonnes et de la flèche des `Expander` :
   dépend des styles implicites de la base.
2. `DockPanel` pastille + titre : le titre passe à la ligne si la largeur manque (à vérifier à 150 %).
3. Le bouton vert de l'essai et les boutons de l'étape 3 font la même chose : à observer si cela trouble l'utilisateur
   (les boutons de l'étape 3 sont secondaires et annoncés comme « choix manuel »).

### Demandes à l'agent principal

1. Styles implicites du thème sombre dans `Window.Resources` : `TabItem`, `ComboBox` (y compris éditable),
   `DataGridColumnHeader`, `CheckBox`, `TextBox` ; en-tête d'`Expander` « Details » d'au moins 40 points de haut.
2. `src/LISEZMOI.txt` : le sous-onglet « Session » s'appelle « Session de jeu » ; l'essai avant / après se fait par
   étapes numérotées, avec un bouton vert qui lance le passage conseillé.
3. Accueil ou page Aide : les sous-onglets ont maintenant un x:Name (tableau ci-dessus) si une tuile doit y conduire.
