# Module Jeux – notes de la version 1.3

Agent développeur n° 1, 26/11/2026. Rien n'a pu être exécuté (pas de PowerShell ici) : tout ce qui suit a passé les
contrôles statiques, rien n'a été essayé sur la console.

Contrôle : `assembler.py --modules jeux` puis `controle.py` → **RÉSULTAT : OK**. L'assemblage de tous les modules échoue à
cette heure sur le XAML du module console (commentaires `<!-- ----- … ----- -->` : deux tirets interdits dans un
commentaire XML), sans lien avec ce module. Avertissement « Get-Jeux » : faux positif (chaîne
`$source.Replace('Get-Jeux', '')`, déjà présente en 1.2).

## 1. Ce qui est fait

| Fichier | Contenu |
|---|---|
| `base_jeux.json` | 40 fiches (24 corrigées, 9 nouvelles, 7 « données insuffisantes »), champs 1.3. JSON valide, aucune ligne ne commence par `'@`. |
| `globales.ps1` (nouveau) | Chemins (`mes_jeux.json`, `sauvegardes\jeux`), intervalle de surveillance (20 s), état de la surveillance, liste des processus ignorés. |
| `codecommun.ps1` | Détection renforcée (lecture seule). |
| `donnees.ps1` | Textes fixes des fiches (FreeSync, FSR 4.1, profils Xbox, shaders précompilés, repli nuage, essai 35 W / 30 W, étapes). |
| `xaml_onglet_jeux.xml` | Liste à gauche (colonnes Lecteur et MàJ ajoutées, séparateur déplaçable), sous-onglets à droite : Fiche, Mes notes, Sauvegarde des réglages ; case « Afficher la fiche au lancement d'un jeu ». |
| `ui.ps1` | Fiche enrichie, notes, base externe, sauvegarde / restauration, surveillance des lancements. |
| `handlers.ps1` | Gestionnaires (tous dans `Invoke-Securise`), `Initialize-ModuleJeux` enregistré avant la ligne de l'agent principal, conservée telle quelle à la fin. |

Noms conservés : `BtnJeuxDetecter`, `BtnJeuxCopier`, `BtnJeuxExporter`, `GrilleJeux`, `TxtFicheJeu`, `ComboPriorite`,
`OngletJeux`, `Start-DetectionJeux`, `Find-FicheJeu` (inchangée), `Get-TexteFiche`, `Export-FichesJeux`.

