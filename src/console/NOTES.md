# Module console (version 1.3) – notes de l'agent développeur n° 3

Date : 26/11/2026. Rien n'a pu être exécuté (pas de PowerShell ici) : le code passe les contrôles statiques
(`assembler.py --modules console` puis `controle.py` : RÉSULTAT : OK) ; tout ce qui touche au système est encadré
par `try / catch` avec un repli.

## 1. Ce qui est fait

Fichiers : `csharp.ps1`, `globales.ps1`, `codecommun.ps1`, `ui.ps1`, `handlers.ps1`, `xaml_onglet_bilan.xml`,
`xaml_cartes_maintenance.xml`. Pas de `donnees.ps1` (textes longs placés dans le XAML).

Onglet principal « Bilan » (`OngletBilan`, sous-onglets dans `OngletsBil`), chargé à sa première ouverture
(`$script:InitOnglets['OngletBilan']`). L'initialisation ne fait que des lectures rapides (mode Xbox, textes) et met
le bilan en file (`Add-TacheEnAttente`) : une seule tâche de fond « Bilan de la console » lit tout
(`Get-BilDonnees`) puis construit la liste des contrôles (`Get-BilControles`, liste de tables de hachage
`Id, Nom, Etat, Detail, Groupes, Ordre, Action…`). Chaque sous-onglet affiche les lignes de son groupe
(`Avant`, `SysMemoire`, `SysReglages`, `SysVersions`). Tous les boutons « Actualiser » relancent cette tâche
(mise en file si une autre tâche tourne).

1. **Avant de jouer** : mode Xbox ; secteur et décharge ; limite de charge probable ; Windows (24H2 minimum),
   Armoury Crate SE (2.2.6.0 minimum), BIOS (317 minimum), pilote graphique (date), avec « référence au 26/11/2026 :
   une version plus récente peut exister » et aucun verdict « à jour » ; espace libre (système et autres lecteurs) ;
   carte microSD en NTFS ; mises à jour Steam en attente (calculé dans l'interface depuis `$script:JeuxDetectes`,
   clé `MajEnAttente` : booléen, nombre ou texte acceptés) ; fichier d'échange ; compression mémoire et SysMain ;
   Mode Jeu ; fréquence d'écran (120 Hz) ; conditions des shaders précompilés ; intégrité de la mémoire en
   information neutre. Couleurs : vert #067647, orange #B54708, rouge #B42318, gris #4B5563. Un bouton par ligne
   quand une action existe (page de Paramètres, sous-onglet, redémarrage).
2. **Mode Xbox** : état (actif, configuré, indice explorer.exe libellé « à valider », diagnostic de l'appel natif),
   explication, « Redémarrer maintenant » (confirmation, `shutdown /r /t 5`), les trois états des applications de
   démarrage et le bouton `ms-settings:startupapps`, carte « Lancer l'Optimiseur depuis le mode Xbox » (cible
   powershell.exe de Windows PowerShell 5.1, arguments `-NoProfile -ExecutionPolicy Bypass -STA -File "<chemin>"`
   construits depuis `$PSCommandPath`, boutons de copie, étapes Xbox et Armoury Crate SE, mention « non testé »).
   **`Get-XbmEtat`** (ui.ps1, sans paramètre) : `@{ Actif; Configure; BureauCharge; Detail }`, sans requête CIM, ne
   lève jamais d'exception. `BureauCharge` vaut toujours `$null` (aucun indicateur fiable).
3. **Batterie et veille** : guide Battery Care Mode 80 % et Instant Full-Charge Mode (24 h), emplacement « à vérifier » ;
   état lu (niveau, secteur, charge ou décharge en W, capacité actuelle contre capacité d'origine, limite probable).
   Veille : état lu (veille prolongée disponible, taille de hiberfil.sys, veille moderne, action du bouton sur secteur
   et sur batterie) ; option réversible « bouton d'alimentation = veille prolongée » (sur batterie par défaut, case
   « aussi sur secteur ») par les GUID `4f971e89-eebd-4455-a8de-9e59040e7347` / `7648efa3-dd9c-4e3e-b566-50f929386280`
   (vérifiés dans la documentation Microsoft le 26/11/2026) et le GUID du plan actif, jamais d'alias ; valeurs d'origine
   dans `C:\ProgramData\OptimiseurPC\sauvegarde_bouton_alimentation.json`, restauration inscrite dans
   `$script:Restaurations`. Jamais de `powercfg /hibernate`. Aucune durée de réveil affichée.
