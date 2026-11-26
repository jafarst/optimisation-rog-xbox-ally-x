# Optimisation ROG Xbox Ally X

Optimiseur PC : application Windows PowerShell 5.1 + WPF d'optimisation de Windows 11, adaptée à la console **ASUS ROG Xbox Ally X** (référence RC73XA, Ryzen Z2 Extreme, mode Xbox). Elle fonctionne aussi sur un PC Windows 11 ordinaire (profil console désactivé).

Version : **1.3** (novembre 2026).

> L'application a été vérifiée par analyse statique du code (syntaxe PowerShell et C#, XAML, cohérence de l'interface) mais **n'a encore jamais été exécutée sur la console**. Premier lancement conseillé : Maintenance > Créer un point de restauration, puis Mesure > Relevé technique.

## Utilisation

1. Télécharger le dossier [`OptimiseurPC/`](OptimiseurPC/) (ou le dépôt complet via *Code > Download ZIP*).
2. Sur la console, passer en mode bureau Windows.
3. Double-cliquer sur `Lancer_OptimiseurPC.bat` (demande les droits administrateur).
4. Suivre la section 0 « Démarrage rapide » de [`OptimiseurPC/LISEZMOI.txt`](OptimiseurPC/LISEZMOI.txt).

## Fonctions principales

| Onglet | Rôle |
|---|---|
| Tableau de bord | Vue d'ensemble, optimisation rapide, « Préparer une session de jeu » et « Fin de session » |
| Bilan | Avant de jouer, mode Xbox, batterie et veille, système, écran et téléviseur |
| Console | Réglages Windows adaptés à la console, ventilation et puissance (profils Armoury Crate SE à saisir), réglages AMD guidés |
| Jeux | 40 fiches de jeux (réglages conseillés), détection des jeux installés, notes personnelles |
| Mesure | Relevé technique, mesure d'une session (températures, processeur, circuit graphique, batterie), images par seconde via PresentMon (optionnel) |
| Réseau | Wi-Fi (bande, signal, mode flux), test de connexion, jeu en nuage (Xbox Cloud Gaming) et lecture à distance depuis une Xbox Series |
| Nettoyage, Mémoire, Démarrage, Logiciels | Nettoyage ciblé, cache mémoire, programmes au démarrage, programmes en cours et désinstallation |
| Maintenance | Point de restauration, « Tout rétablir », réparations |

## Principes de sécurité

- Aucune écriture dans le matériel : les réglages Armoury Crate SE (puissance, ventilation) sont **guidés**, à saisir par l'utilisateur.
- Secure Boot et TPM ne sont jamais modifiés (lecture seule).
- Réglages AMD guidés, non appliqués automatiquement.
- Chaque modification est réversible : valeur d'origine sauvegardée, bouton « Tout rétablir ».
- Composants protégés : Xbox, Game Bar, Microsoft Store, Gaming Services, Edge, Armoury Crate, pilotes AMD, lanceurs (Xbox / Game Pass, Steam, Epic, EA, Ubisoft, Battle.net).

## Organisation du dépôt

```
OptimiseurPC/        Fichiers prêts pour Windows (UTF-8 avec BOM, fins de ligne CRLF)
src/                 Sources : base.ps1 et modules jeux, console, mesure, reseau
  GUIDE_DEV.md       Guide du développeur (régions, API interne, pièges PowerShell 5.1)
outils/              Assemblage, contrôle statique et empaquetage (Python 3)
```

## Reconstruire après une modification des sources

```bash
python3 -I outils/assembler.py                          # produit build/OptimiseurPC.ps1
python3 -I outils/controle.py build/OptimiseurPC.ps1    # doit se terminer par « RÉSULTAT : OK »
python3 -I outils/empaqueter.py                         # met à jour OptimiseurPC/ et build/OptimiseurPC.zip
```

Dépendances du contrôle : `pip install lxml tree-sitter tree-sitter-powershell tree-sitter-c-sharp`.

## Limites

- Les fonctions qui lisent le matériel (capteurs ASUS, batterie, Wi-Fi natif, état du mode Xbox) reposent en partie sur des interfaces non documentées : elles sont à valider avec le relevé technique.
- Les gains annoncés (mémoire, Wi-Fi, ventilation) proviennent de sources publiques (Microsoft, ASUS, AMD, presse spécialisée) et n'ont pas été mesurés sur la console.