### D1 – corrections (NoobFeed, 19/10/2025, 35 W)
Assassin's Creed Shadows (44 fps, 1 % bas 33, Low + FSR 2 Performance), Cyberpunk 2077 (53 fps, Moyen + FSR Qualité ;
plus PC Gamer 35 W de l'axe 2), Indiana Jones (43 fps Low + FSR Équilibré ; Medium présenté comme essai), Kingdom Come II
(46 fps Medium + FSR Qualité ; plafond 40 envisageable), Forza Horizon 5 (73 fps High + MSAA 2x), remarque de Borderlands 4
(deux essais avec génération d'images, base sans génération inconnue). Profil Xbox par défaut : DOOM: The Dark Ages,
Forza Horizon 5, Indiana Jones, Black Ops 6 (et Gears of War: Reloaded, déjà cité). Alias « Black Ops 7 » ajouté à
Black Ops 6. Plage FreeSync 48-120 Hz affichée dans chaque fiche avec l'étiquette « source secondaire ».
Ajouts tirés de l'axe 2 (étiquetés) : Black Myth: Wukong (PC Gamer, 35 W), Forza Horizon 6 (GameTechPlanet, 17 et 25 W).

### D2 – nouvelles fiches
Mesurées ou chiffrées : Hogwarts Legacy, The Last of Us Part II Remastered, Diablo IV, Shadow of the Tomb Raider,
Baldur's Gate 3, Grand Theft Auto V Legacy, ARC Raiders, PRAGMATA, Halo: Campaign Evolved.
« Données insuffisantes » (champ `donneesInsuffisantes: true`, réglages génériques de la priorité, renvoi à l'onglet
Mesure, colonne Fiche = « À mesurer ») : Starfield, The Outer Worlds 2, Call of Duty: Black Ops 7, Gears of War: E-Day,
CONTROL Resonant, The Witcher 3: Wild Hunt, **et Grand Theft Auto V Enhanced** (ajout non demandé : sans elle, l'édition
Enhanced aurait reçu la fiche de la version d'origine par correspondance de préfixe ; elle ne contient aucune donnée
inventée). Tous les `steamAppId` ont été vérifiés sur le magasin Steam (recherche du 26/11/2026).

### D3 – champs ajoutés (schéma)
```
"donneesInsuffisantes": true          (fiches courtes seulement ; absent = false)
"mesureDirecte": true | false          relevé chiffré publié sur Xbox Ally X
"mesurePuissanceW": 35 | null
"mesureDate": "19/10/2025" | null      date de publication du test
"profilXboxParDefaut": true | false | null   (affiché avec « n'agit que sur batterie »)
"asd": true | false | null             shaders précompilés
"configFichier": null | [ { "magasin": "tous" | "Steam" | "Xbox / Game Pass" | …, "type": "fichier" | "dossier",
                            "chemin": "%LOCALAPPDATA%\\…", "source": "…" } ]   (une simple chaîne est aussi acceptée)
"repliNuage": true | false
```
Un champ absent (fiche 1.2 ou base externe) fait simplement disparaître sa ligne ; `null` s'affiche « inconnu ».
Pseudo-variable `%DOCUMENTS%` dans `chemin` : dossier Documents réel (déplacé vers OneDrive le cas échéant).
`magasin` est comparé à la valeur `Plateforme` du jeu détecté.

### D4 – notes et base externe
- `C:\ProgramData\OptimiseurPC\mes_jeux.json` : `{ "version": 1, "ficheAuto": bool, "jeux": [ { "cle", "nom",
  "profilRetenu": "" | "35 W" | "30 W", "fps", "reglages", "date": "aaaa-MM-jj HH:mm" } ] }`. Clé = nom normalisé du jeu
  détecté. Champs vidés + Enregistrer = effacement (avec confirmation). Un fichier illisible est signalé au journal et
  copié en `mes_jeux.json.illisible_<date>` avant toute réécriture.
- Notes en tête de fiche (et dans l'export HTML). Protocole d'essai 35 W / 30 W dans chaque fiche.
- Base externe `jeux.json` : lue dans `$PSScriptRoot` puis dans `C:\ProgramData\OptimiseurPC` (la seconde l'emporte à nom
  égal) ; tableau de fiches ou objet `{ "jeux": [...] }` ; remplacement par nom normalisé ; entrée sans « nom » ignorée ;
  fichier invalide signalé au journal, sans blocage. La fiche affiche « Origine : base de fiches externe <chemin> ».

### D5 – détection (lecture seule)
- Xbox : tous les lecteurs prêts, fixes ou amovibles (`[IO.DriveInfo]`), fichier `.GamingRoot` (signature, nombre, noms
  UTF-16) puis dossier `XboxGames` ; jeu reconnu par `MicrosoftGame.config` ou `appxmanifest.xml` ; paquets Appx ensuite.
- Ubisoft : `SOFTWARE\Ubisoft\Launcher\Installs` dans les vues 32 puis 64 bits ; nom tiré de l'entrée
  « Uplay Install <id> » si elle existe, sinon nom du dossier. Ubisoft retiré du filtrage générique.
- Battle.net : expression de P3-07 sur `UninstallString` (un espace est ajouté en fin de chaîne pour qu'un `--uid` final
  soit reconnu), noms finissant par Test ou Beta écartés, dossier existant exigé.
- EA : méthode 1.2 conservée. GOG : inchangé.
- Steam : `LastUpdated` → `DerniereMaj`, `MajEnAttente` d'après `StateFlags`, `BytesToDownload` / `BytesDownloaded`,
  `TargetBuildId` / `buildid` ; taille (`SizeOnDisk`, parfois périmée selon GameFinder).
- Chaque jeu : `Nom, Plateforme, Dossier, AppId, Octets` + `Lecteur` (« D:\ » ou chaîne vide), `MajEnAttente`
  (booléen ou `$null`), `DerniereMaj` (date ou `$null`). `AppId` reste vide hors Steam. Doublons écartés par nom ET par dossier.

### D6 – fiche au lancement
Case décochée par défaut, choix mémorisé dans `mes_jeux.json`. Minuterie WPF de 20 s (minimum imposé : 20), arrêtée quand la
case est décochée. Passage ignoré si `$script:Tache` n'est pas nul. À l'activation, les processus déjà lancés sont marqués
« vus » : seul un jeu lancé ensuite est reconnu. Chaque passage : `Process.GetProcesses()` (pas de WMI), examen des seuls
nouveaux processus de la session (40 au plus), nom d'exécutable des alias de fiche d'abord, puis chemin (`MainModule`)
comparé aux dossiers des jeux détectés (racines de lecteur et dossiers système exclus). Effet : onglet Jeux sélectionné,
jeu sélectionné, sous-onglet Fiche ; la fenêtre n'est jamais ramenée au premier plan. Le passage de minuterie n'est pas
dans `Invoke-Securise` (curseur d'attente toutes les 20 s, boîte d'erreur possible en plein jeu) : il a son propre
`try/catch`, qui journalise l'erreur et désactive la surveillance.

### D7 – sauvegarde des réglages
Fiches : Cyberpunk 2077 (`UserSettings.json`), Red Dead Redemption 2 (dossier `Settings`, deux emplacements candidats),
Forza Horizon 5 (fichier pour Xbox / Game Pass, dossier pour Steam) – chemins relus sur PCGamingWiki le 26/11/2026.
Copie dans `C:\ProgramData\OptimiseurPC\sauvegardes\jeux\<jeu>\<aaaa-MM-jj_HH-mm-ss>[_avant_restauration]\`.
Boutons actifs seulement si le fichier ou dossier existe (Restaurer : s'il existe aussi une sauvegarde). Restauration :
refus si le jeu tourne, confirmation, sauvegarde de l'état courant, recopie par-dessus (aucun fichier supprimé).
`$script:AutreCompte` : boutons désactivés, message explicatif ; la fiche indique « non vérifiable ».

### D8 et P2-10
Section « SOLUTION DE REPLI » (renvoi à l'onglet Réseau) pour Alan Wake 2, Clair Obscur, Borderlands 4, Crimson Desert.
Section « ÉTAPES » dans toutes les fiches, la dernière : enregistrer mode et plafond dans le profil du jeu depuis le
Command Center (Armoury Crate SE version 3), avec la réserve « contenu du profil non documenté ».

## 2. Hypothèses non vérifiées
- Bits de `StateFlags` Steam (2, 512, 1024) : connaissance générale, non sourcée par la recherche.
- Format `.GamingRoot` et clés Ubisoft / Battle.net : projets libres (GameFinder, Playnite), non rouverts (C55).
- Entrée « Uplay Install <id> » pour le nom des jeux Ubisoft : non documentée.
- Contenu de `UserSettings.json` (Cyberpunk) : PCGamingWiki cite le fichier dans le dossier de configuration sans dire qu'il
  porte tous les réglages graphiques. Forza Horizon 5 Steam : seul le dossier est connu.
- `Process.MainModule` refusé pour les processus protégés par un anti-triche : repli sur le nom d'exécutable des alias.
- Noms d'exécutables des nouvelles fiches : seuls des noms connus ont été mis en alias (HogwartsLegacy.exe, SOTTR.exe,
  bg3.exe, bg3_dx11.exe, GTA5.exe, Diablo IV.exe, Starfield.exe, witcher3.exe) ; à confirmer.
- Black Ops 6 : deux pages Steam existent (4384550, conservé, et 2933620) ; la correspondance par nom couvre l'autre.
- ARC Raiders : appareil désigné « ROG Ally X avec Z2 Extreme » par la source (modèle Xbox implicite).
- Halo: Campaign Evolved à 35 W : extrapolation (+12 à +33 %, écart 17 → 35 W de NoobFeed) marquée « déduction ».

## 3. Essais à faire sur la console
1. Détection : jeu Game Pass sur la carte microSD (présence de `.GamingRoot`, lecteur affiché), jeu Ubisoft, jeu
   Battle.net, jeu Steam avec mise à jour en attente (colonne MàJ) ; temps total de détection.
2. Fiche au lancement : cocher la case, lancer un jeu Steam, un jeu Game Pass et un jeu à anti-triche ; vérifier la
   reconnaissance, l'absence de vol du premier plan et de saccade toutes les 20 s.
3. Sauvegarde / restauration sur Cyberpunk 2077, Red Dead Redemption 2 et Forza Horizon 5 (versions Steam et Xbox) ; refus
   quand le jeu tourne ; effet réel d'une restauration au lancement suivant.
4. Notes : enregistrement, effacement, fichier `mes_jeux.json` volontairement corrompu (message, copie « illisible »).
5. Base externe : `jeux.json` valide, invalide, et fiche remplaçant une fiche intégrée.
6. Lisibilité sur l'écran de 7 pouces (fenêtre maximisée) : la barre du haut doit tenir sur une ou deux lignes ; la fiche
   doit garder au moins 380 points de large.
7. Essai 35 W / 30 W sur deux ou trois jeux, puis saisie dans « Mes notes ».

## 4. Lignes à ajouter au LISEZMOI
- Onglet Jeux : 40 fiches, dont 9 nouvelles mesurées ou chiffrées et 7 « à mesurer » ; chaque fiche indique si les chiffres
  viennent de la Xbox Ally X, à quelle puissance et à quelle date.
- Jeux Game Pass installés sur la carte microSD ou un second disque désormais détectés ; lecteur et mise à jour Steam en
  attente affichés.
- Sous-onglet « Mes notes » : réglages validés, fps constatés et profil retenu après l'essai 35 W / 30 W, enregistrés dans
  `C:\ProgramData\OptimiseurPC\mes_jeux.json`.
- Sous-onglet « Sauvegarde des réglages » (Cyberpunk 2077, Red Dead Redemption 2, Forza Horizon 5) : copie horodatée dans
  `C:\ProgramData\OptimiseurPC\sauvegardes\jeux` ; l'application n'écrit jamais d'elle-même dans les réglages d'un jeu.
- Case « Afficher la fiche au lancement d'un jeu » (désactivée par défaut, vérification toutes les 20 s).
- Fiches personnelles : placer un fichier `jeux.json` à côté du script ou dans `C:\ProgramData\OptimiseurPC`.

## 5. Sources des nouvelles fiches (consultées le 26/11/2026)
- NoobFeed, Xbox Ally X contre ROG Ally d'origine, 19/10/2025 : https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally
  (Hogwarts Legacy, The Last of Us Part II, Diablo IV, Shadow of the Tomb Raider et les cinq corrections ; 8 Go de mémoire
  vidéo ; outil de mesure non précisé).
- Notebookcheck, test de la X20, 16/10/2026 : https://notebookcheck.net/A-stunning-OLED-screen-Asus-ROG-Xbox-Ally-X20-Gaming-Handheld-Review.1425337.0.html
  (Baldur's Gate 3, GTA V ; Turbo sur secteur).
- NoobFeed, ARC Raiders, 02/02/2026 : https://www.noobfeed.com/hardware/arc-raiders-rog-ally-x-performance
- NoobFeed, Pragmata, 19/04/2026 : https://www.noobfeed.com/hardware/rog-xbox-ally-x-pragmata-1080p-fsr3-upscaling
- PC Gamer, Halo: Campaign Evolved, 23/07/2026 : https://www.pcgamer.com/hardware/handheld-gaming-pcs/i-would-only-play-halo-campaign-evolved-on-handheld-with-upscaling/
- NoobFeed, X contre X20, 18/10/2026 (Gears of War: E-Day, CONTROL Resonant) ; Windows Central, bilan à un an, 29/10/2026
  (The Witcher 3) ; ROG, 17/05/2026, et Xbox Wire, 25/11/2025 (Black Ops 7) ; blog DirectX, 21/10/2026 (shaders précompilés).
- PCGamingWiki (Cyberpunk 2077, Red Dead Redemption 2, Forza Horizon 5) pour `configFichier`.
- Magasin Steam pour les identifiants.

## 6. Points pour l'agent principal (assemblage)
- `base.ps1` (non modifiable ici) qualifie encore la plage FreeSync 48-120 Hz de « probable » / « déduction » dans
  `$script:TexteAmdGlobal` (point 9) et dans la note « Plafond » du profil `turboSecteur` : passer à « source secondaire
  (NoobFeed, 18/10/2026) » pour rester cohérent avec les fiches.
- XAML du module console : commentaires avec `--` (voir plus haut).
- Les fiches renvoient à « l'onglet Mesure » et à « l'onglet Réseau » : vérifier les en-têtes réels de ces onglets.
- Nouvelles variables lues par d'autres modules : `$script:JeuxDetectes` garde ses clés ; `Lecteur`, `MajEnAttente`,
  `DerniereMaj` sont toujours présentes.
- La surveillance lit `$script:ProcessusProteges` (base) s'il existe.

## 7. ROG Ally Life (version 1.4)
- Bouton « Réglages ROG Ally Life » et sous-onglet du même nom : recherche par l'interface publique WordPress de
  rogallylife.com (`/wp-json/wp/v2/posts?search=…&orderby=relevance&per_page=50&_fields=title,link,date`), titres,
  liens et dates seulement ; aucune donnée du site n'est copiée dans le dépôt ni dans l'application.
- Classement : niveau 0 = même jeu (nom isolé dans le titre égal au nom nettoyé), 1 = suite ou extension, 2 = variante
  courte du nom, 3 = autre ; puis appareil (Xbox Ally X, X20, Ally X / Xbox Ally, Ally) ; puis date. Ouverture
  automatique seulement au niveau 0 avec « Settings » dans le titre.
- Non vérifié : disponibilité réelle de l'API du site depuis la console (refusée depuis l'environnement de
  développement, proxy en 403), ouverture par `explorer.exe` depuis la session administrateur, classement sur 5 ou 6
  jeux réels. Repli en cas d'échec : page de recherche du site (`/?s=`) ouverte dans le navigateur.

## 8. Refonte 1.6 : interface simple, thème sombre (agent développeur 2, 27/11/2026)

Rien n'a pu être exécuté. Contrôles : `assembler.py --modules jeux,console` puis `controle.py` → RÉSULTAT : OK ;
assemblage complet → RÉSULTAT : OK ; `couleurs.py src/console src/jeux` → 0 couleur en dur.

### Ce qui change pour l'utilisateur (tuile « Mes jeux »)
- En haut, un encadré `EnBref` en trois étapes numérotées (pastilles vertes) : 1. Choisissez votre jeu dans la liste ;
  2. Lisez ses réglages conseillés, à droite ; 3. Réglages testés par un site spécialisé : bouton vert
  « Réglages ROG Ally Life » (`BtnJeuxRal`, seule action principale de la page).
- Colonne de gauche : la liste des jeux. Le nom du jeu est en gras ; plateforme, lecteur et « mise à jour en attente »
  sont en sous-titre discret (propriété `Description` de l'élément) au lieu de trois colonnes étroites qui auraient
  débordé à 1280 points. Seconde colonne : « Réglages » (`Propres au jeu`, `À mesurer`, `Généraux` ; anciennement
  `Répertoriée`, `À mesurer`, `Générale`). `Info` (lecteur) et `Avis` (`en attente` / `non`) restent renseignés.
  Lignes de 40 points, tri par nom conservé (`SortMemberPath`).
- Sous la liste : « Rechercher mes jeux » (`BtnJeuxDetecter`, devenu secondaire : la détection se fait au démarrage)
  et un volet replié « Plus d'options » : copier les réglages affichés, exporter ceux de tous les jeux, case
  « Afficher les réglages d'un jeu dès son lancement », lanceurs reconnus.
- À droite, sous-onglets : « Réglages conseillés » (ex-« Fiche », toujours en index 0 pour la fiche au lancement),
  « ROG Ally Life », « Mes notes », « Sauvegarde des réglages ». La priorité (`ComboPriorite`) est passée dans
  « Réglages conseillés », juste au-dessus du texte qu'elle modifie, avec « fps : images par seconde. Secteur :
  console branchée. »
- ROG Ally Life, Mes notes, Sauvegarde : chacun commence par un encadré `EnBref` avec son action principale
  (« Chercher », « Enregistrer mes notes », « Sauvegarder mes réglages ») ; restauration dans une carte à part
  (« Restaurer cette sauvegarde », `BoutonAttention`) ; textes longs et sources (PCGamingWiki, chemins) repliés.
- Messages : verbe d'action et marche à suivre (« Lancez le jeu une fois, changez un réglage, puis recommencez »,
  « Choisissez une autre sauvegarde »…) ; libellés cités dans les messages alignés sur les nouveaux boutons.

### Fiches (contenu technique inchangé, présentation seule)
- Police Segoe UI 14 au lieu de Consolas 12,5, fond `Carte`, marges plus larges.
- Ordre : en-tête, mes notes, puis les réglages à appliquer d'abord (« DANS ARMOURY CRATE SE », « DANS LE JEU »,
  « DANS AMD SOFTWARE (profil du jeu) », adaptation à la priorité), ensuite « FIABILITÉ DE CETTE FICHE » (la ligne
  « Base : … » et l'origine, mot pour mot), « MESURE ET INFORMATIONS XBOX ALLY X », remarques, repli, essai, étapes,
  sources. Fiches « données insuffisantes » : texte d'introduction en tête (il annonce les réglages « ci-dessous »),
  réglages généraux, puis mesures. Aucun texte de `base_jeux.json` ni de `donnees.ps1` n'a été modifié.
- Export HTML : couleurs du thème (`$script:Couleurs`) ; à l'impression, couleurs système du navigateur
  (`Canvas`, `CanvasText`, `GrayText`) pour un texte foncé sur papier.

### Couleurs et tactile
- Plus aucune couleur écrite en dur (fiche : `White` et `#E5E7EB` remplacés ; export : `#111827`, `#F9FAFB`, `#E5E7EB`).
- Zones de saisie : fond `PinceauSaisie`, texte et curseur `PinceauTexte` (le curseur noir par défaut serait invisible).
- Largeurs fixes supprimées : colonnes 480 / 380 devenues proportionnelles (5* / 6*, minimums 280 et 380), listes
  déroulantes de 330 et 360 points et champ de recherche de 300 points étirés sur la largeur disponible.
- Boutons, listes déroulantes, champs et case à cocher : 40 points de haut au moins ; style local des sous-onglets
  (ressources de `TabJeuxDetail`, identique à celui du module console, sans `x:Name` dans le modèle) ; style local
  `CelluleJeux` (texte des cellules centré verticalement).

### Noms
Aucun `x:Name`, gestionnaire ni fonction renommé ou supprimé. Aucun nom ajouté (seulement la clé de style `CelluleJeux`).

### Points incertains
- Hauteur disponible sur la console : encadré (environ 100 points) + liste + journal de la base (160 points) ; la liste
  pourrait n'afficher que quatre ou cinq jeux sans défiler. À vérifier.
- Gabarits Windows non stylés par la base (listes déroulantes, en-têtes de colonnes, case à cocher) : contraste sur fond sombre.
- `Canvas` / `CanvasText` à l'impression : couleurs système CSS reconnues par Edge et Chrome récents.

### Demandes à l'agent principal
1. Tuile « Mes jeux » : sélectionner `OngletJeux` ; rien d'autre n'est nécessaire (la détection est déjà lancée au démarrage).
2. Mêmes demandes de styles implicites sombres que le module console (`ComboBox`, `CheckBox`, `TextBox`, en-têtes de
   `DataGrid`, `Expander`, barres de défilement) et réduction du journal en mode simple.

### Lignes à ajouter au LISEZMOI (1.6)
- Onglet Jeux : choisissez votre jeu, lisez ses réglages conseillés, puis, si besoin, « Réglages ROG Ally Life ».
  Les options moins courantes (copie, export, réglages au lancement d'un jeu) sont sous « Plus d'options ».



Note de l'agent principal (1.6) : les styles locaux de sous-onglets décrits plus haut ont été retirés au profit du style
implicite de la base ; le journal technique est masqué par défaut.
