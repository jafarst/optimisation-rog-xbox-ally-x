    # ----- Module console : onglet Bilan (avant de jouer, mode Xbox, batterie et veille, système, écran) -----
    # Chargement différé : l'onglet d'accueil du profil console doit s'ouvrir vite ; les lectures passent par une tâche
    $script:InitOnglets['OngletBilan'] = { Initialize-BilOnglet }
    [void]$script:InitDemarrage.Add({ Initialize-BilModule })

    # Restaurations proposées par « Tout rétablir » (écritures réversibles du module)
    [void]$script:Restaurations.Add(@{
        Nom = 'Bouton d''alimentation : réglage d''origine (veille)'
        Existe = { Test-Path -LiteralPath $script:VeiFichierSauvegarde }
        Action = {
            [void](Restore-VeiBoutonAlimentation -Fichier $script:VeiFichierSauvegarde)
            Receive-FileMessages
            if ($script:OngletsCharges.ContainsKey('OngletBilan')) { Update-VeiAffichage }
        }
    })
    [void]$script:Restaurations.Add(@{
        Nom = 'Mémoire : fichier d''échange, compression, SysMain dans leur état d''avant (redémarrage nécessaire)'
        Existe = { Test-Path -LiteralPath $script:SysFichierSauvegarde }
        Action = {
            [void](Restore-SysMemoire -Fichier $script:SysFichierSauvegarde)
            Receive-FileMessages
            if ($script:OngletsCharges.ContainsKey('OngletBilan')) { Update-SysSauvegarde; Request-BilAnalyse }
        }
    })

    # Avant de jouer
    $UI.BtnBilActualiser.Add_Click({ Invoke-Securise { Request-BilAnalyse } })

    # Mode Xbox
    $UI.BtnXbmActualiser.Add_Click({ Invoke-Securise { Update-XbmAffichage; Request-BilAnalyse } })
    $UI.BtnXbmRedemarrer.Add_Click({ Invoke-Securise { Invoke-XbmRedemarrage } })
    $UI.BtnXbmDemarrage.Add_Click({ Invoke-Securise { Invoke-BilAction -Action 'ParamDemarrage' } })
    $UI.BtnXbmCopierCible.Add_Click({
        Invoke-Securise {
            Set-PressePapiers $UI.TxtXbmCible.Text
            Write-Journal 'Cible du lanceur (powershell.exe) copiée dans le presse-papiers.'
        }
    })
    $UI.BtnXbmCopierArguments.Add_Click({
        Invoke-Securise {
            if (-not $UI.TxtXbmArguments.Text) { Show-Message 'Arguments indisponibles : chemin du script introuvable.' -Avertissement; return }
            Set-PressePapiers $UI.TxtXbmArguments.Text
            Write-Journal 'Arguments du lanceur copiés dans le presse-papiers.'
        }
    })

    # Batterie et veille
    $UI.BtnBatActualiser.Add_Click({ Invoke-Securise { Request-BilAnalyse } })
    $UI.BtnVeiAppliquer.Add_Click({ Invoke-Securise { Invoke-VeiAppliquer } })
    $UI.BtnVeiRestaurer.Add_Click({ Invoke-Securise { Invoke-VeiRestaurer } })
    $UI.BtnVeiParametres.Add_Click({ Invoke-Securise { Invoke-BilAction -Action 'ParamAlimentation' } })
    $UI.BtnVeiActualiser.Add_Click({ Invoke-Securise { Update-VeiAffichage; Request-BilAnalyse } })

    # Système
    $UI.BtnSysRestaurer.Add_Click({ Invoke-Securise { Invoke-SysRestaurer } })
    $UI.BtnSysActualiser.Add_Click({ Invoke-Securise { Request-BilAnalyse } })
    $UI.BtnSysWindowsUpdate.Add_Click({ Invoke-Securise { Invoke-BilAction -Action 'WindowsUpdate' } })
    $UI.BtnSysStore.Add_Click({ Invoke-Securise { Invoke-BilAction -Action 'StoreMaj' } })

    # Écran et téléviseur
    $UI.BtnEcrAffichage.Add_Click({ Invoke-Securise { Invoke-BilAction -Action 'ParamAffichage' } })
    $UI.BtnEcrActualiser.Add_Click({ Invoke-Securise { Request-BilAnalyse } })

    # Maintenance : réparation de Gaming Services (option avancée)
    $UI.BtnSysGamingProcedure.Add_Click({ Invoke-Securise { Invoke-BilAction -Action 'ProcedureGaming' } })
    $UI.BtnSysGamingReparer.Add_Click({ Invoke-Securise { Invoke-SysReparationGaming } })
