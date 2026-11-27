#Requires -Version 5.1
<#
    Optimiseur PC pour Windows 11
    Version 1.5 - novembre 2026 (profil console ROG Xbox Ally X : bilan, mode Xbox, jeux, mesure, réseau et jeu
    en nuage, ventilation, batterie, AMD)

    Interface graphique WPF en Windows PowerShell 5.1 (fourni avec Windows 11, aucune installation).
    Lancement : double-clic sur OptimiseurXboxAllyX.exe (recherche de mise à jour) ou sur Lancer_OptimiseurPC.bat
    (Windows demande l'autorisation administrateur).
    Journal et sauvegardes : C:\ProgramData\OptimiseurPC

    Fonctions : tableau de bord, bilan de la console, jeux, mesure et diagnostic, reseau et jeu en nuage,
    nettoyage disque, memoire, programmes au demarrage, programmes / services / applications en arriere-plan,
    maintenance (point de restauration, DISM, SFC, optimisation des disques, tout retablir).
    Sources : script assemble a partir du dossier src (base.ps1 et modules).
#>
param([switch]$Relance)

Set-StrictMode -Off
$ErrorActionPreference = 'Continue'

# =============================================================================
# 0. Relance en Windows PowerShell 5.1 64 bits, mode STA, administrateur
# =============================================================================
$identiteCourante = [Security.Principal.WindowsIdentity]::GetCurrent()
$estAdmin = (New-Object Security.Principal.WindowsPrincipal $identiteCourante).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$estSta   = [Threading.Thread]::CurrentThread.GetApartmentState() -eq [Threading.ApartmentState]::STA
$est51    = $PSVersionTable.PSVersion.Major -eq 5
$est64    = [Environment]::Is64BitProcess -or (-not [Environment]::Is64BitOperatingSystem)

if (-not ($estAdmin -and $estSta -and $est51 -and $est64)) {
    if ($Relance) {
        Add-Type -AssemblyName PresentationFramework
        [void][System.Windows.MessageBox]::Show("Impossible de demarrer dans les conditions requises (Windows PowerShell 5.1, 64 bits, administrateur).", 'Optimiseur PC', 'OK', 'Error')
        exit 1
    }
    $dossierPs = 'System32'
    if ((-not [Environment]::Is64BitProcess) -and [Environment]::Is64BitOperatingSystem) { $dossierPs = 'Sysnative' }
    $ps51 = Join-Path $env:SystemRoot "$dossierPs\WindowsPowerShell\v1.0\powershell.exe"
    $arguments = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "{0}" -Relance' -f $PSCommandPath
    # Un lecteur réseau connecté par l'utilisateur est souvent invisible pour la session administrateur
    if (-not $estAdmin) {
        try {
            $racineScript = [IO.Path]::GetPathRoot($PSCommandPath)
            if ($racineScript -and ($racineScript.Length -le 3) -and ((New-Object IO.DriveInfo $racineScript).DriveType -eq [IO.DriveType]::Network)) {
                Add-Type -AssemblyName PresentationFramework
                [void][System.Windows.MessageBox]::Show("Le dossier de l'Optimiseur PC est sur un lecteur réseau, en général invisible pour la session administrateur.`n`nCopiez le dossier sur le disque local (par exemple dans Documents) puis relancez.", 'Optimiseur PC', 'OK', 'Warning')
                exit 1
            }
        } catch { }
    }
    try {
        if ($estAdmin) { Start-Process -FilePath $ps51 -ArgumentList $arguments | Out-Null }
        else { Start-Process -FilePath $ps51 -ArgumentList $arguments -Verb RunAs | Out-Null }
    } catch {
        Add-Type -AssemblyName PresentationFramework
        [void][System.Windows.MessageBox]::Show(("Les droits administrateur sont nécessaires pour lancer l’Optimiseur PC.`n`n{0}" -f $_.Exception.Message), 'Optimiseur PC', 'OK', 'Warning')
    }
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

# =============================================================================
# 1. Types C# : élément de liste (liaison WPF) et commandes mémoire (API Windows)
# =============================================================================
$CodeCSharp = @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace OptimiseurPC
{
    public class Item : INotifyPropertyChanged
    {
        public event PropertyChangedEventHandler PropertyChanged;
        private void Notifier(string nom)
        {
            PropertyChangedEventHandler h = PropertyChanged;
            if (h != null) { h(this, new PropertyChangedEventArgs(nom)); }
        }

        private bool _selection;
        public bool Selection { get { return _selection; } set { _selection = value; Notifier("Selection"); } }
        private string _nom;
        public string Nom { get { return _nom; } set { _nom = value; Notifier("Nom"); } }
        private string _description;
        public string Description { get { return _description; } set { _description = value; Notifier("Description"); } }
        private string _etat;
        public string Etat { get { return _etat; } set { _etat = value; Notifier("Etat"); } }
        private string _info;
        public string Info { get { return _info; } set { _info = value; Notifier("Info"); } }
        private string _avis;
        public string Avis { get { return _avis; } set { _avis = value; Notifier("Avis"); } }
        private string _source;
        public string Source { get { return _source; } set { _source = value; Notifier("Source"); } }
        private string _chemin;
        public string Chemin { get { return _chemin; } set { _chemin = value; Notifier("Chemin"); } }
        private string _cle;
        public string Cle { get { return _cle; } set { _cle = value; Notifier("Cle"); } }
        private string _id;
        public string Id { get { return _id; } set { _id = value; Notifier("Id"); } }
        private double _valeur;
        public double Valeur { get { return _valeur; } set { _valeur = value; Notifier("Valeur"); } }
    }

    public static class Memoire
    {
        [DllImport("ntdll.dll")]
        private static extern uint NtSetSystemInformation(int infoClass, ref int info, int length);

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern bool OpenProcessToken(IntPtr processHandle, uint desiredAccess, out IntPtr tokenHandle);

        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool LookupPrivilegeValue(string systemName, string name, out LUID luid);

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern bool AdjustTokenPrivileges(IntPtr tokenHandle, bool disableAll, ref TOKEN_PRIVILEGES newState, int bufferLength, IntPtr previousState, IntPtr returnLength);

        [DllImport("kernel32.dll")]
        private static extern IntPtr GetCurrentProcess();

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);

        [StructLayout(LayoutKind.Sequential)]
        private struct LUID { public uint LowPart; public int HighPart; }

        [StructLayout(LayoutKind.Sequential, Pack = 4)]
        private struct TOKEN_PRIVILEGES { public uint PrivilegeCount; public LUID Luid; public uint Attributes; }

        private const uint TOKEN_ADJUST_PRIVILEGES = 0x0020;
        private const uint TOKEN_QUERY = 0x0008;
        private const uint SE_PRIVILEGE_ENABLED = 0x00000002;
        private const int SystemMemoryListInformation = 80;

        // Commandes SYSTEM_MEMORY_LIST_COMMAND (API non documentee, utilisee par RAMMap)
        public const int ViderWorkingSets = 2;
        public const int PurgerListeAttente = 4;
        public const int PurgerListeAttenteBassePriorite = 5;

        public static bool ActiverPrivilege(string nom)
        {
            IntPtr jeton;
            if (!OpenProcessToken(GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, out jeton)) { return false; }
            try
            {
                LUID luid;
                if (!LookupPrivilegeValue(null, nom, out luid)) { return false; }
                TOKEN_PRIVILEGES tp = new TOKEN_PRIVILEGES();
                tp.PrivilegeCount = 1;
                tp.Luid = luid;
                tp.Attributes = SE_PRIVILEGE_ENABLED;
                if (!AdjustTokenPrivileges(jeton, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero)) { return false; }
                return Marshal.GetLastWin32Error() == 0;
            }
            finally
            {
                CloseHandle(jeton);
            }
        }

        // Retourne le code NTSTATUS : 0 = succes, 0xC0000061 = privilege absent.
        public static uint Executer(int commande)
        {
            ActiverPrivilege("SeProfileSingleProcessPrivilege");
            ActiverPrivilege("SeIncreaseQuotaPrivilege");
            int cmd = commande;
            return NtSetSystemInformation(SystemMemoryListInformation, ref cmd, Marshal.SizeOf(typeof(int)));
        }
    }

    public static class Affichage
    {
        [DllImport("kernel32.dll")]
        private static extern IntPtr GetConsoleWindow();

        [DllImport("user32.dll")]
        private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

        // Masque la fenetre console une fois l'interface prete
        public static void MasquerConsole()
        {
            IntPtr h = GetConsoleWindow();
            if (h != IntPtr.Zero) { ShowWindow(h, 0); }
        }
    }
}
'@
if (-not ('OptimiseurPC.Item' -as [type])) {
    Add-Type -TypeDefinition $CodeCSharp -Language CSharp -IgnoreWarnings
}

#@@CSHARP@@

# =============================================================================
# 2. Variables globales
# =============================================================================
$script:AppVersion = '1.5'
$script:DossierDonnees = Join-Path $env:ProgramData 'OptimiseurPC'
if (-not (Test-Path -LiteralPath $script:DossierDonnees)) {
    New-Item -ItemType Directory -Path $script:DossierDonnees -Force | Out-Null
}
$script:FichierJournal = Join-Path $script:DossierDonnees ('journal_{0:yyyy-MM}.log' -f (Get-Date))
$script:FichierSauvegardeServices = Join-Path $script:DossierDonnees 'sauvegarde_services.json'
$script:CleConfidentialite = 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy'
$script:Tache = $null
$script:JeuxDetectes = @()

# Compte de la session ouverte (propriétaire de l'Explorateur) : peut différer du compte administrateur
function Get-SidSessionInteractive {
    try {
        $session = (Get-Process -Id $PID).SessionId
        $explorateur = Get-CimInstance -ClassName Win32_Process -Filter ("Name='explorer.exe' AND SessionId={0}" -f $session) -ErrorAction Stop | Select-Object -First 1
        if ($explorateur) { return [string](Invoke-CimMethod -InputObject $explorateur -MethodName GetOwnerSid -ErrorAction Stop).Sid }
    } catch { }
    return $null
}

# PC géré par une entreprise : membre d'un domaine ou inscrit à une gestion MDM (Intune...)
function Test-PcGere {
    try { if ((Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).PartOfDomain) { return $true } } catch { }
    try {
        foreach ($k in @(Get-ChildItem -Path 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction Stop)) {
            $fournisseur = (Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue).ProviderID
            if ($fournisseur) { return $true }
        }
    } catch { }
    return $false
}

$script:CompteAdmin = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$sidSession = Get-SidSessionInteractive
$script:AutreCompte = [bool]($sidSession -and ($sidSession -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value))
$script:PcGere = Test-PcGere
# Éléments propres au profil utilisateur, à ne pas traiter par défaut si l'administrateur est un autre compte
$script:ClesProfil = @('TempUtilisateur', 'Miniatures', 'Navigateurs', 'Corbeille', 'CrashDumps', 'ShadersDirectX', 'ShadersAmd', 'CacheSteamWeb', 'CacheEpic')

# ----- Profil console ROG Xbox Ally -----
function Get-InfoAppareil {
    $info = @{ Modele = ''; Fabricant = ''; Famille = ''; EstConsole = $false }
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $info.Modele = [string]$cs.Model
        $info.Fabricant = [string]$cs.Manufacturer
        $info.Famille = [string]$cs.SystemFamily
    } catch { }
    # RC73XA = ROG Xbox Ally X, RC73YA = ROG Xbox Ally (FAQ ASUS) ; 'ROG Ally' couvre aussi les ROG Ally / Ally X
    $info.EstConsole = (($info.Modele + ' ' + $info.Famille) -match '(?i)RC73|Xbox Ally|ROG Ally')
    return $info
}
$script:Appareil = Get-InfoAppareil
$script:ModeConsole = [bool]$script:Appareil.EstConsole
$script:FichierSauvegardeReglages = Join-Path $script:DossierDonnees 'sauvegarde_reglages.json'
$script:FichierSauvegardeSecurite = Join-Path $script:DossierDonnees 'sauvegarde_securite.json'
# Session de jeu : programmes à ne jamais fermer, et programmes fermés par la dernière préparation
$script:FichierSessionConserves = Join-Path $script:DossierDonnees 'session_programmes_conserves.json'
$script:FichierSessionFermes = Join-Path $script:DossierDonnees 'session_programmes_fermes.json'
$script:SessionAvant = $null
# Programmes au démarrage désactivés par l'Optimiseur (pour « Tout rétablir »)
$script:FichierSauvegardeDemarrage = Join-Path $script:DossierDonnees 'sauvegarde_demarrage.json'
# Composants jamais proposés à l'arrêt ni à la suppression : Xbox et Game Bar (qui héberge le Command Center
# d'Armoury Crate sur la ROG Xbox Ally), ASUS / Armoury Crate, AMD, audio, anti-triche, antivirus Microsoft
$script:MotifCheminsProteges = '(?i)\\ASUS\\|ASUSTeK|Armoury ?Crate|B9ECED6F|\\EdgeWebView\\|GameAssist|\\AMD\\|Radeon|Xbox|GamingServices|GameInput|Dolby|Realtek|EasyAntiCheat|BattlEye|Riot Vanguard|Windows Defender'
# Lanceurs de jeux de l'utilisateur : protégés contre la suppression, jamais fermés par « Préparer une session de jeu »
$script:MotifLanceurs = '(?i)\\Steam(Library)?\\|\\steamapps\\|Epic Games|Electronic Arts|EA Games|\\EA Desktop|EA app|Ubisoft|Battle\.net|Blizzard'
# Paquets jamais proposés à la suppression en profil console (liste blanche étendue en version 1.3) : Xbox, Game Bar,
# Gaming Services, fournisseur d'identité Xbox, Store et installateur, Sécurité Windows, bibliothèques partagées,
# Edge et WebView2, extensions de codecs, ASUS / Armoury Crate / MyASUS, AMD, Dolby, Realtek, MediaTek
$script:MotifAppsProtegees = '(?i)Xbox|Gaming|B9ECED6F|ASUS|ArmouryCrate|AdvancedMicroDevices|AMD|Realtek|Dolby|MediaTek|WindowsStore|StorePurchaseApp|DesktopAppInstaller|VCLibs|UI\.Xaml|NET\.Native|WindowsAppRuntime|SecHealthUI|MicrosoftEdge|WebView|HEVC|HEIF|VP9|AV1Video|WebpImage|WebMedia|RawImage|MPEG2'
# Services jamais désactivés en profil console : Xbox et Game Pass, Store et licences, compte Microsoft, mises à jour,
# réseau sans fil, Bluetooth, audio, sécurité, gestion de la mémoire (liste étendue en version 1.3)
$script:ServicesProtegesConsole = @('XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'XboxGipSvc', 'GamingServices', 'GamingServicesNet',
    'InstallService', 'DoSvc', 'ClipSVC', 'AppXSvc', 'LicenseManager', 'wlidsvc', 'TokenBroker', 'BITS', 'wuauserv', 'UsoSvc',
    'iphlpsvc', 'SysMain', 'WlanSvc', 'bthserv', 'Audiosrv', 'AudioEndpointBuilder', 'WinDefend', 'SecurityHealthService')

# Objet partagé entre l'interface et les tâches en arrière-plan
$Sync = [hashtable]::Synchronized(@{})
$Sync.File = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
$Sync.Resultat = $null

# ----- Points d'extension utilisés par les modules -----
# Bloc exécuté à la première ouverture d'un onglet principal (clé = x:Name de l'onglet)
$script:InitOnglets = @{}
$script:OngletsCharges = @{}
# Blocs légers exécutés une fois, à l'ouverture de la fenêtre
$script:InitDemarrage = New-Object System.Collections.ArrayList
# Blocs en attente : chacun est exécuté dès qu'aucune tâche de fond n'est en cours (voir Add-TacheEnAttente)
$script:TachesEnAttente = New-Object System.Collections.ArrayList
# Restaurations proposées par « Tout rétablir » : @{ Nom = '...'; Existe = { $true / $false }; Action = { ... } }
$script:Restaurations = New-Object System.Collections.ArrayList

#@@GLOBALES@@

# =============================================================================
# 3. Code commun : chargé dans l'interface ET dans chaque tâche en arrière-plan
# =============================================================================
$CodeCommun = @'
function Write-Log {
    param([string]$Message)
    $Sync.File.Enqueue($Message)
}

function Format-Taille {
    param([double]$Octets)
    if ($Octets -ge 1GB) { return ('{0:N2} Go' -f ($Octets / 1GB)) }
    if ($Octets -ge 1MB) { return ('{0:N1} Mo' -f ($Octets / 1MB)) }
    if ($Octets -ge 1KB) { return ('{0:N0} Ko' -f ($Octets / 1KB)) }
    return ('{0:N0} o' -f $Octets)
}

