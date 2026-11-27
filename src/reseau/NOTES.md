# Module Réseau et jeu en nuage – notes (version 1.3, 26/11/2026 ; refonte 1.6 le 27/11/2026, section 7)

> Structure actuelle des sous-onglets et des textes : voir la section 7 « Refonte 1.6 ». Les sections 1 à 6 décrivent les
> fonctions (inchangées) avec les noms de la version 1.3.

## 1. Ce qui est fait

Nouvel onglet principal « Réseau » (`OngletReseau`), chargé à sa première ouverture
(`$script:InitOnglets['OngletReseau']`), avec cinq sous-onglets :

| Sous-onglet | Propositions | Contenu |
|---|---|---|
| Wi-Fi | P4-01, P4-06, P4-07, P4-12, P1-12 | Lecture en tâche de fond : API native wlanapi.dll (nom du réseau, bande, fréquence, canal, norme, qualité, RSSI, débits de liaison, état du balayage et du mode diffusion), repli Get-NetAdapter (état, vitesse de liaison, pilote), pilotes MediaTek Wi-Fi et Bluetooth (Win32_PnPSignedDriver), case « Autoriser l'ordinateur à éteindre ce périphérique » (lecture), route par défaut, service lfsvc (avertissement s'il est désactivé). Verdict : 2,4 GHz rouge, 5/6 GHz vert, signal faible orange, Ethernet actif vert. Consentement de localisation absent (code 5) : message et bouton vers `ms-settings:privacy-location`, sans erreur. Propriétés avancées en lecture ; bande préférée réglable seulement si un mot-clé de registre reconnu existe, avec sauvegarde, confirmation, restauration. |
| Test de connexion | P4-02 | 60 s en tâche de fond, `System.Net.NetworkInformation.Ping` (statut numérique) vers la passerelle et une adresse publique (1.1.1.1, puis 8.8.8.8, 9.9.9.9), alternées toutes les 200 ms : médiane, 95e centile, maximum, gigue, pertes, pics, détection de pics réguliers. Bouton d'arrêt propre (`$Sync.ResArretTest`). Résultat affiché (avec les 3 tests précédents de la séance), écrit au journal et dans `C:\ProgramData\OptimiseurPC\reseau\tests_connexion.txt`. Boutons Fast.com et Speedtest.net. |
| Optimiser le Wi-Fi | P4-05 (guide 3a), P4-03, P4-04, P4-11 | Guide pas à pas box et Wi-Fi ; mode flux (WlanSetInterface, opcodes 2 et 3) ; carte Wi-Fi en performances maximales sur secteur (powercfg, valeur sur batterie jamais touchée) ; contrôle en lecture seule du trafic de fond (optimisation de la distribution, BITS, `$script:JeuxDetectes[].MajEnAttente`, débit reçu sur 5 s, lanceurs ouverts) avec boutons Windows Update, téléchargements Steam, « Préparer une session de jeu » (fonction de la base). Rien n'est arrêté. |
| Jeu en nuage | P4-08, P4-09 (guide 3b) | Guide « meilleure image », ouverture de l'application Xbox (paquet `Microsoft.GamingApp`, identifiant lu dans le manifeste) et de xbox.com/play dans Edge ; fiche Better xCloud / XStreaming / Greenlight (DataGrid) ; liens vers les pages officielles ; installation et réglages de Better xCloud (texte) ; calcul de l'empreinte SHA-256 d'un fichier choisi (lecture seule). |
| Lecture à distance | P4-10, P4-13 (guide 3c) | Guide Series S ; rappel de la liaison utilisée (Ethernet actif ou non, d'après la dernière lecture) ; conseils station d'accueil, Bluetooth, 2,4 GHz, répéteurs. |

Écritures (les trois seules) :

| Écriture | Confirmation | Sauvegarde | Restauration |
|---|---|---|---|
| Mode flux (temporaire) | oui | état relu avant activation, noté au journal (aucune persistance) | bouton, « Tout rétablir », fermeture de la fenêtre (`Add_Closed`), déconnexion Wi-Fi (Windows) |
| Économie d'énergie Wi-Fi sur secteur | oui | `reseau\sauvegarde_wifi_alimentation.json` (GUID du mode actif, valeur secteur), écrite AVANT powercfg ; première valeur conservée | bouton, « Tout rétablir » |
| Bande préférée de la carte | oui | `reseau\sauvegarde_wifi_bande.json` (carte, description, mot-clé, valeur brute, libellé), écrite AVANT Set-NetAdapterAdvancedProperty ; première valeur conservée | bouton, « Tout rétablir » (en tâche de fond) |

Jamais écrit : NetworkThrottlingIndex, SystemResponsiveness, TcpAckFrequency, TCPNoDelay, DNS, IPv6, lfsvc,
itinérance, économie MIMO, `netsh wlan set autoconfig`. Aucun téléchargement, aucune installation.

Fichiers : `csharp.ps1` (types `OptimiseurPC.WifiNatif`, `WifiInterface`, `WifiLecture`, `WifiResultatFlux`,
`WifiAlimentation`, `WifiValeursAlimentation`), `globales.ps1`, `codecommun.ps1`, `donnees.ps1`, `ui.ps1`,
`handlers.ps1`, `xaml_onglet_reseau.xml`.

## 2. Vérifié sur Microsoft Learn (26/11/2026)

- Ordre de `WLAN_INTF_OPCODE` : background_scan_enabled = 2, media_streaming_mode = 3, current_connection = 7,
  channel_number = 8, realtime_connection_quality = 19, rssi = 0x10000102 (msm_start = 0x10000100 + 2).
- Balayage coupé seulement connecté, coupé si un client le demande, rétabli à la déconnexion ; mode diffusion
  activé si un client le demande, désactivé à la déconnexion. `WlanSetInterface` : BOOL, un entier 0 / non nul accepté.
- `realtime_connection_quality` ne demande pas l'autorisation de localisation ; structure : PHY, qualité %, débits,
  BOOL MLO, nombre de liens, liens (UCHAR, fréquence, largeur, RSSI dBm, WLAN_RATE_SET).
- `DOT11_PHY_TYPE` : 4 a, 5 b, 6 g, 7 n, 8 ac, 9 ad, 10 ax, 11 be.
- `MSFT_NetAdapter` : NdisPhysicalMedium 9 = Native 802.11, 14 = 802.3 ; ReceiveLinkSpeed / TransmitLinkSpeed en bit/s ;
  MediaConnectState 1 = connecté.
- Qualité du signal : 0 % = -100 dBm, 100 % = -50 dBm (interpolation linéaire).

## 3. Hypothèses non vérifiées (regroupées dans `globales.ps1` ou commentées)

1. Décalages de `WLAN_CONNECTION_ATTRIBUTES` (profil 8, SSID 520/524, PHY 568, qualité 576, débits 580/584 ;
   taille lue 588) calculés pour un alignement sur 4 octets ; une réponse plus courte est rejetée (code -3).
2. Unité de `ulRxRate`/`ulTxRate` de la connexion : kbit/s (usage courant, non écrit dans la page consultée).
   Unité des débits temps réel : inconnue ; l'application retient l'interprétation la plus proche de la vitesse
   de liaison de Windows et l'affiche « à valider ».
3. `ulChannelCenterFrequencyMhz` : la page dit MHz dans le nom et kHz dans le texte ; les deux sont acceptés
   (valeur > 100 000 divisée par 1 000). `ulBandwidth` : unité non documentée (affichée brute).
4. Taille d'un lien temps réel (272 octets, `DOT11_RATE_SET_MAX_LENGTH` = 126) : seulement utile en MLO (Wi-Fi 7) ;
   le premier lien n'en dépend pas.
5. Bande déduite du canal quand la fréquence manque : règles de numérotation (canaux 1, 5, 9, 13 et 149 à 177
   impairs ambigus avec le 6 GHz, levés par la norme si elle est antérieure au 802.11ax).
6. Garder le handle WLAN ouvert maintient le mode flux ; l'effet de sa fermeture n'est pas documenté. Le mode flux
   est donc lié à la vie de l'application.
7. GUID du réglage d'alimentation (19cbb8fa-… / 12bbebe6-…) : sources secondaires concordantes, pas Microsoft Learn.
   Correspondance des valeurs 0 à 3 avec les niveaux transmis au pilote : déduction du rapport.
8. Mot-clé de registre de la bande préférée du pilote MT7922 : inconnu. Motif retenu :
   `^\*?(Roaming)?Prefer(red)?_?Band(Type)?$|^\*?BandPref(erence)?$`.
9. Statut « Downloading » de `Get-DeliveryOptimizationStatus` (filtre `-match 'download'`) ; téléchargements de
   l'application Xbox passant par l'optimisation de la distribution.
10. Noms de processus des lanceurs (`XboxPcApp`, `EADesktop`, `upc`, etc.) ; paquet `Microsoft.GamingApp`.
11. Ouverture des liens par `explorer.exe "<adresse>"` : le navigateur (ou Steam) démarre avec les droits de
    l'utilisateur et non en administrateur. Protocole `microsoft-edge:` pour forcer Edge.
12. Seuils indicatifs (déduction, non publiés par Microsoft) : signal faible < 60 % ou < -70 dBm ; box médiane < 5 ms,
    95e centile < 20 ms, aucune perte ; Internet pertes < 1 %, gigue < 5 ms ; pic = médiane + 20 ms ; trafic de fond
    notable ≥ 2 Mbit/s.
13. Quota d'heures 5 / 10 / 15 h (texte « à vérifier sur votre compte », comme le rapport).

## 4. Essais à faire sur la console

1. Ouvrir l'onglet Réseau : la lecture démarre seule ; vérifier qu'aucune erreur n'apparaît au journal et que
   `$script:WifiErreurCompilation` est vide (sinon message au journal).
2. Localisation coupée puis autorisée : le verdict signale les valeurs manquantes sans erreur ; après autorisation,
   comparer SSID, canal, norme, débits avec Paramètres > Réseau et Internet > Wi-Fi > Propriétés du matériel.
   Noter les codes affichés (« Codes de l'API ») : la lecture temps réel (19) est-elle prise en charge (0) ?
3. Comparer la fréquence et les débits temps réel avec la page de propriétés du matériel (unités : MHz / kHz,
   kbit/s / Mbit/s). Se connecter en 2,4 GHz puis 5 GHz (et 6 GHz si possible) : verdict rouge puis vert.
4. Relever dans la grille les mots-clés de registre de la carte MT7922 ; s'il existe une bande préférée sous un
   autre mot-clé, ajuster `$script:WifiMotifBande`. Essayer le réglage puis « Rétablir la valeur d'origine ».
5. Mode flux : test de connexion de 60 s, activation, nouveau test ; vérifier au journal la relecture (balayage
   coupé, mode diffusion actif), puis déconnecter le Wi-Fi et relire (réglages rétablis par Windows), puis
   « Désactiver le mode flux » (code 5023 attendu après déconnexion). Fermer l'application en mode flux : pas d'erreur.
6. Économie d'énergie : lire la valeur, appliquer, comparer avec `powercfg /query SCHEME_CURRENT 19cbb8fa-5279-450e-9fac-8a3d5fedd0c1`,
   changer de mode dans Armoury Crate SE et relire ; restaurer.
7. Test de connexion : durée réelle d'environ 60 s, bouton « Arrêter le test », résultat partiel, fichier
   `reseau\tests_connexion.txt`. Vérifier qu'une box qui ne répond pas à l'écho ne fait pas planter le test.
8. Avant une session : lancer une mise à jour Steam ou un téléchargement du Store et vérifier la détection
   (optimisation de la distribution, BITS, débit reçu).
9. Boutons de liens : le navigateur et Steam s'ouvrent-ils sans droits administrateur ? « Ouvrir l'application
   Xbox » ouvre-t-il l'application ? Calcul d'empreinte SHA-256 sur un installeur.
10. Désactiver lfsvc (puis le rétablir) et relancer la lecture : effet sur le code 5 ?

## 5. Lignes à ajouter au LISEZMOI

- Onglet Réseau (nouveau en 1.3) : état du Wi-Fi lu par l'API de Windows (bande 2,4 / 5 / 6 GHz, signal, débits,
  pilotes MediaTek), test de latence, gigue et pertes de 60 secondes, mode flux temporaire, carte Wi-Fi en
  performances maximales sur secteur, contrôle du trafic de fond avant une session de streaming, guides Xbox Cloud
  Gaming et lecture à distance depuis une Xbox Series S, fiche des logiciels tiers (Better xCloud, XStreaming,
  Greenlight). L'application n'installe et ne télécharge rien.
- Depuis Windows 11 24H2, le nom du réseau Wi-Fi et les débits ne sont lisibles qu'avec l'autorisation de
  localisation (Paramètres > Confidentialité et sécurité > Localisation, accès des applications de bureau).
- Le mode flux reste actif tant que l'Optimiseur est ouvert et que le Wi-Fi est connecté ; Windows le rétablit à
  la déconnexion, l'Optimiseur à sa fermeture.
- Sauvegardes du module : `C:\ProgramData\OptimiseurPC\reseau\` (économie d'énergie Wi-Fi, bande préférée,
  historique des tests). « Tout rétablir » les prend en compte.
- Aucune « astuce » de registre réseau (NetworkThrottlingIndex, TcpAckFrequency, TCPNoDelay…), aucun changement de DNS
  ni d'IPv6.

## 6. Points d'assemblage

- `handlers.ps1` ajoute `$script:Fenetre.Add_Closed(...)` (désactivation du mode flux) sans `Invoke-Securise`,
  volontairement : la fenêtre est fermée, aucune boîte de message ne doit s'ouvrir (try/catch muet).
- Fonctions de la base utilisées : `Invoke-PreparationSession`, `Start-Tache`, `Add-TacheEnAttente`, `Confirm-Action`,
  `Show-Message`, `Set-PressePapiers`, `Write-Journal`, `Format-Taille` (dans la tâche). Variable d'un autre module :
  `$script:JeuxDetectes` (lecture seule, cas vide prévu).
- Avertissements « fonctions sans définition » du contrôle : `Get-AppxPackageManifest`, `Get-BitsTransfer`,
  `Get-DeliveryOptimizationStatus`, `Get-NetAdapterStatistics` sont des commandes natives de Windows (modules Appx,
  BitsTransfer, DeliveryOptimization, NetAdapter) ; `Get-NetRoute` et `Set-NetAdapterAdvancedProperty` aussi.
- Contrôles du 26/11/2026 : module seul « RÉSULTAT : OK » ; tous modules « RÉSULTAT : OK ».

## 7. Refonte 1.6 (27/11/2026, agent développeur 3) : interface simple, thème sombre

Objectif : comprendre en 10 secondes « Votre Wi-Fi : bon / moyen / faible, et pourquoi » → « Vérifier ma connexion » →
conseils simples pour le jeu en nuage et la lecture à distance. Aucune fonction retirée, aucun x:Name ni gestionnaire
renommé ou supprimé, aucun seuil, aucune règle de verdict, aucune source modifiés.

### Sous-onglets (x:Name inchangés, en-têtes et contenus réorganisés)

| x:Name | En-tête 1.6 | Contenu |
|---|---|---|
| `OngletResWifi` | Ma connexion | Encadré « En bref » + **BtnResTester « Vérifier ma connexion (1 minute) »** (déplacé depuis l'ancien sous-onglet Test). Carte « Votre Wi-Fi » : `TxtWifiVerdict` en grand, boutons Relire / Ouvrir les réglages Wi-Fi / Autoriser la localisation, détails (`TxtWifiDetails`, `BtnWifiCopier`, explications) repliés. Carte « Vérification de la connexion » : `TxtResVerdict`, nouveau `TxtResPourquoi` (raisons en mots simples), Arrêter, Copier ; chiffres (`TxtResResultat`) et repères repliés. Carte « Conseils pour jouer en ligne » (texte fixe). Repli « pilotes et réglages de la carte Wi-Fi (experts) » : pilotes MediaTek, propriétés avancées, bande préférée. |
| `OngletResTest` | Débit Internet | « En bref » + `BtnResFast` (principal) et `BtnResSpeedtest` ; débits conseillés (20 / 10 / 27 Mbit/s), sources repliées ; « Débit ou temps de réponse ? ». Le test de latence est désormais dans « Ma connexion ». |
| `OngletResOptimiser` | Optimiser le Wi-Fi | « En bref » + `BtnResAvantVerifier` « Vérifier les téléchargements en cours » ; carte « Avant de jouer : téléchargements en cours » ; « Guide simple » en 5 étapes (guide complet `TxtResGuideWifi` replié) ; repli « Réglages experts » : mode flux et économie d'énergie de la carte (boutons secondaires, explications repliées). |
| `OngletNuage` | Jeu en nuage | « En bref » + `BtnNuageAppXbox` ; « La meilleure image en 5 étapes » (guide complet `TxtNuageGuide` replié) ; logiciels tiers entièrement repliés (grille, liens, empreinte SHA-256, `TxtNuageBetterXcloud`). |
| `OngletNuageDistance` | Lecture à distance | « En bref » + `BtnNuageDistanceAppXbox` ; « Mise en route en 4 étapes » (guide complet replié) ; station d'accueil (`TxtResEthernet` visible, `TxtResStation` replié). |

Pour ouvrir un sous-onglet depuis l'accueil (agent principal) : `$script:UI.OngletsRes.SelectedItem = $script:UI.OngletNuage`
(ou `OngletResWifi`, `OngletNuageDistance`...). Le premier sous-onglet, affiché par défaut, est « Ma connexion ».

### Ajouts (aucun renommage)

- Contrôle `TxtResPourquoi` (TextBlock) : raisons du verdict de la vérification, une par ligne.
- Champ `Avis` (tableau de textes) dans le résultat de `Measure-ResConnexion` : les mêmes avis qu'avant, aussi recopiés
  dans `Lignes`. Affiché par `Show-ResTest`. L'autotest (I4) ne lit que `Lignes` et `Niveau` : inchangé pour lui.
- Style local `ResZoneLecture` (TextBox en lecture seule du thème sombre), dans `OngletReseau.Resources`.

### Textes réécrits (sens et chiffres inchangés)

- Verdict Wi-Fi (`Show-WifiEtat`), mêmes conditions et niveaux : niveau 0 « Votre Wi-Fi : bon. Bande 5 GHz (conseillée) et
  signal de 85 %. » ; Ethernet « Votre connexion : bonne… » ; niveau 1 signal faible « Votre Wi-Fi : moyen. Pourquoi : le
  signal est faible (…). Que faire : … » ; niveau 2 (2,4 GHz) « Votre Wi-Fi : faible pour jouer en ligne. Pourquoi : la
  console est en 2,4 GHz ; Microsoft conseille le 5 GHz pour le jeu en nuage. Que faire : … » ; bande illisible « à vérifier ».
- Vérification : « Connexion bonne / moyenne / à corriger » (niveaux 0 / 1 / 2 de `Measure-ResConnexion`, inchangés) ;
  avis du code commun reformulés (« réponses perdues », « temps de réponse habituel (médiane) », « pics de lenteur
  (95e centile) », « temps de réponse irrégulier (gigue) ») avec les mêmes seuils.
- « Test de connexion » devient « Vérifier ma connexion » / « vérification » dans l'interface ; l'en-tête des résultats
  enregistrés (`tests_connexion.txt`, journal) garde « Test de connexion ».
- Guides (`donnees.ps1`) : seuls les renvois vers les sous-onglets et boutons renommés ont changé.
- Messages d'erreur : ils disent quoi faire (réessayer, activer le Wi-Fi, « Tout rétablir »...).

### Couleurs

Zéro couleur écrite en dur (`python3 -I outils/couleurs.py src/reseau` : 0). `Set-ResVoyant` : niveaux 0 à 3 →
`Ok`, `Attention`, `Alerte`, `TexteSecondaire` par `Get-Pinceau`. XAML : `{StaticResource Pinceau…}` ; zones de texte en
lecture seule sur `PinceauSaisie`. `TabControl` interne sur `PinceauFond`.

### Tactile

Boutons, listes et cases d'au moins 40 points de haut (44 pour l'action principale) ; `PanningMode="VerticalFirst"` sur
les cinq `ScrollViewer` ; plus de largeur fixe de liste (`MinWidth`).

### Points incertains (refonte)

1. Icônes Segoe Fluent Icons / MDL2 utilisées : E701 (Wi-Fi), E774 (globe), E7FC (manette). Rendu à vérifier sur la console.
2. En-têtes des sous-onglets, listes déroulantes (`ComboBox`), en-têtes de colonnes des grilles et flèche des `Expander` :
   leur apparence sombre dépend des styles implicites de la base (voir demandes).
3. `TxtResVerdict` affiche en début de vérification « Vérification en cours (60 s)… » ; si une autre tâche occupe la voie,
   `Start-Tache` affiche son propre message et le texte n'est pas modifié (comportement inchangé).

### Demandes à l'agent principal

1. `src/LISEZMOI.txt`, section 2 « Onglet Réseau » : les sous-onglets s'appellent désormais « Ma connexion » (état du
   Wi-Fi + « Vérifier ma connexion », 60 s), « Débit Internet », « Optimiser le Wi-Fi » (réglages experts repliés),
   « Jeu en nuage », « Lecture à distance ». Remplacer « Test de connexion de 60 secondes » par « Vérifier ma connexion
   (60 secondes) : latence (temps de réponse), gigue et pertes vers la box et vers Internet ».
2. Thème sombre, styles implicites dans `Window.Resources` (je n'en ai pas créé) : `TabItem` (en-têtes des sous-onglets),
   `ComboBox` (y compris éditable), `DataGridColumnHeader`, `CheckBox` (texte clair), `TextBox` ; et, si possible, un en-tête
   d'`Expander` « Details » d'au moins 40 points de haut pour le doigt.
3. Tuile d'accueil « Wi-Fi et jeu en nuage » : elle peut ouvrir `OngletReseau` tel quel (« Ma connexion » est le premier
   sous-onglet) ; la lecture du Wi-Fi démarre seule au premier affichage (`$script:InitOnglets['OngletReseau']`).
