# Tâche « Relevé technique » : écrit C:\ProgramData\OptimiseurPC\releves\releve_<date>_<heure>.txt (UTF-8).
# Chaque bloc est indépendant (try/catch dans Add-RelBloc) et repère entre crochets les essais auxquels il répond.
function Get-RelReleveTechnique {
    param([hashtable]$Entree)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $maintenant = Get-Date
    [void](New-Item -ItemType Directory -Path $Entree.Dossier -Force)
    $fichier = Join-Path $Entree.Dossier ('releve_{0}.txt' -f $maintenant.ToString('yyyy-MM-dd_HH-mm-ss', $ci))
    $sb = New-Object System.Text.StringBuilder
    $profils = @(Get-RelProfils)
    $sid = [string]$Entree.SidSession
    $systeme32 = Join-Path $env:SystemRoot 'System32'

    [void]$sb.AppendLine('RELEVÉ TECHNIQUE - Optimiseur PC version ' + $Entree.Version)
    [void]$sb.AppendLine('Date : ' + $maintenant.ToString('yyyy-MM-dd HH:mm:ss', $ci) + ' (heure locale, UTC' + $maintenant.ToString('zzz', $ci) + ')')
    [void]$sb.AppendLine('Merci de relire ce fichier avant de l''envoyer. Il ne contient ni mot de passe, ni contenu de vos fichiers personnels, ni numéro de série ;')
    [void]$sb.AppendLine('les adresses physiques des cartes réseau, le nom du réseau Wi-Fi et les noms des comptes sont masqués. Il liste en revanche')
    [void]$sb.AppendLine('vos programmes, applications, services et processus : effacez toute ligne que vous ne souhaitez pas transmettre.')
    [void]$sb.AppendLine('Rien n''a été modifié sur la console pour produire ce relevé (lecture seule). Les numéros [essai n] renvoient à la liste')
    [void]$sb.AppendLine('des essais à faire sur la console (vérification du 26/11/2026, section 5). Le dernier bloc est à compléter à la main.')

    Add-RelBloc -Sb $sb -Titre '1. Application et session [essais 18 et 19]' -Bloc {
        '  Version de l''application : ' + $Entree.Version
        '  Windows PowerShell : ' + $PSVersionTable.PSVersion.ToString() + ' ; CLR : ' + [string]$PSVersionTable.CLRVersion + ' ; processus 64 bits : ' + [Environment]::Is64BitProcess
        '  Culture : ' + [Globalization.CultureInfo]::CurrentCulture.Name + ' ; langue de l''interface : ' + [Globalization.CultureInfo]::CurrentUICulture.Name
        '  Compte administrateur différent du compte de la session : ' + [string]$Entree.AutreCompte
        '  Compte de la session identifié (SID lu, clés HKEY_USERS lues ci-dessous) : ' + [string][bool]$sid
        '  Profil console actif : ' + [string]$Entree.ModeConsole + ' ; console reconnue : ' + [string]$Entree.EstConsole + ' ; modèle lu : ' + [string]$Entree.Modele
        '  Onglets déjà ouverts (chargement différé) : ' + (@($Entree.Onglets) -join ', ')
        '  Jeux détectés par l''application : ' + [string]$Entree.NbJeux + ' ; par lecteur : ' + [string]$Entree.JeuxParLecteur
        '  Option Capteurs ASUS active : ' + [string]$Entree.AsusActif
        $erreurs = @($Entree.ErreursCompilation)
        if ($erreurs.Count -eq 0) { '  Composants C# du module Mesure : compilés' }
        else { foreach ($e in $erreurs) { '  Composant C# non compilé : ' + $e } }
    }

    Add-RelBloc -Sb $sb -Titre '2. Appareil, BIOS, processeur, mémoire [essais 13 et 14]' -Bloc {
        Format-RelObjet -Objet (Get-CimInstance -ClassName Win32_ComputerSystem) -Proprietes @('Manufacturer', 'Model', 'SystemFamily', 'SystemSKUNumber', 'SystemType', 'TotalPhysicalMemory', 'NumberOfLogicalProcessors', 'AutomaticManagedPagefile')
        Format-RelObjet -Objet (Get-CimInstance -ClassName Win32_BIOS) -Proprietes @('Manufacturer', 'SMBIOSBIOSVersion', 'Version', 'ReleaseDate', 'SMBIOSMajorVersion', 'SMBIOSMinorVersion', 'EmbeddedControllerMajorVersion', 'EmbeddedControllerMinorVersion')
        Format-RelObjet -Objet (Get-CimInstance -ClassName Win32_BaseBoard) -Proprietes @('Manufacturer', 'Product', 'Version')
        foreach ($p in @(Get-CimInstance -ClassName Win32_Processor)) {
            Format-RelObjet -Objet $p -Proprietes @('Name', 'NumberOfCores', 'NumberOfLogicalProcessors', 'MaxClockSpeed', 'CurrentClockSpeed')
        }
        $barrettes = @(Get-CimInstance -ClassName Win32_PhysicalMemory)
        $total = [double]0
        foreach ($b in $barrettes) { $total += [double]$b.Capacity }
        ('  Mémoire installée : {0} barrette(s), {1} octets au total' -f $barrettes.Count, $total.ToString('0', $ci))
        foreach ($b in $barrettes) { Format-RelObjet -Objet $b -Proprietes @('Capacity', 'Speed', 'ConfiguredClockSpeed', 'SMBIOSMemoryType') -Retrait '    ' }
        $os = Get-CimInstance -ClassName Win32_OperatingSystem
        '  Mémoire visible par Windows (TotalVisibleMemorySize, Kio) : ' + [string]$os.TotalVisibleMemorySize
    }

    Add-RelBloc -Sb $sb -Titre '3. Windows : version, build, édition [essai 14]' -Bloc {
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Noms @('ProductName', 'DisplayVersion', 'CurrentBuild', 'CurrentBuildNumber', 'UBR', 'EditionID', 'InstallationType', 'CompositionEditionID')
        Format-RelObjet -Objet (Get-CimInstance -ClassName Win32_OperatingSystem) -Proprietes @('Caption', 'Version', 'BuildNumber', 'OSArchitecture', 'OSLanguage', 'MUILanguages', 'LastBootUpTime')
        '  [Environment]::OSVersion : ' + [Environment]::OSVersion.VersionString
    }

    Add-RelBloc -Sb $sb -Titre '4. Pilote graphique [essais 13 et 14]' -Bloc {
        foreach ($v in @(Get-CimInstance -ClassName Win32_VideoController)) {
            Format-RelObjet -Objet $v -Proprietes @('Name', 'DriverVersion', 'DriverDate', 'AdapterRAM', 'VideoProcessor', 'Status', 'PNPDeviceID', 'InfFilename', 'InfSection')
            '  ---'
        }
        foreach ($d in @(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'")) {
            Format-RelObjet -Objet $d -Proprietes @('DeviceName', 'DriverVersion', 'DriverDate', 'DriverProviderName', 'InfName', 'Manufacturer')
            '  ---'
        }
        '  Valeurs de version et de mémoire des clés de la classe d''affichage (correspondance avec la numérotation AMD « 26.x ») :'
        $classe = 'SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        foreach ($n in 0..9) {
            Get-RelCleRegistre -Ruche 'HKLM' -Chemin ($classe + '\' + $n.ToString('0000')) -Motif '(?i)version|release|radeon|catalyst|driverdate|providername|driverdesc|MemorySize' -Silencieux
        }
    }

    Add-RelBloc -Sb $sb -Titre '5. Écrans : résolution, fréquence, mise à l''échelle' -Bloc {
        foreach ($v in @(Get-CimInstance -ClassName Win32_VideoController)) {
            Format-RelObjet -Objet $v -Proprietes @('Name', 'CurrentHorizontalResolution', 'CurrentVerticalResolution', 'CurrentRefreshRate', 'MinRefreshRate', 'MaxRefreshRate', 'CurrentBitsPerPixel', 'VideoModeDescription')
        }
        try {
            Add-Type -AssemblyName System.Windows.Forms
            foreach ($e in [System.Windows.Forms.Screen]::AllScreens) {
                ('  Écran {0} : {1} x {2} (zone de travail {3} x {4}), principal : {5}, {6} bits' -f $e.DeviceName, $e.Bounds.Width, $e.Bounds.Height, $e.WorkingArea.Width, $e.WorkingArea.Height, $e.Primary, $e.BitsPerPixel)
            }
        } catch { '  Liste des écrans (Windows Forms) indisponible : ' + $_.Exception.Message }
        foreach ($m in @(Get-CimInstance -Namespace $MesEspaceWmi -ClassName WmiMonitorBasicDisplayParams -OperationTimeoutSec 15 -ErrorAction SilentlyContinue)) {
            Format-RelObjet -Objet $m -Proprietes @('InstanceName', 'Active', 'MaxHorizontalImageSize', 'MaxVerticalImageSize', 'VideoInputType')
        }
        Get-RelCleRegistre -Ruche 'HKCU' -Chemin 'Control Panel\Desktop\WindowMetrics' -Noms @('AppliedDPI')
        Get-RelCleRegistre -Ruche 'HKCU' -Chemin 'Control Panel\Desktop' -Noms @('LogPixels', 'Win8DpiScaling')
        if ($sid) { Get-RelCleRegistre -Ruche 'HKU' -Chemin ($sid + '\Control Panel\Desktop\WindowMetrics') -Noms @('AppliedDPI') }
    }

    Add-RelBloc -Sb $sb -Titre '6. Mode Xbox : clé GamingConfiguration, fonction documentée, Explorateur [essai 6]' -Bloc {
        '  Compte administrateur (HKCU) :'
        Get-RelCleRegistre -Ruche 'HKCU' -Chemin 'Software\Microsoft\Windows\CurrentVersion\GamingConfiguration' -SousCles
        if ($sid) {
            '  Compte de la session (HKEY_USERS) :'
            Get-RelCleRegistre -Ruche 'HKU' -Chemin ($sid + '\Software\Microsoft\Windows\CurrentVersion\GamingConfiguration') -SousCles
        }
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\Microsoft\Windows\CurrentVersion\GamingConfiguration' -SousCles
        # Lecture par le module Console : un seul appel, protégé par le témoin xbm_appel_en_cours.tmp
        if (Get-Command -Name Get-XbmEtatBrut -ErrorAction SilentlyContinue) {
            $etatXbm = Get-XbmEtatBrut
            '  IsGamingFullScreenExperienceActive : actif = ' + [string]$etatXbm.Actif + ' ; ' + [string]$etatXbm.Diagnostic + ' ; GamingHomeApp = ' + [string]$etatXbm.AppAccueil
        } else { '  Essai de IsGamingFullScreenExperienceActive : module Console absent.' }
        $explorateurs = @(Get-Process -Name explorer -ErrorAction SilentlyContinue)
        $debuts = @($explorateurs | ForEach-Object { try { $_.StartTime.ToString('yyyy-MM-dd HH:mm:ss', $ci) } catch { '?' } })
        ('  Processus explorer.exe : {0} ; démarrage : {1}' -f $explorateurs.Count, ($debuts -join ', '))
        '  Dernier démarrage de Windows : ' + (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime.ToString('yyyy-MM-dd HH:mm:ss', $ci)
    }

    Add-RelBloc -Sb $sb -Titre '7. Paquets Appx : nom et version [essais 14 et 15]' -Bloc {
        $paquets = $null
        try { $paquets = @(Get-AppxPackage -AllUsers -ErrorAction Stop) }
        catch { '  (liste de tous les comptes impossible : ' + $_.Exception.Message + ' ; compte administrateur seul)'; $paquets = @(Get-AppxPackage -ErrorAction SilentlyContinue) }
        $vus = @{}
        $lignes = New-Object 'System.Collections.Generic.List[string]'
        foreach ($p in $paquets) {
            $cle = [string]$p.Name + ' ' + [string]$p.Version
            if ($vus.ContainsKey($cle)) { continue }
            $vus[$cle] = $true
            $lignes.Add(('  {0}  {1}  {2}' -f $p.Name, $p.Version, $p.Architecture))
        }
        ('  {0} paquet(s)' -f $lignes.Count)
        $lignes | Sort-Object
    }

    Add-RelBloc -Sb $sb -Titre '8. Logiciels installés liés au jeu et au matériel [essais 14 et 15]' -Bloc {
        $motif = '(?i)ASUS|Armoury|\bROG\b|MyASUS|AMD|Radeon|Ryzen|Xbox|Gaming|Dolby|Realtek|MediaTek|Steam|Epic Games|\bEA\b|Ubisoft|Battle\.net|GOG|PresentMon|Vanguard|Riot'
        $emplacements = @(
            @{ Ruche = 'HKLM'; Chemin = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' },
            @{ Ruche = 'HKLM'; Chemin = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' },
            @{ Ruche = 'HKCU'; Chemin = 'Software\Microsoft\Windows\CurrentVersion\Uninstall' })
        if ($sid) { $emplacements += @{ Ruche = 'HKU'; Chemin = ($sid + '\Software\Microsoft\Windows\CurrentVersion\Uninstall') } }
        $lignes = New-Object 'System.Collections.Generic.List[string]'
        foreach ($e in $emplacements) {
            $hive = [Microsoft.Win32.RegistryHive]::Users
            if ($e.Ruche -eq 'HKLM') { $hive = [Microsoft.Win32.RegistryHive]::LocalMachine } elseif ($e.Ruche -eq 'HKCU') { $hive = [Microsoft.Win32.RegistryHive]::CurrentUser }
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
            try {
                $racine = $base.OpenSubKey($e.Chemin, $false)
                if (-not $racine) { continue }
                try {
                    foreach ($nom in $racine.GetSubKeyNames()) {
                        $sous = $racine.OpenSubKey($nom, $false)
                        if (-not $sous) { continue }
                        try {
                            $affiche = [string]$sous.GetValue('DisplayName', '')
                            $editeur = [string]$sous.GetValue('Publisher', '')
                            if ($affiche -and (($affiche -match $motif) -or ($editeur -match $motif))) {
                                $lignes.Add(('  {0} | {1} | {2}' -f $affiche, [string]$sous.GetValue('DisplayVersion', ''), $editeur))
                            }
                        } finally { $sous.Close() }
                    }
                } finally { $racine.Close() }
            } finally { $base.Close() }
        }
        ('  {0} entrée(s) retenue(s)' -f $lignes.Count)
        $lignes | Sort-Object -Unique
    }

    Add-RelBloc -Sb $sb -Titre '9. Services : nom, type de démarrage, état [essais 11 et 15]' -Bloc {
        $services = @(Get-CimInstance -ClassName Win32_Service | Sort-Object -Property Name)
        ('  {0} service(s) ; colonnes : nom, démarrage, état, démarrage différé' -f $services.Count)
        foreach ($s in $services) { ('  {0,-48} {1,-9} {2,-9} {3}' -f $s.Name, $s.StartMode, $s.State, $s.DelayedAutoStart) }
        foreach ($nom in @('vgc', 'vgk')) {
            $v = @($services | Where-Object { $_.Name -eq $nom })
            if ($v.Count -gt 0) { ('  Riot Vanguard : service {0} présent ({1}, {2})' -f $nom, $v[0].StartMode, $v[0].State) } else { ('  Riot Vanguard : service {0} absent' -f $nom) }
        }
    }

    Add-RelBloc -Sb $sb -Titre '10. Programmes au démarrage : clés StartupApproved (octets bruts) et noms des clés Run [essai 9]' -Bloc {
        foreach ($s in @('Run', 'Run32', 'StartupFolder')) {
            Get-RelCleRegistre -Ruche 'HKLM' -Chemin ('SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\' + $s)
            Get-RelCleRegistre -Ruche 'HKCU' -Chemin ('Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\' + $s)
            if ($sid) { Get-RelCleRegistre -Ruche 'HKU' -Chemin ($sid + '\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\' + $s) }
        }
        '  Noms des entrées des clés Run (commandes non recopiées) :'
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -NomsSeulement
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run' -NomsSeulement
        Get-RelCleRegistre -Ruche 'HKCU' -Chemin 'Software\Microsoft\Windows\CurrentVersion\Run' -NomsSeulement
        if ($sid) { Get-RelCleRegistre -Ruche 'HKU' -Chemin ($sid + '\Software\Microsoft\Windows\CurrentVersion\Run') -NomsSeulement }
    }

    Add-RelBloc -Sb $sb -Titre '11. Applications en arrière-plan : stratégie AppPrivacy et réglage utilisateur [essai 8]' -Bloc {
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\Policies\Microsoft\Windows\AppPrivacy'
        Get-RelCleRegistre -Ruche 'HKCU' -Chemin 'Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Noms @('GlobalUserDisabled', 'Migrated')
        if ($sid) { Get-RelCleRegistre -Ruche 'HKU' -Chemin ($sid + '\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications') -Noms @('GlobalUserDisabled', 'Migrated') }
    }

    Add-RelBloc -Sb $sb -Titre '12. MMCSS et optimisation de la distribution (valeurs lues, jamais modifiées)' -Bloc {
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -SousCles
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config'
    }

    Add-RelBloc -Sb $sb -Titre '13. Classes de performance Win32_PerfFormattedData_* (GPU, Thermal, Memory, ProcessorInformation) [essai 4]' -Bloc {
        $chrono = [Diagnostics.Stopwatch]::StartNew()
        $classes = @(Get-CimClass -ClassName 'Win32_PerfFormattedData_*' -OperationTimeoutSec 90 | Where-Object { $_.CimClassName -match '(?i)GPU|Thermal|Memory|ProcessorInformation' } | Sort-Object -Property CimClassName)
        ('  {0} classe(s) retenue(s) ; énumération en {1} ms. Une première lecture peut renvoyer 0 pour les compteurs de débit.' -f $classes.Count, $chrono.ElapsedMilliseconds)
        $techniques = '^(Caption|Description|Frequency_Object|Frequency_PerfTime|Frequency_Sys100NS|Timestamp_Object|Timestamp_PerfTime|Timestamp_Sys100NS)$'
        foreach ($c in $classes) {
            ''
            '  --- ' + $c.CimClassName
            $proprietes = @($c.CimClassProperties | Where-Object { $_.Name -notmatch $techniques } | ForEach-Object { $_.Name })
            '  Propriétés : ' + ($proprietes -join ', ')
            try {
                $ch = [Diagnostics.Stopwatch]::StartNew()
                $instances = @(Get-CimInstance -ClassName $c.CimClassName -OperationTimeoutSec 30 -ErrorAction Stop)
                ('  Instances : {0} (lecture complète en {1} ms)' -f $instances.Count, $ch.ElapsedMilliseconds)
                $detail = $instances
                if ($instances.Count -gt 12) {
                    '  Noms des 15 premières instances : ' + ((@($instances | Select-Object -First 15 | ForEach-Object { [string]$_.Name })) -join ' | ')
                    $detail = @($instances | Where-Object { [string]$_.Name -match '_Total|engtype_3D' } | Select-Object -First 3)
                    if ($detail.Count -eq 0) { $detail = @($instances | Select-Object -First 3) }
                }
                foreach ($i in $detail) {
                    '    [' + [string]$i.Name + ']'
                    Format-RelObjet -Objet $i -Proprietes $proprietes -Retrait '      '
                }
            } catch { '  Lecture impossible : ' + $_.Exception.Message }
        }
        ''
        '  Essai de Get-Counter avec un chemin anglais (\Processor(_Total)\% Processor Time) sur ce Windows :'
        try {
            $ech = Get-Counter -Counter '\Processor(_Total)\% Processor Time' -MaxSamples 1 -ErrorAction Stop
            '    réussi : ' + (Format-RelValeur ([double]$ech.CounterSamples[0].CookedValue))
        } catch { '    échec : ' + $_.Exception.Message }
        '  Ensembles de compteurs dont le nom contient GPU ou therm (noms localisés) :'
        try {
            foreach ($e in @(Get-Counter -ListSet * -ErrorAction Stop | Where-Object { $_.CounterSetName -match '(?i)GPU|therm' } | Sort-Object -Property CounterSetName)) {
                ('    {0} ({1} chemins)' -f $e.CounterSetName, @($e.Paths).Count)
            }
        } catch { '    liste impossible : ' + $_.Exception.Message }
        ''
        '  Durée d''un relevé complet de la mesure de session (session CIM réutilisée) :'
        $cim = New-MesSessionCim
        try {
            $protocole = 'aucune (requêtes directes)'
            if ($cim) { $protocole = [string]$cim.Protocol }
            '    session CIM : ' + $protocole
            $ch = [Diagnostics.Stopwatch]::StartNew()
            $dispo = Initialize-MesDispo -Cim $cim
            ('    sources disponibles ({0} ms) : GPU {1}, mémoire GPU {2}, zones {3} ({4}), processeur {5} ({6}), mémoire {7}, batterie {8}' -f $ch.ElapsedMilliseconds, $dispo.Gpu, $dispo.GpuMem, $dispo.Zones, (@($dispo.ColonnesZones.Values) -join ' '), $dispo.Cpu, $dispo.RequeteCpu, $dispo.Mem, $dispo.Batterie)
            [void](Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus $false)
            $ch = [Diagnostics.Stopwatch]::StartNew()
            $e = Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus $false
            ('    second relevé en {0} ms ; valeurs : {1}' -f $ch.ElapsedMilliseconds, ((@($e.Keys | Sort-Object | ForEach-Object { $_ + '=' + (Format-MesInvariant $e[$_]) })) -join ' ; '))
        } finally { Remove-MesSessionCim -Cim $cim }
    }

    Add-RelBloc -Sb $sb -Titre '14. Espace root\wmi : classes Battery, Thermal, Asus (valeurs ; méthodes des classes ASUS) [essais 2, 3 et 5]' -Bloc {
        $classes = @(Get-CimClass -Namespace $MesEspaceWmi -OperationTimeoutSec 90 | Where-Object { $_.CimClassName -match '(?i)Battery|Thermal|Asus|Atk' } | Sort-Object -Property CimClassName)
        ('  {0} classe(s) retenue(s)' -f $classes.Count)
        foreach ($c in $classes) {
            ''
            ('  --- {0} (classe parente : {1})' -f $c.CimClassName, $c.CimSuperClassName)
            if ($c.CimClassName -match '(?i)Asus|Atk') {
                $methodes = @($c.CimClassMethods)
                ('  Méthodes : {0}' -f $methodes.Count)
                foreach ($m in $methodes) {
                    $params = @($m.Parameters | ForEach-Object {
                        $sens = ''
                        try { if ($_.Qualifiers['In']) { $sens += 'in ' }; if ($_.Qualifiers['Out']) { $sens += 'out ' } } catch { }
                        ('{0}{1} {2}' -f $sens, $_.CimType, $_.Name)
                    })
                    ('    {0}({1}) -> {2}' -f $m.Name, ($params -join ', '), $m.ReturnType)
                }
            }
            if (([string]$c.CimSuperClassName -match '(?i)Event$|^__') -or ($c.CimClassName -match '(?i)Event$')) { '  Classe d''événement : instances non lues.'; continue }
            try {
                $instances = @(Get-CimInstance -Namespace $MesEspaceWmi -ClassName $c.CimClassName -OperationTimeoutSec 20 -ErrorAction Stop)
                ('  Instances : {0}' -f $instances.Count)
                foreach ($i in @($instances | Select-Object -First 8)) { Format-RelObjet -Objet $i -Retrait '    '; '    -' }
            } catch { '  Lecture impossible : ' + $_.Exception.Message }
        }
    }

    Add-RelBloc -Sb $sb -Titre '15. Zones thermiques natives et journal thermique [essai 3]' -Bloc {
        '  Les températures ci-dessous sont celles de capteurs choisis par le constructeur (à comparer au moniteur du Command Center).'
        foreach ($z in @(Get-CimInstance -ClassName $MesClasseZoneThermique -OperationTimeoutSec 20)) {
            $hp = $null
            try { $hp = $z.HighPrecisionTemperature } catch { }
            ('  {0} : Temperature = {1} K ; HighPrecisionTemperature = {2} ; soit {3} °C ; PercentPassiveLimit = {4} ; ThrottleReasons = {5}' -f $z.Name, $z.Temperature, (Format-RelValeur $hp), (Format-RelValeur ([math]::Round((ConvertTo-MesCelsiusZone $z), 1))), $z.PercentPassiveLimit, $z.ThrottleReasons)
        }
        try {
            foreach ($z in @(Get-CimInstance -Namespace $MesEspaceWmi -ClassName $MesClasseZoneAcpi -OperationTimeoutSec 20 -ErrorAction Stop)) {
                $c = [double]$z.CurrentTemperature / 10 - 273.15
                ('  {0} : CurrentTemperature = {1} (dixièmes de K) soit {2} °C ; CriticalTripPoint = {3} ; PassiveTripPoint = {4}' -f $z.InstanceName, $z.CurrentTemperature, ([math]::Round($c, 1)).ToString($ci), $z.CriticalTripPoint, $z.PassiveTripPoint)
            }
        } catch { '  ' + $MesClasseZoneAcpi + ' : ' + $_.Exception.Message }
        '  Événements Kernel-Power 86 (arrêt thermique critique) et 125 (zone énumérée) ; identifiant, date, valeurs brutes :'
        try {
            foreach ($ev in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 86, 125 } -MaxEvents 20 -ErrorAction Stop)) {
                ('    {0} {1} : {2}' -f $ev.Id, $ev.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss', $ci), ((@($ev.Properties | ForEach-Object { Format-RelValeur $_.Value })) -join ' | '))
            }
        } catch { '    aucun événement lu (' + $_.Exception.Message + ')' }
        '  Journal Microsoft-Windows-Kernel-Power/Thermal-Operational (événement 114 : limitation passive) :'
        try {
            foreach ($ev in @(Get-WinEvent -LogName 'Microsoft-Windows-Kernel-Power/Thermal-Operational' -MaxEvents 20 -ErrorAction Stop)) {
                ('    {0} {1} : {2}' -f $ev.Id, $ev.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss', $ci), ((@($ev.Properties | ForEach-Object { Format-RelValeur $_.Value })) -join ' | '))
            }
        } catch { '    aucun événement lu (' + $_.Exception.Message + ')' }
    }

    Add-RelBloc -Sb $sb -Titre '16. Batterie [essai 5]' -Bloc {
        $batteries = @(Get-CimInstance -ClassName Win32_Battery)
        if ($batteries.Count -eq 0) { '  Win32_Battery : aucune batterie.' }
        foreach ($b in $batteries) { Format-RelObjet -Objet $b -Proprietes @('Name', 'Chemistry', 'DesignVoltage', 'EstimatedChargeRemaining', 'EstimatedRunTime', 'BatteryStatus', 'Availability') }
        $etat = Get-MesEtatBatterie -Cim $null
        if ($etat) {
            ('  BatteryStatus (root\wmi) : secteur {0} ; en charge {1} ; en décharge {2} ; ChargeRate {3} mW ; DischargeRate {4} mW ; RemainingCapacity {5} mWh ; Voltage {6} mV ; puissance déduite {7} W' -f $etat.Secteur, $etat.Charge, $etat.Decharge, (Format-MesInvariant $etat.ChargeMw), (Format-MesInvariant $etat.DechargeMw), (Format-MesInvariant $etat.CapaciteMwh), (Format-MesInvariant $etat.TensionMv), (Format-MesInvariant $etat.PuissanceW))
        } else { '  BatteryStatus (root\wmi) : classe absente ou sans instance.' }
        '  Unités supposées : mWh, mW et mV (batterie en unités absolues) ; à confirmer par des valeurs plausibles (80 Wh environ à pleine charge).'
        '  Dernières vérifications du chargeur faites par l''application (chargeur.txt) :'
        Get-RelFinFichier -Chemin $Entree.FichierChargeur -Lignes 30
    }

    Add-RelBloc -Sb $sb -Titre '17. Alimentation et veille (sorties brutes) [essai 10]' -Bloc {
        $pc = Join-Path $systeme32 'powercfg.exe'
        '  powercfg /a :'
        Get-RelSortieCommande -Commande $pc -Arguments @('/a')
        '  powercfg /getactivescheme :'
        Get-RelSortieCommande -Commande $pc -Arguments @('/getactivescheme')
        '  powercfg /query SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION (action du bouton d''alimentation) :'
        Get-RelSortieCommande -Commande $pc -Arguments @('/query', 'SCHEME_CURRENT', 'SUB_BUTTONS', 'PBUTTONACTION')
        '  powercfg /aliases :'
        Get-RelSortieCommande -Commande $pc -Arguments @('/aliases')
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SYSTEM\CurrentControlSet\Control\Power' -Noms @('HibernateEnabled', 'HibernateEnabledDefault', 'HiberFileType', 'HiberFileSizePercent', 'CsEnabled', 'PlatformAoAcOverride')
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Noms @('HiberbootEnabled')
        $hiber = Join-Path ($env:SystemDrive + '\') 'hiberfil.sys'
        try {
            $f = Get-Item -LiteralPath $hiber -Force -ErrorAction Stop
            ('  hiberfil.sys : {0} octets ({1})' -f $f.Length, (Format-Taille ([double]$f.Length)))
        } catch { '  hiberfil.sys : absent ou illisible (' + $_.Exception.Message + ')' }
    }

    Add-RelBloc -Sb $sb -Titre '18. Mémoire virtuelle : fichier d''échange, charge de validation, Get-MMAgent' -Bloc {
        '  AutomaticManagedPagefile = ' + [string](Get-CimInstance -ClassName Win32_ComputerSystem).AutomaticManagedPagefile
        foreach ($u in @(Get-CimInstance -ClassName Win32_PageFileUsage)) { Format-RelObjet -Objet $u -Proprietes @('Name', 'AllocatedBaseSize', 'CurrentUsage', 'PeakUsage', 'TempPageFile') }
        foreach ($s in @(Get-CimInstance -ClassName Win32_PageFileSetting)) { Format-RelObjet -Objet $s -Proprietes @('Name', 'InitialSize', 'MaximumSize') }
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Noms @('PagingFiles', 'ExistingPageFiles', 'ClearPageFileAtShutdown', 'DisablePagingExecutive', 'LargeSystemCache')
        Format-RelObjet -Objet (Get-CimInstance -ClassName $MesClasseMemoire) -Proprietes @('AvailableMBytes', 'CommittedBytes', 'CommitLimit', 'PercentCommittedBytesInUse', 'StandbyCacheCoreBytes', 'StandbyCacheNormalPriorityBytes', 'StandbyCacheReserveBytes', 'ModifiedPageListBytes', 'FreeAndZeroPageListBytes', 'PageReadsPersec')
        '  Get-MMAgent :'
        Format-RelObjet -Objet (Get-MMAgent) -Retrait '    '
        $sysmain = Get-Service -Name 'SysMain' -ErrorAction SilentlyContinue
        if ($sysmain) { ('  Service SysMain : {0} ({1})' -f $sysmain.Status, $sysmain.StartType) } else { '  Service SysMain : absent' }
    }

    Add-RelBloc -Sb $sb -Titre '19. Sécurité : DeviceGuard, Secure Boot, TPM [essai 11]' -Bloc {
        try { Format-RelObjet -Objet (Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop) }
        catch { '  Win32_DeviceGuard : ' + $_.Exception.Message }
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SYSTEM\CurrentControlSet\Control\DeviceGuard'
        Get-RelCleRegistre -Ruche 'HKLM' -Chemin 'SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'
        try { '  Secure Boot (Confirm-SecureBootUEFI) : ' + [string](Confirm-SecureBootUEFI -ErrorAction Stop) } catch { '  Secure Boot : ' + $_.Exception.Message }
        try { Format-RelObjet -Objet (Get-Tpm -ErrorAction Stop) -Proprietes @('TpmPresent', 'TpmReady', 'TpmEnabled', 'TpmActivated', 'TpmOwned', 'ManufacturerIdTxt', 'ManufacturerVersion', 'ManagedAuthLevel') }
        catch { '  Get-Tpm : ' + $_.Exception.Message }
        try { Format-RelObjet -Objet (Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop) -Proprietes @('SpecVersion', 'ManufacturerVersion', 'IsActivated_InitialValue', 'IsEnabled_InitialValue') }
        catch { '  Win32_Tpm : ' + $_.Exception.Message }
    }

    Add-RelBloc -Sb $sb -Titre '20. Réseau : cartes, propriétés avancées, Wi-Fi (sortie brute masquée)' -Bloc {
        foreach ($a in @(Get-NetAdapter -ErrorAction Stop | Sort-Object -Property Name)) {
            Format-RelObjet -Objet $a -Proprietes @('Name', 'InterfaceDescription', 'Status', 'MediaType', 'PhysicalMediaType', 'LinkSpeed', 'DriverVersionString', 'DriverDate', 'DriverProvider', 'NdisVersion', 'Virtual')
            try {
                foreach ($p in @($a | Get-NetAdapterAdvancedProperty -ErrorAction Stop | Sort-Object -Property DisplayName)) {
                    $valeur = $p.RegistryValue
                    if ([string]$p.RegistryKeyword -match '(?i)NetworkAddress') { $valeur = '<masqué>' }
                    ('    {0} | {1} = {2}' -f $p.DisplayName, $p.RegistryKeyword, (Format-RelValeur $valeur))
                }
            } catch { '    Propriétés avancées : ' + $_.Exception.Message }
            '  ---'
        }
        '  netsh wlan show interfaces (sortie brute ; nom du réseau et adresses physiques masqués) :'
        Protect-RelTexteReseau -Lignes @(Get-RelSortieCommande -Commande (Join-Path $systeme32 'netsh.exe') -Arguments @('wlan', 'show', 'interfaces'))
    }

    Add-RelBloc -Sb $sb -Titre '21. Stockage : lecteurs, disques, fiabilité, .GamingRoot, TRIM, débits mesurés [essai 16]' -Bloc {
        foreach ($v in @(Get-Volume -ErrorAction Stop | Where-Object { $_.DriveLetter } | Sort-Object -Property DriveLetter)) {
            Format-RelObjet -Objet $v -Proprietes @('DriveLetter', 'FileSystemLabel', 'FileSystem', 'DriveType', 'Size', 'SizeRemaining', 'HealthStatus', 'AllocationUnitSize')
            '  ---'
        }
        foreach ($p in @(Get-Partition -ErrorAction Stop | Where-Object { $_.DriveLetter })) {
            try {
                $d = Get-Disk -Number $p.DiskNumber -ErrorAction Stop
                ('  Lecteur {0}: disque {1} ({2}, bus {3}, table {4})' -f $p.DriveLetter, $p.DiskNumber, $d.FriendlyName, $d.BusType, $d.PartitionStyle)
            } catch { ('  Lecteur {0}: disque {1} (détail impossible)' -f $p.DriveLetter, $p.DiskNumber) }
        }
        foreach ($pd in @(Get-PhysicalDisk -ErrorAction Stop)) {
            Format-RelObjet -Objet $pd -Proprietes @('DeviceId', 'FriendlyName', 'MediaType', 'BusType', 'Size', 'HealthStatus', 'OperationalStatus', 'FirmwareVersion')
            try { Format-RelObjet -Objet ($pd | Get-StorageReliabilityCounter -ErrorAction Stop) -Proprietes @('Wear', 'Temperature', 'TemperatureMax', 'PowerOnHours', 'ReadErrorsTotal', 'ReadErrorsUncorrected', 'WriteErrorsTotal', 'WriteErrorsUncorrected', 'ReadLatencyMax', 'WriteLatencyMax', 'StartStopCycleCount') -Retrait '    ' }
            catch { '    Compteurs de fiabilité : ' + $_.Exception.Message }
            '  ---'
        }
        '  Fichier .GamingRoot (jeux Xbox) à la racine de chaque lecteur :'
        foreach ($dr in [IO.DriveInfo]::GetDrives()) {
            if (-not $dr.IsReady) { ('    {0} : lecteur non prêt' -f $dr.Name); continue }
            $f = Join-Path $dr.RootDirectory.FullName '.GamingRoot'
            if ([IO.File]::Exists($f)) { ('    {0} : présent ({1} octets) ; type {2}, {3}' -f $dr.Name, (New-Object IO.FileInfo($f)).Length, $dr.DriveType, $dr.DriveFormat) }
            else { ('    {0} : absent ; type {1}, {2}' -f $dr.Name, $dr.DriveType, $dr.DriveFormat) }
        }
        '  TRIM : fsutil behavior query DisableDeleteNotify (sortie brute) :'
        Get-RelSortieCommande -Commande (Join-Path $systeme32 'fsutil.exe') -Arguments @('behavior', 'query', 'DisableDeleteNotify')
        '  Tests de débit faits par l''application (debits.txt) :'
        Get-RelFinFichier -Chemin $Entree.FichierDebits -Lignes 20
    }

    Add-RelBloc -Sb $sb -Titre '22. AMD : dossiers de %LOCALAPPDATA%\AMD, fichiers de AMD\CN (noms et tailles) [essai 12]' -Bloc {
        $i = 0
        foreach ($p in $profils) {
            $i++
            $profil = '<profil {0}>' -f $i
            $amd = Join-Path $p.FullName 'AppData\Local\AMD'
            if (-not (Test-Path -LiteralPath $amd)) { ('  {0} : pas de dossier AMD' -f $profil); continue }
            ('  {0}\AppData\Local\AMD : dossiers = {1}' -f $profil, ((@(Get-ChildItem -LiteralPath $amd -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })) -join ', '))
            $cn = Join-Path $amd 'CN'
            if (-not (Test-Path -LiteralPath $cn)) { '    pas de dossier CN'; continue }
            $fichiers = @(Get-ChildItem -LiteralPath $cn -File -Recurse -Force -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending)
            ('    AMD\CN : {0} fichier(s) (les 40 plus récents ci-dessous)' -f $fichiers.Count)
            foreach ($f in @($fichiers | Select-Object -First 40)) {
                ('    {0} | {1} octets | {2}' -f $f.FullName.Substring($cn.Length).TrimStart('\'), $f.Length, $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss', $ci))
            }
            if ($fichiers.Count -gt 0) { ('    Première ligne du plus récent ({0}) : {1}' -f $fichiers[0].Name, (Get-RelPremiereLigne -Chemin $fichiers[0].FullName)) }
        }
        if ($profils.Count -eq 0) { '  Aucun profil lu.' }
    }

    Add-RelBloc -Sb $sb -Titre '23. Cache de shaders DirectX (D3DSCache) : taille' -Bloc {
        $i = 0
        foreach ($p in $profils) {
            $i++
            $d = Join-Path $p.FullName 'AppData\Local\D3DSCache'
            if (-not (Test-Path -LiteralPath $d)) { ('  <profil {0}> : absent' -f $i); continue }
            $f = @(Get-ChildItem -LiteralPath $d -File -Recurse -Force -ErrorAction SilentlyContinue)
            $total = [double]0
            foreach ($x in $f) { $total += [double]$x.Length }
            ('  <profil {0}> : {1} fichier(s), {2} octets ({3})' -f $i, $f.Count, $total.ToString('0', $ci), (Format-Taille $total))
        }
    }

    Add-RelBloc -Sb $sb -Titre '24. Périphérique ASUS \\.\ATKACPI et lectures en lecture seule [essai 2]' -Bloc {
        if (-not ('OptimiseurPC.AsusAcpi' -as [type])) { '  Composant C# de lecture ASUS non compilé : présence non testée.' }
        else {
            $code = [OptimiseurPC.AsusAcpi]::TesterPresence()
            if ($code -eq 0) { '  Périphérique \\.\ATKACPI : présent (ouverture réussie, aucune commande envoyée pour ce test).' }
            else { '  Périphérique \\.\ATKACPI : ' + (Get-AsusTexteErreur -Code $code) }
            if ($Entree.AsusActif -and ($code -eq 0)) {
                '  Option Capteurs ASUS active : lectures (méthode DSTS uniquement), à comparer au moniteur du Command Center :'
                foreach ($r in @(Get-AsusCapteurs)) { ('    0x{0:X8} {1} : brut {2} ; {3} ; {4}' -f $r.Id, $r.Nom, $r.Brut, $r.Texte, $r.Statut) }
            } else { '  Lectures non faites : option Capteurs ASUS inactive ou périphérique absent.' }
        }
        '  Lectures précédentes (asus_lectures.txt) :'
        Get-RelFinFichier -Chemin $Entree.FichierAsus -Lignes 30
    }

    Add-RelBloc -Sb $sb -Titre '25. Processus : nom et mémoire [essais 6 et 15]' -Bloc {
        $processus = @(Get-Process -ErrorAction Stop | Sort-Object -Property WorkingSet64 -Descending)
        '  Nombre de processus : ' + $processus.Count
        foreach ($p in $processus) { ('  {0,-44} {1,8} Mo' -f $p.ProcessName, [math]::Round([double]$p.WorkingSet64 / 1MB)) }
    }

    Add-RelBloc -Sb $sb -Titre '26. Journal de l''application : erreurs, avertissements, vidages du cache mémoire [essais 17 et 19]' -Bloc {
        $journaux = @(Get-ChildItem -LiteralPath $Entree.DossierDonnees -Filter 'journal_*.log' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending | Select-Object -First 2 | Sort-Object -Property LastWriteTime)
        if ($journaux.Count -eq 0) { '  Aucun journal.' }
        $retenues = New-Object 'System.Collections.Generic.List[string]'
        foreach ($j in $journaux) {
            foreach ($l in @(Get-Content -LiteralPath $j.FullName -Encoding UTF8 -ErrorAction SilentlyContinue)) {
                if ($l -match '(?i)erreur|avertissement|impossible|échec|Vidage du cache|refus|annulée') { $retenues.Add($l) }
            }
        }
        ('  {0} ligne(s) retenue(s) ; les 60 dernières :' -f $retenues.Count)
        # Nom du compte Windows masqué dans les chemins (relevé destiné à être transmis)
        for ($k = [math]::Max(0, $retenues.Count - 60); $k -lt $retenues.Count; $k++) { '  ' + ($retenues[$k] -replace '(?i)\\Users\\[^\\]+', '\Users\<profil>') }
        '  Fichiers du module (mesures, rapports, outils) :'
        foreach ($d in @($Entree.DossierMesures, $Entree.DossierRapports, $Entree.DossierOutils)) {
            if (-not (Test-Path -LiteralPath $d)) { ('    {0} : absent' -f $d); continue }
            foreach ($f in @(Get-ChildItem -LiteralPath $d -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending | Select-Object -First 30)) {
                ('    {0} | {1} octets | {2}' -f $f.FullName, $f.Length, $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm', $ci))
            }
        }
    }

    Add-RelBloc -Sb $sb -Titre '27. À compléter à la main avant l''envoi (essais que l''application ne peut pas faire)' -Bloc {
        '  Écrivez vos réponses sous chaque question (une ligne suffit), puis enregistrez le fichier.'
        ''
        '  [Essai 1] Armoury Crate SE, mode Manuel : courbe de ventilateur affichée au départ, températures fixes ou libres,'
        '  valeur minimale acceptée, une ou deux courbes, chemin d''accès dans la version 3 :'
        '  Réponse :'
        ''
        '  [Essai 2] Capteurs ASUS (bloc 24) : valeurs affichées au même moment par le moniteur du Command Center (température,'
        '  ventilateurs) ; saccade perçue pendant une mesure de session avec l''option active ?'
        '  Réponse :'
        ''
        '  [Essai 3] Zones thermiques (bloc 15) : température affichée par le moniteur du Command Center au moment du relevé :'
        '  Réponse :'
        ''
        '  [Essai 5] Batterie : pourcentage affiché par Windows ; limite de charge à 80 % active ou non ; chargeur d''origine ou autre :'
        '  Réponse :'
        ''
        '  [Essai 7] Lancement de l''Optimiseur depuis la bibliothèque Xbox et depuis Armoury Crate SE : invite d''élévation'
        '  utilisable au doigt ou à la manette ? fenêtre au premier plan ? retour à l''application Xbox ?'
        '  Réponse :'
        ''
        '  [Essai 8] Blocage de l''arrière-plan (onglet Logiciels) : effet sur la Game Bar, le Command Center et l''application Xbox ?'
        '  Réponse :'
        ''
        '  [Essai 11] Intégrité de la mémoire : images par seconde avant et après sur deux jeux (onglet Mesure, Images par seconde) :'
        '  Réponse :'
        ''
        '  [Essai 12] AMD Software : la page « Performance Metrics » et la commande « Start Logging » existent-elles avec le pilote'
        '  installé par ASUS ? Le démarrage de l''enregistrement fonctionne-t-il au doigt ?'
        '  Réponse :'
        ''
        '  [Essai 13] Mémoire vidéo réglée dans Armoury Crate SE (Paramètres, Performances, Paramètres GPU) :'
        '  Réponse :'
        ''
        '  [Essai 16] Carte microSD : marque, capacité, classe ; résultat du test de débit (sous-onglet Chargeur et stockage) :'
        '  Réponse :'
        ''
        '  [Essai 19] Interface : un onglet lent ou mal affiché ? un message d''erreur ? les boutons sont-ils assez grands au doigt ?'
        '  Réponse :'
        ''
        '  Essais couverts automatiquement par les blocs ci-dessus : 4, 6, 9, 10, 14, 15, 17, 18.'
        '  Pour l''essai 9, réglez d''abord une application sur « à la sortie vers le bureau » (Paramètres, Applications, Démarrage) ;'
        '  pour l''essai 17, lancez une fois la libération de mémoire de basse priorité dans l''application, puis refaites le relevé.'
    }

    [IO.File]::WriteAllText($fichier, $sb.ToString(), [Text.Encoding]::UTF8)
    Write-Log ('Relevé technique enregistré : ' + $fichier)
    $Sync.Resultat = @{ Fichier = $fichier; Octets = (New-Object IO.FileInfo($fichier)).Length }
}
