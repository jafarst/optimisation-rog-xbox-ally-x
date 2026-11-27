# ---------- Module Réseau : textes des guides et fiche des logiciels tiers ----------
# Sources : rapport de recherche axe 4 (26/11/2026) et P1-12 de l'axe 1. Étiquettes de fiabilité :
# [officiel] Microsoft, Xbox, ASUS ou éditeur ; [mesuré] test chiffré publié ; [presse] source secondaire ;
# [communauté] forum ou dépôt tiers ; [déduction] raisonnement non vérifié sur la console.

$script:ResTexteGuideWifi = @'
BOX ET WI-FI : GUIDE PAS À PAS (sources consultées le 26/11/2026)
Fiabilité : [officiel] Microsoft, Xbox, ASUS ; [mesuré] test chiffré ; [presse] source secondaire ; [communauté] forum ; [déduction] non vérifié sur la console.

1. Box : vérifiez qu’elle diffuse en 5 GHz et, si possible, en 6 GHz (Wi-Fi 6E ou 7). [officiel pour le 5 GHz, Xbox Wire 19/12/2025, mis à jour le 16/11/2026]
2. Donnez un nom distinct au réseau 5 GHz (ou 6 GHz), ou désactivez la fusion des bandes, pour que la console ne se connecte qu’à lui. Sur une box bi-bande, Microsoft demande de se connecter au seul réseau 5 GHz. [officiel]
3. 6 GHz : la sécurité WPA3 y est obligatoire, le WPA2 n’y fonctionne pas. Un réseau 6 GHz séparé évite de déconnecter d’anciens appareils. [presse, guide Cisco Meraki 24/11/2026 ; déduction pour le réseau séparé]
4. Reliez la Xbox Series S à la box par un câble Ethernet. [officiel]
5. Jouez dans la même pièce que la box ou que le point d’accès principal ; évitez un répéteur sans fil entre les deux. [déduction ; presse pour « près du routeur », Windows Central 03/11/2025]
6. Sur l’Ally X : Paramètres > Réseau et Internet > Wi-Fi > Gérer les réseaux connus : supprimez le réseau 2,4 GHz de la box pour éviter un basculement automatique (bouton « Ouvrir les réglages Wi-Fi » du sous-onglet Ma connexion). [déduction]
7. Pilotes : mise à jour par Armoury Crate SE, puis MyASUS ; catalogue Microsoft Update seulement en cas de déconnexions répétées, en notant la version d’avant. [presse, Windows Central 07/12/2025, cas unique]
8. Dans l’Optimiseur : sous-onglet Ma connexion (état du Wi-Fi), puis « Performances maximales sur secteur » (réglages experts ci-dessous), puis « Vérifier ma connexion » (60 s).
9. Si la vérification signale des pics réguliers : activez le mode flux (réglages experts ci-dessous) et vérifiez de nouveau ; ne le gardez que si les pics diminuent.
10. Débit : mesurez-le avec Fast.com ou Speedtest (sous-onglet Débit Internet). Microsoft exige au moins 20 Mbit/s pour le jeu en nuage ; visez nettement plus pour le 1440p, dont le flux monte jusqu’à 27 Mbit/s. [officiel pour 20 Mbit/s ; presse 01/10/2025 pour 27 Mbit/s]

REPÈRES
- Carte de l’Ally X : MediaTek MT7922, Wi-Fi 6E tri-bande 2x2, 160 MHz. [officiel ASUS ; mesuré Notebookcheck 16/10/2025]
- Notebookcheck a mesuré environ 1,7 Gbit/s dans chaque sens face à un routeur haut de gamme (distance non indiquée) : la liaison Wi-Fi ne limite pas un flux de 27 Mbit/s, c’est la stabilité qui compte. [mesuré ; déduction]
- Passer du 2,4 GHz au 5 ou 6 GHz est le conseil officiel ; aucun gain chiffré n’est publié pour l’Ally X.
- La lecture du nom du réseau et des débits exige, depuis Windows 11 24H2, l’autorisation de localisation. [officiel, Microsoft Learn 30/05/2025]

À NE PAS FAIRE
- Les « astuces » de registre réseau (NetworkThrottlingIndex, SystemResponsiveness, TcpAckFrequency, TCPNoDelay) : sans effet ou contredites par la documentation Microsoft. L’Optimiseur ne les écrit jamais.
- Couper la configuration automatique du Wi-Fi (netsh wlan set autoconfig) : plus de reconnexion automatique tant qu’elle n’est pas rétablie. Le mode flux de l’Optimiseur passe par l’API Wi-Fi, que Windows rétablit seul à la déconnexion. [officiel pour l’API ; déduction pour netsh]
- Ouvrir ou rediriger des ports sur la box pour jouer à la maison : inutile, et cela expose la console. [officiel éditeur Better xCloud ; déduction]
- Désactiver le service de géolocalisation : la lecture du Wi-Fi pourrait en dépendre (non documenté, à tester). [déduction]
- Installer un pilote MediaTek d’une autre famille (MT7925 / MT7927, série RZ7xx) : il ne vise pas la carte MT7922. [communauté]
'@

