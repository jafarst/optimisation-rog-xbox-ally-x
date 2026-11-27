# ----- Module console : bilan, mode Xbox, batterie et veille, système, écran -----
# Dernier résultat du bilan (tâche de fond) : @{ Donnees = @{...}; Lignes = @(...) }
$script:BilResultat = $null
# Résumé du dernier bilan (écrit aussi dans le journal)
$script:BilResumeTexte = ''
# Vrai quand une actualisation du bilan attend la fin d'une autre tâche
$script:BilAnalyseEnAttente = $false
# Pinceaux WPF mis en cache (couleurs des états)
$script:BilPinceaux = @{}
# Action demandée par un bouton de ligne (transmise au gestionnaire par une variable de script)
$script:BilActionDemandee = ''
# Couleurs des états : NOMS des couleurs du thème ($script:Couleurs de la base, guide section 9), jamais de code écrit en dur.
# Get-BilPinceau les convertit en pinceaux par Get-Pinceau.
$script:BilCouleurs = @{ 'Bon' = 'Ok'; 'À voir' = 'Attention'; 'À corriger' = 'Alerte'; 'Information' = 'Info' }
# Opacité des feux éteints du feu tricolore (« Avant de jouer »)
$script:BilOpaciteFeuEteint = 0.18
# Pages ouvertes par les boutons d'action. Adresses marquées « à valider » : non vérifiées sur la console.
$script:BilAdresses = @{
    ParamDemarrage    = 'ms-settings:startupapps'
    ParamModeJeu      = 'ms-settings:gaming-gamemode'
    ParamGraphiques   = 'ms-settings:display-advancedgraphics'
    ParamAffichage    = 'ms-settings:display-advanced'                 # à valider sur la console
    ParamAlimentation = 'ms-settings:powersleep'
    ParamStockage     = 'ms-settings:storagesense'
    ParamDisques      = 'ms-settings:disksandvolumes'                  # à valider sur la console
    WindowsUpdate     = 'ms-settings:windowsupdate'
    StoreMaj          = 'ms-windows-store://downloadsandupdates'       # à valider sur la console
    ProcedureGaming   = 'https://support.microsoft.com/help/5004327'
}
# Chemin du script en cours, pour les arguments du lanceur (bibliothèque Xbox ou Armoury Crate SE)
$script:XbmCheminScript = $PSCommandPath
# Sauvegardes des valeurs d'origine (écritures réversibles du module)
$script:VeiFichierSauvegarde = Join-Path $script:DossierDonnees 'sauvegarde_bouton_alimentation.json'
$script:SysFichierSauvegarde = Join-Path $script:DossierDonnees 'sauvegarde_memoire_systeme.json'
