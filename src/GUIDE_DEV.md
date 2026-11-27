# Guide des développeurs – Optimiseur PC, version 1.6

À lire en entier avant d'écrire une ligne. Il décrit le cadre commun aux quatre modules.

## 1. Le projet et ses contraintes

- Application Windows PowerShell 5.1 (pas PowerShell 7) avec interface WPF, lancée en administrateur par le lanceur
  `OptimiseurXboxAllyX.exe` (section 8) ou, en secours, par un fichier .bat. Un seul script livré (`OptimiseurPC.ps1`),
  assemblé à partir de `src/`.
- Aucune dépendance : pas de module à installer, pas d'exécutable tiers embarqué. Internet n'est requis que pour la
  recherche de mise à jour du lanceur, la recherche ROG Ally Life (onglet Jeux) et, sur demande explicite de
  l'utilisateur, le téléchargement vérifié de PresentMon 2.6.0 (onglet Mesure) : tous facultatifs.
- Appareil visé : console portable ASUS ROG Xbox Ally X (RC73XA), Windows 11 Famille, écran tactile 7 pouces
  1920x1080 à 150 % (environ 1280x720 points logiques). L'application doit aussi rester utilisable sur un PC ordinaire.
- L'application n'a JAMAIS été exécutée sur la console, et il n'y a pas de PowerShell dans cet environnement :
  rien ne peut être essayé. Conséquences :
  - tout appel à Windows, au matériel ou à une classe WMI est encadré par `try { ... } catch { ... }`, avec un
    repli et un message clair (« non disponible sur cet appareil ») ;
  - une valeur lue par une interface non documentée ou non validée est affichée comme « à valider », jamais comme certaine ;
  - le code doit passer les contrôles statiques (section 7) sans erreur.
- Lecture seule par défaut. Toute écriture (registre, réglage Windows) : confirmation préalable (`Confirm-Action`),
  sauvegarde de la valeur d'origine, restauration possible, inscription dans `$script:Restaurations` (section 3).
- Rien n'est jamais écrit dans le matériel (interface ASUS : lecture seule). Secure Boot et le TPM ne sont jamais modifiés.
- Tout est en français : interface, journal, commentaires, noms de fonctions (verbe approuvé en anglais + nom
  français, par exemple `Get-EtatBatterie`). Ton sobre, phrases courtes, pas d'emoji. Vouvoiement.
- Les textes affichés reprennent les faits établis par la recherche (recherche menée pendant le développement, non incluse dans le dépôt),
  sans rien inventer. Quand un fait est incertain, le texte le dit.

## 2. Organisation des sources

```
src/
  base.ps1            script de base avec des marqueurs (propriété de l'agent principal : NE PAS MODIFIER)
  GUIDE_DEV.md        ce guide
  jeux/               module Jeux
  console/            module Console et bilan
  mesure/             module Mesure et diagnostic
  reseau/             module Réseau et jeu en nuage
  autotest/           autotest en lecture seule (carte de l'onglet Maintenance)
```

Chaque module ne modifie QUE les fichiers de son dossier. Un fichier de module porte le nom d'une région ;
l'assembleur insère son contenu à l'emplacement du marqueur de même nom dans `base.ps1`.

| Fichier du module | Où il est inséré | Ce qu'il contient |
|---|---|---|
| `csharp.ps1` | niveau script, après les types C# de la base | here-strings C# du module et leur `Add-Type` |
| `globales.ps1` | niveau script, après les variables globales de la base | variables `$script:` du module |
| `codecommun.ps1` | À L'INTÉRIEUR de la here-string `$CodeCommun = @' ... '@` | fonctions utilisables dans l'interface ET dans les tâches de fond |
| `donnees.ps1` | niveau script, après les données de la base | tables de données, textes longs |
| `xaml_onglet_bilan.xml` (module console), `xaml_onglet_jeux.xml`, `xaml_onglet_mesure.xml`, `xaml_onglet_reseau.xml` | dans le `TabControl` principal | un `<TabItem x:Name="Onglet…" Header="…">` complet |
| `xaml_cartes_maintenance.xml` | en bas de l'onglet Maintenance (modules console et autotest) | une ou plusieurs cartes `<Border Style="{StaticResource Carte}">` |
| `ui.ps1` | niveau script, fin de la section 6 | fonctions d'interface (fil de l'interface) |
| `handlers.ps1` | dans le bloc `try { … }` de la section 7, avant l'ouverture de la fenêtre | gestionnaires d'événements et enregistrements (indentation : 4 espaces) |