$script:WifiTextePilotes = @'
Ordre conseillé pour mettre à jour les pilotes Wi-Fi et Bluetooth : Armoury Crate SE, puis MyASUS. Le catalogue Microsoft Update seulement si des déconnexions persistent : une console qui ne se reconnectait pas au Wi-Fi à l’allumage a été réparée ainsi (Windows Central, 07/12/2025, cas unique) ; ce pilote n’est pas validé par ASUS pour la console. [presse ; déduction]
Avant tout changement, notez la version ci-dessus : retour possible par Gestionnaire de périphériques > carte > Pilote > Restaurer le pilote.
Repère communautaire (forum ROG) pour la famille MT7921 / MT7922 : pilote Wi-Fi 3.5.0.1349 du 22/09/2025, pilote Bluetooth 1.1044.0.556 du 17/09/2025 ; un utilisateur relie ce pilote Bluetooth à des déconnexions de manette Xbox sur une autre carte. Version la plus récente au 26/11/2026 : inconnue. [communauté]
Bluetooth : 5.4 selon ASUS, 5.2 relevé par Notebookcheck. [officiel / mesuré, divergence]
'@

$script:NuageTexteGuide = @'
XBOX CLOUD GAMING : LA MEILLEURE IMAGE SUR L’ALLY X (sources consultées le 26/11/2026)

CE QU’IL FAUT SAVOIR
- Voie principale : l’application Xbox pour PC ; sur PC et consoles portables, le jeu en nuage passe par l’application dédiée. [officiel, Xbox Wire 19/12/2025, mis à jour le 16/11/2026]
- 1440p et débit relevé : réservés au Game Pass Ultimate, pour les jeux et les régions pris en charge ; disponibles dans l’application Xbox pour PC et sur les consoles portables depuis février 2026. [officiel, Xbox Wire 25/02/2026]
- Choix manuel de la résolution avant le lancement, pour certains jeux, jusqu’au 1440p en Ultimate. [officiel, 25/11/2025 ; emplacement exact dans l’application non vérifié]
- Débit maximal rapporté : 27 Mbit/s ; la plupart des flux tournent autour de 10 Mbit/s. [presse, 01/10/2025]
- 60 images par seconde dans les nouveaux flux ; certains jeux reviennent à l’ancienne version Series S à 30 images par seconde. [presse, 03/11/2025]
- Quota d’heures de jeu en nuage chaque mois : 5, 10 et 15 heures pour Essential, Premium et Ultimate, avec des blocs d’heures à l’achat. Chiffres lus au travers d’un outil de résumé : vérifiez-les sur votre compte. [officiel, à vérifier]
- L’écran de l’Ally X est en 1080p : un flux 1440p ramené à 1080p devrait paraître plus net, mais rien ne le mesure. [déduction]
- Non trouvé : codec vidéo utilisé en 2026, résolution servie en Essential et en Premium, statistiques de flux dans l’application Xbox pour PC.

PAS À PAS
1. Vérifiez votre formule : le 1440p et le débit le plus élevé demandent le Game Pass Ultimate. [officiel]
2. Préparez la session : mettez Windows Update en pause, suspendez les téléchargements de Steam et de l’application Xbox, puis « Préparer une partie » (sous-onglet Optimiser le Wi-Fi, carte « Avant de jouer : téléchargements en cours »). [déduction]
3. Ouvrez l’application Xbox (bouton « Ouvrir l’application Xbox »). [officiel]
4. Sur la fiche du jeu, avant le lancement, choisissez la résolution la plus haute proposée (1440p si elle apparaît). [officiel ; emplacement non vérifié]
5. Jouez avec les commandes intégrées ; avec une manette Bluetooth, restez impérativement en 5 ou 6 GHz. [déduction]
6. Réseau : Ally X en 5 ou 6 GHz près de la box ; « Vérifier ma connexion » avant et après chaque changement.

NAVIGATEUR
- Un nouveau site, play.xbox.com, remplace progressivement xbox.com/play : début novembre 2026, des utilisateurs y sont redirigés. [officiel / officiel éditeur]
- Clarity Boost d’Edge (netteté ajoutée par le navigateur) : fonction annoncée en 2021, réservée à Edge, non revérifiée en 2026. Ne la cumulez pas avec la netteté de Better xCloud. [officiel, ancien, 29/11/2021 ; officiel éditeur]
'@

