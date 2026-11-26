# ----- Données des jeux : priorités, sources générales, base de fiches -----
$script:PrioriteParDefaut = 'Graphismes'
$script:Priorites = [ordered]@{
    'Graphismes' = @{ Libelle = 'Graphismes hauts, 30 fps minimum (secteur)'
                      Adaptation = @()
                      Methode = @(
        '1. Vérifier que le profil 1 (35 W) est actif et la console branchée.',
        '2. Mise à l''échelle : de Qualité à Équilibré.',
        '3. Baisser d''abord ombres, volumétrie (brouillard, nuages), réflexions, puis désactiver le ray tracing.',
        '4. Textures en dernier : 8 Go de mémoire vidéo suffisent pour des textures élevées dans la plupart des jeux.',
        '5. Garder le plafond à 30 fps : une cadence régulière est plus agréable qu''une fréquence qui oscille.'
    )
                      Generique = @{ Mode = 'Profil 1 « Turbo longue session » : 35 W d''usine (55/45/35 W) + ventilation renforcée'; Vram = '8 Go (défaut)'; Resolution = '1920x1080'; Upscaler = 'Celle du jeu : FSR 3 Qualité (pilote stable) ; option : FSR 4.1 Qualité avec le pilote en préversion si le jeu gère FSR 3.1 ou plus ; RSR désactivé'; Preset = 'Élevé ; textures Élevé ou Ultra'
                      Reglages = @(
        'Ray tracing désactivé',
        'Flou de mouvement désactivé (au goût)',
        'Synchronisation verticale désactivée (FreeSync actif)',
        'Plein écran exclusif si le limiteur ne s''applique pas'
    )
                      Fps = 'Plafond 30 fps (Command Center), 40 fps si les 1 % bas restent au-dessus de 40'
                      Amd = @(
        'RSR désactivé',
        'AFMF désactivé',
        'Anti-Lag : sans effet avec le limiteur du Command Center (Chill), AMD indiquant que les deux ne fonctionnent pas ensemble ; l''activer seulement si vous utilisez le limiteur du jeu',
        'Boost et HYPR-RX désactivés',
        'Limiteur du Command Center (Radeon Chill)'
    ) } }
    'Equilibre' = @{ Libelle = 'Équilibre beauté / fluidité, 40 fps (secteur)'
                      Adaptation = @(
        'Baisser d''un cran les réglages les plus coûteux (ombres, volumétrie, réflexions).',
        'Mise à l''échelle en Qualité, ou Équilibré si nécessaire.',
        'Plafond 40 fps si les 1 % les plus bas restent au-dessus de 40, sinon rester à 30.'
    )
                      Methode = @(
        '1. Vérifier que le profil 1 (35 W) est actif et la console branchée.',
        '2. Mise à l''échelle : de Qualité à Équilibré.',
        '3. Baisser d''abord ombres, volumétrie (brouillard, nuages), réflexions, puis désactiver le ray tracing.',
        '4. Textures en dernier : 8 Go de mémoire vidéo suffisent pour des textures élevées dans la plupart des jeux.',
        '5. Garder le plafond à 30 fps : une cadence régulière est plus agréable qu''une fréquence qui oscille.'
    )
                      Generique = @{ Mode = 'Profil 1 « Turbo longue session » : 35 W d''usine (55/45/35 W) + ventilation renforcée'; Vram = '8 Go (défaut)'; Resolution = '1920x1080'; Upscaler = 'Celle du jeu : FSR 3 Qualité ou Équilibré (option : FSR 4.1, pilote en préversion) ; RSR désactivé'; Preset = 'Moyen à Élevé ; textures Élevé'
                      Reglages = @(
        'Ray tracing désactivé',
        'Ombres et volumétrie en Moyen',
        'Synchronisation verticale désactivée (FreeSync actif)'
    )
                      Fps = 'Plafond 40 fps (Command Center)'
                      Amd = @(
        'RSR désactivé',
        'AFMF désactivé',
        'Anti-Lag : sans effet avec le limiteur du Command Center (Chill), AMD indiquant que les deux ne fonctionnent pas ensemble ; l''activer seulement si vous utilisez le limiteur du jeu',
        'Boost et HYPR-RX désactivés',
        'Limiteur du Command Center (Radeon Chill)'
    ) } }
    'Fluidite' = @{ Libelle = 'Fluidité, 60 fps (secteur)'
                      Adaptation = @(
        'Profil 1 « Turbo longue session » : 35 W d''usine (55/45/35 W) + ventilation renforcée.',
        'Préréglage Moyen ou Bas, mise à l''échelle en Équilibré.',
        'Plafond 60 fps ; AFMF possible seulement si la base atteint 60 fps (AMD).'
    )
                      Methode = @(
        '1. Profil 1 actif (35 W, branché sur secteur).',
        '2. Mise à l''échelle en Équilibré puis Performance.',
        '3. Préréglage Bas, ombres et effets au minimum.',
        '4. Si 60 fps restent hors de portée, viser 40 fps.'
    )
                      Generique = @{ Mode = 'Profil 1 « Turbo longue session » : 35 W d''usine (55/45/35 W) + ventilation renforcée'; Vram = '8 Go (défaut)'; Resolution = '1920x1080'; Upscaler = 'Celle du jeu en Équilibré ; RSR seulement si le jeu n''a pas de mise à l''échelle'; Preset = 'Moyen ou Bas'
                      Reglages = @(
        'Ray tracing désactivé',
        'Ombres, volumétrie et réflexions en Bas',
        'Synchronisation verticale désactivée (FreeSync actif)'
    )
                      Fps = 'Plafond 60 fps (Command Center)'
                      Amd = @(
        'RSR désactivé (sauf jeu sans mise à l''échelle)',
        'AFMF seulement si la base atteint 60 fps (AMD)',
        'Anti-Lag : sans effet avec le limiteur du Command Center (Chill), AMD indiquant que les deux ne fonctionnent pas ensemble ; l''activer seulement si vous utilisez le limiteur du jeu',
        'Boost et HYPR-RX désactivés'
    ) } }
    'Autonomie' = @{ Libelle = 'Autonomie sur batterie, 30 fps'
                      Adaptation = @(
        'Profil 2 « Batterie équilibré » (17/24/30 W, meilleur rendement mesuré).',
        'Préréglage Moyen, mise à l''échelle en Équilibré.',
        'Plafond 30 fps ; laisser actifs les profils de jeu Xbox par défaut (sur batterie).'
    )
                      Methode = @(
        '1. Mise à l''échelle en Équilibré.',
        '2. Préréglage Bas sur les effets coûteux.',
        '3. Luminosité de l''écran réduite.',
        '4. Plafond 30 fps.'
    )
                      Generique = @{ Mode = 'Profil 2 « Batterie équilibré » (17/24/30 W)'; Vram = '8 Go (défaut)'; Resolution = '1920x1080'; Upscaler = 'Celle du jeu en Équilibré ; RSR désactivé'; Preset = 'Moyen'
                      Reglages = @(
        'Ray tracing désactivé',
        'Ombres et volumétrie en Bas',
        'Synchronisation verticale désactivée (FreeSync actif)'
    )
                      Fps = 'Plafond 30 fps (Command Center)'
                      Amd = @(
        'RSR désactivé',
        'AFMF désactivé',
        'Anti-Lag : sans effet avec le limiteur du Command Center (Chill), AMD indiquant que les deux ne fonctionnent pas ensemble ; l''activer seulement si vous utilisez le limiteur du jeu',
        'Boost et HYPR-RX désactivés',
        'Limiteur du Command Center (Radeon Chill)'
    ) } }
}
$script:SourcesGenerales = @(
        'https://learn.microsoft.com/en-us/gaming/gdk/docs/gdk-dev/pc-dev/handheld/handheld-performance',
        'https://www.amd.com/en/products/software/adrenalin/afmf.html',
        'https://www.amd.com/en/products/graphics/technologies/freesync.html',
        'https://rog.asus.com/articles/guides/fsr-vs-rsr-vs-ris-using-the-rog-allys-upscaling-and-sharpening-features',
        'https://www.techpowerup.com/354078/',
        'https://www.notebookcheck.net/Full-screen-Xbox-experience-for-gaming-handhelds-Asus-ROG-Xbox-Ally-X-review.1139045.0.html'
    )

