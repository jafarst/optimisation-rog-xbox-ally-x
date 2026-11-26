    # ----- Jeux -----
    $UI.BtnJeuxDetecter.Add_Click({ Invoke-Securise { Start-DetectionJeux } })
    $UI.GrilleJeux.Add_SelectionChanged({ Invoke-Securise { Show-FicheSelectionnee } })
    $UI.ComboPriorite.Add_SelectionChanged({ if ($script:JeuxDetectes.Count -gt 0) { Invoke-Securise { Show-FicheSelectionnee } } })
    $UI.BtnJeuxCopier.Add_Click({
        Invoke-Securise {
            if ($UI.TxtFicheJeu.Text) { Set-PressePapiers $UI.TxtFicheJeu.Text; Write-Journal 'Fiche copiée dans le presse-papiers.' }
        }
    })
    $UI.BtnJeuxExporter.Add_Click({ Invoke-Securise { Export-FichesJeux } })
    # Notes personnelles et sauvegarde des réglages du jeu sélectionné
    $UI.BtnJeuxEnregistrerNote.Add_Click({ Invoke-Securise { Save-NoteJeuSelectionne } })
    $UI.BtnJeuxSauverReglages.Add_Click({ Invoke-Securise { Backup-ReglagesJeuSelectionne } })
    $UI.BtnJeuxRestaurerReglages.Add_Click({ Invoke-Securise { Restore-ReglagesJeuSelectionne } })
    $UI.BtnJeuxOuvrirConfig.Add_Click({ Invoke-Securise { Open-DossierConfigJeu } })
    # Fiche affichée au lancement d'un jeu (minuterie démarrée seulement si la case est cochée)
    $UI.ChkJeuxFicheAuto.Add_Checked({ Invoke-Securise { Set-SurveillanceJeux -Actif $true } })
    $UI.ChkJeuxFicheAuto.Add_Unchecked({ Invoke-Securise { Set-SurveillanceJeux -Actif $false } })

    # Démarrage du module Jeux : base externe, notes et choix enregistrés (avant la détection ci-dessous)
    [void]$script:InitDemarrage.Add({ Initialize-ModuleJeux })
    # Démarrage du module : priorités affichées tout de suite, détection des jeux dès que possible
    [void]$script:InitDemarrage.Add({ Initialize-Priorites; Add-TacheEnAttente { Start-DetectionJeux } })
