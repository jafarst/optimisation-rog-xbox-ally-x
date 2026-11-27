# Notes du thème et de la navigation : refonte 1.6 (agent développeur 1, base.ps1)

Rendu jamais vu : aucune exécution possible ici. Le contrôle `outils/controle.py` passe (« RÉSULTAT : OK »,
assemblage complet avec les cinq modules), et `outils/couleurs.py src/base.ps1` ne trouve plus que les 38 définitions
de la palette (19 dans `$script:Couleurs`, 19 pinceaux en tête de `Window.Resources`).

## 1. Thème complet (Window.Resources)

Ordre des ressources : pinceaux, `FocusClavier`, boutons, textes, cartes, cases, saisie, défilement, listes déroulantes,
onglets, grilles, divers, `Details`. Chaque `StaticResource` est définie avant son premier usage.

- Palette : les 17 couleurs du contrat, plus 2 teintes transparentes (14 %) : `PinceauAccentDoux` (#242BD67B : sélection
  des lignes, entrée active du menu, élément choisi d'une liste) et `PinceauAlerteDoux` (#24FF6B6B : survol des actions
  risquées). Mêmes valeurs dans `$script:Couleurs.AccentDoux` / `.AlerteDoux` (`Get-Pinceau` accepte #AARRGGBB).
- Fenêtre : Segoe UI 14, `UseLayoutRounding`, fond et texte en `DynamicResource` (une `StaticResource` sur la racine
  serait lue avant ses propres ressources). Barre de titre sombre sous Windows 11 (voir §6).
- `FocusClavier` : repère de focus vert (rectangle arrondi), affiché par Windows seulement à la navigation au clavier ou à
  la manette ; posé sur boutons, tuiles, onglets, cases, listes, en-têtes « Pour aller plus loin ».
- Modèles écrits (noms de parties requis vérifiés par script) :

| Contrôle | Modèle | Points notables |
|---|---|---|
| Button (implicite) | Border arrondi 8 + ContentPresenter | MinHeight 40, MinWidth 110 ; survol, appui, désactivé (opacité 0,45) par déclencheurs de style |
| BoutonPrincipal / BoutonSecondaire / BoutonAttention | hérités du bouton implicite | vert + texte sombre / contour discret / contour et texte `Alerte`, survol `AlerteDoux` |
| BoutonSegment, BoutonRond, Tuile (nouveaux) | | bascule de mode (Tag="Actif"), bouton « ? » rond, grande tuile (coins 14, survol liseré vert) |
| CheckBox, RadioButton | case 22 px dessinée (Path), point (Ellipse) | MinHeight 40, texte qui passe à la ligne, état indéterminé |
| TextBox | Border + `PART_ContentHost` | fond `Saisie`, CaretBrush clair, bordure verte au focus, MinHeight 40 ; structure identique au modèle Aero2 |
| ScrollBar | UN seul modèle pour les deux orientations (`PART_Track`) | barre de 12 px, pouce de 6 px ; commandes de page posées par déclencheur d'orientation |
| ScrollViewer | `PART_ScrollContentPresenter`, `PART_VerticalScrollBar`, `PART_HorizontalScrollBar` | coin transparent ; `PanningMode=VerticalFirst` (défilement au doigt) |
| ComboBox + ComboBoxItem | `PART_Popup`, `PART_EditableTextBox` (style `{x:Null}`, pour les listes éditables du module Mesure), `ContentSite` | liste déroulante sombre arrondie, éléments de 40 px |
| TabControl (implicite) | un seul modèle, en haut ou à gauche (`PART_SelectedContentHost`) | sous-onglets en « pastilles » (WrapPanel : pas de réordonnancement des rangées) |
| TabItem (implicite) | pastille arrondie | couleurs posées sur le ContentPresenter de l'en-tête (`TextElement`), jamais sur le TabItem (voir §7) |
| EntreeMenu + MenuLateral (nouveaux) | entrée de menu : liseré, icône (Tag), libellé | TabControl principal seulement |
| DataGrid, DataGridColumnHeader, DataGridRow, DataGridCell | en-tête (`PART_LeftHeaderGripper`, `PART_RightHeaderGripper`, flèches de tri), cellule | lignes de 40 px, survol `Bordure`, sélection `AccentDoux` |
| Expander « Details » (+ implicite) | ToggleButton d'en-tête (44 px) avec chevron vert ▸ / ▾ | en-tête qui passe à la ligne ; contenu en `Texte` |
| ToolTip | bordure arrondie | texte qui passe à la ligne, 420 px au plus |
| ProgressBar | modèle Windows conservé | couleurs seulement (le modèle Aero2 relie déjà fond, bordure et remplissage, et anime l'état indéterminé) |
| GridSplitter | modèle Windows conservé | transparent, `Bordure` au survol |

Non utilisés dans le XAML assemblé, donc non stylés : ListBox, GroupBox, Slider, StatusBar, Menu / ContextMenu (le menu
contextuel des zones de texte reste celui de Windows, clair).

Noms dans les modèles : uniques dans toute la fenêtre (le contrôle compte les doublons sur tout le document). Ils sont
exclus de `$script:UI` (filtre ajouté à la construction de la table : un nom sous un `ControlTemplate`, `DataTemplate` ou
`Style` n'est pas cherché par `FindName`, sinon l'autotest le verrait « introuvable »).

## 2. Navigation

- TabControl principal `Onglets` : `Style="{StaticResource MenuLateral}"` (menu sombre à gauche, 232 px, icône + libellé,
  défilant si besoin). Ordre : Accueil, Tableau de bord, Bilan, Console, Jeux, Mesure, Réseau, Nettoyage, Mémoire,
  Démarrage, Logiciels, Maintenance, Aide. 13 entrées de 42 px (+ 2 d'écart) : elles tiennent dans les 720 points de la console.
- Icônes : `$script:IconesOnglets` (x:Name -> code) posées dans le `Tag` de chaque onglet principal par
  `Initialize-Navigation` (un module peut poser son propre `Tag` : il est respecté ; onglet inconnu : glyphe Page).
- Sous-onglets des modules : style implicite « pastilles » (TabItem). **Il est en place** : les styles locaux de
  sous-onglets ajoutés par l'agent 2 (`TabControl.Resources` de `OngletsBil` et de `TabJeuxDetail`) peuvent être retirés
  pour un aspect uniforme (ils fonctionnent aussi : leur état choisi remet `Foreground` à `Texte`).

## 3. Mode simple / mode avancé, journal, fichier de préférence

- Bascule dans le bandeau : deux segments « Mode simple » / « Mode avancé » (`BtnModeSimple`, `BtnModeAvance`), le
  segment actif en vert. `Set-ModeAffichage -Mode Simple|Avance [-SansEnregistrer]`.
- Mode simple (défaut au premier lancement) : `Onglets.Tag = 'Simple'` ; un déclencheur du modèle masque le menu. Aucun
  onglet n'est masqué : `SelectedItem` reste utilisable partout (autotest, renvois du Bilan, modules).
- Mode avancé : menu complet et bouton « Afficher / Masquer le journal » (`BtnJournal`, barre du bas).
- Journal technique (`TxtJournal`, `SeparateurJournal`, `PanJournal`) : masqué au démarrage dans les deux modes ; lignes
  1 et 2 de `GrillePrincipale` à hauteur 0 tant qu'il est masqué (l'espace revient entièrement aux pages).
  `Set-JournalVisible $true|$false`.
- Préférence : `C:\ProgramData\OptimiseurPC\preferences_affichage.json`, `{"Mode":"Simple"|"Avance","Version":"…"}`,
  relue au démarrage (`Read-PreferencesAffichage`), illisible = mode simple. Le journal n'est pas mémorisé (masqué par défaut).
- Bouton « Accueil » (vert, flèche ←) dans le bandeau dès que l'on quitte l'accueil (`Update-BoutonAccueil`), bouton « ? »
  vers l'Aide. Version discrète dans le bandeau ; détails techniques (PowerShell, compte administrateur) en info-bulle et
  en bas de la page Aide.
- Fenêtre agrandie au démarrage si la zone de travail fait moins de 800 points de haut ou en profil console.
- L'application s'ouvre toujours sur l'Accueil (avant : Bilan en profil console).

## 4. Show-Page (pour tous les modules)

`Show-Page -Onglet <x:Name> [-SousOnglet <x:Name>]` : appelle `Invoke-InitOnglet` (chargement à la demande), sélectionne
l'onglet principal, puis le sous-onglet via son TabControl parent (valable même si la page n'a jamais été affichée).
Page absente (module non assemblé) : message « Cette page n'est pas disponible… ». Ne renvoie rien.

## 5. Accueil et Aide

- `OngletAccueil` (premier, sélectionné au démarrage) : bandeau d'état (`BrdAccueilEtat`) + 6 tuiles (`GrilleTuiles`,
  3 x 2, ou 2 x 3 sous 720 points de large : `Update-DispositionTuiles`).
