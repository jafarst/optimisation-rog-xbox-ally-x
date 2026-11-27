    # ----- Jeux -----
    $UI.BtnJeuxDetecter.Add_Click({ Invoke-Securise { Start-DetectionJeux } })
    $UI.GrilleJeux.Add_SelectionChanged({ Invoke-Securise { Show-FicheSelectionnee } })
    $UI.ComboPriorite.Add_SelectionChanged({ if ($script:JeuxDetectes.Count -gt 0) { Invoke-Securise { Show-FicheSelectionnee } } })
    $UI.BtnJeuxCopier.Add_Click({
        Invoke-Securise {
            if ($UI.TxtFicheJeu.Text) { Set-PressePapiers $UI.TxtFicheJeu.Text; Write-Journal 'Réglages conseillés copiés dans le presse-papiers.' }
        }
    })
    $UI.BtnJeuxExporter.Add_Click({ Invoke-Securise { Export-FichesJeux } })
    # ROG Ally Life : recherche de la page de réglages du jeu (titres et adresses seulement)
    $UI.BtnJeuxRal.Add_Click({ Invoke-Securise { Invoke-RalJeuSelectionne } })
    $UI.BtnJeuxRalChercher.Add_Click({ Invoke-Securise { Start-RalRecherche -Texte $UI.TxtJeuxRalRecherche.Text } })
    $UI.TxtJeuxRalRecherche.Add_KeyDown({
        param($s, $e)
        if ($e.Key -eq [System.Windows.Input.Key]::Return) { $e.Handled = $true; Invoke-Securise { Start-RalRecherche -Texte $UI.TxtJeuxRalRecherche.Text } }
    })
    $UI.BtnJeuxRalRechercheSite.Add_Click({
        Invoke-Securise {
            $t = ([string]$UI.TxtJeuxRalRecherche.Text).Trim()
            if ($t) { Open-JeuxLien ($script:RalAdresseRecherche -f [Uri]::EscapeDataString($t)) } else { Open-JeuxLien $script:RalAdresseListe }
        }
    })
    $UI.BtnJeuxRalListe.Add_Click({ Invoke-Securise { Open-JeuxLien $script:RalAdresseListe } })
    $UI.BtnJeuxRalOuvrir.Add_Click({ Invoke-Securise { Open-RalPageSelectionnee } })
    $UI.GrilleJeuxRal.Add_SelectionChanged({ $UI.BtnJeuxRalOuvrir.IsEnabled = ($null -ne $UI.GrilleJeuxRal.SelectedItem) })
    $UI.GrilleJeuxRal.Add_MouseDoubleClick({ Invoke-Securise { Open-RalPageSelectionnee } })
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