# Garde-fou : refuse de vider un dossier racine ou un dossier système entier
function Test-CheminSur {
    param([string]$Chemin)
    if ([string]::IsNullOrWhiteSpace($Chemin)) { return $false }
    try { $complet = [IO.Path]::GetFullPath($Chemin).TrimEnd('\') } catch { return $false }
    $racineDisque = [IO.Path]::GetPathRoot($complet)
    if ((-not $racineDisque) -or ($complet.Length -le $racineDisque.TrimEnd('\').Length)) { return $false }
    $interdits = @($env:SystemRoot, $env:SystemDrive, $env:USERPROFILE, $env:ProgramFiles, ${env:ProgramFiles(x86)},
                   $env:ProgramData, $env:LOCALAPPDATA, $env:APPDATA, $env:PUBLIC,
                   (Join-Path $env:SystemRoot 'System32'), (Join-Path $env:SystemDrive 'Users'))
    foreach ($i in $interdits) {
        if ($i -and ($complet -ieq $i.TrimEnd('\'))) { return $false }
    }
    return $true
}

function Remove-FichierSur {
    param([IO.FileInfo]$Fichier, [datetime]$Limite, [bool]$Simulation, [hashtable]$Acc)
    if (($Fichier.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return }
    $date = $Fichier.LastWriteTime
    if ($Fichier.CreationTime -gt $date) { $date = $Fichier.CreationTime }
    if ($date -gt $Limite) { return }
    $taille = $Fichier.Length
    if ($Simulation) { $Acc.Octets += $taille; $Acc.Fichiers++; return }
    try {
        if (($Fichier.Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) { $Fichier.Attributes = [IO.FileAttributes]::Normal }
        $Fichier.Delete()
        $Acc.Octets += $taille
        $Acc.Fichiers++
    } catch {
        $Acc.Ignores++
    }
}

# Parcours récursif qui ne suit jamais les liens symboliques / jonctions
function Clear-DossierRecursif {
    param([IO.DirectoryInfo]$Dossier, [datetime]$Limite, [bool]$Simulation, [hashtable]$Acc, [bool]$SupprimerDossier)
    # Date relevée avant suppression du contenu (supprimer des fichiers met à jour la date du dossier)
    $dateDossier = $Dossier.LastWriteTime
    if ($Dossier.CreationTime -gt $dateDossier) { $dateDossier = $Dossier.CreationTime }
    try { $elements = $Dossier.GetFileSystemInfos() } catch { $Acc.Ignores++; return }
    foreach ($e in $elements) {
        if (($e.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if ($e -is [IO.DirectoryInfo]) {
            Clear-DossierRecursif -Dossier $e -Limite $Limite -Simulation $Simulation -Acc $Acc -SupprimerDossier $true
        } else {
            Remove-FichierSur -Fichier $e -Limite $Limite -Simulation $Simulation -Acc $Acc
        }
    }
    if ($SupprimerDossier -and (-not $Simulation) -and ($dateDossier -le $Limite)) {
        try {
            if ($Dossier.GetFileSystemInfos().Length -eq 0) { $Dossier.Delete($false) }
        } catch { }
    }
}

function Invoke-NettoyageDossier {
    param([string]$Chemin, [int]$AgeHeures = 0, [string]$Filtre = '', [bool]$Simulation = $true)
    $acc = @{ Octets = [long]0; Fichiers = 0; Ignores = 0 }
    if ([string]::IsNullOrWhiteSpace($Chemin)) { return $acc }
    if (-not [IO.Directory]::Exists($Chemin)) { return $acc }
    if (-not (Test-CheminSur $Chemin)) { Write-Log ('Chemin ignoré par sécurité : ' + $Chemin); return $acc }
    $limite = [datetime]::MaxValue
    if ($AgeHeures -gt 0) { $limite = (Get-Date).AddHours(-$AgeHeures) }
    $racine = New-Object IO.DirectoryInfo $Chemin
    if (($racine.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { Write-Log ('Dossier ignoré (lien ou jonction) : ' + $Chemin); return $acc }
    if ($Filtre) {
        $fichiers = @()
        try { $fichiers = $racine.GetFiles($Filtre) } catch { $acc.Ignores++; return $acc }
        foreach ($f in $fichiers) { Remove-FichierSur -Fichier $f -Limite $limite -Simulation $Simulation -Acc $acc }
    } else {
        Clear-DossierRecursif -Dossier $racine -Limite $limite -Simulation $Simulation -Acc $acc -SupprimerDossier $false
    }
    return $acc
}

function Add-Acc {
    param([hashtable]$Acc, [hashtable]$R)
    $Acc.Octets += $R.Octets
    $Acc.Fichiers += $R.Fichiers
    $Acc.Ignores += $R.Ignores
}

function Get-CiblesNettoyage {
    $dossiersNav = New-Object System.Collections.Generic.List[string]
    $chromium = @(
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data'),
        (Join-Path $env:LOCALAPPDATA 'BraveSoftware\Brave-Browser\User Data')
    )
    foreach ($base in $chromium) {
        if (-not (Test-Path -LiteralPath $base)) { continue }
        foreach ($profil in @(Get-ChildItem -LiteralPath $base -Directory -ErrorAction SilentlyContinue)) {
            if ($profil.Name -eq 'Default' -or $profil.Name -like 'Profile *') {
                foreach ($sous in @('Cache\Cache_Data', 'Code Cache', 'GPUCache')) {
                    $dossiersNav.Add((Join-Path $profil.FullName $sous))
                }
            }
        }
    }
    $firefox = Join-Path $env:LOCALAPPDATA 'Mozilla\Firefox\Profiles'
    if (Test-Path -LiteralPath $firefox) {
        foreach ($profil in @(Get-ChildItem -LiteralPath $firefox -Directory -ErrorAction SilentlyContinue)) {
            $dossiersNav.Add((Join-Path $profil.FullName 'cache2'))
        }
    }

    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $corbeilles = @()
    foreach ($disque in @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction SilentlyContinue)) {
        $corbeilles += (Join-Path ($disque.DeviceID + '\') ('$Recycle.Bin\' + $sid))
    }
    $wer = Join-Path $env:ProgramData 'Microsoft\Windows\WER'

    # Caches de lanceurs (cibles à la demande)
    $dossiersSteam = New-Object System.Collections.Generic.List[string]
    $dossiersSteam.Add((Join-Path $env:LOCALAPPDATA 'Steam\htmlcache'))
    $steam = $null
    try { $steam = [string][Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Valve\Steam', 'SteamPath', $null) } catch { }
    if (-not $steam) { try { $steam = [string][Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam', 'InstallPath', $null) } catch { } }
    if ($steam) { $dossiersSteam.Add((Join-Path $steam.Replace('/', '\') 'appcache\httpcache')) }
    $dossiersEpic = @()
    $baseEpic = Join-Path $env:LOCALAPPDATA 'EpicGamesLauncher\Saved'
    if (Test-Path -LiteralPath $baseEpic) {
        $dossiersEpic = @(Get-ChildItem -LiteralPath $baseEpic -Directory -Filter 'webcache*' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }

    # Le dossier TEMP n'est retenu que s'il porte un nom de dossier temporaire (protection contre une variable mal réglée)
    $dossiersTemp = @()
    if ($env:TEMP) {
        $feuille = Split-Path -Path $env:TEMP.TrimEnd('\') -Leaf
        if ($feuille -match '^(?i)(te?mp|\d+)$') { $dossiersTemp = @($env:TEMP) }
    }

    return @(
        @{ Cle = 'TempUtilisateur'; Nom = 'Fichiers temporaires (utilisateur)'; AgeHeures = 168
           Description = 'Dossier %TEMP% de la session. Fichiers de plus de 7 jours uniquement.'
           Dossiers = $dossiersTemp },
        @{ Cle = 'TempWindows'; Nom = 'Fichiers temporaires (Windows)'; AgeHeures = 168
           Description = 'Dossier C:\Windows\Temp. Fichiers de plus de 7 jours uniquement.'
           Dossiers = @((Join-Path $env:SystemRoot 'Temp')) },
        @{ Cle = 'WindowsUpdate'; Nom = 'Cache Windows Update'; AgeHeures = 0; Special = 'WU'
           Description = 'Mises à jour déjà téléchargées, retéléchargées si nécessaire. Ignoré automatiquement si une mise à jour est en cours ou si un redémarrage est en attente.'
           Dossiers = @((Join-Path $env:SystemRoot 'SoftwareDistribution\Download')) },
        @{ Cle = 'Optimisation'; Nom = 'Optimisation de la distribution'; AgeHeures = 0; Special = 'DO'
           Description = 'Cache de partage des mises à jour entre PC (Delivery Optimization).'
           Dossiers = @((Join-Path $env:SystemRoot 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache')) },
        @{ Cle = 'Rapports'; Nom = 'Rapports d’’erreurs Windows'; AgeHeures = 0
           Description = 'Rapports de plantage archivés ou en attente d’’envoi.'
           Dossiers = @((Join-Path $wer 'ReportArchive'), (Join-Path $wer 'ReportQueue'), (Join-Path $wer 'Temp')) },
        @{ Cle = 'Miniatures'; Nom = 'Cache des miniatures'; AgeHeures = 0; Filtre = 'thumbcache_*.db'
           Description = 'Aperçus d’’images de l’’Explorateur, recréés automatiquement. Les fichiers en cours d’’utilisation sont conservés.'
           Dossiers = @((Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer')) },
        @{ Cle = 'Vidages'; Nom = 'Fichiers de vidage mémoire'; AgeHeures = 0
           Description = 'Fichiers créés lors des plantages (écran bleu). Utiles uniquement pour un diagnostic.'
           Dossiers = @((Join-Path $env:SystemRoot 'Minidump')); Fichiers = @((Join-Path $env:SystemRoot 'MEMORY.DMP')) },
        @{ Cle = 'Navigateurs'; Nom = 'Cache des navigateurs'; AgeHeures = 0
           Description = 'Edge, Chrome, Brave, Firefox : cache uniquement. Historique, cookies et mots de passe conservés. Fermer les navigateurs avant.'
           Dossiers = $dossiersNav.ToArray() },
        @{ Cle = 'Corbeille'; Nom = 'Corbeille'; AgeHeures = 0; Special = 'Corbeille'
           Description = 'Suppression définitive du contenu de la corbeille (tous les disques).'
           Dossiers = $corbeilles },
        # ----- À la demande (jamais cochés par défaut, jamais dans l'optimisation rapide) -----
        # Chemins relevés par la recherche du 26/11/2026, à confirmer par le relevé technique de la console.
        @{ Cle = 'CrashDumps'; Nom = 'Vidages de plantage des applications'; AgeHeures = 0; ALaDemande = $true
           Description = 'Dossier %LOCALAPPDATA%\CrashDumps : fichiers créés quand un programme ou un jeu plante. Utiles seulement pour un diagnostic.'
           Dossiers = @((Join-Path $env:LOCALAPPDATA 'CrashDumps')) },
        @{ Cle = 'ShadersDirectX'; Nom = 'Cache de shaders DirectX'; AgeHeures = 0; ALaDemande = $true
           Description = 'À la demande seulement, par exemple en cas d’’artefacts ou de plantages après une mise à jour du pilote graphique. Les jeux recompilent ensuite leurs shaders : chargements plus longs et saccades au premier lancement. Fermer les jeux avant.'
           Dossiers = @((Join-Path $env:LOCALAPPDATA 'D3DSCache')) },
        @{ Cle = 'ShadersAmd'; Nom = 'Caches de shaders AMD'; AgeHeures = 0; ALaDemande = $true
           Description = 'Dossiers DxCache, DxcCache, Dx9Cache, VkCache, GLCache et OglCache d’’AMD. Même effet et même usage que le cache DirectX ; AMD Software propose aussi sa propre réinitialisation du cache, à préférer. Fermer les jeux avant.'
           Dossiers = @('DxCache', 'DxcCache', 'Dx9Cache', 'VkCache', 'GLCache', 'OglCache' | ForEach-Object { Join-Path $env:LOCALAPPDATA ('AMD\' + $_) }) },
        @{ Cle = 'CacheSteamWeb'; Nom = 'Caches web de Steam'; AgeHeures = 0; ALaDemande = $true; Processus = @('steam', 'steamwebhelper')
           Description = 'Pages et images mises en cache par Steam (htmlcache, appcache\httpcache), reconstruites au lancement. Ne touche ni aux jeux ni à leurs shaders. Steam doit être fermé : sinon l’’élément est ignoré.'
           Dossiers = $dossiersSteam },
        @{ Cle = 'CacheEpic'; Nom = 'Cache web d’’Epic Games'; AgeHeures = 0; ALaDemande = $true; Processus = @('EpicGamesLauncher', 'EpicWebHelper')
           Description = 'Dossiers webcache du lanceur Epic Games, reconstruits au lancement ; une reconnexion peut être demandée. Le lanceur doit être fermé : sinon l’’élément est ignoré.'
           Dossiers = $dossiersEpic },
        @{ Cle = 'JournauxCbs'; Nom = 'Anciens journaux de maintenance Windows'; AgeHeures = 168; ALaDemande = $true; Filtre = 'CbsPersist_*'
           Description = 'Archives CbsPersist_* du dossier C:\Windows\Logs\CBS, de plus de 7 jours. Le journal en cours (CBS.log), utile à SFC et DISM, est conservé.'
           Dossiers = @((Join-Path $env:SystemRoot 'Logs\CBS')) },
        @{ Cle = 'InstallAmd'; Nom = 'Fichiers d’’installation du pilote AMD'; AgeHeures = 0; ALaDemande = $true
           Description = 'Dossier C:\AMD, où l’’installateur du pilote graphique extrait ses fichiers. À vider seulement une fois le pilote installé et la console redémarrée.'
           Dossiers = @((Join-Path ($env:SystemDrive + '\') 'AMD')) }
    )
}

function Test-MiseAJourEnCours {
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { return $true }
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { return $true }
    $ti = Get-Service -Name 'TrustedInstaller' -ErrorAction SilentlyContinue
    if ($ti -and $ti.Status -eq 'Running') { return $true }
    return $false
}

function Measure-Cible {
    param([hashtable]$Cible)
    $total = [long]0
    foreach ($d in $Cible.Dossiers) {
        $total += (Invoke-NettoyageDossier -Chemin $d -AgeHeures $Cible.AgeHeures -Filtre $Cible.Filtre -Simulation $true).Octets
    }
    foreach ($f in $Cible.Fichiers) {
        if ($f -and [IO.File]::Exists($f)) { $total += (New-Object IO.FileInfo $f).Length }
    }
    return $total
}

function Invoke-Nettoyage {
    param([string[]]$Cles, [bool]$Simulation)
    $resultats = @{}
    $totalGeneral = [long]0
    foreach ($c in (Get-CiblesNettoyage)) {
        if ($Cles -notcontains $c.Cle) { continue }
        $acc = @{ Octets = [long]0; Fichiers = 0; Ignores = 0 }
        $servicesArretes = @()
        try {
            if ($Simulation) {
                $acc.Octets = Measure-Cible $c
            }
            elseif ($c.Special -eq 'Corbeille') {
                $avant = Measure-Cible $c
                Clear-RecycleBin -Force -ErrorAction SilentlyContinue
                $acc.Octets = [math]::Max([long]0, $avant - (Measure-Cible $c))
            }
            else {
                $dejaTraite = $false
                if ($c.Processus) {
                    $ouverts = @(Get-Process -Name $c.Processus -ErrorAction SilentlyContinue)
                    if ($ouverts.Count -gt 0) {
                        Write-Log ('{0} ignoré : fermez d’’abord {1}.' -f $c.Nom, (($ouverts | ForEach-Object { $_.ProcessName } | Sort-Object -Unique) -join ', '))
                        $dejaTraite = $true
                    }
                }
                if ($c.Special -eq 'WU' -and (Test-MiseAJourEnCours)) {
                    Write-Log 'Cache Windows Update ignoré : une mise à jour est en cours ou un redémarrage est en attente. Redémarrez le PC puis relancez le nettoyage.'
                    $dejaTraite = $true
                }
                if ($c.Special -eq 'DO' -and (Get-Command -Name 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue)) {
                    # Commande Windows prévue à cet effet ; pas de suppression directe si elle échoue
                    $dejaTraite = $true
                    $avant = Measure-Cible $c
                    try {
                        Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null
                        $acc.Octets = [math]::Max([long]0, $avant - (Measure-Cible $c))
                    } catch {
                        Write-Log ('Optimisation de la distribution : échec de la commande Windows ({0}).' -f $_.Exception.Message)
                    }
                }
                if (-not $dejaTraite) {
                    if ($c.Special -eq 'WU') {
                        foreach ($nomSvc in @('wuauserv', 'bits')) {
                            $svc = Get-Service -Name $nomSvc -ErrorAction SilentlyContinue
                            if ($svc -and $svc.Status -eq 'Running') {
                                Stop-Service -Name $nomSvc -Force -ErrorAction Stop
                                $servicesArretes += $nomSvc
                            }
                        }
                    }
                    foreach ($d in $c.Dossiers) {
                        Add-Acc -Acc $acc -R (Invoke-NettoyageDossier -Chemin $d -AgeHeures $c.AgeHeures -Filtre $c.Filtre -Simulation $false)
                    }
                    foreach ($f in $c.Fichiers) {
                        if ($f -and [IO.File]::Exists($f)) {
                            try {
                                $fi = New-Object IO.FileInfo $f
                                $t = $fi.Length
                                $fi.Delete()
                                $acc.Octets += $t
                                $acc.Fichiers++
                            } catch { $acc.Ignores++ }
                        }
                    }
                }
            }
        } catch {
            Write-Log ('{0} : erreur - {1}' -f $c.Nom, $_.Exception.Message)
        } finally {
            foreach ($nomSvc in $servicesArretes) {
                try { Start-Service -Name $nomSvc -ErrorAction Stop }
                catch { Write-Log ('Service {0} non redémarré : {1}' -f $nomSvc, $_.Exception.Message) }
            }
        }
        $resultats[$c.Cle] = $acc.Octets
        $totalGeneral += $acc.Octets
        if ($Simulation) {
            Write-Log ('Analyse - {0} : {1}' -f $c.Nom, (Format-Taille $acc.Octets))
        } else {
            $msg = '{0} : {1} libérés' -f $c.Nom, (Format-Taille $acc.Octets)
            if ($acc.Ignores -gt 0) { $msg += (' ({0} élément(s) en cours d’’utilisation conservé(s))' -f $acc.Ignores) }
            Write-Log $msg
        }
    }
    $resultats['__TOTAL__'] = $totalGeneral
    return $resultats
}

function Get-InfoMemoire {
    $info = @{ TotalMo = [double]0; DisponibleMo = [double]0; EnAttenteMo = $null; ModifieeMo = $null; LibreMo = $null; UtiliseeMo = [double]0
               EngageeMo = $null; LimiteEngagementMo = $null; LecturesPages = $null }
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $info.TotalMo = [double]$os.TotalVisibleMemorySize / 1024
        $info.DisponibleMo = [double]$os.FreePhysicalMemory / 1024
    } catch { }
    try {
        $p = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop
        $info.DisponibleMo = [double]$p.AvailableMBytes
        $info.EnAttenteMo = ([double]$p.StandbyCacheCoreBytes + [double]$p.StandbyCacheNormalPriorityBytes + [double]$p.StandbyCacheReserveBytes) / 1MB
        $info.ModifieeMo = [double]$p.ModifiedPageListBytes / 1MB
        $info.LibreMo = [double]$p.FreeAndZeroPageListBytes / 1MB
        # Charge de validation (mémoire engagée contre limite = mémoire physique + fichier d'échange) et lectures de pages
        try {
            $info.EngageeMo = [double]$p.CommittedBytes / 1MB
            $info.LimiteEngagementMo = [double]$p.CommitLimit / 1MB
            $info.LecturesPages = [double]$p.PageReadsPersec
        } catch { }
    } catch { }
    $info.UtiliseeMo = [math]::Max([double]0, $info.TotalMo - $info.DisponibleMo)
    return $info
}

function Get-TexteStatutNt {
    param([uint32]$Statut)
    $hex = '{0:X8}' -f $Statut
    if ($hex -eq '00000000') { return 'réussi' }
    if ($hex -eq 'C0000061') { return 'refusé (privilège manquant)' }
    return ('échec (code 0x{0})' -f $hex)
}

# Vidage du cache de fichiers en mémoire (liste d'attente). Outil de diagnostic uniquement : ce cache fait
# déjà partie de la mémoire disponible, et aucun gain n'est démontré pour les jeux (recherche du 26/11/2026).
# $Complet = $false : pages de basse priorité seulement (commande 5) ; $true : toute la liste d'attente (commande 4).
function Invoke-LiberationMemoire {
    param([bool]$Complet = $false)
    $avant = Get-InfoMemoire
    if ($Complet) {
        $st = [OptimiseurPC.Memoire]::Executer([OptimiseurPC.Memoire]::PurgerListeAttente)
        Write-Log ('Vidage complet du cache mémoire : ' + (Get-TexteStatutNt $st))
    } else {
        $st = [OptimiseurPC.Memoire]::Executer([OptimiseurPC.Memoire]::PurgerListeAttenteBassePriorite)
        Write-Log ('Vidage du cache mémoire de basse priorité : ' + (Get-TexteStatutNt $st))
    }
    Start-Sleep -Milliseconds 1000
    $apres = Get-InfoMemoire
    Write-Log ('Mémoire disponible (cache compris) : {0} -> {1}' -f (Format-Taille ($avant.DisponibleMo * 1MB)), (Format-Taille ($apres.DisponibleMo * 1MB)))
    if (($null -ne $avant.EnAttenteMo) -and ($null -ne $apres.EnAttenteMo)) {
        Write-Log ('Cache en attente : {0} -> {1}' -f (Format-Taille ($avant.EnAttenteMo * 1MB)), (Format-Taille ($apres.EnAttenteMo * 1MB)))
    }
    if (($null -ne $avant.LibreMo) -and ($null -ne $apres.LibreMo)) {
        Write-Log ('Mémoire libre hors cache : {0} -> {1}' -f (Format-Taille ($avant.LibreMo * 1MB)), (Format-Taille ($apres.LibreMo * 1MB)))
    }
    Write-Log 'Rappel : Windows reconstitue ce cache en relisant les fichiers sur le SSD ; un jeu lancé juste après peut charger plus lentement.'
}

# Photographie rapide de l'état du système, pour le bilan avant / après d'une préparation de session
function Get-EtatSession {
    $m = Get-InfoMemoire
    $etat = @{ DisponibleMo = [double]$m.DisponibleMo; Processus = 0; ChargeCpu = $null }
    try { $etat.Processus = @(Get-Process -ErrorAction Stop).Count } catch { }
    try {
        $c = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
        if ($c) { $etat.ChargeCpu = [double]$c.PercentProcessorTime }
    } catch { }
    return $etat
}

function Get-DernierPointRestauration {
    try {
        $p = @(Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object -Property SequenceNumber)
        if ($p.Count -gt 0) { return [long]$p[$p.Count - 1].SequenceNumber }
    } catch { }
    return [long]-1
}

function New-PointRestauration {
    $cle = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $nomValeur = 'SystemRestorePointCreationFrequency'
    $ancienne = $null
    $reussi = $false
    try { $ancienne = (Get-ItemProperty -Path $cle -Name $nomValeur -ErrorAction Stop).$nomValeur } catch { }
    $dernierAvant = Get-DernierPointRestauration
    try {
        # Windows limite par défaut à un point de restauration par 24 h : levée temporaire de la limite
        New-ItemProperty -Path $cle -Name $nomValeur -PropertyType DWord -Value 0 -Force -ErrorAction Stop | Out-Null
        Write-Log 'Création du point de restauration (cela peut prendre une minute)...'
        Checkpoint-Computer -Description ('Optimiseur PC {0:yyyy-MM-dd HH:mm}' -f (Get-Date)) -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction SilentlyContinue
        if ((Get-DernierPointRestauration) -gt $dernierAvant) {
            $reussi = $true
            Write-Log 'Point de restauration créé.'
        } else {
            Write-Log 'Point de restauration non confirmé. Vérifiez que la protection du système est activée sur le disque système (onglet Maintenance).'
        }
    } catch {
        Write-Log ('Point de restauration non créé : {0}' -f $_.Exception.Message)
        Write-Log 'Vérifiez que la protection du système est activée sur le disque système (onglet Maintenance).'
    } finally {
        if ($null -eq $ancienne) { Remove-ItemProperty -Path $cle -Name $nomValeur -ErrorAction SilentlyContinue }
        else { Set-ItemProperty -Path $cle -Name $nomValeur -Value $ancienne -ErrorAction SilentlyContinue }
    }
    return $reussi
}

function Clear-CacheDns {
    try {
        Clear-DnsClientCache -ErrorAction Stop
        Write-Log 'Cache DNS vidé.'
    } catch {
        & ipconfig.exe /flushdns | Out-Null
        Write-Log 'Cache DNS vidé (ipconfig).'
    }
}

function Invoke-OptimisationDisques {
    $volumes = @(Get-Volume -ErrorAction SilentlyContinue | Where-Object {
        $_.DriveLetter -and ($_.DriveType -eq 'Fixed' -or $_.DriveType -eq 3) -and ($_.FileSystem -eq 'NTFS' -or $_.FileSystem -eq 'ReFS')
    })
    if ($volumes.Count -eq 0) { Write-Log 'Aucun volume fixe à optimiser.'; return }
    foreach ($v in $volumes) {
        $lettre = [string]$v.DriveLetter
        $bus = $null
        try { $bus = [string](Get-Partition -DriveLetter $v.DriveLetter -ErrorAction Stop | Get-Disk -ErrorAction Stop | Select-Object -First 1).BusType } catch { }
        if ($bus -eq 'USB' -or $bus -eq '7') { Write-Log ('Disque {0}: disque externe (USB), ignoré.' -f $lettre); continue }
        Write-Log ('Disque {0}: optimisation selon son type (TRIM pour un SSD, défragmentation pour un disque dur)...' -f $lettre)
        try {
            Optimize-Volume -DriveLetter $v.DriveLetter -Verbose -ErrorAction Stop 4>&1 | ForEach-Object {
                if ($_ -is [System.Management.Automation.VerboseRecord]) { Write-Log ('  ' + $_.Message) }
            }
            Write-Log ('Disque {0}: terminé.' -f $lettre)
        } catch {
            Write-Log ('Disque {0}: {1}' -f $lettre, $_.Exception.Message)
        }
    }
}

function Get-ConfigDemarrageService {
    param([string]$Nom)
    $cle = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\' + $Nom
    $start = [Microsoft.Win32.Registry]::GetValue($cle, 'Start', $null)
    $differe = [Microsoft.Win32.Registry]::GetValue($cle, 'DelayedAutostart', 0)
    if ($null -eq $differe) { $differe = 0 }
    if ($null -eq $start) { $start = -1 }
    return @{ Start = [int]$start; Delayed = [int]$differe }
}

function Read-SauvegardeServices {
    param([string]$Fichier)
    $h = @{}
    if ($Fichier -and (Test-Path -LiteralPath $Fichier)) {
        try {
            $obj = (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($obj) {
                foreach ($p in $obj.PSObject.Properties) {
                    $h[$p.Name] = @{ Start = [int]$p.Value.Start; Delayed = [int]$p.Value.Delayed }
                }
            }
        } catch {
            Write-Log ('Sauvegarde des services illisible : {0}' -f $_.Exception.Message)
        }
    }
    return $h
}

function Save-SauvegardeServices {
    param([hashtable]$Sauvegarde, [string]$Fichier)
    ($Sauvegarde | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $Fichier -Encoding UTF8
}

function Disable-ServicesOptionnels {
    param([string[]]$Noms, [string]$Fichier)
    $sauvegarde = Read-SauvegardeServices -Fichier $Fichier
    $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
    foreach ($nom in $Noms) {
        try {
            if (-not $sauvegarde.ContainsKey($nom)) {
                $conf = Get-ConfigDemarrageService -Nom $nom
                if ($conf.Start -lt 0) { Write-Log ('Service {0} introuvable.' -f $nom); continue }
                $sauvegarde[$nom] = $conf
                Save-SauvegardeServices -Sauvegarde $sauvegarde -Fichier $Fichier
            }
            $svc = Get-Service -Name $nom -ErrorAction Stop
            if ($svc.Status -ne 'Stopped') { Stop-Service -Name $nom -Force -ErrorAction SilentlyContinue }
            $sortie = & $sc config $nom start= disabled 2>&1
            if ($LASTEXITCODE -eq 0) { Write-Log ('Service désactivé : {0} ({1})' -f $svc.DisplayName, $nom) }
            else { Write-Log ('Service {0} : échec de la désactivation ({1})' -f $nom, (($sortie | Out-String).Trim())) }
        } catch {
            Write-Log ('Service {0} : {1}' -f $nom, $_.Exception.Message)
        }
    }
}

function Restore-ServicesOptionnels {
    param([string[]]$Noms, [string]$Fichier)
    $sauvegarde = Read-SauvegardeServices -Fichier $Fichier
    $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
    foreach ($nom in $Noms) {
        if (-not $sauvegarde.ContainsKey($nom)) { Write-Log ('Service {0} : aucune sauvegarde, rien à restaurer.' -f $nom); continue }
        $conf = $sauvegarde[$nom]
        $mode = $null
        switch ($conf.Start) {
            2 { if ($conf.Delayed -eq 1) { $mode = 'delayed-auto' } else { $mode = 'auto' } }
            3 { $mode = 'demand' }
            4 { $mode = 'disabled' }
        }
        if (-not $mode) { Write-Log ('Service {0} : configuration sauvegardée non reconnue.' -f $nom); continue }
        $sortie = & $sc config $nom start= $mode 2>&1
        if ($LASTEXITCODE -eq 0) {
            if ($mode -eq 'auto' -or $mode -eq 'delayed-auto') { Start-Service -Name $nom -ErrorAction SilentlyContinue }
            $sauvegarde.Remove($nom)
            Save-SauvegardeServices -Sauvegarde $sauvegarde -Fichier $Fichier
            Write-Log ('Service restauré : {0} (démarrage : {1})' -f $nom, $mode)
        } else {
            Write-Log ('Service {0} : échec de la restauration ({1})' -f $nom, (($sortie | Out-String).Trim()))
        }
    }
}

function Remove-AppsPreinstallees {
    param([string[]]$Paquets, [string]$MotifProtege = '')
    foreach ($p in $Paquets) {
        # Double sécurité : un composant protégé n'est jamais supprimé, même s'il a été coché
        if ($MotifProtege -and ($p -match $MotifProtege)) { Write-Log ('Composant protégé, non supprimé : ' + $p); continue }
        try {
            Remove-AppxPackage -Package $p -ErrorAction Stop
            Write-Log ('Application supprimée : ' + $p)
        } catch {
            Write-Log ('Échec de la suppression de {0} : {1}' -f $p, $_.Exception.Message)
        }
    }
}

# Désinstallation de logiciels classiques : lance le désinstalleur de l'éditeur (fenêtre visible), un par un
function Invoke-DesinstallationLogiciels {
    param([object[]]$Logiciels)
    $cmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
    foreach ($l in $Logiciels) {
        $commande = [string]$l.Commande
        if (-not $commande) { Write-Log ('{0} : aucune commande de désinstallation.' -f $l.Nom); continue }
        # MsiExec /I ouvre la maintenance ; /X lance la désinstallation
        if ($commande -match '(?i)msiexec(\.exe)?\s+/I\s*(\{[0-9A-F\-]+\})') { $commande = 'MsiExec.exe /X' + $matches[2] }
        Write-Log ('Désinstallation de {0} : suivez la fenêtre du désinstalleur...' -f $l.Nom)
        try {
            $p = Start-Process -FilePath $cmd -ArgumentList ('/s /c "' + $commande + '"') -PassThru -ErrorAction Stop
            $p.WaitForExit()
            Write-Log ('{0} : désinstalleur terminé (code {1}).' -f $l.Nom, $p.ExitCode)
        } catch {
            Write-Log ('{0} : échec du lancement du désinstalleur ({1}).' -f $l.Nom, $_.Exception.Message)
        }
    }
}

# État d'« Intégrité de la mémoire » (HVCI) et de « Plateforme de machine virtuelle » (VMP)
function Get-EtatSecuriteJeu {
    $etat = @{ HvciConfig = 'non configurée'; HvciActive = $null; HvciVerrouillee = $false; Vmp = 'inconnu'
               Vbs = $null; SecureBoot = $null; TpmPresent = $null; TpmPret = $null }
    $cle = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'
    $v = [Microsoft.Win32.Registry]::GetValue($cle, 'Enabled', $null)
    if ($null -ne $v) { if ([int]$v -eq 1) { $etat.HvciConfig = 'activée' } else { $etat.HvciConfig = 'désactivée' } }
    $verrou = [Microsoft.Win32.Registry]::GetValue($cle, 'Locked', $null)
    if (($null -ne $verrou) -and ([int]$verrou -eq 1)) { $etat.HvciVerrouillee = $true }
    try {
        $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        $etat.HvciActive = (@($dg.SecurityServicesRunning) -contains 2)
        # 0 = arrêtée, 1 = activée mais non démarrée, 2 = en cours d'exécution
        try { $etat.Vbs = [int]$dg.VirtualizationBasedSecurityStatus } catch { }
    } catch { }
    # Secure Boot et TPM : lus pour information, JAMAIS modifiés (exigés par plusieurs anti-triches)
    try { $etat.SecureBoot = [bool](Confirm-SecureBootUEFI -ErrorAction Stop) } catch { }
    try {
        $tpm = Get-Tpm -ErrorAction Stop
        $etat.TpmPresent = [bool]$tpm.TpmPresent
        $etat.TpmPret = [bool]$tpm.TpmReady
    } catch { }
    try { $etat.Vmp = [string](Get-WindowsOptionalFeature -Online -FeatureName 'VirtualMachinePlatform' -ErrorAction Stop).State } catch { }
    return $etat
}

function Set-SecuriteJeu {
    param([bool]$Desactiver, [string]$Fichier)
    $cle = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'
    $avant = Get-EtatSecuriteJeu
    if ($Desactiver) {
        # Sauvegarde de l'état d'origine (une seule fois)
        if (-not (Test-Path -LiteralPath $Fichier)) {
            $origine = @{ HvciValeur = [Microsoft.Win32.Registry]::GetValue($cle, 'Enabled', $null); Vmp = $avant.Vmp }
            ($origine | ConvertTo-Json) | Set-Content -LiteralPath $Fichier -Encoding UTF8
        }
        if ($avant.HvciVerrouillee) {
            Write-Log 'Intégrité de la mémoire verrouillée (UEFI) : désactivation impossible depuis Windows.'
        } else {
            [Microsoft.Win32.Registry]::SetValue($cle, 'Enabled', 0, [Microsoft.Win32.RegistryValueKind]::DWord)
            Write-Log 'Intégrité de la mémoire : désactivée (effet après redémarrage).'
        }
        if ($avant.Vmp -eq 'Enabled') {
            Disable-WindowsOptionalFeature -Online -FeatureName 'VirtualMachinePlatform' -NoRestart -ErrorAction Stop | Out-Null
            Write-Log 'Plateforme de machine virtuelle : désactivée (effet après redémarrage).'
        } else {
            Write-Log ('Plateforme de machine virtuelle : déjà inactive (état : {0}).' -f $avant.Vmp)
        }
    } else {
        # Rétablit exactement l'état d'origine ; sans sauvegarde, ne force rien
        if (-not (Test-Path -LiteralPath $Fichier)) {
            Write-Log 'Aucune sauvegarde de l''état d''origine : rien n''est modifié. Réglez la protection dans Sécurité Windows > Sécurité de l''appareil > Isolation du noyau.'
            return
        }
        $o = $null
        try { $o = (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8) | ConvertFrom-Json } catch { }
        if (-not $o) {
            Write-Log 'Sauvegarde illisible : rien n''est modifié. Réglez la protection dans Sécurité Windows > Sécurité de l''appareil > Isolation du noyau.'
            return
        }
        if (-not $avant.HvciVerrouillee) {
            if ($null -eq $o.HvciValeur) {
                $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity', $true)
                if ($k) { try { $k.DeleteValue('Enabled', $false) } finally { $k.Close() } }
                Write-Log 'Intégrité de la mémoire : réglage rendu à Windows (valeur d''origine absente).'
            } else {
                [Microsoft.Win32.Registry]::SetValue($cle, 'Enabled', [int]$o.HvciValeur, [Microsoft.Win32.RegistryValueKind]::DWord)
                Write-Log ('Intégrité de la mémoire : valeur d''origine rétablie ({0}).' -f [int]$o.HvciValeur)
            }
        }
        if (([string]$o.Vmp -eq 'Enabled') -and ($avant.Vmp -ne 'Enabled')) {
            Enable-WindowsOptionalFeature -Online -FeatureName 'VirtualMachinePlatform' -NoRestart -All -ErrorAction Stop | Out-Null
            Write-Log 'Plateforme de machine virtuelle : réactivée.'
        }
        Remove-Item -LiteralPath $Fichier -ErrorAction SilentlyContinue
    }
    Write-Log 'Redémarrez la console pour appliquer le changement.'
}

#@@CODECOMMUN@@
'@

# Charge le code commun dans la session de l'interface
. ([scriptblock]::Create($CodeCommun))

# =============================================================================
# 4. Données de référence
# =============================================================================
# Services facultatifs proposés (les autres services Windows ne sont jamais modifiés)
$script:ServicesOptionnels = @(
    @{ Nom = 'DiagTrack';      Avis = 'Télémétrie. Déconseillé sur un PC géré par l’’entreprise (requis par Intune Endpoint analytics, recommandé pour Defender) ; sinon sans impact sur l’’usage courant' },
    @{ Nom = 'MapsBroker';     Avis = 'Sans impact si l’’application Cartes n’’est pas utilisée' },
    @{ Nom = 'RetailDemo';     Avis = 'Sans impact (mode démonstration en magasin)' },
    @{ Nom = 'Fax';            Avis = 'Sans impact si aucun fax n’’est utilisé' },
    @{ Nom = 'XblAuthManager'; Avis = 'Sans impact hors jeux Xbox' },
    @{ Nom = 'XblGameSave';    Avis = 'Sans impact hors jeux Xbox' },
    @{ Nom = 'XboxNetApiSvc';  Avis = 'Sans impact hors jeux Xbox' },
    @{ Nom = 'XboxGipSvc';     Avis = 'Selon usage : manettes et accessoires Xbox' },
    @{ Nom = 'WSearch';        Avis = 'Déconseillé : recherche Outlook, menu Démarrer et Paramètres plus lente' }
)
# Retirés en version 1.3 : WerSvc et lfsvc ne démarrent qu'à la demande (aucun gain à les désactiver), et Microsoft
# déconseille de désactiver WerSvc. Un service désactivé par une version précédente reste restaurable dans la liste.

# Profil console : les services Xbox sont protégés (Game Pass, sauvegardes, manettes) et ne figurent pas ici
$script:ServicesConsole = @(
    @{ Nom = 'DiagTrack';  Avis = 'Télémétrie : sans impact sur le jeu' },
    @{ Nom = 'MapsBroker'; Avis = 'Sans impact sur le jeu' },
    @{ Nom = 'RetailDemo'; Avis = 'Sans impact (mode démonstration en magasin)' },
    @{ Nom = 'Fax';        Avis = 'Sans impact' },
    @{ Nom = 'Spooler';    Avis = 'Impression : sans impact si aucune imprimante n’’est utilisée' },
    @{ Nom = 'WSearch';    Avis = 'Déconseillé : la recherche du menu Démarrer et des Paramètres en dépend ; aucun gain mesuré en jeu' }
)

# Profil console : applications ajoutées à la liste (selon vos choix : seul Edge est conservé parmi les applications Microsoft)
$script:AppsConsole = [ordered]@{
    'Microsoft.Copilot'                      = @('Copilot', 'Non conservée (votre choix)', $true)
    'Microsoft.OutlookForWindows'            = @('Outlook (nouveau)', 'Non conservée (votre choix)', $true)
    'MSTeams'                                = @('Teams (nouveau)', 'Non conservée (votre choix)', $true)
    'MicrosoftTeams'                         = @('Teams (version personnelle)', 'Non conservée (votre choix)', $true)
    'microsoft.windowscommunicationsapps'    = @('Courrier et Calendrier', 'Abandonnée par Microsoft : réinstallation probablement impossible', $true)
    'MicrosoftWindows.Client.WebExperience'  = @('Widgets (Windows Web Experience Pack)', 'Supprime le panneau Widgets ; réinstallable depuis le Store', $true)
    'Microsoft.MicrosoftOfficeHub'           = @('Microsoft 365 Copilot (lanceur Office)', 'Non conservée (votre choix : seul Edge est gardé)', $true)
    'Microsoft.Todos'                        = @('Microsoft To Do', 'Non conservée (votre choix : seul Edge est gardé)', $true)
    'Clipchamp.Clipchamp'                    = @('Clipchamp (montage vidéo)', 'Non conservée (votre choix : seul Edge est gardé)', $true)
    'Microsoft.YourPhone'                    = @('Mobile connecté', 'Non conservée (votre choix : seul Edge est gardé)', $true)
    'Microsoft.PowerAutomateDesktop'         = @('Power Automate', 'Non conservée (votre choix : seul Edge est gardé)', $true)
    'Microsoft.WindowsSoundRecorder'         = @('Magnétophone', 'Selon usage', $false)
    'MicrosoftCorporationII.QuickAssist'     = @('Assistance rapide', 'Selon usage : aide à distance', $false)
    'Microsoft.WindowsCamera'                = @('Caméra', 'Selon usage', $false)
}

# Réglages du profil console : chaque valeur d'origine est sauvegardée avant modification et restaurable
$script:ReglagesConsole = @(
    @{ Id = 'EdgeArrierePlan'; Nom = 'Edge : ni démarrage anticipé ni arrière-plan'; Defaut = $true
       Description = 'Stratégies Microsoft StartupBoostEnabled et BackgroundModeEnabled à 0 : Edge fermé = aucun processus. Edge affiche ensuite « Géré par votre organisation ». Vérification : edge://policy.'
       Avis = 'Recommandé (Edge conservé)'
       Valeurs = @(
           @{ Cle = 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Edge'; Nom = 'StartupBoostEnabled'; Type = 'DWord'; Valeur = 0 },
           @{ Cle = 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Edge'; Nom = 'BackgroundModeEnabled'; Type = 'DWord'; Valeur = 0 }) },
    @{ Id = 'ChromeArrierePlan'; Nom = 'Chrome : pas d’’arrière-plan'; Defaut = $true
       Description = 'Stratégie Google BackgroundModeEnabled à 0. Sans effet si Chrome n’’est pas installé.'
       Avis = 'Recommandé'
       Valeurs = @(
           @{ Cle = 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Google\Chrome'; Nom = 'BackgroundModeEnabled'; Type = 'DWord'; Valeur = 0 }) },
    @{ Id = 'Widgets'; Nom = 'Widgets désactivés'; Defaut = $true
       Description = 'Stratégie Windows « Autoriser les widgets » (AllowNewsAndInterests) à 0.'
       Avis = 'Stratégie documentée pour Pro et Entreprise : sous Windows 11 Famille, effet non garanti ; la suppression de l’’application Widgets est aussi proposée'
       Valeurs = @(
           @{ Cle = 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Dsh'; Nom = 'AllowNewsAndInterests'; Type = 'DWord'; Valeur = 0 }) },
    @{ Id = 'Suggestions'; Nom = 'Pas d’’installation automatique d’’applications suggérées'; Defaut = $true
       Description = 'Empêche Windows d’’installer en silence des applications promues et d’’afficher des suggestions (valeurs non documentées par Microsoft).'
       Avis = 'Recommandé : évite le retour de logiciels inutiles'
       Valeurs = @(
           @{ Cle = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Nom = 'SilentInstalledAppsEnabled'; Type = 'DWord'; Valeur = 0 },
           @{ Cle = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Nom = 'SystemPaneSuggestionsEnabled'; Type = 'DWord'; Valeur = 0 },
           @{ Cle = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Nom = 'SubscribedContent-338388Enabled'; Type = 'DWord'; Valeur = 0 }) },
    @{ Id = 'CaptureArrierePlan'; Nom = 'Pas d’’enregistrement vidéo permanent'; Defaut = $true
       Description = 'Désactive « Enregistrer ce qui s’’est passé » de la Game Bar ; les captures manuelles restent possibles (valeur non documentée par Microsoft).'
       Avis = 'Recommandé si vous n’’utilisez pas cette fonction'
       Valeurs = @(
           @{ Cle = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Nom = 'HistoricalCaptureEnabled'; Type = 'DWord'; Valeur = 0 }) },
    @{ Id = 'DistributionP2P'; Nom = 'Mises à jour sans partage entre PC'; Defaut = $true
       Description = 'Optimisation de la distribution en mode HTTP seul (stratégie DODownloadMode = 0) : plus d’’échange de mises à jour avec d’’autres PC du réseau local. Le téléchargement direct est conservé. Ne jamais utiliser le mode 100, obsolète sous Windows 11.'
       Avis = 'Effet modeste (presque nul dans un foyer à un seul PC) ; sous Windows 11 Famille, effet non garanti ; sinon : Paramètres > Windows Update > Options avancées > Optimisation de la distribution'
       Valeurs = @(
           @{ Cle = 'HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Nom = 'DODownloadMode'; Type = 'DWord'; Valeur = 0 }) }
)

# Applications préinstallées proposées à la suppression (compte actuel uniquement)
$script:AppsPreinstallees = [ordered]@{
    'Microsoft.BingNews'                     = @('Actualités (Microsoft Start)', 'Sans impact')
    'Microsoft.BingWeather'                  = @('Météo', 'Sans impact')
    'Microsoft.BingSearch'                   = @('Recherche Bing', 'Sans impact')
    'Microsoft.GetHelp'                      = @('Obtenir de l’’aide', 'Selon usage : les utilitaires de résolution des problèmes de Windows y renvoient')
    'Microsoft.Getstarted'                   = @('Astuces', 'Sans impact')
    'Microsoft.MicrosoftSolitaireCollection' = @('Solitaire Collection', 'Sans impact')
    'Microsoft.WindowsFeedbackHub'           = @('Hub de commentaires', 'Sans impact')
    'Microsoft.WindowsMaps'                  = @('Cartes', 'Retirée du Store par Microsoft : non réinstallable')
    'Microsoft.People'                       = @('Contacts', 'Abandonnée par Microsoft : réinstallation probablement impossible')
    'Microsoft.ZuneVideo'                    = @('Films et TV', 'Sans impact')
    'Microsoft.ZuneMusic'                    = @('Lecteur multimédia', 'Selon usage : lecture audio et vidéo')
    'Microsoft.549981C3F5F10'                = @('Cortana', 'Abandonnée par Microsoft : réinstallation probablement impossible')
    'MicrosoftCorporationII.MicrosoftFamily' = @('Microsoft Family', 'Sans impact')
    'Microsoft.Windows.DevHome'              = @('Dev Home', 'Sans impact')
    'Clipchamp.Clipchamp'                    = @('Clipchamp (montage vidéo)', 'Selon usage')
    'Microsoft.Todos'                        = @('Microsoft To Do', 'Selon usage')
    'Microsoft.PowerAutomateDesktop'         = @('Power Automate', 'Selon usage')
    'Microsoft.MicrosoftOfficeHub'           = @('Microsoft 365 (lanceur Office)', 'Selon usage : les logiciels Office restent installés')
    'MicrosoftTeams'                         = @('Teams (version personnelle)', 'Sans impact sur Teams professionnel')
    'Microsoft.YourPhone'                    = @('Mobile connecté', 'Selon usage')
    'Microsoft.Copilot'                      = @('Copilot', 'Selon usage')
    'Microsoft.GamingApp'                    = @('Xbox', 'Sans impact hors jeux')
    'Microsoft.XboxGamingOverlay'            = @('Xbox Game Bar', 'Selon usage : captures d’’écran et vidéo')
    'Microsoft.XboxSpeechToTextOverlay'      = @('Xbox - transcription vocale', 'Sans impact hors jeux')
    'Microsoft.Xbox.TCUI'                    = @('Xbox - interface de jeu', 'Sans impact hors jeux')
}

$script:EtapesArmoury = @(
        'Prérequis : Armoury Crate SE 2.2.6.0 ou plus (corrige des réglages SPL du mode Manuel mal appliqués), version 3 conseillée ; BIOS 317 ou plus avant d''essayer les cœurs P/E. Versions installées : onglet Bilan.',
        'Brancher la console : les réglages du mode Manuel sur secteur et sur batterie sont enregistrés séparément.',
        'Bouton Command Center > Ouvrir Armoury Crate SE > Paramètres > Mode de fonctionnement > Manuel (la disposition a pu changer en version 3).',
        'Saisir SPL, SPPT et FPPT du profil 1 (secteur : 35/45/55 W) ; refaire de même pour le profil 2 une fois sur batterie.',
        'Courbe de ventilateur : AVANT de modifier quoi que ce soit, noter la courbe affichée par défaut (courbe d''usine). Saisir ensuite la courbe progressive (ou la variante maximale) en ne plaçant aucun point sous la courbe d''usine. Mêmes valeurs pour les deux ventilateurs.',
        'Cœurs P/E : laisser tous les cœurs actifs (3 P + 5 E) ; désactiver des cœurs seulement à titre d''essai, jeu par jeu (redémarrage requis).',
        'Appliquer, puis choisir ce mode Manuel AVANT de lancer le jeu ; ne rien modifier pendant une partie multijoueur.',
        'Mémoire vidéo : Paramètres > Performance > Paramètres GPU : 8 Go conseillés pour les jeux AAA (valeur par défaut selon Microsoft, modifiable) ; vérifier la valeur réglée ; 10 Go seulement si les textures saturent ; jamais 16 Go ni Auto.',
        'Essai de 20 minutes (console branchée, profil 35 W, jeu exigeant, plafond désactivé) : lire la température avec le moniteur en temps réel du Command Center ou l''onglet Mesure. À 80 °C et plus, le bruit doit être au moins celui du Turbo d''usine ; sinon la courbe n''est pas appliquée. Si la température reste au-dessus de 85 °C avec les ventilateurs au maximum, la courbe ne peut plus rien : passer à l''option silence 30 W. Si le bruit gêne à charge partielle, baisser de 10 points les points à 60 et 65 °C.',
        'Refaire cet essai après chaque mise à jour du BIOS ou d''Armoury Crate SE.',
        'Essai facultatif : couper CPU Boost (Paramètres > Performance > Eco Assist, ou tuile du Command Center) pour les jeux plafonnés à 30 fps ; le réactiver si les fps minimaux baissent.',
        'Dans le jeu (Armoury Crate SE version 3) : ouvrir le Command Center, choisir le mode (35 W ou 30 W) et le plafond d''images, puis les enregistrer dans le profil du jeu : ils reviendront seuls au prochain lancement.',
        'Si un jeu passe sous 30 fps : la puissance est déjà au maximum d''usine ; baisser les réglages graphiques (méthode dans la fiche du jeu).'
    )
$script:TexteAmdGlobal = @'
RÉGLAGES GLOBAUX AMD (objectif : meilleure qualité d'image, 30 fps minimum)
Où : bouton Command Center (widget de la Game Bar) pour RSR, AFMF et le limiteur ;
application AMD Software: Adrenalin Edition pour la netteté (RIS), Anti-Lag, Boost,
HYPR-RX et les profils par jeu. Le pilote graphique se met à jour par
Armoury Crate SE > Centre de mise à jour (AMD renvoie vers le fabricant).

1. Mise à l'échelle : celle du jeu en priorité.
   - Par défaut : FSR 3 en mode Qualité (pilote stable) ; Équilibré en dernier
     recours.                                                            [déduction]
   - Option : FSR 4.1, image plus propre en sortie 1080p (moins bonne en 720p selon
     un testeur), pour un coût de 3 à 9 % d'images par seconde. Pilote en préversion
     (Armoury Crate SE > Centre de mise à jour > mises à jour en aperçu, depuis le
     23/10/2026), pour les jeux gérant FSR 3.1 ou plus : activer FSR dans le jeu ET la
     tuile FSR du Command Center (le menu du jeu peut afficher « FSR 3.1 »). Mode
     Qualité ou Équilibré. En cas de plantage ou d'anomalie, revenir au pilote
     stable.                                                          [source secondaire]
   - Ne jamais combiner RSR et FSR 4.1 (consigne ASUS).                   [source secondaire]
   - Jeu DirectX 11 ou 12 sans bonne mise à l'échelle : essayer Auto SR (point 10)
     avant RSR.
2. RSR (Radeon Super Resolution) : désactivé ; seulement pour un jeu sans mise à
   l'échelle intégrée, réglé en 1280x720 ou 1600x900.                    [officiel ASUS]
3. Radeon Image Sharpening : désactivé par défaut ; 10 à 20 % seulement si l'image
   est floue et que le jeu n'a pas sa propre netteté.                    [officiel ASUS]
4. AFMF (génération d'images du pilote) : désactivé. AMD demande au moins 60 fps de
   base, ASUS environ 45 ; sous 30-40 fps, l'image se dégrade.            [officiel AMD]
   Contradiction : certains guides l'activent dès 23-30 fps ; non retenu ici.
5. Anti-Lag : AMD indique que Radeon Chill et Anti-Lag ne fonctionnent pas
   ensemble ; activer Chill désactive Anti-Lag.                          [officiel AMD]
   - Avec le limiteur du Command Center (basé sur Chill) : Anti-Lag sans effet.
   - Avec le limiteur intégré au jeu : Anti-Lag activé en solo.
   En multijoueur, ne rien modifier pendant une partie (anti-triche).
6. Radeon Boost : désactivé (baisse la résolution en mouvement).          [déduction]
7. HYPR-RX : désactivé (active RSR, Boost et AFMF, contraires à l'objectif). [déduction]
8. Limiteur d'images : celui du Command Center (basé sur Radeon Chill depuis
   Armoury Crate SE 2.1.15.0), sur 30 fps, ou 40 fps si les 1 % les plus bas restent
   au-dessus de 40. Un seul limiteur actif (Command Center OU jeu).        [déduction]
   Base Chill du limiteur : notes de version ASUS, non vérifiées par un test.
   En cas de doute, lancer le jeu en plein écran exclusif (FAQ ASUS).
9. FreeSync : activé, écran à 120 Hz. 30 et 40 divisent 120 : affichage régulier.
   Synchronisation verticale du jeu désactivée quand FreeSync est actif.  [déduction]
   Plage FreeSync 48-120 Hz ; sous 48 fps, chaque image est affichée deux fois (LFC),
   sans déchirure.                                  [source secondaire, NoobFeed 18/10/2026]
10. Auto SR (super-résolution automatique de Microsoft, par le processeur neuronal) :
   sorti de préversion le 10/11/2026 ; fonctionne sur l'écran intégré, y compris sur
   batterie, et sur station d'accueil. Réglage par jeu dans la Game Bar (widget
   d'affichage, rubrique graphique) ; le paquet « Auto Super Resolution » du Microsoft
   Store est requis. Jeux DirectX 11 et 12 seulement. Microsoft signale un résultat
   moins favorable en 1080p sur l'écran intégré : à comparer à la mise à l'échelle du
   jeu. Une image de latence en plus : à éviter dans les jeux compétitifs.   [officiel]
11. Ordre de préférence : mise à l'échelle du jeu (FSR 3 Qualité, ou FSR 4.1 en
   option), puis Auto SR pour un jeu DirectX 11/12 sans bonne mise à l'échelle, puis
   RSR en dernier recours.                                               [déduction]

SOURCES
- https://devblogs.microsoft.com/directx/autosr-performance-mode/
- https://windowsforum.com/news/fsr-4-1-preview-arrives-on-rog-xbox-ally-x-and-x20-install-steps-support-and-performance-caveats.449787/
- https://www.noobfeed.com/articles/xbox-ally-x-vs-x20-faster-new-handheld
- https://www.amd.com/en/products/software/adrenalin/afmf.html
- https://www.amd.com/en/products/software/adrenalin/hypr-rx.html
- https://www.amd.com/en/resources/support-articles/faqs/DH3-033.html
- https://www.amd.com/en/products/graphics/technologies/freesync.html
- https://rog.asus.com/articles/guides/fsr-vs-rsr-vs-ris-using-the-rog-allys-upscaling-and-sharpening-features
- https://rog.asus.com/au/articles/guides/how-to-increase-fps-on-the-rog-ally-with-fsr-3-and-afmf/
- https://www.techpowerup.com/354078/
- https://rog-forum.asus.com/t5/changelogs/changelog-november-2025-rog-ally-ally-x-xbox-ally-xbox-ally-x/ba-p/1124876
- https://learn.microsoft.com/en-us/gaming/gdk/docs/gdk-dev/pc-dev/handheld/handheld-performance
'@
$JsonProfils = @'
{
 "turboSecteur": {
  "nom": "Turbo longue session secteur",
  "spl": 35,
  "sppt": 45,
  "fppt": 55,
  "coeursP": 3,
  "coeursE": 5,
  "courbeVentilateur": [
   {
    "tempC": 40,
    "pct": 10
   },
   {
    "tempC": 50,
    "pct": 25
   },
   {
    "tempC": 55,
    "pct": 35
   },
   {
    "tempC": 60,
    "pct": 50
   },
   {
    "tempC": 65,
    "pct": 65
   },
   {
    "tempC": 70,
    "pct": 80
   },
   {
    "tempC": 80,
    "pct": 100
   },
   {
    "tempC": 100,
    "pct": 100
   }
  ],
  "vram": "8 Go",
  "plafondFps": 30,
  "paliers": {
   "silence30W": {
    "libelle": "Option silence 30 W",
    "spl": 30,
    "sppt": 30,
    "fppt": 40,
    "note": "Moins de chaleur et de bruit pour une perte modeste (de 25 à 35 W, l'écart mesuré n'est que de +2 à +11 % de fps) ; 30 W n'a pas été mesuré. SPPT réglé égal au SPL par prudence : le rôle exact de SPPT sur la Xbox Ally X est ambigu chez ASUS, et Chimolog mesure 35 W en moyenne en Turbo, soit le SPL."
   }
  },
  "notes": [
   "Puissance : valeurs d'usine du mode Turbo sur secteur (FPPT 55 W, SPPT 45 W, SPL 35 W), le maximum mesuré sur cette console. Choix de l'utilisateur : performances maximales, avec une ventilation plus forte que l'usine.",
   "Quand 35 W sert-il vraiment ? Avec un plafond à 30 fps, la puissance ne compte que lorsque le jeu ne tient pas le plafond. Mesures : 61, 67 et 81 °C à 17, 25 et 35 W (un seul jeu, GameTechPlanet relayé par WindowsForum 18/11/2026) ; de 25 à 35 W, +2 à +11 % de fps selon le jeu. Essai par jeu (10 minutes) : même scène à 35 W puis à 30 W, plafond désactivé, fps relevés au moniteur du Command Center ; si l'écart est inférieur à 2 fps ou si le plafond est tenu dans les deux cas, garder 30 W pour ce jeu et le noter dans sa fiche (onglet Jeux).",
   "Prérequis : Armoury Crate SE 2.2.6.0 ou plus, qui corrige des réglages SPL du mode Manuel mal appliqués (PauseHardware 03/05/2026, source secondaire) ; version 3 (15/10/2026) conseillée. Voir l'onglet Bilan pour la version installée.",
   "Cœurs P/E : 3 Zen 5 + 5 Zen 5c (AMD), tous actifs. L'option d'Armoury Crate SE (BIOS 317 ou plus conseillé : mécanisme amélioré) désactive des cœurs (exemple NoobFeed : 2P + 4E, redémarrage requis). Elle peut libérer de la fréquence GPU, mais aucune mesure de fps ni de 1 % low n'existe. À tester jeu par jeu.",
   "Courbe de ventilateur : aucune courbe d'usine ni courbe recommandée n'est publiée pour cette console. Motif du renfort : avec la ventilation d'usine à 35 W, 74 à 82 °C en jeu et des pointes à 95-96 °C (PC Gamer 15/10/2026, Chimolog 21/10/2025, mesuré). La courbe progressive monte régulièrement (3 points par degré de 55 à 70 °C) et atteint 100 % dès 80 °C ; l'ancienne courbe (Reddit 2023, ROG Ally d'origine) sautait de 30 à 75 % entre 55 et 60 °C, d'où un va-et-vient audible. Au-dessus de 75 °C, les deux courbes ventilent autant : la différence porte sur le bruit à charge partielle, pas sur la température en jeu. Aucune des deux n'est validée sur cette console : faire l'essai de 20 minutes (étapes ci-dessous).",
   "Plafond : 30 fps par défaut (limiteur du Command Center, basé sur Radeon Chill). Passer à 40 fps pour les jeux où la fiche l'indique. 30 et 40 divisent 120 Hz ; l'écran FreeSync Premium (plage 48-120 Hz selon NoobFeed 18/10/2026, source secondaire) double les images sous 48 fps.",
   "Plages exactes des curseurs du mode Manuel : non publiées. Valeurs d'usine connues : Turbo secteur 55/45/35 W ; cTDP AMD 15-35 W.",
   "Ne pas modifier le profil pendant une partie multijoueur (risque signalé avec certains anti-triches).",
   "Si un jeu passe sous 30 fps : la puissance est déjà au maximum d'usine ; baisser les réglages graphiques selon la méthode de la fiche du jeu.",
   "Mémoire vidéo : 8 Go par défaut sur la Xbox Ally X selon Microsoft, valeur modifiable. Règle simple : 8 Go pour les jeux AAA en 1080p avec textures hautes, 10 Go seulement si les textures saturent (chargement tardif, saccades), jamais 16 Go ni Auto (la mémoire vidéo est prise sur celle du jeu). Vérifier la valeur réellement réglée ; redémarrage requis à chaque changement.",
   "CPU Boost (essai facultatif) : le couper pour les jeux plafonnés à 30 fps (Armoury Crate SE > Paramètres > Performance > Eco Assist, ou tuile du Command Center). ASUS annonce un meilleur rendement et une légère baisse possible dans les jeux exigeants ; aucun effet mesuré trouvé. Le garder si les fps minimaux baissent, et pour les jeux limités par le processeur."
  ],
  "sources": [
   "https://www.notebookcheck.net/Full-screen-Xbox-experience-for-gaming-handhelds-Asus-ROG-Xbox-Ally-X-review.1139045.0.html",
   "https://notebookcheck.net/A-stunning-OLED-screen-Asus-ROG-Xbox-Ally-X20-Gaming-Handheld-Review.1425337.0.html",
   "https://www.club386.com/asus-rog-xbox-ally-x-review/",
   "https://www.pcgameshardware.de/Handheld-PC-Hardware-279763/Tests/Asus-ROG-Xbox-Ally-X-mit-Ryzen-Z2-AI-Extreme-Preis-Release-Steam-1484282/",
   "https://rog.asus.com/articles/guides/how-to-boost-gaming-performance-on-the-rog-ally",
   "https://rog-forum.asus.com/t5/changelogs/changelog-november-2025-rog-ally-ally-x-xbox-ally-xbox-ally-x/ba-p/1124876",
   "https://www.noobfeed.com/hardware/rog-xbox-allyx-performance-update",
   "https://learn.microsoft.com/en-us/gaming/gdk/docs/gdk-dev/pc-dev/handheld/handheld-performance",
   "https://www.amd.com/en/products/processors/handhelds/ryzen-z-series/z2-series/z2-extreme.html",
   "https://www.windowscentral.com/gaming/xbox/how-to-change-xbox-ally-tdp-settings",
   "https://www.pcgamer.com/hardware/handheld-gaming-pcs/xbox-ally-x-20-vs-xbox-ally-x-a-wickedly-bright-oled-screen-and-frosty-temps-make-for-a-begrudgingly-attractive-upgrade-for-the-asus-handheld/",
   "https://chimolog.co/rog-xbox-ally-x/",
   "https://windowsforum.com/news/rog-xbox-ally-x20-vs-ally-x-cooler-thermals-oled-upgrade-and-modest-fps-gains.453021/",
   "https://pausehardware.com/bios-317-rog-xbox-ally/",
   "https://rog.asus.com/us/articles/rog-ally/your-rog-ally-just-got-better-armoury-crate-se-gets-more-button-customization-travel-mode-and-remote-play/",
   "https://www.windowscentral.com/gaming/xbox/how-to-change-vram-on-the-xbox-ally-and-why-you-absolutely-should",
   "https://rog.asus.com/articles/guides/how-to-extend-the-battery-life-of-your-rog-ally/",
   "https://libreddit.winscloud.net/r/ROGAlly/s/oCYr7NoXos (ancienne courbe, pour mémoire)"
  ],
  "fiabilite": "mesuré pour la puissance ; déduction pour la courbe de ventilateur",
  "fiabiliteValeurs": {
   "spl": "mesuré (valeurs d'usine Turbo secteur : Notebookcheck 16/10/2025, PCGH 15/10/2025)",
   "sppt": "mesuré (valeurs d'usine Turbo secteur : Notebookcheck 16/10/2025, PCGH 15/10/2025)",
   "fppt": "mesuré (valeurs d'usine Turbo secteur : Notebookcheck 16/10/2025, PCGH 15/10/2025)",
   "coeursP": "déduction (valeur par défaut, nombre de cœurs officiel AMD)",
   "coeursE": "déduction (valeur par défaut, nombre de cœurs officiel AMD)",
   "courbeVentilateur": "déduction sur mesures (températures d'usine : PC Gamer 15/10/2026, Chimolog 21/10/2025) ; non validée sur cette console, courbe d'usine inconnue",
   "vram": "officiel (Microsoft GDK : 8 Go par défaut sur la Xbox Ally X, valeur modifiable)",
   "plafondFps": "déduction",
   "paliers.silence30W": "déduction"
  },
  "courbeVentilateurLibelle": "courbe progressive (par défaut)",
  "courbeVentilateurVariante": [
   {
    "tempC": 40,
    "pct": 10
   },
   {
    "tempC": 50,
    "pct": 25
   },
   {
    "tempC": 55,
    "pct": 35
   },
   {
    "tempC": 60,
    "pct": 75
   },
   {
    "tempC": 65,
    "pct": 80
   },
   {
    "tempC": 70,
    "pct": 85
   },
   {
    "tempC": 80,
    "pct": 100
   },
   {
    "tempC": 100,
    "pct": 100
   }
  ],
  "courbeVentilateurVarianteLibelle": "variante « maximale » (plus forte de 56 à 75 °C, plus bruyante à charge partielle)"
 },
 "batterie": {
  "nom": "Batterie équilibré",
  "spl": 17,
  "sppt": 24,
  "fppt": 30,
  "coeursP": 3,
  "coeursE": 5,
  "courbeVentilateur": null,
  "vram": "8 Go",
  "plafondFps": 30,
  "notes": [
   "17/24/30 W = valeurs d'usine du mode Performances (Notebookcheck : 30/24/17). 17 W donne le meilleur rendement fps/W (calculé sur la puissance nominale, pas sur une consommation mesurée) : 1,35 fps/W en Cyberpunk Ultra sur Xbox Ally X et 2,02 fps/W en Cyberpunk Medium sur X20.",
   "Bruit mesuré à 17 W : 31,3 dB(A). La courbe d'usine est conservée (null), aucune source ne justifiant de la modifier.",
   "Laisser actifs les profils de jeu par défaut Xbox : ils ne s'appliquent que sur batterie et visent au moins 30 fps (Microsoft 25/11/2025, ROG 26/11/2025).",
   "Autonomie de référence (PCGH, The Witcher 3 Medium FSR 2 Qualité, 200 cd/m²) : 3 h 24 à 17 W, 2 h 31 à 25 W.",
   "Cœurs : tous actifs par défaut. Essai possible en 2P + 4E sur jeux légers (NoobFeed : peut améliorer l'autonomie), non mesuré.",
   "Plages des curseurs sur batterie : non publiées pour la Xbox Ally X (maximum usine sur batterie : Turbo 35/30/25 W)."
  ],
  "sources": [
   "https://www.notebookcheck.net/Full-screen-Xbox-experience-for-gaming-handhelds-Asus-ROG-Xbox-Ally-X-review.1139045.0.html",
   "https://notebookcheck.net/A-stunning-OLED-screen-Asus-ROG-Xbox-Ally-X20-Gaming-Handheld-Review.1425337.0.html",
   "https://www.pcgameshardware.de/Handheld-PC-Hardware-279763/Tests/Asus-ROG-Xbox-Ally-X-mit-Ryzen-Z2-AI-Extreme-Preis-Release-Steam-1484282/",
   "https://developer.microsoft.com/en-us/games/articles/2025/11/introducing-game-profiles-for-asus-rog-xbox-ally-gaming-handhelds/",
   "https://rog.asus.com/eg-en/articles/rog-ally/the-rog-xbox-ally-gets-more-seamless-introducing-default-game-profiles-preview--more/",
   "https://www.noobfeed.com/hardware/rog-xbox-allyx-performance-update",
   "https://learn.microsoft.com/en-us/gaming/gdk/docs/gdk-dev/pc-dev/handheld/handheld-performance"
  ],
  "fiabilite": "mesuré",
  "fiabiliteValeurs": {
   "spl": "mesuré (valeur d'usine du mode Performances, Notebookcheck)",
   "sppt": "mesuré (valeur d'usine du mode Performances, Notebookcheck)",
   "fppt": "mesuré (valeur d'usine du mode Performances, Notebookcheck)",
   "coeursP": "déduction (valeur par défaut)",
   "coeursE": "déduction (valeur par défaut)",
   "courbeVentilateur": "déduction (courbe d'usine conservée, non publiée)",
   "vram": "officiel (Microsoft GDK : 8 Go par défaut, modifiable)",
   "plafondFps": "officiel/déduction (cible Microsoft minimum 30 fps)"
  }
 }
}
'@
$script:Profils = $JsonProfils | ConvertFrom-Json
#@@DONNEES@@

# Processus jamais proposés à l'arrêt (composants Windows et sécurité)
$script:ProcessusProteges = @(
    'System', 'Idle', 'Registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'LsaIso', 'svchost',
    'fontdrvhost', 'dwm', 'explorer', 'sihost', 'ctfmon', 'taskhostw', 'RuntimeBroker', 'SearchHost', 'SearchIndexer',
    'StartMenuExperienceHost', 'ShellExperienceHost', 'TextInputHost', 'MsMpEng', 'NisSrv', 'MpDefenderCoreService',
    'SecurityHealthService', 'SecurityHealthSystray', 'SgrmBroker', 'smartscreen', 'audiodg', 'spoolsv', 'conhost',
    'dllhost', 'WmiPrvSE', 'MemCompression', 'powershell', 'powershell_ise', 'pwsh', 'ApplicationFrameHost',
    'SystemSettings', 'LockApp', 'UserOOBEBroker', 'backgroundTaskHost', 'unsecapp', 'vmmem', 'Widgets', 'WidgetService'
)

# =============================================================================
# 5. Interface (XAML)
# =============================================================================
$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Optimiseur PC - Windows 11" Height="800" Width="1140" MinHeight="620" MinWidth="960"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="13" Background="#F3F4F6">
    <Window.Resources>
        <Style TargetType="Button">
            <Setter Property="Padding" Value="14,6"/>
            <Setter Property="Margin" Value="0,0,8,8"/>
            <Setter Property="MinWidth" Value="110"/>
            <Setter Property="Background" Value="White"/>
            <Setter Property="BorderBrush" Value="#C7CBD1"/>
            <Setter Property="Cursor" Value="Hand"/>
        </Style>
        <Style x:Key="BoutonPrincipal" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="#1F6FEB"/>
            <Setter Property="Foreground" Value="White"/>
            <Setter Property="BorderBrush" Value="#1A5FCC"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
        </Style>
        <Style x:Key="BoutonAttention" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Foreground" Value="#B42318"/>
            <Setter Property="BorderBrush" Value="#F1AEA9"/>
        </Style>
        <Style TargetType="TabItem">
            <Setter Property="Padding" Value="14,6"/>
        </Style>
        <Style x:Key="Titre" TargetType="TextBlock">
            <Setter Property="FontSize" Value="15"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Margin" Value="0,0,0,8"/>
            <Setter Property="Foreground" Value="#111827"/>
        </Style>
        <Style x:Key="Note" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#4B5563"/>
            <Setter Property="TextWrapping" Value="Wrap"/>
            <Setter Property="Margin" Value="0,0,0,10"/>
        </Style>
        <Style x:Key="TexteRetour" TargetType="TextBlock">
            <Setter Property="TextWrapping" Value="Wrap"/>
            <Setter Property="Margin" Value="2,3"/>
        </Style>
        <Style x:Key="Carte" TargetType="Border">
            <Setter Property="Background" Value="White"/>
            <Setter Property="BorderBrush" Value="#E5E7EB"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="6"/>
            <Setter Property="Padding" Value="16"/>
            <Setter Property="Margin" Value="0,0,12,12"/>
        </Style>
        <Style TargetType="DataGrid">
            <Setter Property="AutoGenerateColumns" Value="False"/>
            <Setter Property="CanUserAddRows" Value="False"/>
            <Setter Property="CanUserDeleteRows" Value="False"/>
            <Setter Property="HeadersVisibility" Value="Column"/>
            <Setter Property="SelectionMode" Value="Extended"/>
            <Setter Property="GridLinesVisibility" Value="Horizontal"/>
            <Setter Property="HorizontalGridLinesBrush" Value="#EEF0F3"/>
            <Setter Property="Background" Value="White"/>
            <Setter Property="RowBackground" Value="White"/>
            <Setter Property="AlternatingRowBackground" Value="#F9FAFB"/>
            <Setter Property="BorderBrush" Value="#E5E7EB"/>
            <Setter Property="MinRowHeight" Value="26"/>
        </Style>
        <DataTemplate x:Key="ModeleCase">
            <CheckBox IsChecked="{Binding Selection, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </DataTemplate>
    </Window.Resources>

    <DockPanel>
        <Border DockPanel.Dock="Top" Background="#111827" Padding="20,12">
            <StackPanel Orientation="Horizontal">
                <TextBlock Text="Optimiseur PC" Foreground="White" FontSize="20" FontWeight="SemiBold" VerticalAlignment="Center"/>
                <TextBlock x:Name="TxtEntete" Foreground="#9CA3AF" Margin="18,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
        </Border>

        <Border DockPanel.Dock="Bottom" Background="White" BorderBrush="#E5E7EB" BorderThickness="0,1,0,0" Padding="14,6">
            <DockPanel>
                <Button x:Name="BtnAnnuler" DockPanel.Dock="Right" Content="Annuler la tâche" Margin="8,0,0,0" MinWidth="0" Visibility="Collapsed"/>
                <ProgressBar x:Name="BarProgression" DockPanel.Dock="Right" Width="200" Height="12" Visibility="Hidden"/>
                <TextBlock x:Name="TxtStatut" Text="Prêt." VerticalAlignment="Center"/>
            </DockPanel>
        </Border>

        <Grid Margin="12,12,12,8">
            <Grid.RowDefinitions>
                <RowDefinition Height="*"/>
                <RowDefinition Height="6"/>
                <RowDefinition Height="160" MinHeight="60"/>
            </Grid.RowDefinitions>

            <TabControl x:Name="Onglets" Grid.Row="0" Background="#F3F4F6">

                <!-- ===================== TABLEAU DE BORD ===================== -->
                <TabItem x:Name="OngletTableau" Header="Tableau de bord">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel Margin="12,12,0,0">
                            <UniformGrid Columns="3">
                                <Border Style="{StaticResource Carte}">
                                    <StackPanel>
                                        <TextBlock Style="{StaticResource Titre}" Text="Système"/>
                                        <TextBlock x:Name="TxtSysteme" TextWrapping="Wrap" LineHeight="20"/>
                                    </StackPanel>
                                </Border>
                                <Border Style="{StaticResource Carte}">
                                    <StackPanel>
                                        <TextBlock Style="{StaticResource Titre}" Text="Mémoire vive (RAM)"/>
                                        <ProgressBar x:Name="BarRam" Height="14" Maximum="100" Margin="0,0,0,8"/>
                                        <TextBlock x:Name="TxtRam" TextWrapping="Wrap" LineHeight="20"/>
                                    </StackPanel>
                                </Border>
                                <Border Style="{StaticResource Carte}">
                                    <StackPanel>
                                        <TextBlock Style="{StaticResource Titre}" Text="Disque système"/>
                                        <ProgressBar x:Name="BarDisque" Height="14" Maximum="100" Margin="0,0,0,8"/>
                                        <TextBlock x:Name="TxtDisque" TextWrapping="Wrap" LineHeight="20"/>
                                    </StackPanel>
                                </Border>
                            </UniformGrid>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Optimisation rapide"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Enchaîne, sans rien désinstaller ni désactiver : point de restauration, suppression des fichiers temporaires et des caches système (Windows Update, optimisation de la distribution, rapports d’erreurs, miniatures), vidage du cache DNS. La mémoire n’est plus purgée : aucun gain n’est démontré pour les jeux. Les services Windows Update et BITS sont arrêtés puis relancés quelques secondes, sauf si une mise à jour est en cours (le cache est alors ignoré). La corbeille, les caches des navigateurs, le démarrage et les applications ne sont pas modifiés. Le point de restauration ne protège pas les fichiers supprimés."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnOptimisationRapide" Style="{StaticResource BoutonPrincipal}" Content="Lancer l’optimisation rapide"/>
                                        <Button x:Name="BtnPreparerSessionTB" Content="Préparer une session de jeu"/>
                                        <Button x:Name="BtnFinSessionTB" Content="Fin de session"/>
                                        <Button x:Name="BtnActualiserTableau" Content="Actualiser"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="À savoir"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Windows utilise la mémoire inoccupée comme cache : une RAM bien remplie n’est pas un défaut. Ce cache (mémoire « en attente ») compte dans la mémoire disponible et Windows le rend aussitôt à un jeu qui en a besoin ; le purger n’apporte rien de démontré. Sur cette console, le moyen officiel de rendre de la mémoire aux jeux est le mode Xbox (voir l’onglet Bilan). Le nettoyage du registre n’est volontairement pas proposé : Microsoft ne le prend pas en charge. Les mesures les plus efficaces restent un redémarrage complet régulier (Redémarrer, et non Arrêter), les mises à jour Windows et la limitation des programmes au démarrage."/>
                                    <TextBlock Style="{StaticResource Note}" Text="En cas de problème : onglet Maintenance, carte « Autotest de l’Optimiseur » : « Lancer l’autotest », puis « Copier le rapport » pour l’envoyer. Aucun réglage n’est modifié pendant l’autotest."/>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>
                </TabItem>

                <!--@@XAML_ONGLET_BILAN@@-->

                <!-- ===================== CONSOLE ===================== -->
                <TabItem x:Name="OngletConsole" Header="Console">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel Margin="12,12,0,0">
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Appareil"/>
                                    <TextBlock x:Name="TxtAppareil" TextWrapping="Wrap" Margin="0,0,0,8"/>
                                    <CheckBox x:Name="ChkModeConsole" Content="Profil console ROG Xbox Ally : protège Xbox, Game Bar, Armoury Crate, AMD et vos lanceurs (Steam, Epic, EA, Ubisoft, Battle.net)" Margin="0,0,0,4"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Sur la ROG Xbox Ally, le Command Center d’Armoury Crate est intégré à la Game Bar : la Game Bar, l’application Xbox et Armoury Crate SE ne sont jamais proposés à la suppression dans ce profil."/>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Avant de jouer"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Ferme les programmes qui tournent en arrière-plan sans fenêtre ouverte (hors composants protégés, lanceurs de jeux et programmes que vous avez choisi de conserver), puis affiche un bilan avant / après : mémoire disponible, nombre de processus, charge du processeur. La liste est affichée pour confirmation. La mémoire n’est plus purgée : aucun gain n’est démontré pour les jeux. « Fin de session » relance ce qui a été fermé ; sinon tout revient au prochain démarrage. Pour ne jamais fermer un programme : onglet Logiciels, Programmes en cours, « Conserver en session »."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnPreparerSession" Style="{StaticResource BoutonPrincipal}" Content="Préparer une session de jeu"/>
                                        <Button x:Name="BtnFinSession" Content="Fin de session"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Ventilation et puissance (mode Manuel d’Armoury Crate)"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Profils pour de longues sessions de jeux AAA, à saisir dans Armoury Crate SE (Paramètres, Mode de fonctionnement, Manuel). Chaque valeur indique sa fiabilité (mesurée, source secondaire ou déduction). Armoury Crate reste maître des réglages : rien n’est écrit dans le matériel par l’Optimiseur."/>
                                    <TextBox x:Name="TxtProfilsVentilation" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" Margin="0,0,0,10" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto"/>
                                    <WrapPanel>
                                        <Button x:Name="BtnCopierProfils" Content="Copier les profils"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="AMD Software : réglages graphiques globaux"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Réglages pour la meilleure qualité d’image avec 30 fps minimum, à appliquer dans AMD Software: Adrenalin Edition. Les réglages propres à chaque jeu figurent dans l’onglet Jeux."/>
                                    <TextBox x:Name="TxtAmdGlobal" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" Margin="0,0,0,10" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto"/>
                                    <WrapPanel>
                                        <Button x:Name="BtnCopierAmd" Content="Copier les réglages AMD"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Réglages console"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Chaque valeur d’origine est sauvegardée avant modification (C:\ProgramData\OptimiseurPC) et peut être restaurée. Les réglages recommandés sont cochés."/>
                                    <DataGrid x:Name="GrilleReglages" Height="260">
                                        <DataGrid.Columns>
                                            <DataGridTemplateColumn Header="" Width="40" CellTemplate="{StaticResource ModeleCase}"/>
                                            <DataGridTextColumn Header="Réglage" Binding="{Binding Nom}" IsReadOnly="True" Width="250" ElementStyle="{StaticResource TexteRetour}"/>
                                            <DataGridTextColumn Header="État" Binding="{Binding Etat}" IsReadOnly="True" Width="100"/>
                                            <DataGridTextColumn Header="Effet" Binding="{Binding Description}" IsReadOnly="True" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                            <DataGridTextColumn Header="Avis" Binding="{Binding Avis}" IsReadOnly="True" Width="200" ElementStyle="{StaticResource TexteRetour}"/>
                                        </DataGrid.Columns>
                                    </DataGrid>
                                    <WrapPanel Margin="0,10,0,0">
                                        <Button x:Name="BtnReglagesAppliquer" Style="{StaticResource BoutonPrincipal}" Content="Appliquer la sélection"/>
                                        <Button x:Name="BtnReglagesRestaurer" Content="Restaurer la sélection"/>
                                        <Button x:Name="BtnReglagesActualiser" Content="Actualiser"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Sécurité contre performances (option, avec garde-fous)"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Microsoft indique que « Intégrité de la mémoire » et « Plateforme de machine virtuelle » peuvent réduire les performances en jeu sur certaines configurations, et que les désactiver rend l’appareil plus vulnérable à certaines menaces. Le gain n’est pas mesuré sur cette console : les 8 % souvent cités sont une estimation de presse sur un PC de bureau limité par le processeur ; dans un jeu plafonné à 30 images par seconde, attendez-vous à moins. Réversible ; redémarrage nécessaire dans les deux sens. Conseil : mesurez avant et après sur deux jeux (onglet Mesure), et réactivez la protection hors jeu."/>
                                    <TextBlock Style="{StaticResource Note}" Text="Anti-triche (état des pages officielles au 26/11/2026) : Battlefield 6 et les Call of Duty récents exigent Secure Boot et le TPM 2.0, que l’Optimiseur ne modifie jamais ; leurs pages ne mentionnent pas l’intégrité de la mémoire. Riot Vanguard (Valorant, League of Legends) peut l’exiger : Riot documente une erreur de restriction quand elle est inactive. Les tournois Fortnite exigent la sécurité basée sur la virtualisation (source secondaire). Si vous jouez à ces titres, laissez la protection activée."/>
                                    <TextBlock x:Name="TxtEtatSecurite" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10" Text="État non vérifié."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnVerifierSecurite" Content="Vérifier l’état"/>
                                        <Button x:Name="BtnDesactiverSecurite" Style="{StaticResource BoutonAttention}" Content="Désactiver pour le jeu"/>
                                        <Button x:Name="BtnReactiverSecurite" Content="Réactiver la protection"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Réglages à faire dans Armoury Crate et Windows"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Ces réglages relèvent d’ASUS ou de Windows et ne sont pas modifiés par l’Optimiseur :"/>
                                    <TextBlock TextWrapping="Wrap" LineHeight="21" Margin="0,0,0,10" Text="1. Mode Xbox (ex-expérience plein écran) : réduit les processus d’arrière-plan de Windows ; ASUS annonce jusqu’à 2 Go de mémoire rendue aux jeux. Après un passage par le bureau, redémarrer pour retrouver ces optimisations (onglet Bilan).&#x0a;2. Profil 1 (35 W) branché sur secteur, saisi en mode Manuel (carte Ventilation et puissance ci-dessus).&#x0a;3. Mémoire vidéo (Armoury Crate SE, Paramètres, Performance, Paramètres GPU) : 8 Go conseillés pour les jeux AAA (valeur par défaut selon Microsoft, modifiable) ; jamais 16 Go ni Auto.&#x0a;4. Mise à l’échelle du jeu (FSR 3 Qualité, FSR 4.1 en option) ; Auto SR pour un jeu DirectX 11/12 sans bonne mise à l’échelle ; RSR en dernier recours.&#x0a;5. Profils de jeu par défaut Xbox : ils n’agissent que sur batterie ; sur secteur, c’est votre profil manuel qui compte.&#x0a;6. Limiteur d’images par seconde du Command Center : un seul limiteur actif ; à régler avant de lancer le jeu ; plein écran exclusif en cas de doute.&#x0a;7. Sur station d’accueil : l’écran intégré s’éteint seul ; résolution et fréquence dans le widget Affichage de la Game Bar ; appairer la manette avant de brancher la station.&#x0a;8. Gaming Copilot est un widget de la Game Bar : supprimer l’application Copilot ne le retire pas.&#x0a;9. Mises à jour : Armoury Crate SE (Centre de mise à jour), Windows Update, application Xbox, Microsoft Store. Ne bloquez jamais Windows Update : les nouveautés de la console passent par ces quatre voies."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnParamModeJeu" Content="Paramètres Windows : Mode Jeu"/>
                                        <Button x:Name="BtnParamGraphiques" Content="Paramètres Windows : Graphiques"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>
                </TabItem>

                <!--@@XAML_ONGLET_JEUX@@-->

                <!--@@XAML_ONGLET_MESURE@@-->

                <!--@@XAML_ONGLET_RESEAU@@-->

                <!-- ===================== NETTOYAGE ===================== -->
                <TabItem x:Name="OngletNettoyage" Header="Nettoyage">
                    <DockPanel Margin="12">
                        <TextBlock DockPanel.Dock="Top" Style="{StaticResource Note}" Text="Cochez les éléments, lancez l’analyse pour estimer l’espace récupérable, puis nettoyez. Les fichiers temporaires de moins de 7 jours et les fichiers en cours d’utilisation sont conservés. Fermez les navigateurs avant de vider leur cache. Les éléments « À la demande » ne sont jamais cochés par défaut ni inclus dans l’optimisation rapide : vider les caches de shaders oblige les jeux à recompiler (saccades), et Microsoft livre désormais des shaders précompilés pour certains jeux. Le dossier Windows.old (ancienne version de Windows) se supprime avec le Nettoyage de disque Windows."/>
                        <WrapPanel DockPanel.Dock="Bottom" Margin="0,10,0,0">
                            <Button x:Name="BtnAnalyser" Content="Analyser"/>
                            <Button x:Name="BtnNettoyer" Style="{StaticResource BoutonPrincipal}" Content="Nettoyer la sélection"/>
                            <Button x:Name="BtnCocherNettoyage" Content="Tout cocher / décocher"/>
                            <Button x:Name="BtnNettoyageWindows" Content="Nettoyage de disque Windows"/>
                            <TextBlock x:Name="TxtTotalNettoyage" VerticalAlignment="Center" Margin="8,0,0,8" FontWeight="SemiBold"/>
                        </WrapPanel>
                        <DataGrid x:Name="GrilleNettoyage">
                            <DataGrid.Columns>
                                <DataGridTemplateColumn Header="" Width="40" CellTemplate="{StaticResource ModeleCase}"/>
                                <DataGridTextColumn Header="Élément" Binding="{Binding Nom}" IsReadOnly="True" Width="230" ElementStyle="{StaticResource TexteRetour}"/>
                                <DataGridTextColumn Header="Usage" Binding="{Binding Source}" IsReadOnly="True" Width="105"/>
                                <DataGridTextColumn Header="Description" Binding="{Binding Description}" IsReadOnly="True" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                <DataGridTextColumn Header="Taille" Binding="{Binding Info}" IsReadOnly="True" Width="130"/>
                            </DataGrid.Columns>
                        </DataGrid>
                    </DockPanel>
                </TabItem>

                <!-- ===================== MEMOIRE ===================== -->
                <TabItem x:Name="OngletMemoire" Header="Mémoire">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel Margin="12,12,0,0">
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="État de la mémoire"/>
                                    <ProgressBar x:Name="BarRamDetail" Height="16" Maximum="100" Margin="0,0,0,10"/>
                                    <TextBlock x:Name="TxtRamDetail" TextWrapping="Wrap" LineHeight="21"/>
                                    <TextBlock Style="{StaticResource Note}" Margin="0,10,0,0" Text="Comment lire ces chiffres : la mémoire « en attente » est un cache de fichiers que Windows rend immédiatement à un programme qui en a besoin ; elle fait partie de la mémoire disponible (documentation Microsoft). Une mémoire « libre » faible est donc normale. Le chiffre à surveiller est la mémoire engagée : au-delà de 90 % de sa limite, des blocages ou des plantages sont possibles."/>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Vider le cache mémoire (diagnostic)"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Depuis la version 1.3, la mémoire n’est plus purgée automatiquement : la recherche n’a trouvé aucun gain mesuré pour les jeux, et la purge oblige Windows à relire des fichiers sur le SSD. Ces deux boutons restent disponibles pour un diagnostic ; l’avant et l’après s’affichent dans le journal. « Basse priorité » ne vide que les pages les moins utiles ; « tout le cache » vide toute la mémoire en attente."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnViderCacheBasse" Content="Vider le cache de basse priorité"/>
                                        <Button x:Name="BtnViderCache" Content="Vider tout le cache"/>
                                        <Button x:Name="BtnActualiserRam" Content="Actualiser"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Programmes les plus gourmands"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Pour fermer ou désinstaller un programme, utilisez l’onglet Logiciels et arrière-plan."/>
                                    <TextBlock x:Name="TxtTopProcessus" FontFamily="Consolas" TextWrapping="Wrap"/>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>
                </TabItem>

                <!-- ===================== DEMARRAGE ===================== -->
                <TabItem x:Name="OngletDemarrage" Header="Démarrage">
                    <DockPanel Margin="12">
                        <TextBlock DockPanel.Dock="Top" Style="{StaticResource Note}" Text="Programmes lancés à l’ouverture de session. La désactivation utilise le même réglage que le Gestionnaire des tâches : rien n’est supprimé, l’élément peut être réactivé ici ou dans Paramètres, Applications, Démarrage. Sur la console en mode Xbox, Windows propose trois états par application : démarrer à l’ouverture de session (donc aussi en mode Xbox), démarrer seulement à la sortie vers le bureau, ou désactivée ; avec l’entrée au démarrage du mode Xbox, les applications ne démarrent qu’au premier passage par le bureau. Cet état intermédiaire se règle uniquement dans Paramètres : un élément affiché « Géré par Windows » n’est jamais modifié ici. Conseil : lanceurs de jeux à la sortie vers le bureau ou désactivés. Les applications du Microsoft Store se gèrent dans Paramètres. Effet à la prochaine ouverture de session."/>
                        <WrapPanel DockPanel.Dock="Bottom" Margin="0,10,0,0">
                            <Button x:Name="BtnDemarrageDesactiver" Style="{StaticResource BoutonPrincipal}" Content="Désactiver la sélection"/>
                            <Button x:Name="BtnDemarrageActiver" Content="Réactiver la sélection"/>
                            <Button x:Name="BtnDemarrageActualiser" Content="Actualiser"/>
                            <Button x:Name="BtnDemarrageParametres" Content="Paramètres de démarrage Windows"/>
                        </WrapPanel>
                        <DataGrid x:Name="GrilleDemarrage">
                            <DataGrid.Columns>
                                <DataGridTemplateColumn Header="" Width="40" CellTemplate="{StaticResource ModeleCase}"/>
                                <DataGridTextColumn Header="Programme" Binding="{Binding Nom}" IsReadOnly="True" Width="220"/>
                                <DataGridTextColumn Header="État" Binding="{Binding Etat}" IsReadOnly="True" Width="90"/>
                                <DataGridTextColumn Header="Emplacement" Binding="{Binding Source}" IsReadOnly="True" Width="230"/>
                                <DataGridTextColumn Header="Remarque" Binding="{Binding Avis}" IsReadOnly="True" Width="150"/>
                                <DataGridTextColumn Header="Commande" Binding="{Binding Chemin}" IsReadOnly="True" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                            </DataGrid.Columns>
                        </DataGrid>
                    </DockPanel>
                </TabItem>

                <!-- ===================== ARRIERE-PLAN ===================== -->
                <TabItem x:Name="OngletLogiciels" Header="Logiciels">
                    <TabControl Margin="12">
                        <TabItem Header="Logiciels installés">
                            <DockPanel Margin="10">
                                <TextBlock DockPanel.Dock="Top" Style="{StaticResource Note}" Text="Logiciels classiques installés, avec la mémoire utilisée en ce moment par leurs programmes. La désinstallation lance le désinstalleur de l’éditeur, un logiciel après l’autre : suivez chaque fenêtre. Les composants nécessaires (Xbox, ASUS / Armoury Crate, AMD, pilotes, bibliothèques Visual C++ et .NET, anti-triche) et vos lanceurs de jeux sont protégés et ne peuvent pas être désinstallés d’ici."/>
                                <WrapPanel DockPanel.Dock="Bottom" Margin="0,10,0,0">
                                    <Button x:Name="BtnLogicielsDesinstaller" Style="{StaticResource BoutonAttention}" Content="Désinstaller la sélection"/>
                                    <Button x:Name="BtnLogicielsActualiser" Content="Actualiser"/>
                                </WrapPanel>
                                <DataGrid x:Name="GrilleLogiciels">
                                    <DataGrid.Columns>
                                        <DataGridTemplateColumn Header="" Width="40" CellTemplate="{StaticResource ModeleCase}"/>
                                        <DataGridTextColumn Header="Logiciel" Binding="{Binding Nom}" IsReadOnly="True" Width="260" ElementStyle="{StaticResource TexteRetour}"/>
                                        <DataGridTextColumn Header="Éditeur" Binding="{Binding Description}" IsReadOnly="True" Width="180" ElementStyle="{StaticResource TexteRetour}"/>
                                        <DataGridTextColumn Header="Mémoire utilisée" Binding="{Binding Info}" IsReadOnly="True" Width="130"/>
                                        <DataGridTextColumn Header="Taille" Binding="{Binding Etat}" IsReadOnly="True" Width="90"/>
                                        <DataGridTextColumn Header="Avis" Binding="{Binding Avis}" IsReadOnly="True" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                    </DataGrid.Columns>
                                </DataGrid>
                            </DockPanel>
                        </TabItem>
                        <TabItem Header="Programmes en cours">
                            <DockPanel Margin="10">
                                <TextBlock DockPanel.Dock="Top" Style="{StaticResource Note}" Text="Programmes de votre session, ouverts ou tournant en arrière-plan, hors composants de Windows et hors services. Arrêter un programme ferme aussi ses fenêtres : enregistrez votre travail avant. L’effet dure jusqu’à la prochaine ouverture du programme ; pour un effet durable, désactivez-le dans l’onglet Démarrage."/>
                                <WrapPanel DockPanel.Dock="Bottom" Margin="0,10,0,0">
                                    <Button x:Name="BtnProcArreter" Style="{StaticResource BoutonAttention}" Content="Arrêter la sélection"/>
                                    <Button x:Name="BtnProcConserver" Content="Conserver en session (bascule)"/>
                                    <Button x:Name="BtnProcActualiser" Content="Actualiser"/>
                                </WrapPanel>
                                <DataGrid x:Name="GrilleProcessus">
                                    <DataGrid.Columns>
                                        <DataGridTemplateColumn Header="" Width="40" CellTemplate="{StaticResource ModeleCase}"/>
                                        <DataGridTextColumn Header="Programme" Binding="{Binding Nom}" IsReadOnly="True" Width="170"/>
                                        <DataGridTextColumn Header="Description" Binding="{Binding Description}" IsReadOnly="True" Width="200"/>
                                        <DataGridTextColumn Header="Mémoire" Binding="{Binding Info}" IsReadOnly="True" Width="150"/>
                                        <DataGridTextColumn Header="Fenêtre" Binding="{Binding Etat}" IsReadOnly="True" Width="100"/>
                                        <DataGridTextColumn Header="Remarque" Binding="{Binding Avis}" IsReadOnly="True" Width="130"/>
                                        <DataGridTextColumn Header="Emplacement" Binding="{Binding Chemin}" IsReadOnly="True" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                    </DataGrid.Columns>
                                </DataGrid>
                            </DockPanel>
                        </TabItem>
                        <TabItem Header="Services facultatifs">
                            <DockPanel Margin="10">
                                <TextBlock DockPanel.Dock="Top" Style="{StaticResource Note}" Text="Seuls des services Windows facultatifs sont proposés. La recherche n’a trouvé aucun gain mesuré (images par seconde, mémoire, autonomie) à désactiver des services sur une console portable : le gain attendu est de quelques Mo au mieux, et un service à démarrage manuel déjà arrêté ne rapporte rien. Les services Xbox, du Store, du compte Microsoft, du réseau et du son ne sont jamais proposés. Avant toute désactivation, la configuration d’origine est sauvegardée dans C:\ProgramData\OptimiseurPC et peut être restaurée avec le bouton Restaurer. Créez un point de restauration avant (onglet Maintenance)."/>
                                <WrapPanel DockPanel.Dock="Bottom" Margin="0,10,0,0">
                                    <Button x:Name="BtnSvcDesactiver" Style="{StaticResource BoutonPrincipal}" Content="Désactiver la sélection"/>
                                    <Button x:Name="BtnSvcRestaurer" Content="Restaurer la sélection"/>
                                    <Button x:Name="BtnSvcActualiser" Content="Actualiser"/>
                                </WrapPanel>
                                <DataGrid x:Name="GrilleServices">
                                    <DataGrid.Columns>
                                        <DataGridTemplateColumn Header="" Width="40" CellTemplate="{StaticResource ModeleCase}"/>
                                        <DataGridTextColumn Header="Service" Binding="{Binding Nom}" IsReadOnly="True" Width="260"/>
                                        <DataGridTextColumn Header="Nom interne" Binding="{Binding Id}" IsReadOnly="True" Width="120"/>
                                        <DataGridTextColumn Header="État" Binding="{Binding Etat}" IsReadOnly="True" Width="80"/>
                                        <DataGridTextColumn Header="Démarrage" Binding="{Binding Info}" IsReadOnly="True" Width="150"/>
                                        <DataGridTextColumn Header="Sauvegarde" Binding="{Binding Source}" IsReadOnly="True" Width="90"/>
                                        <DataGridTextColumn Header="Avis" Binding="{Binding Avis}" IsReadOnly="True" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                    </DataGrid.Columns>
                                </DataGrid>
                            </DockPanel>
                        </TabItem>
                        <TabItem Header="Applications préinstallées">
                            <DockPanel Margin="10">
                                <TextBlock DockPanel.Dock="Top" Style="{StaticResource Note}" Text="Applications fournies avec Windows, installées sur ce compte. La suppression ne concerne que le compte actuel. La plupart se réinstallent depuis le Microsoft Store, sauf mention contraire dans la colonne Avis et sauf si l’entreprise bloque le Store. En profil console, votre choix « ne garder qu’Edge » vise les applications de bureautique : l’application Xbox, la Game Bar, Gaming Services, le Store, la Sécurité Windows, WebView2 et les composants ASUS, AMD, Dolby et Realtek ne sont jamais proposés, car le Game Pass, le mode Xbox et le Command Center en dépendent. Supprimer Copilot ne retire pas Gaming Copilot, qui est un widget de la Game Bar. Les logiciels classiques se désinstallent depuis Paramètres, Applications installées."/>
                                <WrapPanel DockPanel.Dock="Bottom" Margin="0,10,0,0">
                                    <Button x:Name="BtnAppsSupprimer" Style="{StaticResource BoutonAttention}" Content="Supprimer la sélection"/>
                                    <Button x:Name="BtnAppsActualiser" Content="Actualiser"/>
                                    <Button x:Name="BtnAppsParametres" Content="Applications installées (Paramètres)"/>
                                </WrapPanel>
                                <DataGrid x:Name="GrilleApps">
                                    <DataGrid.Columns>
                                        <DataGridTemplateColumn Header="" Width="40" CellTemplate="{StaticResource ModeleCase}"/>
                                        <DataGridTextColumn Header="Application" Binding="{Binding Nom}" IsReadOnly="True" Width="260"/>
                                        <DataGridTextColumn Header="Paquet" Binding="{Binding Description}" IsReadOnly="True" Width="300"/>
                                        <DataGridTextColumn Header="Avis" Binding="{Binding Avis}" IsReadOnly="True" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                    </DataGrid.Columns>
                                </DataGrid>
                            </DockPanel>
                        </TabItem>
                        <TabItem Header="Applications Store en arrière-plan">
                            <StackPanel Margin="10">
                                <TextBlock Style="{StaticResource Note}" Text="Empêche les applications Windows du Microsoft Store (Météo, Courrier, Xbox, etc.) de fonctionner en arrière-plan, pour tous les utilisateurs du PC, via la stratégie Windows « Laisser les applications Windows s’exécuter en arrière-plan ». Les logiciels classiques installés hors Store ne sont pas concernés. Les applications empaquetées récentes (nouvel Outlook, nouveau Teams, Mobile connecté) pourraient l’être : non vérifié. Contrepartie indiquée par Microsoft : notifications et synchronisation des mails peuvent cesser lorsque l’application est fermée. Effet après redémarrage des applications ou du PC. Microsoft documente cette stratégie pour les éditions Pro, Entreprise et Éducation : sous Windows 11 Famille (cas de la ROG Xbox Ally X), elle peut rester sans effet. Sur un PC géré par l’entreprise, une stratégie de domaine peut remplacer ce réglage."/>
                                <TextBlock x:Name="TxtEtatArrierePlan" FontWeight="SemiBold" Margin="0,0,0,10" TextWrapping="Wrap"/>
                                <WrapPanel>
                                    <Button x:Name="BtnBloquerArrierePlan" Style="{StaticResource BoutonPrincipal}" Content="Bloquer l’arrière-plan"/>
                                    <Button x:Name="BtnRetablirArrierePlan" Content="Rétablir le réglage par défaut"/>
                                </WrapPanel>
                            </StackPanel>
                        </TabItem>
                    </TabControl>
                </TabItem>

                <!-- ===================== MAINTENANCE ===================== -->
                <TabItem x:Name="OngletMaintenance" Header="Maintenance">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel Margin="12,12,0,0">
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Point de restauration"/>
                                    <TextBlock Style="{StaticResource Note}" Text="À créer avant de modifier les services, le démarrage ou les applications. Nécessite que la protection du système soit activée sur le disque système."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnPointRestauration" Style="{StaticResource BoutonPrincipal}" Content="Créer un point de restauration"/>
                                        <Button x:Name="BtnActiverProtection" Content="Activer la protection du système"/>
                                        <Button x:Name="BtnRestaurationSysteme" Content="Ouvrir la restauration du système"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Réparation de Windows"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Ordre conseillé : 1. Réparer l’image Windows (DISM), 2. Vérifier les fichiers système (SFC). Chaque commande s’ouvre dans une fenêtre séparée et peut être longue ; ne fermez pas la fenêtre avant la fin. Le nettoyage des composants supprime les anciennes versions des mises à jour installées."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnDism" Content="1. Réparer l’image (DISM)"/>
                                        <Button x:Name="BtnSfc" Content="2. Vérifier les fichiers (SFC)"/>
                                        <Button x:Name="BtnDismNettoyage" Content="Nettoyer les composants (WinSxS)"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Disques"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Applique l’opération adaptée à chaque disque interne : TRIM pour un SSD, défragmentation pour un disque dur. Windows le fait déjà automatiquement chaque semaine par défaut ; une défragmentation de disque dur peut être longue."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnOptimiserDisques" Content="Optimiser les disques"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Mode d’alimentation"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Le mode Performances élevées augmente la consommation ; sur un portable, il réduit l’autonomie. Certains PC récents ne proposent que le mode Utilisation normale."/>
                                    <TextBlock x:Name="TxtNoteAlimentation" Foreground="#B42318" TextWrapping="Wrap" Margin="0,0,0,10" Visibility="Collapsed" Text="Profil console : la puissance de la ROG Xbox Ally se règle avec les modes Silencieux, Performances et Turbo d’Armoury Crate (bouton Command Center). Par précaution, les modes d’alimentation Windows ne sont pas modifiables ici."/>
                                    <WrapPanel>
                                        <ComboBox x:Name="ComboAlimentation" Width="340" Margin="0,0,8,8" VerticalContentAlignment="Center"/>
                                        <Button x:Name="BtnAppliquerAlimentation" Content="Appliquer"/>
                                        <Button x:Name="BtnAjouterPerformances" Content="Ajouter le mode Performances élevées"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Divers"/>
                                    <WrapPanel>
                                        <Button x:Name="BtnDns" Content="Vider le cache DNS"/>
                                        <Button x:Name="BtnEffetsVisuels" Content="Effets visuels (options de performances)"/>
                                        <Button x:Name="BtnOuvrirJournal" Content="Ouvrir le dossier du journal"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Tout rétablir comme avant l’Optimiseur"/>
                                    <TextBlock Style="{StaticResource Note}" Text="Annule en une fois ce que l’Optimiseur a modifié et sait restaurer grâce à ses sauvegardes : réglages console, services, programmes au démarrage qu’il a désactivés, blocage des applications en arrière-plan, protection « Intégrité de la mémoire », et les réglages des autres onglets (bouton d’alimentation, etc.). La liste exacte est affichée avant confirmation. Ne sont pas concernés : fichiers supprimés, applications désinstallées, réglages faits à la main dans Armoury Crate ou AMD Software."/>
                                    <WrapPanel>
                                        <Button x:Name="BtnToutRetablir" Style="{StaticResource BoutonAttention}" Content="Tout rétablir"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
                            <!--@@XAML_CARTES_MAINTENANCE@@-->
                        </StackPanel>
                    </ScrollViewer>
                </TabItem>
            </TabControl>

            <GridSplitter Grid.Row="1" HorizontalAlignment="Stretch" VerticalAlignment="Stretch" Background="Transparent" ResizeDirection="Rows"/>

            <DockPanel Grid.Row="2">
                <TextBlock DockPanel.Dock="Top" Text="Journal" FontWeight="SemiBold" Margin="0,0,0,4"/>
                <TextBox x:Name="TxtJournal" IsReadOnly="True" FontFamily="Consolas" FontSize="12" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap" Background="#0B1220" Foreground="#D1D5DB" BorderThickness="0" Padding="8"/>
            </DockPanel>
        </Grid>
    </DockPanel>
</Window>
'@

# =============================================================================
# 6. Fonctions de l'interface (exécutées dans le fil de l'interface)
# =============================================================================
function Write-Journal {
    param([string]$Message)
    $ligne = '[{0:HH:mm:ss}] {1}' -f (Get-Date), $Message
    if ($script:UI -and $script:UI.TxtJournal) {
        $script:UI.TxtJournal.AppendText($ligne + [Environment]::NewLine)
        $script:UI.TxtJournal.ScrollToEnd()
    }
    try {
        [IO.File]::AppendAllText($script:FichierJournal, ('{0:yyyy-MM-dd} {1}{2}' -f (Get-Date), $ligne, [Environment]::NewLine), [Text.Encoding]::UTF8)
    } catch { }
}

function Set-Statut {
    param([string]$Texte)
    $script:UI.TxtStatut.Text = $Texte
}

function Show-Message {
    param([string]$Texte, [switch]$Avertissement)
    $image = [System.Windows.MessageBoxImage]::Information
    if ($Avertissement) { $image = [System.Windows.MessageBoxImage]::Warning }
    [void][System.Windows.MessageBox]::Show($script:Fenetre, $Texte, 'Optimiseur PC', [System.Windows.MessageBoxButton]::OK, $image)
}

function Confirm-Action {
    param([string]$Texte)
    $r = [System.Windows.MessageBox]::Show($script:Fenetre, $Texte, 'Confirmation', [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Question)
    return ($r -eq [System.Windows.MessageBoxResult]::Yes)
}

function Invoke-Securise {
    param([scriptblock]$Action)
    $script:Fenetre.Cursor = [System.Windows.Input.Cursors]::Wait
    try {
        & $Action
    } catch {
        Write-Journal ('Erreur : ' + $_.Exception.Message)
        [void][System.Windows.MessageBox]::Show($script:Fenetre, $_.Exception.Message, 'Optimiseur PC', [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error)
    } finally {
        $script:Fenetre.Cursor = $null
    }
}

function Set-PressePapiers {
    param([string]$Texte)
    for ($essai = 1; $essai -le 3; $essai++) {
        try { [System.Windows.Clipboard]::SetText($Texte); return } catch { Start-Sleep -Milliseconds 150 }
    }
    throw 'Le presse-papiers est occupé par une autre application. Réessayez dans un instant.'
}

function Get-Selection {
    param($Grille)
    return @($Grille.ItemsSource | Where-Object { $_.Selection })
}

function Set-Occupe {
    param([bool]$Occupe, [string]$Nom = '')
    if ($Occupe) {
        $script:UI.BarProgression.Visibility = [System.Windows.Visibility]::Visible
        $script:UI.BarProgression.IsIndeterminate = $true
        $script:UI.BtnAnnuler.Visibility = [System.Windows.Visibility]::Visible
        Set-Statut ('En cours : ' + $Nom)
    } else {
        $script:UI.BarProgression.IsIndeterminate = $false
        $script:UI.BarProgression.Visibility = [System.Windows.Visibility]::Hidden
        $script:UI.BtnAnnuler.Visibility = [System.Windows.Visibility]::Collapsed
        Set-Statut 'Prêt.'
    }
}

# Lance du code dans un fil séparé pour que la fenêtre reste réactive
function Start-Tache {
    param([string]$Nom, [string]$Code, [hashtable]$Entree = @{}, [scriptblock]$ALaFin = $null)
    if ($script:Tache) {
        Show-Message ('Une tâche est déjà en cours : {0}. Patientez jusqu’’à la fin.' -f $script:Tache.Nom) -Avertissement
        return $false
    }
    $Sync.Resultat = $null
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    try { $iss.ExecutionPolicy = [Microsoft.PowerShell.ExecutionPolicy]::Bypass } catch { }
    $rs = [runspacefactory]::CreateRunspace($iss)
    $rs.ApartmentState = [Threading.ApartmentState]::STA
    $rs.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $Sync)
    $rs.SessionStateProxy.SetVariable('Entree', $Entree)
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($CodeCommun + [Environment]::NewLine + $Code)
    $handle = $ps.BeginInvoke()
    $script:Tache = @{ Nom = $Nom; PS = $ps; RS = $rs; Handle = $handle; ALaFin = $ALaFin; Debut = Get-Date }
    Set-Occupe -Occupe $true -Nom $Nom
    Write-Journal ('Début : ' + $Nom)
    return $true
}

function Receive-FileMessages {
    $msg = $null
    while ($Sync.File.TryDequeue([ref]$msg)) { Write-Journal $msg }
}

function Complete-Tache {
    $t = $script:Tache
    $script:Tache = $null
    $annulee = $false
    try {
        [void]$t.PS.EndInvoke($t.Handle)
    } catch [System.Management.Automation.PipelineStoppedException] {
        $annulee = $true
    } catch {
        if ($_.Exception.InnerException -is [System.Management.Automation.PipelineStoppedException]) { $annulee = $true }
        else { Write-Journal ('Erreur : ' + $_.Exception.Message) }
    }
    $n = 0
    foreach ($e in $t.PS.Streams.Error) {
        $n++
        if ($n -le 15) { Write-Journal ('Avertissement : ' + $e.Exception.Message) }
    }
    if ($n -gt 15) { Write-Journal ('... {0} avertissement(s) supplémentaire(s) non affiché(s).' -f ($n - 15)) }
    try { $t.PS.Dispose(); $t.RS.Close(); $t.RS.Dispose() } catch { }
    Receive-FileMessages
    $duree = [int]((Get-Date) - $t.Debut).TotalSeconds
    if ($annulee) { Write-Journal ('Tâche annulée : {0} ({1} s)' -f $t.Nom, $duree) }
    else { Write-Journal ('Fin : {0} ({1} s)' -f $t.Nom, $duree) }
    Set-Occupe -Occupe $false
    if ($t.ALaFin -and (-not $annulee)) {
        try { & $t.ALaFin } catch { Write-Journal ('Erreur : ' + $_.Exception.Message) }
    }
}

# Met un bloc en attente : il est exécuté dès qu'aucune tâche de fond n'est en cours.
# À utiliser pour lancer une tâche (Start-Tache) sans risquer le message « une tâche est déjà en cours ».
function Add-TacheEnAttente {
    param([scriptblock]$Bloc)
    if ($Bloc) { [void]$script:TachesEnAttente.Add($Bloc) }
}

# Exécute une seule fois le bloc de chargement d'un onglet principal (clé = x:Name de l'onglet)
function Invoke-InitOnglet {
    param([string]$Nom)
    if ((-not $Nom) -or $script:OngletsCharges.ContainsKey($Nom)) { return }
    $script:OngletsCharges[$Nom] = $true
    $bloc = $script:InitOnglets[$Nom]
    if (-not $bloc) { return }
    $script:Fenetre.Cursor = [System.Windows.Input.Cursors]::Wait
    try { & $bloc } catch { Write-Journal ('Chargement de l’’onglet impossible ({0}) : {1}' -f $Nom, $_.Exception.Message) }
    finally { $script:Fenetre.Cursor = $null }
}

function Start-Console {
    param([string]$Titre, [string]$Commande)
    $cmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $arguments = '/k title {0} & {1} & echo. & echo Termine. Vous pouvez fermer cette fenetre.' -f $Titre, $Commande
    Start-Process -FilePath $cmd -ArgumentList $arguments
    Write-Journal ('Fenêtre ouverte : ' + $Commande)
}

# ---------- Tableau de bord ----------
function Update-AffichageMemoire {
    $m = Get-InfoMemoire
    $pct = 0
    if ($m.TotalMo -gt 0) { $pct = 100 * $m.UtiliseeMo / $m.TotalMo }
    $script:UI.BarRam.Value = $pct
    $script:UI.BarRamDetail.Value = $pct
    $resume = "Utilisée : {0} sur {1} ({2:N0} %)`nDisponible : {3}" -f (Format-Taille ($m.UtiliseeMo * 1MB)), (Format-Taille ($m.TotalMo * 1MB)), $pct, (Format-Taille ($m.DisponibleMo * 1MB))
    $script:UI.TxtRam.Text = $resume
    $detail = $resume
    if ($null -ne $m.EnAttenteMo) {
        $detail += ("`n  dont cache en attente (déjà disponible pour les jeux) : {0}`n  dont mémoire libre (hors cache) : {1}`nMémoire modifiée (à écrire sur le disque) : {2}" -f (Format-Taille ($m.EnAttenteMo * 1MB)), (Format-Taille ($m.LibreMo * 1MB)), (Format-Taille ($m.ModifieeMo * 1MB)))
    }
    if (($null -ne $m.EngageeMo) -and ($null -ne $m.LimiteEngagementMo) -and ($m.LimiteEngagementMo -gt 0)) {
        $pctEngage = 100 * $m.EngageeMo / $m.LimiteEngagementMo
        $detail += ("`nMémoire engagée : {0} sur une limite de {1} ({2:N0} %)" -f (Format-Taille ($m.EngageeMo * 1MB)), (Format-Taille ($m.LimiteEngagementMo * 1MB)), $pctEngage)
        if ($pctEngage -ge 90) { $detail += "`n  Attention : au-delà de 90 %, fermez des programmes ; ne désactivez jamais le fichier d'échange." }
    }
    if ($null -ne $m.LecturesPages) { $detail += ("`nLectures de pages sur le disque : {0:N0} par seconde" -f $m.LecturesPages) }
    $script:UI.TxtRamDetail.Text = $detail
    $top = @(Get-Process -ErrorAction SilentlyContinue | Sort-Object -Property WorkingSet64 -Descending | Select-Object -First 10)
    $script:UI.TxtTopProcessus.Text = (($top | ForEach-Object { '{0,-34} {1,12}' -f $_.ProcessName, (Format-Taille $_.WorkingSet64) }) -join [Environment]::NewLine)
}

function Update-TableauDeBord {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $cpu = Get-CimInstance -ClassName Win32_Processor | Select-Object -First 1
    $cv = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $versionAff = [Microsoft.Win32.Registry]::GetValue($cv, 'DisplayVersion', '')
    $build = [Microsoft.Win32.Registry]::GetValue($cv, 'CurrentBuild', '')
    $ubr = [Microsoft.Win32.Registry]::GetValue($cv, 'UBR', $null)
    if ($null -ne $ubr) { $build = '{0}.{1}' -f $build, $ubr }
    $duree = (Get-Date) - $os.LastBootUpTime
    $lignes = @(
        [string]$os.Caption,
        ('Version {0} - build {1}' -f $versionAff, $build),
        ('Processeur : {0}' -f (([string]$cpu.Name) -replace '\s+', ' ').Trim()),
        ('Nom du PC : {0}' -f $env:COMPUTERNAME),
        ('Allumé depuis : {0} j {1} h {2} min' -f $duree.Days, $duree.Hours, $duree.Minutes)
    )
    if ($duree.TotalDays -ge 7) {
        $lignes += 'Conseil : le PC n’’a pas redémarré depuis plus de 7 jours. Utilisez Redémarrer (et non Arrêter).'
    }
    $script:UI.TxtSysteme.Text = $lignes -join [Environment]::NewLine
    Update-AffichageMemoire
    $disque = Get-CimInstance -ClassName Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $env:SystemDrive)
    if ($disque -and $disque.Size) {
        $taille = [double]$disque.Size
        $libre = [double]$disque.FreeSpace
        $pct = 100 * ($taille - $libre) / $taille
        $script:UI.BarDisque.Value = $pct
        $script:UI.TxtDisque.Text = ("Lecteur {0}`nLibre : {1} sur {2}`nOccupé : {3:N0} %" -f $env:SystemDrive, (Format-Taille $libre), (Format-Taille $taille), $pct)
    }
}

# ---------- Nettoyage ----------
function Initialize-GrilleNettoyage {
    $parDefaut = @('TempUtilisateur', 'TempWindows', 'WindowsUpdate', 'Optimisation', 'Rapports', 'Miniatures')
    if ($script:AutreCompte) { $parDefaut = @($parDefaut | Where-Object { $script:ClesProfil -notcontains $_ }) }
    $items = foreach ($c in (Get-CiblesNettoyage)) {
        $i = New-Object OptimiseurPC.Item
        $i.Id = $c.Cle
        $i.Nom = $c.Nom
        $i.Description = $c.Description
        if ($script:AutreCompte -and ($script:ClesProfil -contains $c.Cle)) {
            $i.Description = ('[Profil du compte {0}, pas le vôtre] ' -f $script:CompteAdmin) + $c.Description
        }
        $i.Info = '-'
        if ($c.ALaDemande) { $i.Source = 'À la demande' } else { $i.Source = 'Courant' }
        $i.Selection = ($parDefaut -contains $c.Cle)
        $i
    }
    $script:UI.GrilleNettoyage.ItemsSource = @($items)
}

# ---------- Démarrage ----------
function Get-ValeursRun {
    param([Microsoft.Win32.RegistryKey]$Racine, [string]$SousCle)
    $res = @{}
    $k = $null
    try { $k = $Racine.OpenSubKey($SousCle, $false) } catch { }
    if ($k) {
        foreach ($n in $k.GetValueNames()) {
            if ($n) { $res[$n] = [string]$k.GetValue($n) }
        }
        $k.Close()
    }
    return $res
}

function Test-DemarrageActif {
    param([string]$CleApprouve, [string]$Nom)
    $v = $null
    try { $v = [Microsoft.Win32.Registry]::GetValue($CleApprouve, $Nom, $null) } catch { }
    if (($v -is [byte[]]) -and ($v.Length -gt 0)) { return (($v[0] -band 1) -eq 0) }
    return $true
}

# Octet 0 de StartupApproved : 02 ou 06 = activé, 03 ou 07 = désactivé (format du Gestionnaire des tâches).
# Toute autre valeur est affichée telle quelle et jamais modifiée : Windows 11 connaît un troisième état en mode
# Xbox (« démarrer à la sortie vers le bureau ») dont le stockage n'est pas documenté.
function Get-EtatDemarrage {
    param([string]$CleApprouve, [string]$Nom)
    $v = $null
    try { $v = [Microsoft.Win32.Registry]::GetValue($CleApprouve, $Nom, $null) } catch { }
    if (($v -is [byte[]]) -and ($v.Length -gt 0)) {
        $premier = [int]$v[0]
        if (@(2, 6) -contains $premier) { return 'Activé' }
        if (@(3, 7) -contains $premier) { return 'Désactivé' }
        return ('Géré par Windows ({0:X2})' -f $premier)
    }
    return 'Activé'
}

function Get-ElementsDemarrage {
    $liste = New-Object System.Collections.Generic.List[object]
    $hkcu = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $hklm = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $sources = @(
        @{ Racine = [Microsoft.Win32.Registry]::CurrentUser;  SousCle = 'Software\Microsoft\Windows\CurrentVersion\Run';             Approuve = "$hkcu\Run";   Libelle = 'Registre - utilisateur' },
        @{ Racine = [Microsoft.Win32.Registry]::LocalMachine; SousCle = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run';             Approuve = "$hklm\Run";   Libelle = 'Registre - tous les utilisateurs' },
        @{ Racine = [Microsoft.Win32.Registry]::LocalMachine; SousCle = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approuve = "$hklm\Run32"; Libelle = 'Registre 32 bits - tous les utilisateurs' }
    )
    foreach ($s in $sources) {
        $valeurs = Get-ValeursRun -Racine $s.Racine -SousCle $s.SousCle
        foreach ($nom in @($valeurs.Keys | Sort-Object)) {
            $item = New-Object OptimiseurPC.Item
            $item.Nom = $nom
            $item.Id = $nom
            $item.Chemin = $valeurs[$nom]
            $item.Source = $s.Libelle
            $item.Cle = $s.Approuve
            if (($item.Chemin + ' ' + $item.Nom) -match $script:MotifCheminsProteges) { $item.Avis = 'Protégé (console)' } else { $item.Avis = '' }
            $item.Etat = Get-EtatDemarrage -CleApprouve $s.Approuve -Nom $nom
            if (($item.Etat -like 'Géré*') -and (-not $item.Avis)) { $item.Avis = 'Lecture seule' }
            $liste.Add($item)
        }
    }
    $dossiers = @(
        @{ Chemin = [Environment]::GetFolderPath('Startup');       Approuve = "$hkcu\StartupFolder"; Libelle = 'Dossier Démarrage - utilisateur' },
        @{ Chemin = [Environment]::GetFolderPath('CommonStartup'); Approuve = "$hklm\StartupFolder"; Libelle = 'Dossier Démarrage - tous les utilisateurs' }
    )
    foreach ($d in $dossiers) {
        if ((-not $d.Chemin) -or (-not (Test-Path -LiteralPath $d.Chemin))) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $d.Chemin -File -Force -ErrorAction SilentlyContinue)) {
            if ($f.Name -ieq 'desktop.ini') { continue }
            $item = New-Object OptimiseurPC.Item
            $item.Nom = $f.BaseName
            $item.Id = $f.Name
            $item.Chemin = $f.FullName
            $item.Source = $d.Libelle
            $item.Cle = $d.Approuve
            if (($item.Chemin + ' ' + $item.Nom) -match $script:MotifCheminsProteges) { $item.Avis = 'Protégé (console)' } else { $item.Avis = '' }
            $item.Etat = Get-EtatDemarrage -CleApprouve $d.Approuve -Nom $f.Name
            if (($item.Etat -like 'Géré*') -and (-not $item.Avis)) { $item.Avis = 'Lecture seule' }
            $liste.Add($item)
        }
    }
    return $liste.ToArray()
}

# Même format que le Gestionnaire des tâches : octet 0 = 02 (activé) ou 03 (désactivé)
function Set-EtatDemarrage {
    param($Element, [bool]$Actif)
    $octets = New-Object byte[] 12
    if ($Actif) {
        $octets[0] = 2
    } else {
        $octets[0] = 3
        $horodatage = [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc())
        [Array]::Copy($horodatage, 0, $octets, 4, 8)
    }
    [Microsoft.Win32.Registry]::SetValue($Element.Cle, $Element.Id, $octets, [Microsoft.Win32.RegistryValueKind]::Binary)
}

function Read-SauvegardeDemarrage {
    $liste = @()
    if (Test-Path -LiteralPath $script:FichierSauvegardeDemarrage) {
        try {
            foreach ($e in ((Get-Content -LiteralPath $script:FichierSauvegardeDemarrage -Raw -Encoding UTF8) | ConvertFrom-Json)) {
                if ($e -and $e.Cle -and $e.Id) { $liste += @{ Cle = [string]$e.Cle; Id = [string]$e.Id; Nom = [string]$e.Nom } }
            }
        } catch { Write-Journal ('Suivi des programmes au démarrage illisible : ' + $_.Exception.Message) }
    }
    return @($liste)
}

function Save-SauvegardeDemarrage {
    param([array]$Liste)
    [IO.File]::WriteAllText($script:FichierSauvegardeDemarrage, (ConvertTo-Json -InputObject @($Liste) -Depth 4), [Text.Encoding]::UTF8)
}

function Update-GrilleDemarrage {
    $script:UI.GrilleDemarrage.ItemsSource = @(Get-ElementsDemarrage)
}

# ---------- Programmes en cours ----------
function Get-ProgrammesEnCours {
    $windir = $env:SystemRoot.TrimEnd('\') + '\'
    $groupes = @{}
    # Seuls les programmes de la session ouverte sont proposés ; les processus de services sont exclus
    $session = (Get-Process -Id $PID).SessionId
    $pidsServices = @{}
    foreach ($s in @(Get-CimInstance -ClassName Win32_Service -Filter "State='Running'" -ErrorAction SilentlyContinue)) {
        if ($s.ProcessId) { $pidsServices[[int]$s.ProcessId] = $true }
    }
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        if ($p.Id -le 4 -or $p.Id -eq $PID) { continue }
        if ($p.SessionId -ne $session) { continue }
        if ($pidsServices.ContainsKey($p.Id)) { continue }
        if ($script:ProcessusProteges -contains $p.ProcessName) { continue }
        $chemin = $null
        try { $chemin = $p.Path } catch { }
        if (-not $chemin) { continue }
        if ($chemin.StartsWith($windir, [StringComparison]::OrdinalIgnoreCase)) { continue }
        # Xbox, Game Bar, ASUS / Armoury Crate, AMD, audio, anti-triche : jamais proposés à l'arrêt
        if ($chemin -match $script:MotifCheminsProteges) { continue }
        if (-not $groupes.ContainsKey($chemin)) {
            $desc = $null
            try { $desc = $p.Description } catch { }
            $groupes[$chemin] = @{ Nom = $p.ProcessName; Description = $desc; Octets = [long]0; Ids = New-Object System.Collections.Generic.List[int]; Fenetre = $false }
        }
        $groupes[$chemin].Octets += $p.WorkingSet64
        $groupes[$chemin].Ids.Add($p.Id)
        try { if ($p.MainWindowHandle -ne [IntPtr]::Zero) { $groupes[$chemin].Fenetre = $true } } catch { }
    }
    $items = foreach ($chemin in $groupes.Keys) {
        $g = $groupes[$chemin]
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $g.Nom
        $item.Description = $g.Description
        $item.Valeur = [double]$g.Octets / 1MB
        if ($g.Ids.Count -gt 1) { $item.Info = '{0} ({1} processus)' -f (Format-Taille $g.Octets), $g.Ids.Count }
        else { $item.Info = Format-Taille $g.Octets }
        $item.Chemin = $chemin
        $item.Id = ($g.Ids -join ',')
        if ($g.Fenetre) { $item.Etat = 'Ouverte' } else { $item.Etat = 'Arrière-plan' }
        if ($chemin -match $script:MotifLanceurs) { $item.Avis = 'Lanceur de jeux' } else { $item.Avis = '' }
        $item
    }
    return @($items | Sort-Object -Property Valeur -Descending)
}

function Update-GrilleProcessus {
    $conserves = @(Read-SessionConserves)
    $items = @(Get-ProgrammesEnCours)
    foreach ($i in $items) {
        if ((-not $i.Avis) -and ($conserves -contains ([string]$i.Chemin).ToLowerInvariant())) { $i.Avis = 'Conservé en session' }
    }
    $script:UI.GrilleProcessus.ItemsSource = $items
}

# ---------- Services ----------
function Get-TexteDemarrageService {
    param([hashtable]$Conf)
    switch ($Conf.Start) {
        2 { if ($Conf.Delayed -eq 1) { return 'Automatique (différé)' } else { return 'Automatique' } }
        3 { return 'Manuel' }
        4 { return 'Désactivé' }
    }
    return 'Inconnu'
}

function Update-GrilleServices {
    $sauvegarde = Read-SauvegardeServices -Fichier $script:FichierSauvegardeServices
    if ($script:ModeConsole) { $definitions = @($script:ServicesConsole) } else { $definitions = @($script:ServicesOptionnels) }
    # Services modifiés auparavant mais absents de la liste actuelle : affichés pour pouvoir les restaurer
    $nomsListes = @($definitions | ForEach-Object { $_.Nom })
    foreach ($nomSauve in @($sauvegarde.Keys)) {
        if ($nomsListes -notcontains $nomSauve) { $definitions += @{ Nom = $nomSauve; Avis = 'Modifié auparavant : à restaurer' } }
    }
    $items = foreach ($def in $definitions) {
        $svc = Get-Service -Name $def.Nom -ErrorAction SilentlyContinue
        if (-not $svc) { continue }
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $svc.DisplayName
        $item.Id = $def.Nom
        if ($svc.Status -eq 'Running') { $item.Etat = 'En cours' } else { $item.Etat = 'Arrêté' }
        $item.Info = Get-TexteDemarrageService -Conf (Get-ConfigDemarrageService -Nom $def.Nom)
        $item.Avis = $def.Avis
        if ($sauvegarde.ContainsKey($def.Nom)) { $item.Source = 'Oui' } else { $item.Source = '' }
        $item
    }
    $script:UI.GrilleServices.ItemsSource = @($items)
}

# ---------- Applications préinstallées ----------
function Update-GrilleApps {
    $installees = @(Get-AppxPackage -ErrorAction SilentlyContinue)
    # Liste à proposer : liste générale, complétée et ajustée par le profil console
    $liste = [ordered]@{}
    foreach ($k in $script:AppsPreinstallees.Keys) {
        $v = $script:AppsPreinstallees[$k]
        $liste[$k] = @($v[0], $v[1], ($script:ModeConsole -and ([string]$v[1]).StartsWith('Sans impact')))
    }
    if ($script:ModeConsole) {
        foreach ($k in $script:AppsConsole.Keys) { $liste[$k] = $script:AppsConsole[$k] }
    }
    $items = foreach ($nomPaquet in $liste.Keys) {
        # Profil console : Xbox, Game Bar, Gaming Services, ASUS, AMD... jamais proposés
        if ($script:ModeConsole -and ($nomPaquet -match $script:MotifAppsProtegees)) { continue }
        $pkg = $installees | Where-Object { $_.Name -eq $nomPaquet } | Select-Object -First 1
        if (-not $pkg) { continue }
        $infos = $liste[$nomPaquet]
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $infos[0]
        $item.Avis = $infos[1]
        $item.Selection = [bool]$infos[2]
        $item.Description = $nomPaquet
        $item.Id = $pkg.PackageFullName
        $item
    }
    $script:UI.GrilleApps.ItemsSource = @($items)
}

# ---------- Applications Store en arrière-plan ----------
function Update-EtatArrierePlan {
    $v = $null
    try { $v = [Microsoft.Win32.Registry]::GetValue($script:CleConfidentialite, 'LetAppsRunInBackground', $null) } catch { }
    if ($v -eq 2) { $texte = 'État actuel : arrière-plan bloqué pour toutes les applications du Store (stratégie active).' }
    elseif ($v -eq 1) { $texte = 'État actuel : arrière-plan autorisé de force (stratégie active).' }
    else { $texte = 'État actuel : réglage par défaut, chaque application se règle dans Paramètres.' }
    # Profil console : la Game Bar héberge le Command Center d'Armoury Crate et les points d'entrée du mode Xbox.
    # Un blocage global pourrait les toucher (risque plausible, non démontré) : il n'est donc plus proposé.
    if ($script:ModeConsole) {
        $script:UI.BtnBloquerArrierePlan.IsEnabled = $false
        $texte += "`nProfil console : le blocage global n'est pas proposé, car il pourrait toucher la Game Bar (Command Center d'Armoury Crate, mode Xbox) et l'application Xbox."
        if ($v -eq 2) { $texte += "`nUn blocage est actif : s'il vient d'une version précédente de l'Optimiseur, utilisez « Rétablir le réglage par défaut »." }
    } else {
        $script:UI.BtnBloquerArrierePlan.IsEnabled = $true
    }
    $script:UI.TxtEtatArrierePlan.Text = $texte
}

# ---------- Alimentation ----------
function Get-PlansAlimentation {
    $plans = @()
    try {
        $plans = @(Get-CimInstance -Namespace 'root\cimv2\power' -ClassName Win32_PowerPlan -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{ Guid = ($_.InstanceID -replace '^.*\{(.*)\}.*$', '$1'); Nom = [string]$_.ElementName; Actif = [bool]$_.IsActive }
        })
    } catch { $plans = @() }
    if ($plans.Count -eq 0) {
        foreach ($l in @(& powercfg.exe /list)) {
            if ($l -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s+\((.+?)\)(\s*\*)?') {
                $plans += [pscustomobject]@{ Guid = $matches[1]; Nom = $matches[2]; Actif = [bool]$matches[3] }
            }
        }
    }
    return $plans
}

function Update-ListeAlimentation {
    $script:UI.ComboAlimentation.Items.Clear()
    foreach ($p in @(Get-PlansAlimentation)) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        if ($p.Actif) { $ci.Content = $p.Nom + '   (actif)' } else { $ci.Content = $p.Nom }
        $ci.Tag = $p.Guid
        [void]$script:UI.ComboAlimentation.Items.Add($ci)
        if ($p.Actif) { $script:UI.ComboAlimentation.SelectedItem = $ci }
    }
}

# ---------- Registre : lecture, écriture, sauvegarde des réglages ----------
function Split-CleRegistre {
    param([string]$Cle)
    if ($Cle.StartsWith('HKEY_LOCAL_MACHINE\')) { return @([Microsoft.Win32.Registry]::LocalMachine, $Cle.Substring(19)) }
    if ($Cle.StartsWith('HKEY_CURRENT_USER\')) { return @([Microsoft.Win32.Registry]::CurrentUser, $Cle.Substring(18)) }
    throw ('Racine de registre non prise en charge : ' + $Cle)
}

function Get-ValeurRegistre {
    param([string]$Cle, [string]$Nom)
    $parties = Split-CleRegistre $Cle
    $k = $parties[0].OpenSubKey($parties[1], $false)
    if (-not $k) { return @{ Existe = $false; Valeur = $null; Type = $null } }
    try {
        if (@($k.GetValueNames()) -notcontains $Nom) { return @{ Existe = $false; Valeur = $null; Type = $null } }
        return @{ Existe = $true; Valeur = $k.GetValue($Nom, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames); Type = [string]$k.GetValueKind($Nom) }
    } finally { $k.Close() }
}

function Set-ValeurRegistre {
    param([string]$Cle, [string]$Nom, [string]$Type, $Valeur)
    $genre = [Microsoft.Win32.RegistryValueKind]$Type
    if ($genre -eq [Microsoft.Win32.RegistryValueKind]::DWord) { $Valeur = [int]$Valeur }
    elseif ($genre -eq [Microsoft.Win32.RegistryValueKind]::QWord) { $Valeur = [long]$Valeur }
    elseif ($genre -eq [Microsoft.Win32.RegistryValueKind]::String -or $genre -eq [Microsoft.Win32.RegistryValueKind]::ExpandString) { $Valeur = [string]$Valeur }
    [Microsoft.Win32.Registry]::SetValue($Cle, $Nom, $Valeur, $genre)
}

function Remove-ValeurRegistre {
    param([string]$Cle, [string]$Nom)
    $parties = Split-CleRegistre $Cle
    $k = $parties[0].OpenSubKey($parties[1], $true)
    if ($k) { try { $k.DeleteValue($Nom, $false) } finally { $k.Close() } }
}

function Read-SauvegardeReglages {
    $h = @{}
    if (Test-Path -LiteralPath $script:FichierSauvegardeReglages) {
        try {
            $obj = (Get-Content -LiteralPath $script:FichierSauvegardeReglages -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($obj) {
                foreach ($p in $obj.PSObject.Properties) {
                    $h[$p.Name] = @(@($p.Value) | ForEach-Object { @{ Cle = [string]$_.Cle; Nom = [string]$_.Nom; Existe = [bool]$_.Existe; Valeur = $_.Valeur; Type = [string]$_.Type } })
                }
            }
        } catch { Write-Journal ('Sauvegarde des réglages illisible : ' + $_.Exception.Message) }
    }
    return $h
}

function Save-SauvegardeReglages {
    param([hashtable]$Sauvegarde)
    ($Sauvegarde | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $script:FichierSauvegardeReglages -Encoding UTF8
}

function Test-ReglageApplique {
    param([hashtable]$Reglage)
    foreach ($v in $Reglage.Valeurs) {
        $actuel = Get-ValeurRegistre -Cle $v.Cle -Nom $v.Nom
        if ((-not $actuel.Existe) -or ([string]$actuel.Valeur -ne [string]$v.Valeur)) { return $false }
    }
    return $true
}

function Invoke-AppliquerReglage {
    param([hashtable]$Reglage)
    $sauvegarde = Read-SauvegardeReglages
    if (-not $sauvegarde.ContainsKey($Reglage.Id)) {
        $origine = @(foreach ($v in $Reglage.Valeurs) {
            $a = Get-ValeurRegistre -Cle $v.Cle -Nom $v.Nom
            @{ Cle = $v.Cle; Nom = $v.Nom; Existe = $a.Existe; Valeur = $a.Valeur; Type = $a.Type }
        })
        $sauvegarde[$Reglage.Id] = $origine
        Save-SauvegardeReglages -Sauvegarde $sauvegarde
    }
    foreach ($v in $Reglage.Valeurs) { Set-ValeurRegistre -Cle $v.Cle -Nom $v.Nom -Type $v.Type -Valeur $v.Valeur }
    Write-Journal ('Réglage appliqué : ' + $Reglage.Nom)
}

function Invoke-RestaurerReglage {
    param([hashtable]$Reglage)
    $sauvegarde = Read-SauvegardeReglages
    if (-not $sauvegarde.ContainsKey($Reglage.Id)) { Write-Journal ('Aucune sauvegarde pour : ' + $Reglage.Nom); return }
    foreach ($o in @($sauvegarde[$Reglage.Id])) {
        if ($o.Existe -and $o.Type) { Set-ValeurRegistre -Cle $o.Cle -Nom $o.Nom -Type $o.Type -Valeur $o.Valeur }
        else { Remove-ValeurRegistre -Cle $o.Cle -Nom $o.Nom }
    }
    $sauvegarde.Remove($Reglage.Id)
    Save-SauvegardeReglages -Sauvegarde $sauvegarde
    Write-Journal ('Réglage restauré : ' + $Reglage.Nom)
}

function Update-GrilleReglages {
    $sauvegarde = Read-SauvegardeReglages
    $items = foreach ($r in $script:ReglagesConsole) {
        $item = New-Object OptimiseurPC.Item
        $item.Id = $r.Id
        $item.Nom = $r.Nom
        $item.Description = $r.Description
        if ($script:AutreCompte -and (@($r.Valeurs | Where-Object { $_.Cle.StartsWith('HKEY_CURRENT_USER\') }).Count -gt 0)) {
            $item.Description = ('[Concerne le compte {0}] ' -f $script:CompteAdmin) + $r.Description
        }
        $item.Avis = $r.Avis
        $applique = Test-ReglageApplique -Reglage $r
        if ($applique) { $item.Etat = 'Appliqué' } else { $item.Etat = 'Non appliqué' }
        if ($sauvegarde.ContainsKey($r.Id)) { $item.Etat += ' (restaurable)' }
        $item.Selection = ([bool]$r.Defaut -and (-not $applique))
        $item
    }
    $script:UI.GrilleReglages.ItemsSource = @($items)
}

function Get-ReglageParId {
    param([string]$Id)
    foreach ($r in $script:ReglagesConsole) { if ($r.Id -eq $Id) { return $r } }
    return $null
}

# ---------- Logiciels installés ----------
# Dossiers Bureau / Documents / Images redirigés vers OneDrive (sauvegarde des dossiers)
function Get-DossiersOneDrive {
    $cle = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $libelles = @{ 'Desktop' = 'Bureau'; 'Personal' = 'Documents'; 'My Pictures' = 'Images' }
    $res = @()
    foreach ($n in @('Desktop', 'Personal', 'My Pictures')) {
        $v = [string][Microsoft.Win32.Registry]::GetValue($cle, $n, '')
        if ($v -match '(?i)OneDrive') { $res += $libelles[$n] }
    }
    return $res
}

$script:MotifLogicielsProteges = '(?i)ASUS|ASUSTeK|\bROG\b|Armoury|\bAMD\b|Advanced Micro Devices|Radeon|Xbox|Gaming Services|GameInput|Visual C\+\+|\.NET|Desktop Runtime|DirectX|Microsoft Edge|WebView2|Update Health|Windows Software Development|Windows PC Health|Realtek|Dolby|Anti-?Cheat|EasyAntiCheat|BattlEye|Vanguard|PowerShell|Windows Driver Package|XNA|OpenAL|PhysX|Vulkan'

function Get-LogicielsInstalles {
    # Mémoire utilisée en ce moment, par dossier de programme
    $processus = @()
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        $c = $null
        try { $c = $p.Path } catch { }
        if ($c) { $processus += @{ Chemin = $c; Octets = [long]$p.WorkingSet64 } }
    }
    $sources = @(
        @{ Racine = [Microsoft.Win32.Registry]::LocalMachine; SousCle = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' },
        @{ Racine = [Microsoft.Win32.Registry]::LocalMachine; SousCle = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' },
        @{ Racine = [Microsoft.Win32.Registry]::CurrentUser;  SousCle = 'Software\Microsoft\Windows\CurrentVersion\Uninstall' }
    )
    $vus = @{}
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($s in $sources) {
        $base = $null
        try { $base = $s.Racine.OpenSubKey($s.SousCle, $false) } catch { }
        if (-not $base) { continue }
        foreach ($nomSous in $base.GetSubKeyNames()) {
            $k = $null
            try { $k = $base.OpenSubKey($nomSous, $false) } catch { }
            if (-not $k) { continue }
            try {
                $nom = [string]$k.GetValue('DisplayName')
                $commande = [string]$k.GetValue('UninstallString')
                if ((-not $nom) -or (-not $commande)) { continue }
                if ([string]$k.GetValue('SystemComponent') -eq '1') { continue }
                if ($k.GetValue('ParentKeyName')) { continue }
                if ([string]$k.GetValue('ReleaseType') -match 'Update|Hotfix') { continue }
                if ($vus.ContainsKey($nom)) { continue }
                $vus[$nom] = $true
                $editeur = [string]$k.GetValue('Publisher')
                $dossier = ([string]$k.GetValue('InstallLocation')).Trim('"').TrimEnd('\')
                $octets = [long]0
                if ($dossier.Length -gt 3) {
                    $prefixe = $dossier + '\'
                    foreach ($p in $processus) { if ($p.Chemin.StartsWith($prefixe, [StringComparison]::OrdinalIgnoreCase)) { $octets += $p.Octets } }
                }
                $item = New-Object OptimiseurPC.Item
                $item.Nom = $nom
                $item.Description = $editeur
                $item.Chemin = $commande
                $item.Valeur = [double]$octets / 1MB
                if ($octets -gt 0) { $item.Info = Format-Taille $octets } else { $item.Info = '-' }
                $taille = $k.GetValue('EstimatedSize')
                if ($taille) { $item.Etat = Format-Taille ([double]$taille * 1KB) } else { $item.Etat = '' }
                $texte = $nom + ' ' + $editeur
                if ($texte -match $script:MotifLanceurs -or $texte -match '(?i)\bSteam\b|Epic Games|\bEA app\b|Ubisoft|Battle\.net') {
                    $item.Avis = 'Protégé : lanceur de jeux'
                } elseif ($texte -match $script:MotifLogicielsProteges) {
                    $item.Avis = 'Protégé : composant nécessaire'
                } elseif ($nom -match '(?i)OneDrive') {
                    $dossiersOD = @(Get-DossiersOneDrive)
                    if ($dossiersOD.Count -gt 0) {
                        $item.Avis = 'Attention : ' + ($dossiersOD -join ', ') + ' sauvegardés dans OneDrive ; arrêter cette sauvegarde avant de désinstaller'
                        $item.Selection = $false
                    } else {
                        $item.Avis = 'Non conservé (votre choix) : synchronisation en arrière-plan'
                        $item.Selection = $script:ModeConsole
                    }
                } elseif ($nom -match '(?i)\bTeams\b') {
                    $item.Avis = 'Non conservé (votre choix)'
                    $item.Selection = $script:ModeConsole
                } elseif ($nom -match '(?i)McAfee|Norton|WildTangent|Booking') {
                    $item.Avis = 'Logiciel préinstallé souvent superflu'
                } else {
                    $item.Avis = ''
                }
                $items.Add($item)
            } finally { $k.Close() }
        }
        $base.Close()
    }
    return @($items | Sort-Object -Property @{ Expression = 'Valeur'; Descending = $true }, @{ Expression = 'Nom'; Descending = $false })
}

function Update-GrilleLogiciels {
    $script:UI.GrilleLogiciels.ItemsSource = @(Get-LogicielsInstalles)
}

# ---------- Profil console ----------
function Update-ProfilConsole {
    $a = $script:Appareil
    $texte = 'Modèle détecté : {0} {1}' -f $a.Fabricant, $a.Modele
    if ($a.EstConsole) { $texte += "`nConsole ROG Ally / ROG Xbox Ally reconnue : profil console activé automatiquement." }
    else { $texte += "`nAppareil non reconnu comme ROG Xbox Ally : cochez la case ci-dessous pour forcer le profil console." }
    $script:UI.TxtAppareil.Text = $texte
    $script:UI.ChkModeConsole.IsChecked = $script:ModeConsole
    # Puissance gérée par Armoury Crate en profil console
    if ($script:ModeConsole) { $script:UI.TxtNoteAlimentation.Visibility = [System.Windows.Visibility]::Visible }
    else { $script:UI.TxtNoteAlimentation.Visibility = [System.Windows.Visibility]::Collapsed }
    $script:UI.ComboAlimentation.IsEnabled = (-not $script:ModeConsole)
    $script:UI.BtnAppliquerAlimentation.IsEnabled = (-not $script:ModeConsole)
    $script:UI.BtnAjouterPerformances.IsEnabled = (-not $script:ModeConsole)
}

# Jeux dont l'anti-triche peut exiger l'intégrité de la mémoire ou la sécurité basée sur la virtualisation
# (Riot Vanguard : page officielle de Riot ; tournois Fortnite : source secondaire). Lecture seule.
function Get-JeuxAntiTricheSensibles {
    $trouves = @()
    try {
        if ((Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\vgc') -or (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\vgk')) {
            $trouves += 'Riot Vanguard (Valorant, League of Legends)'
        } elseif (Test-Path -LiteralPath (Join-Path ($env:SystemDrive + '\') 'Riot Games')) {
            $trouves += 'Riot Games (Valorant, League of Legends)'
        }
    } catch { }
    $fortnite = $false
    foreach ($j in @($script:JeuxDetectes)) { if ($j -and ([string]$j.Nom -match '(?i)^Fortnite')) { $fortnite = $true } }
    if (-not $fortnite) {
        $manifestes = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
        if (Test-Path -LiteralPath $manifestes) {
            foreach ($f in @(Get-ChildItem -LiteralPath $manifestes -Filter '*.item' -File -ErrorAction SilentlyContinue)) {
                try { if ((Get-Content -LiteralPath $f.FullName -Raw -ErrorAction Stop) -match '"DisplayName"\s*:\s*"Fortnite') { $fortnite = $true } } catch { }
            }
        }
    }
    if ($fortnite) { $trouves += 'Fortnite (tournois)' }
    return @($trouves)
}

function Show-EtatSecurite {
    param([hashtable]$Etat)
    if (-not $Etat) { return }
    $hvci = 'Intégrité de la mémoire : configuration ' + $Etat.HvciConfig
    if ($null -ne $Etat.HvciActive) { if ($Etat.HvciActive) { $hvci += ', active en ce moment' } else { $hvci += ', inactive en ce moment' } }
    if ($Etat.HvciVerrouillee) { $hvci += ' (verrouillée par UEFI)' }
    $vmp = 'Plateforme de machine virtuelle : ' + $Etat.Vmp
    $sauve = ''
    if (Test-Path -LiteralPath $script:FichierSauvegardeSecurite) { $sauve = "`nÉtat d'origine sauvegardé : réactivation possible." }
    $lignes = @($hvci, $vmp)
    if ($null -ne $Etat.Vbs) {
        $texteVbs = 'arrêtée'
        if ($Etat.Vbs -eq 1) { $texteVbs = 'activée, non démarrée' } elseif ($Etat.Vbs -eq 2) { $texteVbs = 'en cours d’’exécution' }
        $lignes += ('Sécurité basée sur la virtualisation : ' + $texteVbs)
    }
    $texteSb = 'non lu'
    if ($Etat.SecureBoot -eq $true) { $texteSb = 'activé' } elseif ($Etat.SecureBoot -eq $false) { $texteSb = 'désactivé' }
    $texteTpm = 'non lu'
    if ($Etat.TpmPresent -eq $true) { if ($Etat.TpmPret) { $texteTpm = 'présent et prêt' } else { $texteTpm = 'présent, non prêt' } } elseif ($Etat.TpmPresent -eq $false) { $texteTpm = 'absent' }
    $lignes += ('Secure Boot : {0} ; TPM : {1} (jamais modifiés par l’’Optimiseur)' -f $texteSb, $texteTpm)
    $sensibles = @(Get-JeuxAntiTricheSensibles)
    if ($sensibles.Count -gt 0) {
        $lignes += ('Détecté sur cette console : ' + ($sensibles -join ', ') + '. Laissez la protection activée pour ces jeux.')
    }
    $script:UI.TxtEtatSecurite.Text = ($lignes -join "`n") + $sauve
}

# ---------- Session de jeu : programmes conservés, préparation, bilan, fin de session ----------
# Chemins (en minuscules) des programmes que l'utilisateur ne veut jamais voir fermés par la préparation
function Read-SessionConserves {
    $liste = @()
    if (Test-Path -LiteralPath $script:FichierSessionConserves) {
        try {
            foreach ($e in ((Get-Content -LiteralPath $script:FichierSessionConserves -Raw -Encoding UTF8) | ConvertFrom-Json)) {
                if ($e) { $liste += ([string]$e).ToLowerInvariant() }
            }
        } catch { Write-Journal ('Liste des programmes conservés illisible : ' + $_.Exception.Message) }
    }
    return @($liste)
}

function Save-SessionConserves {
    param([string[]]$Chemins)
    $json = ConvertTo-Json -InputObject @($Chemins | Where-Object { $_ } | Sort-Object -Unique) -Depth 3
    [IO.File]::WriteAllText($script:FichierSessionConserves, $json, [Text.Encoding]::UTF8)
}

# Heure du dernier démarrage de Windows : une liste de programmes fermés ne vaut que pour le démarrage en cours
function Get-CleDemarrage {
    try { return ([datetime](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime).ToString('yyyyMMddHHmm') } catch { return '' }
}

function Read-SessionFermes {
    $liste = @()
    if (Test-Path -LiteralPath $script:FichierSessionFermes) {
        try {
            $o = (Get-Content -LiteralPath $script:FichierSessionFermes -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($o -and ([string]$o.Demarrage -eq (Get-CleDemarrage))) {
                foreach ($e in @($o.Programmes)) {
                    if ($e -and $e.Chemin) { $liste += @{ Nom = [string]$e.Nom; Chemin = [string]$e.Chemin; LigneCommande = [string]$e.LigneCommande } }
                }
            }
        } catch { Write-Journal ('Liste des programmes fermés illisible : ' + $_.Exception.Message) }
    }
    return @($liste)
}

function Save-SessionFermes {
    param([array]$Programmes)
    $o = @{ Demarrage = (Get-CleDemarrage); Programmes = @($Programmes) }
    [IO.File]::WriteAllText($script:FichierSessionFermes, (ConvertTo-Json -InputObject $o -Depth 5), [Text.Encoding]::UTF8)
}

# Lance un programme avec les droits normaux de l'utilisateur de la session (l'Optimiseur, lui, est administrateur) :
# tâche planifiée éphémère, exécutée avec le jeton interactif de l'utilisateur et un niveau d'exécution limité.
function Start-ProgrammeSansElevation {
    param([string]$Chemin, [string]$LigneCommande = '')
    if ((-not $Chemin) -or (-not (Test-Path -LiteralPath $Chemin))) { return $false }
    $arguments = ''
    if ($LigneCommande) {
        $l = $LigneCommande.Trim()
        if ($l.StartsWith('"')) {
            $finGuillemet = $l.IndexOf('"', 1)
            if ($finGuillemet -gt 0) { $arguments = $l.Substring($finGuillemet + 1).Trim() }
        } elseif ($l.StartsWith($Chemin, [StringComparison]::OrdinalIgnoreCase)) {
            $arguments = $l.Substring($Chemin.Length).Trim()
        }
    }
    $utilisateur = $null
    try { $utilisateur = [string](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).UserName } catch { }
    if (-not $utilisateur) {
        if ($script:AutreCompte) { return $false }
        $utilisateur = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    }
    $nomTache = 'OptimiseurPC_Relance_' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $service = $null
    try {
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        $definition = $service.NewTask(0)
        $definition.Settings.DisallowStartIfOnBatteries = $false
        $definition.Settings.StopIfGoingOnBatteries = $false
        $definition.Settings.ExecutionTimeLimit = 'PT0S'
        $definition.Principal.UserId = $utilisateur
        $definition.Principal.LogonType = 3      # jeton interactif de l'utilisateur connecté
        $definition.Principal.RunLevel = 0       # droits limités (pas d'élévation)
        $action = $definition.Actions.Create(0)  # action : exécuter un programme
        $action.Path = $Chemin
        if ($arguments) { $action.Arguments = $arguments }
        $action.WorkingDirectory = (Split-Path -Path $Chemin -Parent)
        $dossier = $service.GetFolder('\')
        $tache = $dossier.RegisterTaskDefinition($nomTache, $definition, 6, $null, $null, 3)
        [void]$tache.Run($null)
        # Vérifie le lancement effectif : un processus du même chemin doit apparaître sous 5 s
        $lance = $false
        $limite = (Get-Date).AddSeconds(5)
        do {
            Start-Sleep -Milliseconds 500
            $trouve = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and ($_.Path -ieq $Chemin) })
            if ($trouve.Count -gt 0) { $lance = $true }
        } while ((-not $lance) -and ((Get-Date) -lt $limite))
        try { $dossier.DeleteTask($nomTache, 0) } catch { }
        if (-not $lance) { Write-Journal ('Relance sans droits administrateur : aucun processus « ' + (Split-Path -Path $Chemin -Leaf) + ' » constaté après 5 s.') }
        return $lance
    } catch {
        Write-Journal ('Relance sans droits administrateur impossible : ' + $_.Exception.Message)
        return $false
    } finally {
        if ($service) { try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($service) } catch { } }
    }
}

function Get-TexteBilanSession {
    param([hashtable]$Avant, [hashtable]$Apres)
    if ((-not $Avant) -or (-not $Apres)) { return 'Bilan indisponible.' }
    $lignes = @(
        ('Mémoire disponible : {0} -> {1}' -f (Format-Taille ($Avant.DisponibleMo * 1MB)), (Format-Taille ($Apres.DisponibleMo * 1MB))),
        ('Processus en cours : {0} -> {1}' -f $Avant.Processus, $Apres.Processus)
    )
    if (($null -ne $Avant.ChargeCpu) -and ($null -ne $Apres.ChargeCpu)) {
        $lignes += ('Charge du processeur (indicatif) : {0:N0} % -> {1:N0} %' -f $Avant.ChargeCpu, $Apres.ChargeCpu)
    }
    return ($lignes -join "`n")
}

# Prépare une session de jeu : ferme les programmes sans fenêtre (hors protégés, lanceurs et programmes conservés),
# puis affiche un bilan avant / après. La mémoire n'est plus purgée (aucun gain démontré pour les jeux).
function Invoke-PreparationSession {
    # Les programmes sont fermés tout de suite ; le bilan, lui, attend la fin d'une éventuelle tâche en cours
    $conserves = @(Read-SessionConserves)
    # Les applications du Store ouvertes n'exposent pas de fenêtre principale : elles ne sont pas fermées ici
    $candidats = @(Get-ProgrammesEnCours | Where-Object {
        $_.Etat -eq 'Arrière-plan' -and $_.Avis -ne 'Lanceur de jeux' -and $_.Chemin -notmatch '(?i)\\WindowsApps\\' -and ($conserves -notcontains $_.Chemin.ToLowerInvariant())
    })
    $texte = ''
    if ($candidats.Count -gt 0) {
        $texte = "Programmes en arrière-plan qui seront fermés :`n`n" + (($candidats | ForEach-Object { '- {0} ({1})' -f $_.Nom, $_.Info }) -join "`n")
    } else {
        $texte = 'Aucun programme en arrière-plan à fermer.'
    }
    $texte += "`n`nLes composants Xbox, Armoury Crate, AMD, vos lanceurs et les programmes conservés ne sont pas touchés. La mémoire n'est plus purgée. Un bilan avant / après sera affiché. Continuer ?"
    if (-not (Confirm-Action $texte)) { return }
    $script:SessionAvant = Get-EtatSession
    $fermes = New-Object System.Collections.ArrayList
    foreach ($ancien in @(Read-SessionFermes)) { [void]$fermes.Add($ancien) }
    foreach ($i in $candidats) {
        # Ligne de commande relevée avant l'arrêt, pour une relance fidèle en fin de session
        $ligne = ''
        try {
            $premier = [int](($i.Id -split ',')[0])
            $w = Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId={0}' -f $premier) -ErrorAction Stop
            if ($w) { $ligne = [string]$w.CommandLine }
        } catch { }
        $arretes = 0
        foreach ($idTexte in ($i.Id -split ',')) {
            $proc = Get-Process -Id ([int]$idTexte) -ErrorAction SilentlyContinue
            if (-not $proc) { continue }
            $cheminActuel = $null
            try { $cheminActuel = $proc.Path } catch { }
            if ($cheminActuel -ne $i.Chemin) { continue }
            try { Stop-Process -Id $proc.Id -Force -ErrorAction Stop; $arretes++ } catch { }
        }
        if ($arretes -gt 0) {
            if (@($fermes | Where-Object { $_.Chemin -eq $i.Chemin }).Count -eq 0) {
                [void]$fermes.Add(@{ Nom = [string]$i.Nom; Chemin = [string]$i.Chemin; LigneCommande = $ligne })
            }
            Write-Journal ('Session de jeu : programme fermé : ' + $i.Nom)
        }
    }
    try { Save-SessionFermes -Programmes @($fermes) } catch { Write-Journal ('Liste des programmes fermés non enregistrée : ' + $_.Exception.Message) }
    if ($script:Tache) { Write-Journal ('Session de jeu : bilan différé jusqu''à la fin de la tâche « ' + $script:Tache.Nom + ' ».') }
    Add-TacheEnAttente { [void](Start-Tache -Nom 'Bilan de la préparation' -Code 'Start-Sleep -Seconds 3; $Sync.Resultat = Get-EtatSession' -ALaFin {
        $bilan = Get-TexteBilanSession -Avant $script:SessionAvant -Apres $Sync.Resultat
        Write-Journal ('Session de jeu prête. ' + ($bilan -replace "`n", ' ; '))
        Update-AffichageMemoire
        if ($script:OngletsCharges.ContainsKey('OngletLogiciels')) { Update-GrilleProcessus }
        # Mode Xbox : après un passage par le bureau, seul un redémarrage rend les optimisations (Microsoft, ASUS)
        $conseil = ''
        $etatXbox = $null
        if (Get-Command -Name Get-XbmEtat -ErrorAction SilentlyContinue) { try { $etatXbox = Get-XbmEtat } catch { } }
        # Conseil réservé au profil console et à un mode Xbox configuré (inutile sur un PC sans mode Xbox)
        if ($script:ModeConsole -and $etatXbox -and ($etatXbox.Configure -ne $false) -and (($etatXbox.BureauCharge -eq $true) -or ($etatXbox.Actif -eq $false))) {
            $conseil = "`n`nLe bureau Windows a été chargé depuis le dernier démarrage, ou le mode Xbox n'est pas actif. Pour retrouver les optimisations du mode Xbox (jusqu'à 2 Go de mémoire selon ASUS), redémarrez la console avant une longue session.`n`nRedémarrer maintenant ?"
            if (Confirm-Action ("Bilan de la préparation`n`n" + $bilan + $conseil)) {
                Write-Journal 'Redémarrage demandé pour revenir au mode Xbox.'
                Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\shutdown.exe') -ArgumentList '/r /t 5'
            }
        } else {
            Show-Message ("Bilan de la préparation`n`n" + $bilan)
        }
    }) }
}

# Fin de session : relance, avec les droits normaux de l'utilisateur, les programmes fermés par la préparation
function Invoke-FinSession {
    $fermes = @(Read-SessionFermes)
    if ($fermes.Count -eq 0) {
        Show-Message 'Aucun programme n’’a été fermé par « Préparer une session de jeu » depuis le dernier démarrage de Windows.'
        return
    }
    $texte = "Programmes fermés pour la session de jeu :`n`n" + (($fermes | ForEach-Object { '- ' + $_.Nom }) -join "`n")
    $texte += "`n`nIls reviennent d'eux-mêmes au prochain redémarrage. Les relancer maintenant ?"
    if (-not (Confirm-Action $texte)) { return }
    $echecs = 0
    $restants = @()
    foreach ($p in $fermes) {
        if (@(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $p.Chemin }).Count -gt 0) { continue }
        if (Start-ProgrammeSansElevation -Chemin $p.Chemin -LigneCommande $p.LigneCommande) { Write-Journal ('Fin de session : programme relancé : ' + $p.Nom) }
        else { $echecs++; $restants += $p; Write-Journal ('Fin de session : relance impossible : ' + $p.Nom) }
    }
    # Seuls les programmes effectivement relancés (ou déjà ouverts) sont retirés de la liste
    if ($restants.Count -gt 0) {
        try { Save-SessionFermes -Programmes $restants } catch { Write-Journal ('Liste des programmes fermés : mise à jour impossible : ' + $_.Exception.Message) }
    } else {
        try { Remove-Item -LiteralPath $script:FichierSessionFermes -Force -ErrorAction Stop } catch { }
    }
    if ($echecs -gt 0) { Show-Message ('{0} programme(s) n’’ont pas pu être relancés : ils reviendront au prochain redémarrage. Le détail figure dans le journal.' -f $echecs) -Avertissement }
    else { Show-Message 'Programmes relancés.' }
}

# ---------- Tout rétablir : annule ce que l'Optimiseur a modifié et sait restaurer ----------
function Get-ElementsARetablir {
    $liste = @()
    $reglages = Read-SauvegardeReglages
    if ($reglages.Count -gt 0) {
        $noms = @($reglages.Keys | ForEach-Object { $r = Get-ReglageParId $_; if ($r) { $r.Nom } else { $_ } })
        $liste += @{ Nom = 'Réglages console : ' + ($noms -join ', '); Type = 'Reglages' }
    }
    $services = Read-SauvegardeServices -Fichier $script:FichierSauvegardeServices
    if ($services.Count -gt 0) { $liste += @{ Nom = 'Services : ' + (@($services.Keys) -join ', '); Type = 'Services' } }
    $demarrage = @(Read-SauvegardeDemarrage)
    if ($demarrage.Count -gt 0) { $liste += @{ Nom = 'Programmes au démarrage : ' + (($demarrage | ForEach-Object { $_.Nom }) -join ', '); Type = 'Demarrage' } }
    $v = $null
    try { $v = [Microsoft.Win32.Registry]::GetValue($script:CleConfidentialite, 'LetAppsRunInBackground', $null) } catch { }
    if ($v -eq 2) { $liste += @{ Nom = 'Blocage des applications du Store en arrière-plan'; Type = 'ArrierePlan' } }
    if (Test-Path -LiteralPath $script:FichierSauvegardeSecurite) { $liste += @{ Nom = 'Intégrité de la mémoire et plateforme de machine virtuelle (redémarrage nécessaire)'; Type = 'Securite' } }
    foreach ($r in @($script:Restaurations)) {
        $existe = $false
        try { $existe = [bool](& $r.Existe) } catch { }
        if ($existe) { $liste += @{ Nom = [string]$r.Nom; Type = 'Module'; Action = $r.Action } }
    }
    return @($liste)
}

function Invoke-ToutRetablir {
    if ($script:Tache) { Show-Message ('Une tâche est déjà en cours : {0}. Patientez jusqu’’à la fin.' -f $script:Tache.Nom) -Avertissement; return }
    $elements = @(Get-ElementsARetablir)
    if ($elements.Count -eq 0) { Show-Message 'Aucune modification de l’’Optimiseur à rétablir : aucune sauvegarde n’’a été trouvée.'; return }
    $texte = "Rétablir l'état d'origine des éléments suivants ?`n`n" + (($elements | ForEach-Object { '- ' + $_.Nom }) -join "`n")
    $texte += "`n`nNon concernés : les fichiers supprimés par le nettoyage, les applications et logiciels désinstallés (à réinstaller depuis le Microsoft Store ou le site de l'éditeur), et les réglages faits à la main dans Armoury Crate ou AMD Software."
    if (-not (Confirm-Action $texte)) { return }
    foreach ($e in $elements) {
        try {
            switch ($e.Type) {
                'Reglages' {
                    $sauvegarde = Read-SauvegardeReglages
                    foreach ($id in @($sauvegarde.Keys)) {
                        $r = Get-ReglageParId $id
                        if (-not $r) { $r = @{ Id = $id; Nom = $id } }
                        Invoke-RestaurerReglage -Reglage $r
                    }
                }
                'Demarrage' {
                    foreach ($d in @(Read-SauvegardeDemarrage)) {
                        Set-EtatDemarrage -Element ([pscustomobject]@{ Cle = $d.Cle; Id = $d.Id }) -Actif $true
                        Write-Journal ('Démarrage automatique réactivé : ' + $d.Nom)
                    }
                    Remove-Item -LiteralPath $script:FichierSauvegardeDemarrage -Force -ErrorAction SilentlyContinue
                }
                'ArrierePlan' {
                    Remove-ValeurRegistre -Cle $script:CleConfidentialite -Nom 'LetAppsRunInBackground'
                    Write-Journal 'Applications Store : réglage par défaut rétabli.'
                }
                'Module' { & $e.Action }
            }
        } catch { Write-Journal ('Rétablissement impossible ({0}) : {1}' -f $e.Nom, $_.Exception.Message) }
    }
    # Services et sécurité : traités en tâche de fond, l'un après l'autre
    if (@($elements | Where-Object { $_.Type -eq 'Services' }).Count -gt 0) {
        Add-TacheEnAttente {
            $noms = @((Read-SauvegardeServices -Fichier $script:FichierSauvegardeServices).Keys)
            [void](Start-Tache -Nom 'Rétablissement des services' -Entree @{ Noms = $noms; Fichier = $script:FichierSauvegardeServices } -Code 'Restore-ServicesOptionnels -Noms $Entree.Noms -Fichier $Entree.Fichier' -ALaFin {
                if ($script:OngletsCharges.ContainsKey('OngletLogiciels')) { Update-GrilleServices }
            })
        }
    }
    if (@($elements | Where-Object { $_.Type -eq 'Securite' }).Count -gt 0) {
        Add-TacheEnAttente {
            [void](Start-Tache -Nom 'Réactivation de la protection' -Entree @{ Fichier = $script:FichierSauvegardeSecurite } -Code 'Set-SecuriteJeu -Desactiver $false -Fichier $Entree.Fichier; $Sync.Resultat = Get-EtatSecuriteJeu' -ALaFin {
                Show-EtatSecurite -Etat $Sync.Resultat
                Show-Message 'Protection rétablie : redémarrez la console pour appliquer le changement.'
            })
        }
    }
    if ($script:OngletsCharges.ContainsKey('OngletConsole')) { Update-GrilleReglages }
    if ($script:OngletsCharges.ContainsKey('OngletDemarrage')) { Update-GrilleDemarrage }
    if ($script:OngletsCharges.ContainsKey('OngletLogiciels')) { Update-EtatArrierePlan }
    Write-Journal 'Tout rétablir : terminé pour les réglages immédiats ; services et protection éventuels en cours (voir le journal).'
}

# ---------- Console : textes des profils et des réglages AMD ----------
function Format-ValeurFiabilite {
    param($Valeur, [string]$Unite, $Fiabilite)
    if ($null -eq $Valeur -or [string]$Valeur -eq '') { return 'non communiqué (aucune source fiable)' }
    $t = [string]$Valeur + $Unite
    if ($Fiabilite) { $t += '   [' + [string]$Fiabilite + ']' }
    return $t
}

function Get-TexteProfils {
    $sb = New-Object System.Text.StringBuilder
    foreach ($cle in @('turboSecteur', 'batterie')) {
        $p = $script:Profils.$cle
        if (-not $p) { continue }
        $fv = $p.fiabiliteValeurs
        if ($cle -eq 'turboSecteur') { [void]$sb.AppendLine('PROFIL 1 - TURBO LONGUE SESSION (SECTEUR) : profil principal') }
        else { [void]$sb.AppendLine('PROFIL 2 - BATTERIE ÉQUILIBRÉ : profil secondaire') }
        [void]$sb.AppendLine('  SPL (puissance stable)          : ' + (Format-ValeurFiabilite $p.spl ' W' $fv.spl))
        [void]$sb.AppendLine('  SPPT (puissance moyenne 2 min)  : ' + (Format-ValeurFiabilite $p.sppt ' W' $fv.sppt))
        [void]$sb.AppendLine('  FPPT (pointe 10 s)              : ' + (Format-ValeurFiabilite $p.fppt ' W' $fv.fppt))
        [void]$sb.AppendLine('  Cœurs performants (P)           : ' + (Format-ValeurFiabilite $p.coeursP '' $fv.coeursP))
        [void]$sb.AppendLine('  Cœurs économes (E)              : ' + (Format-ValeurFiabilite $p.coeursE '' $fv.coeursE))
        [void]$sb.AppendLine('  Mémoire vidéo                   : ' + (Format-ValeurFiabilite $p.vram '' $fv.vram))
        [void]$sb.AppendLine('  Plafond d''images               : ' + (Format-ValeurFiabilite $p.plafondFps '' $fv.plafondFps))
        if ($p.courbeVentilateur) {
            [void]$sb.AppendLine('  Courbe de ventilateur           : ' + [string]$fv.courbeVentilateur)
            $courbes = @(@{ Libelle = [string]$p.courbeVentilateurLibelle; Points = @($p.courbeVentilateur) })
            if ($p.courbeVentilateurVariante) { $courbes += @{ Libelle = [string]$p.courbeVentilateurVarianteLibelle; Points = @($p.courbeVentilateurVariante) } }
            foreach ($c in $courbes) {
                if ($c.Libelle) { [void]$sb.AppendLine('    ' + $c.Libelle + ' (température -> ventilateur, mêmes valeurs pour les deux ventilateurs) :') }
                foreach ($pt in $c.Points) { [void]$sb.AppendLine(('      {0,3} °C  ->  {1,3} %' -f [int]$pt.tempC, [int]$pt.pct)) }
                [void]$sb.AppendLine('      à copier : ' + (($c.Points | ForEach-Object { '{0}:{1}' -f [int]$_.tempC, [int]$_.pct }) -join ' / '))
            }
        } else {
            [void]$sb.AppendLine('  Courbe de ventilateur           : aucune valeur sourcée ; partir du préréglage ASUS le plus ventilé et monter les points hauts')
        }
        if ($p.paliers) {
            foreach ($prop in $p.paliers.PSObject.Properties) {
                $ps = $prop.Value
                $fiab = [string]$fv.('paliers.' + $prop.Name)
                [void]$sb.AppendLine(('  {0,-32}: SPL {1} W / SPPT {2} W / FPPT {3} W   [{4}]' -f [string]$ps.libelle, $ps.spl, $ps.sppt, $ps.fppt, $fiab))
                if ($ps.note) { [void]$sb.AppendLine('      ' + [string]$ps.note) }
            }
        }
        Add-Lignes -Sb $sb -Titre '  Notes :' -Valeurs $p.notes -Retrait '    '
        Add-Lignes -Sb $sb -Titre '  Sources :' -Valeurs $p.sources -Retrait '    '
        [void]$sb.AppendLine('')
    }
    Add-Lignes -Sb $sb -Titre 'SAISIE DANS ARMOURY CRATE SE' -Valeurs $script:EtapesArmoury
    return $sb.ToString()
}

function Update-TextesConsole {
    $script:UI.TxtProfilsVentilation.Text = Get-TexteProfils
    $script:UI.TxtAmdGlobal.Text = $script:TexteAmdGlobal
}

#@@UI@@

# =============================================================================
# 7. Construction de la fenêtre et gestion des événements
# =============================================================================
try {
    [xml]$XamlXml = $Xaml
    $script:Fenetre = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $XamlXml))
    $script:UI = @{}
    $nsX = 'http://schemas.microsoft.com/winfx/2006/xaml'
    foreach ($noeud in $XamlXml.SelectNodes('//*')) {
        $nomControle = $noeud.GetAttribute('Name', $nsX)
        if ($nomControle) { $script:UI[$nomControle] = $script:Fenetre.FindName($nomControle) }
    }
    $UI = $script:UI

    # Fenêtre adaptée à l'écran (7 pouces de la console avec mise à l'échelle) ; plein écran en profil console
    $zone = [System.Windows.SystemParameters]::WorkArea
    $script:Fenetre.MinHeight = [Math]::Min(620, $zone.Height)
    $script:Fenetre.MinWidth = [Math]::Min(960, $zone.Width)
    $script:Fenetre.Height = [Math]::Min(800, $zone.Height)
    $script:Fenetre.Width = [Math]::Min(1140, $zone.Width)
    if ($script:ModeConsole) { $script:Fenetre.WindowState = [System.Windows.WindowState]::Maximized }

    function Update-Entete {
        $entete = 'Version {0}  |  Windows PowerShell {1}  |  administrateur : {2}' -f $script:AppVersion, $PSVersionTable.PSVersion.ToString(), $script:CompteAdmin
        if ($script:ModeConsole) { $entete += '  |  Profil console ROG Xbox Ally' }
        if ($script:PcGere) { $entete += "  |  PC géré par l'entreprise" }
        $script:UI.TxtEntete.Text = $entete
    }
    Update-Entete

    # Filet de sécurité : aucune erreur ne doit fermer la fenêtre
    $script:Fenetre.Dispatcher.add_UnhandledException({
        param($expediteur, $e)
        Write-Journal ('Erreur inattendue : ' + $e.Exception.Message)
        $e.Handled = $true
    })

    # Minuterie : transfère les messages des tâches vers le journal et détecte leur fin
    $script:Minuterie = New-Object System.Windows.Threading.DispatcherTimer
    $script:Minuterie.Interval = [TimeSpan]::FromMilliseconds(250)
    $script:Minuterie.add_Tick({
        Receive-FileMessages
        if ($script:Tache -and $script:Tache.Handle.IsCompleted) { Complete-Tache }
        if ((-not $script:Tache) -and ($script:TachesEnAttente.Count -gt 0)) {
            $blocEnAttente = $script:TachesEnAttente[0]
            $script:TachesEnAttente.RemoveAt(0)
            try { & $blocEnAttente } catch { Write-Journal ('Erreur : ' + $_.Exception.Message) }
        }
    })

    # Chargement différé : chaque onglet principal est chargé à sa première ouverture
    $UI.Onglets.Add_SelectionChanged({
        param($expediteur, $e)
        # Les listes et sous-onglets internes propagent aussi cet événement : seul le contrôle d'onglets principal compte
        if (-not [object]::ReferenceEquals($e.OriginalSource, $script:UI.Onglets)) { return }
        $onglet = $script:UI.Onglets.SelectedItem
        if ($onglet -and $onglet.Name) { Invoke-InitOnglet -Nom ([string]$onglet.Name) }
    })

    # ----- Barre d'état -----
    $UI.BtnAnnuler.Add_Click({
        if ($script:Tache -and (Confirm-Action 'Annuler la tâche en cours ? Les opérations déjà effectuées ne sont pas annulées.')) {
            # La tâche a pu se terminer pendant la confirmation
            if ($script:Tache) {
                Write-Journal 'Annulation demandée...'
                [void]$script:Tache.PS.BeginStop($null, $null)
            }
        }
    })

    # ----- Tableau de bord -----
    $UI.BtnActualiserTableau.Add_Click({ Invoke-Securise { Update-TableauDeBord } })

    $UI.BtnOptimisationRapide.Add_Click({
        Invoke-Securise {
            $texte = "L’optimisation rapide va :`n`n- créer un point de restauration`n- supprimer les fichiers temporaires (plus de 7 jours) et les caches système`n- vider le cache DNS`n`nLes services Windows Update et BITS sont arrêtés puis relancés quelques secondes, sauf si une mise à jour est en cours (le cache est alors ignoré). Aucun programme n’est désinstallé ni désactivé. Continuer ?"
            if (-not (Confirm-Action $texte)) { return }
            $cles = @('TempUtilisateur', 'TempWindows', 'WindowsUpdate', 'Optimisation', 'Rapports', 'Miniatures')
            if ($script:AutreCompte) { $cles = @($cles | Where-Object { $script:ClesProfil -notcontains $_ }) }
            $code = @'
New-PointRestauration | Out-Null
$r = Invoke-Nettoyage -Cles $Entree.Cles -Simulation $false
Clear-CacheDns
$Sync.Resultat = $r['__TOTAL__']
'@
            [void](Start-Tache -Nom 'Optimisation rapide' -Entree @{ Cles = $cles } -Code $code -ALaFin {
                $total = [double]0
                if ($null -ne $Sync.Resultat) { $total = [double]$Sync.Resultat }
                Write-Journal ('Optimisation rapide terminée. Espace libéré : ' + (Format-Taille $total))
                Update-TableauDeBord
                Show-Message ("Optimisation rapide terminée.`n`nEspace libéré : {0}`nLe détail figure dans le journal." -f (Format-Taille $total))
            })
        }
    })

    # ----- Nettoyage -----
    $UI.BtnCocherNettoyage.Add_Click({
        # Les éléments « à la demande » ne sont jamais cochés en bloc : ils se cochent un par un
        $items = @($UI.GrilleNettoyage.ItemsSource | Where-Object { $_.Source -ne 'À la demande' })
        $tousCoches = (@($items | Where-Object { -not $_.Selection }).Count -eq 0)
        foreach ($i in $items) { $i.Selection = (-not $tousCoches) }
        if ($tousCoches) { foreach ($i in @($UI.GrilleNettoyage.ItemsSource | Where-Object { $_.Source -eq 'À la demande' })) { $i.Selection = $false } }
    })

    $UI.BtnAnalyser.Add_Click({
        Invoke-Securise {
            $cles = @(Get-Selection $UI.GrilleNettoyage | ForEach-Object { $_.Id })
            if ($cles.Count -eq 0) { Show-Message 'Cochez au moins un élément.'; return }
            [void](Start-Tache -Nom 'Analyse de l’’espace récupérable' -Entree @{ Cles = $cles } -Code '$Sync.Resultat = Invoke-Nettoyage -Cles $Entree.Cles -Simulation $true' -ALaFin {
                $r = $Sync.Resultat
                if (-not $r) { return }
                foreach ($i in @($UI.GrilleNettoyage.ItemsSource)) {
                    if ($r.ContainsKey($i.Id)) { $i.Info = Format-Taille $r[$i.Id] }
                }
                $UI.TxtTotalNettoyage.Text = 'Espace récupérable estimé : ' + (Format-Taille $r['__TOTAL__'])
            })
        }
    })

    $UI.BtnNettoyer.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleNettoyage)
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un élément.'; return }
            $texte = "Nettoyer les éléments suivants ?`n`n" + (($sel | ForEach-Object { '- ' + $_.Nom }) -join "`n")
            if (@($sel | Where-Object { $_.Id -eq 'Corbeille' }).Count -gt 0) { $texte += "`n`nAttention : le contenu de la corbeille sera supprimé définitivement." }
            if (@($sel | Where-Object { $_.Id -eq 'Navigateurs' }).Count -gt 0) { $texte += "`n`nFermez vos navigateurs avant de continuer." }
            if (@($sel | Where-Object { @('ShadersDirectX', 'ShadersAmd') -contains $_.Id }).Count -gt 0) {
                $texte += "`n`nCaches de shaders : les jeux devront recompiler leurs shaders (chargements plus longs et saccades au premier lancement). À réserver à un problème après une mise à jour du pilote. Fermez vos jeux avant."
            }
            if (-not (Confirm-Action $texte)) { return }
            $cles = @($sel | ForEach-Object { $_.Id })
            [void](Start-Tache -Nom 'Nettoyage du disque' -Entree @{ Cles = $cles } -Code '$Sync.Resultat = Invoke-Nettoyage -Cles $Entree.Cles -Simulation $false' -ALaFin {
                $r = $Sync.Resultat
                if ($r) {
                    foreach ($i in @($UI.GrilleNettoyage.ItemsSource)) {
                        if ($r.ContainsKey($i.Id)) { $i.Info = 'Libéré : ' + (Format-Taille $r[$i.Id]) }
                    }
                    $UI.TxtTotalNettoyage.Text = 'Espace libéré : ' + (Format-Taille $r['__TOTAL__'])
                    Write-Journal ('Total libéré : ' + (Format-Taille $r['__TOTAL__']))
                }
                Update-TableauDeBord
            })
        }
    })

    $UI.BtnNettoyageWindows.Add_Click({
        Invoke-Securise {
            Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cleanmgr.exe') -ArgumentList ('/d ' + $env:SystemDrive)
            Write-Journal 'Nettoyage de disque Windows ouvert.'
        }
    })

    # ----- Mémoire -----
    $UI.BtnViderCacheBasse.Add_Click({
        Invoke-Securise {
            if (-not (Confirm-Action "Vider le cache mémoire de basse priorité ?`n`nSeules les pages les moins utiles sont retirées ; gain attendu faible, ce cache comptant déjà comme mémoire disponible.")) { return }
            [void](Start-Tache -Nom 'Vidage du cache mémoire de basse priorité' -Code 'Invoke-LiberationMemoire -Complet $false' -ALaFin { Update-AffichageMemoire })
        }
    })
    $UI.BtnViderCache.Add_Click({
        Invoke-Securise {
            if (-not (Confirm-Action "Vider tout le cache mémoire ?`n`nCe cache est déjà de la mémoire disponible : le vider ne donne rien de plus à un jeu, et Windows devra relire des fichiers sur le SSD. À réserver à un diagnostic.")) { return }
            [void](Start-Tache -Nom 'Vidage complet du cache mémoire' -Code 'Invoke-LiberationMemoire -Complet $true' -ALaFin { Update-AffichageMemoire })
        }
    })
    $UI.BtnActualiserRam.Add_Click({ Invoke-Securise { Update-AffichageMemoire } })

    # ----- Démarrage -----
    $UI.BtnDemarrageDesactiver.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleDemarrage)
            if ($script:ModeConsole) {
                # Armoury Crate, AMD, Xbox... doivent démarrer avec la console (commandes, overlay, pilotes)
                $proteges = @($sel | Where-Object { $_.Avis -eq 'Protégé (console)' })
                if ($proteges.Count -gt 0) {
                    Show-Message ("Élément(s) nécessaire(s) à la console, non désactivé(s) : " + (($proteges | ForEach-Object { $_.Nom }) -join ', ')) -Avertissement
                    $sel = @($sel | Where-Object { $_.Avis -ne 'Protégé (console)' })
                }
            }
            # État non reconnu (géré par Windows, par exemple en mode Xbox) : jamais modifié ici
            $geres = @($sel | Where-Object { $_.Etat -like 'Géré*' })
            if ($geres.Count -gt 0) {
                Show-Message ("Élément(s) dont l’état est géré par Windows, non modifié(s) ici : " + (($geres | ForEach-Object { $_.Nom }) -join ', ') + ". Utilisez Paramètres, Applications, Démarrage.") -Avertissement
                $sel = @($sel | Where-Object { $_.Etat -notlike 'Géré*' })
            }
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un programme.'; return }
            $texte = "Désactiver le lancement automatique des programmes suivants ?`n`n" + (($sel | ForEach-Object { '- ' + $_.Nom }) -join "`n")
            if (@($sel | Where-Object { $_.Source -like '*tous les utilisateurs*' }).Count -gt 0) {
                $texte += "`n`nLes éléments « tous les utilisateurs » s’appliquent à tous les comptes du PC."
            }
            $racineWindows = $env:SystemRoot.TrimEnd('\') + '\'
            $composants = @($sel | Where-Object { ($_.Chemin -and $_.Chemin.IndexOf($racineWindows, [StringComparison]::OrdinalIgnoreCase) -ge 0) -or ($_.Nom -match 'SecurityHealth') })
            if ($composants.Count -gt 0) {
                $texte += "`n`nAttention, composant(s) Windows dans la sélection (" + (($composants | ForEach-Object { $_.Nom }) -join ', ') + ") : désactivation déconseillée (ex. icône Sécurité Windows)."
            }
            if (-not (Confirm-Action $texte)) { return }
            $suivi = New-Object System.Collections.ArrayList
            foreach ($e in @(Read-SauvegardeDemarrage)) { [void]$suivi.Add($e) }
            foreach ($i in $sel) {
                $etaitActif = ($i.Etat -eq 'Activé')
                Set-EtatDemarrage -Element $i -Actif $false
                Write-Journal ('Démarrage automatique désactivé : ' + $i.Nom)
                if ($etaitActif -and (@($suivi | Where-Object { ($_.Cle -eq $i.Cle) -and ($_.Id -eq $i.Id) }).Count -eq 0)) {
                    [void]$suivi.Add(@{ Cle = [string]$i.Cle; Id = [string]$i.Id; Nom = [string]$i.Nom })
                }
            }
            try { Save-SauvegardeDemarrage -Liste @($suivi) } catch { Write-Journal ('Suivi des programmes au démarrage non enregistré : ' + $_.Exception.Message) }
            Update-GrilleDemarrage
        }
    })
    $UI.BtnDemarrageActiver.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleDemarrage | Where-Object { $_.Etat -notlike 'Géré*' })
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un programme (les éléments « Géré par Windows » se règlent dans Paramètres, Applications, Démarrage).'; return }
            foreach ($i in $sel) {
                Set-EtatDemarrage -Element $i -Actif $true
                Write-Journal ('Démarrage automatique réactivé : ' + $i.Nom)
            }
            $suivi = @(Read-SauvegardeDemarrage | Where-Object { $e = $_; @($sel | Where-Object { ($_.Cle -eq $e.Cle) -and ($_.Id -eq $e.Id) }).Count -eq 0 })
            try { Save-SauvegardeDemarrage -Liste $suivi } catch { }
            Update-GrilleDemarrage
        }
    })
    $UI.BtnDemarrageActualiser.Add_Click({ Invoke-Securise { Update-GrilleDemarrage } })
    $UI.BtnDemarrageParametres.Add_Click({ Invoke-Securise { Start-Process 'ms-settings:startupapps' } })

    # ----- Programmes en cours -----
    $UI.BtnProcActualiser.Add_Click({ Invoke-Securise { Update-GrilleProcessus } })
    $UI.BtnProcConserver.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleProcessus)
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un programme. Un programme conservé n’’est jamais fermé par « Préparer une session de jeu » ; un second clic le retire de la liste.'; return }
            $liste = New-Object System.Collections.Generic.List[string]
            foreach ($c in @(Read-SessionConserves)) { $liste.Add($c) }
            foreach ($i in $sel) {
                $cle = ([string]$i.Chemin).ToLowerInvariant()
                if ($liste.Contains($cle)) { [void]$liste.Remove($cle); Write-Journal ('Session de jeu : programme retiré de la liste des programmes conservés : ' + $i.Nom) }
                else { $liste.Add($cle); Write-Journal ('Session de jeu : programme conservé (jamais fermé) : ' + $i.Nom) }
            }
            Save-SessionConserves -Chemins $liste.ToArray()
            Update-GrilleProcessus
        }
    })
    $UI.BtnProcArreter.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleProcessus)
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un programme.'; return }
            $texte = "Arrêter les programmes suivants ? Le travail non enregistré sera perdu.`n`n" + (($sel | ForEach-Object { '- ' + $_.Nom }) -join "`n")
            if (-not (Confirm-Action $texte)) { return }
            foreach ($i in $sel) {
                $echecs = 0
                foreach ($idTexte in ($i.Id -split ',')) {
                    # Vérifie que le numéro de processus désigne toujours le même programme
                    $proc = Get-Process -Id ([int]$idTexte) -ErrorAction SilentlyContinue
                    if (-not $proc) { continue }
                    $cheminActuel = $null
                    try { $cheminActuel = $proc.Path } catch { }
                    if ($cheminActuel -ne $i.Chemin) { $echecs++; continue }
                    try { Stop-Process -Id $proc.Id -Force -ErrorAction Stop } catch { $echecs++ }
                }
                if ($echecs -eq 0) { Write-Journal ('Programme arrêté : ' + $i.Nom) }
                else { Write-Journal ('{0} : {1} processus non arrêté(s) (protégé ou changé depuis l’’affichage).' -f $i.Nom, $echecs) }
            }
            Start-Sleep -Milliseconds 600
            Update-GrilleProcessus
        }
    })

    # ----- Services -----
    $UI.BtnSvcActualiser.Add_Click({ Invoke-Securise { Update-GrilleServices } })
    $UI.BtnSvcDesactiver.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleServices)
            if ($script:ModeConsole) {
                # Services Xbox indispensables à la console : jamais désactivés en profil console
                $proteges = @($sel | Where-Object { $script:ServicesProtegesConsole -contains $_.Id })
                if ($proteges.Count -gt 0) {
                    Show-Message ("Service(s) nécessaire(s) à la console, non désactivé(s) : " + (($proteges | ForEach-Object { $_.Nom }) -join ', ')) -Avertissement
                    $sel = @($sel | Where-Object { $script:ServicesProtegesConsole -notcontains $_.Id })
                }
            }
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un service.'; return }
            $texte = "Désactiver les services suivants ?`n`n" + (($sel | ForEach-Object { '- ' + $_.Nom }) -join "`n")
            if ((-not $script:ModeConsole) -and (@($sel | Where-Object { $_.Id -eq 'WSearch' }).Count -gt 0)) {
                $texte += "`n`nAttention : sans Windows Search, la recherche dans Outlook et dans le menu Démarrer devient très lente."
            }
            $texte += "`n`nLa configuration d’origine est sauvegardée et peut être restaurée."
            if (-not (Confirm-Action $texte)) { return }
            $noms = @($sel | ForEach-Object { $_.Id })
            [void](Start-Tache -Nom 'Désactivation de services' -Entree @{ Noms = $noms; Fichier = $script:FichierSauvegardeServices } -Code 'Disable-ServicesOptionnels -Noms $Entree.Noms -Fichier $Entree.Fichier' -ALaFin { Update-GrilleServices })
        }
    })
    $UI.BtnSvcRestaurer.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleServices)
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un service.'; return }
            $noms = @($sel | ForEach-Object { $_.Id })
            [void](Start-Tache -Nom 'Restauration de services' -Entree @{ Noms = $noms; Fichier = $script:FichierSauvegardeServices } -Code 'Restore-ServicesOptionnels -Noms $Entree.Noms -Fichier $Entree.Fichier' -ALaFin { Update-GrilleServices })
        }
    })

    # ----- Applications préinstallées -----
    $UI.BtnAppsActualiser.Add_Click({ Invoke-Securise { Update-GrilleApps } })
    $UI.BtnAppsParametres.Add_Click({ Invoke-Securise { Start-Process 'ms-settings:appsfeatures' } })
    $UI.BtnAppsSupprimer.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleApps)
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins une application.'; return }
            $texte = "Supprimer les applications suivantes pour ce compte ?`n`n" + (($sel | ForEach-Object { '- ' + $_.Nom }) -join "`n") + "`n`nLa plupart se réinstallent depuis le Microsoft Store, sauf mention contraire dans la colonne Avis et sauf si l’entreprise bloque le Store."
            if (-not (Confirm-Action $texte)) { return }
            $paquets = @($sel | ForEach-Object { $_.Id })
            $motif = ''
            if ($script:ModeConsole) { $motif = $script:MotifAppsProtegees }
            [void](Start-Tache -Nom 'Suppression d’’applications' -Entree @{ Paquets = $paquets; Motif = $motif } -Code 'Remove-AppsPreinstallees -Paquets $Entree.Paquets -MotifProtege $Entree.Motif' -ALaFin { Update-GrilleApps })
        }
    })

    # ----- Applications Store en arrière-plan -----
    $UI.BtnBloquerArrierePlan.Add_Click({
        Invoke-Securise {
            $texte = "Bloquer l’arrière-plan des applications du Microsoft Store pour tous les utilisateurs du PC ?`n`nNotifications et synchronisation de ces applications peuvent cesser lorsqu’elles sont fermées (effet sur le nouvel Outlook et le nouveau Teams non vérifié). Réversible avec « Rétablir le réglage par défaut »."
            if (-not (Confirm-Action $texte)) { return }
            [Microsoft.Win32.Registry]::SetValue($script:CleConfidentialite, 'LetAppsRunInBackground', 2, [Microsoft.Win32.RegistryValueKind]::DWord)
            Write-Journal 'Applications Store : arrière-plan bloqué (effet après redémarrage des applications ou du PC).'
            Update-EtatArrierePlan
        }
    })
    $UI.BtnRetablirArrierePlan.Add_Click({
        Invoke-Securise {
            $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SOFTWARE\Policies\Microsoft\Windows\AppPrivacy', $true)
            if ($k) {
                $k.DeleteValue('LetAppsRunInBackground', $false)
                $k.Close()
            }
            Write-Journal 'Applications Store : réglage par défaut rétabli.'
            Update-EtatArrierePlan
        }
    })

    # ----- Logiciels installés -----
    $UI.BtnLogicielsActualiser.Add_Click({ Invoke-Securise { Update-GrilleLogiciels } })
    $UI.BtnLogicielsDesinstaller.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleLogiciels)
            $proteges = @($sel | Where-Object { ([string]$_.Avis).StartsWith('Protégé') })
            if ($proteges.Count -gt 0) {
                Show-Message ("Logiciel(s) protégé(s), non désinstallé(s) :`n" + (($proteges | ForEach-Object { '- ' + $_.Nom }) -join "`n")) -Avertissement
                $sel = @($sel | Where-Object { -not ([string]$_.Avis).StartsWith('Protégé') })
            }
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un logiciel non protégé.'; return }
            $dossiersOD = @(Get-DossiersOneDrive)
            if ((@($sel | Where-Object { $_.Nom -match '(?i)OneDrive' }).Count -gt 0) -and ($dossiersOD.Count -gt 0)) {
                $alerte = "Vos dossiers " + ($dossiersOD -join ', ') + " sont sauvegardés dans OneDrive.`n`nAvant de désinstaller OneDrive : ouvrez ses paramètres, arrêtez la sauvegarde de ces dossiers et vérifiez que vos fichiers (sauvegardes de jeux, captures) sont bien présents sur la console. Les fichiers « en ligne uniquement » restent sur OneDrive.com mais ne seraient plus accessibles ici.`n`nContinuer quand même ?"
                if (-not (Confirm-Action $alerte)) { return }
            }
            $texte = "Désinstaller les logiciels suivants ?`n`n" + (($sel | ForEach-Object { '- ' + $_.Nom }) -join "`n") + "`n`nChaque désinstalleur s’ouvre l’un après l’autre : suivez ses fenêtres. Créez un point de restauration avant si besoin (onglet Maintenance)."
            if (-not (Confirm-Action $texte)) { return }
            $liste = @($sel | ForEach-Object { @{ Nom = $_.Nom; Commande = $_.Chemin } })
            [void](Start-Tache -Nom 'Désinstallation de logiciels' -Entree @{ Logiciels = $liste } -Code 'Invoke-DesinstallationLogiciels -Logiciels $Entree.Logiciels' -ALaFin { Update-GrilleLogiciels; Update-GrilleProcessus })
        }
    })

    # ----- Console -----
    $UI.ChkModeConsole.Add_Click({
        Invoke-Securise {
            $nouveau = [bool]$UI.ChkModeConsole.IsChecked
            if ($nouveau -eq $script:ModeConsole) { return }
            $script:ModeConsole = $nouveau
            if ($nouveau) { Write-Journal 'Profil console ROG Xbox Ally activé.' } else { Write-Journal 'Profil console ROG Xbox Ally désactivé.' }
            Update-Entete
            Update-ProfilConsole
            # Les listes de l'onglet Logiciels dépendent du profil : rechargées seulement si l'onglet a déjà été ouvert
            if ($script:OngletsCharges.ContainsKey('OngletLogiciels')) {
                Update-GrilleServices
                Update-GrilleApps
                Update-GrilleLogiciels
                Update-EtatArrierePlan
            }
        }
    })
    $UI.BtnPreparerSession.Add_Click({ Invoke-Securise { Invoke-PreparationSession } })
    $UI.BtnPreparerSessionTB.Add_Click({ Invoke-Securise { Invoke-PreparationSession } })
    $UI.BtnFinSession.Add_Click({ Invoke-Securise { Invoke-FinSession } })
    $UI.BtnFinSessionTB.Add_Click({ Invoke-Securise { Invoke-FinSession } })
    $UI.BtnReglagesActualiser.Add_Click({ Invoke-Securise { Update-GrilleReglages } })
    $UI.BtnReglagesAppliquer.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleReglages)
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un réglage.'; return }
            $texte = "Appliquer les réglages suivants ?`n`n" + (($sel | ForEach-Object { '- ' + $_.Nom }) -join "`n") + "`n`nLes valeurs d’origine sont sauvegardées. Certains réglages prennent effet après redémarrage de l’application concernée ou de la console."
            if (-not (Confirm-Action $texte)) { return }
            foreach ($i in $sel) {
                $r = Get-ReglageParId -Id $i.Id
                if ($r) { try { Invoke-AppliquerReglage -Reglage $r } catch { Write-Journal ('{0} : échec ({1})' -f $r.Nom, $_.Exception.Message) } }
            }
            Update-GrilleReglages
        }
    })
    $UI.BtnReglagesRestaurer.Add_Click({
        Invoke-Securise {
            $sel = @(Get-Selection $UI.GrilleReglages)
            if ($sel.Count -eq 0) { Show-Message 'Cochez au moins un réglage à restaurer.'; return }
            foreach ($i in $sel) {
                $r = Get-ReglageParId -Id $i.Id
                if ($r) { try { Invoke-RestaurerReglage -Reglage $r } catch { Write-Journal ('{0} : échec ({1})' -f $r.Nom, $_.Exception.Message) } }
            }
            Update-GrilleReglages
        }
    })
    $UI.BtnVerifierSecurite.Add_Click({
        Invoke-Securise {
            [void](Start-Tache -Nom 'Vérification de la sécurité' -Code '$Sync.Resultat = Get-EtatSecuriteJeu' -ALaFin { Show-EtatSecurite -Etat $Sync.Resultat })
        }
    })
    $UI.BtnDesactiverSecurite.Add_Click({
        Invoke-Securise {
            $texte = "Désactiver « Intégrité de la mémoire » et « Plateforme de machine virtuelle » ?`n`nMicrosoft indique que l’appareil devient plus vulnérable à certaines menaces. Le gain en jeu n’est pas mesuré sur cette console et n’est pas garanti (estimation de 8 % sur un PC de bureau, probablement moins à 30 images par seconde). L’état d’origine est sauvegardé et peut être rétabli avec « Réactiver la protection ». Secure Boot et le TPM ne sont pas touchés."
            $sensibles = @(Get-JeuxAntiTricheSensibles)
            if ($sensibles.Count -gt 0) {
                $texte += "`n`nATTENTION : " + ($sensibles -join ', ') + " détecté sur cette console. Ces jeux peuvent refuser de démarrer ou restreindre des modes quand la protection est désactivée. Il est conseillé de NE PAS la désactiver."
            } else {
                $texte += "`n`nÀ savoir : Riot Vanguard (Valorant, League of Legends) et les tournois Fortnite peuvent exiger cette protection. Aucun de ces jeux n'a été détecté."
            }
            if (-not (Confirm-Action $texte)) { return }
            if (-not (Confirm-Action 'Confirmez-vous la baisse de protection ? Un redémarrage sera nécessaire.')) { return }
            [void](Start-Tache -Nom 'Désactivation de la protection pour le jeu' -Entree @{ Fichier = $script:FichierSauvegardeSecurite } -Code 'Set-SecuriteJeu -Desactiver $true -Fichier $Entree.Fichier; $Sync.Resultat = Get-EtatSecuriteJeu' -ALaFin {
                Show-EtatSecurite -Etat $Sync.Resultat
                Show-Message 'Opération terminée : vérifiez le journal, puis redémarrez la console pour appliquer le changement.'
            })
        }
    })
    $UI.BtnReactiverSecurite.Add_Click({
        Invoke-Securise {
            if (-not (Confirm-Action 'Rétablir « Intégrité de la mémoire » et « Plateforme de machine virtuelle » dans leur état d’’origine ?')) { return }
            [void](Start-Tache -Nom 'Réactivation de la protection' -Entree @{ Fichier = $script:FichierSauvegardeSecurite } -Code 'Set-SecuriteJeu -Desactiver $false -Fichier $Entree.Fichier; $Sync.Resultat = Get-EtatSecuriteJeu' -ALaFin {
                Show-EtatSecurite -Etat $Sync.Resultat
                Show-Message 'Opération terminée : vérifiez le journal, puis redémarrez la console pour appliquer le changement.'
            })
        }
    })
    $UI.BtnCopierProfils.Add_Click({ Invoke-Securise { Set-PressePapiers $UI.TxtProfilsVentilation.Text; Write-Journal 'Profils de ventilation et de puissance copiés dans le presse-papiers.' } })
    $UI.BtnCopierAmd.Add_Click({ Invoke-Securise { Set-PressePapiers $UI.TxtAmdGlobal.Text; Write-Journal 'Réglages AMD copiés dans le presse-papiers.' } })

    $UI.BtnParamModeJeu.Add_Click({ Invoke-Securise { Start-Process 'ms-settings:gaming-gamemode' } })
    $UI.BtnParamGraphiques.Add_Click({ Invoke-Securise { Start-Process 'ms-settings:display-advancedgraphics' } })

    # ----- Maintenance -----
    $UI.BtnToutRetablir.Add_Click({ Invoke-Securise { Invoke-ToutRetablir } })
    $UI.BtnPointRestauration.Add_Click({
        Invoke-Securise { [void](Start-Tache -Nom 'Point de restauration' -Code 'New-PointRestauration | Out-Null') }
    })
    $UI.BtnActiverProtection.Add_Click({
        Invoke-Securise {
            if (-not (Confirm-Action ('Activer la protection du système sur {0} ? Windows réserve alors une partie du disque aux points de restauration.' -f $env:SystemDrive))) { return }
            Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction Stop
            Write-Journal ('Protection du système activée sur {0}.' -f $env:SystemDrive)
        }
    })
    $UI.BtnRestaurationSysteme.Add_Click({ Invoke-Securise { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\rstrui.exe') } })
    $UI.BtnDism.Add_Click({ Invoke-Securise { Start-Console -Titre 'DISM - reparation de l image Windows' -Commande 'DISM /Online /Cleanup-Image /RestoreHealth' } })
    $UI.BtnSfc.Add_Click({ Invoke-Securise { Start-Console -Titre 'SFC - verification des fichiers systeme' -Commande 'sfc /scannow' } })
    $UI.BtnDismNettoyage.Add_Click({
        Invoke-Securise {
            if (-not (Confirm-Action 'Nettoyer les composants Windows ? Les anciennes versions des mises à jour installées seront supprimées.')) { return }
            Start-Console -Titre 'DISM - nettoyage des composants' -Commande 'DISM /Online /Cleanup-Image /StartComponentCleanup'
        }
    })
    $UI.BtnOptimiserDisques.Add_Click({
        Invoke-Securise { [void](Start-Tache -Nom 'Optimisation des disques' -Code 'Invoke-OptimisationDisques') }
    })
    $UI.BtnAppliquerAlimentation.Add_Click({
        Invoke-Securise {
            $ci = $UI.ComboAlimentation.SelectedItem
            if (-not $ci) { Show-Message 'Choisissez un mode d’’alimentation.'; return }
            $sortie = & powercfg.exe /setactive ([string]$ci.Tag) 2>&1
            if ($LASTEXITCODE -eq 0) { Write-Journal ('Mode d’’alimentation appliqué : ' + $ci.Content) }
            else { Write-Journal ('Échec du changement de mode : ' + (($sortie | Out-String).Trim())) }
            Update-ListeAlimentation
        }
    })
    $UI.BtnAjouterPerformances.Add_Click({
        Invoke-Securise {
            # Évite de créer un doublon à chaque clic
            $existant = @(Get-PlansAlimentation | Where-Object { ($_.Guid -ieq '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c') -or ($_.Nom -match 'Performances élevées|High performance') })
            if ($existant.Count -gt 0) { Show-Message 'Le mode Performances élevées est déjà dans la liste.'; return }
            $sortie = & powercfg.exe -duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>&1
            if ($LASTEXITCODE -eq 0) { Write-Journal 'Mode Performances élevées ajouté à la liste.' }
            else { Write-Journal ('Mode Performances élevées indisponible sur ce PC : ' + (($sortie | Out-String).Trim())) }
            Update-ListeAlimentation
        }
    })
    $UI.BtnDns.Add_Click({ Invoke-Securise { Clear-CacheDns } })
    $UI.BtnEffetsVisuels.Add_Click({ Invoke-Securise { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\SystemPropertiesPerformance.exe') } })
    $UI.BtnOuvrirJournal.Add_Click({ Invoke-Securise { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $script:DossierDonnees) } })

    #@@HANDLERS@@

    # ----- Chargement différé des onglets de la base -----
    $script:InitOnglets['OngletConsole']     = { Update-GrilleReglages }
    $script:InitOnglets['OngletNettoyage']   = { Initialize-GrilleNettoyage }
    $script:InitOnglets['OngletDemarrage']   = { Update-GrilleDemarrage }
    $script:InitOnglets['OngletLogiciels']   = { Update-GrilleLogiciels; Update-GrilleProcessus; Update-GrilleServices; Update-GrilleApps; Update-EtatArrierePlan }
    $script:InitOnglets['OngletMaintenance'] = { Update-ListeAlimentation }

    # ----- Ouverture et fermeture -----
    $script:Fenetre.Add_ContentRendered({
        Write-Journal ('Optimiseur PC {0} démarré. Journal enregistré dans {1}' -f $script:AppVersion, $script:FichierJournal)
        if ($script:ErreurCompilationGroupee) {
            Write-Journal ('Compilation groupée des modules impossible ; chaque module a été compilé séparément. Détail : ' + $script:ErreurCompilationGroupee)
        }
        # Chargement immédiat : uniquement ce qui est visible à l'ouverture. Les autres onglets se chargent
        # à leur première ouverture (voir $script:InitOnglets), ce qui raccourcit nettement le démarrage.
        $etapes = @(
            @{ Nom = 'profil console';           Action = { Update-ProfilConsole } },
            @{ Nom = 'profils et réglages AMD';  Action = { Update-TextesConsole } },
            @{ Nom = 'tableau de bord';          Action = { Update-TableauDeBord } }
        )
        $script:Fenetre.Cursor = [System.Windows.Input.Cursors]::Wait
        foreach ($etape in $etapes) {
            Set-Statut ('Chargement : ' + $etape.Nom + '...')
            try { & $etape.Action } catch { Write-Journal ('Chargement {0} impossible : {1}' -f $etape.Nom, $_.Exception.Message) }
        }
        # Blocs de démarrage des modules (légers : les travaux longs passent par Add-TacheEnAttente)
        foreach ($blocDemarrage in @($script:InitDemarrage)) {
            try { & $blocDemarrage } catch { Write-Journal ('Chargement d’’un module impossible : ' + $_.Exception.Message) }
        }
        $script:Fenetre.Cursor = $null
        Set-Statut 'Prêt.'
        $script:OngletsCharges['OngletTableau'] = $true
        if ($script:ModeConsole) {
            Write-Journal ('Profil console ROG Xbox Ally actif ({0}). Xbox, Game Bar, Armoury Crate, AMD et vos lanceurs sont protégés.' -f $script:Appareil.Modele)
            # Onglet d'accueil du profil console : le bilan s'il existe, sinon l'onglet Console
            if ($script:UI['OngletBilan']) { $script:UI.Onglets.SelectedItem = $script:UI['OngletBilan'] }
            else { $script:UI.Onglets.SelectedItem = $script:UI['OngletConsole'] }
        }
        if ($script:PcGere) {
            Write-Journal "PC géré par l'entreprise détecté (domaine ou gestion MDM). Demandez l'accord du service informatique avant de modifier services, démarrage ou applications."
        }
        if ($script:AutreCompte) {
            $avis = "La session administrateur appartient au compte {0}, différent du compte ouvert sur ce PC.`n`nFichiers temporaires utilisateur, caches, corbeille, programmes au démarrage « utilisateur » et applications préinstallées concernent ce compte administrateur, pas le vôtre. Ces éléments sont décochés par défaut dans le nettoyage et exclus de l’optimisation rapide." -f $script:CompteAdmin
            Write-Journal ('Session administrateur ouverte avec un autre compte : ' + $script:CompteAdmin)
            Show-Message $avis -Avertissement
        }
    })

    $script:Fenetre.Add_Closing({
        param($expediteur, $e)
        if ($script:Tache) {
            if (-not (Confirm-Action 'Une tâche est en cours. Fermer quand même ? Elle sera interrompue (quelques secondes).')) { $e.Cancel = $true }
        }
    })

    $script:Minuterie.Start()
    [OptimiseurPC.Affichage]::MasquerConsole()
    [void]$script:Fenetre.ShowDialog()
    $script:Minuterie.Stop()
    # Arrêt propre d'une tâche encore active (exécute ses blocs finally : relance des services, etc.)
    if ($script:Tache) {
        try {
            $arret = $script:Tache.PS.BeginStop($null, $null)
            [void]$arret.AsyncWaitHandle.WaitOne(20000)
        } catch { }
    }
    [Environment]::Exit(0)
}
catch {
    $messageErreur = $_.Exception.Message
    try { [IO.File]::AppendAllText($script:FichierJournal, ('{0:yyyy-MM-dd HH:mm:ss} ERREUR FATALE : {1}{2}' -f (Get-Date), $messageErreur, [Environment]::NewLine), [Text.Encoding]::UTF8) } catch { }
    [void][System.Windows.MessageBox]::Show(("Erreur au démarrage de l’Optimiseur PC :`n`n{0}" -f $messageErreur), 'Optimiseur PC', 'OK', 'Error')
}
