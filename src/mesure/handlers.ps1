    # ----- Mesure : relevé technique, session, images par seconde, diagnostic, chargeur et stockage, capteurs ASUS -----
    $UI.BtnRelLancer.Add_Click({ Invoke-Securise { Start-RelReleve } })
    $UI.BtnRelOuvrir.Add_Click({ Invoke-Securise { Open-MesDossier -Dossier $script:RelDossierReleves -Selection $script:RelDernierFichier } })
    $UI.BtnRelCopier.Add_Click({ Invoke-Securise { Copy-RelChemin } })

    $UI.BtnMesDemarrer.Add_Click({ Invoke-Securise { Start-MesSession } })
    $UI.BtnMesTerminer.Add_Click({ Invoke-Securise { Stop-MesSession } })
    $UI.BtnMesOuvrirDossier.Add_Click({ Invoke-Securise { Open-MesDossier -Dossier $script:MesDossierMesures -Selection $script:MesFichierSessionCourant } })
    $UI.BtnMesComparer.Add_Click({ Invoke-Securise { Show-MesComparaison } })
    $UI.BtnMesActualiserListe.Add_Click({ Invoke-Securise { Update-MesListeSessions } })

    $UI.BtnMesAmdAnalyser.Add_Click({ Invoke-Securise { Start-MesAnalyseAmd } })
    $UI.BtnMesAmdChoisir.Add_Click({ Invoke-Securise { Select-MesFichierAmd } })
    $UI.BtnMesAmdOuvrir.Add_Click({ Invoke-Securise { Open-MesDossierAmd } })
    $UI.BtnMesPmActualiser.Add_Click({ Invoke-Securise { Update-MesPresentMon; Update-MesListeProcessus } })
    $UI.BtnMesPmLancer.Add_Click({ Invoke-Securise { Start-MesPresentMon } })
    $UI.BtnMesPmOutils.Add_Click({ Invoke-Securise { Open-MesDossier -Dossier $script:MesDossierOutils; Update-MesPresentMon } })
    $UI.BtnMesPassesEffacer.Add_Click({ Invoke-Securise { $script:MesPasses.Clear(); Update-MesPasses } })
    $UI.BtnMesPassesCopier.Add_Click({ Invoke-Securise { Set-PressePapiers $script:UI.TxtMesPasses.Text; Write-Journal 'Passes copiées dans le presse-papiers.' } })

    $UI.BtnDiagBatterie.Add_Click({ Invoke-Securise { Start-DiagRapport -Genre 'batterie' } })
    $UI.BtnDiagEnergie.Add_Click({ Invoke-Securise { Start-DiagRapport -Genre 'energie' } })
    $UI.BtnDiagVeille.Add_Click({ Invoke-Securise { Start-DiagRapport -Genre 'veille' } })
    $UI.BtnDiagOuvrirRapports.Add_Click({ Invoke-Securise { Open-MesDossier -Dossier $script:DiagDossierRapports } })
    $UI.BtnDiagSsd.Add_Click({ Invoke-Securise { Start-DiagSsd } })
    $UI.BtnDiagTrim.Add_Click({ Invoke-Securise { Show-DiagTrim } })
    $UI.BtnDiagDemarrages.Add_Click({ Invoke-Securise { Show-DiagDemarrages } })

    $UI.BtnStoChargeur.Add_Click({ Invoke-Securise { Start-StoChargeur } })
    $UI.BtnStoActualiser.Add_Click({ Invoke-Securise { Start-StoLecteurs } })
    $UI.BtnStoDebit.Add_Click({ Invoke-Securise { Start-StoDebit } })

    $UI.ChkAsusActiver.Add_Click({ Invoke-Securise { Set-AsusOption } })
    $UI.BtnAsusLire.Add_Click({ Invoke-Securise { Start-AsusLecture } })

    # Chargement différé : l'onglet Mesure n'est initialisé qu'à sa première ouverture
    $script:InitOnglets['OngletMesure'] = { Initialize-MesOnglet }