$script:NuageTexteBetterXcloud = @'
OPTION AVANCÉE : BETTER XCLOUD DANS EDGE (netteté et statistiques)
L’Optimiseur n’installe rien. Script tiers, non pris en charge par Microsoft : à vos risques. Il ne rend pas le flux plus puissant ; aucune mesure publiée ne montre une meilleure image que le client officiel.

INSTALLATION (adresse officielle uniquement : better-xcloud.github.io ou le dépôt GitHub de l’auteur ; de faux sites existent)
1. Edge : installez l’extension Tampermonkey depuis la boutique des extensions d’Edge.
2. Ouvrez edge://extensions > Détails de Tampermonkey > activez « Autoriser les scripts utilisateur ».
3. Installez Better xCloud depuis better-xcloud.github.io (bouton « Better xCloud (site officiel) »).
4. Ouvrez xbox.com/play dans Edge (bouton « Ouvrir xbox.com/play dans Edge ») ; si le site redirige vers play.xbox.com : menu du profil > « Exit preview ». Le script ne fonctionne que sur l’ancien site ; son adaptation au nouveau est en cours. [officiel éditeur, 07/11/2026]
[presse, Windows Central 30/03/2026 ; officiel éditeur]

RÉGLAGES CONSEILLÉS [officiel éditeur]
- Rendu WebGL2 avec la netteté AMD CAS ; configuration du rendu « Par défaut » ou « Basse consommation » (« hautes performances » n’améliore pas l’image).
- Ne fixez pas de débit maximal : ce réglage sert seulement à limiter.
- Laissez « empêcher la baisse de résolution » désactivé : risque de pertes d’images et de paquets.
- Désactivez le Clarity Boost d’Edge s’il est actif.
- Pendant le jeu, la barre de statistiques doit montrer un débit proche du maximum, un temps de décodage stable et un compteur de paquets perdus qui n’augmente pas (seuils non publiés).
'@

$script:NuageTexteDistance = @'
LECTURE À DISTANCE DEPUIS LA XBOX SERIES S (sources consultées le 26/11/2026)

CE QU’IL FAUT SAVOIR
- Version publique : 1080p. Depuis le 09/09/2026, un test Insider (anneaux Alpha et Alpha Skip-Ahead) monte jusqu’au 1440p avec un débit relevé, si la console affiche en 1440p ou en 4K. Disponibilité publique au 26/11/2026 : non confirmée. [officiel, Xbox Wire 09/09/2026 ; Series S concernée selon la presse, 14/09/2026]
- Pas d’abonnement ni de quota d’heures. [presse, 09/09/2026]
- Exigences : fonctions à distance activées, 5 GHz, 10 Mbit/s en réception, Windows 10 ou 11 en version 22H2 ou plus. [officiel, xbox.com, non daté]
- L’écran de l’Ally X est en 1080p : le 1440p n’apporterait au mieux qu’une image un peu plus nette par réduction d’échelle et un débit plus élevé. [déduction]

PAS À PAS
1. Console : Paramètres > Appareils et connexions > Fonctionnalités à distance > cochez « Activer les fonctionnalités à distance ». [presse, 06/03/2023, ancienne]
2. Console : Options d’alimentation > « Veille » (menu situé dans Paramètres > Général, à vérifier). Ce mode consomme davantage que l’arrêt complet. [presse, 2023 ; déduction pour l’emplacement]
3. Console : reliez-la à la box en Ethernet ; suspendez ses téléchargements avant de jouer. Une option Insider permet de les poursuivre pendant un flux (Paramètres > Jeu en nuage > Préférences de diffusion) : pour la meilleure image, mieux vaut les suspendre. [officiel pour Ethernet et l’option ; déduction pour la suspension]
4. Console : résolution d’affichage d’au moins 1080p (Paramètres > Général > Options TV et affichage) ; 1440p ou 4K seulement si la console est inscrite au programme Insider (anneaux Alpha), pour profiter du test 1440p. [officiel]
5. Ally X : application Xbox > Ma bibliothèque ou menu de la console > « Lecture à distance » ; laissez la qualité sur « Auto » : la lecture à distance choisit alors la résolution et le débit les plus élevés possibles. [officiel pour « Auto » ; chemin de menu non vérifié]
6. Ally X en 5 ou 6 GHz, dans la même pièce que la box ; mode flux si des pics de latence persistent (sous-onglet Optimiser le Wi-Fi, réglages experts).
7. Repli si l’application Xbox pose problème : Edge sur xbox.com/remoteplay (bouton « Ouvrir xbox.com/remoteplay dans Edge »), puis XStreaming ou Greenlight (installeur pris sur GitHub, empreinte SHA-256 vérifiée : sous-onglet Jeu en nuage). [officiel ; communauté]
8. N’ouvrez pas de ports sur la box pour jouer à la maison : la redirection ne sert qu’à jouer hors de chez soi. [officiel éditeur Better xCloud]
- Better xCloud permet aussi la lecture à distance dans le navigateur, y compris les jeux Xbox 360 en 1080p. [officiel éditeur]
- Le « Remote Play » d’Armoury Crate SE 3 (bêta) diffuse d’un PC vers la console, pas depuis une Xbox. [officiel, 15/10/2026]
'@