# ----- Textes fixes ajoutés à chaque fiche (version 1.3) -----
# Affichage : plage de fréquence variable confirmée par une source secondaire (NoobFeed, 18/10/2026)
$script:TexteVrrFicheJeux = 'Affichage : FreeSync actif ; plage 48-120 Hz, images doublées sous 48 fps (LFC) [source secondaire : NoobFeed, 18/10/2026] ; synchronisation verticale du jeu désactivée [déduction].'
# Mise à l'échelle : choix de l'utilisateur (FSR 3 Qualité par défaut, FSR 4.1 en option)
$script:TexteFsr41FicheJeux = 'Option FSR 4.1 : pilote en préversion (Armoury Crate SE > Centre de mise à jour > mises à jour en aperçu), jeu gérant FSR 3.1 ou plus, tuile FSR du Command Center activée ; sortie 1080p seulement, jamais avec RSR ; coût de 3 à 9 % [source secondaire]. En cas d''anomalie, revenir au pilote stable.'
# Profils de jeu par défaut Xbox (Xbox Wire, 25/11/2025 ; Microsoft, 04/05/2026) : batterie seulement
$script:TexteProfilXboxFicheJeux = @{
    Oui     = 'oui (jeu cité par Xbox)'
    Non     = 'non'
    Inconnu = 'inconnu (liste publiée partielle)'
    Mention = 'n''agit que sur batterie, donc pas pendant le jeu sur secteur [officiel, Xbox, 25/11/2025] ; versions Xbox / Microsoft Store seulement selon NoobFeed [source secondaire].'
}
# Shaders précompilés (Advanced Shader Delivery) : conditions officielles du 21/10/2026
$script:TexteAsdFicheJeux = 'versions de l''application Xbox / Microsoft Store ; Windows 11 24H2 et pilote AMD 26.6.1 au minimum ; installer l''application Xbox avant de télécharger le jeu [officiel, Microsoft, 21/10/2026].'
# Solution de repli pour les jeux dont les graphismes hauts ne tiennent pas 30 fps
$script:TexteRepliNuageFicheJeux = 'Solution de repli : jeu en nuage, si le titre y figure et si votre abonnement le permet (voir l''onglet Réseau). Rien n''est vérifié automatiquement ; la qualité dépend du réseau [source secondaire].'
# Fiches « données insuffisantes »
$script:TexteDonneesInsuffisantesJeux = 'Base : fiche répertoriée, mais données insuffisantes pour ce jeu sur Xbox Ally X. Les réglages ci-dessous sont la recommandation générale de la priorité : mesurez (onglet Mesure), ajustez avec la méthode, puis notez le résultat dans « Mes notes ».'
# Essai 35 W / 30 W par jeu (axe 2, P2-06) : 30 W n'a jamais été mesuré sur cette console
$script:EssaiPuissanceJeux = @(
    '1. Console branchée, plafond d''images désactivé, même scène (ou banc d''essai du jeu) pendant 5 minutes environ.',
    '2. Profil 1 (35 W) : relever les images par seconde au moniteur du Command Center.',
    '3. Même scène avec l''option silence 30 W (30/30/40 W) : relever de nouveau.',
    '4. Écart inférieur à 2 fps, ou les deux relevés au-dessus du plafond visé (30 ou 40 fps) : garder 30 W pour ce jeu (moins de chaleur et de bruit). Sinon, garder 35 W.',
    '5. Noter le profil retenu dans le sous-onglet « Mes notes », puis l''enregistrer dans le profil du jeu (dernière étape ci-dessous).'
)
$script:NoteEssaiPuissanceJeux = 'Aucune mesure à 30 W n''est publiée pour cette console (l''intérêt de l''essai est une déduction). Mesuré entre 25 et 35 W : +1,7 à +11 % de fps selon le jeu, pour environ 14 °C de plus [mesuré, relayé].'
# Étapes de mise en place communes à toutes les fiches ; la dernière vient de l'axe 2 (P2-10)
$script:EtapesFicheJeux = @(
    '1. Brancher la console et choisir le profil 1 (35 W, ou 30 W si l''essai l''a retenu) AVANT de lancer le jeu.',
    '2. Appliquer les réglages « Dans le jeu » ci-dessus, puis ceux d''AMD Software.',
    '3. Régler le plafond d''images dans le Command Center (un seul limiteur actif).',
    '4. Jouer 10 minutes et vérifier les images par seconde au moniteur du Command Center ; sous l''objectif, suivre la méthode de la priorité.',
    '5. Dernière étape : enregistrer le mode et le plafond d''images dans le profil du jeu depuis le Command Center (Armoury Crate SE version 3), hors partie en ligne. Le contenu exact de ce profil n''est pas documenté : vérifier au lancement suivant [officiel pour la fonction, 15/10/2026].'
)

$JsonJeux = @'
#@@INCLURE:base_jeux.json@@
'@
$script:BaseJeux = @()
foreach ($e in ($JsonJeux | ConvertFrom-Json)) { $script:BaseJeux += $e }