4. **Système** : contrôles mémoire en lecture (fichier d'échange, charge de validation, compression, SysMain) ; un bouton
   de retour au réglage d'usine n'apparaît que sur la ligne concernée quand le réglage est anormal (confirmation, tâche
   de fond, journal, état d'avant sauvegardé dans `sauvegarde_memoire_systeme.json`, bouton « Revenir à l'état
   d'avant » et entrée dans `$script:Restaurations`). Tableau des réglages Windows pour le jeu avec un lien par ligne.
   Versions (Windows, Armoury Crate SE, BIOS, pilote graphique, application Xbox, Game Bar) avec références datées.
5. **Écran et téléviseur** : texte guidé et fréquence courante.
6. **Maintenance** : carte « Réparation de Gaming Services (option avancée) » : lien KB5004327, commandes officielles
   affichées, refus si le mode Xbox est actif, double confirmation, point de restauration (`New-PointRestauration`) ;
   s'il échoue, rien n'est désinstallé ; puis invitation à redémarrer et à réinstaller depuis l'application Xbox ou le Store.

Écritures du module (et seulement elles) : bouton d'alimentation ; fichier d'échange géré par le système
(`Set-CimInstance Win32_ComputerSystem AutomaticManagedPagefile`) ; `Enable-MMAgent -MemoryCompression` ; SysMain en
démarrage automatique (`sc.exe config SysMain start= auto`) ; réparation de Gaming Services. Plus des fichiers de
données dans C:\ProgramData\OptimiseurPC (sauvegardes JSON, fichier témoin `xbm_appel_en_cours.tmp`).

## 2. Hypothèses non vérifiées

- `IsGamingFullScreenExperienceActive` : signature non publiée ; appel sans paramètre, valeur lue sur un octet. Le module
  est chargé par `LoadLibraryExW` (dossier System32) après `IsApiSetImplemented` (consultée à titre d'information : si
  elle répond « non », le chargement est tout de même tenté, au cas où le nom attendu diffère). **Garde-fou** : un
  fichier témoin est écrit avant l'appel et supprimé après ; s'il subsiste au lancement suivant (fermeture brutale),
  l'appel n'est plus tenté et le diagnostic le dit (supprimer le fichier pour réessayer).
- Valeur `GamingHomeApp` sous `HKCU\Software\Microsoft\Windows\CurrentVersion\GamingConfiguration` (source communautaire).
- Classes `root\wmi` BatteryStatus, BatteryFullChargedCapacity, BatteryStaticData et leurs unités (mW, mWh).
- Octets 6, 8 et 25 de `SYSTEM_POWER_CAPABILITIES` (structure relue dans la documentation ; non essayé).
- Repli CIM `Win32_PowerSettingDataIndex` (forme de `InstanceID` avec `\AC\` et `\DC\`).
- Nom du paquet Armoury Crate SE (`*ArmouryCrateSE*`, préférence pour un nom finissant par `ArmouryCrateSE`, repli sur
  les clés de désinstallation) et correspondance entre la version du paquet et le numéro affiché par ASUS.
- Forme du BIOS (`RC73XA.317` supposé : trois derniers chiffres).
- Valeur `RadeonSoftwareVersion` dans la classe des cartes graphiques (version « AMD Software », comparée à 26.6.1) ;
  sinon déduction sur la date du pilote (avant mai 2026 = probablement antérieur à 26.6.1).
- Registre : `AutoGameModeEnabled` (absent = activé), `HwSchMode` (2 activé, 1 désactivé), `DirectXUserGlobalSettings`
  (`SwapEffectUpgradeEnable`, `VRROptimizeEnable`).
- Carte microSD : lecteur amovible (DriveType 2) ou bus SD / MMC (`Get-Disk`).
- `Win32_VideoController.CurrentRefreshRate` pour la fréquence de l'écran principal.
- Adresses `ms-settings:display-advanced`, `ms-settings:disksandvolumes`, `ms-windows-store://downloadsandupdates`.
- Seuils sans source : disque système 10 Go (à corriger) et 30 Go (à voir), autres lecteurs 10 Go ; limite de charge
  déduite entre 78 et 82 % sans charge en cours, inactive à 98 % ou plus.
- Effet de `Set-CimInstance` (gestion automatique) et du rétablissement de `PagingFiles` sans redémarrage.

## 3. Essais à faire sur la console

1. Mode Xbox : diagnostic affiché dans le sous-onglet (IsApiSetImplemented, module, octet lu) en mode Xbox et sur le
   bureau ; contenu de `GamingConfiguration` ; présence d'explorer.exe juste après un démarrage direct en mode Xbox.
2. Lanceur : ajout dans la bibliothèque Xbox (bouton « + ») et dans Armoury Crate SE avec la cible et les arguments
   affichés ; demande d'élévation utilisable au doigt ou à la manette ; fenêtre au premier plan ; retour à l'application Xbox.
3. Batterie : valeurs lues à 80 % avec la limite active, sur le chargeur d'origine, au repos puis en jeu (charge,
   décharge, capacités).
4. Veille : valeurs d'origine du bouton (secteur, batterie), application puis « Rétablir », taille de hiberfil.sys,
   octets de capacités (veille prolongée, veille moderne).
5. Versions : nom et version du paquet Armoury Crate SE, forme du BIOS, présence de `RadeonSoftwareVersion`,
   date du pilote.
6. Carte microSD : type de lecteur et bus vus par Windows.
7. Mémoire : sur une console d'usine, toutes les lignes doivent être « Bon » sans bouton ; ne tester les retours au
   réglage d'usine que sur un réglage volontairement modifié, puis « Revenir à l'état d'avant ».
8. Réglages : correspondance des valeurs de registre avec les pages Paramètres (Mode Jeu, planification GPU, jeux en
   fenêtre, fréquence variable) ; ouverture de chaque adresse `ms-settings:`.
9. Gaming Services : ne lancer la réparation qu'en cas de panne réelle ; vérifier la bannière de réinstallation.
10. Durée de la tâche « Bilan de la console » (attendue : quelques secondes) et absence de gel de l'interface.

## 4. Points à surveiller à l'assemblage

- La base propose de redémarrer quand `Get-XbmEtat` renvoie `Actif = $false`. Sur un PC (ou une console) dont le mode Xbox
  n'est pas configuré, la fonction documentée peut renvoyer « inactif » : la proposition serait alors inutile. Suggestion
  pour la base : n'en tenir compte que si `Configure -ne $false` ou en profil console.
- Le module Mesure appelle aussi `IsGamingFullScreenExperienceActive` (type `OptimiseurPC.RelModeXbox`) : pas de conflit
  de nom ; les deux lectures doivent concorder lors des essais.
- Au moment du contrôle « tous modules », le XAML du module Mesure contenait des commentaires `<!-- ----- … ----- -->`
  (double tiret interdit en XML) : erreur du module Mesure, pas de ce module.
- Une conversion automatique des chaînes contenant une apostrophe typographique a été faite (guillemets simples vers
  doubles) ; un cas d'apostrophe restée doublée a été corrigé, aucun autre trouvé par un contrôle dédié.

## 5. Lignes à ajouter au LISEZMOI

- Onglet **Bilan** (onglet d'accueil en profil console) : « Avant de jouer » réunit en un écran l'état de la console
  (mode Xbox, secteur et batterie, versions, espace libre, carte microSD, mises à jour Steam, mémoire, Mode Jeu,
  120 Hz, shaders précompilés, intégrité de la mémoire), avec un bouton vers le bon réglage. Lecture seule.
- Sous-onglets **Mode Xbox** (état, redémarrage, applications au démarrage, lancement de l'Optimiseur depuis la
  bibliothèque Xbox : non testé), **Batterie et veille** (limite de charge à 80 % à régler dans Armoury Crate SE ;
  option réversible « bouton d'alimentation = veille prolongée »), **Système** (mémoire, réglages Windows pour le jeu,
  versions), **Écran et téléviseur**.
- Maintenance : **Réparation de Gaming Services** (option avancée, procédure Microsoft KB5004327, point de restauration
  préalable, double confirmation).
- Sauvegardes ajoutées dans C:\ProgramData\OptimiseurPC : `sauvegarde_bouton_alimentation.json`,
  `sauvegarde_memoire_systeme.json` ; toutes deux reprises par « Tout rétablir ».
- Fichier `xbm_appel_en_cours.tmp` : s'il reste après une fermeture brutale, la lecture du mode Xbox est désactivée ;
  le supprimer pour la réactiver.
