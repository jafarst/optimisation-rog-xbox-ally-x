    # ----- Réseau et jeu en nuage (module reseau) -----
    # Wi-Fi
    $UI.BtnWifiLire.Add_Click({ Invoke-Securise { Start-WifiLecture; Update-WifiModeFlux; Update-WifiAlimentation } })
    $UI.BtnWifiLocalisation.Add_Click({ Invoke-Securise { Start-Process 'ms-settings:privacy-location' } })
    $UI.BtnWifiReseaux.Add_Click({ Invoke-Securise { Start-Process 'ms-settings:network-wifi' } })
    $UI.BtnWifiCopier.Add_Click({
        Invoke-Securise {
            if ($script:UI.TxtWifiDetails.Text) {
                Set-PressePapiers ($script:UI.TxtWifiVerdict.Text + [Environment]::NewLine + $script:UI.TxtWifiDetails.Text + [Environment]::NewLine + [Environment]::NewLine + $script:UI.TxtWifiPilotes.Text)
                Write-Journal 'État du Wi-Fi copié dans le presse-papiers.'
            }
        }
    })
    $UI.BtnWifiGestionnaire.Add_Click({ Invoke-Securise { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\devmgmt.msc') } })
    $UI.BtnWifiBandeAppliquer.Add_Click({ Invoke-Securise { Set-WifiBandeChoisie } })
    $UI.BtnWifiBandeRestaurer.Add_Click({ Invoke-Securise { Restore-WifiBande } })

    # Test de connexion
    $UI.BtnResTester.Add_Click({ Invoke-Securise { Start-ResTest } })
    $UI.BtnResArreter.Add_Click({ Invoke-Securise { Stop-ResTest } })
    $UI.BtnResCopier.Add_Click({
        Invoke-Securise {
            if ($script:UI.TxtResResultat.Text) { Set-PressePapiers $script:UI.TxtResResultat.Text; Write-Journal 'Résultat du test de connexion copié dans le presse-papiers.' }
        }
    })
    $UI.BtnResFast.Add_Click({ Invoke-Securise { Open-ResLien -Adresse $script:ResLiens.Fast } })
    $UI.BtnResSpeedtest.Add_Click({ Invoke-Securise { Open-ResLien -Adresse $script:ResLiens.Speedtest } })

    # Optimiser le Wi-Fi
    $UI.BtnWifiModeFluxActiver.Add_Click({ Invoke-Securise { Enable-WifiModeFlux } })
    $UI.BtnWifiModeFluxDesactiver.Add_Click({ Invoke-Securise { Disable-WifiModeFlux } })
    $UI.BtnWifiAlimAppliquer.Add_Click({ Invoke-Securise { Set-WifiAlimentationSecteur } })
    $UI.BtnWifiAlimRestaurer.Add_Click({ Invoke-Securise { Restore-WifiAlimentation } })
    $UI.BtnWifiAlimLire.Add_Click({ Invoke-Securise { Update-WifiAlimentation } })
    $UI.BtnResAvantVerifier.Add_Click({ Invoke-Securise { Start-ResAvantSession } })
    $UI.BtnResWindowsUpdate.Add_Click({ Invoke-Securise { Start-Process 'ms-settings:windowsupdate' } })
    $UI.BtnResSteamTelechargements.Add_Click({ Invoke-Securise { Open-ResTelechargementsSteam } })
    $UI.BtnResPreparerSession.Add_Click({ Invoke-Securise { Invoke-PreparationSession } })

    # Jeu en nuage et lecture à distance (navigateur Edge par son protocole microsoft-edge:)
    $UI.BtnNuageAppXbox.Add_Click({ Invoke-Securise { Start-NuageAppXbox } })
    $UI.BtnNuageSiteWeb.Add_Click({ Invoke-Securise { Open-ResLien -Adresse ('microsoft-edge:' + $script:ResLiens.XboxPlay) } })
    $UI.BtnNuageBetterXcloud.Add_Click({ Invoke-Securise { Open-ResLien -Adresse $script:ResLiens.BetterXcloud } })
    $UI.BtnNuageXStreaming.Add_Click({ Invoke-Securise { Open-ResLien -Adresse $script:ResLiens.XStreaming } })
    $UI.BtnNuageGreenlight.Add_Click({ Invoke-Securise { Open-ResLien -Adresse $script:ResLiens.Greenlight } })
    $UI.BtnNuageEmpreinte.Add_Click({ Invoke-Securise { Get-NuageEmpreinte } })
    $UI.BtnNuageDistanceAppXbox.Add_Click({ Invoke-Securise { Start-NuageAppXbox } })
    $UI.BtnNuageDistanceNavigateur.Add_Click({ Invoke-Securise { Open-ResLien -Adresse ('microsoft-edge:' + $script:ResLiens.RemotePlay) } })

    # Chargement différé de l'onglet (lecture du Wi-Fi en tâche de fond)
    $script:InitOnglets['OngletReseau'] = { Initialize-ResOnglet }

    # Restaurations proposées par « Tout rétablir »
    [void]$script:Restaurations.Add(@{ Nom = 'Wi-Fi : mode flux de la session en cours'; Existe = { $t = 'OptimiseurPC.WifiNatif' -as [type]; [bool]($t -and $t::ModeFluxActif) }; Action = { Disable-WifiModeFlux -Silencieux } })
    [void]$script:Restaurations.Add(@{ Nom = 'Wi-Fi : économie d''énergie de la carte sur secteur'; Existe = { Test-Path -LiteralPath $script:WifiFichierAlimentation }; Action = { Restore-WifiAlimentation -SansConfirmation } })
    [void]$script:Restaurations.Add(@{ Nom = 'Wi-Fi : bande préférée de la carte (coupure de quelques secondes)'; Existe = { Test-Path -LiteralPath $script:WifiFichierBande }; Action = { Restore-WifiBande -SansConfirmation } })

    # Fermeture de la fenêtre : le mode flux est rétabli explicitement. Pas d'Invoke-Securise ici : la fenêtre
    # est déjà fermée, aucune boîte de message ne doit s'ouvrir.
    $script:Fenetre.Add_Closed({
        try {
            $typeWifi = 'OptimiseurPC.WifiNatif' -as [type]
            if ($typeWifi -and $typeWifi::ModeFluxActif) { [void]$typeWifi::DesactiverModeFlux() }
        } catch { }
    })
