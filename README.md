# Optimisation ROG Xbox Ally X

Optimiseur PC : application Windows PowerShell 5.1 + WPF d'optimisation de Windows 11, adaptée à la console **ASUS ROG Xbox Ally X** (référence RC73XA, Ryzen Z2 Extreme, mode Xbox). Elle fonctionne aussi sur un PC Windows 11 ordinaire (profil console désactivé).

Version : **1.6** (novembre 2026) ; lanceur **OptimiseurXboxAllyX.exe 1.0**.

Interface sombre pensée pour le doigt et pour les débutants : écran d'accueil à 6 grandes tuiles en mots simples (optimiser, préparer une partie, mes jeux, vérifier la console, Wi-Fi et jeu en nuage, aide), mode avancé pour tous les onglets.

> L'application a été vérifiée par analyse statique du code (syntaxe PowerShell et C#, XAML, cohérence de l'interface) mais **n'a encore jamais été exécutée sur la console**. Premier lancement conseillé : tuile « Un souci ? Aide » > « Créer un point de restauration », puis « Vérifier que tout fonctionne » (rapport à transmettre), puis, en mode avancé, Mesure > Relevé technique.

## Utilisation

1. Télécharger le dépôt (*Code > Download ZIP*) et extraire le dossier [`OptimiseurPC/`](OptimiseurPC/), par exemple dans Documents.
2. Sur la console, passer en mode bureau Windows.
3. Double-cliquer sur `OptimiseurXboxAllyX.exe` (demande les droits administrateur au moment d'ouvrir l'Optimiseur).
4. Suivre la section 0 « Démarrage rapide » de [`OptimiseurPC/LISEZMOI.txt`](OptimiseurPC/LISEZMOI.txt).

`Lancer_OptimiseurPC.bat` reste disponible comme lanceur de secours, sans recherche de mise à jour.

### Mise à jour automatique

À chaque lancement, `OptimiseurXboxAllyX.exe` lit [`OptimiseurPC/version.json`](OptimiseurPC/version.json) sur ce dépôt. Si une version plus récente est publiée, il affiche ses nouveautés et demande l'accord avant d'installer. Chaque fichier est contrôlé (taille et SHA-256) avant tout remplacement ; la version remplacée est conservée dans `ancienne_version`. Sans connexion, l'Optimiseur s'ouvre normalement.

Le dépôt doit rester **public** pour que le lanceur puisse lire les fichiers sans compte.

Sécurité : les fichiers sont contrôlés mais non signés ; le compte GitHub est la seule garantie. Garder la double authentification activée, ne jamais renommer ni supprimer le compte ou le dépôt (un tiers pourrait reprendre le nom libéré), relire ce qui est publié.

## Fonctions principales

| Page | Rôle |
|---|---|
| Accueil | État de la console en une phrase et 6 grandes tuiles : optimiser en un geste, préparer une partie, mes jeux, vérifier ma console, Wi-Fi et jeu en nuage, aide |
| Aide | Vérifier que tout fonctionne (autotest), annuler toutes les modifications, point de restauration, guide, questions fréquentes |
| Tableau de bord | Vue d'ensemble, optimisation rapide, « Préparer une partie » et « Fin de partie » |
| Bilan | Avant de jouer (feu tricolore et liste de ce qu'il faut faire), mode Xbox, batterie et veille, système, écran et téléviseur |
| Console | Réglages Windows adaptés à la console, ventilation et puissance (profils Armoury Crate SE à saisir), réglages AMD guidés |
| Jeux | 40 fiches de jeux (réglages conseillés), détection des jeux installés, notes personnelles, recherche de la page de réglages du jeu sur [ROG Ally Life](https://rogallylife.com/rog-xbox-ally-x-game-settings/) (site tiers, ouverte dans le navigateur) |
| Mesure | Relevé technique, session de jeu (températures, processeur, circuit graphique, batterie), essai avant / après guidé avec verdict, images par seconde via PresentMon (Intel, téléchargé sur demande et vérifié) |
| Réseau | Ma connexion (qualité du Wi-Fi en mots simples), débit Internet, optimiser le Wi-Fi, jeu en nuage (Xbox Cloud Gaming), lecture à distance depuis une Xbox Series |
| Nettoyage, Mémoire, Démarrage, Logiciels | Nettoyage ciblé, cache mémoire, programmes au démarrage, programmes en cours et désinstallation |
| Maintenance | Point de restauration, « Tout rétablir », réparations, autotest en lecture seule avec rapport à transmettre |

Les pages autres que l'Accueil et l'Aide sont dans le menu du **mode avancé** (bouton du bandeau).

## Principes de sécurité

- Aucune écriture dans le matériel : les réglages Armoury Crate SE (puissance, ventilation) sont **guidés**, à saisir par l'utilisateur.
- Secure Boot et TPM ne sont jamais modifiés (lecture seule).
- Réglages AMD guidés, non appliqués automatiquement.
- Chaque modification est réversible : valeur d'origine sauvegardée, bouton « Tout rétablir ».
- Composants protégés : Xbox, Game Bar, Microsoft Store, Gaming Services, Edge, Armoury Crate, pilotes AMD, lanceurs (Xbox / Game Pass, Steam, Epic, EA, Ubisoft, Battle.net).

## Organisation du dépôt

```
OptimiseurPC/        Fichiers publiés : script, lanceur .exe, version.json (lu par le lanceur), LISEZMOI, .bat
src/                 Sources : base.ps1 et modules jeux, console, mesure, reseau, autotest ; nouveautes.txt
  GUIDE_DEV.md       Guide du développeur (régions, API interne, pièges PowerShell 5.1, publication)
outils/              Assemblage, contrôle statique, empaquetage (Python 3)
  lanceur/           Sources C# du lanceur (.NET Framework 4.8), manifeste, icône, tests
```

## Reconstruire après une modification des sources

```bash
python3 -I outils/assembler.py                          # produit build/OptimiseurPC.ps1
python3 -I outils/controle.py build/OptimiseurPC.ps1    # doit se terminer par « RÉSULTAT : OK »
sh outils/construire_lanceur.sh                         # seulement si outils/lanceur/*.cs a changé
python3 -I outils/empaqueter.py                         # met à jour OptimiseurPC/ (dont version.json) et build/OptimiseurPC.zip
sh outils/lanceur/test/tester.sh                        # relancer après l'empaquetage : teste le version.json publié
```

Pour publier une mise à jour : augmenter `$script:AppVersion` dans `src/base.ps1`, décrire les nouveautés dans `src/nouveautes.txt`, reconstruire, puis pousser sur `main`. Le lanceur ne propose une mise à jour que si la version publiée est supérieure à la version installée.

Dépendances : `pip install lxml tree-sitter tree-sitter-powershell tree-sitter-c-sharp` ; pour le lanceur, `apt-get install mono-mcs mono-devel binutils-mingw-w64-x86-64 cpp`.

## Limites

- Les fonctions qui lisent le matériel (capteurs ASUS, batterie, Wi-Fi natif, état du mode Xbox) reposent en partie sur des interfaces non documentées : elles sont à valider avec le relevé technique.
- Les gains annoncés (mémoire, Wi-Fi, ventilation) proviennent de sources publiques (Microsoft, ASUS, AMD, presse spécialisée) et n'ont pas été mesurés sur la console.
- Le lanceur n'est pas signé numériquement : Windows SmartScreen peut afficher un avertissement au premier lancement (« Informations complémentaires » puis « Exécuter quand même »).
- ROG Ally Life est un site indépendant : l'Optimiseur n'en copie aucun contenu, il cherche la page du jeu et l'ouvre dans le navigateur.