Dans un fichier de région, une ligne `#@@INCLURE:fichier@@` est remplacée par le contenu brut du fichier
(chemin relatif au dossier du module) : utile pour un gros JSON placé dans une here-string.

Un fichier `NOTES.md` par module (non assemblé) : ce qui est fait, ce qui reste incertain, les essais à faire
sur la console, les lignes à ajouter au LISEZMOI.

### Règles propres à certaines régions

- `codecommun.ps1` est inséré dans une here-string à guillemets simples. Interdits : toute ligne qui commence
  par `'@`, et toute here-string `@'`. Pas d'accès à `$script:UI` ni à l'interface (une tâche de fond n'a pas
  de fenêtre). Journal depuis une tâche : `Write-Log 'message'`. Résultat : `$Sync.Resultat = …`. Paramètres : `$Entree`.
- `csharp.ps1` : chaque here-string doit s'appeler `$CodeCSharp<Nom>` (le contrôle C# repère ce préfixe) et son
  `Add-Type` doit être protégé : `if (-not ('OptimiseurPC.<Type>' -as [type])) { Add-Type -TypeDefinition $CodeCSharp<Nom> -Language CSharp }`.
  C# 5 uniquement : pas de chaîne interpolée `$"…"`, pas de `?.`, `??` toléré mais évité, pas de `=>` pour un
  membre, pas de `out var`, pas de `nameof`. Espace de noms `OptimiseurPC`. Un échec de compilation ne doit pas
  empêcher l'application de démarrer : entourer l'`Add-Type` d'un `try/catch` et tester la présence du type avant usage.
- Fichiers XAML : ils sont insérés dans la here-string `$Xaml`. Les apostrophes typographiques (’) y sont
  permises. Échapper `&` (`&amp;`), `<`, `>` et `"` dans les attributs. Saut de ligne dans un attribut `Text` : `&#x0a;`.
  Toujours `x:Name` (jamais `Name`). Aucune ligne ne commence par `'@`.

## 3. Ce que fournit la base (à utiliser, ne pas réécrire)

### Interface

