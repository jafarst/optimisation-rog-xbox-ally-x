@echo off
rem ==========================================================================
rem  Optimiseur PC - lanceur
rem  Ouvre l'Optimiseur PC. Windows demande ensuite l'autorisation administrateur.
rem  En cas d'echec, le message d'erreur reste affiche dans cette fenetre.
rem ==========================================================================
cd /d "%~dp0"
if not exist "%~dp0OptimiseurPC.ps1" (
    echo Le fichier OptimiseurPC.ps1 est introuvable a cote de ce lanceur.
    echo Gardez les deux fichiers dans le meme dossier.
    pause
    exit /b 1
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0OptimiseurPC.ps1"
if errorlevel 1 (
    echo.
    echo Le lancement de l'Optimiseur PC a echoue.
    echo Voir le message ci-dessus ou la boite de dialogue affichee.
    echo Journal : C:\ProgramData\OptimiseurPC
    pause
    exit /b 1
)
exit /b 0
