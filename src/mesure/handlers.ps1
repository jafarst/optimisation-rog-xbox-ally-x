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
    $UI.BtnMesPmTelecharger.Add_Click({ Invoke-Securise { Start-MesTelechargementPresentMon } })

    # Essai avant / après
    $UI.BtnMesEssaiProcessus.Add_Click({ Invoke-Securise { Update-MesListeProcessus -Combo $script:UI.ComboMesEssaiProcessus } })
    $UI.BtnMesEssaiPmTelecharger.Add_Click({ Invoke-Securise { Start-MesTelechargementPresentMon } })
    $UI.BtnMesEssaiAvant.Add_Click({ Invoke-Securise { Start-MesEssaiPassage -Etat 'Avant' } })
    $UI.BtnMesEssaiApres.Add_Click({ Invoke-Securise { Start-MesEssaiPassage -Etat 'Apres' } })
    $UI.BtnMesEssaiArreter.Add_Click({ Invoke-Securise { Stop-MesEssaiPassage } })
    # Bouton vert de l'encadré « En bref » (refonte 1.6) : passage conseillé, Avant ou Après
    $UI.BtnMesEssaiSuivant.Add_Click({ Invoke-Securise { Start-MesEssaiSuivant } })
    $UI.BtnMesEssaiEcarter.Add_Click({ Invoke-Securise { Switch-MesEssaiExclusion } })
    $UI.BtnMesEssaiCopier.Add_Click({ Invoke-Securise { Copy-MesEssaiResultat } })
    $UI.BtnMesEssaiDossier.Add_Click({ Invoke-Securise { Open-MesEssaiDossier } })
    $UI.BtnMesEssaiOuvrir.Add_Click({ Invoke-Securise { Open-MesEssaiChoisi } })
    $UI.BtnMesEssaiListe.Add_Click({ Invoke-Securise { Update-MesEssaiListe } })
    $UI.BtnMesEssaiNouveau.Add_Click({ Invoke-Securise { New-MesEssaiFormulaire } })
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