- `Write-Journal 'texte'` : ligne dans le journal (fenêtre et fichier).
- `Set-Statut 'texte'` : barre d'état.
- `Show-Message 'texte'` et `Show-Message 'texte' -Avertissement` : boîte de message.
- `Confirm-Action 'question'` : renvoie `$true` si l'utilisateur accepte.
- `Invoke-Securise { … }` : à mettre autour du corps de CHAQUE gestionnaire (curseur d'attente, erreurs affichées).
- `Set-PressePapiers $texte`, `Get-Selection $grille` (éléments cochés d'une DataGrid), `Start-Console -Titre 't' -Commande 'c'`.
- `Format-Taille $octets` : texte lisible (Mo, Go).
- Registre : `Get-ValeurRegistre -Cle 'HKEY_LOCAL_MACHINE\…' -Nom 'x'` renvoie `@{ Existe; Valeur; Type }` ;
  `Set-ValeurRegistre -Cle … -Nom … -Type 'DWord' -Valeur 0` ; `Remove-ValeurRegistre -Cle … -Nom …`.
  Racines acceptées : `HKEY_LOCAL_MACHINE\` et `HKEY_CURRENT_USER\`.
- Tous les contrôles nommés du XAML sont dans `$script:UI` (par exemple `$script:UI.BtnMesDemarrer`). Dans
  `handlers.ps1`, la variable locale `$UI` désigne la même table.

### Tâches de fond

```powershell
[void](Start-Tache -Nom 'Nom affiché' -Code '$Sync.Resultat = Get-QuelqueChose -Option $Entree.Option' -Entree @{ Option = 1 } -ALaFin {
    # exécuté dans le fil de l'interface quand la tâche est finie
    Show-MonResultat -Donnees $Sync.Resultat
})
```

- `-Code` est une CHAÎNE de code PowerShell, exécutée dans un autre fil avec les fonctions de `codecommun.ps1`,
  `$Entree` et `$Sync`. Pour un code de plusieurs lignes, construire la chaîne dans une variable (dans `ui.ps1` ou
  `handlers.ps1`, une here-string `@' … '@` est permise).
- Une seule tâche à la fois : si une tâche est en cours, `Start-Tache` affiche un message et renvoie `$false`.
  Pour enchaîner ou lancer au démarrage : `Add-TacheEnAttente { [void](Start-Tache …) }` (exécuté dès que la voie est libre).
- Le bouton « Annuler la tâche » arrête le pipeline : libérer les ressources dans des `finally`.
- Pour une tâche longue que l'utilisateur doit pouvoir terminer proprement (une mesure), utiliser un drapeau
  partagé, par exemple `$Sync.ArretMesure = $true`, lu par la boucle de la tâche.
- `$Sync` est une table synchronisée partagée ; n'y mettre que des données simples (pas d'objets WPF).

### Points d'extension

```powershell
# Chargement d'un onglet principal à sa première ouverture (clé = x:Name du TabItem).
# Ce bloc doit rester en LECTURE SEULE : l'autotest (onglet Maintenance) l'exécute pour vérifier chaque onglet.
$script:InitOnglets['OngletMesure'] = { Update-MesAffichage }
# Bloc léger exécuté une fois à l'ouverture de la fenêtre (rien de long ici)
[void]$script:InitDemarrage.Add({ Initialize-MonModule })
# Restauration proposée par le bouton « Tout rétablir » de la base
[void]$script:Restaurations.Add(@{ Nom = 'Bouton d''alimentation'; Existe = { Test-Path -LiteralPath $script:FichierSauvegardeVeille }; Action = { Restore-BoutonAlimentation } })
```

### Variables utiles

- `$script:DossierDonnees` : `C:\ProgramData\OptimiseurPC` (journal, sauvegardes ; y créer ses sous-dossiers).
- `$script:ModeConsole` (booléen : profil console actif), `$script:Appareil` (`.Modele`, `.Fabricant`, `.EstConsole`).
- `$script:AutreCompte` : `$true` si le compte administrateur diffère du compte de la session. Dans ce cas,
  `HKEY_CURRENT_USER` et `$env:LOCALAPPDATA` ne sont PAS ceux de l'utilisateur : le signaler ou désactiver la fonction.
- `$script:JeuxDetectes` : tableau de tables de hachage produit par le module Jeux après la détection
  (`Nom`, `Plateforme`, `Dossier`, `AppId`, `Octets`, et depuis la 1.3 : `Lecteur`, `MajEnAttente`, `DerniereMaj`
  quand ils sont connus). Peut être vide : toujours prévoir ce cas.
- `$script:AppVersion`.

### Listes dans une DataGrid

```powershell
$items = foreach ($d in $donnees) {
    $item = New-Object OptimiseurPC.Item      # propriétés : Selection, Nom, Description, Etat, Info, Avis, Source, Chemin, Cle, Id, Valeur
    $item.Nom = $d.Nom ; $item.Etat = 'Bon' ; $item.Info = '12 Go'
    $item
}
$script:UI.GrilleMesExemple.ItemsSource = @($items)
```

## 4. Modèles XAML

Styles disponibles : `Carte` (Border), `Titre`, `Note`, `TexteRetour` (TextBlock), `BoutonPrincipal`,
`BoutonAttention` (Button), `ModeleCase` (case à cocher d'une colonne de DataGrid). Ne pas créer de nouvelles
ressources dans `Window.Resources` (la base n'est pas modifiable) : mettre les styles propres au module en
ressources locales de son onglet si nécessaire.

```xml
<TabItem x:Name="OngletMesure" Header="Mesure">
    <ScrollViewer VerticalScrollBarVisibility="Auto">
        <StackPanel Margin="12,12,0,0">
            <Border Style="{StaticResource Carte}">
                <StackPanel>
                    <TextBlock Style="{StaticResource Titre}" Text="Titre de la carte"/>
                    <TextBlock Style="{StaticResource Note}" Text="Explication courte de ce que fait la carte et de ses limites."/>
                    <TextBlock x:Name="TxtMesEtat" TextWrapping="Wrap" Margin="0,0,0,10"/>
                    <WrapPanel>
                        <Button x:Name="BtnMesLancer" Style="{StaticResource BoutonPrincipal}" Content="Lancer"/>
                        <Button x:Name="BtnMesOuvrir" Content="Ouvrir le dossier"/>
                    </WrapPanel>
                </StackPanel>
            </Border>
        </StackPanel>
    </ScrollViewer>
</TabItem>
```

Liste : `<DataGrid x:Name="GrilleMesX" Height="260">` avec des `DataGridTextColumn Binding="{Binding Nom}"
IsReadOnly="True"` (voir les onglets existants de `base.ps1`). Texte long en lecture seule : `<TextBox
IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB"
MaxHeight="460" VerticalScrollBarVisibility="Auto"/>`. Voyant d'état : un `TextBlock` dont on change `Text` et
`Foreground` (vert `#067647`, orange `#B54708`, rouge `#B42318`, gris `#4B5563`).

Règles : un onglet principal = un `ScrollViewer` vertical ; pas de largeur fixe supérieure à 1100 ; boutons au
style par défaut (assez grands pour le doigt) ; sous-onglets permis (`TabControl` interne) quand un onglet
regroupe plusieurs sujets ; chaque bouton a un gestionnaire.

Préfixes de noms obligatoires pour TOUS les contrôles et TOUTES les fonctions d'un module (évite les doublons) :

| Module | Contrôles XAML | Fonctions et variables |
|---|---|---|
| jeux | noms existants conservés ; nouveaux : `…Jeux…` ou `…Jx…` | `…Jeu…`, `…Jeux…`, `…Fiche…` |
| console | `…Bil…` (bilan), `…Xbm…` (mode Xbox), `…Bat…`, `…Vei…`, `…Ecr…`, `…Sys…` | noms contenant le même radical |
| mesure | `…Mes…`, `…Diag…`, `…Sto…`, `…Asus…`, `…Rel…` | idem |
| reseau | `…Res…`, `…Wifi…`, `…Nuage…` | idem |
| autotest | `…Auto…` | idem |

Exemples : `BtnMesDemarrer`, `TxtBatEtat`, `GrilleStoLecteurs`, `Get-MesEchantillon`, `$script:BatSauvegarde`.

## 5. Pièges de Windows PowerShell 5.1 (contrôlés en partie par l'outil)

1. Apostrophes. Dans une chaîne à guillemets simples, l'apostrophe typographique `’` FERME la chaîne : la
   doubler (`'l’’état'`) ou employer des guillemets doubles (`"l’état"`). L'apostrophe droite se double aussi (`'l''état'`).
2. Rien de PowerShell 7 : pas de `??`, `?.`, `&&`, `||`, d'opérateur ternaire, de `ForEach-Object -Parallel`,
   de `ConvertFrom-Json -AsHashtable` ni `-Depth`, de `Join-String`.
3. `ConvertFrom-Json` renvoie un tableau non déroulé : écrire `foreach ($e in ($texte | ConvertFrom-Json)) { … }`.
   `ConvertTo-Json` : toujours `-Depth 6` ou plus.
4. Une fonction qui renvoie un tableau le voit « déroulé » : appeler avec `@( Ma-Fonction )`.
5. Littéraux hexadécimaux au-delà de `0x7FFFFFFF` : devenus négatifs. Écrire `[uint32]2147483648` ou
   `[Convert]::ToUInt32('80000000', 16)`.
6. Windows en français : `Get-Counter`, `netsh`, `powercfg /a`, `powercfg /query`, `ipconfig` renvoient des
   textes TRADUITS. Ne jamais analyser un libellé. Préférer `Get-CimInstance` (classes `Win32_PerfFormattedData_*`,
   indépendantes de la langue), les valeurs numériques, les GUID, les API .NET.
7. Nombres et dates : la culture est fr-FR. Pour lire un nombre écrit avec un point (fichier CSV d'un outil) :
   `[double]::Parse($t, [Globalization.CultureInfo]::InvariantCulture)`. Pour écrire un CSV relisible : même culture invariante.
8. Fichiers : écrire en UTF-8 (`[IO.File]::WriteAllText($chemin, $texte, [Text.Encoding]::UTF8)`), lire avec `-Encoding UTF8`.
9. `$ErrorActionPreference` vaut `Continue` : dans un `try`, ajouter `-ErrorAction Stop` aux commandes dont l'échec doit être capté.
10. Interface WPF : on ne touche aux contrôles que dans le fil de l'interface (`ui.ps1`, `handlers.ps1`), jamais dans une tâche.
11. Gestionnaires : écrire exactement `$UI.BtnNom.Add_Click({ Invoke-Securise { … } })`. Dans un bloc de
    gestionnaire, les variables locales du script appelant ne sont pas visibles : passer par `$script:`.
12. Pas de `Write-Host` ni de sortie non capturée : une valeur renvoyée par mégarde dans un gestionnaire est
    ignorée, mais dans une fonction elle pollue le résultat (préfixer par `[void]` ou `| Out-Null`).
13. La console n'a pas de clavier : aucune fonction ne doit exiger un raccourci clavier sans autre moyen (bouton, tactile).
14. Processus 64 bits, administrateur, mode STA. Les lecteurs réseau de l'utilisateur ne sont pas visibles.

## 6. Qualité attendue

- Fonctions courtes, commentées en une ligne quand l'intention n'est pas évidente.
- Aucune action destructive hors de ce que prévoit la proposition (pas de suppression de fichiers, de paquets ou de services en plus).
- Chaque message à l'utilisateur dit ce qui a été fait et, s'il y a lieu, comment revenir en arrière.
- Les seuils, chemins, noms de classes ou de propriétés non vérifiés sont regroupés en tête de fichier dans des
  variables nommées, avec un commentaire « à valider sur la console ».

## 7. Contrôles obligatoires avant de rendre

```bash
# le module seul avec la base
python3 -I outils/assembler.py --modules <module> --out /tmp/<module>_seul.ps1 \
  && python3 -I outils/controle.py /tmp/<module>_seul.ps1
# tous les modules présents (les autres peuvent être en cours d'écriture : ne corriger que ses propres erreurs)
python3 -I outils/assembler.py --out /tmp/<module>_tout.ps1 \
  && python3 -I outils/controle.py /tmp/<module>_tout.ps1
```

Le premier contrôle doit se terminer par `RÉSULTAT : OK`. Pendant le développement d'un module, toujours écrire
dans `/tmp/…` : l'assemblage vers le fichier par défaut (`build/`) est réservé à la publication (section 8). La ligne « Fonctions appelées sans définition » est un avertissement : vérifier que
chaque nom listé est bien une commande native de Windows PowerShell 5.1 ou une fonction définie par un autre module.
Si le contrôle de syntaxe signale une construction pourtant valide, la simplifier plutôt que l'ignorer, et le noter dans `NOTES.md`.

## 8. Publication d'une version et lanceur

Le lanceur `OptimiseurPC/OptimiseurXboxAllyX.exe` (sources : `outils/lanceur/`) lit à chaque lancement
`https://raw.githubusercontent.com/jafarst/optimisation-rog-xbox-ally-x/main/OptimiseurPC/version.json`.
Il compare `version` à la valeur de `$script:AppVersion` du script installé, et `lanceur.version` à sa propre
constante `VersionTexte` (`outils/lanceur/Lanceur.cs`).

1. Augmenter `$script:AppVersion` dans `src/base.ps1` (sinon aucune mise à jour n'est proposée).
2. Remplacer le contenu de `src/nouveautes.txt` (lignes « - », affichées par le lanceur, 12 au plus).
3. `python3 -I outils/assembler.py` puis `python3 -I outils/controle.py build/OptimiseurPC.ps1`.
4. Si le lanceur a changé : augmenter `VersionTexte`, `sh outils/construire_lanceur.sh`, `sh outils/lanceur/test/tester.sh`.
   Ne pas recompiler sans changement : chaque compilation produit un fichier différent.
5. `python3 -I outils/empaqueter.py` (régénère `OptimiseurPC/version.json` : tailles et SHA-256 ; refuse un exe
   dont la version ne correspond pas à `VersionTexte`).
6. `sh outils/lanceur/test/tester.sh` APRÈS l'empaquetage : les tests lisent le `version.json` qui sera publié.
7. Pousser sur `main` en un seul commit (script et `version.json` ensemble). Pendant les quelques minutes du cache
   de GitHub, une empreinte peut ne pas correspondre : le lanceur refuse alors l'installation sans rien modifier
   et la proposera au lancement suivant.

Le lanceur lit `$script:AppVersion` dans tout le script (ligne de la forme `$script:AppVersion = '1.4'`, en début de
ligne) : ne pas changer cette forme.

Sécurité : le compte GitHub `jafarst` est la seule garantie (pas de signature). Une personne qui prendrait le contrôle
du dépôt pourrait publier un script lancé en administrateur après un clic sur « Oui ». Donc : authentification à deux
facteurs sur le compte ; ne jamais renommer ni supprimer le compte ou le dépôt tant que des lanceurs sont installés
(le nom libéré pourrait être repris : publier d'abord une version dont le lanceur ne cherche plus de mise à jour) ;
relire ce qui est poussé. Durcissement possible plus tard : signature RSA de `version.json` (clé privée gardée hors
du dépôt), ou lecture par l'identifiant numérique du dépôt (API GitHub) contre la reprise du nom.

Règles du manifeste, vérifiées par le lanceur : noms de fichiers simples (lettres, chiffres, `._-`), extensions
`.ps1 .txt .bat .md`, `OptimiseurPC.ps1` obligatoire, 20 fichiers et 32 Mo par fichier au plus, lanceur en `.exe`.

## 9. Refonte 1.6 : thème sombre et interface simple (contrat commun)

Cette section remplace les couleurs et exemples de mise en page des sections précédentes (thème clair de la 1.5) :
en cas de contradiction, c'est elle qui s'applique.

Public visé : une personne qui s'y connaît peu. Choix de l'utilisateur : écran d'accueil simple (6 grandes tuiles) +
« Mode avancé » qui garde tous les onglets ; thème sombre, accent vert, icônes Segoe Fluent Icons.

### Couleurs (aucune couleur écrite en dur)
| Nom | Valeur | Usage |
|---|---|---|
| Fond / Panneau | #15171C / #101216 | fond de fenêtre / menu latéral, bandeaux |
| Carte / CarteSurvol | #1F232B / #272C36 | cartes, lignes de grille / survol, lignes alternées |
| Bordure / Saisie | #303644 / #12151A | bordures / fond des zones de saisie |
| Texte / TexteSecondaire / TexteDiscret | #E8EAED / #A7AFBD / #7D8594 | texte principal / notes / mentions discrètes |
| Accent / AccentSurvol / AccentPresse / TexteSurAccent | #2BD67B / #4BE393 / #1FA463 / #0B140F | boutons principaux (texte sombre sur vert) |
| Ok / Attention / Alerte / Info | #3DDC84 / #F5B041 / #FF6B6B / #60A5FA | états (voyants, verdicts, messages) |
| AccentDoux / AlerteDoux | teintes transparentes (XAML seulement) | sélection, survol des actions risquées |

- XAML : `{StaticResource Pinceau<Nom>}` (ex. `Foreground="{StaticResource PinceauTexteSecondaire}"`).
- Code : `Get-Pinceau 'Ok'` renvoie un pinceau figé ; `$script:Couleurs.Ok` renvoie « #3DDC84 ». Les tables de couleurs
  propres aux modules (états, voyants) doivent pointer vers ces valeurs.
- `python3 -I outils/couleurs.py` liste les couleurs encore écrites en dur (objectif : aucune hors base.ps1).

### Styles disponibles (Window.Resources)
`Carte`, `Titre`, `SousTitre`, `Note`, `TexteDiscret`, `TexteRetour`, `Icone` (police d'icônes), `EnBref` (encadré
d'introduction à liseré vert), `Details` (Expander replié « Pour aller plus loin »), `BoutonPrincipal` (vert, une seule
action principale par carte), `BoutonSecondaire`, `BoutonAttention` (actions risquées), `ModeleCase`.

Ajoutés par la refonte (base) : `BoutonSegment`, `BoutonRond`, `Tuile`, `TuileIcone`, `TuileTitre`, `TuileTexte`,
`EntreeMenu` et `MenuLateral` (menu principal), `FocusClavier`, modèles de défilement, de listes et de grilles. Détail :
`src/NOTES_THEME.md`. Navigation : `Show-Page -Onglet <x:Name> [-SousOnglet <x:Name>]`. Le TabControl principal porte
Tag="Simple" en mode simple (menu masqué). Préférence d'affichage : `preferences_affichage.json` du dossier de données.

Filet de sécurité : si XamlReader refuse le XAML, la fenêtre est rechargée sans les setters Template/FocusVisualStyle
ni les ControlTemplate nommés de Window.Resources (`Remove-ModelesTheme`) ; l'erreur va dans `$script:ErreurTheme`,
le journal et le test d'autotest « Thème graphique chargé en entier ». Conséquence : ne placer AUCUN ControlTemplate
hors de Window.Resources (les styles locaux des modules ne seraient pas couverts).

Texte des pages : le style Windows du TabItem impose un texte noir, hérité par le contenu des onglets. `Set-TexteClairOnglets`
(appelée après le chargement de la fenêtre) pose la couleur Texte sur le contenu de chaque TabItem (parcours de l'arbre
logique). Un TabItem créé par le code après le chargement doit recevoir le même traitement.

### Règles de simplicité (chaque page et sous-onglet)
1. En tête : un encadré `EnBref` : 1 ou 2 phrases simples (« À quoi ça sert, que faire ») + l'action principale.
2. Le reste par ordre d'utilité ; détails techniques, sources, options expertes et longues explications dans un
   `Expander Style="{StaticResource Details}" Header="Pour aller plus loin"` replié.
3. Langage : vouvoiement, phrases courtes (moins de 20 mots), pas de sigle sans explication à la première occurrence
   (« puissance (TDP) », « VBS, une protection de Windows »), boutons au verbe d'action (« Vérifier », « Lancer »,
   « Annuler les changements »), messages d'erreur qui disent quoi faire.
4. Tactile : zones d'appui d'au moins 40 px de haut ; pas de petits contrôles serrés.
5. Ne jamais renommer ni supprimer un x:Name, un gestionnaire ou une fonction ; ne retirer aucune fonction de l'application.