$script:ResTexteStation = @'
STATION D’ACCUEIL, BLUETOOTH, 2,4 GHz, RÉPÉTEURS
- L’Ally X n’a pas de port Ethernet : un port USB4 (conforme Thunderbolt 4) et un port USB 3.2 Gen 2 de type C. Une station d’accueil ou un adaptateur USB avec prise Ethernet permet le câble. [officiel ASUS]
- Sur station d’accueil, préférez le câble : Microsoft recommande Ethernet pour le jeu en nuage. La ligne ci-dessus indique si la route par défaut passe par lui. [officiel ; déduction]
- Manette ou casque Bluetooth : Wi-Fi en 5 ou 6 GHz obligatoire. Des utilisateurs de Windows 11 signalent un son Bluetooth haché quand le Wi-Fi est en 2,4 GHz (fil du 18/08/2026). La carte MT7922 réunit Wi-Fi et Bluetooth sur une même puce, d’où un partage possible de la radio en 2,4 GHz. [communauté ; déduction]
- Casque à dongle 2,4 GHz : éloignez le dongle et évitez le Wi-Fi en 2,4 GHz. [déduction]
- Répéteur ou réseau maillé : reliez si possible le point d’accès secondaire par câble ; un répéteur sans fil ajoute un saut radio. Aucune mesure récente trouvée (répéteurs, maillage, CPL). [déduction]
- Partage de connexion d’un téléphone : solution de dépannage seulement. [déduction]
'@

# Fiche « logiciels tiers » (P4-09) : l'application n'installe rien ; adresses officielles uniquement
$script:NuageTiers = @(
    @{ Nom = 'Better xCloud (redphx)'
       Forme = 'Script pour Edge ou Chrome (via Tampermonkey), application Android. Licence MIT.'
       Maintenance = 'Version 6.7.13 du 7 novembre (2026, année déduite). Auteur peu disponible ; ne fonctionne que sur l’’ancien site xbox.com/play, adaptation à play.xbox.com en cours (éditeur, 07/11/2026).'
       Apport = 'Résolution cible, netteté AMD CAS (WebGL2), barre de statistiques, maintien du 1080p, lecture à distance dans le navigateur (jeux Xbox 360 en 1080p).'
       Risques = 'Tiers non affilié, accès à la session Xbox ; peut cesser de fonctionner à tout moment ; faux sites (betterxcloud.com, betterxcloud.net). L’’auteur affirme l’’absence de bannissement ; aucune déclaration de Microsoft.'
       Avis = 'Option pour la netteté et les statistiques, pas voie par défaut. Aucune mesure publiée d’’une meilleure image que le client officiel.'
       Lien = 'BetterXcloud' },
    @{ Nom = 'XStreaming (Geocld)'
       Forme = 'Application de bureau Windows, macOS, Linux. Licence MIT.'
       Maintenance = 'Version 1.10.3 du 4 novembre (2026, année déduite).'
       Apport = 'Jeu en nuage et lecture à distance depuis Series X et S, 1080p, vibrations (gâchettes comprises), IPv6.'
       Risques = 'Non affilié à Microsoft ; installeur et signature de code non documentés ; connexion du compte Microsoft dans une application tierce.'
       Avis = 'Repli pour la lecture à distance si l’’application Xbox pose problème. Aucun test chiffré ne prouve une meilleure image.'
       Lien = 'XStreaming' },
    @{ Nom = 'Greenlight (unknownskl)'
       Forme = 'Application de bureau. Licence MIT.'
       Maintenance = 'Version 2.4.2 du 05/06/2026 : installeur .exe et archive zip avec empreintes SHA-256 publiées.'
       Apport = 'Jeu en nuage et lecture à distance ; statistiques de débogage (touche ~, clavier nécessaire : images décodées, latence, file d’’attente) ; vibrations en nuage.'
       Risques = 'Non affilié à Microsoft ; signature de code non mentionnée ; compte Microsoft dans une application tierce.'
       Avis = 'Repli, après l’’application Xbox et le navigateur. Vérifiez l’’empreinte SHA-256 publiée avant d’’installer.'
       Lien = 'Greenlight' }
)
