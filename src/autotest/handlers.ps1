    # ----- Module autotest : carte « Autotest de l'Optimiseur » (onglet Maintenance) -----
    $UI.BtnAutoLancer.Add_Click({ Invoke-Securise { Start-Autotest } })
    $UI.BtnAutoCopier.Add_Click({ Invoke-Securise { Copy-AutoRapport } })
    $UI.BtnAutoDossier.Add_Click({ Invoke-Securise { Open-AutoDossier } })
    $UI.GrilleAuto.Add_SelectionChanged({ Invoke-Securise { Show-AutoDetail } })