- État : `Get-EtatAccueil` (code commun, tâche de fond « État de la
  console », mise en file par `Request-EtatAccueil` avant les travaux de démarrage des modules) : batterie (`Get-BatEtat`
  du module console après `Get-Command`, sinon état d'alimentation Windows), Wi-Fi (type `OptimiseurPC.WifiNatif` du
  module réseau s'il est compilé, sinon cartes .NET sans qualité), place libre (DriveInfo), jours depuis le démarrage,
  redémarrage en attente (clés RebootRequired / RebootPending). Affichage en mots : `Show-EtatAccueil` ; « Votre console
  est prête » ou « N points à regarder » avec la liste des conseils. Relu au retour sur l'accueil après 60 s, après
  l'optimisation et le nettoyage, et par « Actualiser ». Seuils dans `$script:AccueilSeuils` (déduction, à valider).
  Un autotest en « Alerte » pendant la séance (`$script:AutoResultatSimple`) ajoute un point.
- Tuiles : Optimiser en un geste (`Invoke-OptimisationRapide -Simple`, même tâche que le tableau de bord, confirmation en
  mots simples) ; Préparer une partie (`Invoke-PreparationSession`, puis barre « Fin de partie » `BrdAccueilFinPartie`
  affichée tant que des programmes fermés depuis le démarrage en cours restent à relancer) ; Mes jeux (`OngletJeux`) ;
  Vérifier ma console (`Show-BilAvantDeJouer` du module console après `Get-Command`, sinon `Show-Page OngletBilan
  -SousOnglet OngletBilAvant`) ; Wi-Fi et jeu en nuage (`OngletReseau`, sous-onglet `OngletResWifi` « Ma connexion ») ;
  Un souci ? Aide (`OngletAide`).
- `OngletAide` : 4 tuiles (Vérifier que tout fonctionne : `Start-AutoTestDepuisAide` après confirmation, repli
  `Start-Autotest` ; Annuler toutes mes modifications : `Invoke-ToutRetablir` ; Créer un point de restauration :
  `Invoke-PointRestauration -Confirmer` ; Lire le guide : `Open-Guide`, LISEZMOI.txt ouvert par l'Explorateur, donc sans
  droits administrateur), dernier résultat de l'autotest (`Update-PageAide`), 6 questions fréquentes repliées, version.
- Toutes les actions passent par `Invoke-Securise`.
- Choix de rédaction : la confirmation d'« Optimiser en un geste » ne dit pas « tout est réversible », ce serait faux
  (fichiers temporaires supprimés). Elle dit : aucun réglage changé, rien de désinstallé, rien à annuler ensuite ; les
  fichiers supprimés ne servent plus et Windows les recrée au besoin ; un point de restauration est créé avant.

## 6. Pages de la base (règles de simplicité de la section 9)

Tableau de bord, Console, Nettoyage, Mémoire, Démarrage, Logiciels (5 sous-onglets), Maintenance : encadré `EnBref`
(1 ou 2 phrases + action principale), textes longs et sources sous « Pour aller plus loin ». Aucun x:Name retiré
(vérifié par script), aucune fonction retirée. Changements visibles :
- libellés : « Préparer une partie », « Fin de partie », « Garder pendant les parties (bascule) », « Estimer la place
  gagnée » (ex-Analyser), « Vider le cache DNS (adresses Internet) » ;
- Console : nouveau bouton `BtnConsoleRecommandes` (« Appliquer les réglages recommandés » : `Invoke-ReglagesRecommandes`,
  réglages `Defaut` non appliqués, confirmation, valeurs d'origine sauvegardées comme avant) ; profils de ventilation,
  réglages AMD et liste Armoury Crate / Windows repliés (boutons « Copier » visibles) ;
- Mémoire : boutons de purge sous « Afficher les outils de diagnostic » ;
- Maintenance : point de restauration en tête, « Tout rétablir » ensuite, DISM / SFC / disques / alimentation / divers
  sous « Outils avancés » ; cartes des modules toujours en bas (marqueur inchangé) ;
- journal masqué, donc messages de fin ajoutés : point de restauration, nettoyage, optimisation, « Tout rétablir » ; la
  barre d'état affiche « Terminé : <tâche> (n s). » à la fin de chaque tâche.
- Barre de titre sombre : `[OptimiseurPC.Affichage]::BarreTitreSombre` (DwmSetWindowAttribute, attribut 20, valeur TRUE),
  appelée à `SourceInitialized`, sans effet si Windows ne le gère pas. `ManipulationBoundaryFeedback` neutralisé (la
  fenêtre ne « rebondit » pas en fin de défilement au doigt).

## 7. Glyphes (Segoe Fluent Icons, repli Segoe MDL2 Assets)

Source : Microsoft Learn, « Segoe Fluent Icons font »
(https://learn.microsoft.com/en-us/windows/apps/design/style/segoe-fluent-icons-font), relu le 27/11/2026. Chaque code
ci-dessous a été lu dans le tableau officiel. La page indique que Segoe Fluent Icons remplace Segoe MDL2 Assets depuis
Windows 11 et n'est pas installée par défaut sous Windows 10 (repli MDL2 : certains glyphes récents peuvent y manquer).

| Code | Nom officiel | Usage |
|---|---|---|
| E80F | Home | menu : Accueil |
| ECA5 | Tiles | menu : Tableau de bord |
| E95E | Health | menu : Bilan ; tuile « Vérifier ma console » |
| E967 | GameConsole | menu : Console |
| E7FC | Game | menu : Jeux ; tuile « Mes jeux » |
| EC4A | SpeedHigh | menu : Mesure |
| E701 | Wifi | menu : Réseau ; tuile « Wi-Fi et jeu en nuage » ; indicateur Wi-Fi |
| EA99 | Broom | menu : Nettoyage |
| EEA1 | CPU | menu : Mémoire (la police n'a pas de glyphe « mémoire ») |
| E7E8 | PowerButton | menu : Démarrage |
| E71D | AllApps | menu : Logiciels |
| E90F | Repair | menu : Maintenance |
| E897 | Help | menu : Aide ; tuile « Un souci ? Aide » |
| E7C3 | Page | menu : onglet sans icône déclarée |
| E990 | XboxOneConsole | bandeau : icône de l'application |
| E72B | Back | bandeau : bouton Accueil |
| E72C | Refresh | accueil : Actualiser |
| E946 | Info | accueil : lecture en cours / état non lu |
| EC61 | CompletedSolid | accueil : console prête |
| E7BA | Warning | accueil : points à regarder |
| E83F / E83E / E855 / E850 | Battery10 / BatteryCharging9 / Battery5 / Battery0 | accueil : batterie (pleine, branchée, moyenne, faible) |
| EDA2 | HardDrive | accueil : place libre |
| E945 | LightningBolt | tuile « Optimiser en un geste » |
| E768 | Play | tuile « Préparer une partie » |
| E9D9 | Diagnostic | Aide : « Vérifier que tout fonctionne » (même glyphe que la carte de l'autotest) |
| E7A7 | Undo | Aide : « Annuler toutes mes modifications » |
| E81C | History | Aide : « Créer un point de restauration » |
| E736 | ReadingMode | Aide : « Lire le guide » |

Cohérent avec l'agent 3 (E701, E7FC, E9D9, E946, E7BA). Chevrons, coches et flèches de tri : tracés (Path), sans police.

## 8. Points incertains (rendu non vu, essais à faire sur la console)

1. Lecture de tout le XAML par `XamlReader.Load` : modèles relus un par un (TargetName, parties requises, propriétés
   existantes vérifiés par script), mais une erreur de chargement empêcherait la fenêtre de s'ouvrir : premier lancement
   à surveiller (message « Erreur au démarrage » et journal).
2. `Padding` des zones de texte : le modèle reprend la structure Aero2 (Padding non relié dans le modèle, comme Windows) ;
   si le texte colle au bord, relier `Margin="{TemplateBinding Padding}"` sur `PART_ContentHost`.
3. Masquage du menu par `Trigger Property="Tag" Value="Simple"` sur le TabControl (comparaison de chaînes) : à vérifier.
4. `PanningMode` sur tous les ScrollViewer : défilement au doigt attendu ; une grille imbriquée dans une page ne
   « passe pas la main » à la page en bout de liste (limite WPF connue).
5. ProgressBar : modèle Windows (coins carrés) ; seules les couleurs sont sûres.
6. Wi-Fi : sous Windows 11 24H2, le nom du réseau exige l'autorisation de localisation : l'accueil affiche alors
   « Connecté, signal … » sans nom. Qualité en mots : seuils 80 / 60 / 40 % (déduction).
7. Barre de titre sombre : attribut 20 documenté par Microsoft, effet non vu.
8. Polices d'icônes : présentes sous Windows 11 ; EEA1, EC4A, ECA5, EDA2 pourraient manquer dans MDL2 (Windows 10).
9. Tuiles : 3 x 2 au-delà de 720 points de large ; à vérifier en mode avancé (menu de 232 points) sur 1280 points.

## 9. Demandes aux autres modules et à l'agent principal

- Agents 2 et 3 : styles implicites demandés en place (TabItem des sous-onglets, ComboBox et sa liste, CheckBox, TextBox
  fond `Saisie` et curseur clair, DataGridColumnHeader, Expander « Details » à en-tête de 44 px avec chevron, Button
  MinHeight 40). Les `MinHeight="32"` / `"36"` posés localement sur des ComboBox (Mesure) peuvent être retirés (40 par
  défaut). Les styles locaux de sous-onglets (Bilan, Jeux) peuvent être retirés.
- Autotest : `DataGrid.RowStyle` local sans `BasedOn` : ajouter `BasedOn="{StaticResource {x:Type DataGridRow}}"` pour
  garder le survol du thème.
- Modules : pour ouvrir une page, préférer `Show-Page -Onglet … -SousOnglet …` (chargement à la demande compris).
  Tout nom placé dans un modèle local doit rester unique dans la fenêtre (contrôle des doublons).
- Agent principal : `$script:AppVersion` passé à '1.6' par l'agent principal (publication) ; LISEZMOI section 0 à mettre à jour (ouverture
  sur l'Accueil et non sur le Bilan ; « Préparer une partie » / « Fin de partie » ; autotest depuis Aide > « Vérifier que
  tout fonctionne » ; outils DISM/SFC sous Maintenance > « Outils avancés ») ; `nouveautes.txt` ; GUIDE_DEV §9 : nouvelles
  clés (`PinceauAccentDoux`, `PinceauAlerteDoux`, `Tuile`, `TuileIcone`, `TuileTitre`, `TuileTexte`, `BoutonSegment`,
  `BoutonRond`, `FocusClavier`, `EntreeMenu`, `MenuLateral`) et la fonction `Show-Page`.

## Corrections après la vérification indépendante (agent principal, 27/11/2026)
- Texte noir hérité du style Windows du TabItem dans le contenu des pages : `Set-TexteClairOnglets` (voir GUIDE_DEV §9).
- Repli : retire aussi `Control.Template`, `OverridesDefaultStyle`, les couleurs des styles ComboBox / ComboBoxItem / TabItem
  et les tailles du style EntreeMenu ; erreur du premier chargement lue depuis le texte (numéro de ligne réel) et
  ajoutée au message d'erreur fatal si le second chargement échoue aussi.
- Tuiles plus compactes (Padding 16,12, MinHeight 112, icône 24) ; entrées du menu à 40 points sans marge (13 × 40 = 520).
- Seuils Wi-Fi de l'accueil alignés sur la page Réseau (faible sous 60 %, bon à partir de 80 %).
- « Autre connexion active » : seulement une carte câblée physique active (VPN, Hyper-V, WSL, Bluetooth exclus).
