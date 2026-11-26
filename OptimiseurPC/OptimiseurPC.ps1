#Requires -Version 5.1
<#
    Optimiseur PC pour Windows 11
    Version 1.4 - novembre 2026 (profil console ROG Xbox Ally X : bilan, mode Xbox, jeux, mesure, réseau et jeu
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

# ===== module console : définitions C# =====
$CodeCSharpXbm = @'
using System;
using System.Runtime.InteropServices;

namespace OptimiseurPC
{
    public static class XbmEtat
    {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr LoadLibraryExW(string nom, IntPtr reserve, uint options);

        [DllImport("kernel32.dll", CharSet = CharSet.Ansi, SetLastError = true, ExactSpelling = true)]
        private static extern IntPtr GetProcAddress(IntPtr module, string nom);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool FreeLibrary(IntPtr module);

        // Documentation Microsoft : BOOL IsApiSetImplemented(PCSTR Contract), api-ms-win-core-apiquery-l2-1-0.dll
        [DllImport("api-ms-win-core-apiquery-l2-1-0.dll", CharSet = CharSet.Ansi, ExactSpelling = true)]
        private static extern bool IsApiSetImplemented(string contrat);

        [UnmanagedFunctionPointer(CallingConvention.Winapi)]
        private delegate int FonctionModeXbox(IntPtr sortie);

        private const uint LOAD_LIBRARY_SEARCH_SYSTEM32 = 0x00000800;
        public const string EnsembleApi = "api-ms-win-gaming-experience-l1-1-0";
        public const string NomFonction = "IsGamingFullScreenExperienceActive";

        private static string _diagnostic = "non lu";
        public static string Diagnostic { get { return _diagnostic; } }

        // -1 : API absente ou illisible ; 0 : mode Xbox inactif ; 1 : mode Xbox actif
        public static int Lire()
        {
            string requete;
            try { requete = IsApiSetImplemented(EnsembleApi) ? "oui" : "non"; }
            catch (Exception) { requete = "fonction indisponible"; }

            IntPtr module = IntPtr.Zero;
            try
            {
                module = LoadLibraryExW(EnsembleApi + ".dll", IntPtr.Zero, LOAD_LIBRARY_SEARCH_SYSTEM32);
                if (module == IntPtr.Zero)
                {
                    _diagnostic = "IsApiSetImplemented : " + requete + " ; module absent (erreur " + Marshal.GetLastWin32Error().ToString() + ")";
                    return -1;
                }
                IntPtr adresse = GetProcAddress(module, NomFonction);
                if (adresse == IntPtr.Zero)
                {
                    _diagnostic = "IsApiSetImplemented : " + requete + " ; module chargé ; fonction absente";
                    return -1;
                }
                FonctionModeXbox appel = (FonctionModeXbox)Marshal.GetDelegateForFunctionPointer(adresse, typeof(FonctionModeXbox));
                IntPtr tampon = Marshal.AllocHGlobal(8);
                int retour;
                int sortie;
                try
                {
                    Marshal.WriteInt64(tampon, 0);
                    retour = appel(tampon);
                    sortie = Marshal.ReadInt32(tampon);
                }
                finally
                {
                    Marshal.FreeHGlobal(tampon);
                }
                _diagnostic = "IsApiSetImplemented : " + requete + " ; fonction trouvée ; retour : " + retour.ToString() + " ; sortie : " + sortie.ToString();
                // Forme « BOOL f(void) » : le retour porte l'état. Forme « HRESULT f(BOOL*) » : la sortie porte l'état,
                // et un retour négatif signale un échec.
                if (sortie != 0) { return 1; }
                if (retour < 0) { return -1; }
                return ((retour & 0xFF) != 0) ? 1 : 0;
            }
            catch (Exception ex)
            {
                _diagnostic = "IsApiSetImplemented : " + requete + " ; erreur : " + ex.Message;
                return -1;
            }
            finally
            {
                if (module != IntPtr.Zero) { FreeLibrary(module); }
            }
        }
    }
}
'@
$CodeCSharpVei = @'
using System;
using System.Runtime.InteropServices;

namespace OptimiseurPC
{
    public static class VeiAlimentation
    {
        [DllImport("powrprof.dll")]
        private static extern uint PowerGetActiveScheme(IntPtr racine, out IntPtr schema);

        [DllImport("powrprof.dll")]
        private static extern uint PowerReadACValueIndex(IntPtr racine, ref Guid schema, ref Guid sousGroupe, ref Guid reglage, out uint valeur);

        [DllImport("powrprof.dll")]
        private static extern uint PowerReadDCValueIndex(IntPtr racine, ref Guid schema, ref Guid sousGroupe, ref Guid reglage, out uint valeur);

        [DllImport("powrprof.dll")]
        [return: MarshalAs(UnmanagedType.U1)]
        private static extern bool GetPwrCapabilities([Out] byte[] capacites);

        [DllImport("kernel32.dll")]
        private static extern IntPtr LocalFree(IntPtr memoire);

        // GUID du plan d'alimentation actif, ou null
        public static string SchemaActif()
        {
            IntPtr pointeur = IntPtr.Zero;
            try
            {
                if (PowerGetActiveScheme(IntPtr.Zero, out pointeur) != 0 || pointeur == IntPtr.Zero) { return null; }
                Guid g = (Guid)Marshal.PtrToStructure(pointeur, typeof(Guid));
                return g.ToString();
            }
            catch (Exception) { return null; }
            finally
            {
                if (pointeur != IntPtr.Zero) { LocalFree(pointeur); }
            }
        }

        // Index du réglage (secteur = AC, batterie = DC) ; -1 en cas d'échec
        public static long LireIndex(string schema, string sousGroupe, string reglage, bool secteur)
        {
            try
            {
                Guid s = new Guid(schema);
                Guid g = new Guid(sousGroupe);
                Guid r = new Guid(reglage);
                uint valeur;
                uint code;
                if (secteur) { code = PowerReadACValueIndex(IntPtr.Zero, ref s, ref g, ref r, out valeur); }
                else { code = PowerReadDCValueIndex(IntPtr.Zero, ref s, ref g, ref r, out valeur); }
                if (code != 0) { return -1; }
                return (long)valeur;
            }
            catch (Exception) { return -1; }
        }

        // Octets bruts de SYSTEM_POWER_CAPABILITIES, ou null
        public static byte[] Capacites()
        {
            try
            {
                byte[] tampon = new byte[256];
                if (!GetPwrCapabilities(tampon)) { return null; }
                return tampon;
            }
            catch (Exception) { return null; }
        }
    }
}
'@
# ===== module mesure : définitions C# =====
$CodeCSharpAsus = @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace OptimiseurPC
{
    public class AsusLecture
    {
        public uint Id;
        public bool Reussi;
        public int Brut;
        public int CodeErreur;
    }

    public static class AsusAcpi
    {
        // Code de contrôle du pilote ASUS (méthode tamponnée, accès quelconque) et méthode de lecture « DSTS »
        private const uint CodeControle = 0x0022240C;
        private const uint MethodeLecture = 0x53545344;
        private const uint AccesLecture = 0x80000000;
        private const uint AccesLectureEcriture = 0xC0000000;
        private const uint PartageLectureEcriture = 0x00000003;
        private const uint OuvrirExistant = 3;
        private const uint AttributNormal = 0x00000080;
        public const string Peripherique = "\\\\.\\ATKACPI";

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern SafeFileHandle CreateFile(string nom, uint acces, uint partage, IntPtr securite, uint creation, uint attributs, IntPtr modele);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool DeviceIoControl(SafeFileHandle peripherique, uint code, byte[] entree, int tailleEntree, byte[] sortie, int tailleSortie, out int octetsRendus, IntPtr chevauchement);

        // Ouvre le périphérique : d'abord en lecture seule, puis comme G-Helper (lecture-écriture du descripteur,
        // ce qui n'écrit rien dans le matériel) si le pilote refuse le premier mode.
        private static SafeFileHandle Ouvrir(bool lectureSeule, out int erreur)
        {
            uint acces = lectureSeule ? AccesLecture : AccesLectureEcriture;
            SafeFileHandle h = CreateFile(Peripherique, acces, PartageLectureEcriture, IntPtr.Zero, OuvrirExistant, AttributNormal, IntPtr.Zero);
            erreur = 0;
            if (h.IsInvalid)
            {
                erreur = Marshal.GetLastWin32Error();
                h.Dispose();
                return null;
            }
            return h;
        }

        // Présence du périphérique : renvoie 0 si l'ouverture réussit, sinon le code d'erreur Windows (2 = absent).
        public static int TesterPresence()
        {
            int erreur;
            SafeFileHandle h = Ouvrir(true, out erreur);
            if (h == null) { h = Ouvrir(false, out erreur); }
            if (h == null) { return erreur == 0 ? -1 : erreur; }
            h.Dispose();
            return 0;
        }

        // Tampon d'appel : identifiant de méthode (4 octets), longueur des arguments (4 octets), puis les arguments :
        // identifiant du capteur (4 octets) et un mot nul (4 octets). Réponse : entier signé sur les 4 premiers octets.
        private static bool LireUn(SafeFileHandle h, uint id, out int brut, out int erreur)
        {
            byte[] entree = new byte[16];
            BitConverter.GetBytes(MethodeLecture).CopyTo(entree, 0);
            BitConverter.GetBytes((uint)8).CopyTo(entree, 4);
            BitConverter.GetBytes(id).CopyTo(entree, 8);
            byte[] sortie = new byte[16];
            int rendus;
            brut = 0;
            erreur = 0;
            if (!DeviceIoControl(h, CodeControle, entree, entree.Length, sortie, sortie.Length, out rendus, IntPtr.Zero))
            {
                erreur = Marshal.GetLastWin32Error();
                return false;
            }
            brut = BitConverter.ToInt32(sortie, 0);
            return true;
        }

        // Lit une liste de capteurs. Ne lève pas d'exception : chaque résultat indique sa réussite.
        public static AsusLecture[] Lire(uint[] identifiants)
        {
            AsusLecture[] resultats = new AsusLecture[identifiants.Length];
            for (int i = 0; i < identifiants.Length; i++)
            {
                resultats[i] = new AsusLecture();
                resultats[i].Id = identifiants[i];
            }
            int erreur;
            bool lectureSeule = true;
            SafeFileHandle h = Ouvrir(true, out erreur);
            if (h == null) { lectureSeule = false; h = Ouvrir(false, out erreur); }
            if (h == null)
            {
                for (int i = 0; i < resultats.Length; i++) { resultats[i].CodeErreur = erreur == 0 ? -1 : erreur; }
                return resultats;
            }
            try
            {
                for (int i = 0; i < identifiants.Length; i++)
                {
                    int brut;
                    bool ok = LireUn(h, identifiants[i], out brut, out erreur);
                    if (!ok && lectureSeule && i == 0)
                    {
                        // Le pilote peut exiger un descripteur ouvert en lecture-écriture (comme G-Helper) : un seul nouvel essai
                        int erreur2;
                        SafeFileHandle h2 = Ouvrir(false, out erreur2);
                        if (h2 != null)
                        {
                            h.Dispose();
                            h = h2;
                            lectureSeule = false;
                            ok = LireUn(h, identifiants[i], out brut, out erreur);
                        }
                    }
                    resultats[i].Reussi = ok;
                    resultats[i].Brut = brut;
                    resultats[i].CodeErreur = ok ? 0 : erreur;
                }
            }
            finally
            {
                h.Dispose();
            }
            return resultats;
        }
    }
}
'@
$CodeCSharpStoDebit = @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace OptimiseurPC
{
    public static class StoDebit
    {
        private const uint AccesLecture = 0x80000000;
        private const uint AccesEcriture = 0x40000000;
        private const uint PartageLecture = 0x00000001;
        private const uint CreerToujours = 2;
        private const uint OuvrirExistant = 3;
        private const uint SansCache = 0x20000000;
        private const uint EcritureDirecte = 0x80000000;
        private const uint LectureSequentielle = 0x08000000;
        private const uint MemCommit = 0x1000;
        private const uint MemReserve = 0x2000;
        private const uint MemRelease = 0x8000;
        private const uint PageLectureEcriture = 0x04;
        public const int TailleBloc = 4 * 1024 * 1024;

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern SafeFileHandle CreateFile(string nom, uint acces, uint partage, IntPtr securite, uint creation, uint attributs, IntPtr modele);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool WriteFile(SafeFileHandle fichier, IntPtr tampon, uint taille, out uint ecrits, IntPtr chevauchement);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool ReadFile(SafeFileHandle fichier, IntPtr tampon, uint taille, out uint lus, IntPtr chevauchement);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool FlushFileBuffers(SafeFileHandle fichier);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr VirtualAlloc(IntPtr adresse, UIntPtr taille, uint type, uint protection);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool VirtualFree(IntPtr adresse, UIntPtr taille, uint type);

        private static IntPtr Allouer()
        {
            IntPtr p = VirtualAlloc(IntPtr.Zero, new UIntPtr((uint)TailleBloc), MemCommit | MemReserve, PageLectureEcriture);
            if (p == IntPtr.Zero) { throw new Win32Exception(Marshal.GetLastWin32Error()); }
            return p;
        }

        // Écrit tailleMo mébioctets sans cache ; renvoie le débit en Mo/s (1 Mo = 1 048 576 octets).
        public static double Ecrire(string chemin, int tailleMo)
        {
            long total = (long)tailleMo * 1024L * 1024L;
            int blocs = (int)(total / TailleBloc);
            if (blocs < 1) { throw new ArgumentException("Taille trop petite."); }
            IntPtr tampon = Allouer();
            try
            {
                // Données pseudo-aléatoires : évite qu'un contrôleur compresse des blocs de zéros
                byte[] donnees = new byte[TailleBloc];
                new Random(1303).NextBytes(donnees);
                Marshal.Copy(donnees, 0, tampon, TailleBloc);
                using (SafeFileHandle h = CreateFile(chemin, AccesEcriture, 0, IntPtr.Zero, CreerToujours, SansCache | EcritureDirecte, IntPtr.Zero))
                {
                    if (h.IsInvalid) { throw new Win32Exception(Marshal.GetLastWin32Error()); }
                    Stopwatch chrono = Stopwatch.StartNew();
                    for (int i = 0; i < blocs; i++)
                    {
                        uint ecrits;
                        if (!WriteFile(h, tampon, (uint)TailleBloc, out ecrits, IntPtr.Zero)) { throw new Win32Exception(Marshal.GetLastWin32Error()); }
                    }
                    FlushFileBuffers(h);
                    chrono.Stop();
                    double secondes = chrono.Elapsed.TotalSeconds;
                    if (secondes <= 0) { return 0; }
                    return ((double)blocs * TailleBloc / 1048576.0) / secondes;
                }
            }
            finally
            {
                VirtualFree(tampon, UIntPtr.Zero, MemRelease);
            }
        }

        // Relit le fichier sans cache ; renvoie le débit en Mo/s.
        public static double Lire(string chemin)
        {
            IntPtr tampon = Allouer();
            try
            {
                using (SafeFileHandle h = CreateFile(chemin, AccesLecture, PartageLecture, IntPtr.Zero, OuvrirExistant, SansCache | LectureSequentielle, IntPtr.Zero))
                {
                    if (h.IsInvalid) { throw new Win32Exception(Marshal.GetLastWin32Error()); }
                    long total = 0;
                    Stopwatch chrono = Stopwatch.StartNew();
                    while (true)
                    {
                        uint lus;
                        if (!ReadFile(h, tampon, (uint)TailleBloc, out lus, IntPtr.Zero)) { throw new Win32Exception(Marshal.GetLastWin32Error()); }
                        if (lus == 0) { break; }
                        total += lus;
                    }
                    chrono.Stop();
                    double secondes = chrono.Elapsed.TotalSeconds;
                    if (secondes <= 0 || total == 0) { return 0; }
                    return ((double)total / 1048576.0) / secondes;
                }
            }
            finally
            {
                VirtualFree(tampon, UIntPtr.Zero, MemRelease);
            }
        }
    }
}
'@
# ===== module reseau : définitions C# =====
$CodeCSharpWifi = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace OptimiseurPC
{
    // Une interface Wi-Fi lue par l'API native. -1 = valeur non lue ; les champs Code* gardent le code Win32
    // de l'appel (0 = lu, 5 = accès refusé, 87 = opcode inconnu de cette version, 5023 = interface non connectée).
    public class WifiInterface
    {
        public string Guid = "";
        public string Description = "";
        public int EtatInterface = -1;
        // Connexion en cours (opcode 7) : exige le consentement de localisation depuis Windows 11 24H2
        public int CodeConnexion = -1;
        public string Profil = "";
        public string Ssid = "";
        public int Phy = -1;
        public int QualiteSignal = -1;
        public long DebitReceptionKbps = -1;
        public long DebitEmissionKbps = -1;
        // Qualité temps réel (opcode 19, préversion Microsoft) : sans consentement de localisation
        public int CodeTempsReel = -1;
        public int TempsReelPhy = -1;
        public int TempsReelQualite = -1;
        public long TempsReelReception = -1;
        public long TempsReelEmission = -1;
        public int TempsReelNbLiens = 0;
        public long TempsReelFrequenceBrute = -1;
        public long TempsReelLargeurBrute = -1;
        public int TempsReelRssi = 0;
        public bool TempsReelRssiLu = false;
        // Canal (opcode 8, ULONG) et RSSI (opcode 0x10000102, LONG en dBm)
        public int CodeCanal = -1;
        public long Canal = -1;
        public int CodeRssi = -1;
        public int Rssi = 0;
        // Balayage en arrière-plan (opcode 2) et mode diffusion multimédia (opcode 3) : -1 inconnu, 0 non, 1 oui
        public int BalayageActif = -1;
        public int ModeDiffusion = -1;
    }

    public class WifiLecture
    {
        // 0 = succès ; sinon code Win32 de WlanOpenHandle / WlanEnumInterfaces ; -1 = exception
        public int Code = 0;
        public string Message = "";
        public WifiInterface[] Interfaces = new WifiInterface[0];
    }

    public class WifiResultatFlux
    {
        public int CodeOuverture = -1;
        public int CodeBalayage = -1;
        public int CodeDiffusion = -1;
        public string Message = "";
    }

    public static class WifiNatif
    {
        public const uint OpBalayageArrierePlan = 2;   // wlan_intf_opcode_background_scan_enabled (BOOL)
        public const uint OpModeDiffusion = 3;         // wlan_intf_opcode_media_streaming_mode (BOOL)
        public const uint OpConnexionCourante = 7;     // wlan_intf_opcode_current_connection
        public const uint OpCanal = 8;                 // wlan_intf_opcode_channel_number
        public const uint OpQualiteTempsReel = 19;     // wlan_intf_opcode_realtime_connection_quality
        public const uint OpRssi = 0x10000102;         // wlan_intf_opcode_rssi

        // WLAN_INTERFACE_INFO : GUID (16) + WCHAR[256] (512) + WLAN_INTERFACE_STATE (4)
        private const int TailleInfoInterface = 532;
        // WLAN_CONNECTION_ATTRIBUTES lu jusqu'à ulTxRate inclus (588 octets ; 604 avec la sécurité)
        private const int TailleMinConnexion = 588;
        // WLAN_REALTIME_CONNECTION_QUALITY : en-tête de 24 octets puis liens de 272 octets
        // (UCHAR + 3 octets de bourrage, 3 x 4 octets, WLAN_RATE_SET de 4 + 126 x 2 octets : taille à valider)
        private const int TailleEnteteTempsReel = 24;
        private const int TailleLienTempsReel = 272;

        [DllImport("wlanapi.dll")]
        private static extern uint WlanOpenHandle(uint dwClientVersion, IntPtr pReserved, out uint pdwNegotiatedVersion, out IntPtr phClientHandle);

        [DllImport("wlanapi.dll")]
        private static extern uint WlanCloseHandle(IntPtr hClientHandle, IntPtr pReserved);

        [DllImport("wlanapi.dll")]
        private static extern uint WlanEnumInterfaces(IntPtr hClientHandle, IntPtr pReserved, out IntPtr ppInterfaceList);

        [DllImport("wlanapi.dll")]
        private static extern uint WlanQueryInterface(IntPtr hClientHandle, ref Guid pInterfaceGuid, uint OpCode, IntPtr pReserved, out uint pdwDataSize, out IntPtr ppData, IntPtr pWlanOpcodeValueType);

        [DllImport("wlanapi.dll")]
        private static extern uint WlanSetInterface(IntPtr hClientHandle, ref Guid pInterfaceGuid, uint OpCode, uint dwDataSize, IntPtr pData, IntPtr pReserved);

        [DllImport("wlanapi.dll")]
        private static extern void WlanFreeMemory(IntPtr pMemory);

        // Handle gardé ouvert pendant le mode flux : selon Microsoft, le balayage reste coupé tant qu'au moins un
        // client le demande ; le garder ouvert évite de dépendre du comportement à la fermeture (non documenté).
        private static readonly object Verrou = new object();
        private static IntPtr handleFlux = IntPtr.Zero;
        private static Guid guidFlux = System.Guid.Empty;

        public static bool ModeFluxActif { get { return handleFlux != IntPtr.Zero; } }
        public static string InterfaceModeFlux { get { return guidFlux.ToString(); } }

        // Interroge une interface et copie la réponse dans un tableau géré ; la mémoire rendue par l'API est
        // toujours libérée par WlanFreeMemory (bloc finally).
        private static uint Interroger(IntPtr h, Guid g, uint opcode, out byte[] donnees)
        {
            donnees = null;
            uint taille = 0;
            IntPtr p = IntPtr.Zero;
            uint r = WlanQueryInterface(h, ref g, opcode, IntPtr.Zero, out taille, out p, IntPtr.Zero);
            try
            {
                if (r == 0 && p != IntPtr.Zero && taille > 0 && taille < 1048576)
                {
                    donnees = new byte[taille];
                    Marshal.Copy(p, donnees, 0, (int)taille);
                }
            }
            finally
            {
                if (r == 0 && p != IntPtr.Zero) { WlanFreeMemory(p); }
            }
            return r;
        }

        // Liste des interfaces (WLAN_INTERFACE_INFO_LIST) copiée dans un tableau géré, puis mémoire libérée
        private static byte[] EnumererInterfaces(IntPtr h, out uint code)
        {
            IntPtr p = IntPtr.Zero;
            code = WlanEnumInterfaces(h, IntPtr.Zero, out p);
            if (code != 0 || p == IntPtr.Zero) { return null; }
            try
            {
                int nombre = Marshal.ReadInt32(p, 0);
                if (nombre < 0) { nombre = 0; }
                if (nombre > 32) { nombre = 32; }
                byte[] d = new byte[8 + nombre * TailleInfoInterface];
                Marshal.Copy(p, d, 0, d.Length);
                byte[] n = BitConverter.GetBytes(nombre);
                Array.Copy(n, 0, d, 0, 4);
                return d;
            }
            finally
            {
                WlanFreeMemory(p);
            }
        }

        private static string ChaineUnicode(byte[] d, int debut, int octets)
        {
            if (d == null || debut < 0 || debut + octets > d.Length) { return ""; }
            string s = Encoding.Unicode.GetString(d, debut, octets);
            int fin = s.IndexOf('\0');
            if (fin >= 0) { s = s.Substring(0, fin); }
            return s;
        }

        private static void LireConnexion(IntPtr h, Guid g, WifiInterface w)
        {
            byte[] d;
            uint r = Interroger(h, g, OpConnexionCourante, out d);
            w.CodeConnexion = (int)r;
            if (r != 0 || d == null) { return; }
            if (d.Length < TailleMinConnexion) { w.CodeConnexion = -3; return; }
            w.Profil = ChaineUnicode(d, 8, 512);
            uint lgSsid = BitConverter.ToUInt32(d, 520);
            if (lgSsid > 32) { lgSsid = 32; }
            w.Ssid = Encoding.UTF8.GetString(d, 524, (int)lgSsid);
            w.Phy = BitConverter.ToInt32(d, 568);
            w.QualiteSignal = (int)BitConverter.ToUInt32(d, 576);
            w.DebitReceptionKbps = BitConverter.ToUInt32(d, 580);
            w.DebitEmissionKbps = BitConverter.ToUInt32(d, 584);
        }

        private static void LireTempsReel(IntPtr h, Guid g, WifiInterface w)
        {
            byte[] d;
            uint r = Interroger(h, g, OpQualiteTempsReel, out d);
            w.CodeTempsReel = (int)r;
            if (r != 0 || d == null) { return; }
            if (d.Length < TailleEnteteTempsReel) { w.CodeTempsReel = -3; return; }
            w.TempsReelPhy = BitConverter.ToInt32(d, 0);
            w.TempsReelQualite = (int)BitConverter.ToUInt32(d, 4);
            w.TempsReelReception = BitConverter.ToUInt32(d, 8);
            w.TempsReelEmission = BitConverter.ToUInt32(d, 12);
            uint liens = BitConverter.ToUInt32(d, 20);
            if (liens > 8) { liens = 8; }
            w.TempsReelNbLiens = (int)liens;
            // Lien au meilleur RSSI (un seul lien en Wi-Fi 6E ; plusieurs seulement en MLO, Wi-Fi 7)
            for (int i = 0; i < (int)liens; i++)
            {
                int debut = TailleEnteteTempsReel + i * TailleLienTempsReel;
                if (debut + 16 > d.Length) { break; }
                int rssi = BitConverter.ToInt32(d, debut + 12);
                if (!w.TempsReelRssiLu || rssi > w.TempsReelRssi)
                {
                    w.TempsReelRssi = rssi;
                    w.TempsReelRssiLu = true;
                    w.TempsReelFrequenceBrute = BitConverter.ToUInt32(d, debut + 4);
                    w.TempsReelLargeurBrute = BitConverter.ToUInt32(d, debut + 8);
                }
            }
        }

        private static void LireSimple(IntPtr h, Guid g, WifiInterface w)
        {
            byte[] d;
            uint r = Interroger(h, g, OpCanal, out d);
            w.CodeCanal = (int)r;
            if (r == 0 && d != null && d.Length >= 4) { w.Canal = BitConverter.ToUInt32(d, 0); }
            r = Interroger(h, g, OpRssi, out d);
            w.CodeRssi = (int)r;
            if (r == 0 && d != null && d.Length >= 4) { w.Rssi = BitConverter.ToInt32(d, 0); }
            r = Interroger(h, g, OpBalayageArrierePlan, out d);
            if (r == 0 && d != null && d.Length >= 4) { w.BalayageActif = (BitConverter.ToInt32(d, 0) != 0) ? 1 : 0; }
            r = Interroger(h, g, OpModeDiffusion, out d);
            if (r == 0 && d != null && d.Length >= 4) { w.ModeDiffusion = (BitConverter.ToInt32(d, 0) != 0) ? 1 : 0; }
        }

        // Lecture complète de toutes les interfaces Wi-Fi ; ne lève jamais d'exception
        public static WifiLecture Lire()
        {
            WifiLecture res = new WifiLecture();
            List<WifiInterface> liste = new List<WifiInterface>();
            IntPtr h = IntPtr.Zero;
            try
            {
                uint version = 0;
                uint r = WlanOpenHandle(2, IntPtr.Zero, out version, out h);
                if (r != 0)
                {
                    res.Code = (int)r;
                    res.Message = "WlanOpenHandle";
                    h = IntPtr.Zero;
                    return res;
                }
                byte[] tableau = EnumererInterfaces(h, out r);
                if (r != 0 || tableau == null)
                {
                    res.Code = (int)r;
                    res.Message = "WlanEnumInterfaces";
                    return res;
                }
                int nombre = BitConverter.ToInt32(tableau, 0);
                for (int i = 0; i < nombre; i++)
                {
                    int debut = 8 + i * TailleInfoInterface;
                    if (debut + TailleInfoInterface > tableau.Length) { break; }
                    byte[] octetsGuid = new byte[16];
                    Array.Copy(tableau, debut, octetsGuid, 0, 16);
                    Guid g = new Guid(octetsGuid);
                    WifiInterface w = new WifiInterface();
                    w.Guid = g.ToString();
                    w.Description = ChaineUnicode(tableau, debut + 16, 512);
                    w.EtatInterface = BitConverter.ToInt32(tableau, debut + 528);
                    try { LireConnexion(h, g, w); } catch (Exception e) { w.CodeConnexion = -1; res.Message = e.Message; }
                    try { LireTempsReel(h, g, w); } catch (Exception e) { w.CodeTempsReel = -1; res.Message = e.Message; }
                    try { LireSimple(h, g, w); } catch (Exception e) { res.Message = e.Message; }
                    liste.Add(w);
                }
            }
            catch (Exception e)
            {
                res.Code = -1;
                res.Message = e.GetType().Name + " : " + e.Message;
            }
            finally
            {
                if (h != IntPtr.Zero)
                {
                    try { WlanCloseHandle(h, IntPtr.Zero); } catch (Exception) { }
                }
            }
            res.Interfaces = liste.ToArray();
            return res;
        }

        // Écrit un BOOL (4 octets) par WlanSetInterface ; la mémoire allouée est toujours libérée
        private static uint DefinirBooleen(IntPtr h, Guid g, uint opcode, bool valeur)
        {
            IntPtr p = Marshal.AllocHGlobal(4);
            try
            {
                Marshal.WriteInt32(p, valeur ? 1 : 0);
                return WlanSetInterface(h, ref g, opcode, 4, p, IntPtr.Zero);
            }
            finally
            {
                Marshal.FreeHGlobal(p);
            }
        }

        private static void FermerHandleFlux()
        {
            if (handleFlux != IntPtr.Zero)
            {
                try { WlanCloseHandle(handleFlux, IntPtr.Zero); } catch (Exception) { }
            }
            handleFlux = IntPtr.Zero;
            guidFlux = System.Guid.Empty;
        }

        // Mode flux : balayage en arrière-plan coupé et mode diffusion multimédia activé, pour l'interface donnée.
        // Windows rétablit les deux réglages à la déconnexion (Microsoft Learn).
        public static WifiResultatFlux ActiverModeFlux(string guidTexte)
        {
            WifiResultatFlux res = new WifiResultatFlux();
            lock (Verrou)
            {
                try
                {
                    Guid g = new Guid(guidTexte);
                    if (handleFlux == IntPtr.Zero)
                    {
                        uint version = 0;
                        IntPtr h = IntPtr.Zero;
                        uint r = WlanOpenHandle(2, IntPtr.Zero, out version, out h);
                        res.CodeOuverture = (int)r;
                        if (r != 0) { return res; }
                        handleFlux = h;
                    }
                    else
                    {
                        res.CodeOuverture = 0;
                    }
                    guidFlux = g;
                    res.CodeBalayage = (int)DefinirBooleen(handleFlux, g, OpBalayageArrierePlan, false);
                    res.CodeDiffusion = (int)DefinirBooleen(handleFlux, g, OpModeDiffusion, true);
                    // Aucun des deux réglages accepté : inutile de garder le handle ouvert
                    if (res.CodeBalayage != 0 && res.CodeDiffusion != 0) { FermerHandleFlux(); }
                }
                catch (Exception e)
                {
                    res.Message = e.GetType().Name + " : " + e.Message;
                    FermerHandleFlux();
                }
            }
            return res;
        }

        // Rétablit explicitement les deux réglages puis ferme le handle
        public static WifiResultatFlux DesactiverModeFlux()
        {
            WifiResultatFlux res = new WifiResultatFlux();
            lock (Verrou)
            {
                if (handleFlux == IntPtr.Zero)
                {
                    res.CodeOuverture = 0;
                    res.CodeBalayage = 0;
                    res.CodeDiffusion = 0;
                    res.Message = "inactif";
                    return res;
                }
                try
                {
                    res.CodeOuverture = 0;
                    res.CodeBalayage = (int)DefinirBooleen(handleFlux, guidFlux, OpBalayageArrierePlan, true);
                    res.CodeDiffusion = (int)DefinirBooleen(handleFlux, guidFlux, OpModeDiffusion, false);
                }
                catch (Exception e)
                {
                    res.Message = e.GetType().Name + " : " + e.Message;
                }
                finally
                {
                    FermerHandleFlux();
                }
            }
            return res;
        }
    }

    public class WifiValeursAlimentation
    {
        // 0 = lu ; sinon code Win32 (2 = réglage absent du plan) ; -1 = exception
        public int Code = -1;
        public string Schema = "";
        public long Secteur = -1;
        public long Batterie = -1;
        public string Message = "";
    }

    // Lecture seule d'un réglage du plan d'alimentation actif (valeurs numériques, indépendantes de la langue)
    public static class WifiAlimentation
    {
        [DllImport("powrprof.dll")]
        private static extern uint PowerGetActiveScheme(IntPtr UserRootPowerKey, out IntPtr ActivePolicyGuid);

        [DllImport("powrprof.dll")]
        private static extern uint PowerReadACValueIndex(IntPtr RootPowerKey, ref Guid SchemeGuid, ref Guid SubGroupOfPowerSettingsGuid, ref Guid PowerSettingGuid, out uint AcValueIndex);

        [DllImport("powrprof.dll")]
        private static extern uint PowerReadDCValueIndex(IntPtr RootPowerKey, ref Guid SchemeGuid, ref Guid SubGroupOfPowerSettingsGuid, ref Guid PowerSettingGuid, out uint DcValueIndex);

        [DllImport("kernel32.dll")]
        private static extern IntPtr LocalFree(IntPtr hMem);

        public static WifiValeursAlimentation Lire(string sousGroupe, string reglage)
        {
            WifiValeursAlimentation res = new WifiValeursAlimentation();
            try
            {
                IntPtr pSchema = IntPtr.Zero;
                uint r = PowerGetActiveScheme(IntPtr.Zero, out pSchema);
                if (r != 0 || pSchema == IntPtr.Zero)
                {
                    res.Code = (int)r;
                    res.Message = "PowerGetActiveScheme";
                    return res;
                }
                Guid schema = System.Guid.Empty;
                try
                {
                    schema = (Guid)Marshal.PtrToStructure(pSchema, typeof(Guid));
                }
                finally
                {
                    LocalFree(pSchema);
                }
                res.Schema = schema.ToString();
                Guid sg = new Guid(sousGroupe);
                Guid rg = new Guid(reglage);
                uint ac = 0;
                uint dc = 0;
                r = PowerReadACValueIndex(IntPtr.Zero, ref schema, ref sg, ref rg, out ac);
                res.Code = (int)r;
                if (r == 0) { res.Secteur = ac; }
                uint r2 = PowerReadDCValueIndex(IntPtr.Zero, ref schema, ref sg, ref rg, out dc);
                if (r2 == 0) { res.Batterie = dc; }
            }
            catch (Exception e)
            {
                res.Code = -1;
                res.Message = e.GetType().Name + " : " + e.Message;
            }
            return res;
        }
    }
}
'@
# ----- Compilation groupée des types C# des modules (insérée par l'assembleur) -----
# Chaque compilation lance le compilateur C# de Windows (environ une seconde) : les sources de tous les modules
# sont compilées en une seule fois pour accélérer le démarrage. En cas d'échec, chaque module compile ensuite
# son propre code séparément (gardes ci-dessous) : un module défaillant n'empêche pas les autres de fonctionner.
$script:ErreurCompilationGroupee = $null
try {
    $sourcesModulesCs = @(Get-Variable -Scope Script -Name 'CodeCSharp?*' -ErrorAction SilentlyContinue |
        Sort-Object -Property Name | ForEach-Object { [string]$_.Value } | Where-Object { $_ })
    if ($sourcesModulesCs.Count -gt 0) {
        # Les directives using doivent précéder tout le reste : elles sont regroupées en tête, sans doublon
        $directivesCs = New-Object System.Collections.Generic.List[string]
        $corpsCs = New-Object System.Text.StringBuilder
        foreach ($sourceCs in $sourcesModulesCs) {
            foreach ($ligneCs in ($sourceCs -split "`r?`n")) {
                if ($ligneCs -match '^\s*using\s+[A-Za-z_][\w\.]*\s*;\s*$') {
                    $directive = $ligneCs.Trim()
                    if (-not $directivesCs.Contains($directive)) { $directivesCs.Add($directive) }
                } else {
                    [void]$corpsCs.AppendLine($ligneCs)
                }
            }
        }
        $sourceGroupee = ($directivesCs -join [Environment]::NewLine) + [Environment]::NewLine + $corpsCs.ToString()
        Add-Type -TypeDefinition $sourceGroupee -Language CSharp -IgnoreWarnings -ErrorAction Stop
    }
} catch {
    $script:ErreurCompilationGroupee = $_.Exception.Message
}
# ===== module console : compilation de secours et suite =====
# ----- Module console : état du mode Xbox (API Windows documentée, appelée par P/Invoke) -----
# Fonction IsGamingFullScreenExperienceActive, ensemble d'API api-ms-win-gaming-experience-l1-1-0 (documentation
# développeur Xbox, « Handheld launchers »). Signature non publiée : l'exemple officiel l'appelle sans argument et
# teste le résultat comme un booléen. Pour rester sûr si la fonction attendait un pointeur de sortie, elle reçoit un
# tampon de 8 octets (argument ignoré sur x64 si elle n'en prend pas). API absente : chargement dynamique.
try {
    if (-not ('OptimiseurPC.XbmEtat' -as [type])) { Add-Type -TypeDefinition $CodeCSharpXbm -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch {
    $script:XbmErreurCSharp = $_.Exception.Message
}

# ----- Module console : alimentation (lecture seule, API powrprof documentées) -----
# PowerGetActiveScheme, PowerReadACValueIndex, PowerReadDCValueIndex : lecture du réglage par GUID, sans texte traduit.
# GetPwrCapabilities : octets 6 (SystemS4, veille prolongée), 8 (HiberFilePresent), 20 (AoAc, veille moderne),
# d'après la structure SYSTEM_POWER_CAPABILITIES de la documentation Microsoft (consultée le 26/11/2026).
try {
    if (-not ('OptimiseurPC.VeiAlimentation' -as [type])) { Add-Type -TypeDefinition $CodeCSharpVei -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch {
    $script:VeiErreurCSharp = $_.Exception.Message
}
# ===== module mesure : compilation de secours et suite =====
# ---------- Module Mesure : types C# (lecture des capteurs ASUS, test de débit, essai du mode Xbox) ----------
# Trois blocs indépendants : l'échec de compilation de l'un n'empêche ni les autres ni le démarrage de l'application.
# Toute fonction qui les utilise teste d'abord la présence du type ('OptimiseurPC.AsusAcpi' -as [type]).
# Les erreurs de compilation sont gardées ici (le fichier globales.ps1 est inséré après celui-ci).
$script:MesErreursCompilation = @()

# Lecture seule des capteurs ASUS par le périphérique \\.\ATKACPI. Protocole décrit par le projet libre G-Helper
# (fichier AsusACPI.cs, consulté le 26/11/2026) ; code écrit pour l'Optimiseur, sans reprise du code de G-Helper.
# Seule la méthode de lecture DSTS est envoyée : la méthode d'écriture (DEVS) n'est volontairement PAS implémentée.

# Test de débit séquentiel : fichier écrit puis relu sans cache système (FILE_FLAG_NO_BUFFERING), tampon aligné
# sur la page mémoire (VirtualAlloc), blocs de 4 Mio. Le fichier est supprimé par l'appelant (bloc finally).

# Essai n° 6 du relevé : la fonction du mode Xbox est lue par le module Console (Get-XbmEtatBrut), avec son
# témoin de sécurité ; aucun type propre au module Mesure n'est nécessaire.

# Compilation protégée : en cas d'échec, l'application démarre et la fonction concernée affiche « non disponible »
try {
    if (-not ('OptimiseurPC.AsusAcpi' -as [type])) { Add-Type -TypeDefinition $CodeCSharpAsus -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch { $script:MesErreursCompilation += @('capteurs ASUS : ' + $_.Exception.Message) }
try {
    if (-not ('OptimiseurPC.StoDebit' -as [type])) { Add-Type -TypeDefinition $CodeCSharpStoDebit -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch { $script:MesErreursCompilation += @('test de débit : ' + $_.Exception.Message) }
# ===== module reseau : compilation de secours et suite =====
# ---------- Module Réseau : types C# (API Wi-Fi native wlanapi.dll, lecture du plan d'alimentation powrprof.dll) ----------
# Toute fonction qui les utilise teste d'abord la présence du type ('OptimiseurPC.WifiNatif' -as [type]).
# Un échec de compilation n'empêche pas l'application de démarrer : il est noté dans $script:WifiErreurCompilation.
# Structures lues par décalages après copie dans un tableau géré (aucune structure marshalée) ; décalages
# calculés pour un alignement sur 4 octets (aucun membre de 8 octets) : voir NOTES.md.
# Opcodes : ordre de l'énumération WLAN_INTF_OPCODE (Microsoft Learn, consulté le 26/11/2026).
$script:WifiErreurCompilation = ''


# Compilation protégée : en cas d'échec, l'application démarre et les fonctions Wi-Fi natives affichent « non disponible »
try {
    if (-not ('OptimiseurPC.WifiNatif' -as [type])) { Add-Type -TypeDefinition $CodeCSharpWifi -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch { $script:WifiErreurCompilation = $_.Exception.Message }

# =============================================================================
# 2. Variables globales
# =============================================================================
$script:AppVersion = '1.4'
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

# ===== module jeux : globales =====
# ----- Module Jeux : fichiers, état et réglages de la surveillance -----
# Notes personnelles par jeu (réglages validés, fps constatés, profil retenu après l'essai 35 W / 30 W)
$script:FichierNotesJeux = Join-Path $script:DossierDonnees 'mes_jeux.json'
$script:NotesJeux = @{}
$script:NotesJeuxInvalide = $false
$script:JeuxFicheAuto = $false
$script:JeuxNotesCleAffichee = $null
# Base de fiches externe : nom du fichier cherché à côté du script puis dans C:\ProgramData\OptimiseurPC
$script:NomBaseJeuxExterne = 'jeux.json'
# Copies horodatées des réglages graphiques des jeux
$script:DossierSauvegardesJeux = Join-Path $script:DossierDonnees 'sauvegardes\jeux'
# Fiche affichée au lancement d'un jeu : intervalle de la minuterie en secondes (20 au minimum)
$script:JeuxIntervalleSurveillanceS = 20
# Nombre maximal de nouveaux processus examinés par passage (borne le coût d'un passage)
$script:JeuxMaxProcessusParPassage = 40
$script:MinuterieJeux = $null
$script:JeuxPidsVus = New-Object 'System.Collections.Generic.HashSet[int]'
$script:JeuxPrefixesSurveilles = @()
$script:JeuxExecutablesSurveilles = @{}
$script:JeuxInitEnCours = $false
$script:JeuxSessionCourante = -1
# Complété à l'activation de la surveillance avec la liste ci-dessous et $script:ProcessusProteges de la base
$script:JeuxProcessusIgnoresSet = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
# Processus jamais examinés par la surveillance (système, lanceurs, outils ASUS / AMD / Xbox) : économie de temps processeur
$script:JeuxProcessusIgnores = @('System', 'Idle', 'Registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass',
    'svchost', 'explorer', 'dwm', 'sihost', 'taskhostw', 'ctfmon', 'conhost', 'RuntimeBroker', 'dllhost', 'SearchHost',
    'StartMenuExperienceHost', 'ShellExperienceHost', 'TextInputHost', 'ApplicationFrameHost', 'SystemSettings', 'smartscreen',
    'fontdrvhost', 'audiodg', 'WmiPrvSE', 'powershell', 'cmd', 'msedge', 'msedgewebview2', 'backgroundTaskHost', 'Widgets',
    'WidgetService', 'steam', 'steamwebhelper', 'steamservice', 'EpicGamesLauncher', 'EpicWebHelper', 'EADesktop',
    'EABackgroundService', 'Battle.net', 'Agent', 'upc', 'UbisoftConnect', 'UplayWebCore', 'GalaxyClient', 'XboxPcApp',
    'XboxPcAppFT', 'GameBar', 'GameBarFTServer', 'GameBarPresenceWriter', 'gamingservices', 'gamingservicesnet',
    'ArmouryCrateSE', 'ArmouryCrateSE.Service', 'AsusOptimization', 'RadeonSoftware', 'AMDRSServ', 'AMDRSSrcExt', 'atieclxx')
# Texte affiché quand la session administrateur appartient à un autre compte que celui de l'utilisateur
$script:TexteAutreCompteJeux = 'Session administrateur ouverte avec un autre compte que le vôtre : les dossiers %LOCALAPPDATA% et Documents désignent ceux de ce compte administrateur, pas les vôtres. Sauvegarde et restauration des réglages de jeux désactivées. Relancez l''Optimiseur depuis votre propre compte (administrateur) pour les utiliser.'
# ROG Ally Life (site indépendant de réglages par jeu) : liste des jeux Xbox Ally X et recherche du site
$script:RalAdresseListe = 'https://rogallylife.com/rog-xbox-ally-x-game-settings/'
$script:RalAdresseRecherche = 'https://rogallylife.com/?s={0}'
$script:RalPages = @()
$script:RalEntreeEnAttente = $null
$script:RalJeuAffiche = $null
# ===== module console : globales =====
# ----- Module console : bilan, mode Xbox, batterie et veille, système, écran -----
# Dernier résultat du bilan (tâche de fond) : @{ Donnees = @{...}; Lignes = @(...) }
$script:BilResultat = $null
# Résumé du dernier bilan (écrit aussi dans le journal)
$script:BilResumeTexte = ''
# Vrai quand une actualisation du bilan attend la fin d'une autre tâche
$script:BilAnalyseEnAttente = $false
# Pinceaux WPF mis en cache (couleurs des états)
$script:BilPinceaux = @{}
# Action demandée par un bouton de ligne (transmise au gestionnaire par une variable de script)
$script:BilActionDemandee = ''
# Couleurs des états (guide de développement, section 4)
$script:BilCouleurs = @{ 'Bon' = '#067647'; 'À voir' = '#B54708'; 'À corriger' = '#B42318'; 'Information' = '#4B5563' }
# Pages ouvertes par les boutons d'action. Adresses marquées « à valider » : non vérifiées sur la console.
$script:BilAdresses = @{
    ParamDemarrage    = 'ms-settings:startupapps'
    ParamModeJeu      = 'ms-settings:gaming-gamemode'
    ParamGraphiques   = 'ms-settings:display-advancedgraphics'
    ParamAffichage    = 'ms-settings:display-advanced'                 # à valider sur la console
    ParamAlimentation = 'ms-settings:powersleep'
    ParamStockage     = 'ms-settings:storagesense'
    ParamDisques      = 'ms-settings:disksandvolumes'                  # à valider sur la console
    WindowsUpdate     = 'ms-settings:windowsupdate'
    StoreMaj          = 'ms-windows-store://downloadsandupdates'       # à valider sur la console
    ProcedureGaming   = 'https://support.microsoft.com/help/5004327'
}
# Chemin du script en cours, pour les arguments du lanceur (bibliothèque Xbox ou Armoury Crate SE)
$script:XbmCheminScript = $PSCommandPath
# Sauvegardes des valeurs d'origine (écritures réversibles du module)
$script:VeiFichierSauvegarde = Join-Path $script:DossierDonnees 'sauvegarde_bouton_alimentation.json'
$script:SysFichierSauvegarde = Join-Path $script:DossierDonnees 'sauvegarde_memoire_systeme.json'
# ===== module mesure : globales =====
# ---------- Module Mesure : dossiers, réglages et seuils ----------
# Dossiers propres au module (créés à la première écriture, jamais ailleurs que sous C:\ProgramData\OptimiseurPC)
$script:RelDossierReleves  = Join-Path $script:DossierDonnees 'releves'
$script:MesDossierMesures  = Join-Path $script:DossierDonnees 'mesures'
$script:DiagDossierRapports = Join-Path $script:DossierDonnees 'rapports'
$script:MesDossierOutils   = Join-Path $script:DossierDonnees 'outils'
# Petit fichier de réglages du module (option « Capteurs ASUS »)
$script:MesFichierReglages = Join-Path $script:DossierDonnees 'mesure_reglages.json'
# Journaux de résultats repris par le relevé technique (essais n° 2, 5 et 16)
$script:AsusFichierLectures   = Join-Path $script:MesDossierMesures 'asus_lectures.txt'
$script:StoFichierDebits      = Join-Path $script:MesDossierMesures 'debits.txt'
$script:StoFichierChargeur    = Join-Path $script:MesDossierMesures 'chargeur.txt'

# Mesure d'une session de jeu
$script:MesNomTacheSession   = 'Mesure d''une session de jeu'
$script:MesIntervalleSession = 2            # secondes entre deux relevés
$script:MesDureeMaxSession   = 4 * 3600     # arrêt automatique de sécurité (secondes)
$script:MesAsusPeriode       = 3            # capteurs ASUS lus un relevé sur trois (6 s) : seuil de saccade à valider sur la console (essai n° 2)
$script:MesSessionEnCours    = $false
$script:MesFichierSessionCourant = $null
$script:MesDebutSession      = $null
$script:MesMinuterie         = $null
# Passes d'images par seconde de la séance en cours (AMD Software ou PresentMon)
$script:MesPasses            = New-Object System.Collections.ArrayList
$script:MesDureesPresentMon  = @(60, 120, 180, 300)
$script:MesDureePresentMonDefaut = 180

# Relevé technique
$script:RelDernierFichier    = $null

# Couleurs des voyants (guide, section 4)
$script:MesCouleurs = @{ ok = '#067647'; attention = '#B54708'; alerte = '#B42318'; neutre = '#4B5563' }

# Diagnostic
$script:DiagDureeEnergie     = 60           # secondes (powercfg /energy)
$script:DiagJoursBatterie    = 14           # jours couverts par le rapport de batterie

# Chargeur et stockage
$script:StoDureeChargeur     = 180          # secondes (3 minutes)
$script:StoIntervalleChargeur = 10          # secondes
$script:StoTailleTestMo      = 256          # taille du fichier temporaire du test de débit
$script:StoMargeLibreMo      = 1024         # espace libre exigé en plus du fichier de test
$script:StoRepereCarteMoS    = 97           # débit relevé par un utilisateur sur le lecteur intégré (forum ROG, déc. 2025)
$script:StoLecteursLus       = @{}          # lettre -> @{ Amovible; Fs } (dernière lecture des lecteurs)

# Capteurs ASUS (expérimental, désactivé par défaut ; état relu dans $script:MesFichierReglages)
$script:AsusActif            = $false
# ===== module reseau : globales =====
# ---------- Module Réseau : dossiers, sauvegardes, seuils et adresses ----------
# Dossier du module (créé à la première écriture) et fichiers de sauvegarde des valeurs d'origine
$script:ResDossier              = Join-Path $script:DossierDonnees 'reseau'
$script:WifiFichierAlimentation = Join-Path $script:ResDossier 'sauvegarde_wifi_alimentation.json'
$script:WifiFichierBande        = Join-Path $script:ResDossier 'sauvegarde_wifi_bande.json'
$script:ResFichierTests         = Join-Path $script:ResDossier 'tests_connexion.txt'

# Plan d'alimentation : « Paramètres de la carte sans fil > Mode économie d'énergie » (source secondaire, GUID
# repris par plusieurs sites ; à valider sur la console : la lecture renvoie une erreur si le réglage est absent).
# Valeurs : 0 = performances maximales, 1 = économie faible, 2 = moyenne, 3 = maximale.
$script:WifiGuidSousGroupe = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'
$script:WifiGuidEconomie   = '12bbebe6-58d6-4636-95bb-3217ef867c1a'
$script:WifiNomsEconomie   = @{ 0 = 'performances maximales'; 1 = 'économie d''énergie faible'; 2 = 'économie d''énergie moyenne'; 3 = 'économie d''énergie maximale' }

# Propriété avancée « bande préférée » : repérée par son mot-clé de registre, jamais par son libellé traduit.
# Aucune source ne donne le mot-clé du pilote MediaTek MT7922 : motif à valider sur la console (essai n° 4 de NOTES.md).
$script:WifiMotifBande    = '(?i)^\*?(Roaming)?Prefer(red)?_?Band(Type)?$|^\*?BandPref(erence)?$'
# Mots-clés seulement commentés dans la grille (rien n'est écrit) : itinérance et économie d'énergie MIMO
$script:WifiMotifItinerance = '(?i)Roam'
$script:WifiMotifMimo       = '(?i)MIMO|SMPS'

# Seuils indicatifs du signal [déduction, non sourcés ; à valider sur la console]
$script:WifiSeuilsSignal = @{ QualiteFaible = 60; QualiteBonne = 80; RssiFaible = -70 }

# Test de connexion (P4-02) : 60 s, une requête d'écho par cible toutes les 200 ms, délai maximal 1 s
$script:ResNomTacheTest   = 'Test de connexion (60 s)'
$script:ResTestDureeS     = 60
$script:ResTestPeriodeMs  = 200
$script:ResTestDelaiMaxMs = 1000
# Cibles Internet essayées dans l'ordre (adresses publiques répondant à l'écho ; aucun changement de DNS)
$script:ResCiblesInternet = @('1.1.1.1', '8.8.8.8', '9.9.9.9')
# Seuils indicatifs du rapport [déduction, non publiés par Microsoft] : box en Wi-Fi médiane < 5 ms, pics < 20 ms,
# pertes nulles ; Internet pertes < 1 %, gigue < 5 ms. EcartPicMs : écart à la médiane au-delà duquel une mesure est un pic.
$script:ResSeuils = @{ PasserelleMedianeMs = 5; PasserellePicMs = 20; InternetPertesPct = 1; InternetGigueMs = 5; EcartPicMs = 20 }

# Avant une session de streaming : trafic reçu jugé notable sans flux en cours [déduction, à valider]
$script:ResSeuilTraficMbps = 2
$script:ResDureeTraficS    = 5

# Textes des derniers tests de connexion de la séance (comparaison avant / après)
$script:ResTestsPrecedents = New-Object System.Collections.ArrayList
# Mode flux : heure d'activation (affichage)
$script:WifiModeFluxDepuis = $null
# Dernière lecture du Wi-Fi (table de hachage rendue par Get-WifiEtat) et propriété « bande préférée » trouvée
$script:WifiDernierEtat = $null
$script:WifiProprieteBande = $null

# Adresses officielles (ouvertes dans le navigateur ; l'application ne télécharge rien)
$script:ResLiens = @{
    Fast          = 'https://fast.com'
    Speedtest     = 'https://www.speedtest.net'
    XboxPlay      = 'https://www.xbox.com/play'
    RemotePlay    = 'https://www.xbox.com/remoteplay'
    BetterXcloud  = 'https://better-xcloud.github.io/'
    XStreaming    = 'https://github.com/Geocld/XStreaming-desktop'
    Greenlight    = 'https://github.com/unknownskl/greenlight'
}
# Paquet de l'application Xbox pour PC (à valider sur la console)
$script:NuagePaquetXbox = 'Microsoft.GamingApp'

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

# ===== module jeux : codecommun =====
# ---------- Détection des jeux installés (lecture seule) ----------
# Valeurs issues de projets libres ou de connaissances générales, NON vérifiées sur la console (à valider sur la console) :
# - SteamBitsMaj : bits de StateFlags des manifestes Steam signalant une mise à jour (2 requise, 512 en pause, 1024 commencée)
# - GamingRootSignature : en-tête du fichier .GamingRoot (0x58424752, octets « RGBX »), décrit par GameFinder
# - CleUbisoft : clé des installations Ubisoft Connect (Playnite), lue dans les vues 32 et 64 bits du registre
# - PrefixeUbisoftDesinstallation : entrée de désinstallation « Uplay Install <id> » donnant le nom du jeu (non documenté)
# - MotifBattleNet : expression appliquée à UninstallString (Playnite) pour reconnaître un jeu Battle.net
$script:JeuxDetectionReglages = @{
    SteamBitsMaj                  = @(2, 512, 1024)
    GamingRootSignature           = [uint32]1480738642
    CleUbisoft                    = 'SOFTWARE\Ubisoft\Launcher\Installs'
    PrefixeUbisoftDesinstallation = 'Uplay Install '
    MotifBattleNet                = 'Battle\.net.*--uid=(.*?)\s'
    CleDesinstallation            = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
}

function Get-NomNormalise {
    param([string]$Texte)
    if (-not $Texte) { return '' }
    $t = $Texte.ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $t.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -eq [Globalization.UnicodeCategory]::NonSpacingMark) { continue }
        if ([char]::IsLetterOrDigit($c)) { [void]$sb.Append($c) }
    }
    return $sb.ToString()
}

# Racine du lecteur d'un dossier (par exemple « D:\ »), chaîne vide si inconnue
function Get-LecteurJeu {
    param([string]$Chemin)
    if (-not $Chemin) { return '' }
    try {
        $racine = [IO.Path]::GetPathRoot($Chemin)
        if ($racine) { return $racine.ToUpperInvariant() }
    } catch { }
    return ''
}

# Table de hachage d'un jeu détecté : clés de la version 1.2 (Nom, Plateforme, Dossier, AppId, Octets) + Lecteur, MajEnAttente, DerniereMaj
function New-JeuDetecte {
    param([string]$Nom, [string]$Plateforme, [string]$Dossier, [string]$AppId = '', [double]$Octets = 0, $MajEnAttente = $null, $DerniereMaj = $null)
    return @{ Nom = $Nom; Plateforme = $Plateforme; Dossier = $Dossier; AppId = $AppId; Octets = $Octets
              Lecteur = (Get-LecteurJeu $Dossier); MajEnAttente = $MajEnAttente; DerniereMaj = $DerniereMaj }
}

# Valeur d'une clé de premier niveau d'un manifeste Steam (.acf), chaîne vide si absente
function Get-ValeurAcfJeu {
    param([string]$Texte, [string]$Cle)
    $m = [regex]::Match($Texte, '(?im)^\s*"' + [regex]::Escape($Cle) + '"\s+"([^"]*)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

function ConvertFrom-DateUnixJeu {
    param([string]$Valeur)
    $n = [long]0
    if ((-not [long]::TryParse($Valeur, [ref]$n)) -or ($n -le 0)) { return $null }
    try { return [DateTimeOffset]::FromUnixTimeSeconds($n).LocalDateTime } catch { return $null }
}

# Mise à jour Steam en attente : $true, $false, ou $null si le manifeste ne le dit pas
function Test-MajSteamJeu {
    param([string]$Texte)
    $maj = $null
    $etat = Get-ValeurAcfJeu -Texte $Texte -Cle 'StateFlags'
    $f = [long]0
    if ($etat -and [long]::TryParse($etat, [ref]$f)) {
        $maj = $false
        foreach ($bit in $script:JeuxDetectionReglages.SteamBitsMaj) { if (($f -band $bit) -ne 0) { $maj = $true } }
    }
    $aTelecharger = [double]0; $telecharges = [double]0
    $t1 = Get-ValeurAcfJeu -Texte $Texte -Cle 'BytesToDownload'
    $t2 = Get-ValeurAcfJeu -Texte $Texte -Cle 'BytesDownloaded'
    if ($t1 -and [double]::TryParse($t1, [ref]$aTelecharger) -and [double]::TryParse($t2, [ref]$telecharges) -and ($aTelecharger -gt $telecharges)) { $maj = $true }
    $cible = Get-ValeurAcfJeu -Texte $Texte -Cle 'TargetBuildId'
    $build = Get-ValeurAcfJeu -Texte $Texte -Cle 'buildid'
    if ($cible -and $build -and ($cible -ne '0') -and ($cible -ne $build)) { $maj = $true }
    return $maj
}

function Get-JeuxSteam {
    $res = @()
    $steam = $null
    try { $steam = [string][Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Valve\Steam', 'SteamPath', $null) } catch { }
    if (-not $steam) { try { $steam = [string][Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam', 'InstallPath', $null) } catch { } }
    if (-not $steam) { return $res }
    $steam = $steam.Replace('/', '\')
    $bibliotheques = New-Object System.Collections.Generic.List[string]
    $bibliotheques.Add($steam)
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        $contenu = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if ($contenu) {
            foreach ($m in [regex]::Matches($contenu, '"path"\s+"([^"]+)"')) {
                $chemin = $m.Groups[1].Value.Replace('\\', '\')
                if ($bibliotheques -notcontains $chemin) { $bibliotheques.Add($chemin) }
            }
        }
    }
    foreach ($b in $bibliotheques) {
        $dossierApps = Join-Path $b 'steamapps'
        if (-not (Test-Path -LiteralPath $dossierApps)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $dossierApps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue)) {
            $t = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
            if (-not $t) { continue }
            $appid = ''; $nom = ''; $dossier = ''; $taille = [double]0
            if ($t -match '"appid"\s+"(\d+)"') { $appid = $matches[1] }
            if ($t -match '"name"\s+"([^"]+)"') { $nom = $matches[1] }
            if ($t -match '"installdir"\s+"([^"]+)"') { $dossier = Join-Path $dossierApps ('common\' + $matches[1]) }
            if ($t -match '"SizeOnDisk"\s+"(\d+)"') { $taille = [double]$matches[1] }
            if ((-not $nom) -or ($nom -match '(?i)Steamworks|Redistributable|Proton|Steam Linux Runtime|SteamVR|Soundtrack|Dedicated Server|\bSDK\b|Benchmark') -or ($appid -eq '228980')) { continue }
            $derniere = ConvertFrom-DateUnixJeu (Get-ValeurAcfJeu -Texte $t -Cle 'LastUpdated')
            $res += New-JeuDetecte -Nom $nom -Plateforme 'Steam' -Dossier $dossier -AppId $appid -Octets $taille -MajEnAttente (Test-MajSteamJeu -Texte $t) -DerniereMaj $derniere
        }
    }
    return $res
}

function Get-JeuxEpic {
    $res = @()
    $dossier = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    if (-not (Test-Path -LiteralPath $dossier)) { return $res }
    foreach ($f in @(Get-ChildItem -LiteralPath $dossier -Filter '*.item' -File -ErrorAction SilentlyContinue)) {
        try {
            $j = (Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8) | ConvertFrom-Json
            if ((-not $j.DisplayName) -or (-not $j.InstallLocation)) { continue }
            if ([string]$j.DisplayName -match '(?i)Unreal Engine') { continue }
            if (-not (Test-Path -LiteralPath ([string]$j.InstallLocation))) { continue }
            $res += New-JeuDetecte -Nom ([string]$j.DisplayName) -Plateforme 'Epic Games' -Dossier ([string]$j.InstallLocation) -Octets ([double]$j.InstallSize)
        } catch { }
    }
    return $res
}

function Get-NomConfigXbox {
    param([string]$Fichier, [string]$Defaut)
    $nom = $null
    try {
        [xml]$x = Get-Content -LiteralPath $Fichier -Raw -ErrorAction Stop
        $nom = [string]$x.Game.ShellVisuals.DefaultDisplayName
    } catch { }
    if ((-not $nom) -or ($nom -like 'ms-resource*')) { $nom = $Defaut }
    return $nom
}

# Nom d'affichage lu dans appxmanifest.xml (Package > Properties > DisplayName), sinon la valeur par défaut
function Get-NomManifesteXboxJeu {
    param([string]$Fichier, [string]$Defaut)
    $nom = $null
    try {
        [xml]$x = Get-Content -LiteralPath $Fichier -Raw -ErrorAction Stop
        $nom = [string]$x.Package.Properties.DisplayName
    } catch { }
    if ((-not $nom) -or ($nom -like 'ms-resource*')) { $nom = $Defaut }
    return $nom
}

# Dossiers de jeux Xbox d'un lecteur : ceux listés par .GamingRoot (format décrit par GameFinder), puis XboxGames
function Get-DossiersXboxLecteurJeu {
    param([string]$Racine)
    $dossiers = New-Object System.Collections.Generic.List[string]
    $fichier = Join-Path $Racine '.GamingRoot'
    if (Test-Path -LiteralPath $fichier -PathType Leaf) {
        try {
            $b = [IO.File]::ReadAllBytes($fichier)
            if (($b.Length -ge 8) -and ([BitConverter]::ToUInt32($b, 0) -eq $script:JeuxDetectionReglages.GamingRootSignature)) {
                $nb = [BitConverter]::ToUInt32($b, 4)
                $k = 0
                foreach ($n in ([Text.Encoding]::Unicode.GetString($b, 8, $b.Length - 8).Split([char]0))) {
                    if ($k -ge $nb) { break }
                    if (-not $n) { continue }
                    $k++
                    $d = Join-Path $Racine ($n.Trim().TrimStart('\'))
                    if (($dossiers -notcontains $d) -and (Test-Path -LiteralPath $d -PathType Container)) { $dossiers.Add($d) }
                }
            } else { Write-Log ('Fichier .GamingRoot non reconnu sur ' + $Racine) }
        } catch { Write-Log ('Lecture de .GamingRoot impossible sur {0} : {1}' -f $Racine, $_.Exception.Message) }
    }
    $defaut = Join-Path $Racine 'XboxGames'
    if (($dossiers -notcontains $defaut) -and (Test-Path -LiteralPath $defaut -PathType Container)) { $dossiers.Add($defaut) }
    return $dossiers.ToArray()
}

# Jeu Xbox contenu dans un dossier : nom lu dans MicrosoftGame.config ou appxmanifest.xml, $null si ce n'est pas un jeu
function Get-JeuDossierXbox {
    param([string]$Dossier, [string]$Defaut)
    foreach ($rel in @('Content\MicrosoftGame.config', 'MicrosoftGame.config')) {
        $cfg = Join-Path $Dossier $rel
        if (Test-Path -LiteralPath $cfg -PathType Leaf) { return (Get-NomConfigXbox -Fichier $cfg -Defaut $Defaut) }
    }
    foreach ($rel in @('appxmanifest.xml', 'Content\appxmanifest.xml')) {
        $man = Join-Path $Dossier $rel
        if (Test-Path -LiteralPath $man -PathType Leaf) { return (Get-NomManifesteXboxJeu -Fichier $man -Defaut $Defaut) }
    }
    return $null
}

function Get-JeuxXbox {
    $res = @()
    $vus = @{}
    # Tous les lecteurs prêts, fixes ou amovibles (carte microSD comprise) : .GamingRoot puis dossier XboxGames
    foreach ($lecteur in @([IO.DriveInfo]::GetDrives())) {
        $pret = $false
        try { $pret = (($lecteur.DriveType -eq [IO.DriveType]::Fixed) -or ($lecteur.DriveType -eq [IO.DriveType]::Removable)) -and $lecteur.IsReady } catch { }
        if (-not $pret) { continue }
        $racine = $lecteur.RootDirectory.FullName
        foreach ($racineJeux in @(Get-DossiersXboxLecteurJeu -Racine $racine)) {
            foreach ($d in @(Get-ChildItem -LiteralPath $racineJeux -Directory -ErrorAction SilentlyContinue)) {
                $nom = Get-JeuDossierXbox -Dossier $d.FullName -Defaut $d.Name
                if (-not $nom) { continue }
                $cle = $d.FullName.ToLowerInvariant()
                if ($vus.ContainsKey($cle)) { continue }
                $vus[$cle] = $true
                $vus[(Join-Path $d.FullName 'Content').ToLowerInvariant()] = $true
                $res += New-JeuDetecte -Nom $nom -Plateforme 'Xbox / Game Pass' -Dossier $d.FullName
            }
        }
    }
    # Paquets installés contenant MicrosoftGame.config (jeux installés ailleurs que dans les dossiers ci-dessus)
    foreach ($p in @(Get-AppxPackage -ErrorAction SilentlyContinue)) {
        if ($p.IsFramework -or (-not $p.InstallLocation)) { continue }
        $emplacement = [string]$p.InstallLocation
        if ($vus.ContainsKey($emplacement.TrimEnd('\').ToLowerInvariant())) { continue }
        $cfg = Join-Path $emplacement 'MicrosoftGame.config'
        $existe = $false
        try { $existe = Test-Path -LiteralPath $cfg } catch { }
        if (-not $existe) { continue }
        $res += New-JeuDetecte -Nom (Get-NomConfigXbox -Fichier $cfg -Defaut $p.Name) -Plateforme 'Xbox / Game Pass' -Dossier $emplacement
    }
    return $res
}

# Nom d'un jeu Ubisoft lu dans l'entrée de désinstallation « Uplay Install <id> » (à valider), sinon la valeur par défaut
function Get-NomUbisoftJeu {
    param([string]$Id, [string]$Defaut)
    $sousCle = $script:JeuxDetectionReglages.CleDesinstallation + '\' + $script:JeuxDetectionReglages.PrefixeUbisoftDesinstallation + $Id
    foreach ($vue in @([Microsoft.Win32.RegistryView]::Registry32, [Microsoft.Win32.RegistryView]::Registry64)) {
        $base = $null; $k = $null
        try {
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $vue)
            $k = $base.OpenSubKey($sousCle, $false)
            if ($k) {
                $nom = [string]$k.GetValue('DisplayName')
                if ($nom) { return $nom }
            }
        } catch { } finally {
            if ($k) { $k.Close() }
            if ($base) { $base.Close() }
        }
    }
    return $Defaut
}

# Ubisoft Connect : clés propres du lanceur (vue 32 bits d'abord, puis 64 bits), dossier InstallDir existant
function Get-JeuxUbisoft {
    $res = @()
    $vus = @{}
    foreach ($vue in @([Microsoft.Win32.RegistryView]::Registry32, [Microsoft.Win32.RegistryView]::Registry64)) {
        $base = $null; $k = $null
        try {
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $vue)
            $k = $base.OpenSubKey($script:JeuxDetectionReglages.CleUbisoft, $false)
            if (-not $k) { continue }
            foreach ($id in $k.GetSubKeyNames()) {
                $s = $k.OpenSubKey($id, $false)
                if (-not $s) { continue }
                $dir = ''
                try { $dir = ([string]$s.GetValue('InstallDir')).Replace('/', '\').TrimEnd('\') } finally { $s.Close() }
                if ((-not $dir) -or $vus.ContainsKey($dir.ToLowerInvariant())) { continue }
                if (-not (Test-Path -LiteralPath $dir)) { continue }
                $vus[$dir.ToLowerInvariant()] = $true
                $res += New-JeuDetecte -Nom (Get-NomUbisoftJeu -Id $id -Defaut (Split-Path -Path $dir -Leaf)) -Plateforme 'Ubisoft Connect' -Dossier $dir
            }
        } finally {
            if ($k) { $k.Close() }
            if ($base) { $base.Close() }
        }
    }
    return $res
}

# Entrées de désinstallation de la machine (vues 64 et 32 bits) : Nom, Editeur, Dossier, Desinstallation
function Get-EntreesDesinstallationJeux {
    $res = @()
    foreach ($racine in @(@{ R = [Microsoft.Win32.Registry]::LocalMachine; S = $script:JeuxDetectionReglages.CleDesinstallation },
                          @{ R = [Microsoft.Win32.Registry]::LocalMachine; S = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' })) {
        $base = $racine.R.OpenSubKey($racine.S, $false)
        if (-not $base) { continue }
        try {
            foreach ($n in $base.GetSubKeyNames()) {
                $s = $base.OpenSubKey($n, $false)
                if (-not $s) { continue }
                try {
                    $nom = [string]$s.GetValue('DisplayName')
                    if (-not $nom) { continue }
                    $res += @{ Nom = $nom.Trim(); Editeur = [string]$s.GetValue('Publisher'); Dossier = ([string]$s.GetValue('InstallLocation')).Trim().Trim('"')
                               Desinstallation = [string]$s.GetValue('UninstallString') }
                } finally { $s.Close() }
            }
        } finally { $base.Close() }
    }
    return $res
}

# Battle.net : identifiant « --uid= » dans UninstallString (méthode de Playnite), noms en Test ou Beta écartés, dossier existant
function Test-EntreeBattleNetJeu {
    param([hashtable]$Entree)
    return [bool](($Entree.Desinstallation + ' ') -match $script:JeuxDetectionReglages.MotifBattleNet)
}

function Get-JeuxBattleNet {
    $res = @()
    foreach ($e in @(Get-EntreesDesinstallationJeux)) {
        if (-not (Test-EntreeBattleNetJeu -Entree $e)) { continue }
        if ($e.Nom -match '(?i)(Test|Beta)\s*$') { continue }
        if ($e.Nom -match '(?i)^Battle\.net') { continue }
        if ((-not $e.Dossier) -or (-not (Test-Path -LiteralPath $e.Dossier))) { continue }
        $res += New-JeuDetecte -Nom $e.Nom -Plateforme 'Battle.net' -Dossier $e.Dossier
    }
    return $res
}

# GOG, application EA (méthode de la version 1.2 conservée) et autres éditeurs : entrées de désinstallation
function Get-JeuxAutres {
    $res = @()
    # GOG
    $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SOFTWARE\WOW6432Node\GOG.com\Games', $false)
    if ($k) {
        foreach ($id in $k.GetSubKeyNames()) {
            $s = $k.OpenSubKey($id, $false)
            if (-not $s) { continue }
            $nom = [string]$s.GetValue('gameName'); $dir = [string]$s.GetValue('path')
            $s.Close()
            if ($nom -and $dir -and (Test-Path -LiteralPath $dir)) { $res += New-JeuDetecte -Nom $nom -Plateforme 'GOG' -Dossier $dir }
        }
        $k.Close()
    }
    # Ubisoft (clés propres) et Battle.net (identifiant --uid) sont traités par leurs fonctions dédiées
    $editeurs = '(?i)Electronic Arts|Blizzard|CD PROJEKT|Bandai|Capcom|Square Enix|SEGA|Bethesda|\b2K\b|Rockstar|Warner Bros|Activision|Deep Silver|Focus Entertainment|Paradox|THQ|Konami|Koei|NetEase|HoYoverse|miHoYo|Larian|Remedy|PlayStation|Sony Interactive|Xbox Game Studios|Microsoft Studios|Pearl Abyss|Warhorse|Saber|Gearbox'
    $lanceurs = '(?i)^EA app|Ubisoft Connect|Battle\.net|Epic Games Launcher|Rockstar Games Launcher|^Origin$|^Steam$|GOG Galaxy'
    foreach ($e in @(Get-EntreesDesinstallationJeux)) {
        if (($e.Editeur -notmatch $editeurs) -or ($e.Nom -match $lanceurs)) { continue }
        if (Test-EntreeBattleNetJeu -Entree $e) { continue }
        if ($e.Nom -match '(?i)Redistributable|Runtime|Anti-?Cheat|Update|Driver|Launcher|Helper|Social Club|PlayStation (App|PC)|Soundtrack') { continue }
        $plateforme = 'Autre'
        if ($e.Editeur -match '(?i)Electronic Arts') { $plateforme = 'EA app' } elseif ($e.Editeur -match '(?i)Blizzard') { $plateforme = 'Battle.net' }
        $res += New-JeuDetecte -Nom $e.Nom -Plateforme $plateforme -Dossier $e.Dossier
    }
    return $res
}

function Get-JeuxInstalles {
    $tous = @()
    foreach ($source in @('Get-JeuxSteam', 'Get-JeuxXbox', 'Get-JeuxEpic', 'Get-JeuxUbisoft', 'Get-JeuxBattleNet', 'Get-JeuxAutres')) {
        try {
            $trouves = @(& $source)
            Write-Log ('Détection {0} : {1} jeu(x).' -f $source.Replace('Get-Jeux', ''), $trouves.Count)
            $tous += $trouves
        } catch { Write-Log ('Détection {0} impossible : {1}' -f $source, $_.Exception.Message) }
    }
    # Doublons (même nom ou même dossier vus par deux sources) : la première source l'emporte
    $vus = @{}
    $dossiersVus = @{}
    $res = @()
    foreach ($j in $tous) {
        $cle = Get-NomNormalise $j.Nom
        if ((-not $cle) -or $vus.ContainsKey($cle)) { continue }
        $cleDossier = ''
        if ($j.Dossier) { $cleDossier = ([string]$j.Dossier).TrimEnd('\').ToLowerInvariant() }
        if ($cleDossier -and $dossiersVus.ContainsKey($cleDossier)) { continue }
        $vus[$cle] = $true
        if ($cleDossier) { $dossiersVus[$cleDossier] = $true }
        $res += $j
    }
    return $res
}

# ---------- ROG Ally Life (rogallylife.com) : pages de réglages d'un jeu ----------
# Interroge l'interface publique WordPress du site : seuls les titres, adresses et dates sont lus, rien n'est copié.
# Résultat : Ok, Erreur, Requete (dernière recherche faite), Pages (Titre, Lien, Date, Appareil, Rang, Correspond, Reglages)
function Get-RalAppareil {
    param([string]$Titre)
    if ($Titre -match '(?i)xbox\s*ally\s*x\s*20') { return @{ Libelle = 'ROG Xbox Ally X20'; Rang = 2 } }
    if ($Titre -match '(?i)xbox\s*ally\s*x\b') { return @{ Libelle = 'ROG Xbox Ally X'; Rang = 1 } }
    if ($Titre -match '(?i)xbox\s*ally\b') { return @{ Libelle = 'ROG Xbox Ally'; Rang = 3 } }
    if ($Titre -match '(?i)\bally\s*x\b') { return @{ Libelle = 'ROG Ally X'; Rang = 3 } }
    if ($Titre -match '(?i)rog\s*ally\b') { return @{ Libelle = 'ROG Ally'; Rang = 4 } }
    return @{ Libelle = ''; Rang = 9 }
}

function Find-RalPages {
    param([string[]]$Requetes, [string[]]$NomsJeu)
    $res = @{ Ok = $false; Erreur = ''; Requete = ''; Pages = @() }
    # TLS 1.2 ajouté si .NET s'en tient à d'anciens protocoles (aucun effet si Windows choisit déjà)
    try {
        $p = [Net.ServicePointManager]::SecurityProtocol
        if (([int]$p -ne 0) -and (([int]$p -band 3072) -eq 0)) { [Net.ServicePointManager]::SecurityProtocol = $p -bor [Net.SecurityProtocolType]::Tls12 }
    } catch { }
    # Premier nom = nom complet nettoyé (référence du « même jeu ») ; les suivants = variantes raccourcies
    $normeComplete = ''
    if (@($NomsJeu).Count -gt 0) { $normeComplete = Get-NomNormalise ([string]@($NomsJeu)[0]) }
    $normes = @($NomsJeu | Where-Object { $_ } | ForEach-Object { Get-NomNormalise $_ } | Where-Object { $_.Length -ge 3 })
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $pages = New-Object System.Collections.Generic.List[object]
    $liens = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
    foreach ($requete in @($Requetes | Where-Object { $_ })) {
        $res.Requete = $requete
        $url = 'https://rogallylife.com/wp-json/wp/v2/posts?search={0}&orderby=relevance&per_page=50&_fields=title,link,date' -f [Uri]::EscapeDataString($requete)
        $brut = $null
        $erreur = ''
        try { $brut = Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 12 -UserAgent 'OptimiseurPC (Windows PowerShell)' -UseBasicParsing -ErrorAction Stop }
        catch { $erreur = $_.Exception.Message }
        # Page HTML au lieu de JSON (protection anti-robots, maintenance) : traitée comme une erreur
        if ((-not $erreur) -and ($brut -is [string])) { $erreur = 'réponse inattendue du site (page web au lieu de données)' }
        if ($erreur) {
            $res.Erreur = $erreur
            # Les pages déjà trouvées par une requête précédente sont gardées
            if ($pages.Count -eq 0) { $res.Ok = $false; return $res }
            break
        }
        $res.Ok = $true
        foreach ($e in @($brut)) {
            if (-not $e -or -not $e.link) { continue }
            $lien = [string]$e.link
            if ($lien -notmatch '^https://rogallylife\.com/') { continue }
            if (-not $liens.Add($lien)) { continue }
            $titre = [Net.WebUtility]::HtmlDecode([string]$e.title.rendered)
            $app = Get-RalAppareil $titre
            $normeTitre = Get-NomNormalise $titre
            # Nom du jeu isolé dans le titre : « <Jeu> ROG Xbox Ally X Game Settings », « The Best Settings For <Jeu> On The ROG Xbox Ally X »
            $partie = $titre -replace '(?i)^the best settings for\s+', ''
            $partie = $partie -replace '(?i)\s+(on\s+the\s+)?(rog\s+)?(xbox\s+)?ally\b.*$', ''
            $partie = $partie -replace '\([^)]*\)|\[[^\]]*\]', ' '
            $normePartie = Get-NomNormalise $partie
            $variante = $false
            foreach ($n in $normes) { if ($normeTitre.Contains($n)) { $variante = $true; break } }
            # Niveau 0 : même jeu ; 1 : titre contenant le nom complet (suite, extension) ; 2 : variante courte seulement ; 3 : autre
            if ($normeComplete -and ($normePartie -eq $normeComplete)) { $niveau = 0 }
            elseif ($normeComplete -and $normeTitre.Contains($normeComplete)) { $niveau = 1 }
            elseif ($variante) { $niveau = 2 }
            else { $niveau = 3 }
            $reglages = $titre -match '(?i)settings|r.glages'
            $date = $null
            try { $date = [datetime]::Parse([string]$e.date, $ci) } catch { }
            $score = $niveau * 100 + $app.Rang * 10
            if (-not $reglages) { $score += 50 }
            # Correspond (ouverture automatique) : seulement le même jeu
            $pages.Add([pscustomobject]@{ Titre = $titre; Lien = $lien; Date = $date; Appareil = $app.Libelle; Rang = $app.Rang; Niveau = $niveau; Correspond = ($niveau -eq 0); Reglages = $reglages; Score = $score })
        }
        # Requête suivante (nom raccourci) seulement si aucune page de réglages du même jeu n'a été trouvée
        if (@($pages | Where-Object { $_.Correspond -and $_.Reglages }).Count -gt 0) { break }
    }
    $res.Pages = @($pages | Sort-Object -Property @{ Expression = 'Score'; Ascending = $true }, @{ Expression = 'Date'; Descending = $true })
    return $res
}
# ===== module console : codecommun =====
# =============================================================================
# Module console : bilan « Avant de jouer », mode Xbox, batterie et veille, système, écran
# Code commun : utilisable dans l'interface ET dans les tâches de fond (aucun accès à l'interface ici).
# Lecture seule, sauf : bouton d'alimentation (Set/Restore-VeiBoutonAlimentation), trois retours au réglage
# d'usine de la mémoire (Reset-SysFichierEchange, Reset-SysCompression, Reset-SysMain, annulés par
# Restore-SysMemoire) et réparation de Gaming Services.
# =============================================================================

# Paramètres du module regroupés ici : références datées, emplacements, seuils.
# « À valider » : non vérifié sur la console (aucun essai possible lors de l'écriture).
function Get-BilParametres {
    return @{
        DateReferences         = '26/11/2026'
        BuildMinimum           = 26100                    # Windows 11 24H2 (mode Xbox, shaders précompilés)
        AcseMinimum            = '2.2.6.0'                # corrige des réglages SPL du mode Manuel (PauseHardware, source secondaire)
        AcseReference          = 'version 3 présentée par ASUS le 15/10/2026 (numéro 3.1.5.0 relevé dans un titre, non confirmé)'
        BiosMinimum            = 317                      # 30/04/2026 : réglage des cœurs P et E (source secondaire)
        BiosReference          = 'BIOS 319 du 14/10/2026 (source secondaire)'
        PiloteDateReference    = [datetime]'2026-10-10'   # pilote graphique officiel ASUS (source secondaire)
        PiloteShadersMinimum   = '26.6.1'                 # shaders précompilés, pilote AMD (Microsoft, 21/10/2026)
        PiloteShadersDateMin   = [datetime]'2026-05-01'   # déduction : numérotation AMD année.mois.n
        # Noms de paquets (à valider sur la console pour Armoury Crate SE)
        PaquetAcse             = '*ArmouryCrateSE*'
        PaquetAcsePrefere      = '(?i)ArmouryCrateSE$'
        LogicielAcse           = '(?i)Armoury ?Crate ?SE'   # repli : clés de désinstallation (à valider)
        PaquetXbox             = 'Microsoft.GamingApp'
        PaquetGameBar          = 'Microsoft.XboxGamingOverlay'
        # Registre : emplacements communautaires (à valider), sauf mention
        CleModeXbox            = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\GamingConfiguration'
        CleModeJeu             = 'HKEY_CURRENT_USER\Software\Microsoft\GameBar'
        CleHags                = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
        CleDirectX             = 'HKEY_CURRENT_USER\Software\Microsoft\DirectX\UserGpuPreferences'
        CleMemoire             = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
        CleHvci                = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'
        CleAlimentation        = 'HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Power'
        # Classe « Cartes graphiques » ; la valeur RadeonSoftwareVersion est à valider
        CleClasseAffichage     = 'SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        # Bouton d'alimentation : GUID vérifiés dans la documentation Microsoft le 26/11/2026
        GuidSousGroupeBoutons  = '4f971e89-eebd-4455-a8de-9e59040e7347'
        GuidBoutonAlimentation = '7648efa3-dd9c-4e3e-b566-50f929386280'
        # Seuils : déduction, sans source (à ajuster après usage)
        DisqueSystemeCritiqueGo = 10
        DisqueSystemeAvertGo    = 30
        AutreDisqueAvertGo      = 10
        LimiteChargeBas         = 78
        LimiteChargeHaut        = 82
        ChargePleine            = 98
        FrequenceAttendue       = 120
        ChargeValidationAlerte  = 90                      # Microsoft : le fichier géré grossit à 90 % de la limite
    }
}

# ---------- Outils ----------
function New-BilLigne {
    param([string]$Id, [string]$Nom, [string]$Etat, [string]$Detail, [string[]]$Groupes, [int]$Ordre,
          [string]$Action = '', [string]$ActionLibelle = '', [string]$ActionSysteme = '', [string]$ActionSystemeLibelle = '')
    return @{ Id = $Id; Nom = $Nom; Etat = $Etat; Detail = $Detail; Groupes = @($Groupes); Ordre = $Ordre
              Action = $Action; ActionLibelle = $ActionLibelle; ActionSysteme = $ActionSysteme; ActionSystemeLibelle = $ActionSystemeLibelle }
}

# Rang d'un état, pour retenir le plus grave de plusieurs contrôles
function Get-BilRangEtat {
    param([string]$Etat)
    switch ($Etat) {
        'À corriger' { return 3 }
        'À voir' { return 2 }
        'Bon' { return 1 }
    }
    return 0
}

function Get-BilNoteCompte {
    param([hashtable]$Contexte)
    if ($Contexte -and $Contexte.AutreCompte) {
        return (" Attention : valeur du compte administrateur {0}, pas du compte ouvert sur la console." -f $Contexte.CompteAdmin)
    }
    return ''
}

function Test-BilConsole {
    param([hashtable]$Contexte)
    return ([bool]$Contexte.EstConsole -or [bool]$Contexte.ModeConsole)
}

# Accès à un champ d'une table de hachage ou d'un objet (jeux détectés par le module Jeux)
function Test-BilChamp {
    param($Objet, [string]$Nom)
    if ($null -eq $Objet) { return $false }
    if ($Objet -is [System.Collections.IDictionary]) { return $Objet.Contains($Nom) }
    return ($null -ne $Objet.PSObject.Properties[$Nom])
}

function Get-BilChamp {
    param($Objet, [string]$Nom)
    if (-not (Test-BilChamp $Objet $Nom)) { return $null }
    if ($Objet -is [System.Collections.IDictionary]) { return $Objet[$Nom] }
    return $Objet.$Nom
}

# Valeur MajEnAttente : booléen, nombre d'octets ou texte selon la version du module Jeux
function Test-BilMajEnAttente {
    param($Valeur)
    if ($null -eq $Valeur) { return $false }
    if ($Valeur -is [bool]) { return $Valeur }
    $nombre = 0.0
    if ([double]::TryParse([string]$Valeur, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$nombre)) { return ($nombre -gt 0) }
    $t = ([string]$Valeur).Trim().ToLowerInvariant()
    return (($t -ne '') -and ($t -ne 'false') -and ($t -ne 'faux') -and ($t -ne 'non'))
}

# ---------- Mode Xbox ----------
# Actif : fonction documentée (type C# OptimiseurPC.XbmEtat). Configuré : valeur GamingHomeApp (source communautaire).
# explorer.exe : simple indice, non validé comme signe d'un bureau chargé.
function Get-XbmEtatBrut {
    $p = Get-BilParametres
    $e = @{ Actif = $null; Diagnostic = 'non lu'; Configure = $null; AppAccueil = $null; Explorateur = $null }
    # Signature non publiée : si un appel natif fermait brutalement l'application, le fichier témoin resterait en place
    # et l'appel ne serait plus tenté aux lancements suivants (le supprimer pour réessayer).
    $temoin = Join-Path $env:ProgramData 'OptimiseurPC\xbm_appel_en_cours.tmp'
    $appelInterrompu = $false
    if (Test-Path -LiteralPath $temoin) {
        $contenu = ''
        try { $contenu = ([IO.File]::ReadAllText($temoin)).Trim() } catch { }
        $appelInterrompu = ($contenu -ne [string]$PID)
    }
    if ($appelInterrompu) {
        $e.Diagnostic = ("lecture désactivée : un appel précédent ne s’est pas terminé (fermeture brutale ?). Supprimez le fichier {0} pour réessayer" -f $temoin)
    } elseif ('OptimiseurPC.XbmEtat' -as [type]) {
        try {
            try { [IO.File]::WriteAllText($temoin, [string]$PID) } catch { }
            $v = [OptimiseurPC.XbmEtat]::Lire()
            if ($v -eq 1) { $e.Actif = $true } elseif ($v -eq 0) { $e.Actif = $false }
            $e.Diagnostic = [string][OptimiseurPC.XbmEtat]::Diagnostic
        } catch {
            $e.Diagnostic = 'erreur : ' + $_.Exception.Message
        } finally {
            Remove-Item -LiteralPath $temoin -Force -ErrorAction SilentlyContinue
        }
    } else {
        $e.Diagnostic = 'code C# non compilé'
    }
    try {
        $valeur = [Microsoft.Win32.Registry]::GetValue($p.CleModeXbox, 'GamingHomeApp', $null)
        if ($null -ne $valeur) {
            $e.AppAccueil = [string]$valeur
            $e.Configure = (-not [string]::IsNullOrWhiteSpace($e.AppAccueil))
        }
    } catch { }
    try {
        $session = (Get-Process -Id $PID -ErrorAction Stop).SessionId
        $e.Explorateur = (@(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $session }).Count -gt 0)
    } catch { }
    return $e
}

# ---------- Batterie ----------
# Valeurs en mW ou mWh converties en W ou Wh ; les valeurs « inconnues » des pilotes (0x80000000, 0xFFFFFFFF) sont écartées
function ConvertTo-BatUnite {
    param($Valeur, [double]$Maximum)
    if ($null -eq $Valeur) { return $null }
    $d = 0.0
    try { $d = [double]$Valeur } catch { return $null }
    if (($d -le 0) -or ($d -ge $Maximum)) { return $null }
    return ($d / 1000)
}

# État de la batterie : GetSystemPowerStatus (Windows Forms), puis classes root\wmi BatteryStatus,
# BatteryFullChargedCapacity, BatteryStaticData (classes standard, à valider sur la console)
function Get-BatEtat {
    $b = @{ Presente = $null; Secteur = $null; EnCharge = $null; Decharge = $null; Pourcentage = $null
            ChargeW = $null; DechargeW = $null; RestanteWh = $null; PleineWh = $null; OrigineWh = $null }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $etatAlim = [System.Windows.Forms.SystemInformation]::PowerStatus
        $indicateurs = [int]$etatAlim.BatteryChargeStatus
        # 255 = inconnu ; 128 = aucune batterie ; 8 = en charge
        if ($indicateurs -ne 255) {
            $b.Presente = (($indicateurs -band 128) -eq 0)
            if ($b.Presente) { $b.EnCharge = (($indicateurs -band 8) -ne 0) }
        }
        $ligne = [string]$etatAlim.PowerLineStatus
        if ($ligne -eq 'Online') { $b.Secteur = $true } elseif ($ligne -eq 'Offline') { $b.Secteur = $false }
        $part = [double]$etatAlim.BatteryLifePercent
        if ($b.Presente -and ($part -ge 0) -and ($part -le 1)) { $b.Pourcentage = [int][math]::Round($part * 100) }
    } catch { }
    try {
        $s = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'BatteryStatus' -ErrorAction Stop) | Select-Object -First 1
        if ($s) {
            if ($null -eq $b.Presente) { $b.Presente = $true }
            if ($null -ne $s.PowerOnline) { $b.Secteur = [bool]$s.PowerOnline }
            if ($null -ne $s.Charging) { $b.EnCharge = [bool]$s.Charging }
            if ($null -ne $s.Discharging) { $b.Decharge = [bool]$s.Discharging }
            $b.ChargeW = ConvertTo-BatUnite $s.ChargeRate 500000
            $b.DechargeW = ConvertTo-BatUnite $s.DischargeRate 500000
            $b.RestanteWh = ConvertTo-BatUnite $s.RemainingCapacity 10000000
        }
    } catch { }
    try {
        $f = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'BatteryFullChargedCapacity' -ErrorAction Stop) | Select-Object -First 1
        if ($f) { $b.PleineWh = ConvertTo-BatUnite $f.FullChargedCapacity 10000000 }
    } catch { }
    $statique = $null
    try { $statique = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'BatteryStaticData' -ErrorAction Stop) | Select-Object -First 1 } catch { }
    if (-not $statique) {
        try { $statique = @(Get-WmiObject -Namespace 'root\wmi' -Class 'BatteryStaticData' -ErrorAction Stop) | Select-Object -First 1 } catch { }
    }
    if ($statique) { $b.OrigineWh = ConvertTo-BatUnite $statique.DesignedCapacity 10000000 }
    if (($null -eq $b.Pourcentage) -and $b.RestanteWh -and $b.PleineWh) { $b.Pourcentage = [int][math]::Round(100 * $b.RestanteWh / $b.PleineWh) }
    if (($null -ne $b.Pourcentage) -and ($b.Pourcentage -gt 100)) { $b.Pourcentage = 100 }
    if (($null -eq $b.Decharge) -and ($b.Secteur -eq $false) -and $b.Presente) { $b.Decharge = $true }
    return $b
}

# ---------- Veille et bouton d'alimentation ----------
function Get-VeiLibelleAction {
    param($Valeur)
    if ($null -eq $Valeur) { return 'non lu' }
    switch ([int]$Valeur) {
        0 { return 'ne rien faire' }
        1 { return 'veille' }
        2 { return 'veille prolongée' }
        3 { return 'arrêter' }
    }
    return ('valeur {0} (non documentée)' -f $Valeur)
}

# Lecture par GUID : API powrprof (type C# OptimiseurPC.VeiAlimentation), repli sur les classes CIM du plan
function Get-VeiEtat {
    $p = Get-BilParametres
    $v = @{ Schema = $null; BoutonSecteur = $null; BoutonBatterie = $null; Hibernation = $null; FichierPresent = $null
            FichierOctets = $null; VeilleModerne = $null; Source = 'non lue' }
    if ('OptimiseurPC.VeiAlimentation' -as [type]) {
        try {
            $v.Schema = [OptimiseurPC.VeiAlimentation]::SchemaActif()
            if ($v.Schema) {
                $ac = [OptimiseurPC.VeiAlimentation]::LireIndex($v.Schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, $true)
                $dc = [OptimiseurPC.VeiAlimentation]::LireIndex($v.Schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, $false)
                if ($ac -ge 0) { $v.BoutonSecteur = [int]$ac }
                if ($dc -ge 0) { $v.BoutonBatterie = [int]$dc }
                $v.Source = 'API Windows powrprof'
            }
            $cap = [OptimiseurPC.VeiAlimentation]::Capacites()
            if ($cap) {
                $v.Hibernation = ($cap[6] -ne 0)
                $v.FichierPresent = ($cap[8] -ne 0)
                $v.VeilleModerne = ($cap[20] -ne 0)
            }
        } catch { }
    }
    if (($null -eq $v.BoutonSecteur) -or ($null -eq $v.BoutonBatterie)) {
        try {
            if (-not $v.Schema) {
                $plan = @(Get-CimInstance -Namespace 'root\cimv2\power' -ClassName 'Win32_PowerPlan' -ErrorAction Stop | Where-Object { $_.IsActive }) | Select-Object -First 1
                if ($plan) { $v.Schema = ([string]$plan.InstanceID -replace '^.*\{(.*)\}.*$', '$1') }
            }
            if ($v.Schema) {
                $filtre = "InstanceID LIKE '%{0}%'" -f $p.GuidBoutonAlimentation
                foreach ($i in @(Get-CimInstance -Namespace 'root\cimv2\power' -ClassName 'Win32_PowerSettingDataIndex' -Filter $filtre -ErrorAction Stop)) {
                    $id = [string]$i.InstanceID
                    if ($id.IndexOf([string]$v.Schema, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
                    if (($id -match '\\AC\\') -and ($null -eq $v.BoutonSecteur)) { $v.BoutonSecteur = [int]$i.SettingIndexValue }
                    if (($id -match '\\DC\\') -and ($null -eq $v.BoutonBatterie)) { $v.BoutonBatterie = [int]$i.SettingIndexValue }
                }
                $v.Source = "classes CIM du plan d’alimentation (à valider)"
            }
        } catch { }
    }
    try {
        $fichier = New-Object IO.FileInfo (Join-Path ($env:SystemDrive + '\') 'hiberfil.sys')
        if ($fichier.Exists) {
            $v.FichierOctets = [double]$fichier.Length
            if ($null -eq $v.FichierPresent) { $v.FichierPresent = $true }
        } elseif ($null -eq $v.FichierPresent) { $v.FichierPresent = $false }
    } catch { }
    if ($null -eq $v.Hibernation) {
        try {
            $h = [Microsoft.Win32.Registry]::GetValue($p.CleAlimentation, 'HibernateEnabled', $null)
            if ($null -ne $h) { $v.Hibernation = ([int]$h -ne 0) }
        } catch { }
    }
    return $v
}

# powercfg.exe appelé uniquement avec des GUID ; aucune sortie texte (traduite) n'est analysée
function Invoke-VeiPowercfg {
    param([string[]]$Arguments)
    $exe = Join-Path $env:SystemRoot 'System32\powercfg.exe'
    $sortie = & $exe @Arguments 2>&1
    if ($LASTEXITCODE -eq 0) { return $true }
    Write-Log ('powercfg {0} : échec (code {1}) {2}' -f ($Arguments -join ' '), $LASTEXITCODE, (($sortie | Out-String).Trim()))
    return $false
}

# Bouton d'alimentation = veille prolongée (2). Valeurs d'origine sauvegardées une seule fois, avant toute écriture.
# Ne touche jamais à la veille prolongée elle-même (jamais de powercfg /hibernate).
function Set-VeiBoutonAlimentation {
    param([bool]$Batterie = $true, [bool]$Secteur = $false, [string]$Fichier)
    $p = Get-BilParametres
    $etat = Get-VeiEtat
    if (-not $etat.Schema) { Write-Log "Bouton d’alimentation : plan d’alimentation actif non lu ; rien n’est modifié."; return $false }
    if ($etat.Hibernation -eq $false) { Write-Log "Bouton d’alimentation : la veille prolongée n’est pas disponible sur cet appareil ; rien n’est modifié."; return $false }
    if (-not (Test-Path -LiteralPath $Fichier)) {
        if (($null -eq $etat.BoutonSecteur) -or ($null -eq $etat.BoutonBatterie)) {
            Write-Log "Bouton d’alimentation : valeurs d’origine illisibles, sauvegarde impossible ; rien n’est modifié."
            return $false
        }
        $origine = @{ Schema = [string]$etat.Schema; Secteur = [int]$etat.BoutonSecteur; Batterie = [int]$etat.BoutonBatterie; Date = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
        try {
            [IO.File]::WriteAllText($Fichier, (ConvertTo-Json -InputObject $origine -Depth 6), [Text.Encoding]::UTF8)
        } catch {
            Write-Log ("Bouton d’alimentation : sauvegarde impossible ({0}) ; rien n’est modifié." -f $_.Exception.Message)
            return $false
        }
        Write-Log ("Bouton d’alimentation : valeurs d’origine sauvegardées (secteur : {0} ; batterie : {1})." -f (Get-VeiLibelleAction $etat.BoutonSecteur), (Get-VeiLibelleAction $etat.BoutonBatterie))
    } else {
        # Sauvegarde existante : elle doit concerner le plan actif, sinon le retour en arrière serait faussé
        $existante = $null
        try { $existante = (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8) | ConvertFrom-Json } catch { }
        if ((-not $existante) -or ([string]$existante.Schema -ine [string]$etat.Schema)) {
            Write-Log "Bouton d’alimentation : la sauvegarde existante est illisible ou concerne un autre plan d’alimentation ; rien n’est modifié. Rétablissez d’abord le réglage d’origine."
            return $false
        }
    }
    $ok = $true
    if ($Batterie) { $ok = (Invoke-VeiPowercfg -Arguments @('/setdcvalueindex', $etat.Schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, '2')) -and $ok }
    if ($Secteur) { $ok = (Invoke-VeiPowercfg -Arguments @('/setacvalueindex', $etat.Schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, '2')) -and $ok }
    $ok = (Invoke-VeiPowercfg -Arguments @('/setactive', $etat.Schema)) -and $ok
    $apres = Get-VeiEtat
    Write-Log ("Bouton d’alimentation : sur secteur = {0} ; sur batterie = {1}. Retour en arrière : « Rétablir le réglage d’origine » (onglet Bilan, Batterie et veille) ou « Tout rétablir »." -f (Get-VeiLibelleAction $apres.BoutonSecteur), (Get-VeiLibelleAction $apres.BoutonBatterie))
    return $ok
}

function Restore-VeiBoutonAlimentation {
    param([string]$Fichier)
    $p = Get-BilParametres
    if (-not (Test-Path -LiteralPath $Fichier)) { Write-Log "Bouton d’alimentation : aucune sauvegarde, rien à rétablir."; return $false }
    $o = $null
    try { $o = (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8) | ConvertFrom-Json } catch { }
    if ((-not $o) -or (-not $o.Schema) -or ($null -eq $o.Secteur) -or ($null -eq $o.Batterie)) {
        Write-Log "Bouton d’alimentation : sauvegarde illisible ; rien n’est modifié. Réglage à la main : Paramètres > Système > Alimentation."
        return $false
    }
    $schema = [string]$o.Schema
    $ok = Invoke-VeiPowercfg -Arguments @('/setacvalueindex', $schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, ([string][int]$o.Secteur))
    $ok = (Invoke-VeiPowercfg -Arguments @('/setdcvalueindex', $schema, $p.GuidSousGroupeBoutons, $p.GuidBoutonAlimentation, ([string][int]$o.Batterie))) -and $ok
    $actif = Get-VeiEtat
    if ($actif.Schema -and ([string]$actif.Schema -ieq $schema)) { $ok = (Invoke-VeiPowercfg -Arguments @('/setactive', $schema)) -and $ok }
    if ($ok) {
        Remove-Item -LiteralPath $Fichier -Force -ErrorAction SilentlyContinue
        Write-Log ("Bouton d’alimentation : réglage d’origine rétabli (secteur : {0} ; batterie : {1})." -f (Get-VeiLibelleAction ([int]$o.Secteur)), (Get-VeiLibelleAction ([int]$o.Batterie)))
    } else {
        Write-Log "Bouton d’alimentation : rétablissement incomplet ; la sauvegarde est conservée pour un nouvel essai."
    }
    return $ok
}

# ---------- Mémoire : fichier d'échange, charge de validation, compression, SysMain ----------
function Get-SysTexteDemarrage {
    param($Start, $Delayed)
    switch ([int]$Start) {
        2 { if ([int]$Delayed -eq 1) { return 'automatique (différé)' } else { return 'automatique' } }
        3 { return 'manuel' }
        4 { return 'désactivé' }
    }
    return 'inconnu'
}

function Get-SysMemoireEtat {
    $p = Get-BilParametres
    $m = @{ FichierAuto = $null; Fichiers = @(); Reglages = @(); PagingFiles = $null; TotalMo = $null; EngageeMo = $null; LimiteMo = $null
            Compression = $null; CompressionSource = ''; SysMainExiste = $null; SysMainEnCours = $null; SysMainStart = $null; SysMainDelayed = $null }
    try { $m.FichierAuto = [bool](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).AutomaticManagedPagefile } catch { }
    try {
        foreach ($u in @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction Stop)) {
            $m.Fichiers += @{ Nom = [string]$u.Name; AlloueMo = [double]$u.AllocatedBaseSize; UtiliseMo = [double]$u.CurrentUsage; PicMo = [double]$u.PeakUsage }
        }
    } catch { }
    try {
        foreach ($s in @(Get-CimInstance -ClassName Win32_PageFileSetting -ErrorAction Stop)) {
            $m.Reglages += @{ Nom = [string]$s.Name; InitialMo = [double]$s.InitialSize; MaximumMo = [double]$s.MaximumSize }
        }
    } catch { }
    try {
        $pf = [Microsoft.Win32.Registry]::GetValue($p.CleMemoire, 'PagingFiles', $null)
        if ($null -ne $pf) { $m.PagingFiles = @(@($pf) | ForEach-Object { [string]$_ }) }
    } catch { }
    try {
        $info = Get-InfoMemoire
        $m.TotalMo = $info.TotalMo
        $m.EngageeMo = $info.EngageeMo
        $m.LimiteMo = $info.LimiteEngagementMo
    } catch { }
    try {
        $agent = Get-MMAgent -ErrorAction Stop
        if ($null -ne $agent.MemoryCompression) { $m.Compression = [bool]$agent.MemoryCompression; $m.CompressionSource = 'Get-MMAgent' }
    } catch { }
    if ($null -eq $m.Compression) {
        try {
            $m.Compression = (@(Get-Process -Name 'MemCompression' -ErrorAction SilentlyContinue).Count -gt 0)
            $m.CompressionSource = 'présence du processus MemCompression (indice à valider)'
        } catch { }
    }
    try {
        $svc = Get-Service -Name 'SysMain' -ErrorAction Stop
        $m.SysMainExiste = $true
        $m.SysMainEnCours = ([string]$svc.Status -eq 'Running')
        $conf = Get-ConfigDemarrageService -Nom 'SysMain'
        if ($conf.Start -ge 0) { $m.SysMainStart = [int]$conf.Start; $m.SysMainDelayed = [int]$conf.Delayed }
    } catch { $m.SysMainExiste = $false }
    return $m
}

function Read-SysSauvegarde {
    param([string]$Fichier)
    $h = @{}
    if ($Fichier -and (Test-Path -LiteralPath $Fichier)) {
        try {
            $o = (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($o) { foreach ($prop in $o.PSObject.Properties) { $h[$prop.Name] = $prop.Value } }
        } catch { Write-Log ('Sauvegarde des réglages mémoire illisible : ' + $_.Exception.Message) }
    }
    return $h
}

function Save-SysSauvegarde {
    param([hashtable]$Sauvegarde, [string]$Fichier)
    if ($Sauvegarde.Count -eq 0) { Remove-Item -LiteralPath $Fichier -Force -ErrorAction SilentlyContinue; return }
    [IO.File]::WriteAllText($Fichier, (ConvertTo-Json -InputObject $Sauvegarde -Depth 6), [Text.Encoding]::UTF8)
}

# Retour au réglage d'usine n° 1 : fichier d'échange géré par le système (effet complet après redémarrage)
function Reset-SysFichierEchange {
    param([string]$Fichier)
    $p = Get-BilParametres
    try {
        $s = Read-SysSauvegarde -Fichier $Fichier
        if (-not $s.ContainsKey('FichierEchange')) {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            $pf = [Microsoft.Win32.Registry]::GetValue($p.CleMemoire, 'PagingFiles', $null)
            $s['FichierEchange'] = @{ Auto = [bool]$cs.AutomaticManagedPagefile; PagingFilesExiste = ($null -ne $pf)
                                      PagingFiles = @(@($pf) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ }) }
            Save-SysSauvegarde -Sauvegarde $s -Fichier $Fichier
            Write-Log ("Fichier d’échange : configuration d’origine sauvegardée ({0})." -f $Fichier)
        }
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop
        Write-Log "Fichier d’échange : gestion automatique par Windows rétablie (réglage d’usine). Effet complet au prochain redémarrage."
        return $true
    } catch {
        Write-Log ("Fichier d’échange : échec du retour au réglage d’usine ({0}). Rien d’autre n’a été modifié." -f $_.Exception.Message)
        return $false
    }
}

# Retour au réglage d'usine n° 2 : compression mémoire activée
function Reset-SysCompression {
    param([string]$Fichier)
    try {
        $s = Read-SysSauvegarde -Fichier $Fichier
        if (-not $s.ContainsKey('Compression')) {
            $actuel = $null
            try { $actuel = [bool](Get-MMAgent -ErrorAction Stop).MemoryCompression } catch { }
            if ($null -eq $actuel) { Write-Log "Compression mémoire : état d’origine illisible, sauvegarde impossible ; rien n’est modifié."; return $false }
            $s['Compression'] = @{ Active = $actuel }
            Save-SysSauvegarde -Sauvegarde $s -Fichier $Fichier
            Write-Log ("Compression mémoire : état d’origine sauvegardé ({0})." -f $Fichier)
        }
        Enable-MMAgent -MemoryCompression -ErrorAction Stop
        Write-Log "Compression mémoire : réactivée (réglage par défaut de Windows). Effet complet après redémarrage (indication communautaire)."
        return $true
    } catch {
        Write-Log ("Compression mémoire : échec de la réactivation ({0})." -f $_.Exception.Message)
        return $false
    }
}

# Retour au réglage d'usine n° 3 : service SysMain en démarrage automatique, démarré
function Reset-SysMain {
    param([string]$Fichier)
    try {
        $s = Read-SysSauvegarde -Fichier $Fichier
        if (-not $s.ContainsKey('SysMain')) {
            $conf = Get-ConfigDemarrageService -Nom 'SysMain'
            if ($conf.Start -lt 0) { Write-Log "Service SysMain introuvable ; rien n’est modifié."; return $false }
            $s['SysMain'] = @{ Start = [int]$conf.Start; Delayed = [int]$conf.Delayed }
            Save-SysSauvegarde -Sauvegarde $s -Fichier $Fichier
            Write-Log ("Service SysMain : configuration d’origine sauvegardée ({0})." -f $Fichier)
        }
        $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
        $sortie = & $sc config SysMain start= auto 2>&1
        if ($LASTEXITCODE -ne 0) { Write-Log ('Service SysMain : échec du changement de démarrage ({0}).' -f (($sortie | Out-String).Trim())); return $false }
        try { Start-Service -Name 'SysMain' -ErrorAction Stop } catch { Write-Log ('Service SysMain : démarrage différé au prochain redémarrage ({0}).' -f $_.Exception.Message) }
        Write-Log "Service SysMain : démarrage automatique rétabli (réglage par défaut de Windows)."
        return $true
    } catch {
        Write-Log ("Service SysMain : échec du retour au réglage d’usine ({0})." -f $_.Exception.Message)
        return $false
    }
}

# Annule les retours au réglage d'usine : remet chaque élément sauvegardé dans son état d'avant l'Optimiseur
function Restore-SysMemoire {
    param([string]$Fichier)
    $p = Get-BilParametres
    $s = Read-SysSauvegarde -Fichier $Fichier
    if ($s.Count -eq 0) { Write-Log 'Mémoire : aucune sauvegarde, rien à rétablir.'; return $false }
    $echecs = 0
    if ($s.ContainsKey('FichierEchange')) {
        $o = $s['FichierEchange']
        try {
            if (-not [bool]$o.Auto) {
                $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
                Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $false } -ErrorAction Stop
                if ([bool]$o.PagingFilesExiste) {
                    $valeurs = [string[]]@(@($o.PagingFiles) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
                    [Microsoft.Win32.Registry]::SetValue($p.CleMemoire, 'PagingFiles', $valeurs, [Microsoft.Win32.RegistryValueKind]::MultiString)
                }
                Write-Log "Fichier d’échange : configuration d’origine rétablie (effet au prochain redémarrage)."
            } else {
                Write-Log "Fichier d’échange : la gestion automatique était déjà la configuration d’origine."
            }
            $s.Remove('FichierEchange')
        } catch { $echecs++; Write-Log ("Fichier d’échange : rétablissement impossible ({0})." -f $_.Exception.Message) }
    }
    if ($s.ContainsKey('Compression')) {
        try {
            if (-not [bool]$s['Compression'].Active) {
                Disable-MMAgent -MemoryCompression -ErrorAction Stop
                Write-Log "Compression mémoire : état d’origine rétabli (désactivée)."
            } else {
                Write-Log "Compression mémoire : elle était déjà active à l’origine."
            }
            $s.Remove('Compression')
        } catch { $echecs++; Write-Log ("Compression mémoire : rétablissement impossible ({0})." -f $_.Exception.Message) }
    }
    if ($s.ContainsKey('SysMain')) {
        $o = $s['SysMain']
        $mode = $null
        switch ([int]$o.Start) {
            2 { if ([int]$o.Delayed -eq 1) { $mode = 'delayed-auto' } else { $mode = 'auto' } }
            3 { $mode = 'demand' }
            4 { $mode = 'disabled' }
        }
        if ($mode) {
            $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
            $sortie = & $sc config SysMain start= $mode 2>&1
            if ($LASTEXITCODE -eq 0) {
                if ($mode -eq 'disabled') { Stop-Service -Name 'SysMain' -Force -ErrorAction SilentlyContinue }
                Write-Log ("Service SysMain : démarrage d’origine rétabli ({0})." -f $mode)
                $s.Remove('SysMain')
            } else { $echecs++; Write-Log ('Service SysMain : rétablissement impossible ({0}).' -f (($sortie | Out-String).Trim())) }
        } else { $echecs++; Write-Log 'Service SysMain : configuration sauvegardée non reconnue ; rien n''est modifié.' }
    }
    try { Save-SysSauvegarde -Sauvegarde $s -Fichier $Fichier } catch { Write-Log ('Sauvegarde mémoire non mise à jour : ' + $_.Exception.Message) }
    Write-Log 'Redémarrez la console pour appliquer complètement ces changements.'
    return ($echecs -eq 0)
}

# ---------- Réglages Windows pour le jeu (lecture seule, emplacements communautaires à valider) ----------
function Get-SysReglagesJeu {
    $p = Get-BilParametres
    $r = @{ ModeJeu = $null; Hags = $null; DirectX = $null; FenetreOptim = $null; Vrr = $null }
    try { $v = [Microsoft.Win32.Registry]::GetValue($p.CleModeJeu, 'AutoGameModeEnabled', $null); if ($null -ne $v) { $r.ModeJeu = [int]$v } } catch { }
    try { $v = [Microsoft.Win32.Registry]::GetValue($p.CleHags, 'HwSchMode', $null); if ($null -ne $v) { $r.Hags = [int]$v } } catch { }
    try {
        $v = [Microsoft.Win32.Registry]::GetValue($p.CleDirectX, 'DirectXUserGlobalSettings', $null)
        if ($null -ne $v) {
            $r.DirectX = [string]$v
            if ($r.DirectX -match 'SwapEffectUpgradeEnable=(\d)') { $r.FenetreOptim = [int]$matches[1] }
            if ($r.DirectX -match 'VRROptimizeEnable=(\d)') { $r.Vrr = [int]$matches[1] }
        }
    } catch { }
    return $r
}

# ---------- Versions ----------
function Get-BilVersionPaquet {
    param([string]$Nom, [string]$Prefere = '')
    $paquets = @()
    try { $paquets = @(Get-AppxPackage -Name $Nom -ErrorAction Stop) } catch { }
    # Paquet installé pour un autre compte (session administrateur différente) : recherche pour tous les comptes
    if ($paquets.Count -eq 0) { try { $paquets = @(Get-AppxPackage -Name $Nom -AllUsers -ErrorAction Stop) } catch { } }
    if ($Prefere) {
        $exacts = @($paquets | Where-Object { [string]$_.Name -match $Prefere })
        if ($exacts.Count -gt 0) { $paquets = $exacts }
    }
    $meilleur = $null
    $meilleureVersion = $null
    foreach ($pk in $paquets) {
        $ver = $null
        try { $ver = [version][string]$pk.Version } catch { }
        if (($null -eq $meilleur) -or ($ver -and $meilleureVersion -and ($ver -gt $meilleureVersion))) { $meilleur = $pk; $meilleureVersion = $ver }
    }
    if ($meilleur) { return @{ Nom = [string]$meilleur.Name; Version = [string]$meilleur.Version } }
    return $null
}

# Repli : logiciel classique déclaré dans les clés de désinstallation (64 et 32 bits)
function Get-BilVersionLogiciel {
    param([string]$Motif)
    foreach ($sousCle in @('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        $cle = $null
        try {
            $cle = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sousCle, $false)
            if (-not $cle) { continue }
            foreach ($n in $cle.GetSubKeyNames()) {
                $sous = $null
                try {
                    $sous = $cle.OpenSubKey($n, $false)
                    if (-not $sous) { continue }
                    $nom = [string]$sous.GetValue('DisplayName', '')
                    $version = [string]$sous.GetValue('DisplayVersion', '')
                    if ($nom -and $version -and ($nom -match $Motif)) { return @{ Nom = $nom; Version = $version } }
                } catch { } finally { if ($sous) { $sous.Close() } }
            }
        } catch { } finally { if ($cle) { $cle.Close() } }
    }
    return $null
}

# Version « AMD Software » écrite par le pilote dans la classe des cartes graphiques (valeur à valider sur la console)
function Get-BilVersionRadeon {
    $p = Get-BilParametres
    $resultat = $null
    $cle = $null
    try {
        $cle = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($p.CleClasseAffichage, $false)
        if ($cle) {
            foreach ($n in $cle.GetSubKeyNames()) {
                if ($n -notmatch '^\d{4}$') { continue }
                $sous = $null
                try {
                    $sous = $cle.OpenSubKey($n, $false)
                    if ($sous) {
                        $valeur = $sous.GetValue('RadeonSoftwareVersion', $null)
                        if ($valeur) { $resultat = ([string]$valeur).Trim() }
                    }
                } catch { } finally { if ($sous) { $sous.Close() } }
                if ($resultat) { break }
            }
        }
    } catch { } finally { if ($cle) { $cle.Close() } }
    return $resultat
}

function Get-SysVersions {
    $p = Get-BilParametres
    $v = @{ Build = $null; BuildComplet = ''; VersionAffichee = ''; Systeme = 'Windows'; Acse = $null; Xbox = $null; GameBar = $null
            Bios = ''; BiosNumero = $null; Radeon = $null }
    $cv = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    try {
        $b = [Microsoft.Win32.Registry]::GetValue($cv, 'CurrentBuild', $null)
        if ($b) { $v.Build = [int]$b }
        $u = [Microsoft.Win32.Registry]::GetValue($cv, 'UBR', $null)
        $v.VersionAffichee = [string][Microsoft.Win32.Registry]::GetValue($cv, 'DisplayVersion', '')
        if ($null -ne $v.Build) {
            $v.BuildComplet = [string]$v.Build
            if ($null -ne $u) { $v.BuildComplet += ('.' + [string]$u) }
        }
    } catch { }
    if ($null -eq $v.Build) { try { $v.Build = [int][Environment]::OSVersion.Version.Build; $v.BuildComplet = [string]$v.Build } catch { } }
    try { $v.Systeme = [string](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption } catch { }
    try {
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
        $v.Bios = ([string]$bios.SMBIOSBIOSVersion).Trim()
        # Forme attendue « RC73XA.317 » (à valider) : numéro = trois derniers chiffres
        if ($v.Bios -match '(\d{3})\s*$') { $v.BiosNumero = [int]$matches[1] }
    } catch { }
    $v.Acse = Get-BilVersionPaquet -Nom $p.PaquetAcse -Prefere $p.PaquetAcsePrefere
    if (-not $v.Acse) { $v.Acse = Get-BilVersionLogiciel -Motif $p.LogicielAcse }
    $v.Xbox = Get-BilVersionPaquet -Nom $p.PaquetXbox
    $v.GameBar = Get-BilVersionPaquet -Nom $p.PaquetGameBar
    $v.Radeon = Get-BilVersionRadeon
    return $v
}

# ---------- Écran et cartes graphiques ----------
function Get-EcrCartes {
    $liste = @()
    foreach ($c in @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)) {
        $date = $null
        try { if ($c.DriverDate) { $date = [datetime]$c.DriverDate } } catch { }
        $frequence = $null
        if ($c.CurrentRefreshRate) { $frequence = [int]$c.CurrentRefreshRate }
        $liste += @{ Nom = ([string]$c.Name).Trim(); Version = [string]$c.DriverVersion; Date = $date; Frequence = $frequence
                     Largeur = $c.CurrentHorizontalResolution; Hauteur = $c.CurrentVerticalResolution
                     Amd = ([string]$c.Name -match '(?i)AMD|Radeon') }
    }
    return $liste
}

# Carte graphique principale : AMD active en priorité, sinon la première carte active, sinon la première
function Get-EcrCartePrincipale {
    param([object[]]$Cartes)
    $cartes = @($Cartes | Where-Object { $null -ne $_ })
    $choix = @($cartes | Where-Object { $_.Amd -and $_.Frequence }) | Select-Object -First 1
    if (-not $choix) { $choix = @($cartes | Where-Object { $_.Frequence }) | Select-Object -First 1 }
    if (-not $choix) { $choix = @($cartes | Where-Object { $_.Amd }) | Select-Object -First 1 }
    if (-not $choix) { $choix = $cartes | Select-Object -First 1 }
    return $choix
}

# ---------- Lecteurs ----------
function Get-BilDisques {
    $liste = @()
    $systeme = [string]$env:SystemDrive
    foreach ($d in @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=2 OR DriveType=3' -ErrorAction Stop)) {
        $e = @{ Lettre = [string]$d.DeviceID; Type = [int]$d.DriveType; Fs = [string]$d.FileSystem; Libre = [double]$d.FreeSpace
                Taille = [double]$d.Size; Nom = [string]$d.VolumeName; Systeme = ([string]$d.DeviceID -ieq $systeme); Bus = ''; Carte = $false }
        # Un lecteur de carte peut se déclarer « fixe » : type de bus lu pour les lecteurs fixes autres que le système
        if ((-not $e.Systeme) -and ($e.Type -eq 3) -and $e.Lettre) {
            try { $e.Bus = [string](Get-Partition -DriveLetter ($e.Lettre.TrimEnd(':')) -ErrorAction Stop | Get-Disk -ErrorAction Stop | Select-Object -First 1).BusType } catch { }
        }
        $e.Carte = ($e.Type -eq 2) -or (@('SD', '12', 'MMC', '13') -contains $e.Bus)
        $liste += $e
    }
    return $liste
}

# ---------- Intégrité de la mémoire (information neutre) ----------
function Get-BilHvci {
    $p = Get-BilParametres
    $h = @{ Config = $null; Active = $null }
    try { $v = [Microsoft.Win32.Registry]::GetValue($p.CleHvci, 'Enabled', $null); if ($null -ne $v) { $h.Config = ([int]$v -eq 1) } } catch { }
    try {
        $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        $h.Active = (@($dg.SecurityServicesRunning) -contains 2)
    } catch { }
    return $h
}

# ---------- Collecte complète (tâche de fond du bilan) ----------
function Get-BilDonnees {
    $d = @{ Date = (Get-Date); Xbox = @{}; Batterie = @{}; Veille = @{}; Memoire = @{}; Reglages = @{}; Versions = @{}
            Cartes = @(); Ecrans = $null; Disques = @(); Hvci = @{}; Erreurs = @() }
    try { $d.Xbox = Get-XbmEtatBrut } catch { $d.Erreurs += ('mode Xbox : ' + $_.Exception.Message) }
    try { $d.Batterie = Get-BatEtat } catch { $d.Erreurs += ('batterie : ' + $_.Exception.Message) }
    try { $d.Veille = Get-VeiEtat } catch { $d.Erreurs += ('veille : ' + $_.Exception.Message) }
    try { $d.Memoire = Get-SysMemoireEtat } catch { $d.Erreurs += ('mémoire : ' + $_.Exception.Message) }
    try { $d.Reglages = Get-SysReglagesJeu } catch { $d.Erreurs += ('réglages : ' + $_.Exception.Message) }
    try { $d.Versions = Get-SysVersions } catch { $d.Erreurs += ('versions : ' + $_.Exception.Message) }
    try { $d.Cartes = @(Get-EcrCartes) } catch { $d.Erreurs += ('cartes graphiques : ' + $_.Exception.Message) }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $d.Ecrans = @([System.Windows.Forms.Screen]::AllScreens).Count
    } catch { }
    try { $d.Disques = @(Get-BilDisques) } catch { $d.Erreurs += ('lecteurs : ' + $_.Exception.Message) }
    try { $d.Hvci = Get-BilHvci } catch { $d.Erreurs += ('intégrité de la mémoire : ' + $_.Exception.Message) }
    foreach ($erreur in $d.Erreurs) { Write-Log ('Bilan : lecture impossible, ' + $erreur) }
    return $d
}

# ---------- Contrôles (lignes affichées) ----------
function Get-BilLignesXbox {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $x = $Donnees.Xbox
    if (-not $x) { $x = @{} }
    $console = Test-BilConsole $Contexte
    $conf = 'non lue'
    if ($x.Configure -eq $true) { $conf = 'oui' } elseif ($x.Configure -eq $false) { $conf = 'non' }
    $suite = (" Mode configuré (registre, emplacement relevé par une source communautaire, à valider) : {0}.{1}" -f $conf, (Get-BilNoteCompte $Contexte))
    if ($x.Actif -eq $true) {
        return (New-BilLigne -Id 'XboxMode' -Nom 'Mode Xbox' -Etat 'Bon' -Detail ("Actif en ce moment (fonction Windows documentée ; lecture à valider sur la console)." + $suite) -Groupes @('Avant') -Ordre 10 -Action 'OngletXbm' -ActionLibelle 'Détails')
    }
    if ($x.Actif -eq $false) {
        if ($x.Configure -eq $true) {
            return (New-BilLigne -Id 'XboxMode' -Nom 'Mode Xbox' -Etat 'À voir' -Detail ("Configuré mais inactif en ce moment (bureau Windows). Pour retrouver ses optimisations (jusqu’à 2 Go de mémoire rendus aux jeux selon ASUS), redémarrez la console avant une longue session." + $suite) -Groupes @('Avant') -Ordre 10 -Action 'Redemarrer' -ActionLibelle 'Redémarrer')
        }
        $etat = 'Information'
        if ($console) { $etat = 'À voir' }
        return (New-BilLigne -Id 'XboxMode' -Nom 'Mode Xbox' -Etat $etat -Detail ("Inactif. Réglage : Paramètres > Jeux > Mode Xbox (application d’accueil, entrée en mode Xbox au démarrage)." + $suite) -Groupes @('Avant') -Ordre 10 -Action 'OngletXbm' -ActionLibelle 'Voir')
    }
    return (New-BilLigne -Id 'XboxMode' -Nom 'Mode Xbox' -Etat 'Information' -Detail ("État non lisible : la fonction Windows du mode Xbox est absente (Windows antérieur à 24H2 ou appareil sans mode Xbox)." + $suite) -Groupes @('Avant') -Ordre 10 -Action 'OngletXbm' -ActionLibelle 'Voir')
}

function Get-BilLignesBatterie {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $b = $Donnees.Batterie
    if (-not $b) { $b = @{} }
    $console = Test-BilConsole $Contexte
    $lignes = @()
    if ($b.Presente -eq $false) {
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat 'Information' -Detail 'Aucune batterie détectée : contrôle sans objet.' -Groupes @('Avant') -Ordre 20
        $lignes += New-BilLigne -Id 'LimiteCharge' -Nom 'Limite de charge à 80 %' -Etat 'Information' -Detail 'Aucune batterie détectée.' -Groupes @('Avant') -Ordre 21
        return $lignes
    }
    $niveau = 'niveau non lu'
    if ($null -ne $b.Pourcentage) { $niveau = ('{0} %' -f [int]$b.Pourcentage) }
    $flux = ''
    if ($b.Decharge -eq $true) {
        if ($b.DechargeW) { $flux = (', décharge de {0:N1} W' -f $b.DechargeW) } else { $flux = ', en décharge' }
    } elseif ($b.EnCharge -eq $true) {
        if ($b.ChargeW) { $flux = (', charge à {0:N1} W' -f $b.ChargeW) } else { $flux = ', en charge' }
    } elseif ($b.Secteur -eq $true) { $flux = ', ni en charge ni en décharge' }
    # Secteur et décharge
    if (($b.Secteur -eq $true) -and ($b.Decharge -eq $true)) {
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat 'À corriger' -Detail ("Sur secteur, mais la batterie se décharge ({0}{1}) : le chargeur ou la station ne fournit pas assez. Utilisez le chargeur 65 W d’origine ou une alimentation USB-PD d’au moins 65 W (conseil ASUS). Relevé instantané : refaites le bilan pendant une partie pour confirmer." -f $niveau, $flux) -Groupes @('Avant') -Ordre 20 -Action 'OngletBatVei' -ActionLibelle 'Voir'
    } elseif ($b.Secteur -eq $true) {
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat 'Bon' -Detail ("Sur secteur ({0}{1})." -f $niveau, $flux) -Groupes @('Avant') -Ordre 20
    } elseif ($b.Secteur -eq $false) {
        $etat = 'Information'
        $texte = ("Sur batterie ({0}{1})." -f $niveau, $flux)
        if ($console) { $etat = 'À voir'; $texte += " Le palier de 35 W du mode Turbo n’existe que sur secteur ; branchez la console pour une longue session." }
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat $etat -Detail $texte -Groupes @('Avant') -Ordre 20
    } else {
        $lignes += New-BilLigne -Id 'Alimentation' -Nom 'Secteur et batterie' -Etat 'Information' -Detail ("État du secteur non lu ({0})." -f $niveau) -Groupes @('Avant') -Ordre 20
    }
    # Limite de charge : déduction sur un relevé instantané (aucune lecture directe du réglage ASUS)
    $pct = $b.Pourcentage
    $etat = 'Information'
    $action = 'OngletBatVei'
    if (($null -eq $pct) -or ($null -eq $b.Secteur)) {
        $texte = 'Niveau ou secteur non lu : conclusion impossible.'
    } elseif ($b.Secteur -eq $false) {
        $texte = 'Sur batterie : conclusion impossible. Refaites le bilan sur secteur.'
    } elseif (($b.EnCharge -ne $true) -and ($pct -ge $p.LimiteChargeBas) -and ($pct -le $p.LimiteChargeHaut)) {
        $etat = 'Bon'
        $texte = ("Limite probablement active (déduction : sur secteur, {0} %, pas de charge en cours)." -f $pct)
    } elseif ($pct -ge $p.ChargePleine) {
        $etat = 'À voir'
        $texte = ("Batterie à {0} % sur secteur : la limite à 80 % (Battery Care Mode) semble inactive, sauf charge complète ponctuelle demandée (24 h). Pour un usage presque toujours branché, ASUS conseille cette limite." -f $pct)
    } elseif (($b.EnCharge -eq $true) -and ($pct -gt $p.LimiteChargeHaut)) {
        $etat = 'À voir'
        $texte = ("En charge au-delà de 80 % ({0} %) : la limite semble inactive." -f $pct)
    } else {
        $texte = ("Sur secteur, {0} %{1} : conclusion impossible pour l’instant (la limite se reconnaît à une batterie stable vers 80 %, sans charge)." -f $pct, $flux)
    }
    if (-not $console) { $etat = 'Information'; $texte += ' Réglage propre aux consoles ROG Ally (Armoury Crate SE).' }
    $lignes += New-BilLigne -Id 'LimiteCharge' -Nom 'Limite de charge à 80 %' -Etat $etat -Detail $texte -Groupes @('Avant') -Ordre 21 -Action $action -ActionLibelle 'Voir'
    return $lignes
}

function Get-BilLignesVersions {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $v = $Donnees.Versions
    if (-not $v) { $v = @{} }
    $console = Test-BilConsole $Contexte
    $reference = (" Référence au {0} : une version plus récente peut exister." -f $p.DateReferences)
    $groupes = @('Avant', 'SysVersions')
    $lignes = @()
    # Windows
    if ($null -ne $v.Build) {
        $nom = ('{0} {1}, build {2}' -f $v.Systeme, $v.VersionAffichee, $v.BuildComplet).Trim()
        if ([int]$v.Build -ge $p.BuildMinimum) {
            $lignes += New-BilLigne -Id 'VerWindows' -Nom 'Windows' -Etat 'Bon' -Detail ($nom + ' : au moins 24H2, minimum demandé par le mode Xbox et les shaders précompilés.' + $reference) -Groupes $groupes -Ordre 30 -Action 'WindowsUpdate' -ActionLibelle 'Windows Update'
        } else {
            $lignes += New-BilLigne -Id 'VerWindows' -Nom 'Windows' -Etat 'À corriger' -Detail ($nom + ' : antérieur à 24H2. Le mode Xbox et les shaders précompilés demandent Windows 11 24H2 au moins : passez par Windows Update.') -Groupes $groupes -Ordre 30 -Action 'WindowsUpdate' -ActionLibelle 'Windows Update'
        }
    } else {
        $lignes += New-BilLigne -Id 'VerWindows' -Nom 'Windows' -Etat 'Information' -Detail 'Version de Windows non lue.' -Groupes $groupes -Ordre 30
    }
    # Armoury Crate SE (version du paquet Windows : correspondance avec le numéro affiché par ASUS à valider)
    $notePaquet = ' Version lue : celle du paquet Windows (correspondance avec le numéro affiché par ASUS à valider).'
    if ($v.Acse) {
        $verA = $null
        try { $verA = [version]$v.Acse.Version } catch { }
        if ($verA -and ($verA -lt [version]$p.AcseMinimum)) {
            $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'À corriger' -Detail (("Version {0} : antérieure à 2.2.6.0, qui corrige des réglages SPL du mode Manuel mal appliqués (source secondaire). Mise à jour : Armoury Crate SE > Centre de mise à jour." -f $v.Acse.Version) + $notePaquet) -Groupes $groupes -Ordre 31
        } elseif ($verA) {
            $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'Bon' -Detail (("Version {0} : au moins 2.2.6.0 (correctif des réglages SPL du mode Manuel). Référence : {1}." -f $v.Acse.Version, $p.AcseReference) + $notePaquet + $reference) -Groupes $groupes -Ordre 31
        } else {
            $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'Information' -Detail ("Version « {0} » : format non reconnu." -f $v.Acse.Version) -Groupes $groupes -Ordre 31
        }
    } elseif ($console) {
        $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'À voir' -Detail 'Non trouvé parmi les applications installées (nom de paquet à valider sur la console). Il pilote la puissance, la ventilation et les mises à jour de la console.' -Groupes $groupes -Ordre 31
    } else {
        $lignes += New-BilLigne -Id 'VerAcse' -Nom 'Armoury Crate SE' -Etat 'Information' -Detail 'Non trouvé (sans objet hors console ROG).' -Groupes $groupes -Ordre 31
    }
    # BIOS
    if ($v.Bios) {
        if (-not $console) {
            $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'Information' -Detail ("Version {0} (références de la ROG Xbox Ally X sans objet sur cet appareil)." -f $v.Bios) -Groupes $groupes -Ordre 32
        } elseif ($null -ne $v.BiosNumero) {
            if ([int]$v.BiosNumero -lt $p.BiosMinimum) {
                $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'À voir' -Detail ("Version {0} : antérieure au BIOS 317 (30/04/2026), qui améliore le réglage des cœurs P et E (source secondaire) ; prérequis avant d’essayer de désactiver des cœurs. Mise à jour : Armoury Crate SE > Centre de mise à jour, chargeur branché, sans éteindre la console." -f $v.Bios) -Groupes $groupes -Ordre 32
            } else {
                $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'Bon' -Detail (("Version {0} : au moins 317. Référence : {1}." -f $v.Bios, $p.BiosReference) + $reference) -Groupes $groupes -Ordre 32
            }
        } else {
            $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'Information' -Detail ("Version « {0} » : numéro non reconnu (forme à valider sur la console)." -f $v.Bios) -Groupes $groupes -Ordre 32
        }
    } else {
        $lignes += New-BilLigne -Id 'VerBios' -Nom 'BIOS' -Etat 'Information' -Detail 'Version du BIOS non lue.' -Groupes $groupes -Ordre 32
    }
    # Pilote graphique
    $carte = Get-EcrCartePrincipale -Cartes @($Donnees.Cartes)
    if ($carte) {
        $date = ''
        if ($carte.Date) { $date = (', daté du {0:dd/MM/yyyy}' -f $carte.Date) }
        $radeon = ''
        if ($v.Radeon) { $radeon = (' ; version AMD Software lue dans le registre : {0} (emplacement à valider)' -f $v.Radeon) }
        $texte = ('{0} : version {1}{2}{3}.' -f $carte.Nom, $carte.Version, $date, $radeon)
        if ($console -and $carte.Amd -and $carte.Date -and ($carte.Date -lt $p.PiloteDateReference)) {
            $lignes += New-BilLigne -Id 'VerPilote' -Nom 'Pilote graphique' -Etat 'À voir' -Detail ($texte + ' Antérieur à la référence (pilote officiel daté du 10/10/2026, source secondaire) : vérifiez Armoury Crate SE > Centre de mise à jour.' + $reference) -Groupes $groupes -Ordre 33
        } elseif ($console -and $carte.Amd) {
            $lignes += New-BilLigne -Id 'VerPilote' -Nom 'Pilote graphique' -Etat 'Information' -Detail ($texte + " Référence : pilote officiel daté du 10/10/2026 (source secondaire) ; pilote d’aperçu avec FSR 4.1 proposé depuis le 23/10/2026 (Centre de mise à jour, mises à jour en aperçu)." + $reference) -Groupes $groupes -Ordre 33
        } else {
            $lignes += New-BilLigne -Id 'VerPilote' -Nom 'Pilote graphique' -Etat 'Information' -Detail $texte -Groupes $groupes -Ordre 33
        }
    } else {
        $lignes += New-BilLigne -Id 'VerPilote' -Nom 'Pilote graphique' -Etat 'Information' -Detail 'Pilote graphique non lu.' -Groupes $groupes -Ordre 33
    }
    # Application Xbox et Game Bar (onglet Système seulement)
    $applis = @(
        @{ Id = 'VerXbox'; Nom = 'Application Xbox'; Valeur = $v.Xbox; Ordre = 34 },
        @{ Id = 'VerGameBar'; Nom = 'Game Bar'; Valeur = $v.GameBar; Ordre = 35 }
    )
    foreach ($a in $applis) {
        if ($a.Valeur) {
            $lignes += New-BilLigne -Id $a.Id -Nom $a.Nom -Etat 'Information' -Detail ('Version {0} (Microsoft Store ; aucun numéro de référence publié). Mises à jour : Microsoft Store, Bibliothèque.' -f $a.Valeur.Version) -Groupes @('SysVersions') -Ordre $a.Ordre -Action 'StoreMaj' -ActionLibelle 'Microsoft Store'
        } else {
            $etat = 'Information'
            if ($console) { $etat = 'À voir' }
            $lignes += New-BilLigne -Id $a.Id -Nom $a.Nom -Etat $etat -Detail "Non trouvée parmi les applications installées. Le mode Xbox, le Game Pass et le Command Center d’Armoury Crate (widget de la Game Bar) en dépendent." -Groupes @('SysVersions') -Ordre $a.Ordre -Action 'StoreMaj' -ActionLibelle 'Microsoft Store'
        }
    }
    return $lignes
}

function Get-BilLignesDisques {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $disques = @($Donnees.Disques | Where-Object { $null -ne $_ })
    $lignes = @()
    $sys = @($disques | Where-Object { $_.Systeme }) | Select-Object -First 1
    if ($sys -and ($sys.Taille -gt 0)) {
        $libreGo = $sys.Libre / 1GB
        $texte = ('{0} : {1} libres sur {2} ({3:N0} %).' -f $sys.Lettre, (Format-Taille $sys.Libre), (Format-Taille $sys.Taille), (100 * $sys.Libre / $sys.Taille))
        if ($libreGo -lt $p.DisqueSystemeCritiqueGo) {
            $lignes += New-BilLigne -Id 'DisqueSysteme' -Nom 'Disque système' -Etat 'À corriger' -Detail ($texte + " Trop peu de place pour les mises à jour de Windows et des jeux : libérez de l’espace (onglet Nettoyage, Paramètres > Stockage).") -Groupes @('Avant') -Ordre 40 -Action 'ParamStockage' -ActionLibelle 'Stockage'
        } elseif ($libreGo -lt $p.DisqueSystemeAvertGo) {
            $lignes += New-BilLigne -Id 'DisqueSysteme' -Nom 'Disque système' -Etat 'À voir' -Detail ($texte + ' Espace à surveiller (seuil indicatif de 30 Go, sans source).') -Groupes @('Avant') -Ordre 40 -Action 'ParamStockage' -ActionLibelle 'Stockage'
        } else {
            $lignes += New-BilLigne -Id 'DisqueSysteme' -Nom 'Disque système' -Etat 'Bon' -Detail $texte -Groupes @('Avant') -Ordre 40
        }
    } else {
        $lignes += New-BilLigne -Id 'DisqueSysteme' -Nom 'Disque système' -Etat 'Information' -Detail 'Espace libre non lu.' -Groupes @('Avant') -Ordre 40
    }
    $n = 0
    foreach ($e in @($disques | Where-Object { (-not $_.Systeme) -and ($_.Taille -gt 0) })) {
        $n++
        if ($n -gt 6) { break }
        $type = 'disque'
        if ($e.Carte) { $type = 'carte ou lecteur amovible' } elseif (($e.Bus -eq 'USB') -or ($e.Bus -eq '7')) { $type = 'disque USB' }
        $texte = ('{0} ({1}, {2}) : {3} libres sur {4}.' -f $e.Lettre, $type, $e.Fs, (Format-Taille $e.Libre), (Format-Taille $e.Taille))
        if (($e.Libre / 1GB) -lt $p.AutreDisqueAvertGo) {
            $lignes += New-BilLigne -Id ('Disque' + $e.Lettre) -Nom ('Lecteur ' + $e.Lettre) -Etat 'À voir' -Detail ($texte + ' Peu de place pour installer ou mettre à jour des jeux.') -Groupes @('Avant') -Ordre (40 + $n) -Action 'ParamStockage' -ActionLibelle 'Stockage'
        } else {
            $lignes += New-BilLigne -Id ('Disque' + $e.Lettre) -Nom ('Lecteur ' + $e.Lettre) -Etat 'Bon' -Detail $texte -Groupes @('Avant') -Ordre (40 + $n)
        }
    }
    # Carte microSD : NTFS exigé par ASUS pour y installer des jeux (13/10/2026)
    $cartes = @($disques | Where-Object { $_.Carte -and ($_.Taille -gt 0) })
    if ($cartes.Count -eq 0) {
        $lignes += New-BilLigne -Id 'CarteNtfs' -Nom 'Carte microSD' -Etat 'Information' -Detail 'Aucune carte microSD ni lecteur amovible détecté.' -Groupes @('Avant') -Ordre 48
    } else {
        foreach ($c in $cartes) {
            if ($c.Fs -eq 'NTFS') {
                $lignes += New-BilLigne -Id ('Carte' + $c.Lettre) -Nom ('Carte ' + $c.Lettre) -Etat 'Bon' -Detail 'Système de fichiers NTFS : format exigé par ASUS pour installer des jeux sur carte microSD.' -Groupes @('Avant') -Ordre 48
            } else {
                $lignes += New-BilLigne -Id ('Carte' + $c.Lettre) -Nom ('Carte ' + $c.Lettre) -Etat 'À voir' -Detail ("Système de fichiers {0} : ASUS exige NTFS pour y installer des jeux. Le formatage efface toute la carte : sauvegardez son contenu avant." -f $c.Fs) -Groupes @('Avant') -Ordre 48 -Action 'ParamDisques' -ActionLibelle 'Disques et volumes'
            }
        }
    }
    return $lignes
}

function Get-BilLignesMemoire {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $m = $Donnees.Memoire
    if (-not $m) { $m = @{} }
    $lignes = @()
    # Fichier d'échange (Microsoft, 12/02/2026 : géré par le système = réglage d'usine ; ne jamais le désactiver)
    $fichiers = @($m.Fichiers | Where-Object { $null -ne $_ })
    $reglages = @($m.Reglages | Where-Object { $null -ne $_ })
    $detailFichiers = ''
    if ($fichiers.Count -gt 0) {
        $detailFichiers = ' Fichiers : ' + (@($fichiers | ForEach-Object { "{0} ({1} alloués, pic d’utilisation {2})" -f $_.Nom, (Format-Taille ($_.AlloueMo * 1MB)), (Format-Taille ($_.PicMo * 1MB)) }) -join ' ; ') + '.'
    }
    $groupes = @('Avant', 'SysMemoire')
    if ($m.FichierAuto -eq $true) {
        $lignes += New-BilLigne -Id 'FichierEchange' -Nom "Fichier d’échange" -Etat 'Bon' -Detail ("Géré par le système (réglage d’usine)." + $detailFichiers) -Groupes $groupes -Ordre 50
    } elseif ($m.FichierAuto -eq $false) {
        $desactive = (($fichiers.Count -eq 0) -and ($reglages.Count -eq 0))
        $petits = @($reglages | Where-Object { ($_.MaximumMo -gt 0) -and $m.TotalMo -and ($_.MaximumMo -lt $m.TotalMo) })
        if ($desactive) {
            $etat = 'À corriger'
            $texte = 'Désactivé : si la charge de validation atteint sa limite, le système et les programmes peuvent se figer ou planter (Microsoft).'
        } elseif ($petits.Count -gt 0) {
            $etat = 'À corriger'
            $texte = ('Taille fixée sous la mémoire visible par Windows ({0}) : risque de blocage ou de plantage quand la mémoire manque.' -f (Format-Taille ($m.TotalMo * 1MB))) + $detailFichiers
        } else {
            $etat = 'À voir'
            $texte = 'Réglé à la main (gestion automatique désactivée).' + $detailFichiers
        }
        $lignes += New-BilLigne -Id 'FichierEchange' -Nom "Fichier d’échange" -Etat $etat -Detail $texte -Groupes $groupes -Ordre 50 -Action 'OngletSys' -ActionLibelle 'Voir' -ActionSysteme 'SysFichierEchange' -ActionSystemeLibelle 'Rétablir la gestion automatique'
    } else {
        $lignes += New-BilLigne -Id 'FichierEchange' -Nom "Fichier d’échange" -Etat 'Information' -Detail 'Configuration non lue.' -Groupes $groupes -Ordre 50
    }
    # Charge de validation
    if (($m.LimiteMo -gt 0) -and ($null -ne $m.EngageeMo)) {
        $pctV = 100 * $m.EngageeMo / $m.LimiteMo
        $texte = ("Mémoire engagée : {0} sur une limite de {1} ({2:N0} %). La limite est la somme de la mémoire physique et des fichiers d’échange (Microsoft)." -f (Format-Taille ($m.EngageeMo * 1MB)), (Format-Taille ($m.LimiteMo * 1MB)), $pctV)
        if ($pctV -ge $p.ChargeValidationAlerte) {
            $lignes += New-BilLigne -Id 'ChargeValidation' -Nom 'Charge de validation' -Etat 'À voir' -Detail ($texte + " Au-delà de 90 %, fermez des programmes ; ne désactivez jamais le fichier d’échange.") -Groupes @('SysMemoire') -Ordre 51
        } else {
            $lignes += New-BilLigne -Id 'ChargeValidation' -Nom 'Charge de validation' -Etat 'Bon' -Detail $texte -Groupes @('SysMemoire') -Ordre 51
        }
    } else {
        $lignes += New-BilLigne -Id 'ChargeValidation' -Nom 'Charge de validation' -Etat 'Information' -Detail 'Non lue.' -Groupes @('SysMemoire') -Ordre 51
    }
    # Compression mémoire
    if ($m.Compression -eq $true) {
        $ligneC = New-BilLigne -Id 'Compression' -Nom 'Compression mémoire' -Etat 'Bon' -Detail ('Active (réglage par défaut). Source : {0}.' -f $m.CompressionSource) -Groupes @('SysMemoire') -Ordre 52
    } elseif ($m.Compression -eq $false) {
        $ligneC = New-BilLigne -Id 'Compression' -Nom 'Compression mémoire' -Etat 'À corriger' -Detail ("Désactivée, probablement par un autre optimiseur. Aucune documentation Microsoft consultée ne conseille de la désactiver pour le jeu ; elle retarde le recours au fichier d’échange quand la mémoire manque (déduction). Source : {0}." -f $m.CompressionSource) -Groupes @('SysMemoire') -Ordre 52 -ActionSysteme 'SysCompression' -ActionSystemeLibelle 'Réactiver'
    } else {
        $ligneC = New-BilLigne -Id 'Compression' -Nom 'Compression mémoire' -Etat 'Information' -Detail 'État non lu.' -Groupes @('SysMemoire') -Ordre 52
    }
    $lignes += $ligneC
    # SysMain
    if ($m.SysMainExiste -eq $false) {
        $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'Information' -Detail 'Service introuvable.' -Groupes @('SysMemoire') -Ordre 53
    } elseif ($null -eq $m.SysMainStart) {
        $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'Information' -Detail 'État non lu.' -Groupes @('SysMemoire') -Ordre 53
    } else {
        $marche = 'arrêté'
        if ($m.SysMainEnCours) { $marche = 'en cours' }
        $texte = ('Service {0}, démarrage {1}.' -f $marche, (Get-SysTexteDemarrage $m.SysMainStart $m.SysMainDelayed))
        if (([int]$m.SysMainStart -eq 2) -and $m.SysMainEnCours) {
            $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'Bon' -Detail ($texte + ' Réglage par défaut.') -Groupes @('SysMemoire') -Ordre 53
        } elseif ([int]$m.SysMainStart -eq 4) {
            $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'À corriger' -Detail ($texte + " Microsoft déconseille de le désactiver ; trace probable d’un autre optimiseur.") -Groupes @('SysMemoire') -Ordre 53 -ActionSysteme 'SysSysMain' -ActionSystemeLibelle 'Rétablir'
        } else {
            $ligneS = New-BilLigne -Id 'SysMain' -Nom 'Service SysMain' -Etat 'À voir' -Detail ($texte + ' Par défaut, SysMain démarre automatiquement.') -Groupes @('SysMemoire') -Ordre 53 -ActionSysteme 'SysSysMain' -ActionSystemeLibelle 'Rétablir'
        }
    }
    $lignes += $ligneS
    # Ligne combinée pour « Avant de jouer »
    $pire = $ligneC.Etat
    if ((Get-BilRangEtat $ligneS.Etat) -gt (Get-BilRangEtat $pire)) { $pire = $ligneS.Etat }
    $etatC = 'non lue'
    if ($m.Compression -eq $true) { $etatC = 'active' } elseif ($m.Compression -eq $false) { $etatC = 'désactivée' }
    $action = ''
    if (($pire -eq 'À voir') -or ($pire -eq 'À corriger')) { $action = 'OngletSys' }
    $lignes += New-BilLigne -Id 'CompressionSysMain' -Nom 'Compression mémoire et SysMain' -Etat $pire -Detail ('Compression mémoire : {0}. SysMain : {1}' -f $etatC, $ligneS.Detail) -Groupes @('Avant') -Ordre 51 -Action $action -ActionLibelle 'Voir'
    return $lignes
}

function Get-BilLignesReglages {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $r = $Donnees.Reglages
    if (-not $r) { $r = @{} }
    $console = Test-BilConsole $Contexte
    $note = Get-BilNoteCompte $Contexte
    $lignes = @()
    # Mode Jeu : HKCU\Software\Microsoft\GameBar, AutoGameModeEnabled (emplacement communautaire)
    if ($r.ModeJeu -eq 0) {
        $lignes += New-BilLigne -Id 'ModeJeu' -Nom 'Mode Jeu' -Etat 'À voir' -Detail ("Désactivé (valeur de registre AutoGameModeEnabled = 0, à valider). Windows l’active par défaut ; aucun test chiffré récent sur cette console n’a été trouvé." + $note) -Groupes @('Avant', 'SysReglages') -Ordre 60 -Action 'ParamModeJeu' -ActionLibelle 'Paramètres'
    } elseif ($null -ne $r.ModeJeu) {
        $lignes += New-BilLigne -Id 'ModeJeu' -Nom 'Mode Jeu' -Etat 'Bon' -Detail ('Activé (valeur de registre, à valider).' + $note) -Groupes @('Avant', 'SysReglages') -Ordre 60 -Action 'ParamModeJeu' -ActionLibelle 'Paramètres'
    } else {
        $lignes += New-BilLigne -Id 'ModeJeu' -Nom 'Mode Jeu' -Etat 'Information' -Detail ("Valeur absente : Windows l’active par défaut (à valider). Vérification : Paramètres > Jeux > Mode Jeu." + $note) -Groupes @('Avant', 'SysReglages') -Ordre 60 -Action 'ParamModeJeu' -ActionLibelle 'Paramètres'
    }
    # Planification GPU à accélération matérielle : HwSchMode (2 = activée, 1 = désactivée)
    $recommande = ' Windows Central la recommande sur cette console (source secondaire, sans mesure).'
    if ($r.Hags -eq 2) {
        $lignes += New-BilLigne -Id 'Hags' -Nom 'Planification GPU à accélération matérielle' -Etat 'Bon' -Detail ('Activée (HwSchMode = 2, à valider).' + $recommande) -Groupes @('SysReglages') -Ordre 61 -Action 'ParamGraphiques' -ActionLibelle 'Paramètres'
    } elseif ($r.Hags -eq 1) {
        $lignes += New-BilLigne -Id 'Hags' -Nom 'Planification GPU à accélération matérielle' -Etat 'À voir' -Detail ('Désactivée (HwSchMode = 1, à valider).' + $recommande) -Groupes @('SysReglages') -Ordre 61 -Action 'ParamGraphiques' -ActionLibelle 'Paramètres'
    } else {
        $lignes += New-BilLigne -Id 'Hags' -Nom 'Planification GPU à accélération matérielle' -Etat 'Information' -Detail 'Valeur absente ou non reconnue : réglage par défaut du pilote, non lu.' -Groupes @('SysReglages') -Ordre 61 -Action 'ParamGraphiques' -ActionLibelle 'Paramètres'
    }
    # Optimisations pour les jeux en fenêtre et fréquence variable : DirectXUserGlobalSettings (HKCU)
    $elements = @(
        @{ Id = 'FenetreOptim'; Nom = 'Optimisations pour les jeux en fenêtre'; Valeur = $r.FenetreOptim; Cle = 'SwapEffectUpgradeEnable'; Ordre = 62 },
        @{ Id = 'Vrr'; Nom = "Fréquence d’actualisation variable"; Valeur = $r.Vrr; Cle = 'VRROptimizeEnable'; Ordre = 63 }
    )
    foreach ($e in $elements) {
        if ($e.Valeur -eq 1) {
            $lignes += New-BilLigne -Id $e.Id -Nom $e.Nom -Etat 'Bon' -Detail (('Activée ({0}=1, à valider).' -f $e.Cle) + $recommande + $note) -Groupes @('SysReglages') -Ordre $e.Ordre -Action 'ParamGraphiques' -ActionLibelle 'Paramètres'
        } elseif ($e.Valeur -eq 0) {
            $lignes += New-BilLigne -Id $e.Id -Nom $e.Nom -Etat 'À voir' -Detail (('Désactivée ({0}=0, à valider).' -f $e.Cle) + $recommande + $note) -Groupes @('SysReglages') -Ordre $e.Ordre -Action 'ParamGraphiques' -ActionLibelle 'Paramètres'
        } else {
            $lignes += New-BilLigne -Id $e.Id -Nom $e.Nom -Etat 'Information' -Detail ('Valeur absente : réglage par défaut de Windows, non lu. Vérification : Paramètres > Système > Affichage > Graphiques.' + $note) -Groupes @('SysReglages') -Ordre $e.Ordre -Action 'ParamGraphiques' -ActionLibelle 'Paramètres'
        }
    }
    # Fréquence de l'écran (Win32_VideoController.CurrentRefreshRate, à valider)
    $carte = Get-EcrCartePrincipale -Cartes @($Donnees.Cartes)
    if ($carte -and $carte.Frequence) {
        $definition = ''
        if ($carte.Largeur -and $carte.Hauteur) { $definition = (' en {0} x {1}' -f $carte.Largeur, $carte.Hauteur) }
        $texte = ('{0} Hz{1}.' -f $carte.Frequence, $definition)
        if (-not $console) {
            $lignes += New-BilLigne -Id 'Frequence' -Nom "Fréquence de l’écran" -Etat 'Information' -Detail $texte -Groupes @('Avant', 'SysReglages') -Ordre 64 -Action 'ParamAffichage' -ActionLibelle 'Paramètres'
        } elseif ([int]$carte.Frequence -ge ($p.FrequenceAttendue - 1)) {
            $lignes += New-BilLigne -Id 'Frequence' -Nom "Fréquence de l’écran" -Etat 'Bon' -Detail ($texte + " Attendu sur l’écran intégré : 120 Hz avec FreeSync (les plafonds de 30 et 40 images par seconde divisent 120).") -Groupes @('Avant', 'SysReglages') -Ordre 64 -Action 'ParamAffichage' -ActionLibelle 'Paramètres'
        } else {
            $lignes += New-BilLigne -Id 'Frequence' -Nom "Fréquence de l’écran" -Etat 'À voir' -Detail ($texte + " L’écran intégré accepte 120 Hz : réglez-le dans Paramètres > Affichage > Affichage avancé. Sur un téléviseur, la fréquence dépend de l’écran externe.") -Groupes @('Avant', 'SysReglages') -Ordre 64 -Action 'ParamAffichage' -ActionLibelle 'Paramètres'
        }
    } else {
        $lignes += New-BilLigne -Id 'Frequence' -Nom "Fréquence de l’écran" -Etat 'Information' -Detail 'Fréquence non lue.' -Groupes @('Avant', 'SysReglages') -Ordre 64 -Action 'ParamAffichage' -ActionLibelle 'Paramètres'
    }
    return $lignes
}

function Get-BilLignesDivers {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    $p = Get-BilParametres
    $v = $Donnees.Versions
    if (-not $v) { $v = @{} }
    $lignes = @()
    # Shaders précompilés (Microsoft, blog DirectX du 21/10/2026)
    $conditions = " Conditions (Microsoft, 21/10/2026) : Windows 11 24H2 et pilote AMD 26.6.1 ou plus ; jeux du Microsoft Store et de l’application Xbox seulement (Steam et Epic annoncés plus tard) ; installez l’application Xbox avant de télécharger le jeu."
    $carte = @($Donnees.Cartes | Where-Object { $_ -and $_.Amd }) | Select-Object -First 1
    $versionAmd = $null
    if ($v.Radeon) { try { $versionAmd = [version](([string]$v.Radeon) -replace '[^0-9.].*$', '') } catch { } }
    if ($null -eq $v.Build) {
        $etat = 'Information'; $texte = 'Version de Windows non lue.'
    } elseif ([int]$v.Build -lt $p.BuildMinimum) {
        $etat = 'À corriger'; $texte = 'Windows antérieur à 24H2 : condition non remplie.'
    } elseif (-not $carte) {
        $etat = 'Information'; $texte = 'Windows : condition remplie. Aucun circuit graphique AMD détecté.'
    } elseif ($versionAmd) {
        if ($versionAmd -ge [version]$p.PiloteShadersMinimum) {
            $etat = 'Bon'; $texte = ('Conditions remplies : Windows 24H2 ou plus, version AMD Software {0} (lue dans le registre, emplacement à valider).' -f $v.Radeon)
        } else {
            $etat = 'À voir'; $texte = ('Version AMD Software {0}, antérieure à 26.6.1 (lue dans le registre, à valider) : mettez à jour le pilote par Armoury Crate SE > Centre de mise à jour.' -f $v.Radeon)
        }
    } elseif ($carte.Date -and ($carte.Date -lt $p.PiloteShadersDateMin)) {
        $etat = 'À voir'; $texte = ('Pilote daté du {0:dd/MM/yyyy} : probablement antérieur à 26.6.1 (déduction sur la numérotation AMD année.mois). Comparez dans Armoury Crate SE > Centre de mise à jour.' -f $carte.Date)
    } else {
        $etat = 'Information'; $texte = ("Windows : condition remplie. Pilote {0} : sa correspondance avec le numéro AMD 26.6.1 n’est pas documentée ; vérifiez dans Armoury Crate SE > Centre de mise à jour." -f $carte.Version)
    }
    $lignes += New-BilLigne -Id 'Shaders' -Nom 'Shaders précompilés' -Etat $etat -Detail ($texte + $conditions) -Groupes @('Avant') -Ordre 70
    # Intégrité de la mémoire : information neutre (son réglage dépend des jeux et de leurs anti-triches)
    $h = $Donnees.Hvci
    if (-not $h) { $h = @{} }
    $conf = 'non configurée'
    if ($h.Config -eq $true) { $conf = 'activée' } elseif ($h.Config -eq $false) { $conf = 'désactivée' }
    $active = 'non lu'
    if ($h.Active -eq $true) { $active = 'oui' } elseif ($h.Active -eq $false) { $active = 'non' }
    $lignes += New-BilLigne -Id 'Hvci' -Nom 'Intégrité de la mémoire' -Etat 'Information' -Detail ("Configuration : {0} ; active en ce moment : {1}. Information neutre : le bon réglage dépend de vos jeux (Riot Vanguard peut l’exiger) ; voir la carte « Sécurité contre performances » de l’onglet Console." -f $conf, $active) -Groupes @('Avant') -Ordre 80 -Action 'OngletConsole' -ActionLibelle 'Onglet Console'
    return $lignes
}

# Liste complète des contrôles (tables de hachage) ; chaque ligne porte ses groupes d'affichage
function Get-BilControles {
    param([hashtable]$Donnees, [hashtable]$Contexte)
    if (-not $Contexte) { $Contexte = @{} }
    if (-not $Donnees) { $Donnees = @{} }
    $lignes = @()
    foreach ($bloc in @('Xbox', 'Batterie', 'Versions', 'Disques', 'Memoire', 'Reglages', 'Divers')) {
        try {
            switch ($bloc) {
                'Xbox'     { $lignes += @(Get-BilLignesXbox -Donnees $Donnees -Contexte $Contexte) }
                'Batterie' { $lignes += @(Get-BilLignesBatterie -Donnees $Donnees -Contexte $Contexte) }
                'Versions' { $lignes += @(Get-BilLignesVersions -Donnees $Donnees -Contexte $Contexte) }
                'Disques'  { $lignes += @(Get-BilLignesDisques -Donnees $Donnees -Contexte $Contexte) }
                'Memoire'  { $lignes += @(Get-BilLignesMemoire -Donnees $Donnees -Contexte $Contexte) }
                'Reglages' { $lignes += @(Get-BilLignesReglages -Donnees $Donnees -Contexte $Contexte) }
                'Divers'   { $lignes += @(Get-BilLignesDivers -Donnees $Donnees -Contexte $Contexte) }
            }
        } catch {
            $lignes += New-BilLigne -Id ('Erreur' + $bloc) -Nom ('Contrôles : ' + $bloc) -Etat 'Information' -Detail ('Contrôle impossible : ' + $_.Exception.Message) -Groupes @('Avant') -Ordre 99
        }
    }
    return $lignes
}

# Mises à jour Steam en attente, d'après $script:JeuxDetectes (module Jeux) ; appelé dans l'interface
function Get-BilControleSteam {
    param([object[]]$Jeux)
    $jeux = @($Jeux | Where-Object { $null -ne $_ })
    $nom = 'Mises à jour Steam en attente'
    if ($jeux.Count -eq 0) {
        return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'Information' -Detail 'Détection des jeux pas encore faite, ou aucun jeu trouvé (onglet Jeux).' -Groupes @('Avant') -Ordre 49 -Action 'OngletJeux' -ActionLibelle 'Onglet Jeux')
    }
    $steam = @($jeux | Where-Object { [string](Get-BilChamp $_ 'Plateforme') -match '(?i)Steam' })
    if ($steam.Count -eq 0) {
        return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'Information' -Detail 'Aucun jeu Steam détecté.' -Groupes @('Avant') -Ordre 49)
    }
    $connus = @($steam | Where-Object { $null -ne (Get-BilChamp $_ 'MajEnAttente') })
    if ($connus.Count -eq 0) {
        return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'Information' -Detail 'La détection des jeux ne fournit pas cette information.' -Groupes @('Avant') -Ordre 49 -Action 'OngletJeux' -ActionLibelle 'Onglet Jeux')
    }
    $attente = @($connus | Where-Object { Test-BilMajEnAttente (Get-BilChamp $_ 'MajEnAttente') })
    if ($attente.Count -gt 0) {
        $noms = (@($attente | Select-Object -First 5 | ForEach-Object { [string](Get-BilChamp $_ 'Nom') }) -join ', ')
        if ($attente.Count -gt 5) { $noms += ', ...' }
        return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'À voir' -Detail ('{0} jeu(x) Steam avec une mise à jour en attente : {1}. Un téléchargement en fond pénalise le jeu : laissez-le se terminer avant de jouer, ou mettez-le en pause dans Steam.' -f $attente.Count, $noms) -Groupes @('Avant') -Ordre 49 -Action 'OngletJeux' -ActionLibelle 'Onglet Jeux')
    }
    return (New-BilLigne -Id 'Steam' -Nom $nom -Etat 'Bon' -Detail ('Aucune mise à jour en attente parmi {0} jeu(x) Steam (lors de la dernière détection des jeux).' -f $connus.Count) -Groupes @('Avant') -Ordre 49)
}

# ---------- Réparation de Gaming Services (procédure officielle Microsoft, KB5004327) ----------
# Point de restauration d'abord ; si sa création échoue, rien n'est désinstallé.
function Invoke-SysReparationGamingServices {
    $r = @{ Point = $false; Paquets = 0; Cles = 0; Erreurs = 0 }
    Write-Log 'Réparation de Gaming Services : création du point de restauration...'
    $r.Point = [bool](New-PointRestauration)
    if (-not $r.Point) {
        Write-Log 'Réparation de Gaming Services annulée : point de restauration non créé. Rien n''a été désinstallé.'
        return $r
    }
    # Étape 1 : Get-AppxPackage *gamingservices* -allusers | Remove-AppxPackage -allusers
    $paquets = @()
    try { $paquets = @(Get-AppxPackage -Name '*gamingservices*' -AllUsers -ErrorAction Stop) } catch { $r.Erreurs++; Write-Log ('Gaming Services : liste des paquets illisible ({0}).' -f $_.Exception.Message) }
    if ($paquets.Count -eq 0) { Write-Log 'Gaming Services : aucun paquet installé trouvé.' }
    foreach ($pk in $paquets) {
        try {
            Remove-AppxPackage -Package $pk.PackageFullName -AllUsers -ErrorAction Stop
            $r.Paquets++
            Write-Log ('Gaming Services : paquet désinstallé ({0}).' -f $pk.PackageFullName)
        } catch { $r.Erreurs++; Write-Log ('Gaming Services : désinstallation impossible de {0} ({1}).' -f $pk.PackageFullName, $_.Exception.Message) }
    }
    # Étapes 2 et 3 : suppression des clés de service GamingServices et GamingServicesNet
    foreach ($nomService in @('GamingServices', 'GamingServicesNet')) {
        $chemin = 'HKLM:\System\CurrentControlSet\Services\' + $nomService
        if (Test-Path -LiteralPath $chemin) {
            try {
                Remove-Item -LiteralPath $chemin -Recurse -ErrorAction Stop
                $r.Cles++
                Write-Log ('Gaming Services : clé de service supprimée ({0}).' -f $nomService)
            } catch { $r.Erreurs++; Write-Log ('Gaming Services : clé {0} non supprimée ({1}).' -f $nomService, $_.Exception.Message) }
        } else {
            Write-Log ('Gaming Services : clé {0} absente.' -f $nomService)
        }
    }
    Write-Log 'Gaming Services : redémarrez la console, puis réinstallez Gaming Services depuis l''application Xbox (bannière « Installer ») ou le Microsoft Store.'
    return $r
}
# ===== module mesure : codecommun =====
# =====================================================================================================
# Module Mesure : code commun (interface et tâches de fond). Aucune écriture hors de C:\ProgramData\OptimiseurPC,
# sauf le fichier temporaire du test de débit (supprimé dans un bloc finally).
# =====================================================================================================
# ----- Noms de classes, de propriétés et de journaux NON VÉRIFIÉS : à valider sur la console (voir le relevé technique) -----
$MesClasseGpuMoteur     = 'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine'         # Name (pid_..._engtype_3D), UtilizationPercentage
$MesClasseGpuMemoire    = 'Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory'  # DedicatedUsage, SharedUsage (octets)
$MesClasseZoneThermique = 'Win32_PerfFormattedData_Counters_ThermalZoneInformation'          # Temperature (K), HighPrecisionTemperature (dixièmes de K), PercentPassiveLimit, ThrottleReasons
$MesClasseProcesseur    = 'Win32_PerfFormattedData_Counters_ProcessorInformation'            # PercentProcessorTime, PercentProcessorPerformance, ProcessorFrequency (MHz nominaux)
$MesClasseMemoire       = 'Win32_PerfFormattedData_PerfOS_Memory'                            # AvailableMBytes (déjà lue par la base)
$MesEspaceWmi           = 'root\wmi'
$MesClasseBatterie      = 'BatteryStatus'      # root\wmi : PowerOnline, Charging, Discharging, ChargeRate (mW), DischargeRate (mW), RemainingCapacity (mWh)
$MesClasseZoneAcpi      = 'MSAcpi_ThermalZoneTemperature'   # root\wmi : CurrentTemperature (dixièmes de kelvin)
$MesTempMinC = 1         # plage de vraisemblance d'une température : hors de [1 ; 110] °C, la valeur est rejetée
$MesTempMaxC = 110
$MesJournalAmdRelatif   = 'AppData\Local\AMD\CN'   # dossier par défaut du journal d'AMD Software (article AMD DH3-038)
$DiagJournalDemarrage   = 'Microsoft-Windows-Diagnostics-Performance/Operational'   # événement 100 : BootTime, MainPathBootTime, BootPostBootTime (ms)
$DiagIdDemarrage        = 100
# Identifiants ASUS relevés dans le code de G-Helper (AsusACPI.cs) ; validité sur RC73XA non vérifiée (essai n° 2)
$AsusCapteurs = @(
    @{ Id = 0x00120094; Nom = 'Température du processeur';                 Genre = 'Temperature'; Colonne = 'AsusTempCpu_C' },
    @{ Id = 0x00110013; Nom = 'Ventilateur 1 (processeur selon G-Helper)'; Genre = 'Ventilateur'; Colonne = 'AsusVentil1' },
    @{ Id = 0x00110014; Nom = 'Ventilateur 2 (graphique selon G-Helper)';  Genre = 'Ventilateur'; Colonne = 'AsusVentil2' },
    @{ Id = 0x001200A3; Nom = 'Limite de puissance soutenue (SPL)';        Genre = 'Puissance';   Colonne = '' },
    @{ Id = 0x001200A0; Nom = 'Limite de puissance lente (SPPT)';          Genre = 'Puissance';   Colonne = '' },
    @{ Id = 0x001200C1; Nom = 'Limite de puissance rapide (FPPT)';         Genre = 'Puissance';   Colonne = '' },
    @{ Id = 0x00120075; Nom = 'Mode de fonctionnement';                    Genre = 'Mode';        Colonne = '' }
)
# Valeurs du mode selon G-Helper (portables ASUS) : correspondance avec les modes d'Armoury Crate SE à valider
$AsusModes = @{ 0 = 'équilibré (Balanced selon G-Helper)'; 1 = 'Turbo (selon G-Helper)'; 2 = 'silencieux (Silent selon G-Helper)'; 3 = 'pleine vitesse (FullSpeed selon G-Helper)'; 4 = 'manuel (Manual selon G-Helper)' }
$AsusVentilMax = 120     # G-Helper rejette une valeur de ventilateur supérieure à 120 (unité probable : centaines de tr/min)
# Propriétés jamais recopiées dans le relevé (numéros de série, adresses physiques, nom du réseau)
$RelProprietesExclues = '(?i)serial|uniqueid|^IdentifyingNumber$|MacAddress|PermanentAddress|NetworkAddress|^B?SSID$|^PSComputerName$|^CimClass$|^CimInstanceProperties$|^CimSystemProperties$'

# ---------- Nombres (culture invariante pour les fichiers) ----------
# Lit un nombre écrit avec un point ou une virgule décimale (fichiers d'outils) ; NaN si aucun nombre
function ConvertTo-MesNombre {
    param([string]$Texte)
    if ([string]::IsNullOrWhiteSpace($Texte)) { return [double]::NaN }
    $m = [regex]::Match($Texte, '-?\d+(?:[.,]\d+)?(?:[eE][-+]?\d+)?')
    if (-not $m.Success) { return [double]::NaN }
    $d = [double]0
    if ([double]::TryParse($m.Value.Replace(',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    return [double]::NaN
}

# Valeur écrite dans un CSV : point décimal, champ vide si la valeur manque
function Format-MesInvariant {
    param($Valeur)
    if ($null -eq $Valeur) { return '' }
    if ($Valeur -is [string]) { return $Valeur }
    $d = [double]$Valeur
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return '' }
    return $d.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
}

# Valeur affichée à l'utilisateur (culture de Windows) ; « n.d. » si elle manque
function Format-MesAffichage {
    param($Valeur, [string]$Format = 'N1')
    if ($null -eq $Valeur) { return 'n.d.' }
    $d = [double]$Valeur
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return 'n.d.' }
    return $d.ToString($Format)
}

# Médiane, maximum, minimum, moyenne d'une série (NaN ignorés) ; $null si la série est vide
function Get-MesStatistiques {
    param($Valeurs)
    $l = New-Object 'System.Collections.Generic.List[double]'
    foreach ($v in $Valeurs) {
        if ($null -eq $v) { continue }
        $d = [double]$v
        if (-not [double]::IsNaN($d)) { $l.Add($d) }
    }
    if ($l.Count -eq 0) { return $null }
    $t = $l.ToArray()
    [Array]::Sort($t)
    $n = $t.Length
    $somme = [double]0
    foreach ($d in $t) { $somme += $d }
    $milieu = [int][math]::Floor($n / 2)
    $mediane = $t[$milieu]
    if (($n % 2) -eq 0) { $mediane = ($t[$milieu - 1] + $t[$milieu]) / 2 }
    return @{ N = $n; Mediane = $mediane; Max = $t[$n - 1]; Min = $t[0]; Moyenne = $somme / $n; Trie = $t }
}

# Centile par interpolation linéaire sur une série déjà triée ; $null si elle est vide
function Get-MesCentile {
    param([double[]]$Trie, [double]$Pourcentage)
    if (($null -eq $Trie) -or ($Trie.Length -eq 0)) { return $null }
    $pos = ($Pourcentage / 100) * ($Trie.Length - 1)
    $bas = [int][math]::Floor($pos)
    $haut = [int][math]::Ceiling($pos)
    if ($bas -eq $haut) { return $Trie[$bas] }
    return $Trie[$bas] + ($Trie[$haut] - $Trie[$bas]) * ($pos - $bas)
}

# Lit les lignes d'un fichier peut-être ouvert par un autre programme (journal AMD en cours d'écriture)
function Read-MesLignesFichier {
    param([string]$Chemin, [int]$Max = 400000)
    $lignes = New-Object 'System.Collections.Generic.List[string]'
    $flux = $null
    $lecteur = $null
    try {
        $flux = New-Object IO.FileStream($Chemin, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $lecteur = New-Object IO.StreamReader($flux, [Text.Encoding]::UTF8, $true)
        $l = $lecteur.ReadLine()
        while (($null -ne $l) -and ($lignes.Count -lt $Max)) {
            $lignes.Add($l)
            $l = $lecteur.ReadLine()
        }
    } finally {
        if ($lecteur) { $lecteur.Dispose() } elseif ($flux) { $flux.Dispose() }
    }
    return ,$lignes
}

# ---------- CIM : une session réutilisée, requêtes limitées aux propriétés utiles ----------
# Session CIM locale (DCOM, sans WinRM) ; $null si impossible : les requêtes passent alors sans session
function New-MesSessionCim {
    try { return (New-CimSession -SessionOption (New-CimSessionOption -Protocol Dcom) -ErrorAction Stop) } catch { }
    try { return (New-CimSession -ErrorAction Stop) } catch { }
    return $null
}

function Remove-MesSessionCim {
    param($Cim)
    if (-not $Cim) { return }
    try { Remove-CimSession -CimSession $Cim -ErrorAction Stop } catch { try { $Cim.Dispose() } catch { } }
}

# Requête WQL ; tableau vide en cas d'échec (sauf -Strict, qui laisse passer l'erreur)
function Get-MesInstancesCim {
    param($Cim, [string]$Requete, [string]$Espace = 'root\cimv2', [switch]$Strict)
    try {
        if ($Cim) { return @(Get-CimInstance -CimSession $Cim -Namespace $Espace -Query $Requete -OperationTimeoutSec 10 -ErrorAction Stop) }
        return @(Get-CimInstance -Namespace $Espace -Query $Requete -OperationTimeoutSec 10 -ErrorAction Stop)
    } catch {
        if ($Strict) { throw }
        return @()
    }
}

# Température d'une zone thermique en °C : dixièmes de kelvin si disponibles, sinon kelvins ; NaN si invraisemblable
function ConvertTo-MesCelsiusZone {
    param($Zone)
    $c = [double]::NaN
    $hp = $null
    try { $hp = $Zone.HighPrecisionTemperature } catch { }
    if (($null -ne $hp) -and ([double]$hp -gt 0)) { $c = [double]$hp / 10 - 273.15 }
    elseif (($null -ne $Zone.Temperature) -and ([double]$Zone.Temperature -gt 0)) { $c = [double]$Zone.Temperature - 273.15 }
    if ((-not [double]::IsNaN($c)) -and (($c -lt $MesTempMinC) -or ($c -gt $MesTempMaxC))) { $c = [double]::NaN }
    return $c
}

# État de la batterie (root\wmi) ; $null si la classe est absente. PuissanceW : + en charge, - en décharge.
function Get-MesEtatBatterie {
    param($Cim)
    $b = @(Get-MesInstancesCim -Cim $Cim -Espace $MesEspaceWmi -Requete ('SELECT PowerOnline, Charging, Discharging, ChargeRate, DischargeRate, RemainingCapacity, Voltage FROM ' + $MesClasseBatterie))
    if ($b.Count -eq 0) { return $null }
    $s = $b[0]
    $etat = @{ Secteur = [bool]$s.PowerOnline; Charge = [bool]$s.Charging; Decharge = [bool]$s.Discharging
               ChargeMw = [double]::NaN; DechargeMw = [double]::NaN; CapaciteMwh = [double]::NaN; TensionMv = [double]::NaN; PuissanceW = [double]::NaN }
    # Valeurs hors plage (débit inconnu codé 0x80000000, etc.) ignorées
    foreach ($paire in @(@('ChargeMw', $s.ChargeRate), @('DechargeMw', $s.DischargeRate), @('CapaciteMwh', $s.RemainingCapacity), @('TensionMv', $s.Voltage))) {
        if ($null -eq $paire[1]) { continue }
        $d = [double]$paire[1]
        if (($d -ge 0) -and ($d -lt 1000000)) { $etat[$paire[0]] = $d }
    }
    if ($etat.Decharge -and ($etat.DechargeMw -gt 0)) { $etat.PuissanceW = -$etat.DechargeMw / 1000 }
    elseif ($etat.ChargeMw -gt 0) { $etat.PuissanceW = $etat.ChargeMw / 1000 }
    elseif ((-not [double]::IsNaN($etat.ChargeMw)) -or (-not [double]::IsNaN($etat.DechargeMw))) { $etat.PuissanceW = 0 }
    return $etat
}

# ---------- Capteurs ASUS : lecture seule (méthode DSTS uniquement), jamais d'exception ----------
function Get-AsusTexteErreur {
    param([int]$Code)
    if ($Code -eq 2) { return 'périphérique \\.\ATKACPI absent (pilote ASUS non installé ou autre appareil)' }
    if ($Code -eq 5) { return 'accès refusé par Windows' }
    if ($Code -le 0) { return 'échec sans code d''erreur' }
    try { return ('refus du pilote (code Windows {0} : {1})' -f $Code, (New-Object ComponentModel.Win32Exception($Code)).Message) } catch { return ('refus du pilote (code Windows {0})' -f $Code) }
}

# Résultats décodés : valeur = entier lu moins 65536 (protocole G-Helper) ; ventilateurs : 16 bits de poids faible, rejet au-delà de 120
function Get-AsusCapteurs {
    param([uint32[]]$Identifiants)
    $liste = @($AsusCapteurs)
    if ($Identifiants) { $liste = @($AsusCapteurs | Where-Object { $Identifiants -contains [uint32]$_.Id }) }
    $res = New-Object 'System.Collections.Generic.List[hashtable]'
    if (-not ('OptimiseurPC.AsusAcpi' -as [type])) {
        foreach ($c in $liste) { $res.Add(@{ Nom = $c.Nom; Id = [uint32]$c.Id; Colonne = $c.Colonne; Brut = $null; Valeur = [double]::NaN; Texte = 'non disponible'; Statut = 'composant de lecture non compilé' }) }
        return $res.ToArray()
    }
    [uint32[]]$ids = @($liste | ForEach-Object { [uint32]$_.Id })
    $lectures = $null
    try { $lectures = [OptimiseurPC.AsusAcpi]::Lire($ids) } catch { $lectures = $null }
    for ($i = 0; $i -lt $liste.Count; $i++) {
        $c = $liste[$i]
        $r = @{ Nom = $c.Nom; Id = [uint32]$c.Id; Colonne = $c.Colonne; Brut = $null; Valeur = [double]::NaN; Texte = 'lecture impossible'; Statut = '' }
        $l = $null
        if ($lectures -and ($i -lt $lectures.Length)) { $l = $lectures[$i] }
        if ((-not $l) -or (-not $l.Reussi)) {
            $code = -1
            if ($l) { $code = [int]$l.CodeErreur }
            $r.Statut = Get-AsusTexteErreur -Code $code
            $res.Add($r)
            continue
        }
        $r.Brut = [int]$l.Brut
        $v = [long]$l.Brut - 65536
        $r.Statut = 'lu (à valider)'
        switch ($c.Genre) {
            'Ventilateur' {
                $f = $v -band 0xFFFF
                if (($f -gt $AsusVentilMax) -or (($f -eq 0) -and ($v -lt 0))) { $r.Texte = 'non exposé (valeur hors plage)' }
                else { $r.Valeur = [double]$f; $r.Texte = ('{0} (soit {1} tr/min si l''unité est la centaine de tours : à valider)' -f $f, ($f * 100)) }
            }
            'Temperature' {
                if (($v -ge $MesTempMinC) -and ($v -le $MesTempMaxC)) { $r.Valeur = [double]$v; $r.Texte = ('{0} °C' -f $v) }
                else { $r.Texte = ('non exposée (valeur décodée {0})' -f $v) }
            }
            'Puissance' {
                if (($v -gt 0) -and ($v -le 100)) { $r.Valeur = [double]$v; $r.Texte = ('{0} W' -f $v) }
                else { $r.Texte = ('non exposée par le micrologiciel (valeur décodée {0})' -f $v) }
            }
            default {
                if (($v -ge 0) -and $AsusModes.ContainsKey([int]$v)) { $r.Valeur = [double]$v; $r.Texte = ('{0} : {1}' -f $v, $AsusModes[[int]$v]) }
                else { $r.Texte = ('valeur {0} non répertoriée' -f $v) }
            }
        }
        $res.Add($r)
    }
    return $res.ToArray()
}

# Tâche « Lire les capteurs ASUS » : présence du périphérique, lectures, trace dans asus_lectures.txt (reprise par le relevé)
function Invoke-AsusLecture {
    param([hashtable]$Entree)
    $presence = -1
    if ('OptimiseurPC.AsusAcpi' -as [type]) { try { $presence = [OptimiseurPC.AsusAcpi]::TesterPresence() } catch { $presence = -1 } }
    $mesures = @()
    if ($presence -eq 0) { $mesures = @(Get-AsusCapteurs) }
    try {
        [void](New-Item -ItemType Directory -Path (Split-Path -Path $Entree.Journal -Parent) -Force)
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine(('{0} - présence : {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture), $presence))
        foreach ($m in $mesures) { [void]$sb.AppendLine(('  0x{0:X8} {1} : brut {2} ; {3}' -f $m.Id, $m.Nom, $m.Brut, $m.Texte)) }
        [IO.File]::AppendAllText($Entree.Journal, $sb.ToString(), [Text.Encoding]::UTF8)
    } catch { Write-Log ('Capteurs ASUS : trace non enregistrée (' + $_.Exception.Message + ').') }
    $Sync.Resultat = @{ Presence = $presence; Mesures = $mesures }
}

# =====================================================================================================
# Relevé technique : un fichier texte qui répond aux essais n° 1 à 19 (vérification, section 5)
# =====================================================================================================
function Format-RelValeur {
    param($Valeur)
    if ($null -eq $Valeur) { return '(vide)' }
    $ci = [Globalization.CultureInfo]::InvariantCulture
    if ($Valeur -is [byte[]]) {
        $octets = @($Valeur | Select-Object -First 64 | ForEach-Object { $_.ToString('X2') })
        $texte = $octets -join ' '
        if ($Valeur.Length -gt 64) { $texte += (' ... ({0} octets)' -f $Valeur.Length) }
        return $texte
    }
    if ($Valeur -is [DateTime]) { return $Valeur.ToString('yyyy-MM-dd HH:mm:ss', $ci) }
    if ($Valeur -is [string]) { return $Valeur }
    if ($Valeur -is [Array]) {
        $elements = @($Valeur)
        $texte = (@($elements | Select-Object -First 48 | ForEach-Object { Format-RelValeur $_ }) -join ', ')
        if ($elements.Count -gt 48) { $texte += (' ... ({0} éléments)' -f $elements.Count) }
        return '[' + $texte + ']'
    }
    if (($Valeur -is [double]) -or ($Valeur -is [single]) -or ($Valeur -is [decimal])) { return ([double]$Valeur).ToString('R', $ci) }
    return [string]$Valeur
}

# Lignes « propriété = valeur » d'un objet (toutes ses propriétés ou la liste donnée), hors propriétés exclues
function Format-RelObjet {
    param($Objet, [string[]]$Proprietes, [string]$Retrait = '  ')
    if ($null -eq $Objet) { return ($Retrait + '(aucun objet)') }
    $noms = $Proprietes
    if (-not $noms) {
        if ($Objet.CimInstanceProperties) { $noms = @($Objet.CimInstanceProperties | ForEach-Object { $_.Name }) }
        else { $noms = @($Objet.PSObject.Properties | ForEach-Object { $_.Name }) }
    }
    foreach ($n in $noms) {
        if ($n -match $RelProprietesExclues) { continue }
        $v = $null
        try { $v = $Objet.$n } catch { }
        ('{0}{1} = {2}' -f $Retrait, $n, (Format-RelValeur $v))
    }
}

# Valeurs d'une clé du registre (vue 64 bits) : nom, type, valeur brute (octets en hexadécimal)
function Get-RelCleRegistre {
    param([string]$Ruche, [string]$Chemin, [string[]]$Noms, [string]$Motif, [switch]$SousCles, [switch]$NomsSeulement, [switch]$Silencieux)
    $hive = [Microsoft.Win32.RegistryHive]::Users
    if ($Ruche -eq 'HKLM') { $hive = [Microsoft.Win32.RegistryHive]::LocalMachine }
    elseif ($Ruche -eq 'HKCU') { $hive = [Microsoft.Win32.RegistryHive]::CurrentUser }
    $affiche = $Chemin
    if ($Ruche -eq 'HKU') { $affiche = $Chemin -replace '^S-1-[\d-]+', '<SID de la session>' }
    $base = $null
    $cle = $null
    try {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
        $cle = $base.OpenSubKey($Chemin, $false)
        if (-not $cle) {
            if (-not $Silencieux) { ('  {0}\{1} : clé absente' -f $Ruche, $affiche) }
            return
        }
        ('  {0}\{1}' -f $Ruche, $affiche)
        $tous = @($cle.GetValueNames() | Sort-Object)
        $retenus = $tous
        if ($Noms) { $retenus = @($Noms) }
        if ($Motif) { $retenus = @($tous | Where-Object { $_ -match $Motif }) }
        if ($retenus.Count -eq 0) { '    (aucune valeur retenue)' }
        foreach ($n in $retenus) {
            $nomAffiche = $n
            if ($n -eq '') { $nomAffiche = '(par défaut)' }
            if ($tous -notcontains $n) { ('    {0} : absente' -f $nomAffiche); continue }
            if ($NomsSeulement) { ('    ' + $nomAffiche); continue }
            $type = $cle.GetValueKind($n)
            $v = $cle.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            ('    {0} ({1}) = {2}' -f $nomAffiche, $type, (Format-RelValeur $v))
        }
        if ($SousCles) { foreach ($s in @($cle.GetSubKeyNames())) { ('    [sous-clé] ' + $s) } }
    } catch {
        # Accès refusé ou valeur illisible : signalé sans interrompre le bloc du relevé
        ('  {0}\{1} : lecture impossible ({2})' -f $Ruche, $affiche, $_.Exception.Message)
    } finally {
        if ($cle) { $cle.Close() }
        if ($base) { $base.Close() }
    }
}

# Sortie brute d'une commande Windows : texte éventuellement traduit, recopié sans être analysé
function Get-RelSortieCommande {
    param([string]$Commande, [string[]]$Arguments)
    $ErrorActionPreference = 'Continue'
    $sortie = & $Commande @Arguments 2>&1
    $code = $LASTEXITCODE
    foreach ($l in @($sortie)) { ('  | ' + [string]$l) }
    ('  (code de sortie : {0})' -f $code)
}

# Dernières lignes d'un fichier texte du module (résultats des essais précédents)
function Get-RelFinFichier {
    param([string]$Chemin, [int]$Lignes = 20)
    if ((-not $Chemin) -or (-not (Test-Path -LiteralPath $Chemin))) { return '  (aucun résultat enregistré)' }
    foreach ($l in @(Get-Content -LiteralPath $Chemin -Encoding UTF8 -Tail $Lignes -ErrorAction SilentlyContinue)) { ('  ' + $l) }
}

# Première ligne d'un fichier (journal AMD) : 400 caractères au plus, rien si le contenu est binaire
function Get-RelPremiereLigne {
    param([string]$Chemin)
    $flux = $null
    $lecteur = $null
    try {
        $flux = New-Object IO.FileStream($Chemin, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $lecteur = New-Object IO.StreamReader($flux, [Text.Encoding]::UTF8, $true)
        $l = $lecteur.ReadLine()
        if ($null -eq $l) { return '(fichier vide)' }
        if ($l -match '[\x00-\x08\x0E-\x1F]') { return '(contenu binaire : première ligne non recopiée)' }
        if ($l.Length -gt 400) { $l = $l.Substring(0, 400) + ' ...' }
        return $l
    } catch {
        return ('(lecture impossible : ' + $_.Exception.Message + ')')
    } finally {
        if ($lecteur) { $lecteur.Dispose() } elseif ($flux) { $flux.Dispose() }
    }
}

# Dossiers de profil (C:\Users\<compte>), hors profils système ; les noms ne sont jamais recopiés dans le relevé
function Get-RelProfils {
    $racine = Join-Path $env:SystemDrive 'Users'
    @(Get-ChildItem -LiteralPath $racine -Directory -Force -ErrorAction SilentlyContinue | Where-Object { @('Public', 'Default', 'Default User', 'All Users') -notcontains $_.Name } | Sort-Object Name)
}

# Masque le nom du réseau Wi-Fi et les adresses physiques dans une sortie brute (repérage par le mot technique SSID)
function Protect-RelTexteReseau {
    param([string[]]$Lignes)
    $secrets = New-Object 'System.Collections.Generic.List[string]'
    foreach ($l in $Lignes) {
        $m = [regex]::Match([string]$l, '^\s*\|?\s*SSID\s*:\s*(.+?)\s*$')
        if ($m.Success -and ($m.Groups[1].Value.Length -gt 0)) { $secrets.Add($m.Groups[1].Value) }
    }
    foreach ($l in $Lignes) {
        $t = [string]$l -replace '(?i)\b([0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b', 'xx:xx:xx:xx:xx:xx'
        foreach ($s in $secrets) { $t = $t.Replace($s, '<réseau masqué>') }
        $t
    }
}

# Exécute un bloc du relevé : titre, lignes produites, erreur éventuelle, durée. Un bloc en échec n'arrête pas les autres.
function Add-RelBloc {
    param([System.Text.StringBuilder]$Sb, [string]$Titre, [scriptblock]$Bloc)
    Write-Log ('Relevé technique : ' + $Titre)
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine(('=' * 100))
    [void]$Sb.AppendLine($Titre)
    [void]$Sb.AppendLine(('=' * 100))
    $chrono = [Diagnostics.Stopwatch]::StartNew()
    $ErrorActionPreference = 'Stop'
    try {
        & $Bloc | ForEach-Object { [void]$Sb.AppendLine([string]$_) }
    } catch {
        [void]$Sb.AppendLine('  ERREUR : ' + $_.Exception.Message)
    }
    [void]$Sb.AppendLine(('  (bloc lu en {0} ms)' -f $chrono.ElapsedMilliseconds))
}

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
# ---------- Mesure d'une session de jeu (tâche de fond, drapeau d'arrêt $Sync.MesArret) ----------
# Disponibilité de chaque source, testée une fois au début (évite de relancer toutes les 2 s une requête qui échoue)
function Initialize-MesDispo {
    param($Cim)
    $d = @{ Gpu = $false; GpuMem = $false; Zones = $false; RequeteZones = ''; ColonnesZones = @{}; Cpu = $false; RequeteCpu = ''; Mem = $false; Batterie = $false }
    try { [void](Get-MesInstancesCim -Cim $Cim -Requete ('SELECT Name FROM ' + $MesClasseGpuMoteur) -Strict); $d.Gpu = $true }
    catch { Write-Log ('Mesure : occupation du circuit graphique non disponible (' + $_.Exception.Message + ').') }
    try { [void](Get-MesInstancesCim -Cim $Cim -Requete ('SELECT Name FROM ' + $MesClasseGpuMemoire) -Strict); $d.GpuMem = $true }
    catch { Write-Log ('Mesure : mémoire graphique non disponible (' + $_.Exception.Message + ').') }
    # Zones thermiques : avec la température haute précision si Windows la fournit, sinon sans
    $zones = $null
    foreach ($requete in @(('SELECT Name, Temperature, HighPrecisionTemperature, PercentPassiveLimit, ThrottleReasons FROM ' + $MesClasseZoneThermique),
                           ('SELECT Name, Temperature, PercentPassiveLimit, ThrottleReasons FROM ' + $MesClasseZoneThermique))) {
        try { $zones = @(Get-MesInstancesCim -Cim $Cim -Requete $requete -Strict); $d.RequeteZones = $requete; break } catch { $zones = $null }
    }
    if (($null -ne $zones) -and ($zones.Count -gt 0)) {
        $d.Zones = $true
        foreach ($z in $zones) {
            $nom = [string]$z.Name
            if ($d.ColonnesZones.ContainsKey($nom)) { continue }
            $base = 'Zone_' + ($nom -replace '[^A-Za-z0-9]', '')
            if ($base -eq 'Zone_') { $base = 'Zone_' + ($d.ColonnesZones.Count + 1) }
            $colonne = $base + '_C'
            $k = 2
            while (@($d.ColonnesZones.Values) -contains $colonne) { $colonne = $base + '_' + $k + '_C'; $k++ }
            $d.ColonnesZones[$nom] = $colonne
        }
    } else { Write-Log 'Mesure : aucune zone thermique exposée par Windows.' }
    foreach ($requete in @(("SELECT PercentProcessorTime, PercentProcessorPerformance, ProcessorFrequency FROM " + $MesClasseProcesseur + " WHERE Name='_Total'"),
                           "SELECT PercentProcessorTime FROM Win32_PerfFormattedData_PerfOS_Processor WHERE Name='_Total'")) {
        try { [void](Get-MesInstancesCim -Cim $Cim -Requete $requete -Strict); $d.Cpu = $true; $d.RequeteCpu = $requete; break } catch { }
    }
    if (-not $d.Cpu) { Write-Log 'Mesure : charge du processeur non disponible.' }
    try { [void](Get-MesInstancesCim -Cim $Cim -Requete ('SELECT AvailableMBytes FROM ' + $MesClasseMemoire) -Strict); $d.Mem = $true } catch { }
    $d.Batterie = [bool](Get-MesEtatBatterie -Cim $Cim)
    return $d
}

# Un relevé : table colonne -> valeur (NaN si la valeur manque). Ne lève pas d'exception.
function Get-MesEchantillon {
    param($Cim, [hashtable]$Dispo, [bool]$Asus, [bool]$Gpu = $true)
    $e = @{}
    # Les compteurs du circuit graphique (une instance par moteur et par processus) sont coûteux : lus moins souvent
    if ($Dispo.Gpu -and $Gpu) {
        $instances = @(Get-MesInstancesCim -Cim $Cim -Requete ('SELECT Name, UtilizationPercentage FROM ' + $MesClasseGpuMoteur + " WHERE Name LIKE '%engtype_3D%'"))
        $somme = [double]0
        foreach ($i in $instances) { $somme += [double]$i.UtilizationPercentage }
        # Somme des moteurs 3D de tous les processus, plafonnée à 100 %
        $e['Gpu3D_Pct'] = [math]::Min([double]100, $somme)
    }
    if ($Dispo.GpuMem -and $Gpu) {
        $instances = @(Get-MesInstancesCim -Cim $Cim -Requete ('SELECT Name, DedicatedUsage, SharedUsage FROM ' + $MesClasseGpuMemoire))
        if ($instances.Count -gt 0) {
            $dediee = [double]0
            $partagee = [double]0
            foreach ($i in $instances) { $dediee += [double]$i.DedicatedUsage; $partagee += [double]$i.SharedUsage }
            $e['GpuMemDediee_Mo'] = $dediee / 1MB
            $e['GpuMemPartagee_Mo'] = $partagee / 1MB
        }
    }
    if ($Dispo.Zones) {
        $requete = $Dispo.RequeteZones
        if (-not $requete) { $requete = 'SELECT Name, Temperature, PercentPassiveLimit, ThrottleReasons FROM ' + $MesClasseZoneThermique }
        $max = [double]::NaN
        $limite = [double]::NaN
        $raisons = [double]::NaN
        foreach ($z in @(Get-MesInstancesCim -Cim $Cim -Requete $requete)) {
            $c = ConvertTo-MesCelsiusZone $z
            $nom = [string]$z.Name
            if ($Dispo.ColonnesZones -and $Dispo.ColonnesZones.ContainsKey($nom)) { $e[$Dispo.ColonnesZones[$nom]] = $c }
            if ((-not [double]::IsNaN($c)) -and ([double]::IsNaN($max) -or ($c -gt $max))) { $max = $c }
            if ($null -ne $z.PercentPassiveLimit) {
                $p = [double]$z.PercentPassiveLimit
                if ([double]::IsNaN($limite) -or ($p -lt $limite)) { $limite = $p }
            }
            if ($null -ne $z.ThrottleReasons) {
                $r = [double]$z.ThrottleReasons
                if ([double]::IsNaN($raisons) -or ($r -gt $raisons)) { $raisons = $r }
            }
        }
        $e['ZoneMax_C'] = $max
        $e['ZoneLimiteMin_Pct'] = $limite
        $e['ZoneRaisons'] = $raisons
    }
    if ($Dispo.Cpu) {
        $requete = $Dispo.RequeteCpu
        if (-not $requete) { $requete = "SELECT PercentProcessorTime, PercentProcessorPerformance, ProcessorFrequency FROM " + $MesClasseProcesseur + " WHERE Name='_Total'" }
        $p = @(Get-MesInstancesCim -Cim $Cim -Requete $requete)
        if ($p.Count -gt 0) {
            $e['CpuCharge_Pct'] = [double]$p[0].PercentProcessorTime
            $perf = $p[0].PercentProcessorPerformance
            if ($null -ne $perf) {
                $e['CpuPerf_Pct'] = [double]$perf
                # Fréquence réelle estimée = fréquence nominale x performance / 100 (méthode non vérifiée)
                if ($null -ne $p[0].ProcessorFrequency) { $e['CpuFreqEstimee_MHz'] = [double]$p[0].ProcessorFrequency * [double]$perf / 100 }
            }
        }
    }
    if ($Dispo.Mem) {
        $m = @(Get-MesInstancesCim -Cim $Cim -Requete ('SELECT AvailableMBytes FROM ' + $MesClasseMemoire))
        if ($m.Count -gt 0) { $e['MemDispo_Mo'] = [double]$m[0].AvailableMBytes }
    }
    if ($Dispo.Batterie) {
        $b = Get-MesEtatBatterie -Cim $Cim
        if ($b) {
            $e['Secteur'] = [double][int]$b.Secteur
            $e['Batterie_W'] = $b.PuissanceW
            $e['BatterieCapacite_mWh'] = $b.CapaciteMwh
        }
    }
    if ($Asus) {
        foreach ($r in @(Get-AsusCapteurs -Identifiants @([uint32]0x00120094, [uint32]0x00110013, [uint32]0x00110014))) {
            if ($r.Colonne) { $e[$r.Colonne] = $r.Valeur }
        }
    }
    return $e
}

# Texte « en direct » affiché par l'interface pendant la mesure (culture de Windows)
function Format-MesDirect {
    param([hashtable]$E, [int]$N)
    $parties = New-Object 'System.Collections.Generic.List[string]'
    $t = [TimeSpan]::FromSeconds([double]$E['Secondes'])
    $parties.Add(('Relevé n° {0}, {1:hh\:mm\:ss} depuis le début' -f $N, $t))
    if ($E.ContainsKey('Gpu3D_Pct')) { $parties.Add('Occupation 3D du circuit graphique : ' + (Format-MesAffichage $E['Gpu3D_Pct'] 'N0') + ' %') }
    if ($E.ContainsKey('GpuMemDediee_Mo')) { $parties.Add('Mémoire graphique : ' + (Format-MesAffichage $E['GpuMemDediee_Mo'] 'N0') + ' Mo dédiée, ' + (Format-MesAffichage $E['GpuMemPartagee_Mo'] 'N0') + ' Mo partagée') }
    if ($E.ContainsKey('ZoneMax_C')) { $parties.Add('Zone thermique la plus chaude (à valider) : ' + (Format-MesAffichage $E['ZoneMax_C']) + ' °C ; limitation passive : ' + (Format-MesAffichage $E['ZoneLimiteMin_Pct'] 'N0') + ' % (100 = aucune)') }
    if ($E.ContainsKey('CpuCharge_Pct')) { $parties.Add('Processeur : charge ' + (Format-MesAffichage $E['CpuCharge_Pct'] 'N0') + ' % ; performance ' + (Format-MesAffichage $E['CpuPerf_Pct'] 'N0') + ' % du nominal') }
    if ($E.ContainsKey('MemDispo_Mo')) { $parties.Add('Mémoire disponible : ' + (Format-MesAffichage $E['MemDispo_Mo'] 'N0') + ' Mo') }
    if ($E.ContainsKey('Batterie_W')) {
        $w = [double]$E['Batterie_W']
        $texte = 'n.d.'
        if (-not [double]::IsNaN($w)) { $texte = $w.ToString('+0.0;-0.0;0.0') + ' W' }
        $secteur = 'sur batterie'
        if ([double]$E['Secteur'] -eq 1) { $secteur = 'secteur branché' }
        $parties.Add('Batterie : ' + $texte + ' (+ charge, - décharge), ' + $secteur)
    }
    if ($E.ContainsKey('AsusTempCpu_C')) { $parties.Add('Capteurs ASUS (à valider) : ' + (Format-MesAffichage $E['AsusTempCpu_C'] 'N0') + ' °C ; ventilateurs ' + (Format-MesAffichage $E['AsusVentil1'] 'N0') + ' / ' + (Format-MesAffichage $E['AsusVentil2'] 'N0')) }
    return ($parties -join [Environment]::NewLine)
}

# Tâche : relève toutes les $Entree.Intervalle secondes jusqu'au drapeau d'arrêt ou à la durée maximale
function Invoke-MesSession {
    param([hashtable]$Entree)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $fichier = [string]$Entree.Fichier
    [void](New-Item -ItemType Directory -Path (Split-Path -Path $fichier -Parent) -Force)
    $intervalle = [math]::Max([double]1, [double]$Entree.Intervalle)
    $dureeMax = [double]$Entree.DureeMax
    $asus = [bool]$Entree.AsusActif -and [bool]('OptimiseurPC.AsusAcpi' -as [type])
    $periodeAsus = [math]::Max(1, [int]$Entree.AsusPeriode)
    $cim = $null
    $ecrivain = $null
    $n = 0
    try {
        $cim = New-MesSessionCim
        $dispo = Initialize-MesDispo -Cim $cim
        if ($asus) {
            $presence = -1
            try { $presence = [OptimiseurPC.AsusAcpi]::TesterPresence() } catch { }
            if ($presence -ne 0) { $asus = $false; Write-Log 'Mesure : périphérique ASUS non disponible, capteurs ASUS non relevés.' }
        }
        # Préchauffage : la première lecture des compteurs « formatés » renvoie souvent 0
        [void](Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus $false)
        $colonnes = New-Object 'System.Collections.Generic.List[string]'
        $colonnes.Add('Horodatage')
        $colonnes.Add('Secondes')
        $colonnes.Add('DureeReleve_ms')
        if ($dispo.Gpu) { $colonnes.Add('Gpu3D_Pct') }
        if ($dispo.GpuMem) { $colonnes.Add('GpuMemDediee_Mo'); $colonnes.Add('GpuMemPartagee_Mo') }
        if ($dispo.Zones) {
            foreach ($c in @('ZoneMax_C', 'ZoneLimiteMin_Pct', 'ZoneRaisons')) { $colonnes.Add($c) }
            foreach ($c in @($dispo.ColonnesZones.Values | Sort-Object)) { $colonnes.Add([string]$c) }
        }
        if ($dispo.Cpu) { foreach ($c in @('CpuCharge_Pct', 'CpuPerf_Pct', 'CpuFreqEstimee_MHz')) { $colonnes.Add($c) } }
        if ($dispo.Mem) { $colonnes.Add('MemDispo_Mo') }
        if ($dispo.Batterie) { foreach ($c in @('Secteur', 'Batterie_W', 'BatterieCapacite_mWh')) { $colonnes.Add($c) } }
        if ($asus) { foreach ($c in @('AsusTempCpu_C', 'AsusVentil1', 'AsusVentil2')) { $colonnes.Add($c) } }
        $ecrivain = New-Object IO.StreamWriter($fichier, $false, (New-Object Text.UTF8Encoding($false)))
        $ecrivain.WriteLine(($colonnes -join ','))
        $ecrivain.Flush()
        # Circuit graphique : un relevé toutes les 10 s environ (cellules vides entre deux lectures)
        $periodeGpu = [math]::Max(1, [int][math]::Ceiling(10 / $intervalle))
        $dernierGpu = @{}
        Write-Log ('Mesure de session : un relevé toutes les {0} s (circuit graphique : toutes les {1} s), fichier {2}' -f $intervalle, ($periodeGpu * $intervalle), $fichier)
        $chrono = [Diagnostics.Stopwatch]::StartNew()
        while (-not $Sync.MesArret) {
            if ($chrono.Elapsed.TotalSeconds -ge $dureeMax) { Write-Log 'Mesure de session : durée maximale atteinte, arrêt automatique.'; break }
            $lireAsus = $asus -and (($n % $periodeAsus) -eq 0)
            $lireGpu = (($n % $periodeGpu) -eq 0)
            $debutReleve = $chrono.Elapsed.TotalMilliseconds
            $e = Get-MesEchantillon -Cim $cim -Dispo $dispo -Asus $lireAsus -Gpu $lireGpu
            $e['DureeReleve_ms'] = [math]::Round($chrono.Elapsed.TotalMilliseconds - $debutReleve, 0)
            $e['Horodatage'] = (Get-Date).ToString('s', $ci)
            $e['Secondes'] = [math]::Round($chrono.Elapsed.TotalSeconds, 1)
            $champs = foreach ($c in $colonnes) { Format-MesInvariant $e[$c] }
            $ecrivain.WriteLine(($champs -join ','))
            $ecrivain.Flush()
            $n++
            # Affichage en direct : dernières valeurs du circuit graphique conservées entre deux lectures
            foreach ($c in @('Gpu3D_Pct', 'GpuMemDediee_Mo', 'GpuMemPartagee_Mo')) { if ($e.ContainsKey($c)) { $dernierGpu[$c] = $e[$c] } }
            $direct = @{}
            foreach ($k in $e.Keys) { $direct[$k] = $e[$k] }
            foreach ($k in $dernierGpu.Keys) { if (-not $direct.ContainsKey($k)) { $direct[$k] = $dernierGpu[$k] } }
            $Sync.MesDirect = Format-MesDirect -E $direct -N $n
            # Attente jusqu'au relevé suivant, par pas de 250 ms pour réagir vite au bouton « Terminer »
            while ((-not $Sync.MesArret) -and ($chrono.Elapsed.TotalSeconds -lt ($n * $intervalle))) { Start-Sleep -Milliseconds 250 }
        }
    } finally {
        if ($ecrivain) { try { $ecrivain.Dispose() } catch { } }
        Remove-MesSessionCim -Cim $cim
    }
    Write-Log ('Mesure de session terminée : {0} relevé(s).' -f $n)
    $resume = ''
    try { $resume = Get-MesResumeSession -Fichier $fichier } catch { $resume = 'Résumé impossible : ' + $_.Exception.Message }
    $Sync.Resultat = @{ Fichier = $fichier; Releves = $n; Resume = $resume }
}

# ---------- Lecture et résumé d'un fichier de mesure ----------
function Read-MesCsv {
    param([string]$Fichier)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $style = [Globalization.NumberStyles]::Float
    $lignes = Read-MesLignesFichier -Chemin $Fichier
    $res = @{ Colonnes = @(); Series = @{}; N = 0 }
    if ($lignes.Count -lt 1) { return $res }
    $colonnes = @($lignes[0].Split(','))
    $series = @{}
    foreach ($c in $colonnes) { $series[$c] = New-Object 'System.Collections.Generic.List[double]' }
    $n = 0
    for ($i = 1; $i -lt $lignes.Count; $i++) {
        if ([string]::IsNullOrWhiteSpace($lignes[$i])) { continue }
        $champs = $lignes[$i].Split(',')
        for ($j = 0; $j -lt $colonnes.Count; $j++) {
            $d = [double]::NaN
            if ($j -lt $champs.Length) {
                $x = [double]0
                if ([double]::TryParse($champs[$j], $style, $ci, [ref]$x)) { $d = $x }
            }
            $series[$colonnes[$j]].Add($d)
        }
        $n++
    }
    $res.Colonnes = $colonnes
    $res.Series = $series
    $res.N = $n
    return $res
}

function Get-MesLibelleColonne {
    param([string]$Colonne)
    switch -Regex ($Colonne) {
        '^DureeReleve_ms$'       { return 'Durée d''un relevé par l''Optimiseur (ms)' }
        '^Gpu3D_Pct$'            { return 'Occupation 3D du circuit graphique, tous processus (%)' }
        '^GpuMemDediee_Mo$'      { return 'Mémoire graphique dédiée (Mo)' }
        '^GpuMemPartagee_Mo$'    { return 'Mémoire graphique partagée (Mo)' }
        '^ZoneMax_C$'            { return 'Zone thermique la plus chaude, à valider (°C)' }
        '^ZoneLimiteMin_Pct$'    { return 'Limitation passive la plus forte (%, 100 = aucune)' }
        '^ZoneRaisons$'          { return 'Motif de limitation (0 aucun, 1 thermique, 2 courant)' }
        '^Zone_(.+)_C$'          { return ('Zone thermique {0}, à valider (°C)' -f $matches[1]) }
        '^CpuCharge_Pct$'        { return 'Charge du processeur (%)' }
        '^CpuPerf_Pct$'          { return 'Performance du processeur (% du nominal)' }
        '^CpuFreqEstimee_MHz$'   { return 'Fréquence estimée du processeur (MHz)' }
        '^MemDispo_Mo$'          { return 'Mémoire disponible (Mo)' }
        '^Secteur$'              { return 'Secteur branché (1 = oui)' }
        '^Batterie_W$'           { return 'Batterie (W : + charge, - décharge)' }
        '^BatterieCapacite_mWh$' { return 'Capacité restante de la batterie (mWh)' }
        '^AsusTempCpu_C$'        { return 'Température processeur ASUS, à valider (°C)' }
        '^AsusVentil1$'          { return 'Ventilateur 1 ASUS, valeur décodée à valider' }
        '^AsusVentil2$'          { return 'Ventilateur 2 ASUS, valeur décodée à valider' }
    }
    return $Colonne
}

function Format-MesDuree {
    param([double]$Secondes)
    if ([double]::IsNaN($Secondes) -or ($Secondes -lt 0)) { return 'n.d.' }
    $t = [TimeSpan]::FromSeconds($Secondes)
    if ($t.TotalHours -ge 1) { return ('{0} h {1:00} min' -f [math]::Floor($t.TotalHours), $t.Minutes) }
    if ($t.TotalMinutes -ge 1) { return ('{0} min {1:00} s' -f [math]::Floor($t.TotalMinutes), $t.Seconds) }
    return ('{0} s' -f [math]::Round($Secondes))
}

# Durée cumulée au-dessus d'un seuil ; chaque valeur valide compte pour le temps écoulé depuis la valeur valide précédente
function Get-MesDureeAuDessus {
    param($Temps, $Valeurs, [double]$Seuil, [double]$Intervalle = 2)
    $total = [double]0
    $precedent = [double]::NaN
    $n = [math]::Min($Temps.Count, $Valeurs.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $v = [double]$Valeurs[$i]
        $t = [double]$Temps[$i]
        if ([double]::IsNaN($v) -or [double]::IsNaN($t)) { continue }
        $dt = $Intervalle
        if (-not [double]::IsNaN($precedent)) { $dt = $t - $precedent }
        if ($v -gt $Seuil) { $total += $dt }
        $precedent = $t
    }
    return $total
}

# Dérive : médiane des $Limite premières secondes contre médiane de la suite ; $null si l'une des deux est vide
function Get-MesDerive {
    param($Temps, $Valeurs, [double]$Limite = 600)
    $avant = New-Object 'System.Collections.Generic.List[double]'
    $apres = New-Object 'System.Collections.Generic.List[double]'
    $n = [math]::Min($Temps.Count, $Valeurs.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $v = [double]$Valeurs[$i]
        $t = [double]$Temps[$i]
        if ([double]::IsNaN($v) -or [double]::IsNaN($t)) { continue }
        if ($t -le $Limite) { $avant.Add($v) } else { $apres.Add($v) }
    }
    $a = Get-MesStatistiques -Valeurs $avant
    $b = Get-MesStatistiques -Valeurs $apres
    if ((-not $a) -or (-not $b)) { return $null }
    return @{ Avant = $a.Mediane; Apres = $b.Mediane; Ecart = $b.Mediane - $a.Mediane }
}

# Résumé texte d'une session : médiane et maximum, durée au-dessus de 85 °C, dérive après 10 minutes
function Get-MesResumeSession {
    param([string]$Fichier, [double]$Seuil = 85)
    $d = Read-MesCsv -Fichier $Fichier
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Fichier : ' + [IO.Path]::GetFileName($Fichier))
    if ($d.N -eq 0) { [void]$sb.AppendLine('Aucun relevé enregistré.'); return $sb.ToString() }
    $temps = $d.Series['Secondes']
    $duree = [double]::NaN
    if ($temps) { $st = Get-MesStatistiques -Valeurs $temps; if ($st) { $duree = $st.Max } }
    [void]$sb.AppendLine(('Durée : {0} ; {1} relevé(s)' -f (Format-MesDuree $duree), $d.N))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine(('{0,-58} {1,10} {2,10}' -f 'Mesure', 'Médiane', 'Maximum'))
    foreach ($c in $d.Colonnes) {
        if (@('Horodatage', 'Secondes') -contains $c) { continue }
        $s = Get-MesStatistiques -Valeurs $d.Series[$c]
        $med = 'n.d.'
        $max = 'n.d.'
        if ($s) { $med = Format-MesAffichage $s.Mediane; $max = Format-MesAffichage $s.Max }
        [void]$sb.AppendLine(('{0,-58} {1,10} {2,10}' -f (Get-MesLibelleColonne $c), $med, $max))
    }
    [void]$sb.AppendLine('')
    $temperatures = @(@('ZoneMax_C', 'zone thermique la plus chaude, à valider'), @('AsusTempCpu_C', 'capteur ASUS, à valider'))
    foreach ($paire in $temperatures) {
        if (-not $d.Series.ContainsKey($paire[0])) { continue }
        if (-not (Get-MesStatistiques -Valeurs $d.Series[$paire[0]])) { continue }
        $au = Get-MesDureeAuDessus -Temps $temps -Valeurs $d.Series[$paire[0]] -Seuil $Seuil
        [void]$sb.AppendLine(('Durée au-dessus de {0} °C ({1}) : {2}' -f $Seuil, $paire[1], (Format-MesDuree $au)))
    }
    if ([double]::IsNaN($duree) -or ($duree -lt 720)) {
        [void]$sb.AppendLine('Dérive : session trop courte (il faut au moins 12 minutes pour comparer les 10 premières minutes à la suite).')
    } else {
        [void]$sb.AppendLine('Dérive (médiane des 10 premières minutes -> médiane de la suite) :')
        foreach ($c in @('ZoneMax_C', 'ZoneLimiteMin_Pct', 'AsusTempCpu_C', 'AsusVentil1', 'Gpu3D_Pct', 'CpuPerf_Pct', 'Batterie_W')) {
            if (-not $d.Series.ContainsKey($c)) { continue }
            $dv = Get-MesDerive -Temps $temps -Valeurs $d.Series[$c]
            if (-not $dv) { continue }
            [void]$sb.AppendLine(('  {0} : {1} -> {2} ({3})' -f (Get-MesLibelleColonne $c), (Format-MesAffichage $dv.Avant), (Format-MesAffichage $dv.Apres), ([double]$dv.Ecart).ToString('+0.0;-0.0;0.0')))
        }
        [void]$sb.AppendLine('  Une hausse de température ou une limitation passive inférieure à 100 après 10 minutes signale une dérive thermique.')
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Rappel : les zones thermiques sont des capteurs choisis par le constructeur, pas forcément le processeur. Comparez-les au')
    [void]$sb.AppendLine('moniteur du Command Center avant de conclure. Une limitation décidée par le micrologiciel ASUS peut ne pas apparaître ici.')
    return $sb.ToString()
}

function Get-MesEcart {
    param($A, $B)
    if (($null -eq $A) -or ($null -eq $B)) { return $null }
    if ([math]::Abs([double]$A) -lt 0.000001) { return $null }
    return ([double]$B - [double]$A) / [math]::Abs([double]$A) * 100
}

# Tableau de comparaison de deux sessions : médiane, maximum et écart en % pour chaque mesure présente dans l'une des deux
function Get-MesComparaison {
    param([string]$FichierA, [string]$FichierB)
    $a = Read-MesCsv -Fichier $FichierA
    $b = Read-MesCsv -Fichier $FichierB
    $colonnes = New-Object 'System.Collections.Generic.List[string]'
    foreach ($c in (@($a.Colonnes) + @($b.Colonnes))) {
        if ((@('Horodatage', 'Secondes') -notcontains $c) -and (-not $colonnes.Contains([string]$c))) { $colonnes.Add([string]$c) }
    }
    $lignes = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($c in $colonnes) {
        $sa = $null
        $sb = $null
        if ($a.Series.ContainsKey($c)) { $sa = Get-MesStatistiques -Valeurs $a.Series[$c] }
        if ($b.Series.ContainsKey($c)) { $sb = Get-MesStatistiques -Valeurs $b.Series[$c] }
        $ligne = @{ Colonne = $c; Libelle = (Get-MesLibelleColonne $c); MedA = $null; MedB = $null; MaxA = $null; MaxB = $null }
        if ($sa) { $ligne.MedA = $sa.Mediane; $ligne.MaxA = $sa.Max }
        if ($sb) { $ligne.MedB = $sb.Mediane; $ligne.MaxB = $sb.Max }
        $ligne.EcartMed = Get-MesEcart -A $ligne.MedA -B $ligne.MedB
        $ligne.EcartMax = Get-MesEcart -A $ligne.MaxA -B $ligne.MaxB
        $lignes.Add($ligne)
    }
    $dureeA = [double]::NaN
    $dureeB = [double]::NaN
    if ($a.Series.ContainsKey('Secondes')) { $s = Get-MesStatistiques -Valeurs $a.Series['Secondes']; if ($s) { $dureeA = $s.Max } }
    if ($b.Series.ContainsKey('Secondes')) { $s = Get-MesStatistiques -Valeurs $b.Series['Secondes']; if ($s) { $dureeB = $s.Max } }
    return @{ Lignes = $lignes.ToArray(); NA = $a.N; NB = $b.N; DureeA = $dureeA; DureeB = $dureeB }
}
# ---------- Images par seconde : journal d'AMD Software (format non vérifié) et PresentMon (outil tiers facultatif) ----------
# Fichier CSV le plus récent des dossiers AMD\CN de tous les profils (l'application tourne en administrateur)
function Find-MesJournalAmd {
    $dossiers = New-Object 'System.Collections.Generic.List[string]'
    foreach ($p in @(Get-RelProfils)) { $dossiers.Add((Join-Path $p.FullName $MesJournalAmdRelatif)) }
    if ($env:LOCALAPPDATA) { $dossiers.Add((Join-Path $env:LOCALAPPDATA 'AMD\CN')) }
    $meilleur = $null
    foreach ($d in @($dossiers | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $d -Filter '*.csv' -File -Recurse -Force -ErrorAction SilentlyContinue)) {
            if ((-not $meilleur) -or ($f.LastWriteTime -gt $meilleur.LastWriteTime)) { $meilleur = $f }
        }
    }
    if ($meilleur) { return $meilleur.FullName }
    return $null
}

# Séparateur le plus fréquent d'une ligne : virgule, point-virgule ou tabulation
function Get-MesSeparateur {
    param([string]$Ligne)
    $meilleur = ','
    $nombre = -1
    foreach ($s in @(',', ';', "`t")) {
        $n = $Ligne.Split([char]$s).Length - 1
        if ($n -gt $nombre) { $nombre = $n; $meilleur = $s }
    }
    return $meilleur
}

# Indice de la première colonne dont le nom correspond au motif (et pas au motif d'exclusion) ; -1 sinon
function Find-MesColonne {
    param([string[]]$Noms, [string]$Motif, [string]$Exclure)
    for ($i = 0; $i -lt $Noms.Length; $i++) {
        if (($Noms[$i] -match $Motif) -and ((-not $Exclure) -or ($Noms[$i] -notmatch $Exclure))) { return $i }
    }
    return -1
}

# Analyse du journal d'AMD Software : colonnes reconnues par leur nom, moyenne et 1 % bas. Ne lève pas d'exception.
function Get-MesAnalyseJournalAmd {
    param([string]$Fichier)
    $r = @{ Fichier = $Fichier; Reconnu = $false; EnTete = ''; Texte = ''; Moyenne = $null; Bas1 = $null }
    $lignes = $null
    try { $lignes = Read-MesLignesFichier -Chemin $Fichier } catch { $r.Texte = 'Lecture impossible : ' + $_.Exception.Message; return $r }
    if ($lignes.Count -lt 2) { $r.Texte = 'Le fichier ne contient pas de données (moins de deux lignes).'; return $r }
    # Ligne d'en-tête : parmi les 40 premières, celle qui nomme les fps ou les temps d'image, sinon la première ligne de texte à 3 champs ou plus
    $iEnTete = -1
    $sep = ','
    for ($i = 0; $i -lt [math]::Min(40, $lignes.Count); $i++) {
        $s = Get-MesSeparateur -Ligne $lignes[$i]
        if (($lignes[$i].Split([char]$s).Length -ge 3) -and ($lignes[$i] -match '[A-Za-z]')) {
            if ($iEnTete -lt 0) { $iEnTete = $i; $sep = $s }
            if ($lignes[$i] -match '(?i)fps|frame') { $iEnTete = $i; $sep = $s; break }
        }
    }
    if ($iEnTete -lt 0) {
        $r.EnTete = $lignes[0]
        $r.Texte = 'Format non reconnu : aucune ligne d''en-tête trouvée.'
        return $r
    }
    $r.EnTete = $lignes[$iEnTete]
    $noms = @($lignes[$iEnTete].Split([char]$sep) | ForEach-Object { $_.Trim().Trim('"').Trim() })
    $iFps = Find-MesColonne -Noms $noms -Motif '(?i)\bfps\b|frame ?rate|framerate|images par seconde|fr.quence d.images' -Exclure '(?i)99|1 ?%|0[.,]1|low|bas|min|max|time|temps'
    $iTemps = Find-MesColonne -Noms $noms -Motif '(?i)frame ?time|frametime|temps d.image|msbetweenpresents'
    $i99 = Find-MesColonne -Noms $noms -Motif '(?i)99'
    $iTemperatures = @(for ($i = 0; $i -lt $noms.Length; $i++) { if ($noms[$i] -match '(?i)temp') { $i } })
    $iPuissances = @(for ($i = 0; $i -lt $noms.Length; $i++) { if ($noms[$i] -match '(?i)power|puissance|\bTBP\b|watt') { $i } })
    if (($iFps -lt 0) -and ($iTemps -lt 0)) {
        $r.Texte = 'Colonnes non reconnues (aucune colonne de fps ni de temps d''image).'
        return $r
    }
    $indices = @(@($iFps, $iTemps, $i99) + $iTemperatures + $iPuissances | Where-Object { $_ -ge 0 } | Select-Object -Unique)
    $series = @{}
    foreach ($k in $indices) { $series[$k] = New-Object 'System.Collections.Generic.List[double]' }
    for ($i = $iEnTete + 1; $i -lt $lignes.Count; $i++) {
        if ([string]::IsNullOrWhiteSpace($lignes[$i])) { continue }
        $champs = $lignes[$i].Split([char]$sep)
        if ($champs.Length -lt [math]::Min(3, $noms.Length)) { continue }
        foreach ($k in $indices) {
            $v = [double]::NaN
            if ($k -lt $champs.Length) { $v = ConvertTo-MesNombre -Texte $champs[$k] }
            $series[$k].Add($v)
        }
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Fichier : ' + $Fichier)
    $reconnues = New-Object 'System.Collections.Generic.List[string]'
    if ($iFps -ge 0) { $reconnues.Add('images par seconde = « ' + $noms[$iFps] + ' »') }
    if ($iTemps -ge 0) { $reconnues.Add('temps d''image = « ' + $noms[$iTemps] + ' »') }
    if ($i99 -ge 0) { $reconnues.Add('99e centile = « ' + $noms[$i99] + ' »') }
    [void]$sb.AppendLine('Colonnes reconnues : ' + ($reconnues -join ' ; '))
    # Moyenne des fps : relevés à 0 (écrans de chargement, jeu en pause) ignorés
    if ($iFps -ge 0) {
        $positifs = New-Object 'System.Collections.Generic.List[double]'
        $zeros = 0
        foreach ($v in $series[$iFps]) { if ($v -gt 0) { $positifs.Add($v) } elseif ($v -eq 0) { $zeros++ } }
        $s = Get-MesStatistiques -Valeurs $positifs
        if ($s) {
            $r.Moyenne = $s.Moyenne
            [void]$sb.AppendLine(('Relevés : {0} (relevés à 0 ignorés : {1})' -f $s.N, $zeros))
            [void]$sb.AppendLine('Images par seconde moyennes : ' + (Format-MesAffichage $s.Moyenne))
            if ($iTemps -lt 0) {
                $r.Bas1 = Get-MesCentile -Trie $s.Trie -Pourcentage 1
                [void]$sb.AppendLine('1 % bas (approximation : 1er centile des relevés de fps) : ' + (Format-MesAffichage $r.Bas1))
            }
        } else { [void]$sb.AppendLine('Aucune valeur de fps exploitable.') }
    }
    if ($iTemps -ge 0) {
        $positifs = New-Object 'System.Collections.Generic.List[double]'
        foreach ($v in $series[$iTemps]) { if ($v -gt 0) { $positifs.Add($v) } }
        $s = Get-MesStatistiques -Valeurs $positifs
        if ($s) {
            $p99 = Get-MesCentile -Trie $s.Trie -Pourcentage 99
            if ($p99 -gt 0) { $r.Bas1 = 1000 / $p99 }
            if (($null -eq $r.Moyenne) -and ($s.Moyenne -gt 0)) { $r.Moyenne = 1000 / $s.Moyenne; [void]$sb.AppendLine('Images par seconde moyennes (1000 / temps d''image moyen) : ' + (Format-MesAffichage $r.Moyenne)) }
            [void]$sb.AppendLine('1 % bas (1000 / 99e centile des temps d''image, en ms) : ' + (Format-MesAffichage $r.Bas1))
        }
    }
    if ($i99 -ge 0) {
        $s = Get-MesStatistiques -Valeurs $series[$i99]
        if ($s) { [void]$sb.AppendLine('99e centile fourni par AMD Software (médiane des relevés) : ' + (Format-MesAffichage $s.Mediane)) }
    }
    foreach ($groupe in @(@('Températures', $iTemperatures), @('Puissances', $iPuissances))) {
        $parties = New-Object 'System.Collections.Generic.List[string]'
        foreach ($k in @($groupe[1])) {
            if ($k -eq $iFps -or $k -eq $iTemps -or $k -eq $i99) { continue }
            $s = Get-MesStatistiques -Valeurs $series[$k]
            if ($s) { $parties.Add(('{0} : {1} / {2}' -f $noms[$k], (Format-MesAffichage $s.Moyenne), (Format-MesAffichage $s.Max))) }
        }
        if ($parties.Count -gt 0) { [void]$sb.AppendLine($groupe[0] + ' (moyenne / maximum) : ' + ($parties -join ' ; ')) }
    }
    [void]$sb.AppendLine('Le journal d''AMD Software note une valeur par intervalle (0,25 à 5 s) : le 1 % bas en est une approximation.')
    $r.Reconnu = $true
    $r.Texte = $sb.ToString()
    return $r
}

# Analyse d'un CSV de PresentMon : colonne MsBetweenPresents (ou FrameTime), images du processus choisi
function Get-MesAnalysePresentMon {
    param([string]$Fichier, [string]$Processus)
    $r = @{ Fichier = $Fichier; Reconnu = $false; Texte = ''; Moyenne = $null; Bas1 = $null }
    $lignes = Read-MesLignesFichier -Chemin $Fichier
    if ($lignes.Count -lt 2) { $r.Texte = 'Aucune image capturée. Le jeu tournait-il, au premier plan, et le nom du processus est-il exact ?'; return $r }
    $noms = @($lignes[0].Split(',') | ForEach-Object { $_.Trim().Trim('"') })
    $iMs = [array]::IndexOf($noms, 'MsBetweenPresents')
    if ($iMs -lt 0) { $iMs = [array]::IndexOf($noms, 'FrameTime') }
    $iApp = [array]::IndexOf($noms, 'Application')
    if ($iMs -lt 0) { $r.Texte = 'Colonnes MsBetweenPresents et FrameTime absentes. En-tête : ' + $lignes[0]; return $r }
    $cible = ([string]$Processus).ToLowerInvariant()
    $tous = New-Object 'System.Collections.Generic.List[double]'
    $filtres = New-Object 'System.Collections.Generic.List[double]'
    for ($i = 1; $i -lt $lignes.Count; $i++) {
        $c = $lignes[$i].Split(',')
        if ($c.Length -le $iMs) { continue }
        $v = ConvertTo-MesNombre -Texte $c[$iMs]
        if ([double]::IsNaN($v) -or ($v -le 0)) { continue }
        $tous.Add($v)
        if (($iApp -ge 0) -and ($iApp -lt $c.Length) -and ($c[$iApp].Trim().Trim('"').ToLowerInvariant() -eq $cible)) { $filtres.Add($v) }
    }
    $serie = $filtres
    $note = ''
    if ($filtres.Count -eq 0) {
        $serie = $tous
        if ($tous.Count -gt 0) { $note = 'Aucune image attribuée à ' + $Processus + ' : toutes les images capturées sont prises en compte.' }
    }
    $s = Get-MesStatistiques -Valeurs $serie
    if (-not $s) { $r.Texte = 'Aucune image exploitable dans le fichier.'; return $r }
    $somme = [double]0
    foreach ($v in $serie) { $somme += $v }
    $p99 = Get-MesCentile -Trie $s.Trie -Pourcentage 99
    $r.Moyenne = 1000 / $s.Moyenne
    if ($p99 -gt 0) { $r.Bas1 = 1000 / $p99 }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Fichier : ' + $Fichier)
    [void]$sb.AppendLine(('Images analysées : {0} sur {1} de capture ; colonne {2}' -f $s.N, (Format-MesDuree ($somme / 1000)), $noms[$iMs]))
    if ($note) { [void]$sb.AppendLine($note) }
    [void]$sb.AppendLine('Images par seconde moyennes (1000 / temps moyen entre deux images) : ' + (Format-MesAffichage $r.Moyenne))
    [void]$sb.AppendLine('1 % bas (1000 / 99e centile du temps entre deux images) : ' + (Format-MesAffichage $r.Bas1))
    [void]$sb.AppendLine('Temps entre deux images : médiane ' + (Format-MesAffichage $s.Mediane 'N2') + ' ms ; maximum ' + (Format-MesAffichage $s.Max 'N1') + ' ms')
    $r.Reconnu = $true
    $r.Texte = $sb.ToString()
    return $r
}

# Tâche : lance PresentMon (déposé par l'utilisateur) pour une durée fixe, sans fenêtre, puis analyse le CSV
function Invoke-MesPresentMon {
    param([hashtable]$Entree)
    [void](New-Item -ItemType Directory -Path (Split-Path -Path $Entree.Fichier -Parent) -Force)
    $duree = [int]$Entree.Duree
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = [string]$Entree.Exe
    # Options vérifiées dans le README officiel de l'application console (26/11/2026)
    $info.Arguments = ('--process_name "{0}" --output_file "{1}" --timed {2} --terminate_after_timed --no_console_stats --stop_existing_session --session_name {3} --terminate_on_proc_exit' -f $Entree.Processus, $Entree.Fichier, $duree, $Entree.NomSession)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    Write-Log ('PresentMon : capture de {0} s sur {1}.' -f $duree, $Entree.Processus)
    $p = $null
    $force = $false
    $code = $null
    try {
        $p = [Diagnostics.Process]::Start($info)
        $limite = [DateTime]::Now.AddSeconds($duree + 90)
        # Attente par pas de 500 ms : le bouton « Annuler la tâche » reste efficace
        while (-not $p.WaitForExit(500)) {
            if ([DateTime]::Now -gt $limite) { Write-Log 'PresentMon ne s''est pas arrêté à temps : arrêt forcé.'; $force = $true; break }
        }
    } finally {
        if ($p) {
            try { if (-not $p.HasExited) { $p.Kill(); $force = $true; [void]$p.WaitForExit(5000) } } catch { }
            try { $code = $p.ExitCode } catch { }
            try { $p.Dispose() } catch { }
        }
        if ($force) {
            # Ferme la session de trace laissée ouverte par un arrêt forcé
            try {
                $arret = New-Object Diagnostics.ProcessStartInfo
                $arret.FileName = [string]$Entree.Exe
                $arret.Arguments = '--terminate_existing_session --session_name ' + $Entree.NomSession
                $arret.UseShellExecute = $false
                $arret.CreateNoWindow = $true
                $q = [Diagnostics.Process]::Start($arret)
                if ($q) { try { [void]$q.WaitForExit(10000) } finally { $q.Dispose() } }
            } catch { }
        }
    }
    if (-not [IO.File]::Exists($Entree.Fichier)) {
        $Sync.Resultat = @{ Reconnu = $false; Texte = ('PresentMon n''a produit aucun fichier (code de sortie : {0}). Vérifiez que le jeu tourne et que le nom du processus est exact.' -f $code); Moyenne = $null; Bas1 = $null }
        return
    }
    $Sync.Resultat = Get-MesAnalysePresentMon -Fichier $Entree.Fichier -Processus $Entree.Processus
}
# ---------- Diagnostic : rapports Windows, santé du SSD, TRIM, durée des démarrages ----------
# Tâche : rapport powercfg (batterie, énergie ou veille) enregistré dans C:\ProgramData\OptimiseurPC\rapports
function Invoke-DiagRapport {
    param([hashtable]$Entree)
    [void](New-Item -ItemType Directory -Path (Split-Path -Path $Entree.Fichier -Parent) -Force)
    $pc = Join-Path $env:SystemRoot 'System32\powercfg.exe'
    $arguments = @('/sleepstudy', '/output', [string]$Entree.Fichier)
    if ($Entree.Genre -eq 'batterie') { $arguments = @('/batteryreport', '/output', [string]$Entree.Fichier, '/duration', [string]$Entree.Duree) }
    elseif ($Entree.Genre -eq 'energie') { $arguments = @('/energy', '/output', [string]$Entree.Fichier, '/duration', [string]$Entree.Duree) }
    $ErrorActionPreference = 'Continue'
    $sortie = & $pc @arguments 2>&1
    $code = $LASTEXITCODE
    $texte = (@($sortie) | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    $Sync.Resultat = @{ Fichier = [string]$Entree.Fichier; Existe = [IO.File]::Exists([string]$Entree.Fichier); Code = $code; Sortie = $texte }
}

# Tâche : santé des disques physiques (Get-PhysicalDisk et Get-StorageReliabilityCounter)
function Get-DiagSanteSsd {
    $res = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
        $r = $null
        try { $r = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { Write-Log ('Santé du disque : compteurs illisibles pour ' + [string]$d.FriendlyName + '.') }
        $l = @{ Nom = [string]$d.FriendlyName; Type = [string]$d.MediaType; Bus = (Get-StoLibelleBus $d.BusType); Taille = [double]$d.Size; Sante = [string]$d.HealthStatus
                Usure = $null; Temperature = $null; TemperatureMax = $null; Heures = $null; ErreursLecture = $null; ErreursEcriture = $null }
        if ($r) {
            $l.Usure = $r.Wear
            $l.Temperature = $r.Temperature
            $l.TemperatureMax = $r.TemperatureMax
            $l.Heures = $r.PowerOnHours
            $l.ErreursLecture = $r.ReadErrorsUncorrected
            $l.ErreursEcriture = $r.WriteErrorsUncorrected
        }
        $res.Add($l)
    }
    $Sync.Resultat = $res.ToArray()
}

# TRIM : chiffres de « fsutil behavior query DisableDeleteNotify » (0 = TRIM actif) ; libellés traduits ignorés
function Get-DiagTrim {
    $fs = Join-Path $env:SystemRoot 'System32\fsutil.exe'
    $ErrorActionPreference = 'Continue'
    $sortie = @(& $fs behavior query DisableDeleteNotify 2>&1 | ForEach-Object { [string]$_ })
    $valeurs = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($l in $sortie) {
        $m = [regex]::Match($l, '(NTFS|ReFS)\D*?DisableDeleteNotify\s*=\s*(\d+)')
        if ($m.Success) { $valeurs.Add(@{ Fs = $m.Groups[1].Value; Valeur = [int]$m.Groups[2].Value }) }
    }
    if ($valeurs.Count -eq 0) {
        foreach ($l in $sortie) {
            $m = [regex]::Match($l, 'DisableDeleteNotify\s*=\s*(\d+)')
            if ($m.Success) { $valeurs.Add(@{ Fs = ''; Valeur = [int]$m.Groups[1].Value }) }
        }
    }
    return @{ Valeurs = $valeurs.ToArray(); Brut = ($sortie -join [Environment]::NewLine); Code = $LASTEXITCODE }
}

# Durée des derniers démarrages : événement 100 du journal Diagnostics-Performance (valeurs en ms, champs nommés)
function Get-DiagDemarrages {
    param([int]$Max = 10)
    $res = New-Object 'System.Collections.Generic.List[hashtable]'
    $evenements = @(Get-WinEvent -LogName $DiagJournalDemarrage -FilterXPath ('*[System[EventID={0}]]' -f $DiagIdDemarrage) -MaxEvents $Max -ErrorAction Stop)
    foreach ($ev in $evenements) {
        $donnees = @{}
        try {
            $x = [xml]$ev.ToXml()
            foreach ($d in @($x.Event.EventData.Data)) {
                $nom = [string]$d.GetAttribute('Name')
                if ($nom) { $donnees[$nom] = [string]$d.InnerText }
            }
        } catch { }
        $res.Add(@{ Date = $ev.TimeCreated; Total = (ConvertTo-MesNombre $donnees['BootTime']); Principal = (ConvertTo-MesNombre $donnees['MainPathBootTime']); Apres = (ConvertTo-MesNombre $donnees['BootPostBootTime']) })
    }
    return $res.ToArray()
}

# ---------- Chargeur et stockage ----------
# Libellé du type de bus d'un disque (code numérique STORAGE_BUS_TYPE ou texte déjà converti)
function Get-StoLibelleBus {
    param($Bus)
    if ($null -eq $Bus) { return '' }
    $codes = @{ 1 = 'SCSI'; 2 = 'ATAPI'; 3 = 'ATA'; 4 = '1394'; 5 = 'SSA'; 6 = 'Fibre Channel'; 7 = 'USB'; 8 = 'RAID'; 9 = 'iSCSI'; 10 = 'SAS'; 11 = 'SATA'; 12 = 'SD'; 13 = 'MMC'; 14 = 'Virtual'; 15 = 'File Backed Virtual'; 16 = 'Storage Spaces'; 17 = 'NVMe' }
    $n = 0
    if ([int]::TryParse([string]$Bus, [ref]$n)) {
        if ($codes.ContainsKey($n)) { return $codes[$n] }
        return ('code ' + $n)
    }
    return [string]$Bus
}

# Tâche : lecteurs (lettre, type, système de fichiers, taille, espace libre, bus) ; lecteurs réseau et optiques exclus
function Get-StoLecteurs {
    $bus = @{}
    try {
        foreach ($p in @(Get-Partition -ErrorAction Stop | Where-Object { $_.DriveLetter })) {
            try {
                $d = Get-Disk -Number $p.DiskNumber -ErrorAction Stop
                $bus[([string]$p.DriveLetter).ToUpperInvariant()] = @{ Bus = (Get-StoLibelleBus $d.BusType); Disque = [string]$d.FriendlyName }
            } catch { }
        }
    } catch { Write-Log ('Stockage : type de bus non lu (' + $_.Exception.Message + ').') }
    $res = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($dr in [IO.DriveInfo]::GetDrives()) {
        $type = [string]$dr.DriveType
        if (@('Network', 'CDRom', 'NoRootDirectory') -contains $type) { continue }
        $lettre = $dr.Name.Substring(0, 1).ToUpperInvariant()
        $l = @{ Lettre = $lettre; Pret = [bool]$dr.IsReady; TypeLecteur = $type; Fs = ''; Etiquette = ''; Taille = [double]0; Libre = [double]0; Bus = ''; Disque = '' }
        if ($bus.ContainsKey($lettre)) { $l.Bus = $bus[$lettre].Bus; $l.Disque = $bus[$lettre].Disque }
        if ($dr.IsReady) {
            try { $l.Fs = [string]$dr.DriveFormat; $l.Etiquette = [string]$dr.VolumeLabel; $l.Taille = [double]$dr.TotalSize; $l.Libre = [double]$dr.AvailableFreeSpace } catch { }
        }
        $res.Add($l)
    }
    $Sync.Resultat = $res.ToArray()
}

# État de Win32_Battery (repli si root\wmi ne répond pas) : BatteryStatus 2 = secteur, 1 = décharge
function Get-StoEtatWin32Batterie {
    param($Cim)
    $b = @(Get-MesInstancesCim -Cim $Cim -Requete 'SELECT BatteryStatus, EstimatedChargeRemaining FROM Win32_Battery')
    if ($b.Count -eq 0) { return $null }
    return @{ Statut = [int]$b[0].BatteryStatus; Pourcentage = [double]$b[0].EstimatedChargeRemaining }
}

# Tâche : relevé de la batterie toutes les 10 s pendant 3 min, puis verdict (décharge sur secteur, décharges brèves tolérées)
function Invoke-StoVerifChargeur {
    param([hashtable]$Entree)
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $intervalle = [math]::Max(1, [int]$Entree.Intervalle)
    $nombre = [int][math]::Floor([double]$Entree.Duree / $intervalle) + 1
    $releves = New-Object 'System.Collections.Generic.List[hashtable]'
    $cim = New-MesSessionCim
    try {
        for ($i = 0; $i -lt $nombre; $i++) {
            if ($i -gt 0) { Start-Sleep -Seconds $intervalle }
            $b = Get-MesEtatBatterie -Cim $cim
            $w = Get-StoEtatWin32Batterie -Cim $cim
            $releves.Add(@{ T = $i * $intervalle; B = $b; W = $w })
            if (($i -gt 0) -and ((($i * $intervalle) % 60) -eq 0)) { Write-Log ('Vérification du chargeur : {0} min écoulée(s).' -f (($i * $intervalle) / 60)) }
        }
    } finally { Remove-MesSessionCim -Cim $cim }
    # Comptes : secteur présent, décharge pendant que le secteur est présent
    $avecSecteur = 0
    $decharges = 0
    $charges = 0
    $sommeDecharge = [double]0
    $sommeCharge = [double]0
    $sourceRoot = $false
    foreach ($r in $releves) {
        $secteur = $false
        $decharge = $false
        if ($r.B) {
            $sourceRoot = $true
            $secteur = [bool]$r.B.Secteur
            $decharge = [bool]$r.B.Decharge -or ([double]$r.B.DechargeMw -gt 0)
            if ($decharge -and ([double]$r.B.DechargeMw -gt 0)) { $sommeDecharge += [double]$r.B.DechargeMw / 1000 }
            if ([double]$r.B.ChargeMw -gt 0) { $charges++; $sommeCharge += [double]$r.B.ChargeMw / 1000 }
        } elseif ($r.W) {
            $secteur = ($r.W.Statut -ne 1)
            $decharge = ($r.W.Statut -eq 1)
        } else { continue }
        if ($secteur) { $avecSecteur++; if ($decharge) { $decharges++ } }
    }
    $sansDonnees = @($releves | Where-Object { (-not $_.B) -and (-not $_.W) }).Count
    $premier = $null
    $dernier = $null
    foreach ($r in $releves) {
        if ($r.B -and (-not [double]::IsNaN([double]$r.B.CapaciteMwh))) {
            if ($null -eq $premier) { $premier = [double]$r.B.CapaciteMwh }
            $dernier = [double]$r.B.CapaciteMwh
        }
    }
    $variation = ''
    if (($null -ne $premier) -and ($null -ne $dernier)) { $variation = (' ; capacité restante : {0} mWh entre le premier et le dernier relevé' -f ($dernier - $premier).ToString('+0;-0;0', $ci)) }
    $niveau = 'ok'
    if ($sansDonnees -eq $releves.Count) {
        $niveau = 'info'
        $verdict = 'Aucune batterie lisible : vérification impossible sur cet appareil.'
    } elseif ($avecSecteur -lt ($releves.Count / 2)) {
        $niveau = 'info'
        $verdict = ('Le secteur n''est détecté que sur {0} relevé(s) sur {1} : branchez le chargeur pendant la partie, puis relancez la vérification.' -f $avecSecteur, $releves.Count)
    } elseif ($decharges -gt ($avecSecteur / 2)) {
        $niveau = 'alerte'
        $moyenne = ''
        if ($decharges -gt 0 -and $sommeDecharge -gt 0) { $moyenne = (' (décharge moyenne {0} W)' -f ($sommeDecharge / $decharges).ToString('0.0')) }
        $verdict = ('La batterie se décharge alors que le secteur est branché : {0} relevé(s) sur {1}{2}{3}. Le chargeur ou la station ne fournit pas assez : utilisez le chargeur 65 W d''origine ou une station USB-PD d''au moins 65 W, branchée sur le port prévu ; avec un chargeur plus puissant, vérifiez que le « Travel Mode » d''Armoury Crate SE (qui plafonne la charge à 65 W) est désactivé.' -f $decharges, $avecSecteur, $moyenne, $variation)
    } elseif ($decharges -gt 0) {
        $verdict = ('Le chargeur suffit : décharges brèves sur {0} relevé(s) sur {1}, tolérées (pointes de puissance de quelques secondes){2}.' -f $decharges, $avecSecteur, $variation)
    } elseif ($charges -gt 0) {
        $verdict = ('Le chargeur suffit : la batterie ne se décharge pas et se recharge (en moyenne {0} W){1}.' -f ($sommeCharge / $charges).ToString('0.0'), $variation)
    } else {
        $verdict = ('Le chargeur suffit : la batterie ne se décharge pas ; elle ne se recharge pas non plus (limite de charge atteinte ou passage direct du courant, probablement){0}.' -f $variation)
    }
    if (-not $sourceRoot) { $verdict += ' Mesure faite avec Win32_Battery (moins précise : pas de puissance).' }
    # Traces : relevés (CSV) et verdict (repris par le relevé technique)
    try {
        $dossier = Split-Path -Path $Entree.Journal -Parent
        [void](New-Item -ItemType Directory -Path $dossier -Force)
        $csv = New-Object System.Text.StringBuilder
        [void]$csv.AppendLine('Secondes,Secteur,EnCharge,EnDecharge,Charge_mW,Decharge_mW,Capacite_mWh,StatutWin32,Pourcentage')
        foreach ($r in $releves) {
            $champs = @([string]$r.T, '', '', '', '', '', '', '', '')
            if ($r.B) { $champs[1] = [string][int]$r.B.Secteur; $champs[2] = [string][int]$r.B.Charge; $champs[3] = [string][int]$r.B.Decharge; $champs[4] = Format-MesInvariant $r.B.ChargeMw; $champs[5] = Format-MesInvariant $r.B.DechargeMw; $champs[6] = Format-MesInvariant $r.B.CapaciteMwh }
            if ($r.W) { $champs[7] = [string]$r.W.Statut; $champs[8] = Format-MesInvariant $r.W.Pourcentage }
            [void]$csv.AppendLine(($champs -join ','))
        }
        $nom = 'chargeur_{0}.csv' -f (Get-Date).ToString('yyyy-MM-dd_HH-mm-ss', $ci)
        [IO.File]::WriteAllText((Join-Path $dossier $nom), $csv.ToString(), (New-Object Text.UTF8Encoding($false)))
        [IO.File]::AppendAllText($Entree.Journal, ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $ci) + ' - ' + $verdict + [Environment]::NewLine), [Text.Encoding]::UTF8)
    } catch { Write-Log ('Vérification du chargeur : trace non enregistrée (' + $_.Exception.Message + ').') }
    $Sync.Resultat = @{ Niveau = $niveau; Verdict = $verdict; Releves = $releves.Count }
}

# Tâche : test de débit séquentiel (fichier temporaire écrit puis relu sans cache, supprimé dans le bloc finally)
function Invoke-StoTestDebit {
    param([hashtable]$Entree)
    if (-not ('OptimiseurPC.StoDebit' -as [type])) { throw 'Le composant de mesure du débit n''a pas pu être compilé : test non disponible.' }
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $racine = ([string]$Entree.Lettre).Substring(0, 1).ToUpperInvariant() + ':\'
    $lecteur = New-Object IO.DriveInfo($racine)
    if (-not $lecteur.IsReady) { $Sync.Resultat = @{ Refus = ('Le lecteur {0} n''est pas prêt.' -f $racine) }; return }
    $besoin = ([double]$Entree.TailleMo + [double]$Entree.MargeMo) * 1MB
    if ([double]$lecteur.AvailableFreeSpace -lt $besoin) {
        $Sync.Resultat = @{ Refus = ('Espace libre insuffisant sur {0} : {1} disponibles, {2} nécessaires (fichier de test et marge de sécurité). Aucun fichier n''a été écrit.' -f $racine, (Format-Taille ([double]$lecteur.AvailableFreeSpace)), (Format-Taille $besoin)) }
        return
    }
    $chemin = Join-Path $racine ('OptimiseurPC_test_debit_{0}.tmp' -f [guid]::NewGuid().ToString('N').Substring(0, 8))
    $ecriture = [double]::NaN
    $lecture = [double]::NaN
    Write-Log ('Test de débit : écriture puis lecture de {0} Mo sur {1} (fichier temporaire {2}).' -f $Entree.TailleMo, $racine, $chemin)
    try {
        $ecriture = [OptimiseurPC.StoDebit]::Ecrire($chemin, [int]$Entree.TailleMo)
        $lecture = [OptimiseurPC.StoDebit]::Lire($chemin)
    } finally {
        # Appels .NET : ils s'exécutent même si l'utilisateur annule la tâche
        try { if ([IO.File]::Exists($chemin)) { [IO.File]::Delete($chemin) } } catch { }
        if ([IO.File]::Exists($chemin)) { Write-Log ('Fichier temporaire non supprimé : ' + $chemin + ' (supprimez-le à la main).') }
    }
    $ligne = ('{0} - {1} ({2}, {3}) : écriture {4} Mo/s ; lecture {5} Mo/s ; fichier de {6} Mo' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', $ci), $racine, $lecteur.DriveType, $lecteur.DriveFormat, $ecriture.ToString('0.0', $ci), $lecture.ToString('0.0', $ci), $Entree.TailleMo)
    try {
        [void](New-Item -ItemType Directory -Path (Split-Path -Path $Entree.Journal -Parent) -Force)
        [IO.File]::AppendAllText($Entree.Journal, $ligne + [Environment]::NewLine, [Text.Encoding]::UTF8)
    } catch { }
    $Sync.Resultat = @{ Lettre = $racine; Ecriture = $ecriture; Lecture = $lecture; Fs = [string]$lecteur.DriveFormat; TypeLecteur = [string]$lecteur.DriveType }
}
# ===== module reseau : codecommun =====
# ---------- Module Réseau : fonctions communes (interface et tâches de fond ; aucun accès à l'interface ici) ----------

# Texte d'un code Win32 rendu par l'API Wi-Fi
function Get-WifiTexteCode {
    param([int]$Code)
    switch ($Code) {
        0       { return 'réussi' }
        5       { return 'accès refusé' }
        50      { return 'non pris en charge' }
        87      { return 'non reconnu par cette version de Windows ou du pilote' }
        1062    { return 'service de configuration automatique WLAN arrêté' }
        5023    { return 'Wi-Fi non connecté' }
        -1      { return 'erreur inattendue' }
        -2      { return 'lecture native indisponible (compilation)' }
        -3      { return 'réponse de taille inattendue' }
        default { return ('code {0}' -f $Code) }
    }
}

# Norme Wi-Fi d'après DOT11_PHY_TYPE (valeurs vérifiées sur Microsoft Learn, 26/11/2026)
function Get-WifiNorme {
    param([int]$Phy)
    switch ($Phy) {
        4       { return '802.11a' }
        5       { return '802.11b' }
        6       { return '802.11g' }
        7       { return 'Wi-Fi 4 (802.11n)' }
        8       { return 'Wi-Fi 5 (802.11ac)' }
        9       { return '802.11ad' }
        10      { return 'Wi-Fi 6 ou 6E (802.11ax)' }
        11      { return 'Wi-Fi 7 (802.11be)' }
        default { return '' }
    }
}

# Bande déduite de la fréquence centrale (prioritaire) ou, à défaut, du canal et de la norme [déduction].
# Les numéros de canaux 6 GHz recouvrent ceux du 2,4 et du 5 GHz : le canal seul peut rester ambigu.
function Get-WifiBande {
    param([long]$FrequenceBrute = -1, [long]$Canal = -1, [int]$Phy = -1)
    $r = @{ Bande = ''; FrequenceMhz = -1; Source = ''; Note = '' }
    if ($FrequenceBrute -gt 0) {
        $f = [double]$FrequenceBrute
        # Le nom du champ indique des MHz, le texte de la documentation des kHz : les deux unités sont acceptées
        if ($f -gt 100000) { $f = $f / 1000 }
        $r.FrequenceMhz = [int][Math]::Round($f)
        if (($f -ge 2400) -and ($f -le 2500)) { $r.Bande = '2,4' }
        elseif (($f -ge 5150) -and ($f -le 5895)) { $r.Bande = '5' }
        elseif (($f -ge 5925) -and ($f -le 7125)) { $r.Bande = '6' }
        if ($r.Bande) { $r.Source = 'fréquence'; return $r }
    }
    if ($Canal -le 0) { return $r }
    $c = [int]$Canal
    # Normes antérieures au 802.11ax : jamais en 6 GHz ; 802.11b et g : uniquement en 2,4 GHz
    $avantAx = (($Phy -ge 1) -and ($Phy -le 9))
    $r.Source = 'canal'
    if ($c -le 14) {
        if ((($c % 4) -ne 1) -or $avantAx) { $r.Bande = '2,4' }
        else { $r.Note = ('canal {0} : 2,4 ou 6 GHz' -f $c) }
    } elseif ((($c % 2) -eq 0) -and ($c -ge 32) -and ($c -le 177)) {
        $r.Bande = '5'
    } elseif ((($c % 4) -eq 1) -and ($c -ge 149) -and ($c -le 177)) {
        if ($avantAx) { $r.Bande = '5' } else { $r.Note = ('canal {0} : 5 ou 6 GHz' -f $c) }
    } elseif ((($c % 4) -eq 1) -and ($c -le 233)) {
        $r.Bande = '6'
    } else {
        $r.Note = ('canal {0} non reconnu' -f $c)
    }
    return $r
}

# Copie les champs publics d'un objet C# dans une table de hachage (données simples pour $Sync)
function ConvertTo-WifiTable {
    param($Objet)
    $t = @{}
    if ($null -eq $Objet) { return $t }
    foreach ($champ in $Objet.GetType().GetFields()) { $t[$champ.Name] = $champ.GetValue($Objet) }
    return $t
}

# Carte réseau connectée : état numérique MediaConnectState (1 = connectée), sinon propriété Status
function Test-ResAdaptateurConnecte {
    param($Adaptateur)
    $etat = $null
    try { $etat = $Adaptateur.MediaConnectState } catch { }
    if ($null -ne $etat) {
        try { return ([int]$etat -eq 1) } catch { }
    }
    return ([string]$Adaptateur.Status -eq 'Up')
}

# Type de support physique (NdisPhysicalMedium : 9 = Wi-Fi natif 802.11, 14 = Ethernet 802.3 ; Microsoft Learn)
function Get-ResSupport {
    param($Adaptateur)
    try { return [int]$Adaptateur.NdisPhysicalMedium } catch { }
    $texte = [string]$Adaptateur.PhysicalMediaType
    if ($texte -match '802\.11') { return 9 }
    if ($texte -match '802\.3') { return 14 }
    return -1
}

# Route IPv4 par défaut (métrique la plus basse) : passerelle (box) et interface utilisée
function Get-ResRouteParDefaut {
    $res = @{ Passerelle = ''; Interface = ''; Index = -1 }
    try {
        $routes = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop | Where-Object { $_.NextHop -and ([string]$_.NextHop -ne '0.0.0.0') })
        $meilleure = $routes | Sort-Object -Property @{ Expression = {
            $mi = $_.InterfaceMetric
            if ($null -eq $mi) { $mi = $_.ifMetric }
            [int]$_.RouteMetric + [int]$mi
        } } | Select-Object -First 1
        if ($meilleure) {
            $res.Passerelle = [string]$meilleure.NextHop
            $res.Interface = [string]$meilleure.InterfaceAlias
            $res.Index = [int]$meilleure.InterfaceIndex
        }
    } catch { }
    if (-not $res.Passerelle) {
        # Repli .NET (indépendant du module NetTCPIP)
        try {
            foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
                if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
                foreach ($gw in $ni.GetIPProperties().GatewayAddresses) {
                    $adresse = $gw.Address
                    if (($adresse.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) -and ([string]$adresse -ne '0.0.0.0')) {
                        $res.Passerelle = [string]$adresse
                        $res.Interface = [string]$ni.Name
                        return $res
                    }
                }
            }
        } catch { }
    }
    return $res
}

# Mode d'économie d'énergie de la carte Wi-Fi dans le plan actif : API powrprof (valeurs numériques) ; repli :
# powercfg /query, dont on ne lit que les deux valeurs hexadécimales « 0x… » (secteur puis batterie), jamais les libellés.
function Get-WifiAlimentationValeurs {
    param([string]$SousGroupe, [string]$Reglage)
    $res = @{ Code = -1; Schema = ''; Secteur = -1; Batterie = -1; Source = ''; Message = '' }
    $type = 'OptimiseurPC.WifiAlimentation' -as [type]
    if ($type) {
        try {
            $v = $type::Lire($SousGroupe, $Reglage)
            $res.Code = [int]$v.Code; $res.Schema = [string]$v.Schema; $res.Secteur = [long]$v.Secteur
            $res.Batterie = [long]$v.Batterie; $res.Message = [string]$v.Message; $res.Source = 'API'
            if ($res.Code -eq 0) { return $res }
        } catch { $res.Message = $_.Exception.Message }
    }
    try {
        $sortie = @(& powercfg.exe /query SCHEME_CURRENT $SousGroupe $Reglage 2>&1)
        if ($LASTEXITCODE -eq 0) {
            $valeurs = @([regex]::Matches(($sortie -join "`n"), '0x([0-9a-fA-F]{8})') | ForEach-Object { [Convert]::ToInt64($_.Groups[1].Value, 16) })
            if ($valeurs.Count -ge 2) {
                $res.Secteur = $valeurs[0]; $res.Batterie = $valeurs[1]; $res.Code = 0; $res.Source = 'powercfg'
                $m = [regex]::Match(($sortie -join "`n"), '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
                if ((-not $res.Schema) -and $m.Success) { $res.Schema = $m.Value }
            }
        }
    } catch { }
    return $res
}

# Lecture complète, en lecture seule : API Wi-Fi native, cartes physiques, pilotes MediaTek, propriétés avancées
# de la carte Wi-Fi, route par défaut, service de géolocalisation. Aucune écriture.
function Get-WifiEtat {
    $r = @{ Date = (Get-Date).ToString('dd/MM/yyyy HH:mm'); ApiCode = -2; ApiMessage = ''; Interfaces = @(); Adaptateurs = @()
            Pilotes = @(); ErreurPilotes = ''; ErreurAdaptateurs = ''; Proprietes = @(); NomWifi = ''; ErreurProprietes = ''
            Route = $null; Geolocalisation = '' }
    # 1. API Wi-Fi native (wlanapi.dll)
    $type = 'OptimiseurPC.WifiNatif' -as [type]
    if ($type) {
        try {
            $l = $type::Lire()
            $r.ApiCode = [int]$l.Code
            $r.ApiMessage = [string]$l.Message
            $r.Interfaces = @(foreach ($w in $l.Interfaces) { ConvertTo-WifiTable $w })
        } catch { $r.ApiCode = -1; $r.ApiMessage = $_.Exception.Message }
    }
    # 2. Cartes réseau physiques (module NetAdapter)
    try {
        foreach ($a in @(Get-NetAdapter -Physical -ErrorAction Stop)) {
            $r.Adaptateurs += @{
                Nom = [string]$a.Name; Description = [string]$a.InterfaceDescription
                Guid = ([string]$a.InterfaceGuid).Trim('{', '}').ToLowerInvariant()
                Support = (Get-ResSupport $a); Connecte = (Test-ResAdaptateurConnecte $a)
                Reception = [double]$a.ReceiveLinkSpeed; Emission = [double]$a.TransmitLinkSpeed
                Pilote = [string]$a.DriverVersionString; DatePilote = [string]$a.DriverDate; Fournisseur = [string]$a.DriverProvider
                Index = [int]$a.InterfaceIndex; CaseEconomie = ''
            }
        }
    } catch { $r.ErreurAdaptateurs = $_.Exception.Message }
    # Carte Wi-Fi : celle dont le GUID correspond à l'interface connectée de l'API, sinon la première carte 802.11
    $wifi = $null
    $connectee = @($r.Interfaces | Where-Object { $_.EtatInterface -eq 1 }) | Select-Object -First 1
    if ($connectee) { $wifi = @($r.Adaptateurs | Where-Object { $_.Guid -eq ([string]$connectee.Guid).ToLowerInvariant() }) | Select-Object -First 1 }
    if (-not $wifi) { $wifi = @($r.Adaptateurs | Where-Object { $_.Support -eq 9 }) | Select-Object -First 1 }
    if ($wifi) {
        $r.NomWifi = $wifi.Nom
        # Case « Autoriser l'ordinateur à éteindre ce périphérique » : lecture seule
        try { $wifi.CaseEconomie = [string](Get-NetAdapterPowerManagement -Name $wifi.Nom -ErrorAction Stop).AllowComputerToTurnOffDevice } catch { }
        # Propriétés avancées : mot-clé de registre et valeurs brutes (indépendants de la langue)
        try {
            $r.Proprietes = @(Get-NetAdapterAdvancedProperty -Name $wifi.Nom -ErrorAction Stop | ForEach-Object {
                @{ Nom = [string]$_.DisplayName; Valeur = [string]$_.DisplayValue; MotCle = [string]$_.RegistryKeyword
                   ValeurRegistre = @($_.RegistryValue | ForEach-Object { [string]$_ })
                   Affichages = @($_.ValidDisplayValues | ForEach-Object { [string]$_ })
                   ValeursRegistre = @($_.ValidRegistryValues | ForEach-Object { [string]$_ }) }
            })
        } catch { $r.ErreurProprietes = $_.Exception.Message }
    }
    # 3. Pilotes MediaTek (Wi-Fi et Bluetooth) : version et date
    try {
        $r.Pilotes = @(Get-CimInstance -ClassName Win32_PnPSignedDriver -Filter "DeviceClass='NET' OR DeviceClass='BLUETOOTH'" -ErrorAction Stop |
            Where-Object { ([string]$_.Manufacturer + ' ' + [string]$_.DeviceName + ' ' + [string]$_.DriverProviderName) -match '(?i)MediaTek|MT79' } |
            ForEach-Object {
                $date = ''
                try { $date = ([datetime]$_.DriverDate).ToString('dd/MM/yyyy') } catch { }
                @{ Nom = [string]$_.DeviceName; Classe = [string]$_.DeviceClass; Version = [string]$_.DriverVersion; Date = $date }
            })
    } catch { $r.ErreurPilotes = $_.Exception.Message }
    # 4. Route par défaut (Ethernet ou Wi-Fi)
    $r.Route = Get-ResRouteParDefaut
    # 5. Service de géolocalisation (sa désactivation pourrait empêcher la lecture du Wi-Fi : non documenté)
    try { $r.Geolocalisation = [string](Get-Service -Name 'lfsvc' -ErrorAction Stop).StartType } catch { }
    return $r
}

# Écrit la bande préférée de la carte Wi-Fi (mot-clé de registre) après sauvegarde de la valeur d'origine.
# La première valeur d'origine est conservée : un second réglage n'écrase pas la sauvegarde.
function Set-WifiBandePreferee {
    param([string]$Nom, [string]$MotCle, [string]$Valeur, [string]$Fichier)
    $p = Get-NetAdapterAdvancedProperty -Name $Nom -RegistryKeyword $MotCle -ErrorAction Stop
    if (-not (Test-Path -LiteralPath $Fichier)) {
        $dossier = Split-Path -Path $Fichier -Parent
        if (-not (Test-Path -LiteralPath $dossier)) { New-Item -ItemType Directory -Path $dossier -Force | Out-Null }
        $sauvegarde = @{ Adaptateur = $Nom; Description = [string]$p.InterfaceDescription; MotCle = $MotCle; Libelle = [string]$p.DisplayName
                         Valeur = @($p.RegistryValue | ForEach-Object { [string]$_ }); Affichage = [string]$p.DisplayValue; Date = (Get-Date).ToString('s') }
        [IO.File]::WriteAllText($Fichier, ($sauvegarde | ConvertTo-Json -Depth 6), [Text.Encoding]::UTF8)
        Write-Log ('Bande préférée : valeur d''origine sauvegardée ({0} = {1}) dans {2}' -f $MotCle, [string]$p.DisplayValue, $Fichier)
    }
    Set-NetAdapterAdvancedProperty -Name $Nom -RegistryKeyword $MotCle -RegistryValue $Valeur -ErrorAction Stop
    $apres = Get-NetAdapterAdvancedProperty -Name $Nom -RegistryKeyword $MotCle -ErrorAction SilentlyContinue
    Write-Log ('Bande préférée réglée : {0} = {1} (carte « {2} », redémarrée par Windows : coupure de quelques secondes).' -f $MotCle, [string]$apres.DisplayValue, $Nom)
}

# Rétablit la bande préférée sauvegardée puis supprime la sauvegarde
function Restore-WifiBandePreferee {
    param([string]$Fichier)
    if (-not (Test-Path -LiteralPath $Fichier)) { Write-Log 'Bande préférée : aucune sauvegarde à rétablir.'; return }
    $s = $null
    foreach ($o in (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8 | ConvertFrom-Json)) { $s = $o }
    if ((-not $s) -or (-not $s.MotCle) -or (-not $s.Adaptateur)) { throw "Sauvegarde de la bande préférée illisible : $Fichier" }
    $valeur = @($s.Valeur | ForEach-Object { [string]$_ })
    $nom = [string]$s.Adaptateur
    # La carte a pu être renommée : on la retrouve par sa description
    if (-not (Get-NetAdapter -Name $nom -ErrorAction SilentlyContinue)) {
        $a = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { [string]$_.InterfaceDescription -eq [string]$s.Description }) | Select-Object -First 1
        if ($a) { $nom = [string]$a.Name }
    }
    Set-NetAdapterAdvancedProperty -Name $nom -RegistryKeyword ([string]$s.MotCle) -RegistryValue $valeur -ErrorAction Stop
    Remove-Item -LiteralPath $Fichier -Force -ErrorAction SilentlyContinue
    Write-Log ('Bande préférée : valeur d''origine rétablie ({0} = {1}, carte « {2} »).' -f [string]$s.MotCle, [string]$s.Affichage, $nom)
}

# Une requête d'écho : temps aller-retour en ms, ou -1 si pas de réponse (statut numérique, pas de texte traduit)
function Send-ResEcho {
    param($Ping, [string]$Cible, [int]$DelaiMs)
    try {
        $rep = $Ping.Send($Cible, $DelaiMs)
        if ($rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { return [double]$rep.RoundtripTime }
    } catch { }
    return -1
}

# Centile par la méthode du rang le plus proche, sur un tableau déjà trié
function Get-ResCentile {
    param([double[]]$Tri, [double]$P)
    if ($Tri.Count -eq 0) { return $null }
    $rang = [int][Math]::Ceiling($P / 100 * $Tri.Count) - 1
    if ($rang -lt 0) { $rang = 0 }
    if ($rang -ge $Tri.Count) { $rang = $Tri.Count - 1 }
    return $Tri[$rang]
}

# Statistiques d'une série de mesures (-1 = perte) : pertes, médiane, 95e centile, maximum, gigue, pics et périodicité
function Get-ResStatistiques {
    param([object[]]$Mesures, [object[]]$Instants, [double]$EcartPicMs = 20)
    $s = @{ Envoyes = 0; Recus = 0; PertesPct = 0.0; Mediane = $null; P95 = $null; Max = $null; Moyenne = $null; Gigue = $null; SeuilPic = $null; Pics = 0; Periode = $null }
    $s.Envoyes = @($Mesures).Count
    $ok = @($Mesures | Where-Object { $_ -ge 0 } | ForEach-Object { [double]$_ })
    $s.Recus = $ok.Count
    if ($s.Envoyes -gt 0) { $s.PertesPct = 100.0 * ($s.Envoyes - $s.Recus) / $s.Envoyes }
    if ($ok.Count -eq 0) { return $s }
    $tri = [double[]]@($ok | Sort-Object)
    $s.Mediane = Get-ResCentile -Tri $tri -P 50
    $s.P95 = Get-ResCentile -Tri $tri -P 95
    $s.Max = $tri[$tri.Count - 1]
    $s.Moyenne = ($ok | Measure-Object -Average).Average
    # Gigue : moyenne des écarts absolus entre deux réponses successives [déduction]
    $somme = 0.0; $n = 0; $precedent = $null
    foreach ($m in $Mesures) {
        if ($m -lt 0) { continue }
        if ($null -ne $precedent) { $somme += [Math]::Abs([double]$m - $precedent); $n++ }
        $precedent = [double]$m
    }
    if ($n -gt 0) { $s.Gigue = $somme / $n }
    # Pics : réponses au-delà de la médiane + écart ; ceux à moins d'une seconde d'intervalle forment un seul épisode
    $s.SeuilPic = $s.Mediane + $EcartPicMs
    $episodes = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt @($Mesures).Count; $i++) {
        if ([double]$Mesures[$i] -ge $s.SeuilPic) {
            $s.Pics++
            $t = [double]$Instants[$i]
            if (($episodes.Count -eq 0) -or (($t - [double]$episodes[$episodes.Count - 1]) -gt 1.0)) { [void]$episodes.Add($t) }
        }
    }
    # Pics réguliers (au moins 4 épisodes à intervalles proches) : piste d'un balayage Wi-Fi en arrière-plan [déduction]
    if ($episodes.Count -ge 4) {
        $ecarts = New-Object System.Collections.ArrayList
        for ($k = 1; $k -lt $episodes.Count; $k++) { [void]$ecarts.Add([double]$episodes[$k] - [double]$episodes[$k - 1]) }
        $moy = ($ecarts | Measure-Object -Average).Average
        $variance = 0.0
        foreach ($e in $ecarts) { $variance += ($e - $moy) * ($e - $moy) }
        $ecartType = [Math]::Sqrt($variance / $ecarts.Count)
        if (($moy -ge 2) -and ($moy -le 120) -and (($ecartType / $moy) -le 0.25)) { $s.Periode = $moy }
    }
    return $s
}

# Ligne de résultat lisible pour une cible
function Format-ResStats {
    param([string]$Nom, [hashtable]$S)
    if ($S.Envoyes -eq 0) { return ('{0} : non mesuré.' -f $Nom) }
    if ($S.Recus -eq 0) { return ('{0} : aucune réponse sur {1} requêtes (l''écho est peut-être bloqué par l''équipement).' -f $Nom, $S.Envoyes) }
    $modele = '{0} : {1} requêtes, pertes {2:N1} % ; latence médiane {3:N0} ms, 95e centile {4:N0} ms, maximum {5:N0} ms ; gigue {6:N1} ms ; pics (au-delà de {7:N0} ms) : {8}'
    return ($modele -f $Nom, $S.Envoyes, $S.PertesPct, $S.Mediane, $S.P95, $S.Max, $S.Gigue, $S.SeuilPic, $S.Pics)
}

# Test de connexion : latence, gigue et pertes vers la box (passerelle) et vers un hôte Internet, en alternance.
# Arrêt propre possible par $Sync.ResArretTest ; l'objet Ping est libéré dans tous les cas (bloc finally).
function Measure-ResConnexion {
    param([int]$DureeSecondes = 60, [int]$PeriodeMs = 200, [int]$DelaiMaxMs = 1000, [string[]]$CiblesInternet = @('1.1.1.1'), [hashtable]$Seuils)
    if (-not $Seuils) { $Seuils = @{ PasserelleMedianeMs = 5; PasserellePicMs = 20; InternetPertesPct = 1; InternetGigueMs = 5; EcartPicMs = 20 } }
    $res = @{ Date = (Get-Date).ToString('dd/MM/yyyy HH:mm'); Passerelle = ''; Interface = ''; Cible = ''; Interrompu = $false
              StatsPasserelle = $null; StatsInternet = $null; Niveau = 0; Lignes = @(); Resume = '' }
    $route = Get-ResRouteParDefaut
    $res.Passerelle = $route.Passerelle
    $res.Interface = $route.Interface
    $ping = New-Object System.Net.NetworkInformation.Ping
    $mesP = New-Object System.Collections.ArrayList; $tP = New-Object System.Collections.ArrayList
    $mesI = New-Object System.Collections.ArrayList; $tI = New-Object System.Collections.ArrayList
    try {
        # Cible Internet : la première adresse de la liste qui répond
        foreach ($c in $CiblesInternet) {
            $repond = $false
            for ($essai = 0; $essai -lt 3; $essai++) { if ((Send-ResEcho -Ping $ping -Cible $c -DelaiMs $DelaiMaxMs) -ge 0) { $repond = $true; break } }
            if ($repond) { $res.Cible = $c; break }
        }
        if ((-not $res.Passerelle) -and (-not $res.Cible)) { Write-Log 'Test de connexion : ni passerelle ni hôte Internet joignable.' }
        Write-Log ('Test de connexion : passerelle {0}, hôte Internet {1}, {2} s.' -f $(if ($res.Passerelle) { $res.Passerelle } else { 'introuvable' }), $(if ($res.Cible) { $res.Cible } else { 'sans réponse' }), $DureeSecondes)
        $chrono = [Diagnostics.Stopwatch]::StartNew()
        $finMs = [double]$DureeSecondes * 1000
        $prochainPoint = 10000
        while ($chrono.ElapsedMilliseconds -lt $finMs) {
            if ($Sync.ResArretTest) { $res.Interrompu = $true; break }
            $debut = $chrono.ElapsedMilliseconds
            if ($res.Passerelle) {
                [void]$mesP.Add((Send-ResEcho -Ping $ping -Cible $res.Passerelle -DelaiMs $DelaiMaxMs)); [void]$tP.Add($debut / 1000.0)
            }
            if ($res.Cible) {
                $t2 = $chrono.ElapsedMilliseconds
                [void]$mesI.Add((Send-ResEcho -Ping $ping -Cible $res.Cible -DelaiMs $DelaiMaxMs)); [void]$tI.Add($t2 / 1000.0)
            }
            if ((-not $res.Passerelle) -and (-not $res.Cible)) { break }
            if ($chrono.ElapsedMilliseconds -ge $prochainPoint) {
                Write-Log ('Test de connexion : {0} s sur {1}...' -f [int]($chrono.ElapsedMilliseconds / 1000), $DureeSecondes)
                $prochainPoint += 10000
            }
            $reste = $PeriodeMs - ($chrono.ElapsedMilliseconds - $debut)
            if ($reste -gt 0) { Start-Sleep -Milliseconds ([int]$reste) }
        }
    } finally {
        $ping.Dispose()
    }
    $ecart = 20.0
    if ($Seuils -and $Seuils.EcartPicMs) { $ecart = [double]$Seuils.EcartPicMs }
    $sp = Get-ResStatistiques -Mesures $mesP.ToArray() -Instants $tP.ToArray() -EcartPicMs $ecart
    $si = Get-ResStatistiques -Mesures $mesI.ToArray() -Instants $tI.ToArray() -EcartPicMs $ecart
    $res.StatsPasserelle = $sp
    $res.StatsInternet = $si
    # Interprétation avec les seuils indicatifs (0 = bon, 1 = à voir, 2 = à corriger)
    $niveau = 0
    $avis = New-Object System.Collections.ArrayList
    if ($sp.Recus -gt 0) {
        if ($sp.PertesPct -gt 1) { $niveau = 2; [void]$avis.Add(('Box : {0:N1} % de pertes : liaison Wi-Fi instable (distance, obstacles, 2,4 GHz, interférences).' -f $sp.PertesPct)) }
        elseif ($sp.PertesPct -gt 0) { if ($niveau -lt 1) { $niveau = 1 }; [void]$avis.Add(('Box : {0:N1} % de pertes (le rapport vise zéro perte en Wi-Fi).' -f $sp.PertesPct)) }
        if ($sp.Mediane -ge $Seuils.PasserelleMedianeMs) { if ($niveau -lt 1) { $niveau = 1 }; [void]$avis.Add(('Box : latence médiane de {0:N0} ms (repère : moins de {1} ms en Wi-Fi).' -f $sp.Mediane, $Seuils.PasserelleMedianeMs)) }
        if ($sp.P95 -ge $Seuils.PasserellePicMs) { if ($niveau -lt 1) { $niveau = 1 }; [void]$avis.Add(('Box : pics fréquents (95e centile {0:N0} ms ; repère : pics rares, sous {1} ms).' -f $sp.P95, $Seuils.PasserellePicMs)) }
    } elseif ($res.Passerelle) {
        if ($niveau -lt 1) { $niveau = 1 }
        [void]$avis.Add('Box : aucune réponse à l''écho. Certaines box ne répondent pas ou répondent lentement sous charge : jugez plutôt la ligne Internet.')
    }
    if ($si.Recus -gt 0) {
        if ($si.PertesPct -ge $Seuils.InternetPertesPct) { $niveau = 2; [void]$avis.Add(('Internet : {0:N1} % de pertes (repère : moins de {1} %).' -f $si.PertesPct, $Seuils.InternetPertesPct)) }
        if ($si.Gigue -ge $Seuils.InternetGigueMs) { if ($niveau -lt 1) { $niveau = 1 }; [void]$avis.Add(('Internet : gigue de {0:N1} ms (repère : moins de {1} ms).' -f $si.Gigue, $Seuils.InternetGigueMs)) }
    } else {
        $niveau = 2
        [void]$avis.Add('Internet : aucune réponse des hôtes essayés. Vérifiez la connexion (ou un pare-feu qui bloque l''écho).')
    }
    foreach ($st in @($sp, $si)) {
        if ($st.Periode) {
            if ($niveau -lt 1) { $niveau = 1 }
            [void]$avis.Add(('Pics réguliers environ toutes les {0:N0} s : piste possible d''un balayage Wi-Fi en arrière-plan [déduction]. Essayez le mode flux (onglet Optimiser le Wi-Fi) puis refaites le test.' -f $st.Periode))
            break
        }
    }
    $res.Niveau = $niveau
    $lignes = New-Object System.Collections.ArrayList
    $entete = 'Test de connexion du {0} ({1} s, une requête par cible toutes les {2} ms)' -f $res.Date, $DureeSecondes, $PeriodeMs
    if ($res.Interrompu) { $entete += ' : interrompu avant la fin' }
    [void]$lignes.Add($entete)
    if ($res.Interface) { [void]$lignes.Add(('Liaison utilisée (route par défaut) : « {0} »' -f $res.Interface)) }
    [void]$lignes.Add((Format-ResStats -Nom ('Box (passerelle {0})' -f $res.Passerelle) -S $sp))
    [void]$lignes.Add((Format-ResStats -Nom ('Internet ({0})' -f $res.Cible) -S $si))
    [void]$lignes.Add('')
    if ($avis.Count -eq 0) { [void]$lignes.Add('Interprétation : aucun seuil dépassé. Connexion adaptée au jeu en nuage et à la lecture à distance, côté latence, gigue et pertes.') }
    else { [void]$lignes.Add('Interprétation :'); foreach ($a in $avis) { [void]$lignes.Add('- ' + $a) } }
    [void]$lignes.Add('Seuils indicatifs du rapport de recherche [déduction] : Microsoft ne publie pas de seuil de latence, de gigue ni de pertes.')
    [void]$lignes.Add('Débit : non mesuré ici. Microsoft demande au moins 20 Mbit/s pour le jeu en nuage et 10 Mbit/s pour la lecture à distance ; le flux 1440p monte jusqu''à 27 Mbit/s (presse). Utilisez Fast.com ou Speedtest.')
    $res.Lignes = @($lignes.ToArray())
    $res.Resume = ('box : médiane {0} ms, pertes {1:N1} % ; Internet : médiane {2} ms, gigue {3:N1} ms, pertes {4:N1} %' -f $sp.Mediane, $sp.PertesPct, $si.Mediane, $si.Gigue, $si.PertesPct)
    Write-Log ('Test de connexion : ' + $res.Resume)
    foreach ($a in $avis) { Write-Log ('Test de connexion : ' + $a) }
    return $res
}

# Avant une session de streaming : contrôle en lecture seule du trafic de fond. Rien n'est arrêté.
function Get-ResTraficFond {
    param([int]$DureeSecondes = 5)
    $r = @{ Do = $null; DoDetail = ''; DoErreur = ''; Bits = $null; BitsDetail = ''; BitsErreur = ''; Mbps = $null; DureeS = $DureeSecondes
            TraficErreur = ''; Lanceurs = @() }
    # 1. Optimisation de la distribution : téléchargements de Windows Update et du Microsoft Store (statut à valider)
    try {
        $taches = @(Get-DeliveryOptimizationStatus -ErrorAction Stop)
        $actives = @($taches | Where-Object { [string]$_.Status -match '(?i)download' })
        $r.Do = $actives.Count
        if ($actives.Count -gt 0) {
            $total = 0.0; $faits = 0.0
            foreach ($t in $actives) { $total += [double]$t.FileSize; $faits += [double]$t.TotalBytesDownloaded }
            $r.DoDetail = ('{0} téléchargement(s), {1} reçus sur {2}' -f $actives.Count, (Format-Taille $faits), (Format-Taille $total))
        }
    } catch { $r.DoErreur = $_.Exception.Message }
    # 2. Transferts BITS en cours, tous comptes (droits administrateur)
    try {
        Import-Module BitsTransfer -ErrorAction Stop
        $jobs = @(Get-BitsTransfer -AllUsers -ErrorAction Stop | Where-Object { @('Transferring', 'Connecting') -contains [string]$_.JobState })
        $r.Bits = $jobs.Count
        if ($jobs.Count -gt 0) { $r.BitsDetail = (@($jobs | Select-Object -First 5 | ForEach-Object { [string]$_.DisplayName }) -join ', ') }
    } catch { $r.BitsErreur = $_.Exception.Message }
    # 3. Débit reçu par les cartes physiques connectées (compteurs numériques, indépendants de la langue)
    try {
        $noms = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { Test-ResAdaptateurConnecte $_ } | ForEach-Object { [string]$_.Name })
        if ($noms.Count -gt 0) {
            $avant = @{}
            foreach ($st in @(Get-NetAdapterStatistics -Name $noms -ErrorAction Stop)) { $avant[[string]$st.Name] = [double]$st.ReceivedBytes }
            $chrono = [Diagnostics.Stopwatch]::StartNew()
            Start-Sleep -Seconds $DureeSecondes
            $recus = 0.0
            foreach ($st in @(Get-NetAdapterStatistics -Name $noms -ErrorAction Stop)) {
                if ($avant.ContainsKey([string]$st.Name)) { $recus += [double]$st.ReceivedBytes - $avant[[string]$st.Name] }
            }
            $r.Mbps = ($recus * 8 / 1000000) / [Math]::Max(0.5, $chrono.Elapsed.TotalSeconds)
        }
    } catch { $r.TraficErreur = $_.Exception.Message }
    # 4. Lanceurs ouverts (information : un lanceur ouvert peut télécharger une mise à jour) ; noms à valider
    $connus = [ordered]@{ 'steam' = 'Steam'; 'XboxPcApp' = 'application Xbox'; 'EpicGamesLauncher' = 'Epic Games Launcher'; 'EADesktop' = 'EA app'
                          'upc' = 'Ubisoft Connect'; 'Battle.net' = 'Battle.net'; 'GalaxyClient' = 'GOG Galaxy' }
    foreach ($nomProcessus in $connus.Keys) {
        if (Get-Process -Name $nomProcessus -ErrorAction SilentlyContinue) { $r.Lanceurs += $connus[$nomProcessus] }
    }
    return $r
}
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
# ===== module jeux : donnees =====
# ----- Données des jeux : priorités, sources générales, base de fiches -----
$script:PrioriteParDefaut = 'Graphismes'
$script:Priorites = [ordered]@{
    'Graphismes' = @{ Libelle = 'Graphismes hauts, 30 fps minimum (secteur)'
                      Adaptation = @()
                      Methode = @(
        '1. Vérifier que le profil 1 (35 W) est actif et la console branchée.',
        '2. Mise à l''échelle : de Qualité à Équilibré.',
        '3. Baisser d''abord ombres, volumétrie (brouillard, nuages), réflexions, puis désactiver le ray tracing.',
        '4. Textures en dernier : 8 Go de mémoire vidéo suffisent pour des textures élevées dans la plupart des jeux.',
        '5. Garder le plafond à 30 fps : une cadence régulière est plus agréable qu''une fréquence qui oscille.'
    )
                      Generique = @{ Mode = 'Profil 1 « Turbo longue session » : 35 W d''usine (55/45/35 W) + ventilation renforcée'; Vram = '8 Go (défaut)'; Resolution = '1920x1080'; Upscaler = 'Celle du jeu : FSR 3 Qualité (pilote stable) ; option : FSR 4.1 Qualité avec le pilote en préversion si le jeu gère FSR 3.1 ou plus ; RSR désactivé'; Preset = 'Élevé ; textures Élevé ou Ultra'
                      Reglages = @(
        'Ray tracing désactivé',
        'Flou de mouvement désactivé (au goût)',
        'Synchronisation verticale désactivée (FreeSync actif)',
        'Plein écran exclusif si le limiteur ne s''applique pas'
    )
                      Fps = 'Plafond 30 fps (Command Center), 40 fps si les 1 % bas restent au-dessus de 40'
                      Amd = @(
        'RSR désactivé',
        'AFMF désactivé',
        'Anti-Lag : sans effet avec le limiteur du Command Center (Chill), AMD indiquant que les deux ne fonctionnent pas ensemble ; l''activer seulement si vous utilisez le limiteur du jeu',
        'Boost et HYPR-RX désactivés',
        'Limiteur du Command Center (Radeon Chill)'
    ) } }
    'Equilibre' = @{ Libelle = 'Équilibre beauté / fluidité, 40 fps (secteur)'
                      Adaptation = @(
        'Baisser d''un cran les réglages les plus coûteux (ombres, volumétrie, réflexions).',
        'Mise à l''échelle en Qualité, ou Équilibré si nécessaire.',
        'Plafond 40 fps si les 1 % les plus bas restent au-dessus de 40, sinon rester à 30.'
    )
                      Methode = @(
        '1. Vérifier que le profil 1 (35 W) est actif et la console branchée.',
        '2. Mise à l''échelle : de Qualité à Équilibré.',
        '3. Baisser d''abord ombres, volumétrie (brouillard, nuages), réflexions, puis désactiver le ray tracing.',
        '4. Textures en dernier : 8 Go de mémoire vidéo suffisent pour des textures élevées dans la plupart des jeux.',
        '5. Garder le plafond à 30 fps : une cadence régulière est plus agréable qu''une fréquence qui oscille.'
    )
                      Generique = @{ Mode = 'Profil 1 « Turbo longue session » : 35 W d''usine (55/45/35 W) + ventilation renforcée'; Vram = '8 Go (défaut)'; Resolution = '1920x1080'; Upscaler = 'Celle du jeu : FSR 3 Qualité ou Équilibré (option : FSR 4.1, pilote en préversion) ; RSR désactivé'; Preset = 'Moyen à Élevé ; textures Élevé'
                      Reglages = @(
        'Ray tracing désactivé',
        'Ombres et volumétrie en Moyen',
        'Synchronisation verticale désactivée (FreeSync actif)'
    )
                      Fps = 'Plafond 40 fps (Command Center)'
                      Amd = @(
        'RSR désactivé',
        'AFMF désactivé',
        'Anti-Lag : sans effet avec le limiteur du Command Center (Chill), AMD indiquant que les deux ne fonctionnent pas ensemble ; l''activer seulement si vous utilisez le limiteur du jeu',
        'Boost et HYPR-RX désactivés',
        'Limiteur du Command Center (Radeon Chill)'
    ) } }
    'Fluidite' = @{ Libelle = 'Fluidité, 60 fps (secteur)'
                      Adaptation = @(
        'Profil 1 « Turbo longue session » : 35 W d''usine (55/45/35 W) + ventilation renforcée.',
        'Préréglage Moyen ou Bas, mise à l''échelle en Équilibré.',
        'Plafond 60 fps ; AFMF possible seulement si la base atteint 60 fps (AMD).'
    )
                      Methode = @(
        '1. Profil 1 actif (35 W, branché sur secteur).',
        '2. Mise à l''échelle en Équilibré puis Performance.',
        '3. Préréglage Bas, ombres et effets au minimum.',
        '4. Si 60 fps restent hors de portée, viser 40 fps.'
    )
                      Generique = @{ Mode = 'Profil 1 « Turbo longue session » : 35 W d''usine (55/45/35 W) + ventilation renforcée'; Vram = '8 Go (défaut)'; Resolution = '1920x1080'; Upscaler = 'Celle du jeu en Équilibré ; RSR seulement si le jeu n''a pas de mise à l''échelle'; Preset = 'Moyen ou Bas'
                      Reglages = @(
        'Ray tracing désactivé',
        'Ombres, volumétrie et réflexions en Bas',
        'Synchronisation verticale désactivée (FreeSync actif)'
    )
                      Fps = 'Plafond 60 fps (Command Center)'
                      Amd = @(
        'RSR désactivé (sauf jeu sans mise à l''échelle)',
        'AFMF seulement si la base atteint 60 fps (AMD)',
        'Anti-Lag : sans effet avec le limiteur du Command Center (Chill), AMD indiquant que les deux ne fonctionnent pas ensemble ; l''activer seulement si vous utilisez le limiteur du jeu',
        'Boost et HYPR-RX désactivés'
    ) } }
    'Autonomie' = @{ Libelle = 'Autonomie sur batterie, 30 fps'
                      Adaptation = @(
        'Profil 2 « Batterie équilibré » (17/24/30 W, meilleur rendement mesuré).',
        'Préréglage Moyen, mise à l''échelle en Équilibré.',
        'Plafond 30 fps ; laisser actifs les profils de jeu Xbox par défaut (sur batterie).'
    )
                      Methode = @(
        '1. Mise à l''échelle en Équilibré.',
        '2. Préréglage Bas sur les effets coûteux.',
        '3. Luminosité de l''écran réduite.',
        '4. Plafond 30 fps.'
    )
                      Generique = @{ Mode = 'Profil 2 « Batterie équilibré » (17/24/30 W)'; Vram = '8 Go (défaut)'; Resolution = '1920x1080'; Upscaler = 'Celle du jeu en Équilibré ; RSR désactivé'; Preset = 'Moyen'
                      Reglages = @(
        'Ray tracing désactivé',
        'Ombres et volumétrie en Bas',
        'Synchronisation verticale désactivée (FreeSync actif)'
    )
                      Fps = 'Plafond 30 fps (Command Center)'
                      Amd = @(
        'RSR désactivé',
        'AFMF désactivé',
        'Anti-Lag : sans effet avec le limiteur du Command Center (Chill), AMD indiquant que les deux ne fonctionnent pas ensemble ; l''activer seulement si vous utilisez le limiteur du jeu',
        'Boost et HYPR-RX désactivés',
        'Limiteur du Command Center (Radeon Chill)'
    ) } }
}
$script:SourcesGenerales = @(
        'https://learn.microsoft.com/en-us/gaming/gdk/docs/gdk-dev/pc-dev/handheld/handheld-performance',
        'https://www.amd.com/en/products/software/adrenalin/afmf.html',
        'https://www.amd.com/en/products/graphics/technologies/freesync.html',
        'https://rog.asus.com/articles/guides/fsr-vs-rsr-vs-ris-using-the-rog-allys-upscaling-and-sharpening-features',
        'https://www.techpowerup.com/354078/',
        'https://www.notebookcheck.net/Full-screen-Xbox-experience-for-gaming-handhelds-Asus-ROG-Xbox-Ally-X-review.1139045.0.html'
    )

# ----- Textes fixes ajoutés à chaque fiche (version 1.3) -----
# Affichage : plage de fréquence variable confirmée par une source secondaire (NoobFeed, 18/10/2026)
$script:TexteVrrFicheJeux = 'Affichage : FreeSync actif ; plage 48-120 Hz, images doublées sous 48 fps (LFC) [source secondaire : NoobFeed, 18/10/2026] ; synchronisation verticale du jeu désactivée [déduction].'
# Mise à l'échelle : choix de l'utilisateur (FSR 3 Qualité par défaut, FSR 4.1 en option)
$script:TexteFsr41FicheJeux = 'Option FSR 4.1 : pilote en préversion (Armoury Crate SE > Centre de mise à jour > mises à jour en aperçu), jeu gérant FSR 3.1 ou plus, tuile FSR du Command Center activée ; sortie 1080p seulement, jamais avec RSR ; coût de 3 à 9 % [source secondaire]. En cas d''anomalie, revenir au pilote stable.'
# Profils de jeu par défaut Xbox (Xbox Wire, 25/11/2025 ; Microsoft, 04/05/2026) : batterie seulement
$script:TexteProfilXboxFicheJeux = @{
    Oui     = 'oui (jeu cité par Xbox)'
    Non     = 'non'
    Inconnu = 'inconnu (liste publiée partielle)'
    Mention = 'n''agit que sur batterie, donc pas pendant le jeu sur secteur [officiel, Xbox, 25/11/2025] ; versions Xbox / Microsoft Store seulement selon NoobFeed [source secondaire].'
}
# Shaders précompilés (Advanced Shader Delivery) : conditions officielles du 21/10/2026
$script:TexteAsdFicheJeux = 'versions de l''application Xbox / Microsoft Store ; Windows 11 24H2 et pilote AMD 26.6.1 au minimum ; installer l''application Xbox avant de télécharger le jeu [officiel, Microsoft, 21/10/2026].'
# Solution de repli pour les jeux dont les graphismes hauts ne tiennent pas 30 fps
$script:TexteRepliNuageFicheJeux = 'Solution de repli : jeu en nuage, si le titre y figure et si votre abonnement le permet (voir l''onglet Réseau). Rien n''est vérifié automatiquement ; la qualité dépend du réseau [source secondaire].'
# Fiches « données insuffisantes »
$script:TexteDonneesInsuffisantesJeux = 'Base : fiche répertoriée, mais données insuffisantes pour ce jeu sur Xbox Ally X. Les réglages ci-dessous sont la recommandation générale de la priorité : mesurez (onglet Mesure), ajustez avec la méthode, puis notez le résultat dans « Mes notes ».'
# Essai 35 W / 30 W par jeu (axe 2, P2-06) : 30 W n'a jamais été mesuré sur cette console
$script:EssaiPuissanceJeux = @(
    '1. Console branchée, plafond d''images désactivé, même scène (ou banc d''essai du jeu) pendant 5 minutes environ.',
    '2. Profil 1 (35 W) : relever les images par seconde au moniteur du Command Center.',
    '3. Même scène avec l''option silence 30 W (30/30/40 W) : relever de nouveau.',
    '4. Écart inférieur à 2 fps, ou les deux relevés au-dessus du plafond visé (30 ou 40 fps) : garder 30 W pour ce jeu (moins de chaleur et de bruit). Sinon, garder 35 W.',
    '5. Noter le profil retenu dans le sous-onglet « Mes notes », puis l''enregistrer dans le profil du jeu (dernière étape ci-dessous).'
)
$script:NoteEssaiPuissanceJeux = 'Aucune mesure à 30 W n''est publiée pour cette console (l''intérêt de l''essai est une déduction). Mesuré entre 25 et 35 W : +1,7 à +11 % de fps selon le jeu, pour environ 14 °C de plus [mesuré, relayé].'
# Étapes de mise en place communes à toutes les fiches ; la dernière vient de l'axe 2 (P2-10)
$script:EtapesFicheJeux = @(
    '1. Brancher la console et choisir le profil 1 (35 W, ou 30 W si l''essai l''a retenu) AVANT de lancer le jeu.',
    '2. Appliquer les réglages « Dans le jeu » ci-dessus, puis ceux d''AMD Software.',
    '3. Régler le plafond d''images dans le Command Center (un seul limiteur actif).',
    '4. Jouer 10 minutes et vérifier les images par seconde au moniteur du Command Center ; sous l''objectif, suivre la méthode de la priorité.',
    '5. Dernière étape : enregistrer le mode et le plafond d''images dans le profil du jeu depuis le Command Center (Armoury Crate SE version 3), hors partie en ligne. Le contenu exact de ce profil n''est pas documenté : vérifier au lancement suivant [officiel pour la fonction, 15/10/2026].'
)

$JsonJeux = @'
[
 {
  "nom": "Cyberpunk 2077",
  "alias": [
   "Cyberpunk 2077",
   "Cyberpunk2077",
   "cyberpunk",
   "CP2077",
   "Cyberpunk2077.exe"
  ],
  "steamAppId": 1091500,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3 Qualité ; option : FSR 4.1 Qualité avec le pilote en préversion (image plus propre, environ 4 fps de moins)",
  "preset": "Élevé (High)",
  "reglagesCles": [
   "Ray tracing désactivé",
   "FSR Qualité, netteté 0,5",
   "Flou de mouvement désactivé",
   "Monter à Ultra seulement si les 1 % bas restent au-dessus de 30"
  ],
  "planFps": "plafond 30 fps (40 si stable)",
  "fpsAttendus": "Moyen + FSR Qualité : 53 fps moyens à 35 W, 40 à 17 W (mesuré, NoobFeed) ; PC Gamer à 35 W : Moyen natif 41 fps (1 % bas 34), avec mise à l'échelle 53 (44) (mesuré) ; Élevé + FSR Qualité : non mesuré, au-dessus de 30 attendu (déduction)",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu",
   "Chill via limiteur ACSE"
  ],
  "remarques": "Mesure directe NoobFeed (Xbox Ally X, 19/10/2025) : 1080p Moyen + FSR Qualité, 53 fps à 35 W, 40 fps à 17 W (1 % bas non publiés). Notebookcheck (Xbox Ally X, 35 W) : Ultra sans FSR 28 fps (min 22,7). X20 à 35 W : Low 52,7 / Medium 43,1 / High 33,4 / Ultra 29,3. FSR 4.1 coûte environ 4 fps contre FSR 2.1 (56,5 → 52,8 fps à 25 W, 1080p Balanced, test utilisateur) mais donne une image plus propre. La combinaison High + FSR Qualité reste une déduction.",
  "sources": [
   "https://www.notebookcheck.net/Full-screen-Xbox-experience-for-gaming-handhelds-Asus-ROG-Xbox-Ally-X-review.1139045.0.html",
   "https://notebookcheck.net/A-stunning-OLED-screen-Asus-ROG-Xbox-Ally-X20-Gaming-Handheld-Review.1425337.0.html",
   "https://www.tomshardware.com/video-games/console-gaming/asus-rog-xbox-ally-x-review",
   "https://www.pcguide.com/news/rog-xbox-ally-x-handhelds-already-have-fsr-4-1-support-as-fans-test-early-driver-in-cyberpunk-2077-update-2-5/",
   "https://www.noobfeed.com/hardware/fsr-rog-xbox-ally-image-quality",
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally",
   "https://www.pcgamer.com/hardware/handheld-gaming-pcs/xbox-ally-x-20-vs-xbox-ally-x-a-wickedly-bright-oled-screen-and-frosty-temps-make-for-a-begrudgingly-attractive-upgrade-for-the-asus-handheld/",
   "https://www.pcgamingwiki.com/wiki/Cyberpunk_2077"
  ],
  "fiabilite": "mesuré (Moyen + FSR Qualité, 35 W) ; préréglage Élevé : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": [
   {
    "magasin": "tous",
    "type": "fichier",
    "chemin": "%LOCALAPPDATA%\\CD Projekt Red\\Cyberpunk 2077\\UserSettings.json",
    "source": "PCGamingWiki (dossier de configuration, fichier UserSettings.json cité), consulté le 26/11/2026"
   }
  ],
  "repliNuage": false
 },
 {
  "nom": "Alan Wake 2",
  "alias": [
   "Alan Wake 2",
   "AlanWake2",
   "Alan Wake II",
   "AlanWake2.exe"
  ],
  "steamAppId": null,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1280x720 (rendu interne 640x360)",
  "upscaler": "FSR 2 (rendu 640x360)",
  "preset": "Bas (Low)",
  "reglagesCles": [
   "Ray tracing désactivé",
   "Preset Low",
   "FSR 2 avec rendu 640x360"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "32 à 53 fps (mesuré, Tom's Hardware)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Graphismes hauts non tenables à 30 fps sur cet APU. Jeu absent de Steam (Epic Games Store), d'où steamAppId null. Précision de relecture : Tom's Hardware ne précise pas le préréglage de la mesure 32-53 fps ; le préréglage Bas provient d'un test sur batterie à 17 W.",
  "sources": [
   "https://www.tomshardware.com/video-games/console-gaming/asus-rog-xbox-ally-x-review"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": true
 },
 {
  "nom": "Black Myth: Wukong",
  "alias": [
   "Black Myth Wukong",
   "BlackMythWukong",
   "b1",
   "b1-Win64-Shipping.exe"
  ],
  "steamAppId": 2358720,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR, Super Resolution 67 à 75 %",
  "preset": "Moyen (Medium) + textures Élevées",
  "reglagesCles": [
   "Textures High",
   "Distance d'affichage High",
   "Végétation Medium",
   "Full Ray Tracing désactivé",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "Xbox Ally X à 35 W : 1080p Moyen natif 26 fps (1 % bas 19), avec mise à l'échelle 39 (30) (mesuré, PC Gamer) ; environ 37 fps (1080p Medium, 75 %, mesuré sur X20)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "RSR désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "PC Gamer (Xbox Ally X, 15/10/2026) : le natif ne tient pas 30 fps ; avec mise à l'échelle, 1 % bas à 30. ROG (Ally X) : Low + textures High, FSR 67 %, FG activé, environ 60 fps. NoobFeed (X20) : 1080p Medium 75 %, 37 fps, et FSR 4.1 n'apporte quasiment aucun écart de fps. FG désactivé car la base est inférieure aux 60 fps recommandés par AMD.",
  "sources": [
   "https://rog.asus.com/articles/rog-ally/black-myth-wukong-on-the-rog-ally-and-rog-ally-x-performance-guide--best-settings",
   "https://www.noobfeed.com/hardware/fsr-rog-xbox-ally-image-quality",
   "https://www.pcgamer.com/hardware/handheld-gaming-pcs/xbox-ally-x-20-vs-xbox-ally-x-a-wickedly-bright-oled-screen-and-frosty-temps-make-for-a-begrudgingly-attractive-upgrade-for-the-asus-handheld/"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "15/10/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Indiana Jones and the Great Circle",
  "alias": [
   "Indiana Jones et le Cercle Ancien",
   "Indiana Jones and the Great Circle",
   "The Great Circle",
   "TheGreatCircle",
   "TheGreatCircle.exe"
  ],
  "steamAppId": 2677660,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3 Qualité par défaut ; la mesure est en FSR Équilibré : y revenir si le jeu passe sous 30 fps (ou résolution dynamique du jeu)",
  "preset": "Bas (Low), mesuré ; Moyen (Medium) à essayer",
  "reglagesCles": [
   "Partir du préréglage Low (mesuré : 43 fps à 35 W en FSR Équilibré)",
   "Essai : Medium + FSR Qualité, à garder si les 1 % bas restent au-dessus de 30",
   "Plein écran",
   "Texture pool adapté à 8 Go",
   "Limiteur du jeu ou du Command Center (un seul)"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "Low + FSR Équilibré : 43 fps moyens à 35 W, 34 à 17 W (mesuré, NoobFeed) ; Medium + FSR Qualité : non mesuré (déduction)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Mesure directe NoobFeed (Xbox Ally X, 19/10/2025) : 1080p Low, FSR Équilibré, 43 fps à 35 W ; la source note moins de saccades liées à la mémoire vidéo que sur l'ancienne Ally. Ancienne Ally X à 30 W (gamegpu) : Medium dynamique 26 moy. / 24 min, Low dynamique 34 / 31. Windows Central (ancienne Ally X) : le jeu ne démarrerait qu'au TDP maximal (non confirmé ailleurs). Passage en Medium : essai, non mesuré.",
  "sources": [
   "https://en.gamegpu.com/test-gpu/action-fps-tps/indiana-jones-and-the-great-circle-test-na-asus-rog-ally-i-asus-rog-ally-x",
   "https://www.windowscentral.com/gaming/best-handheld-settings-indiana-jones-and-the-great-circle-rog-ally-steam-deck",
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally",
   "https://news.xbox.com/en-us/2025/11/25/rog-xbox-ally-updates-improvements-november-2025/"
  ],
  "fiabilite": "mesuré (Low + FSR Équilibré, 35 W) ; Medium : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": true,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "DOOM: The Dark Ages",
  "alias": [
   "DOOM The Dark Ages",
   "DOOMTheDarkAges",
   "Doom Dark Ages",
   "DOOMTheDarkAges.exe"
  ],
  "steamAppId": 3017860,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR Qualité (ou XeSS Qualité)",
  "preset": "Réglages portables automatiques (mise à jour 2.2), puis textures et ombres relevées",
  "reglagesCles": [
   "Partir du preset auto 2.2",
   "Résolution dynamique selon besoin",
   "Flou de mouvement désactivé"
  ],
  "planFps": "plafond 40 fps",
  "fpsAttendus": "id Software : Z2E environ 60 fps en 1080p à pleine puissance branché ; Club386 25 W XeSS Qualité 30-38 fps",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Digital Foundry (pré-série) : 540p→1080p, FSR 3 Performance, Low, DRS, environ 50 fps. NoobFeed : environ 20 fps de moins en Xbox Full Screen Experience qu'en Windows, contradiction avec HotHardware.",
  "sources": [
   "https://www.windowscentral.com/gaming/pc-gaming/doom-the-dark-ages-update-2-2-xbox-ally-x",
   "https://www.club386.com/asus-rog-xbox-ally-x-review/",
   "https://www.notebookcheck.net/Asus-ROG-Xbox-Ally-X-Digital-Foundry-cautions-gamers-as-handheld-console-s-performance-is-reportedly-uninspiring.1103840.0.html",
   "https://www.noobfeed.com/hardware/xbox-full-screen-windows-aaa-performance",
   "https://news.xbox.com/en-us/2025/11/25/rog-xbox-ally-updates-improvements-november-2025/"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": 25,
  "mesureDate": null,
  "profilXboxParDefaut": true,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Forza Horizon 5",
  "alias": [
   "Forza Horizon 5",
   "ForzaHorizon5",
   "FH5",
   "ForzaHorizon5.exe"
  ],
  "steamAppId": 1551360,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "Aucune nécessaire (mesure en natif avec MSAA 2x) ; FSR Qualité si besoin ; option : FSR 4.1 Qualité avec le pilote en préversion",
  "preset": "Élevé (High) à Ultra",
  "reglagesCles": [
   "Preset High minimum (mesuré : 73 fps à 35 W avec MSAA 2x)",
   "Monter vers Ultra tant que les minimums restent ≥ 40"
  ],
  "planFps": "plafond 40 fps (60 si stable)",
  "fpsAttendus": "High + MSAA 2x : 73 fps moyens à 35 W, 60 à 17 W (mesuré, NoobFeed) ; High : 60 fps stables (Wccftech) ; préréglage Bas en 720p à 35 W : 117 fps (Club386)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "RSR désactivé"
  ],
  "remarques": "Mesure directe NoobFeed (Xbox Ally X, 19/10/2025) : 1080p High, MSAA 2x, 73 fps à 35 W : confirme la fiche. FSR 4.1 : environ +1 fps contre FSR 3 et panneaux plus lisibles (NoobFeed, X20, Moyen, mise à l'échelle Performance). Montée en Ultra avec plafond 40 : déduction. Les 117 fps de Club386 sont mesurés en préréglage Bas, 720p.",
  "sources": [
   "https://www.club386.com/asus-rog-xbox-ally-x-review/",
   "https://wccftech.com/review/asus-rog-xbox-ally-x-this-is-an-xbox/",
   "https://www.noobfeed.com/hardware/fsr-rog-xbox-ally-image-quality",
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally",
   "https://news.xbox.com/en-us/2025/11/25/rog-xbox-ally-updates-improvements-november-2025/",
   "https://www.pcgamingwiki.com/wiki/Forza_Horizon_5"
  ],
  "fiabilite": "mesuré (High + MSAA 2x, 35 W) ; Ultra : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": true,
  "asd": null,
  "configFichier": [
   {
    "magasin": "Xbox / Game Pass",
    "type": "fichier",
    "chemin": "%LOCALAPPDATA%\\Packages\\Microsoft.624F8B84B80_8wekyb3d8bbwe\\LocalCache\\Local\\User_GamingLocalStorageDirectory\\ConnectedStorage\\ForzaUserConfigSelections\\UserConfigSelections",
    "source": "PCGamingWiki, consulté le 26/11/2026 (format non documenté)"
   },
   {
    "magasin": "Steam",
    "type": "dossier",
    "chemin": "%LOCALAPPDATA%\\ForzaHorizon5\\User_SteamLocalStorageDirectory\\ConnectedStorage\\ForzaUserConfigSelections",
    "source": "PCGamingWiki, consulté le 26/11/2026 (dossier seulement, nom de fichier non documenté)"
   }
  ],
  "repliNuage": false
 },
 {
  "nom": "Forza Horizon 6",
  "alias": [
   "Forza Horizon 6",
   "ForzaHorizon6",
   "FH6",
   "ForzaHorizon6.exe"
  ],
  "steamAppId": 2483190,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3.1.5 Qualité",
  "preset": "Élevé (High)",
  "reglagesCles": [
   "Anticrénelage désactivé (FSR reconstruit)",
   "Flou de mouvement court",
   "Plein écran"
  ],
  "planFps": "plafond 40 fps",
  "fpsAttendus": "60 fps stables, mi-50 en ville dense (High + FSR Qualité, 35 W)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "RSR désactivé"
  ],
  "remarques": "Avec un plafond 40, la marge permet de monter certains réglages vers Ultra (déduction). NoobFeed a dû passer en Medium + FSR Balanced pour viser 60 fps en ville. GameTechPlanet (relayé par WindowsForum, 18/11/2026), Xbox Ally X, réglages non précisés : 34 fps à 17 W, 42 fps à 25 W.",
  "sources": [
   "https://www.noobfeed.com/articles/forza-horizon-6-rog-ally-x-1080p-60-fps",
   "https://windowsforum.com/news/rog-xbox-ally-x20-vs-ally-x-cooler-thermals-oled-upgrade-and-modest-fps-gains.453021/"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": 25,
  "mesureDate": "18/11/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Clair Obscur: Expedition 33",
  "alias": [
   "Clair Obscur Expedition 33",
   "Expedition 33",
   "Expedition33",
   "Sandfall",
   "SandFall-Win64-Shipping.exe"
  ],
  "steamAppId": 1903340,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "TSR ou FSR Balanced",
  "preset": "Bas à Moyen (Low/Medium)",
  "reglagesCles": [
   "Preset Low, quelques réglages Medium",
   "Upscaling Balanced"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "27 à 30 fps (1080p Low TSR, pré-série) ; mi-20 à 30 en monde ouvert",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Graphismes hauts non tenables à 30 fps. Un YouTubeur rapporte 30-60 fps en réglages proches de ceux par défaut (scène non précisée).",
  "sources": [
   "https://www.notebookcheck.net/Asus-ROG-Xbox-Ally-X-Digital-Foundry-cautions-gamers-as-handheld-console-s-performance-is-reportedly-uninspiring.1103840.0.html",
   "https://www.noobfeed.com/hardware/xbox-full-screen-windows-aaa-performance",
   "https://www.purexbox.com/news/2025/10/seven-games-tested-on-rog-xbox-ally-x-in-45-minutes-of-impressive-pre-release-footage"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": true
 },
 {
  "nom": "Assassin's Creed Shadows",
  "alias": [
   "Assassin's Creed Shadows",
   "Assassins Creed Shadows",
   "ACShadows",
   "AC Shadows",
   "ACShadows.exe"
  ],
  "steamAppId": 3159330,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR Qualité d'abord (choix par défaut, non mesuré pour ce jeu) ; si le jeu passe sous 30 fps : Équilibré, puis Performance (réglage de la mesure)",
  "preset": "Bas (Low), mesuré",
  "reglagesCles": [
   "RTGI : Diffuse Everywhere (ou Hideout Only si trop lourd)",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 30 fps ; 40 à essayer (44 fps moyens et 1 % bas 33 mesurés en FSR Performance)",
  "fpsAttendus": "Low + FSR 2 Performance : 44 fps moyens, 1 % bas 33, à 35 W ; 34 fps (1 % bas 26) à 17 W (mesuré, NoobFeed) ; FSR Qualité : non mesuré",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Mesure directe NoobFeed (Xbox Ally X, 19/10/2025) : 1080p Low, FSR 2 Performance, 44 fps (1 % bas 33) à 35 W. Avec FSR Qualité, les 1 % bas risquent de passer sous 30 (déduction) : revenir vers Performance si besoin. Windows Central (ancienne Ally X) : 1080p Low, FSR Performance, FG activé, 41 fps (23 sans FG), 5,6 Go de VRAM utilisés. FG désactivé ici car la base est inférieure au seuil AMD de 60 fps.",
  "sources": [
   "https://www.windowscentral.com/gaming/assassins-creed-shadows-on-gaming-handhelds",
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally"
  ],
  "fiabilite": "mesuré (Low + FSR Performance, 35 W) ; FSR Qualité : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Monster Hunter Wilds",
  "alias": [
   "Monster Hunter Wilds",
   "MonsterHunterWilds",
   "MH Wilds",
   "MHWilds",
   "MonsterHunterWilds.exe"
  ],
  "steamAppId": 2246340,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR Balanced",
  "preset": "Bas à Moyen (personnalisé)",
  "reglagesCles": [
   "Distance de rendu High",
   "Ombres basses",
   "Génération d'images désactivée",
   "Netteté FSR 0,5"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "30 à 40 fps en réglages personnalisés (Xbox Ally X, YouTubeur)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "The Backdash (Ally) : FSR 3 Ultra Performance + FG obligatoire, 40-60 fps, VRAM 8 Go sur Ally X. Sans FG, chutes sous 30 possibles. FG désactivé : déduction (seuil AMD).",
  "sources": [
   "https://www.purexbox.com/news/2025/10/seven-games-tested-on-rog-xbox-ally-x-in-45-minutes-of-impressive-pre-release-footage",
   "https://thebackdash.com/tech/best-monster-hunter-wilds-settings-for-the-rog-ally/"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Kingdom Come: Deliverance II",
  "alias": [
   "Kingdom Come Deliverance II",
   "Kingdom Come Deliverance 2",
   "KingdomComeDeliverance2",
   "KCD2",
   "KingdomCome.exe"
  ],
  "steamAppId": 1771300,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR Qualité",
  "preset": "Moyen (Medium), mesuré ; personnages et végétation Élevés à essayer",
  "reglagesCles": [
   "Partir du préréglage Medium (mesuré : 46 fps à 35 W)",
   "Essai : personnages High, végétation High",
   "Plein écran",
   "VSync désactivée si VRR"
  ],
  "planFps": "plafond 30 fps ; 40 envisageable (46 fps moyens mesurés)",
  "fpsAttendus": "Medium + FSR Qualité : 46 fps moyens à 35 W, 36 à 17 W (mesuré, NoobFeed) ; avec personnages et végétation High : non mesuré (déduction)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Mesure directe NoobFeed (Xbox Ally X, 19/10/2025) : 1080p Medium, FSR Qualité, 46 fps à 35 W (1 % bas non publiés). TechPowerUp (ancienne Ally) : 900p FSR Qualité Medium + végétation et personnages High, 25-30 W, du bas 30 au début 50. Windows Central utilise AFMF 2 sur une base de 23-30 fps, contraire au seuil AMD.",
  "sources": [
   "https://www.windowscentral.com/gaming/kingdom-come-deliverance-ii-gaming-handheld-guide",
   "https://techpowerup.com/review/kingdom-come-deliverance-2-steam-deck-rog-ally-fps-performance-benchmark/7.html",
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally"
  ],
  "fiabilite": "mesuré (Medium + FSR Qualité, 35 W) ; réglages High : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Gears of War: Reloaded",
  "alias": [
   "Gears of War Reloaded",
   "GearsOfWarReloaded",
   "Gears Reloaded"
  ],
  "steamAppId": 2523720,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR Qualité",
  "preset": "Élevé (High)",
  "reglagesCles": [
   "Textures High",
   "Preset High"
  ],
  "planFps": "plafond 40 fps",
  "fpsAttendus": "60 fps sans puissance maximale (Xbox Ally X, YouTubeur)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "RSR désactivé"
  ],
  "remarques": "PC Gamer (ancienne Ally 15 W, Low + textures Medium, FSR Balanced) : 60 fps dans les couloirs, moins de 40 en zone ouverte. Passage en High : déduction. Shaders précompilés déjà actifs sur la console en novembre 2025 (Windows Central, 10/11/2025).",
  "sources": [
   "https://www.purexbox.com/news/2025/10/seven-games-tested-on-rog-xbox-ally-x-in-45-minutes-of-impressive-pre-release-footage",
   "https://www.pcgamer.com/hardware/gears-of-war-reloaded-pc-performance-the-updated-graphics-are-easy-work-for-any-desktop-gpu-from-the-past-six-years-but-theyre-still-enough-to-give-handhelds-grief",
   "https://news.xbox.com/2026/04/30/rog-xbox-ally-update-docking-library-vibration-auto-sr/",
   "https://www.windowscentral.com/gaming/xbox/xbox-ally-2026-update-roadmap-improvements-next-gen"
  ],
  "fiabilite": "déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": true,
  "asd": true,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "ELDEN RING",
  "alias": [
   "Elden Ring",
   "ELDEN RING",
   "eldenring",
   "Shadow of the Erdtree",
   "eldenring.exe"
  ],
  "steamAppId": 1245620,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "Aucun en 1080p ; le guide ROG utilise RSR seulement en 720p",
  "preset": "Élevé (High)",
  "reglagesCles": [
   "Preset High",
   "Limiteur ACSE à 30 ou 40"
  ],
  "planFps": "plafond 30 fps (40 si stable)",
  "fpsAttendus": "plus de 30 fps en High (Xbox Ally X, YouTubeur) ; 40-50 en mélange Low/Medium (ROG, Z1E)",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé en 1080p",
   "RIS 10-20 % optionnel",
   "AFMF désactivé"
  ],
  "remarques": "75 °C relevés en High (YouTubeur). Le guide ROG de 2024 concerne l'ancien Z1 Extreme.",
  "sources": [
   "https://www.purexbox.com/news/2025/10/seven-games-tested-on-rog-xbox-ally-x-in-45-minutes-of-impressive-pre-release-footage",
   "https://rog.asus.com/in/articles/rog-ally/elden-ring-on-the-rog-ally-performance-guide--best-settings/"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "ELDEN RING NIGHTREIGN",
  "alias": [
   "Elden Ring Nightreign",
   "ELDEN RING NIGHTREIGN",
   "Nightreign",
   "nightreign.exe"
  ],
  "steamAppId": 2622380,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "Aucun",
  "preset": "Élevé (High)",
  "reglagesCles": [
   "Preset High"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "plus de 30 fps en High (Xbox Ally X, YouTubeur)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "RIS 10-20 % optionnel"
  ],
  "remarques": "HotHardware : la Xbox Ally X dépasse l'ancienne ROG Ally X en moyenne et en 1 % low (valeurs non lisibles dans le texte).",
  "sources": [
   "https://www.purexbox.com/news/2025/10/seven-games-tested-on-rog-xbox-ally-x-in-45-minutes-of-impressive-pre-release-footage",
   "https://hothardware.com/reviews/asus-rog-xbox-ally-x-review?page=3"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Red Dead Redemption 2",
  "alias": [
   "Red Dead Redemption 2",
   "RDR2",
   "RedDeadRedemption2",
   "RDR2.exe"
  ],
  "steamAppId": 1174180,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 2 Qualité",
  "preset": "Personnalisé (textures Ultra, mélange High/Medium)",
  "reglagesCles": [
   "Textures Ultra",
   "Ombres Medium à High",
   "SSAO Medium",
   "Volumétrie Low à Medium",
   "Géométrie LOD 10/10",
   "API DirectX 12 ou Vulkan"
  ],
  "planFps": "plafond 30 fps (40 si stable)",
  "fpsAttendus": "Z1E 2023 : 40-50 fps avec réglages optimisés FSR Qualité ; Xbox Ally X : 66 fps en 720p « favor performance » (batterie)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Wccftech se contredit (texte environ 40 fps à 17 W en Ultra, capture 69,85 fps de moyenne). Montée en High : déduction. Le jeu réinitialise system.xml après un changement de carte graphique, sauf argument -ignoreDifferentVideoCard (PCGamingWiki) : sauvegarder ses réglages avant une mise à jour du pilote est utile.",
  "sources": [
   "https://rog.asus.com/za/articles/rog-ally/red-dead-redemption-2-on-the-rog-ally-performance-guide--best-settings/",
   "https://www.tomshardware.com/video-games/console-gaming/asus-rog-xbox-ally-x-review",
   "https://wccftech.com/review/asus-rog-xbox-ally-x-this-is-an-xbox/",
   "https://www.pcgamingwiki.com/wiki/Red_Dead_Redemption_2"
  ],
  "fiabilite": "déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": [
   {
    "magasin": "tous",
    "type": "dossier",
    "chemin": "%USERPROFILE%\\Documents\\Rockstar Games\\Red Dead Redemption 2\\Settings",
    "source": "PCGamingWiki, consulté le 26/11/2026 (dont system.xml)"
   },
   {
    "magasin": "tous",
    "type": "dossier",
    "chemin": "%DOCUMENTS%\\Rockstar Games\\Red Dead Redemption 2\\Settings",
    "source": "même dossier si Documents est déplacé (OneDrive) : déduction"
   }
  ],
  "repliNuage": false
 },
 {
  "nom": "God of War Ragnarök",
  "alias": [
   "God of War Ragnarok",
   "God of War Ragnarök",
   "GoWR",
   "GoWR.exe"
  ],
  "steamAppId": 2322010,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3.1 Qualité",
  "preset": "Personnalisé (textures High, éclairage High, reste Medium)",
  "reglagesCles": [
   "Textures High",
   "Éclairage High",
   "Filtrage anisotrope Ultra",
   "Ombres Low à Medium",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 40 fps",
  "fpsAttendus": "40-50 fps (Ally/Ally X, FSR Qualité, sans FG)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "ROG : FG activé, 60-80 fps ; VRAM d'au moins 6 Go pour les textures High. Relèvement des réglages sur Xbox Ally X : déduction.",
  "sources": [
   "https://rog.asus.com/us/articles/rog-ally/god-of-war-ragnarok-on-the-rog-ally-and-rog-ally-x-performance-guide--best-settings/"
  ],
  "fiabilite": "déduction",
  "mesureDirecte": false,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Marvel's Spider-Man 2",
  "alias": [
   "Marvel's Spider-Man 2",
   "Spider-Man 2",
   "SpiderMan2",
   "Spider-Man2.exe"
  ],
  "steamAppId": 2651280,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR Qualité",
  "preset": "Moyen à Élevé",
  "reglagesCles": [
   "Preset Medium, textures High si la VRAM le permet",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 30 fps (40 si stable)",
  "fpsAttendus": "plus de 40 fps en Medium + FSR (Xbox Ally X)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Test d'ElAnalistaDeBits relayé par Tech4Gamers : 80 fps avec FG. Montée vers High : déduction.",
  "sources": [
   "https://tech4gamers.com/xbox-ally-x-spider-man-2/"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Battlefield 6",
  "alias": [
   "Battlefield 6",
   "Battlefield™ 6",
   "BF6",
   "bf6.exe"
  ],
  "steamAppId": 2807960,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée, à régler avant de lancer le jeu",
  "resolution": "1920x1080",
  "upscaler": "FSR Qualité",
  "preset": "Bas à Moyen",
  "reglagesCles": [
   "Preset Low/Medium",
   "Ne pas changer le TDP en partie (anti-triche)"
  ],
  "planFps": "plafond 60 fps en multijoueur",
  "fpsAttendus": "environ 60 fps fluctuants en 1080p Low + FSR ; Ally X 45-55",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Jeu compétitif : l'objectif 30 fps « beauté » ne s'applique pas. Tests de YouTubeurs sur matériel de pré-série. Génération NT mélange Ally X et Xbox Ally X.",
  "sources": [
   "https://www.generation-nt.com/actualites/battlefield-6-rog-ally-x-console-portable-steam-deck-performance-fps-2064268",
   "https://www.windowscentral.com/gaming/xbox/how-to-change-xbox-ally-tdp-settings"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Call of Duty: Black Ops 6",
  "alias": [
   "Call of Duty Black Ops 6",
   "Black Ops 6",
   "BO6",
   "cod.exe",
   "Black Ops 7"
  ],
  "steamAppId": 4384550,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée, à régler avant de lancer le jeu",
  "resolution": "1920x1080",
  "upscaler": "FSR 3 Qualité",
  "preset": "Personnalisé (guide ROG)",
  "reglagesCles": [
   "Textures Normal (Ally X ou VRAM 6 Go et plus)",
   "Tessellation Near ou All",
   "Ombres High",
   "Shaders Low",
   "Résolution dynamique désactivée",
   "VRAM Scale Target 80"
  ],
  "planFps": "plafond 60 fps en multijoueur, 40 en campagne",
  "fpsAttendus": "environ 60 fps sans FG, environ 90 avec FG (Z1E)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Guide ROG publié pour Ally et Ally X ; la Xbox Ally X a de la marge en plus. Campagne avec des réglages plus élevés et un plafond 40 : déduction. Black Ops 7 a succédé à ce jeu (profil de jeu par défaut Xbox cité dès le 25/11/2025) : aucune mesure trouvée ; une fiche « données insuffisantes » lui est consacrée.",
  "sources": [
   "https://rog.asus.com/no/articles/rog-ally/call-of-duty-modern-warfare-ii-on-the-rog-ally-performance-guide--best-settings/",
   "https://news.xbox.com/en-us/2025/11/25/rog-xbox-ally-updates-improvements-november-2025/"
  ],
  "fiabilite": "déduction",
  "mesureDirecte": false,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": true,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Borderlands 4",
  "alias": [
   "Borderlands 4",
   "Borderlands4",
   "BL4",
   "Borderlands4.exe"
  ],
  "steamAppId": 1285190,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1280x720",
  "upscaler": "FSR Performance",
  "preset": "Bas (Low)",
  "reglagesCles": [
   "Preset Low",
   "FSR Performance",
   "Génération d'images déconseillée (instable selon la source)"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "40-50 fps sur HX 370 (même iGPU) à 54 W ; moins à 35 W (déduction)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Deux essais existent sur Xbox Ally X, tous deux avec génération d'images : 900p Low sous SteamOS à 35 W (passages sous 60 fps) et 1080p Low à 45 W imposés par un outil tiers, hors réglage ASUS (jouable, artefacts) (NoobFeed, 31/10/2025 et 26/10/2025). La base sans génération d'images reste inconnue. Test indirect : mini-PC Ryzen AI 9 HX 370 (même circuit graphique) à 54 W. Graphismes hauts non tenables.",
  "sources": [
   "https://www.windowscentral.com/hardware/handheld-gaming-pc/borderlands-4-on-xbox-ally-x-my-unscientific-testing",
   "https://www.noobfeed.com/hardware/steamos-rog-xbox-ally-x-vs-steam-deck-oled",
   "https://www.noobfeed.com/articles/rog-xbox-allyx-dock-mode-performance"
  ],
  "fiabilite": "déduction (base sans génération d'images inconnue)",
  "mesureDirecte": false,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": true
 },
 {
  "nom": "Avowed",
  "alias": [
   "Avowed",
   "Avowed.exe"
  ],
  "steamAppId": 2457220,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR Qualité, netteté 0 %",
  "preset": "Bas à Moyen + distance d'affichage Élevée",
  "reglagesCles": [
   "Distance d'affichage High",
   "Ray tracing désactivé",
   "Flou de mouvement 20 %",
   "FOV 90"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "Ally X 900p FSR Qualité Low : 36-40 fps, creux à 30",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "AFMF ne fonctionne pas avec la version Xbox App / Game Pass sans modifier l'exécutable (Windows Central). Passage en 1080p sur Xbox Ally X : déduction.",
  "sources": [
   "https://windowscentral.com/gaming/avowed-gaming-handheld-guide"
  ],
  "fiabilite": "déduction",
  "mesureDirecte": false,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "The Elder Scrolls IV: Oblivion Remastered",
  "alias": [
   "Oblivion Remastered",
   "OblivionRemastered",
   "The Elder Scrolls IV Oblivion Remastered",
   "OblivionRemastered.exe"
  ],
  "steamAppId": 2623190,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR Qualité",
  "preset": "Moyen (Medium)",
  "reglagesCles": [
   "Génération d'images désactivée",
   "VSync selon VRR"
  ],
  "planFps": "plafond 40 fps",
  "fpsAttendus": "Ally X 1080p Low FSR Balanced : environ 50 (40-60) ; FSE : milieu des 60 (réglages inconnus)",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Passage Low→Medium et Balanced→Quality avec la marge Xbox Ally X : déduction.",
  "sources": [
   "https://www.windowscentral.com/gaming/pc-gaming/can-i-play-the-elder-scrolls-iv-oblivion-remastered-on-gaming-handhelds",
   "https://www.noobfeed.com/hardware/xbox-full-screen-windows-aaa-performance"
  ],
  "fiabilite": "déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Crimson Desert",
  "alias": [
   "Crimson Desert",
   "CrimsonDesert",
   "CrimsonDesert.exe"
  ],
  "steamAppId": 3321460,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3 Performance",
  "preset": "Bas (Low) + textures Moyennes",
  "reglagesCles": [
   "Textures Medium",
   "Ray tracing désactivé",
   "Génération d'images déconseillée en 1080p"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "30 à 50 fps (25 W) ; 35 W non testé",
  "vram": "8 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "NoobFeed a dû revenir à un pilote d'octobre (les pilotes plus récents gelaient le jeu au moment du test). Graphismes hauts non tenables. Le 720p est jugé le plus stable.",
  "sources": [
   "https://www.noobfeed.com/hardware/rog-xbox-ally-x-crimson-desert-benchmark"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": 25,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": true
 },
 {
  "nom": "Resident Evil Requiem",
  "alias": [
   "Resident Evil Requiem",
   "RESIDENT EVIL requiem",
   "RE Requiem",
   "re9"
  ],
  "steamAppId": 3764200,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "Upscaling du jeu en Balanced",
  "preset": "Personnalisé",
  "reglagesCles": [
   "Ray tracing désactivé (ou Normal si ≥ 30 fps)",
   "Hair Strands désactivé",
   "Flou de mouvement désactivé",
   "CPU Boost du jeu désactivé"
  ],
  "planFps": "plafond 40 fps",
  "fpsAttendus": "20 W, 720p, upscaling Performance, sans RT : 55-60 fps ; RT Normal + 10 Go : environ 30 en extérieur, 40 en intérieur",
  "vram": "10 Go",
  "amd": [
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu",
   "RIS 80 % selon la source (déconseillé au-delà de 20 % par ROG)"
  ],
  "remarques": "Contradiction sur la netteté : NoobFeed utilise RIS à 80 %, ROG conseille 10-20 %. La transposition en 1080p Balanced à 35 W est une déduction.",
  "sources": [
   "https://www.noobfeed.com/hardware/xbox-ally-x-ray-tracing-performance",
   "https://rog.asus.com/articles/guides/fsr-vs-rsr-vs-ris-using-the-rog-allys-upscaling-and-sharpening-features"
  ],
  "fiabilite": "déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 20,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Hogwarts Legacy",
  "alias": [
   "Hogwarts Legacy",
   "HogwartsLegacy",
   "L'Héritage de Poudlard",
   "HogwartsLegacy.exe"
  ],
  "steamAppId": 990080,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3 Qualité (réglage de la mesure) ; option : FSR 4.1 Qualité avec le pilote en préversion si le jeu le permet",
  "preset": "Moyen (Medium), mesuré ; Élevé (High) à essayer",
  "reglagesCles": [
   "Partir du préréglage Medium (mesuré : 44 fps à 35 W)",
   "Essai : textures puis ombres en High, à garder si les 1 % bas restent au-dessus de 30",
   "Ray tracing désactivé",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 30 fps (40 si stable)",
  "fpsAttendus": "Medium + FSR Qualité : 44 fps moyens à 35 W, 38 à 17 W (mesuré, NoobFeed ; 1 % bas non publiés)",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "NoobFeed note une cadence plus régulière que sur l'ancienne ROG Ally, sans chiffrer les 1 % bas. Un autre essai (vidéaste relayé par Tom's Hardware, réglages non précisés) donne 60 fps à 35 W en mode Xbox. Passage en High : déduction.",
  "sources": [
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally",
   "https://www.tomshardware.com/video-games/handheld-gaming/rog-xbox-ally-runs-better-on-linux-than-the-windows-it-ships-with-new-test-shows-up-to-32-percent-higher-fps-with-more-stable-framerates-and-quicker-sleep-resume-times"
  ],
  "fiabilite": "mesuré (Medium + FSR Qualité, 35 W) ; High : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "The Last of Us Part II Remastered",
  "alias": [
   "The Last of Us Part II Remastered",
   "The Last of Us Part II",
   "TLOU Part II",
   "TLOU2"
  ],
  "steamAppId": 2531310,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3 Qualité par défaut ; la mesure est en FSR Équilibré : y revenir si le jeu passe sous 30 fps ; option : FSR 4.1 avec le pilote en préversion",
  "preset": "Moyen (Medium), mesuré ; Élevé à essayer",
  "reglagesCles": [
   "Partir du préréglage Medium (mesuré : 43 fps à 35 W en FSR Équilibré)",
   "Essai : FSR Qualité, puis textures High",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 30 fps (40 si stable)",
  "fpsAttendus": "Medium + FSR Équilibré : 43 fps moyens à 35 W ; 36 fps (1 % bas 30) à 17 W (mesuré, NoobFeed)",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "NoobFeed attribue la stabilité à la mémoire plus grande de la Xbox Ally X (le texte se contredit sur la quantité). FSR Qualité et réglages High : déduction.",
  "sources": [
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally"
  ],
  "fiabilite": "mesuré (Medium + FSR Équilibré, 35 W) ; FSR Qualité et High : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Diablo IV",
  "alias": [
   "Diablo IV",
   "Diablo 4",
   "DiabloIV",
   "Diablo IV.exe"
  ],
  "steamAppId": 2344520,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3 Qualité (réglage de la mesure) ; option : FSR 4.1 avec le pilote en préversion",
  "preset": "Moyen (Medium), mesuré ; Élevé (High) à essayer",
  "reglagesCles": [
   "Partir du préréglage Medium (mesuré : 66 fps à 35 W)",
   "Monter vers High tant que les 1 % bas restent au-dessus de 40",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 40 fps (60 si stable)",
  "fpsAttendus": "Medium + FSR Qualité : 66 fps moyens à 35 W ; 59 fps (1 % bas 45) à 17 W (mesuré, NoobFeed)",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Marge importante en Medium : niveau atteignable en High non mesuré (déduction). PurePC publie aussi des graphiques pour ce jeu, non exploités.",
  "sources": [
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally"
  ],
  "fiabilite": "mesuré (Medium + FSR Qualité, 35 W) ; High : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Shadow of the Tomb Raider",
  "alias": [
   "Shadow of the Tomb Raider",
   "Shadow of the Tomb Raider Definitive Edition",
   "ShadowOfTheTombRaider",
   "SOTTR.exe"
  ],
  "steamAppId": 750920,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "Natif dans la mesure (aucune mise à l'échelle indiquée) ; celle du jeu en Qualité si besoin",
  "preset": "Moyen (Medium), mesuré ; Élevé à essayer",
  "reglagesCles": [
   "Partir du préréglage Medium (mesuré : 50 fps à 35 W)",
   "Essai : préréglage High, à garder si les 1 % bas restent au-dessus de 30",
   "Ray tracing désactivé"
  ],
  "planFps": "plafond 30 fps (40 si stable)",
  "fpsAttendus": "Medium : 50 fps moyens à 35 W ; 44 fps (1 % bas 31) à 17 W (mesuré, NoobFeed)",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Cadence jugée plus régulière qu'avec l'ancienne ROG Ally. Passage en High : déduction.",
  "sources": [
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally"
  ],
  "fiabilite": "mesuré (Medium, 35 W) ; High : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "19/10/2025",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Baldur's Gate 3",
  "alias": [
   "Baldur's Gate 3",
   "Baldurs Gate 3",
   "BaldursGate3",
   "bg3.exe",
   "bg3_dx11.exe"
  ],
  "steamAppId": 1086940,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "Natif dans la mesure ; mise à l'échelle du jeu en Qualité si les combats passent sous 30 fps",
  "preset": "Ultra (mesuré en natif) ; Élevé si les 1 % bas passent sous 30",
  "reglagesCles": [
   "Préréglage Ultra : 32,5 fps moyens mesurés en natif",
   "Si la ville ou les combats descendent sous 30 : préréglage High, ou mise à l'échelle en Qualité",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "1080p Ultra natif, Turbo sur secteur : 32,5 fps moyens (mesuré, Notebookcheck) ; X20 : 29,8 fps, minimum 24,9",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Notebookcheck ne publie pas de minimum pour la Xbox Ally X ; sur la X20 (autre modèle de la même gamme), le minimum descend à 24,9 fps : la moyenne de 32,5 laisse peu de marge. Ultra + mise à l'échelle Qualité ou High natif : déduction.",
  "sources": [
   "https://notebookcheck.net/A-stunning-OLED-screen-Asus-ROG-Xbox-Ally-X20-Gaming-Handheld-Review.1425337.0.html"
  ],
  "fiabilite": "mesuré (Ultra natif, Turbo sur secteur) ; variantes : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "16/10/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Grand Theft Auto V Legacy",
  "alias": [
   "Grand Theft Auto V",
   "Grand Theft Auto V Legacy",
   "GTA V",
   "GTA5",
   "GTA5.exe"
  ],
  "steamAppId": 271590,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "Aucune dans la mesure (natif, MSAA 4x)",
  "preset": "Réglages maximum (mesuré) ; anticrénelage MSAA à baisser en premier",
  "reglagesCles": [
   "Mesure : réglages maximum, MSAA 4x, filtrage anisotrope 16x : 31,1 fps moyens",
   "Si le jeu passe sous 30 : MSAA 4x vers 2x ou FXAA en premier (déduction)",
   "Ensuite : herbe et ombres d'un cran (déduction)"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "1080p réglages maximum, MSAA 4x, AF 16x, Turbo sur secteur : 31,1 fps moyens, 1 % bas 19,2 (mesuré, Notebookcheck) ; X20 : 34,7",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Les 1 % bas mesurés (19,2 fps) sont nettement sous 30 : baisser l'anticrénelage d'abord (déduction). La version Enhanced est une autre édition, non mesurée sur la console : elle a sa propre fiche « données insuffisantes ».",
  "sources": [
   "https://notebookcheck.net/A-stunning-OLED-screen-Asus-ROG-Xbox-Ally-X20-Gaming-Handheld-Review.1425337.0.html"
  ],
  "fiabilite": "mesuré (réglages maximum, Turbo sur secteur) ; réglages conseillés : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 35,
  "mesureDate": "16/10/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "ARC Raiders",
  "alias": [
   "ARC Raiders",
   "ARCRaiders"
  ],
  "steamAppId": 1808500,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR 3 Qualité par défaut ; la mesure est en FSR 3 Équilibré (y revenir si besoin)",
  "preset": "Moyen (Medium), mesuré à 17 et 25 W ; Élevé à essayer à 35 W",
  "reglagesCles": [
   "Partir de Medium + FSR 3 (mesuré : 62 à 69 fps sans plafond à 25 W)",
   "À 35 W : essayer High, puis FSR Qualité (déduction)",
   "Ne pas modifier le profil de puissance pendant une partie en ligne"
  ],
  "planFps": "plafond 40 fps ; 60 si les 1 % bas le permettent (jeu en ligne)",
  "fpsAttendus": "1080p Medium + FSR 3 Équilibré : 45 à 50 fps à 17 W, 62 à 69 fps sans plafond à 25 W (NoobFeed, 1 % bas non publiés) ; 35 W non testé",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Appareil désigné « ROG Ally X avec Z2 Extreme » par la source (modèle Xbox implicite) ; essai sur batterie. Cadence jugée régulière en combat, sans saccade marquée. Passage en High à 35 W : déduction.",
  "sources": [
   "https://www.noobfeed.com/hardware/arc-raiders-rog-ally-x-performance"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": 25,
  "mesureDate": "02/02/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "PRAGMATA",
  "alias": [
   "PRAGMATA",
   "Pragmata"
  ],
  "steamAppId": 3357650,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080 (900p jugé bon compromis par la source)",
  "upscaler": "FSR 3 Performance dans la mesure ; à 35 W, essayer Équilibré puis Qualité (déduction)",
  "preset": "Personnalisé (source) : éclairage du monde au minimum, maillage moyen, textures High",
  "reglagesCles": [
   "Textures High (réserve de 2 Go), filtrage 8x",
   "Maillage Medium, cache d'ombres activé, SSAO",
   "Éclairage du monde et volumétrique au minimum, cheveux en Low",
   "Génération d'images désactivée"
  ],
  "planFps": "plafond 30 fps (40 si stable)",
  "fpsAttendus": "1080p réglages personnalisés + FSR 3 Performance, sans génération d'images, 25 W sur batterie : 40 à 65 fps selon la zone (NoobFeed, ni moyenne ni 1 % bas) ; 35 W non testé",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "La source active ensuite la génération d'images, sans chiffre ; elle reste désactivée ici (seuil AMD de 60 fps de base). Mémoire vidéo réglée à 8 Go par la source (10 Go possibles). Relèvement de la mise à l'échelle à 35 W : déduction.",
  "sources": [
   "https://www.noobfeed.com/hardware/rog-xbox-ally-x-pragmata-1080p-fsr3-upscaling"
  ],
  "fiabilite": "source secondaire",
  "mesureDirecte": true,
  "mesurePuissanceW": 25,
  "mesureDate": "19/04/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Halo: Campaign Evolved",
  "alias": [
   "Halo Campaign Evolved",
   "HaloCampaignEvolved"
  ],
  "steamAppId": 2806050,
  "mode": "Profil 1 « Turbo longue session » : 35 W d'usine (55/45/35 W) + ventilation renforcée",
  "resolution": "1920x1080",
  "upscaler": "FSR, mode « Medium » du jeu (meilleur compromis selon la source) ; TSR possible",
  "preset": "Très bas (Very Low), mesuré à 17 W ; à 35 W, essayer Bas puis Moyen (déduction)",
  "reglagesCles": [
   "Point de départ mesuré : Très bas + FSR « Medium », 43 fps (1 % bas 34) à 17 W",
   "À 35 W : essayer Bas puis Moyen, à garder si les 1 % bas restent au-dessus de 30 (déduction)",
   "Flou de mouvement désactivé (conseil de la source)"
  ],
  "planFps": "plafond 30 fps",
  "fpsAttendus": "17 W sur secteur, 1080p : Très bas + FSR « Low » 49 fps (1 % bas 39) ; Très bas + FSR « Medium » 43 (34) ; Bas + FSR « Low » 32 (27) ; Moyen + FSR « Low » 28 (24) (mesuré, PC Gamer) ; 35 W non testé",
  "vram": "8 Go",
  "amd": [
   "RSR désactivé",
   "AFMF désactivé",
   "Anti-Lag : sans effet avec le limiteur du Command Center (Chill) ; l'activer seulement avec le limiteur du jeu"
  ],
  "remarques": "Aucune mesure à 35 W. Le gain de 17 à 35 W mesuré par NoobFeed sur neuf autres jeux va de +12 à +33 % : appliqué ici, Moyen + FSR « Low » donnerait environ 31 à 37 fps de moyenne, 1 % bas incertains (déduction). La source juge l'écart visuel entre préréglages faible.",
  "sources": [
   "https://www.pcgamer.com/hardware/handheld-gaming-pcs/i-would-only-play-halo-campaign-evolved-on-handheld-with-upscaling/",
   "https://www.noobfeed.com/hardware/rog-ally-xbox-x-vs-original-ally"
  ],
  "fiabilite": "mesuré à 17 W ; réglages à 35 W : déduction",
  "mesureDirecte": true,
  "mesurePuissanceW": 17,
  "mesureDate": "23/07/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Starfield",
  "alias": [
   "Starfield",
   "Starfield.exe"
  ],
  "steamAppId": 1716740,
  "donneesInsuffisantes": true,
  "mode": null,
  "resolution": null,
  "upscaler": null,
  "preset": null,
  "reglagesCles": [],
  "planFps": null,
  "fpsAttendus": null,
  "vram": null,
  "amd": [],
  "remarques": "Aucune donnée fiable trouvée sur Xbox Ally X (recherches de 2025 et du 26/11/2026). Partir de la recommandation générale et mesurer.",
  "sources": [],
  "fiabilite": "données insuffisantes",
  "mesureDirecte": false,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "The Outer Worlds 2",
  "alias": [
   "The Outer Worlds 2",
   "TheOuterWorlds2",
   "Outer Worlds 2"
  ],
  "steamAppId": 1449110,
  "donneesInsuffisantes": true,
  "mode": null,
  "resolution": null,
  "upscaler": null,
  "preset": null,
  "reglagesCles": [],
  "planFps": null,
  "fpsAttendus": null,
  "vram": null,
  "amd": [],
  "remarques": "Aucune donnée fiable trouvée sur Xbox Ally X (recherche du 26/11/2026). Partir de la recommandation générale et mesurer.",
  "sources": [],
  "fiabilite": "données insuffisantes",
  "mesureDirecte": false,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Call of Duty: Black Ops 7",
  "alias": [
   "Call of Duty Black Ops 7",
   "CoD Black Ops 7"
  ],
  "steamAppId": 3606480,
  "donneesInsuffisantes": true,
  "mode": null,
  "resolution": null,
  "upscaler": null,
  "preset": null,
  "reglagesCles": [],
  "planFps": null,
  "fpsAttendus": null,
  "vram": null,
  "amd": [],
  "remarques": "Cité comme jouable sur la console par ROG (17/05/2026), sans chiffre. Point de départ possible : la fiche Call of Duty: Black Ops 6 (même série ; transposition non mesurée, déduction). Activision exige TPM 2.0 et Secure Boot pour ce jeu (page d'assistance, contrôlée le 26/11/2026). Ne rien modifier pendant une partie en ligne.",
  "sources": [
   "https://rog.asus.com/in/articles/rog-ally/can-the-rog-xbox-ally-handle-aaa-gaming/",
   "https://news.xbox.com/en-us/2025/11/25/rog-xbox-ally-updates-improvements-november-2025/",
   "https://support.activision.com/articles/trusted-platform-module-and-secure-boot"
  ],
  "fiabilite": "données insuffisantes",
  "mesureDirecte": false,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": true,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Gears of War: E-Day",
  "alias": [
   "Gears of War E-Day",
   "Gears E-Day",
   "GearsOfWarEDay"
  ],
  "steamAppId": 3010850,
  "donneesInsuffisantes": true,
  "mode": null,
  "resolution": null,
  "upscaler": null,
  "preset": null,
  "reglagesCles": [],
  "planFps": null,
  "fpsAttendus": null,
  "vram": null,
  "amd": [],
  "remarques": "NoobFeed (18/10/2026) : environ 11, 17 et 22 fps à 13, 17 et 25 W, réglages non précisés ; gain faible à 35 W. Shaders précompilés annoncés par Microsoft pour ce jeu. FSR 4.1 cité parmi les jeux de l'aperçu (Windows Central, 29/10/2026). Fiche impossible sans les réglages : mesurer.",
  "sources": [
   "https://www.noobfeed.com/articles/xbox-ally-x-vs-x20-faster-new-handheld",
   "https://devblogs.microsoft.com/directx/advanced-shader-delivery-is-available-now-across-hardware",
   "https://www.windowscentral.com/hardware/handheld-gaming-pc/a-year-later-xbox-ally-x-re-review"
  ],
  "fiabilite": "données insuffisantes",
  "mesureDirecte": true,
  "mesurePuissanceW": 25,
  "mesureDate": "18/10/2026",
  "profilXboxParDefaut": null,
  "asd": true,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "CONTROL Resonant",
  "alias": [
   "Control Resonant",
   "ControlResonant"
  ],
  "steamAppId": 3669870,
  "donneesInsuffisantes": true,
  "mode": null,
  "resolution": null,
  "upscaler": null,
  "preset": null,
  "reglagesCles": [],
  "planFps": null,
  "fpsAttendus": null,
  "vram": null,
  "amd": [],
  "remarques": "NoobFeed (18/10/2026) : environ 26 fps à 25 W, réglages non précisés. FSR 4.1 cité parmi les jeux de l'aperçu (Windows Central, 29/10/2026). Mesurer avant de fixer des réglages.",
  "sources": [
   "https://www.noobfeed.com/articles/xbox-ally-x-vs-x20-faster-new-handheld",
   "https://www.windowscentral.com/hardware/handheld-gaming-pc/a-year-later-xbox-ally-x-re-review"
  ],
  "fiabilite": "données insuffisantes",
  "mesureDirecte": true,
  "mesurePuissanceW": 25,
  "mesureDate": "18/10/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "The Witcher 3: Wild Hunt",
  "alias": [
   "The Witcher 3 Wild Hunt",
   "The Witcher 3",
   "Witcher 3",
   "witcher3.exe"
  ],
  "steamAppId": 292030,
  "donneesInsuffisantes": true,
  "mode": null,
  "resolution": null,
  "upscaler": null,
  "preset": null,
  "reglagesCles": [],
  "planFps": null,
  "fpsAttendus": null,
  "vram": null,
  "amd": [],
  "remarques": "Windows Central (29/10/2026) : 1080p à 60 fps, mode et réglages non précisés. PCGH ne publie que l'autonomie (Medium, FSR 2 Qualité). FSR 4.1 cité parmi les jeux de l'aperçu. Mesurer avant de fixer des réglages.",
  "sources": [
   "https://www.windowscentral.com/hardware/handheld-gaming-pc/a-year-later-xbox-ally-x-re-review",
   "https://www.pcgameshardware.de/Handheld-PC-Hardware-279763/Tests/Asus-ROG-Xbox-Ally-X-mit-Ryzen-Z2-AI-Extreme-Preis-Release-Steam-1484282/"
  ],
  "fiabilite": "données insuffisantes",
  "mesureDirecte": true,
  "mesurePuissanceW": null,
  "mesureDate": "29/10/2026",
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 },
 {
  "nom": "Grand Theft Auto V Enhanced",
  "alias": [
   "Grand Theft Auto V Enhanced",
   "GTA V Enhanced"
  ],
  "steamAppId": 3240220,
  "donneesInsuffisantes": true,
  "mode": null,
  "resolution": null,
  "upscaler": null,
  "preset": null,
  "reglagesCles": [],
  "planFps": null,
  "fpsAttendus": null,
  "vram": null,
  "amd": [],
  "remarques": "Édition distincte de la version d'origine : aucune mesure trouvée sur Xbox Ally X. La fiche « Grand Theft Auto V Legacy » ne s'applique pas telle quelle. Partir de la recommandation générale et mesurer.",
  "sources": [],
  "fiabilite": "données insuffisantes",
  "mesureDirecte": false,
  "mesurePuissanceW": null,
  "mesureDate": null,
  "profilXboxParDefaut": null,
  "asd": null,
  "configFichier": null,
  "repliNuage": false
 }
]
'@
$script:BaseJeux = @()
foreach ($e in ($JsonJeux | ConvertFrom-Json)) { $script:BaseJeux += $e }
# ===== module reseau : donnees =====
# ---------- Module Réseau : textes des guides et fiche des logiciels tiers ----------
# Sources : rapport de recherche axe 4 (26/11/2026) et P1-12 de l'axe 1. Étiquettes de fiabilité :
# [officiel] Microsoft, Xbox, ASUS ou éditeur ; [mesuré] test chiffré publié ; [presse] source secondaire ;
# [communauté] forum ou dépôt tiers ; [déduction] raisonnement non vérifié sur la console.

$script:ResTexteGuideWifi = @'
BOX ET WI-FI : GUIDE PAS À PAS (sources consultées le 26/11/2026)
Fiabilité : [officiel] Microsoft, Xbox, ASUS ; [mesuré] test chiffré ; [presse] source secondaire ; [communauté] forum ; [déduction] non vérifié sur la console.

1. Box : vérifiez qu’elle diffuse en 5 GHz et, si possible, en 6 GHz (Wi-Fi 6E ou 7). [officiel pour le 5 GHz, Xbox Wire 19/12/2025, mis à jour le 16/11/2026]
2. Donnez un nom distinct au réseau 5 GHz (ou 6 GHz), ou désactivez la fusion des bandes, pour que la console ne se connecte qu’à lui. Sur une box bi-bande, Microsoft demande de se connecter au seul réseau 5 GHz. [officiel]
3. 6 GHz : la sécurité WPA3 y est obligatoire, le WPA2 n’y fonctionne pas. Un réseau 6 GHz séparé évite de déconnecter d’anciens appareils. [presse, guide Cisco Meraki 24/11/2026 ; déduction pour le réseau séparé]
4. Reliez la Xbox Series S à la box par un câble Ethernet. [officiel]
5. Jouez dans la même pièce que la box ou que le point d’accès principal ; évitez un répéteur sans fil entre les deux. [déduction ; presse pour « près du routeur », Windows Central 03/11/2025]
6. Sur l’Ally X : Paramètres > Réseau et Internet > Wi-Fi > Gérer les réseaux connus : supprimez le réseau 2,4 GHz de la box pour éviter un basculement automatique (bouton « Réseaux Wi-Fi connus » de l’onglet Wi-Fi). [déduction]
7. Pilotes : mise à jour par Armoury Crate SE, puis MyASUS ; catalogue Microsoft Update seulement en cas de déconnexions répétées, en notant la version d’avant. [presse, Windows Central 07/12/2025, cas unique]
8. Dans l’Optimiseur : onglet Wi-Fi (lecture de la connexion), puis « Performances maximales sur secteur » ci-dessous, puis onglet Test de connexion (60 s).
9. Si le test signale des pics réguliers : activez le mode flux ci-dessous et refaites le test ; ne le gardez que si les pics diminuent.
10. Débit : mesurez-le avec Fast.com ou Speedtest (onglet Test de connexion). Microsoft exige au moins 20 Mbit/s pour le jeu en nuage ; visez nettement plus pour le 1440p, dont le flux monte jusqu’à 27 Mbit/s. [officiel pour 20 Mbit/s ; presse 01/10/2025 pour 27 Mbit/s]

REPÈRES
- Carte de l’Ally X : MediaTek MT7922, Wi-Fi 6E tri-bande 2x2, 160 MHz. [officiel ASUS ; mesuré Notebookcheck 16/10/2025]
- Notebookcheck a mesuré environ 1,7 Gbit/s dans chaque sens face à un routeur haut de gamme (distance non indiquée) : la liaison Wi-Fi ne limite pas un flux de 27 Mbit/s, c’est la stabilité qui compte. [mesuré ; déduction]
- Passer du 2,4 GHz au 5 ou 6 GHz est le conseil officiel ; aucun gain chiffré n’est publié pour l’Ally X.
- La lecture du nom du réseau et des débits exige, depuis Windows 11 24H2, l’autorisation de localisation. [officiel, Microsoft Learn 30/05/2025]

À NE PAS FAIRE
- Les « astuces » de registre réseau (NetworkThrottlingIndex, SystemResponsiveness, TcpAckFrequency, TCPNoDelay) : sans effet ou contredites par la documentation Microsoft. L’Optimiseur ne les écrit jamais.
- Couper la configuration automatique du Wi-Fi (netsh wlan set autoconfig) : plus de reconnexion automatique tant qu’elle n’est pas rétablie. Le mode flux de l’Optimiseur passe par l’API Wi-Fi, que Windows rétablit seul à la déconnexion. [officiel pour l’API ; déduction pour netsh]
- Ouvrir ou rediriger des ports sur la box pour jouer à la maison : inutile, et cela expose la console. [officiel éditeur Better xCloud ; déduction]
- Désactiver le service de géolocalisation : la lecture du Wi-Fi pourrait en dépendre (non documenté, à tester). [déduction]
- Installer un pilote MediaTek d’une autre famille (MT7925 / MT7927, série RZ7xx) : il ne vise pas la carte MT7922. [communauté]
'@

$script:WifiTextePilotes = @'
Ordre conseillé pour mettre à jour les pilotes Wi-Fi et Bluetooth : Armoury Crate SE, puis MyASUS. Le catalogue Microsoft Update seulement si des déconnexions persistent : une console qui ne se reconnectait pas au Wi-Fi à l’allumage a été réparée ainsi (Windows Central, 07/12/2025, cas unique) ; ce pilote n’est pas validé par ASUS pour la console. [presse ; déduction]
Avant tout changement, notez la version ci-dessus : retour possible par Gestionnaire de périphériques > carte > Pilote > Restaurer le pilote.
Repère communautaire (forum ROG) pour la famille MT7921 / MT7922 : pilote Wi-Fi 3.5.0.1349 du 22/09/2025, pilote Bluetooth 1.1044.0.556 du 17/09/2025 ; un utilisateur relie ce pilote Bluetooth à des déconnexions de manette Xbox sur une autre carte. Version la plus récente au 26/11/2026 : inconnue. [communauté]
Bluetooth : 5.4 selon ASUS, 5.2 relevé par Notebookcheck. [officiel / mesuré, divergence]
'@

$script:NuageTexteGuide = @'
XBOX CLOUD GAMING : LA MEILLEURE IMAGE SUR L’ALLY X (sources consultées le 26/11/2026)

CE QU’IL FAUT SAVOIR
- Voie principale : l’application Xbox pour PC ; sur PC et consoles portables, le jeu en nuage passe par l’application dédiée. [officiel, Xbox Wire 19/12/2025, mis à jour le 16/11/2026]
- 1440p et débit relevé : réservés au Game Pass Ultimate, pour les jeux et les régions pris en charge ; disponibles dans l’application Xbox pour PC et sur les consoles portables depuis février 2026. [officiel, Xbox Wire 25/02/2026]
- Choix manuel de la résolution avant le lancement, pour certains jeux, jusqu’au 1440p en Ultimate. [officiel, 25/11/2025 ; emplacement exact dans l’application non vérifié]
- Débit maximal rapporté : 27 Mbit/s ; la plupart des flux tournent autour de 10 Mbit/s. [presse, 01/10/2025]
- 60 images par seconde dans les nouveaux flux ; certains jeux reviennent à l’ancienne version Series S à 30 images par seconde. [presse, 03/11/2025]
- Quota d’heures de jeu en nuage chaque mois : 5, 10 et 15 heures pour Essential, Premium et Ultimate, avec des blocs d’heures à l’achat. Chiffres lus au travers d’un outil de résumé : vérifiez-les sur votre compte. [officiel, à vérifier]
- L’écran de l’Ally X est en 1080p : un flux 1440p ramené à 1080p devrait paraître plus net, mais rien ne le mesure. [déduction]
- Non trouvé : codec vidéo utilisé en 2026, résolution servie en Essential et en Premium, statistiques de flux dans l’application Xbox pour PC.

PAS À PAS
1. Vérifiez votre formule : le 1440p et le débit le plus élevé demandent le Game Pass Ultimate. [officiel]
2. Préparez la session : mettez Windows Update en pause, suspendez les téléchargements de Steam et de l’application Xbox, puis « Préparer une session de jeu » (onglet Optimiser le Wi-Fi, carte « Avant une session de streaming »). [déduction]
3. Ouvrez l’application Xbox (bouton ci-dessous). [officiel]
4. Sur la fiche du jeu, avant le lancement, choisissez la résolution la plus haute proposée (1440p si elle apparaît). [officiel ; emplacement non vérifié]
5. Jouez avec les commandes intégrées ; avec une manette Bluetooth, restez impérativement en 5 ou 6 GHz. [déduction]
6. Réseau : Ally X en 5 ou 6 GHz près de la box ; test de connexion avant et après chaque changement.

NAVIGATEUR
- Un nouveau site, play.xbox.com, remplace progressivement xbox.com/play : début novembre 2026, des utilisateurs y sont redirigés. [officiel / officiel éditeur]
- Clarity Boost d’Edge (netteté ajoutée par le navigateur) : fonction annoncée en 2021, réservée à Edge, non revérifiée en 2026. Ne la cumulez pas avec la netteté de Better xCloud. [officiel, ancien, 29/11/2021 ; officiel éditeur]
'@

$script:NuageTexteBetterXcloud = @'
OPTION AVANCÉE : BETTER XCLOUD DANS EDGE (netteté et statistiques)
L’Optimiseur n’installe rien. Script tiers, non pris en charge par Microsoft : à vos risques. Il ne rend pas le flux plus puissant ; aucune mesure publiée ne montre une meilleure image que le client officiel.

INSTALLATION (adresse officielle uniquement : better-xcloud.github.io ou le dépôt GitHub de l’auteur ; de faux sites existent)
1. Edge : installez l’extension Tampermonkey depuis la boutique des extensions d’Edge.
2. Ouvrez edge://extensions > Détails de Tampermonkey > activez « Autoriser les scripts utilisateur ».
3. Installez Better xCloud depuis better-xcloud.github.io (bouton « Better xCloud »).
4. Ouvrez xbox.com/play dans Edge (bouton ci-dessus) ; si le site redirige vers play.xbox.com : menu du profil > « Exit preview ». Le script ne fonctionne que sur l’ancien site ; son adaptation au nouveau est en cours. [officiel éditeur, 07/11/2026]
[presse, Windows Central 30/03/2026 ; officiel éditeur]

RÉGLAGES CONSEILLÉS [officiel éditeur]
- Rendu WebGL2 avec la netteté AMD CAS ; configuration du rendu « Par défaut » ou « Basse consommation » (« hautes performances » n’améliore pas l’image).
- Ne fixez pas de débit maximal : ce réglage sert seulement à limiter.
- Laissez « empêcher la baisse de résolution » désactivé : risque de pertes d’images et de paquets.
- Désactivez le Clarity Boost d’Edge s’il est actif.
- Pendant le jeu, la barre de statistiques doit montrer un débit proche du maximum, un temps de décodage stable et un compteur de paquets perdus qui n’augmente pas (seuils non publiés).
'@

$script:NuageTexteDistance = @'
LECTURE À DISTANCE DEPUIS LA XBOX SERIES S (sources consultées le 26/11/2026)

CE QU’IL FAUT SAVOIR
- Version publique : 1080p. Depuis le 09/09/2026, un test Insider (anneaux Alpha et Alpha Skip-Ahead) monte jusqu’au 1440p avec un débit relevé, si la console affiche en 1440p ou en 4K. Disponibilité publique au 26/11/2026 : non confirmée. [officiel, Xbox Wire 09/09/2026 ; Series S concernée selon la presse, 14/09/2026]
- Pas d’abonnement ni de quota d’heures. [presse, 09/09/2026]
- Exigences : fonctions à distance activées, 5 GHz, 10 Mbit/s en réception, Windows 10 ou 11 en version 22H2 ou plus. [officiel, xbox.com, non daté]
- L’écran de l’Ally X est en 1080p : le 1440p n’apporterait au mieux qu’une image un peu plus nette par réduction d’échelle et un débit plus élevé. [déduction]

PAS À PAS
1. Console : Paramètres > Appareils et connexions > Fonctionnalités à distance > cochez « Activer les fonctionnalités à distance ». [presse, 06/03/2023, ancienne]
2. Console : Options d’alimentation > « Veille » (menu situé dans Paramètres > Général, à vérifier). Ce mode consomme davantage que l’arrêt complet. [presse, 2023 ; déduction pour l’emplacement]
3. Console : reliez-la à la box en Ethernet ; suspendez ses téléchargements avant de jouer. Une option Insider permet de les poursuivre pendant un flux (Paramètres > Jeu en nuage > Préférences de diffusion) : pour la meilleure image, mieux vaut les suspendre. [officiel pour Ethernet et l’option ; déduction pour la suspension]
4. Console : résolution d’affichage d’au moins 1080p (Paramètres > Général > Options TV et affichage) ; 1440p ou 4K seulement si la console est inscrite au programme Insider (anneaux Alpha), pour profiter du test 1440p. [officiel]
5. Ally X : application Xbox > Ma bibliothèque ou menu de la console > « Lecture à distance » ; laissez la qualité sur « Auto » : la lecture à distance choisit alors la résolution et le débit les plus élevés possibles. [officiel pour « Auto » ; chemin de menu non vérifié]
6. Ally X en 5 ou 6 GHz, dans la même pièce que la box ; mode flux si des pics de latence persistent (onglet Optimiser le Wi-Fi).
7. Repli si l’application Xbox pose problème : Edge sur xbox.com/remoteplay (bouton ci-dessous), puis XStreaming ou Greenlight (installeur pris sur GitHub, empreinte SHA-256 vérifiée : onglet Jeu en nuage). [officiel ; communauté]
8. N’ouvrez pas de ports sur la box pour jouer à la maison : la redirection ne sert qu’à jouer hors de chez soi. [officiel éditeur Better xCloud]
- Better xCloud permet aussi la lecture à distance dans le navigateur, y compris les jeux Xbox 360 en 1080p. [officiel éditeur]
- Le « Remote Play » d’Armoury Crate SE 3 (bêta) diffuse d’un PC vers la console, pas depuis une Xbox. [officiel, 15/10/2026]
'@

$script:ResTexteStation = @'
STATION D’ACCUEIL, BLUETOOTH, 2,4 GHz, RÉPÉTEURS
- L’Ally X n’a pas de port Ethernet : un port USB4 (conforme Thunderbolt 4) et un port USB 3.2 Gen 2 de type C. Une station d’accueil ou un adaptateur USB avec prise Ethernet permet le câble. [officiel ASUS]
- Sur station d’accueil, préférez le câble : Microsoft recommande Ethernet pour le jeu en nuage. La ligne ci-dessus indique si la route par défaut passe par lui. [officiel ; déduction]
- Manette ou casque Bluetooth : Wi-Fi en 5 ou 6 GHz obligatoire. Des utilisateurs de Windows 11 signalent un son Bluetooth haché quand le Wi-Fi est en 2,4 GHz (fil du 18/08/2026). La carte MT7922 réunit Wi-Fi et Bluetooth sur une même puce, d’où un partage possible de la radio en 2,4 GHz. [communauté ; déduction]
- Casque à dongle 2,4 GHz : éloignez le dongle et évitez le Wi-Fi en 2,4 GHz. [déduction]
- Répéteur ou réseau maillé : reliez si possible le point d’accès secondaire par câble ; un répéteur sans fil ajoute un saut radio. Aucune mesure récente trouvée (répéteurs, maillage, CPL). [déduction]
- Partage de connexion d’un téléphone : solution de dépannage seulement. [déduction]
'@

# Fiche « logiciels tiers » (P4-09) : l'application n'installe rien ; adresses officielles uniquement
$script:NuageTiers = @(
    @{ Nom = 'Better xCloud (redphx)'
       Forme = 'Script pour Edge ou Chrome (via Tampermonkey), application Android. Licence MIT.'
       Maintenance = 'Version 6.7.13 du 7 novembre (2026, année déduite). Auteur peu disponible ; ne fonctionne que sur l’’ancien site xbox.com/play, adaptation à play.xbox.com en cours (éditeur, 07/11/2026).'
       Apport = 'Résolution cible, netteté AMD CAS (WebGL2), barre de statistiques, maintien du 1080p, lecture à distance dans le navigateur (jeux Xbox 360 en 1080p).'
       Risques = 'Tiers non affilié, accès à la session Xbox ; peut cesser de fonctionner à tout moment ; faux sites (betterxcloud.com, betterxcloud.net). L’’auteur affirme l’’absence de bannissement ; aucune déclaration de Microsoft.'
       Avis = 'Option pour la netteté et les statistiques, pas voie par défaut. Aucune mesure publiée d’’une meilleure image que le client officiel.'
       Lien = 'BetterXcloud' },
    @{ Nom = 'XStreaming (Geocld)'
       Forme = 'Application de bureau Windows, macOS, Linux. Licence MIT.'
       Maintenance = 'Version 1.10.3 du 4 novembre (2026, année déduite).'
       Apport = 'Jeu en nuage et lecture à distance depuis Series X et S, 1080p, vibrations (gâchettes comprises), IPv6.'
       Risques = 'Non affilié à Microsoft ; installeur et signature de code non documentés ; connexion du compte Microsoft dans une application tierce.'
       Avis = 'Repli pour la lecture à distance si l’’application Xbox pose problème. Aucun test chiffré ne prouve une meilleure image.'
       Lien = 'XStreaming' },
    @{ Nom = 'Greenlight (unknownskl)'
       Forme = 'Application de bureau. Licence MIT.'
       Maintenance = 'Version 2.4.2 du 05/06/2026 : installeur .exe et archive zip avec empreintes SHA-256 publiées.'
       Apport = 'Jeu en nuage et lecture à distance ; statistiques de débogage (touche ~, clavier nécessaire : images décodées, latence, file d’’attente) ; vibrations en nuage.'
       Risques = 'Non affilié à Microsoft ; signature de code non mentionnée ; compte Microsoft dans une application tierce.'
       Avis = 'Repli, après l’’application Xbox et le navigateur. Vérifiez l’’empreinte SHA-256 publiée avant d’’installer.'
       Lien = 'Greenlight' }
)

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
                                </StackPanel>
                            </Border>
                        </StackPanel>
                    </ScrollViewer>
                </TabItem>

<!-- module console -->
                <!-- ===================== BILAN (module console) ===================== -->
                <TabItem x:Name="OngletBilan" Header="Bilan">
                    <TabControl x:Name="OngletsBil" Margin="12">

                        <!-- Sous-onglet : Avant de jouer -->
                        <TabItem x:Name="OngletBilAvant" Header="Avant de jouer">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Avant de jouer : bilan de la console"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Un seul écran de contrôles, en lecture seule. Chaque ligne indique un état (Bon, À voir, À corriger, Information), un détail chiffré et, quand c’est possible, un bouton vers le réglage. Les versions sont comparées à des références datées du 26/11/2026 : une version plus récente peut exister. Les valeurs marquées « à valider » viennent d’emplacements non documentés par Microsoft ou ASUS, ou non encore vérifiés sur la console."/>
                                            <TextBlock x:Name="TxtBilResume" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10" Text="Bilan non encore réalisé."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnBilActualiser" Style="{StaticResource BoutonPrincipal}" Content="Actualiser le bilan"/>
                                            </WrapPanel>
                                            <StackPanel x:Name="PanBilControles" Margin="0,6,0,0"/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Sous-onglet : Mode Xbox -->
                        <TabItem x:Name="OngletXbm" Header="Mode Xbox">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="État du mode Xbox"/>
                                            <TextBlock x:Name="TxtXbmEtat" TextWrapping="Wrap" LineHeight="21" Margin="0,0,0,10" Text="État non lu."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Le mode Xbox (ancien nom : expérience plein écran) remplace le bureau par l’application Xbox. Selon Microsoft, quand l’entrée en mode Xbox au démarrage est activée, Windows limite les processus d’arrière-plan et les applications de démarrage ne se lancent qu’au premier passage par le bureau. ASUS annonce jusqu’à 2 Go de mémoire rendus aux jeux (chiffre annoncé, variable selon le jeu, sans banc d’essai publié) ; les tests publiés montrent peu ou pas de gain d’images par seconde : le bénéfice porte sur la mémoire. Une fois chargé, le bureau ne se décharge pas : après un passage par le bureau, Windows propose de redémarrer pour retrouver ces optimisations.&#x0a;Réglage : Paramètres &gt; Jeux &gt; Mode Xbox (application d’accueil, entrée en mode Xbox au démarrage). Raccourci clavier pour entrer ou sortir : Win + F11. Windows 11 24H2 au minimum."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnXbmRedemarrer" Style="{StaticResource BoutonPrincipal}" Content="Redémarrer maintenant"/>
                                                <Button x:Name="BtnXbmActualiser" Content="Actualiser"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Applications au démarrage en mode Xbox"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Selon Microsoft, chaque application peut prendre trois états dans Paramètres &gt; Applications &gt; Démarrage : démarrer à l’ouverture de session (elle tourne alors aussi en mode Xbox), démarrer seulement à la sortie vers le bureau, ou désactivée. Avec l’entrée en mode Xbox au démarrage, les applications ne démarrent qu’au premier passage par le bureau. L’état intermédiaire se règle uniquement dans Paramètres (son stockage n’est pas documenté) : l’onglet Démarrage de l’Optimiseur ne le modifie jamais. Conseil : lanceurs de jeux (Steam, Epic, EA, Ubisoft, Battle.net) à la sortie vers le bureau ou désactivés. Dans ce mode, Steam ne se lance pas au démarrage, même s’il est configuré pour (HotHardware)."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnXbmDemarrage" Content="Paramètres : applications au démarrage"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Lancer l’Optimiseur depuis le mode Xbox"/>
                                            <TextBlock Foreground="#B54708" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,8" Text="Non testé : le comportement de la demande de droits administrateur dans ce mode n’est pas documenté."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Depuis la mise à jour d’avril 2026, la bibliothèque de l’application Xbox a un bouton « + » pour ajouter un jeu ou une application : nom, image, cible et options de ligne de commande sont modifiables (Xbox Wire, 30/04/2026). La cible doit être un fichier .exe (Notebookcheck, constat sur une préversion). Lancer l’Optimiseur ainsi évite de charger le bureau avant de jouer (gain non mesuré). À vérifier sur la console : l’Optimiseur se relance lui-même en administrateur, Windows affiche alors sa demande d’autorisation, dont l’usage à la manette ou au doigt dans ce mode n’est pas connu ; l’application Xbox peut aussi considérer le lancement comme terminé dès que le premier processus se ferme."/>
                                            <TextBlock Text="Cible" FontWeight="SemiBold"/>
                                            <TextBox x:Name="TxtXbmCible" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="6" Margin="0,2,0,8" BorderBrush="#E5E7EB"/>
                                            <TextBlock Text="Arguments (options de ligne de commande)" FontWeight="SemiBold"/>
                                            <TextBox x:Name="TxtXbmArguments" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="6" Margin="0,2,0,8" BorderBrush="#E5E7EB"/>
                                            <TextBlock x:Name="TxtXbmChemin" Foreground="#B42318" TextWrapping="Wrap" Margin="0,0,0,8" Visibility="Collapsed"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnXbmCopierCible" Content="Copier la cible"/>
                                                <Button x:Name="BtnXbmCopierArguments" Content="Copier les arguments"/>
                                            </WrapPanel>
                                            <TextBlock TextWrapping="Wrap" LineHeight="21" Margin="0,4,0,0" Text="Bibliothèque de l’application Xbox (libellés exacts à vérifier sur la console) :&#x0a;1. Ouvrez l’application Xbox, puis votre bibliothèque.&#x0a;2. Choisissez le bouton « + » (ajouter un jeu ou une application).&#x0a;3. Cible : collez la cible ci-dessus (powershell.exe de Windows PowerShell 5.1).&#x0a;4. Options de ligne de commande : collez les arguments ci-dessus.&#x0a;5. Nom : Optimiseur PC ; image facultative.&#x0a;&#x0a;Bibliothèque d’Armoury Crate SE (source secondaire) : Options &gt; Add Game/App to library, puis choisissez le même fichier powershell.exe. Si aucun champ n’accepte les arguments, cette voie ne convient pas : utilisez la bibliothèque Xbox.&#x0a;&#x0a;Si vous déplacez le dossier de l’Optimiseur, refaites l’ajout : le chemin du script fait partie des arguments. Après un passage par le bureau, redémarrez la console avant une longue session."/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Sous-onglet : Batterie et veille -->
                        <TabItem x:Name="OngletBatVei" Header="Batterie et veille">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Batterie sur secteur : limite de charge à 80 %"/>
                                            <TextBlock x:Name="TxtBatEtat" TextWrapping="Wrap" LineHeight="21" Margin="0,0,0,10" Text="État non lu."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Pour un usage presque toujours branché, ASUS propose le Battery Care Mode : la charge s’arrête à 80 %, ce qui réduit l’usure de la batterie sur un an, deux ans ou plus, au prix d’une autonomie plus courte. Pour un déplacement, l’Instant Full-Charge Mode autorise une charge à 100 % pendant 24 heures, puis la limite revient. Selon ASUS, en jeu sur secteur, le courant contourne la batterie (le moment exact où ce contournement s’active n’est pas documenté). Seul le palier de 80 % est attesté sur cette console."/>
                                            <TextBlock TextWrapping="Wrap" LineHeight="21" Margin="0,0,0,10" Text="Réglage (emplacement à vérifier sur la console ; libellés français non vérifiés) :&#x0a;1. Armoury Crate SE &gt; Paramètres : cherchez « Battery Care » (rubrique en fin de section Paramètres selon la FAQ ASUS, version 2.1.10.0 ; en version 3, probablement Power Management &gt; Charging).&#x0a;2. Activez la limite à 80 %.&#x0a;3. Avant un déplacement : Instant Full-Charge Mode (charge complète pendant 24 heures).&#x0a;À défaut : MyASUS &gt; Paramètres de l’appareil &gt; Power &amp; Performance (FAQ générique ASUS, autres appareils).&#x0a;L’Optimiseur n’écrit jamais ce réglage : il se fait dans l’outil ASUS."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnBatActualiser" Content="Actualiser"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Veille et rangement"/>
                                            <TextBlock x:Name="TxtVeiEtat" TextWrapping="Wrap" LineHeight="21" Margin="0,0,0,10" Text="État non lu."/>
                                            <TextBlock Style="{StaticResource Note}" Text="ASUS conseille, sur les modèles Xbox, de régler le bouton d’alimentation sur la veille prolongée : une console en veille prolongée ou éteinte ne consomme rien. Contreparties : une reprise plus lente qu’après une veille simple, et l’écriture de la mémoire sur le SSD à chaque mise en veille prolongée. Sur secteur, à la maison, la veille simple suffit ; la veille prolongée sert surtout avant de ranger la console."/>
                                            <TextBlock Foreground="#B54708" TextWrapping="Wrap" Margin="0,0,0,10" Text="Ne rangez pas la console en veille simple dans son étui ou dans un sac : un utilisateur a relevé 88 °C à l’intérieur (témoignage relayé). Préférez la veille prolongée ou l’arrêt."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Armoury Crate SE propose aussi deux réglages d’hibernation automatique : Modern Standby Assistant (veille prolongée après un temps de veille, durée non précisée par ASUS) et Extreme Standby Mode, dans Paramètres &gt; Performance &gt; Eco Assist (le guide ASUS cite aussi Performance &gt; Mode de fonctionnement &gt; Eco Assist). L’Optimiseur ne les modifie pas."/>
                                            <CheckBox x:Name="ChkVeiSecteur" Content="Appliquer aussi sur secteur (par défaut : sur batterie seulement)" Margin="0,0,0,8"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnVeiAppliquer" Style="{StaticResource BoutonPrincipal}" Content="Bouton d’alimentation = veille prolongée"/>
                                                <Button x:Name="BtnVeiRestaurer" Content="Rétablir le réglage d’origine"/>
                                                <Button x:Name="BtnVeiParametres" Content="Paramètres d’alimentation"/>
                                                <Button x:Name="BtnVeiActualiser" Content="Actualiser"/>
                                            </WrapPanel>
                                            <TextBlock x:Name="TxtVeiSauvegarde" Style="{StaticResource Note}" Text="Réversible : les valeurs d’origine du bouton sont sauvegardées dans C:\ProgramData\OptimiseurPC avant toute modification. L’Optimiseur n’active ni ne désactive jamais la veille prolongée elle-même."/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Sous-onglet : Système -->
                        <TabItem x:Name="OngletSys" Header="Système">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Mémoire : contrôles"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Lecture seule. Un bouton de retour au réglage d’usine n’apparaît que si un réglage anormal est détecté (confirmation demandée, configuration d’origine sauvegardée dans C:\ProgramData\OptimiseurPC, journal). Microsoft : la limite de validation est la somme de la mémoire physique et des fichiers d’échange ; si la charge l’atteint, le système et les programmes peuvent se figer ou planter ; un fichier géré par le système grossit quand la charge atteint 90 % de la limite. Ne désactivez jamais le fichier d’échange. Aucune documentation Microsoft consultée ne recommande de désactiver la compression mémoire ou SysMain pour le jeu."/>
                                            <StackPanel x:Name="PanSysMemoire"/>
                                            <TextBlock x:Name="TxtSysSauvegarde" Style="{StaticResource Note}" Margin="0,10,0,6" Visibility="Collapsed"/>
                                            <WrapPanel Margin="0,6,0,0">
                                                <Button x:Name="BtnSysRestaurer" Content="Revenir à l’état d’avant" IsEnabled="False"/>
                                                <Button x:Name="BtnSysActualiser" Content="Actualiser"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Réglages Windows pour le jeu"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Lecture seule : rien n’est modifié ici, chaque ligne ouvre la page de Paramètres correspondante. Recommandations de Windows Central pour cette console (16/10/2025, source secondaire, sans mesure) : optimisations pour les jeux en fenêtre, fréquence d’actualisation variable, planification GPU à accélération matérielle et 120 Hz. Les valeurs sont lues dans le registre, à des emplacements relevés par la communauté : à valider. Aucun test chiffré récent du Mode Jeu ou de la planification GPU sur cette console n’a été trouvé."/>
                                            <TextBlock x:Name="TxtSysCompte" Foreground="#B54708" TextWrapping="Wrap" Margin="0,0,0,8" Visibility="Collapsed"/>
                                            <StackPanel x:Name="PanSysReglages"/>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Versions installées"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Versions lues sur la console, à côté de références datées du 26/11/2026 : une version plus récente peut exister, aucun verdict « à jour » n’est donné. L’Optimiseur ne met rien à jour. Voies officielles : Windows Update ; Armoury Crate SE &gt; Centre de mise à jour (BIOS, pilote graphique, Armoury Crate ; chargeur branché pour le BIOS, sans éteindre la console) ; Microsoft Store &gt; Bibliothèque (application Xbox, Game Bar). Ne bloquez jamais Windows Update : les nouveautés de la console passent par Windows, l’application Xbox, la Game Bar et Armoury Crate SE."/>
                                            <StackPanel x:Name="PanSysVersions"/>
                                            <WrapPanel Margin="0,10,0,0">
                                                <Button x:Name="BtnSysWindowsUpdate" Content="Windows Update"/>
                                                <Button x:Name="BtnSysStore" Content="Microsoft Store : mises à jour"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Sous-onglet : Écran et téléviseur -->
                        <TabItem x:Name="OngletEcr" Header="Écran et téléviseur">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Écran intégré"/>
                                            <TextBlock x:Name="TxtEcrEtat" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10" Text="Fréquence non lue."/>
                                            <TextBlock TextWrapping="Wrap" LineHeight="21" Margin="0,0,0,10" Text="1. Restez en 120 Hz avec FreeSync : les plafonds de 30 et 40 images par seconde divisent 120, ce qui donne un affichage régulier.&#x0a;2. Laissez le HDR désactivé sur l’écran intégré : la dalle est de classe sRGB, autour de 500 cd/m² mesurés (déduction sur les mesures publiées)."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnEcrAffichage" Content="Paramètres : affichage avancé"/>
                                                <Button x:Name="BtnEcrActualiser" Content="Actualiser"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Station d’accueil et téléviseur"/>
                                            <TextBlock TextWrapping="Wrap" LineHeight="21" Text="1. Au branchement d’un écran externe, l’écran intégré s’éteint tout seul (ASUS, 01/05/2026).&#x0a;2. La ROG Bulwark Dock active la fréquence variable et le mode faible latence automatique sur les téléviseurs compatibles ; la ROG 100W Gaming Charger Dock active le mode faible latence.&#x0a;3. Résolution, fréquence et mode de projection se règlent dans le widget Display (Affichage) de la Game Bar.&#x0a;4. La première manette externe appairée devient le joueur 1 : appairez-la avant de brancher la station."/>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Auto SR (super-résolution automatique)"/>
                                            <TextBlock TextWrapping="Wrap" LineHeight="21" Text="Selon Microsoft (blog DirectX du 10/11/2026), Auto SR est disponible sur l’écran intégré, y compris sur batterie. Il se règle dans la Game Bar (widget d’affichage, rubrique graphique) et demande le paquet Auto Super Resolution du Microsoft Store. Microsoft signale un résultat moins favorable en 1080p sur l’écran intégré. Le mode Performance et l’association avec Auto HDR arrivent progressivement. Auto SR coûte une image de latence (Microsoft, 30/04/2026) : à éviter dans les jeux compétitifs (déduction).&#x0a;Ordre conseillé : mise à l’échelle du jeu d’abord ; Auto SR pour un jeu DirectX 11 ou 12 sans bonne mise à l’échelle ; RSR en dernier recours."/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>
                    </TabControl>
                </TabItem>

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

<!-- module jeux -->
                <!-- ===================== JEUX ===================== -->
                <TabItem x:Name="OngletJeux" Header="Jeux">
                    <DockPanel Margin="12">
                        <TextBlock DockPanel.Dock="Top" Style="{StaticResource Note}" Text="Jeux détectés (Steam, Xbox / Game Pass y compris sur carte microSD, Epic, EA, Ubisoft, GOG, Battle.net). Choisissez une priorité puis un jeu : la fiche donne les réglages Armoury Crate, jeu et AMD Software, chacun avec sa fiabilité (mesuré, source secondaire, déduction). Sous-onglets : vos notes, les réglages publiés par ROG Ally Life, et la sauvegarde des réglages du jeu."/>
                        <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,6">
                            <TextBlock Text="Priorité :" VerticalAlignment="Center" Margin="0,0,8,8"/>
                            <ComboBox x:Name="ComboPriorite" Width="330" Margin="0,0,8,8" VerticalContentAlignment="Center"/>
                            <Button x:Name="BtnJeuxDetecter" Style="{StaticResource BoutonPrincipal}" Content="Détecter les jeux"/>
                            <Button x:Name="BtnJeuxRal" Content="Réglages ROG Ally Life" ToolTip="Cherche le jeu sélectionné sur rogallylife.com et ouvre sa page de réglages dans le navigateur (Xbox Ally X en priorité)."/>
                            <Button x:Name="BtnJeuxCopier" Content="Copier la fiche"/>
                            <Button x:Name="BtnJeuxExporter" Content="Exporter toutes les fiches"/>
                            <CheckBox x:Name="ChkJeuxFicheAuto" Content="Afficher la fiche au lancement d’un jeu" VerticalAlignment="Center" VerticalContentAlignment="Center" Margin="4,0,8,8" ToolTip="Vérification toutes les 20 secondes, suspendue pendant les tâches de fond. Seul un jeu lancé après l’activation est reconnu."/>
                        </WrapPanel>
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="480" MinWidth="280"/>
                                <ColumnDefinition Width="10"/>
                                <ColumnDefinition Width="*" MinWidth="380"/>
                            </Grid.ColumnDefinitions>
                            <DataGrid x:Name="GrilleJeux" Grid.Column="0" SelectionMode="Single" IsReadOnly="True">
                                <DataGrid.Columns>
                                    <DataGridTextColumn Header="Jeu" Binding="{Binding Nom}" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                    <DataGridTextColumn Header="Plateforme" Binding="{Binding Source}" Width="110"/>
                                    <DataGridTextColumn Header="Lecteur" Binding="{Binding Info}" Width="58"/>
                                    <DataGridTextColumn Header="MàJ" Binding="{Binding Avis}" Width="44"/>
                                    <DataGridTextColumn Header="Fiche" Binding="{Binding Etat}" Width="82"/>
                                </DataGrid.Columns>
                            </DataGrid>
                            <GridSplitter Grid.Column="1" Width="10" HorizontalAlignment="Stretch" VerticalAlignment="Stretch" Background="Transparent" ResizeDirection="Columns" ToolTip="Glisser pour élargir la liste ou la fiche"/>
                            <TabControl x:Name="TabJeuxDetail" Grid.Column="2">
                                <TabItem Header="Fiche">
                                    <TextBox x:Name="TxtFicheJeu" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="12.5" Padding="10" Background="White" BorderBrush="#E5E7EB" Text="Sélectionnez un jeu dans la liste."/>
                                </TabItem>
                                <TabItem Header="Mes notes">
                                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                                        <StackPanel Margin="10">
                                            <TextBlock x:Name="TxtJeuxNoteJeu" Style="{StaticResource Titre}" TextWrapping="Wrap" Text="Sélectionnez un jeu dans la liste."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Vos réglages validés, les images par seconde constatées et le profil retenu après l’essai 35 W / 30 W (protocole dans la fiche). Enregistrés dans C:\ProgramData\OptimiseurPC\mes_jeux.json et affichés en tête de la fiche."/>
                                            <TextBlock Text="Profil retenu après l’essai 35 W / 30 W :" Margin="0,0,0,4"/>
                                            <ComboBox x:Name="ComboJeuxProfilRetenu" Width="360" HorizontalAlignment="Left" Margin="0,0,0,10" VerticalContentAlignment="Center">
                                                <ComboBoxItem Content="Pas encore essayé" Tag="" IsSelected="True"/>
                                                <ComboBoxItem Content="35 W : profil 1 « Turbo longue session »" Tag="35 W"/>
                                                <ComboBoxItem Content="30 W : option silence (30/30/40 W)" Tag="30 W"/>
                                            </ComboBox>
                                            <TextBlock Text="Images par seconde constatées (moyenne, 1 % bas, scène, puissance) :" TextWrapping="Wrap" Margin="0,0,0,4"/>
                                            <TextBox x:Name="TxtJeuxNoteFps" Padding="6" Margin="0,0,0,10"/>
                                            <TextBlock Text="Réglages validés :" Margin="0,0,0,4"/>
                                            <TextBox x:Name="TxtJeuxNoteReglages" AcceptsReturn="True" TextWrapping="Wrap" MinHeight="90" MaxHeight="220" VerticalScrollBarVisibility="Auto" Padding="6" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnJeuxEnregistrerNote" Style="{StaticResource BoutonPrincipal}" Content="Enregistrer mes notes" IsEnabled="False"/>
                                            </WrapPanel>
                                            <TextBlock x:Name="TxtJeuxNoteEtat" Style="{StaticResource Note}" Text=""/>
                                        </StackPanel>
                                    </ScrollViewer>
                                </TabItem>
                                <TabItem x:Name="OngletJeuxRal" Header="ROG Ally Life">
                                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                                        <StackPanel Margin="10">
                                            <TextBlock Style="{StaticResource Titre}" Text="Réglages publiés par ROG Ally Life"/>
                                            <TextBlock Style="{StaticResource Note}" Text="rogallylife.com est un site indépendant (en anglais) qui publie, jeu par jeu, des réglages testés sur ROG Ally, Ally X et Xbox Ally X : puissance en watts, définition, FSR, réglages du jeu et images par seconde obtenues. L’Optimiseur cherche la page du jeu et l’ouvre dans votre navigateur ; il ne copie ni n’applique rien lui-même."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Pour appliquer : réglages graphiques dans le menu du jeu ; puissance (W) dans un profil de jeu Armoury Crate SE (jeu sélectionné dans la bibliothèque, bouton X) pour ne pas toucher aux autres jeux ; puis reportez ce qui fonctionne dans « Mes notes ». Une page « ROG Ally » ou « Ally X » concerne un modèle voisin : la Xbox Ally X fait en général un peu mieux à puissance égale."/>
                                            <TextBlock Text="Jeu recherché :" Margin="0,4,0,4"/>
                                            <WrapPanel>
                                                <TextBox x:Name="TxtJeuxRalRecherche" Width="300" Padding="6" Margin="0,0,8,8" VerticalContentAlignment="Center"/>
                                                <Button x:Name="BtnJeuxRalChercher" Style="{StaticResource BoutonPrincipal}" Content="Chercher"/>
                                                <Button x:Name="BtnJeuxRalRechercheSite" Content="Rechercher sur le site"/>
                                                <Button x:Name="BtnJeuxRalListe" Content="Liste des jeux Xbox Ally X"/>
                                            </WrapPanel>
                                            <TextBlock x:Name="TxtJeuxRalEtat" TextWrapping="Wrap" Margin="0,0,0,8" Text="Sélectionnez un jeu dans la liste."/>
                                            <DataGrid x:Name="GrilleJeuxRal" SelectionMode="Single" IsReadOnly="True" MinHeight="140" MaxHeight="360">
                                                <DataGrid.Columns>
                                                    <DataGridTextColumn Header="Page" Binding="{Binding Nom}" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Appareil" Binding="{Binding Source}" Width="130"/>
                                                    <DataGridTextColumn Header="Date" Binding="{Binding Info}" Width="84"/>
                                                </DataGrid.Columns>
                                            </DataGrid>
                                            <WrapPanel Margin="0,8,0,0">
                                                <Button x:Name="BtnJeuxRalOuvrir" Style="{StaticResource BoutonPrincipal}" Content="Ouvrir la page" IsEnabled="False"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </ScrollViewer>
                                </TabItem>
                                <TabItem Header="Sauvegarde des réglages">
                                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                                        <StackPanel Margin="10">
                                            <TextBlock Style="{StaticResource Titre}" Text="Réglages graphiques du jeu"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Copie horodatée du fichier de réglages du jeu dans C:\ProgramData\OptimiseurPC\sauvegardes\jeux. L’application ne modifie jamais ces réglages d’elle-même : la restauration se fait à votre demande, jeu fermé, après une sauvegarde de l’état actuel."/>
                                            <TextBlock x:Name="TxtJeuxConfigEtat" TextWrapping="Wrap" Margin="0,0,0,10" Text="Sélectionnez un jeu dans la liste."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnJeuxSauverReglages" Style="{StaticResource BoutonPrincipal}" Content="Sauvegarder mes réglages" IsEnabled="False"/>
                                                <Button x:Name="BtnJeuxOuvrirConfig" Content="Ouvrir le dossier de configuration" IsEnabled="False"/>
                                            </WrapPanel>
                                            <TextBlock Text="Sauvegarde à restaurer :" Margin="0,6,0,4"/>
                                            <ComboBox x:Name="ComboJeuxSauvegardes" Width="360" HorizontalAlignment="Left" Margin="0,0,0,8" VerticalContentAlignment="Center"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnJeuxRestaurerReglages" Style="{StaticResource BoutonAttention}" Content="Restaurer" IsEnabled="False"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </ScrollViewer>
                                </TabItem>
                            </TabControl>
                        </Grid>
                    </DockPanel>
                </TabItem>

<!-- module mesure -->
                <!-- ===================== MESURE ===================== -->
                <TabItem x:Name="OngletMesure" Header="Mesure">
                    <TabControl x:Name="TabMesSous" Margin="8" Background="#F3F4F6">

                        <!-- Relevé technique -->
                        <TabItem Header="Relevé technique">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="12,12,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Relevé technique pour le développeur"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Rassemble dans un fichier texte ce qu’il faut pour finaliser les fonctions liées au matériel : appareil, BIOS, Windows, pilote graphique, écrans, paquets, services, démarrage, capteurs, batterie, alimentation et veille, sécurité, réseau, stockage, journaux AMD, processus. Lecture seule : rien n’est modifié. Durée : une à trois minutes, en arrière-plan."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Le fichier est enregistré dans C:\ProgramData\OptimiseurPC\releves. Il ne contient ni mot de passe, ni contenu de vos fichiers personnels, ni numéro de série ; le nom du réseau Wi-Fi, les adresses physiques et les noms des comptes sont masqués. Il liste en revanche vos programmes et services : relisez-le avant de l’envoyer. Sa dernière partie contient quelques questions à compléter à la main."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Pour un relevé complet : console sur secteur, AMD Software ouvert au moins une fois ; si vous le souhaitez, activez d’abord l’option du sous-onglet « Capteurs ASUS » : ses lectures seront jointes."/>
                                            <TextBlock x:Name="TxtRelEtat" TextWrapping="Wrap" Margin="0,0,0,10" Text="Aucun relevé créé pendant cette séance."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnRelLancer" Style="{StaticResource BoutonPrincipal}" Content="Créer le relevé"/>
                                                <Button x:Name="BtnRelOuvrir" Content="Ouvrir le dossier"/>
                                                <Button x:Name="BtnRelCopier" Content="Copier le chemin"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Session de jeu -->
                        <TabItem Header="Session">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="12,12,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Mesurer une session de jeu"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Un relevé toutes les 2 secondes : occupation 3D du circuit graphique (tous processus), mémoire graphique dédiée et partagée, zones thermiques (température et limitation), charge et performance du processeur, mémoire disponible, puissance de charge ou de décharge de la batterie, et capteurs ASUS si l’option est active. Démarrez, lancez le jeu, jouez, puis revenez appuyer sur « Terminer ». Arrêt automatique au bout de 4 heures. Fichier CSV dans C:\ProgramData\OptimiseurPC\mesures."/>
                                            <TextBlock Style="{StaticResource Note}" Foreground="#B54708" Text="Pendant la mesure, les autres fonctions qui travaillent en arrière-plan (relevé technique, rapports, vérification du chargeur, test de débit, capture PresentMon, lecture des capteurs ASUS) attendent sa fin : l’application n’exécute qu’une tâche de fond à la fois."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Les « zones thermiques » sont des capteurs choisis par le constructeur, pas forcément le processeur : leurs températures sont affichées « à valider ». Comparez-les au moniteur du Command Center."/>
                                            <TextBlock x:Name="TxtMesEtat" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,8" Text="Aucune mesure en cours."/>
                                            <TextBlock x:Name="TxtMesDirect" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Margin="0,0,0,10" Foreground="#111827"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnMesDemarrer" Style="{StaticResource BoutonPrincipal}" Content="Démarrer la mesure"/>
                                                <Button x:Name="BtnMesTerminer" Content="Terminer" IsEnabled="False"/>
                                                <Button x:Name="BtnMesOuvrirDossier" Content="Ouvrir le dossier des mesures"/>
                                            </WrapPanel>
                                            <TextBox x:Name="TxtMesResume" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" Margin="0,4,0,0" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto" Text="Le résumé de la session (médiane, maximum, durée au-dessus de 85 °C, dérive après 10 minutes) s’affichera ici."/>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Comparer deux sessions"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Choisissez deux fichiers de mesure : A (référence, par exemple avant un réglage) et B (après). Écart = (B − A) / A. Un écart inférieur à 3 % n’est pas significatif. Comparez des sessions de même durée, sur la même scène, console chaude."/>
                                            <WrapPanel Margin="0,0,0,4">
                                                <TextBlock Text="Session A :" VerticalAlignment="Center" Width="90" Margin="0,0,8,8"/>
                                                <ComboBox x:Name="ComboMesSessionA" Width="460" Margin="0,0,8,8" VerticalContentAlignment="Center" MinHeight="32"/>
                                            </WrapPanel>
                                            <WrapPanel Margin="0,0,0,4">
                                                <TextBlock Text="Session B :" VerticalAlignment="Center" Width="90" Margin="0,0,8,8"/>
                                                <ComboBox x:Name="ComboMesSessionB" Width="460" Margin="0,0,8,8" VerticalContentAlignment="Center" MinHeight="32"/>
                                            </WrapPanel>
                                            <WrapPanel>
                                                <Button x:Name="BtnMesComparer" Style="{StaticResource BoutonPrincipal}" Content="Comparer"/>
                                                <Button x:Name="BtnMesActualiserListe" Content="Actualiser la liste"/>
                                            </WrapPanel>
                                            <TextBlock x:Name="TxtMesComparaison" Style="{StaticResource Note}" Margin="0,4,0,8"/>
                                            <DataGrid x:Name="GrilleMesComparaison" Height="300" IsReadOnly="True">
                                                <DataGrid.Columns>
                                                    <DataGridTextColumn Header="Mesure" Binding="{Binding Nom}" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Médiane A" Binding="{Binding Description}" Width="90"/>
                                                    <DataGridTextColumn Header="Médiane B" Binding="{Binding Etat}" Width="90"/>
                                                    <DataGridTextColumn Header="Écart" Binding="{Binding Info}" Width="150" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Maximum A" Binding="{Binding Avis}" Width="90"/>
                                                    <DataGridTextColumn Header="Maximum B" Binding="{Binding Source}" Width="90"/>
                                                    <DataGridTextColumn Header="Écart max." Binding="{Binding Cle}" Width="150" ElementStyle="{StaticResource TexteRetour}"/>
                                                </DataGrid.Columns>
                                            </DataGrid>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Images par seconde -->
                        <TabItem Header="Images par seconde">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="12,12,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Protocole de mesure"/>
                                            <TextBlock TextWrapping="Wrap" LineHeight="21" Text="1. Même scène ou banc d’essai intégré au jeu, pour chaque réglage comparé.&#x0a;2. Console chaude : au moins 10 minutes de jeu avant la première passe.&#x0a;3. Sur secteur, limiteur d’images par seconde désactivé et affichage des fps d’Armoury Crate coupé pendant la mesure.&#x0a;4. Trois passes par réglage ; la médiane est retenue.&#x0a;5. Un écart inférieur à 3 % entre deux réglages n’est pas significatif."/>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="AMD Software : journal de performances (sans outil tiers)"/>
                                            <TextBlock TextWrapping="Wrap" LineHeight="21" Margin="0,0,0,10" Text="1. Ouvrez AMD Software: Adrenalin Edition et cherchez « Metrics » (page « Performance Metrics »).&#x0a;2. Dans le volet des options de suivi, choisissez les mesures (Frame Rate, Frame Time, 99th% FPS, températures, puissance) et un intervalle (« Sampling Interval ») de 1 seconde.&#x0a;3. Démarrez l’enregistrement au doigt avec la commande « Start Logging » de cette page. Le raccourci Ctrl+Maj+L suppose un clavier : sur la console, utilisez la commande à l’écran (ou affectez ce raccourci à un bouton dans Armoury Crate SE).&#x0a;4. Jouez la scène de test, puis arrêtez l’enregistrement de la même façon.&#x0a;5. Revenez ici et appuyez sur « Analyser le dernier journal »."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Libellés tirés de l’article AMD DH3-038 (en anglais ; libellés français à vérifier). La présence de cette page avec le pilote fourni par ASUS et le format du fichier ne sont pas encore vérifiés sur la console. Dossier par défaut : C:\Users\&lt;nom&gt;\AppData\Local\AMD\CN. Si les colonnes ne sont pas reconnues, l’en-tête du fichier s’affiche : créez alors un relevé technique, qui en contient la première ligne, et joignez-y le fichier si possible."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnMesAmdAnalyser" Style="{StaticResource BoutonPrincipal}" Content="Analyser le dernier journal"/>
                                                <Button x:Name="BtnMesAmdChoisir" Content="Choisir un fichier…"/>
                                                <Button x:Name="BtnMesAmdOuvrir" Content="Ouvrir le dossier du journal"/>
                                            </WrapPanel>
                                            <TextBox x:Name="TxtMesAmdResultat" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" Margin="0,4,0,0" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto"/>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="PresentMon (outil tiers d’Intel, licence MIT, facultatif)"/>
                                            <TextBlock Style="{StaticResource Note}" Text="L’Optimiseur ne télécharge ni n’installe PresentMon. Cette carte ne s’active que si vous avez déposé vous-même l’exécutable console (fichier PresentMon-…-x64.exe, page des versions du dépôt officiel GameTechDev/PresentMon) dans C:\ProgramData\OptimiseurPC\outils. PresentMon observe les événements de présentation d’images de Windows sans s’injecter dans le jeu ; sa compatibilité avec chaque anti-triche n’est pas documentée."/>
                                            <TextBlock x:Name="TxtMesPmEtat" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,8"/>
                                            <WrapPanel>
                                                <TextBlock Text="Processus du jeu :" VerticalAlignment="Center" Margin="0,0,8,8"/>
                                                <ComboBox x:Name="ComboMesPmProcessus" IsEditable="True" Width="320" Margin="0,0,8,8" VerticalContentAlignment="Center" MinHeight="32"/>
                                                <Button x:Name="BtnMesPmActualiser" Content="Actualiser la liste"/>
                                            </WrapPanel>
                                            <WrapPanel>
                                                <TextBlock Text="Durée de la capture :" VerticalAlignment="Center" Margin="0,0,8,8"/>
                                                <ComboBox x:Name="ComboMesPmDuree" Width="160" Margin="0,0,8,8" VerticalContentAlignment="Center" MinHeight="32"/>
                                            </WrapPanel>
                                            <WrapPanel>
                                                <Button x:Name="BtnMesPmLancer" Style="{StaticResource BoutonPrincipal}" Content="Lancer la capture"/>
                                                <Button x:Name="BtnMesPmOutils" Content="Ouvrir le dossier outils"/>
                                            </WrapPanel>
                                            <TextBox x:Name="TxtMesPmResultat" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" Margin="0,4,0,0" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto"/>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Passes de cette séance"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Chaque analyse réussie (journal AMD ou PresentMon) ajoute une passe. Au bout de trois passes, la médiane est calculée. La liste est vidée à la fermeture de l’application."/>
                                            <TextBox x:Name="TxtMesPasses" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" Margin="0,0,0,10" BorderBrush="#E5E7EB" MaxHeight="300" VerticalScrollBarVisibility="Auto" Text="Aucune passe."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnMesPassesEffacer" Content="Effacer les passes"/>
                                                <Button x:Name="BtnMesPassesCopier" Content="Copier les passes"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Diagnostic -->
                        <TabItem Header="Diagnostic">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="12,12,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Rapports Windows"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Rapports produits par Windows (powercfg), enregistrés dans C:\ProgramData\OptimiseurPC\rapports puis ouverts dans le navigateur. Batterie : 14 derniers jours (usure, capacité, autonomie). Énergie : 60 secondes d’observation ; lancez-le au repos, sans jeu ni programme ouvert. Veille : décharge et activité pendant les périodes de veille (veille moderne seulement)."/>
                                            <TextBlock x:Name="TxtDiagEtat" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnDiagBatterie" Content="Rapport de batterie"/>
                                                <Button x:Name="BtnDiagEnergie" Content="Rapport d’énergie (60 s)"/>
                                                <Button x:Name="BtnDiagVeille" Content="Rapport de veille"/>
                                                <Button x:Name="BtnDiagOuvrirRapports" Content="Ouvrir le dossier des rapports"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Santé du SSD et des disques"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Compteurs de fiabilité lus par Windows : usure (en % de la durée de vie prévue), température, heures de fonctionnement, erreurs non corrigées. Une valeur vide signifie que le disque ne la communique pas."/>
                                            <DataGrid x:Name="GrilleDiagSsd" Height="160" IsReadOnly="True">
                                                <DataGrid.Columns>
                                                    <DataGridTextColumn Header="Disque" Binding="{Binding Nom}" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Type, bus, taille" Binding="{Binding Description}" Width="190" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="État" Binding="{Binding Etat}" Width="80"/>
                                                    <DataGridTextColumn Header="Usure" Binding="{Binding Info}" Width="70"/>
                                                    <DataGridTextColumn Header="Température" Binding="{Binding Avis}" Width="140" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Heures" Binding="{Binding Source}" Width="70"/>
                                                    <DataGridTextColumn Header="Erreurs" Binding="{Binding Cle}" Width="120" ElementStyle="{StaticResource TexteRetour}"/>
                                                </DataGrid.Columns>
                                            </DataGrid>
                                            <TextBlock x:Name="TxtDiagSsd" TextWrapping="Wrap" Margin="0,8,0,0"/>
                                            <WrapPanel Margin="0,10,0,0">
                                                <Button x:Name="BtnDiagSsd" Style="{StaticResource BoutonPrincipal}" Content="Lire la santé des disques"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="TRIM du SSD"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Le TRIM permet au SSD de garder ses performances en écriture. Valeur lue : DisableDeleteNotify (0 = TRIM actif, 1 = TRIM désactivé). Aucune modification n’est proposée ici."/>
                                            <TextBlock x:Name="TxtDiagTrim" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnDiagTrim" Content="Vérifier le TRIM"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Durée des derniers démarrages"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Événement 100 du journal Microsoft-Windows-Diagnostics-Performance/Operational. Windows ne l’écrit pas à chaque démarrage. « Après l’ouverture de session » : temps pendant lequel les programmes de démarrage se chargent encore."/>
                                            <DataGrid x:Name="GrilleDiagDemarrages" Height="220" IsReadOnly="True">
                                                <DataGrid.Columns>
                                                    <DataGridTextColumn Header="Date" Binding="{Binding Nom}" Width="160"/>
                                                    <DataGridTextColumn Header="Durée totale" Binding="{Binding Info}" Width="120"/>
                                                    <DataGridTextColumn Header="Jusqu’au bureau" Binding="{Binding Etat}" Width="130"/>
                                                    <DataGridTextColumn Header="Après l’ouverture de session" Binding="{Binding Description}" Width="*"/>
                                                </DataGrid.Columns>
                                            </DataGrid>
                                            <TextBlock x:Name="TxtDiagDemarrages" Style="{StaticResource Note}" Margin="0,6,0,6"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnDiagDemarrages" Content="Lire les derniers démarrages"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Chargeur et stockage -->
                        <TabItem Header="Chargeur et stockage">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="12,12,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Le chargeur suffit-il en jeu ?"/>
                                            <TextBlock Style="{StaticResource Note}" Text="À lancer pendant une partie exigeante, en mode Turbo, sur secteur : l’état de la batterie est relevé toutes les 10 secondes pendant 3 minutes. Si la batterie se décharge sur plus de la moitié des relevés alors que le secteur est branché, le chargeur ou la station ne fournit pas assez. Les décharges brèves sont tolérées : la puce peut tirer jusqu’à 55 W pendant quelques secondes (mesure de presse). Repères mesurés par Chimolog : chargeur fourni de 65 W ; 52,3 W à la prise en Turbo 35 W."/>
                                            <TextBlock x:Name="TxtStoChargeur" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnStoChargeur" Style="{StaticResource BoutonPrincipal}" Content="Vérifier le chargeur (3 min)"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Lecteurs et emplacement des jeux"/>
                                            <TextBlock Style="{StaticResource Note}" Text="ASUS impose NTFS pour installer des jeux sur la carte microSD, conseille au moins 512 Go et indique 2 To au maximum. Conseil : gros jeux AAA sur le SSD interne, jeux légers sur la carte. La colonne « Jeux » compte les jeux détectés par l’onglet Jeux."/>
                                            <DataGrid x:Name="GrilleStoLecteurs" Height="200" IsReadOnly="True">
                                                <DataGrid.Columns>
                                                    <DataGridTextColumn Header="Lecteur" Binding="{Binding Nom}" Width="160" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Type" Binding="{Binding Description}" Width="170" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Système" Binding="{Binding Etat}" Width="75"/>
                                                    <DataGridTextColumn Header="Taille" Binding="{Binding Info}" Width="90"/>
                                                    <DataGridTextColumn Header="Libre" Binding="{Binding Source}" Width="90"/>
                                                    <DataGridTextColumn Header="Jeux" Binding="{Binding Cle}" Width="55"/>
                                                    <DataGridTextColumn Header="Avis" Binding="{Binding Avis}" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                                </DataGrid.Columns>
                                            </DataGrid>
                                            <TextBlock x:Name="TxtStoAlerte" TextWrapping="Wrap" Margin="0,8,0,8"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnStoActualiser" Style="{StaticResource BoutonPrincipal}" Content="Lire les lecteurs"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Débit séquentiel d’un lecteur"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Écrit un fichier temporaire de 256 Mo à la racine du lecteur, le relit sans passer par le cache de Windows, puis le supprime. Refusé si l’espace libre ne dépasse pas 1,25 Go. Chaque test use un peu une carte mémoire : ne le répétez pas sans raison. Repère : un utilisateur du forum ROG relève environ 97 Mo/s sur le lecteur de carte intégré (contre 150 à 170 Mo/s avec les mêmes cartes dans un lecteur USB), alors qu’ASUS annonce un lecteur UHS-II ; mesure communautaire, non confirmée. Lisez d’abord les lecteurs (carte ci-dessus)."/>
                                            <WrapPanel>
                                                <TextBlock Text="Lecteur :" VerticalAlignment="Center" Margin="0,0,8,8"/>
                                                <ComboBox x:Name="ComboStoLecteur" Width="320" Margin="0,0,8,8" VerticalContentAlignment="Center" MinHeight="32"/>
                                                <Button x:Name="BtnStoDebit" Style="{StaticResource BoutonPrincipal}" Content="Mesurer le débit"/>
                                            </WrapPanel>
                                            <TextBlock x:Name="TxtStoDebit" TextWrapping="Wrap" Margin="0,4,0,0"/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Capteurs ASUS (expérimental) -->
                        <TabItem Header="Capteurs ASUS">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="12,12,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Capteurs ASUS (expérimental, lecture seule)"/>
                                            <TextBlock Style="{StaticResource Note}" Foreground="#B54708" Text="Interface non documentée par ASUS, décrite par le projet libre G-Helper : un changement de micrologiciel peut la rendre muette ou fausse. L’Optimiseur n’y fait que des lectures (méthode DSTS) ; il n’écrit jamais dans le matériel. Les valeurs ne sont pas validées sur la ROG Xbox Ally X : comparez chacune au moniteur du Command Center."/>
                                            <TextBlock Style="{StaticResource Note}" Text="Valeurs lues : température du processeur, vitesse des deux ventilateurs (unité probable : centaines de tours par minute), limites de puissance soutenue (SPL), lente (SPPT) et rapide (FPPT), mode de fonctionnement. Une fois l’option active, la mesure de session relève aussi la température et les ventilateurs (un relevé sur trois, soit toutes les 6 secondes)."/>
                                            <CheckBox x:Name="ChkAsusActiver" Content="Activer la lecture des capteurs ASUS (expérimental)" Margin="0,0,0,10"/>
                                            <TextBlock x:Name="TxtAsusEtat" TextWrapping="Wrap" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnAsusLire" Style="{StaticResource BoutonPrincipal}" Content="Lire les capteurs" IsEnabled="False"/>
                                            </WrapPanel>
                                            <DataGrid x:Name="GrilleAsusCapteurs" Height="250" IsReadOnly="True">
                                                <DataGrid.Columns>
                                                    <DataGridTextColumn Header="Capteur" Binding="{Binding Nom}" Width="230" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Valeur" Binding="{Binding Info}" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Brut" Binding="{Binding Description}" Width="95"/>
                                                    <DataGridTextColumn Header="État" Binding="{Binding Etat}" Width="170" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="À vérifier" Binding="{Binding Avis}" Width="200" ElementStyle="{StaticResource TexteRetour}"/>
                                                </DataGrid.Columns>
                                            </DataGrid>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>
                    </TabControl>
                </TabItem>

<!-- module reseau -->
                <!-- ===================== RÉSEAU ET JEU EN NUAGE (module reseau) ===================== -->
                <TabItem x:Name="OngletReseau" Header="Réseau">
                    <TabControl x:Name="OngletsRes" Margin="12">

                        <!-- Wi-Fi : état de la connexion, pilotes, propriétés avancées -->
                        <TabItem x:Name="OngletResWifi" Header="Wi-Fi">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Connexion Wi-Fi"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Lecture seule, par l’API Wi-Fi de Windows (valeurs numériques, indépendantes de la langue). Depuis Windows 11 24H2, le nom du réseau, la norme et les débits exigent l’autorisation de localisation (Paramètres &gt; Confidentialité et sécurité &gt; Localisation, y compris « Autoriser les applications de bureau à accéder à votre position ») ; la bande et le signal passent par une lecture « temps réel » qui n’en a pas besoin, mais que Microsoft documente encore en préversion. Verdict : 2,4 GHz = à corriger ; 5 ou 6 GHz = bon ; signal faible = à voir (seuils indicatifs)."/>
                                            <TextBlock x:Name="TxtWifiVerdict" FontWeight="SemiBold" FontSize="15" TextWrapping="Wrap" Margin="0,0,0,10" Foreground="#4B5563" Text="Lecture non encore réalisée."/>
                                            <TextBox x:Name="TxtWifiDetails" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnWifiLire" Style="{StaticResource BoutonPrincipal}" Content="Lire / actualiser"/>
                                                <Button x:Name="BtnWifiLocalisation" Content="Paramètres de localisation"/>
                                                <Button x:Name="BtnWifiReseaux" Content="Réseaux Wi-Fi connus"/>
                                                <Button x:Name="BtnWifiCopier" Content="Copier l’état"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Pilotes MediaTek (Wi-Fi et Bluetooth)"/>
                                            <TextBox x:Name="TxtWifiPilotes" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnWifiGestionnaire" Content="Gestionnaire de périphériques"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Propriétés avancées de la carte Wi-Fi"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Affichées en lecture. Aucune source MediaTek ou ASUS ne donne de valeurs conseillées pour la carte MT7922 : seule la bande préférée peut être réglée ici, et seulement si le pilote propose cette propriété (repérée par son mot-clé de registre). L’itinérance et l’économie d’énergie MIMO ne sont jamais modifiées. Régler la bande redémarre la carte (coupure de quelques secondes) ; la valeur d’origine est sauvegardée. Le pilote peut ignorer ce réglage (cas signalé en 2023 sur le MT7922)."/>
                                            <DataGrid x:Name="GrilleWifiProprietes" Height="240" IsReadOnly="True" SelectionMode="Single">
                                                <DataGrid.Columns>
                                                    <DataGridTextColumn Header="Propriété" Binding="{Binding Nom}" Width="200" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Valeur" Binding="{Binding Info}" Width="140" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Mot-clé de registre" Binding="{Binding Cle}" Width="170" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Valeurs possibles" Binding="{Binding Description}" Width="220" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Avis" Binding="{Binding Avis}" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                                </DataGrid.Columns>
                                            </DataGrid>
                                            <TextBlock x:Name="TxtWifiBande" TextWrapping="Wrap" Margin="0,10,0,10" Text="Bande préférée : lisez d’abord l’état du Wi-Fi."/>
                                            <WrapPanel>
                                                <TextBlock Text="Valeur :" VerticalAlignment="Center" Margin="0,0,8,8"/>
                                                <ComboBox x:Name="ComboWifiBande" Width="300" Margin="0,0,8,8" VerticalContentAlignment="Center" IsEnabled="False"/>
                                                <Button x:Name="BtnWifiBandeAppliquer" Style="{StaticResource BoutonPrincipal}" Content="Appliquer cette bande préférée" IsEnabled="False"/>
                                                <Button x:Name="BtnWifiBandeRestaurer" Content="Rétablir la valeur d’origine"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Test de connexion : latence, gigue, pertes -->
                        <TabItem x:Name="OngletResTest" Header="Test de connexion">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Latence, gigue et pertes (60 secondes)"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Requêtes d’écho vers la box (passerelle) et vers une adresse Internet publique, en alternance, une par cible toutes les 0,2 seconde, sans outil tiers. Lancez le test dans les conditions de jeu (même pièce, sur secteur ou non), avant et après chaque réglage. Le résultat s’affiche ici et s’ajoute au journal. Certaines box répondent lentement à l’écho quand elles sont chargées : jugez alors surtout la ligne Internet."/>
                                            <TextBlock x:Name="TxtResVerdict" FontWeight="SemiBold" FontSize="15" TextWrapping="Wrap" Margin="0,0,0,10" Foreground="#4B5563" Text="Aucun test réalisé depuis l’ouverture."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnResTester" Style="{StaticResource BoutonPrincipal}" Content="Tester la connexion (60 s)"/>
                                                <Button x:Name="BtnResArreter" Content="Arrêter le test"/>
                                                <Button x:Name="BtnResCopier" Content="Copier le résultat"/>
                                            </WrapPanel>
                                            <TextBox x:Name="TxtResResultat" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto" Margin="0,4,0,0"/>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Débit Internet"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Windows n’intègre pas de test de débit et l’Optimiseur ne télécharge rien : ces boutons ouvrent les sites recommandés par Microsoft dans le navigateur. Repères : au moins 20 Mbit/s pour le jeu en nuage [officiel, Xbox Wire 19/12/2025, mis à jour le 16/11/2026] ; 10 Mbit/s en réception pour la lecture à distance [officiel, xbox.com] ; jusqu’à 27 Mbit/s pour un flux 1440p [presse, 01/10/2025] : prévoyez une marge nette au-dessus."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnResFast" Content="Fast.com"/>
                                                <Button x:Name="BtnResSpeedtest" Content="Speedtest.net"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Comment lire le résultat"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Microsoft ne publie aucun seuil de latence, de gigue ou de pertes pour le jeu en nuage ou la lecture à distance. Repères indicatifs du rapport de recherche [déduction] : vers la box en Wi-Fi, latence médiane sous 5 ms, pics rares et sous 20 ms, aucune perte ; vers Internet, moins de 1 % de pertes et une gigue sous 5 ms. Gigue : moyenne des écarts entre deux réponses successives. Des pics revenant à intervalle régulier (par exemple toutes les 10 ou 20 secondes) orientent vers un balayage Wi-Fi en arrière-plan : essayez alors le mode flux et refaites le test. Les serveurs du jeu en nuage ne sont pas une cible d’écho connue : le test mesure votre réseau, pas le service Xbox."/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Optimiser le Wi-Fi : guide, mode flux, économie d'énergie, session de streaming -->
                        <TabItem x:Name="OngletResOptimiser" Header="Optimiser le Wi-Fi">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Guide pas à pas : box et Wi-Fi"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Le levier principal, sans aucun réglage de Windows : 5 ou 6 GHz pour la console portable, câble Ethernet pour la Xbox Series S."/>
                                            <TextBox x:Name="TxtResGuideWifi" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto"/>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Mode flux (le temps d’une session)"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Coupe le balayage Wi-Fi en arrière-plan et active le mode « diffusion multimédia » du pilote, par l’API Wi-Fi de Windows, sur la connexion en cours. Microsoft indique que ces deux réglages reviennent d’eux-mêmes à la déconnexion du Wi-Fi ; l’Optimiseur les rétablit aussi avec le bouton « Désactiver le mode flux », avec « Tout rétablir » et à sa fermeture : laissez-le ouvert pendant la session. Gain non mesuré sur la console : comparez un test de connexion avant et après, et ne le gardez que si les pics diminuent. Pendant le mode flux, Windows peut moins bien basculer vers un meilleur point d’accès (réseau maillé). La configuration automatique du Wi-Fi n’est jamais coupée."/>
                                            <TextBlock x:Name="TxtWifiModeFlux" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10" Text="Mode flux : inactif."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnWifiModeFluxActiver" Style="{StaticResource BoutonPrincipal}" Content="Activer le mode flux"/>
                                                <Button x:Name="BtnWifiModeFluxDesactiver" Content="Désactiver le mode flux"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Carte Wi-Fi : performances maximales sur secteur"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Règle « Paramètres de la carte sans fil &gt; Mode économie d’énergie » du mode d’alimentation actif sur « Performances maximales », pour l’alimentation secteur uniquement : la valeur sur batterie n’est jamais modifiée. Microsoft indique que l’économie d’énergie Wi-Fi réduit la consommation au prix d’une latence accrue [officiel, 24/08/2021, ancien] ; gain non mesuré sur l’Ally X. La valeur d’origine est sauvegardée dans C:\ProgramData\OptimiseurPC\reseau et peut être rétablie. Armoury Crate SE gérant les modes d’alimentation, relisez la valeur après un changement de mode."/>
                                            <TextBlock x:Name="TxtWifiAlimentation" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10" Text="Valeur non lue."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnWifiAlimAppliquer" Style="{StaticResource BoutonPrincipal}" Content="Performances maximales sur secteur"/>
                                                <Button x:Name="BtnWifiAlimRestaurer" Content="Rétablir la valeur d’origine"/>
                                                <Button x:Name="BtnWifiAlimLire" Content="Relire"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Avant une session de streaming"/>
                                            <TextBlock Style="{StaticResource Note}" Text="Contrôle en lecture seule de ce qui peut prendre la bande passante du flux : téléchargements de Windows Update et du Microsoft Store (optimisation de la distribution), transferts en arrière-plan (BITS), mises à jour Steam en attente (onglet Jeux), lanceurs ouverts et trafic reçu pendant 5 secondes. Rien n’est arrêté automatiquement : les boutons ouvrent les réglages à mettre en pause vous-même. Pensez aussi aux téléchargements de la console Xbox."/>
                                            <TextBlock x:Name="TxtResAvantVerdict" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10" Foreground="#4B5563" Text="Contrôle non encore réalisé."/>
                                            <WrapPanel>
                                                <Button x:Name="BtnResAvantVerifier" Style="{StaticResource BoutonPrincipal}" Content="Vérifier le trafic de fond"/>
                                                <Button x:Name="BtnResWindowsUpdate" Content="Windows Update (pause)"/>
                                                <Button x:Name="BtnResSteamTelechargements" Content="Téléchargements Steam"/>
                                                <Button x:Name="BtnResPreparerSession" Content="Préparer une session de jeu"/>
                                            </WrapPanel>
                                            <TextBox x:Name="TxtResAvantSession" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto" Margin="0,4,0,0"/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Jeu en nuage -->
                        <TabItem x:Name="OngletNuage" Header="Jeu en nuage">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Xbox Cloud Gaming : la meilleure image sur l’Ally X"/>
                                            <TextBox x:Name="TxtNuageGuide" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnNuageAppXbox" Style="{StaticResource BoutonPrincipal}" Content="Ouvrir l’application Xbox"/>
                                                <Button x:Name="BtnNuageSiteWeb" Content="xbox.com/play dans Edge"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Logiciels tiers : fiche d’information"/>
                                            <TextBlock Style="{StaticResource Note}" Text="L’Optimiseur n’installe rien. Le client officiel reste la voie recommandée : aucun de ces outils n’est un client « plus puissant », et aucune mesure publiée ne montre une meilleure image. Les boutons ouvrent uniquement les pages officielles des projets. Avant d’installer une application de bureau, comparez l’empreinte SHA-256 du fichier téléchargé à celle publiée par le projet (bouton ci-dessous). Ces outils demandent la connexion de votre compte Microsoft."/>
                                            <DataGrid x:Name="GrilleNuageTiers" IsReadOnly="True" SelectionMode="Single" MaxHeight="420">
                                                <DataGrid.Columns>
                                                    <DataGridTextColumn Header="Outil" Binding="{Binding Nom}" Width="120" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Forme et licence" Binding="{Binding Description}" Width="140" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Maintenance" Binding="{Binding Etat}" Width="170" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Apport" Binding="{Binding Info}" Width="170" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Risques" Binding="{Binding Source}" Width="170" ElementStyle="{StaticResource TexteRetour}"/>
                                                    <DataGridTextColumn Header="Recommandation" Binding="{Binding Avis}" Width="*" ElementStyle="{StaticResource TexteRetour}"/>
                                                </DataGrid.Columns>
                                            </DataGrid>
                                            <WrapPanel Margin="0,10,0,0">
                                                <Button x:Name="BtnNuageBetterXcloud" Content="Better xCloud (site officiel)"/>
                                                <Button x:Name="BtnNuageXStreaming" Content="XStreaming (GitHub)"/>
                                                <Button x:Name="BtnNuageGreenlight" Content="Greenlight (GitHub)"/>
                                                <Button x:Name="BtnNuageEmpreinte" Content="Calculer l’empreinte SHA-256 d’un fichier"/>
                                            </WrapPanel>
                                            <TextBox x:Name="TxtNuageBetterXcloud" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto" Margin="0,4,0,0"/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>

                        <!-- Lecture à distance depuis la Series S -->
                        <TabItem x:Name="OngletNuageDistance" Header="Lecture à distance">
                            <ScrollViewer VerticalScrollBarVisibility="Auto">
                                <StackPanel Margin="10,10,0,0">
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Lecture à distance depuis la Xbox Series S"/>
                                            <TextBox x:Name="TxtNuageDistance" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
                                            <WrapPanel>
                                                <Button x:Name="BtnNuageDistanceAppXbox" Style="{StaticResource BoutonPrincipal}" Content="Ouvrir l’application Xbox"/>
                                                <Button x:Name="BtnNuageDistanceNavigateur" Content="xbox.com/remoteplay dans Edge"/>
                                            </WrapPanel>
                                        </StackPanel>
                                    </Border>
                                    <Border Style="{StaticResource Carte}">
                                        <StackPanel>
                                            <TextBlock Style="{StaticResource Titre}" Text="Station d’accueil, Bluetooth, 2,4 GHz, répéteurs"/>
                                            <TextBlock x:Name="TxtResEthernet" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,10" Foreground="#4B5563" Text="Liaison utilisée : lisez l’état du Wi-Fi (onglet Wi-Fi)."/>
                                            <TextBox x:Name="TxtResStation" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" BorderBrush="#E5E7EB" MaxHeight="460" VerticalScrollBarVisibility="Auto"/>
                                        </StackPanel>
                                    </Border>
                                </StackPanel>
                            </ScrollViewer>
                        </TabItem>
                    </TabControl>
                </TabItem>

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
<!-- module console -->
                            <!-- Module console : réparation de Gaming Services (option avancée, procédure Microsoft KB5004327) -->
                            <Border Style="{StaticResource Carte}">
                                <StackPanel>
                                    <TextBlock Style="{StaticResource Titre}" Text="Réparation de Gaming Services (option avancée)"/>
                                    <TextBlock Style="{StaticResource Note}" Text="À n’utiliser que si l’application Xbox ou le Game Pass signalent une erreur de Gaming Services (par exemple 0x80073D26 ou 0x8007139F) et que les solutions simples (redémarrage, mises à jour du Microsoft Store) n’ont rien donné. Procédure officielle de Microsoft (KB5004327, rédigée pour Windows 10, mise à jour le 17/09/2026) : désinstaller Gaming Services pour tous les comptes, supprimer ses deux clés de service, redémarrer, puis le réinstaller depuis l’application Xbox (une bannière propose l’installation) ou depuis le Microsoft Store. Gaming Services sert à l’application Xbox, au Game Pass et à l’application d’accueil du mode Xbox : lancez la réparation depuis le bureau, jamais pendant une partie ni pendant un téléchargement. Un point de restauration est créé avant ; s’il ne peut pas l’être, rien n’est désinstallé. Double confirmation demandée."/>
                                    <TextBox x:Name="TxtSysGamingCommandes" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12.5" Padding="8" Margin="0,0,0,10" BorderBrush="#E5E7EB" Text="Get-AppxPackage *gamingservices* -allusers | remove-appxpackage -allusers&#x0a;Remove-Item -Path &quot;HKLM:\System\CurrentControlSet\Services\GamingServices&quot; -recurse&#x0a;Remove-Item -Path &quot;HKLM:\System\CurrentControlSet\Services\GamingServicesNet&quot; -recurse"/>
                                    <WrapPanel>
                                        <Button x:Name="BtnSysGamingProcedure" Content="Procédure Microsoft (KB5004327)"/>
                                        <Button x:Name="BtnSysGamingReparer" Style="{StaticResource BoutonAttention}" Content="Réparer Gaming Services"/>
                                    </WrapPanel>
                                </StackPanel>
                            </Border>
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

# ===== module jeux : ui =====
# ---------- Jeux : priorités, fiches, notes, sauvegarde des réglages, fiche au lancement ----------
function Initialize-Priorites {
    $script:UI.ComboPriorite.Items.Clear()
    foreach ($cle in $script:Priorites.Keys) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $script:Priorites[$cle].Libelle
        $ci.Tag = $cle
        [void]$script:UI.ComboPriorite.Items.Add($ci)
        if ($cle -eq $script:PrioriteParDefaut) { $script:UI.ComboPriorite.SelectedItem = $ci }
    }
}

function Get-PrioriteCourante {
    $ci = $script:UI.ComboPriorite.SelectedItem
    if ($ci -and $ci.Tag) { return [string]$ci.Tag }
    return $script:PrioriteParDefaut
}

function Find-FicheJeu {
    param([hashtable]$Jeu)
    if ($Jeu.AppId) {
        foreach ($f in $script:BaseJeux) {
            if (($null -ne $f.steamAppId) -and ([string]$f.steamAppId -eq [string]$Jeu.AppId)) { return $f }
        }
    }
    $n = Get-NomNormalise $Jeu.Nom
    $d = ''
    if ($Jeu.Dossier) { try { $d = Get-NomNormalise (Split-Path -Path $Jeu.Dossier -Leaf) } catch { } }
    # 1. Égalité exacte (nom ou dossier) ; 2. l'alias le plus long qui débute le nom ; 3. l'alias le plus long contenu dans le nom
    $meilleur = $null; $longueur = 0; $niveau = 9
    foreach ($f in $script:BaseJeux) {
        foreach ($c in (@([string]$f.nom) + @($f.alias))) {
            $a = Get-NomNormalise ([string]$c)
            if ($a.Length -lt 4) { continue }
            $niv = 9
            if (($n -eq $a) -or ($d -eq $a)) { $niv = 1 }
            elseif (($a.Length -ge 8) -and $n.StartsWith($a)) { $niv = 2 }
            elseif (($a.Length -ge 10) -and $n.Contains($a)) { $niv = 3 }
            if ($niv -eq 9) { continue }
            if (($niv -lt $niveau) -or (($niv -eq $niveau) -and ($a.Length -gt $longueur))) { $meilleur = $f; $niveau = $niv; $longueur = $a.Length }
        }
    }
    return $meilleur
}

function Add-Lignes {
    param([System.Text.StringBuilder]$Sb, [string]$Titre, $Valeurs, [string]$Retrait = '  ')
    $liste = @($Valeurs | Where-Object { $_ })
    if ($liste.Count -eq 0) { return }
    if ($Titre) { [void]$Sb.AppendLine($Titre) }
    foreach ($v in $liste) { [void]$Sb.AppendLine($Retrait + '- ' + [string]$v) }
}

# Vrai si la fiche (objet lu dans le JSON) possède ce champ, même vide : distingue une fiche ancienne d'une valeur inconnue
function Test-ProprieteFiche {
    param($Fiche, [string]$Nom)
    if ($null -eq $Fiche) { return $false }
    return [bool]($Fiche.PSObject.Properties[$Nom])
}

# Ligne « libellé : valeur », omise si la valeur est vide (fiche externe incomplète)
function Add-ChampFiche {
    param([System.Text.StringBuilder]$Sb, [string]$Libelle, $Valeur)
    $t = [string]$Valeur
    if ($t) { [void]$Sb.AppendLine('  ' + $Libelle + ' : ' + $t) }
}

function Format-DateNoteJeu {
    param([string]$Texte)
    try {
        $d = [datetime]::ParseExact($Texte, 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
        return $d.ToString('dd/MM/yyyy à HH:mm')
    } catch { return $Texte }
}

function Add-EnteteFiche {
    param([System.Text.StringBuilder]$Sb, [hashtable]$Jeu, [string]$Libelle)
    [void]$Sb.AppendLine(([string]$Jeu.Nom).ToUpperInvariant())
    $ligne = 'Plateforme : ' + [string]$Jeu.Plateforme
    if ($Jeu.Lecteur) { $ligne += '   |   Lecteur : ' + [string]$Jeu.Lecteur }
    if ([double]$Jeu.Octets -gt 0) { $ligne += '   |   Taille : ' + (Format-Taille ([double]$Jeu.Octets)) }
    [void]$Sb.AppendLine($ligne)
    $infos = @()
    if ($Jeu.DerniereMaj -is [datetime]) { $infos += ('Dernière mise à jour : ' + $Jeu.DerniereMaj.ToString('dd/MM/yyyy')) }
    if ($Jeu.MajEnAttente -eq $true) { $infos += 'Mise à jour en attente : oui (laissez-la se terminer avant de jouer : un téléchargement en cours pénalise le jeu)' }
    elseif ($Jeu.MajEnAttente -eq $false) { $infos += 'Mise à jour en attente : non' }
    if ($infos.Count -gt 0) { [void]$Sb.AppendLine($infos -join '   |   ') }
    [void]$Sb.AppendLine('Priorité : ' + $Libelle)
    [void]$Sb.AppendLine('')
}

# Notes personnelles affichées en tête de la fiche
function Add-NotesFiche {
    param([System.Text.StringBuilder]$Sb, [hashtable]$Jeu)
    $n = Get-NoteJeu -Jeu $Jeu
    if (-not $n) { return }
    [void]$Sb.AppendLine('MES NOTES (enregistrées le ' + (Format-DateNoteJeu $n.Date) + ')')
    if ($n.Profil) { [void]$Sb.AppendLine('  Profil retenu après l''essai 35 W / 30 W : ' + $n.Profil) }
    if ($n.Fps) { [void]$Sb.AppendLine('  Images par seconde constatées : ' + $n.Fps) }
    if ($n.Reglages) {
        [void]$Sb.AppendLine('  Réglages validés :')
        foreach ($l in ([string]$n.Reglages -split "`r?`n")) { if ($l.Trim()) { [void]$Sb.AppendLine('    ' + $l.Trim()) } }
    }
    [void]$Sb.AppendLine('')
}

# Section « mesure et informations » : champs de la version 1.3, omis s'ils sont absents de la fiche
function Add-MesureFiche {
    param([System.Text.StringBuilder]$Sb, [hashtable]$Jeu)
    $f = $Jeu.Fiche
    $lignes = New-Object System.Collections.Generic.List[string]
    if (Test-ProprieteFiche $f 'mesureDirecte') {
        if ($f.mesureDirecte -eq $true) {
            $t = 'Relevé direct sur Xbox Ally X : oui'
            if ($null -ne $f.mesurePuissanceW) { $t += (', à {0} W' -f $f.mesurePuissanceW) } else { $t += ', puissance non précisée' }
            if ($f.mesureDate) { $t += (', test publié le ' + [string]$f.mesureDate) }
            $lignes.Add($t + ' (détail : images par seconde et remarques).')
        } else {
            $lignes.Add('Relevé direct sur Xbox Ally X : non ; chiffres d''un autre appareil ou transposés, à confirmer par une mesure (onglet Mesure).')
        }
    }
    if (Test-ProprieteFiche $f 'profilXboxParDefaut') {
        $v = $script:TexteProfilXboxFicheJeux.Inconnu
        if ($f.profilXboxParDefaut -eq $true) { $v = $script:TexteProfilXboxFicheJeux.Oui }
        elseif ($f.profilXboxParDefaut -eq $false) { $v = $script:TexteProfilXboxFicheJeux.Non }
        $lignes.Add('Profil de jeu par défaut Xbox : ' + $v + ' ; ' + $script:TexteProfilXboxFicheJeux.Mention)
    }
    if (Test-ProprieteFiche $f 'asd') {
        $v = 'inconnu'
        if ($f.asd -eq $true) { $v = 'oui' } elseif ($f.asd -eq $false) { $v = 'non' }
        $lignes.Add('Shaders précompilés (Advanced Shader Delivery) : ' + $v + ' ; ' + $script:TexteAsdFicheJeux)
    }
    $cfg = Resolve-FichierConfigJeu -Jeu $Jeu
    if ($cfg) {
        if ($script:AutreCompte) { $lignes.Add('Fichier de réglages : non vérifiable (session administrateur d''un autre compte).') }
        elseif ($cfg.Aucun) { $lignes.Add('Fichier de réglages : emplacement inconnu pour la plateforme ' + [string]$Jeu.Plateforme + '.') }
        elseif ($cfg.Existe) { $lignes.Add('Fichier de réglages : ' + $cfg.Chemin + ' (présent ; sauvegarde et restauration dans le sous-onglet « Sauvegarde des réglages »).') }
        else { $lignes.Add('Fichier de réglages : ' + $cfg.Chemin + ' (introuvable : jeu jamais lancé ou autre emplacement).') }
    }
    if ($lignes.Count -eq 0) { return }
    [void]$Sb.AppendLine('MESURE ET INFORMATIONS XBOX ALLY X')
    foreach ($l in $lignes) { [void]$Sb.AppendLine('  ' + $l) }
    [void]$Sb.AppendLine('')
}

# Réglages génériques d'une priorité (jeu non répertorié ou fiche « données insuffisantes »)
function Add-BlocGeneriqueFiche {
    param([System.Text.StringBuilder]$Sb, [hashtable]$Priorite)
    $g = $Priorite.Generique
    [void]$Sb.AppendLine('ARMOURY CRATE')
    [void]$Sb.AppendLine('  Mode : ' + $g.Mode)
    [void]$Sb.AppendLine('  Mémoire vidéo : ' + $g.Vram)
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine('DANS LE JEU')
    [void]$Sb.AppendLine('  Résolution : ' + $g.Resolution)
    [void]$Sb.AppendLine('  Mise à l''échelle : ' + $g.Upscaler)
    [void]$Sb.AppendLine('  ' + $script:TexteFsr41FicheJeux)
    [void]$Sb.AppendLine('  Préréglage : ' + $g.Preset)
    Add-Lignes -Sb $Sb -Titre '  Réglages clés :' -Valeurs $g.Reglages -Retrait '    '
    [void]$Sb.AppendLine('  Images par seconde : ' + $g.Fps)
    [void]$Sb.AppendLine('  ' + $script:TexteVrrFicheJeux)
    [void]$Sb.AppendLine('')
    Add-Lignes -Sb $Sb -Titre 'AMD SOFTWARE (profil du jeu)' -Valeurs $g.Amd
    [void]$Sb.AppendLine('')
    Add-Lignes -Sb $Sb -Titre 'MÉTHODE SI LE JEU DESCEND SOUS L''OBJECTIF' -Valeurs $Priorite.Methode
    [void]$Sb.AppendLine('')
}

# Essai 35 W / 30 W et étapes de mise en place (communs à toutes les fiches)
function Add-EssaiEtapesFiche {
    param([System.Text.StringBuilder]$Sb)
    [void]$Sb.AppendLine('ESSAI 35 W / 30 W (10 minutes, console branchée)')
    foreach ($l in $script:EssaiPuissanceJeux) { [void]$Sb.AppendLine('  ' + $l) }
    [void]$Sb.AppendLine('  ' + $script:NoteEssaiPuissanceJeux)
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine('ÉTAPES')
    foreach ($l in $script:EtapesFicheJeux) { [void]$Sb.AppendLine('  ' + $l) }
    [void]$Sb.AppendLine('')
}

function Add-RemarquesFiche {
    param([System.Text.StringBuilder]$Sb, $Fiche)
    if ($Fiche.remarques) { [void]$Sb.AppendLine('REMARQUES'); [void]$Sb.AppendLine('  ' + [string]$Fiche.remarques); [void]$Sb.AppendLine('') }
    if ($Fiche.repliNuage -eq $true) { [void]$Sb.AppendLine('SOLUTION DE REPLI'); [void]$Sb.AppendLine('  ' + $script:TexteRepliNuageFicheJeux); [void]$Sb.AppendLine('') }
}

function Get-TexteFiche {
    param([hashtable]$Jeu, [string]$Priorite)
    if (-not $script:Priorites.Contains($Priorite)) { $Priorite = $script:PrioriteParDefaut }
    $p = $script:Priorites[$Priorite]
    $f = $Jeu.Fiche
    $sb = New-Object System.Text.StringBuilder
    Add-EnteteFiche -Sb $sb -Jeu $Jeu -Libelle $p.Libelle
    Add-NotesFiche -Sb $sb -Jeu $Jeu
    if ($f -and ($f.donneesInsuffisantes -ne $true)) {
        [void]$sb.AppendLine('Base : fiche répertoriée (fiabilité : ' + [string]$f.fiabilite + ') ; objectif : 30 fps minimum sur secteur, avec les graphismes les plus hauts possibles. Valeurs « déduction » : à confirmer avec le compteur d''images du Command Center.')
        if ($f.origine) { [void]$sb.AppendLine('Origine : base de fiches externe ' + [string]$f.origine) }
        [void]$sb.AppendLine('')
        Add-MesureFiche -Sb $sb -Jeu $Jeu
        [void]$sb.AppendLine('ARMOURY CRATE')
        Add-ChampFiche -Sb $sb -Libelle 'Mode' -Valeur $f.mode
        Add-ChampFiche -Sb $sb -Libelle 'Mémoire vidéo' -Valeur $f.vram
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('DANS LE JEU')
        Add-ChampFiche -Sb $sb -Libelle 'Résolution' -Valeur $f.resolution
        Add-ChampFiche -Sb $sb -Libelle 'Mise à l''échelle' -Valeur $f.upscaler
        [void]$sb.AppendLine('  ' + $script:TexteFsr41FicheJeux)
        Add-ChampFiche -Sb $sb -Libelle 'Préréglage' -Valeur $f.preset
        Add-Lignes -Sb $sb -Titre '  Réglages clés :' -Valeurs $f.reglagesCles -Retrait '    '
        $fps = [string]$f.planFps
        if ($f.fpsAttendus) { $fps += '   (attendu : ' + [string]$f.fpsAttendus + ')' }
        Add-ChampFiche -Sb $sb -Libelle 'Images par seconde' -Valeur $fps
        [void]$sb.AppendLine('  ' + $script:TexteVrrFicheJeux)
        [void]$sb.AppendLine('')
        Add-Lignes -Sb $sb -Titre 'AMD SOFTWARE (profil du jeu)' -Valeurs $f.amd
        if ($Priorite -ne $script:PrioriteParDefaut) {
            [void]$sb.AppendLine('')
            Add-Lignes -Sb $sb -Titre ('ADAPTATION À LA PRIORITÉ « ' + $p.Libelle + ' »') -Valeurs $p.Adaptation
        }
        [void]$sb.AppendLine('')
        Add-RemarquesFiche -Sb $sb -Fiche $f
        Add-EssaiEtapesFiche -Sb $sb
        Add-Lignes -Sb $sb -Titre 'SOURCES' -Valeurs $f.sources
    } elseif ($f) {
        # Fiche « données insuffisantes » : réglages génériques de la priorité, renvoi à la mesure
        [void]$sb.AppendLine($script:TexteDonneesInsuffisantesJeux)
        if ($f.origine) { [void]$sb.AppendLine('Origine : base de fiches externe ' + [string]$f.origine) }
        [void]$sb.AppendLine('')
        Add-MesureFiche -Sb $sb -Jeu $Jeu
        Add-BlocGeneriqueFiche -Sb $sb -Priorite $p
        Add-RemarquesFiche -Sb $sb -Fiche $f
        Add-EssaiEtapesFiche -Sb $sb
        Add-Lignes -Sb $sb -Titre 'SOURCES DE LA FICHE' -Valeurs $f.sources
        Add-Lignes -Sb $sb -Titre 'SOURCES DES RÈGLES GÉNÉRALES' -Valeurs $script:SourcesGenerales
    } else {
        [void]$sb.AppendLine('Base : recommandation générale (jeu non répertorié). Point de départ à ajuster en jeu avec le compteur d''images du Command Center.')
        [void]$sb.AppendLine('')
        Add-BlocGeneriqueFiche -Sb $sb -Priorite $p
        Add-EssaiEtapesFiche -Sb $sb
        Add-Lignes -Sb $sb -Titre 'SOURCES DES RÈGLES GÉNÉRALES' -Valeurs $script:SourcesGenerales
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('AUTRE SOURCE : réglages testés jeu par jeu sur rogallylife.com (site indépendant, en anglais) : bouton « Réglages ROG Ally Life » ou sous-onglet du même nom.')
    return $sb.ToString()
}

# Jeu sélectionné dans la liste (table de hachage de $script:JeuxDetectes), $null sinon
function Get-JeuSelectionne {
    $item = $script:UI.GrilleJeux.SelectedItem
    if (-not $item) { return $null }
    $i = -1
    if (-not [int]::TryParse([string]$item.Id, [ref]$i)) { return $null }
    if (($i -lt 0) -or ($i -ge @($script:JeuxDetectes).Count)) { return $null }
    return $script:JeuxDetectes[$i]
}

function Show-FicheSelectionnee {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { return }
    $script:UI.TxtFicheJeu.Text = Get-TexteFiche -Jeu $jeu -Priorite (Get-PrioriteCourante)
    $script:UI.TxtFicheJeu.ScrollToHome()
    # Les champs de notes ne sont rechargés que si le jeu change (un changement de priorité garde la saisie en cours)
    if ((Get-CleNoteJeu -Jeu $jeu) -ne $script:JeuxNotesCleAffichee) { Update-PanneauNotesJeu -Jeu $jeu }
    Update-PanneauReglagesJeu -Jeu $jeu
    # Onglet ROG Ally Life : nom du jeu prérempli, résultats précédents effacés si le jeu change
    $cle = Get-CleNoteJeu -Jeu $jeu
    if ($cle -ne $script:RalJeuAffiche) { $script:RalJeuAffiche = $cle; Update-PanneauRal -Jeu $jeu }
}

function Update-GrilleJeux {
    param($Jeux)
    $script:JeuxDetectes = @()
    $items = New-Object System.Collections.Generic.List[object]
    $i = 0
    foreach ($j in @($Jeux | Where-Object { $_ } | Sort-Object -Property { $_.Nom })) {
        $j.Fiche = Find-FicheJeu -Jeu $j
        $script:JeuxDetectes += $j
        $item = New-Object OptimiseurPC.Item
        $item.Id = [string]$i
        $item.Nom = $j.Nom
        $item.Source = $j.Plateforme
        $item.Chemin = $j.Dossier
        $item.Info = ([string]$j.Lecteur).TrimEnd('\')
        if ($j.MajEnAttente -eq $true) { $item.Avis = 'oui' } elseif ($j.MajEnAttente -eq $false) { $item.Avis = 'non' } else { $item.Avis = '' }
        if (-not $j.Fiche) { $item.Etat = 'Générale' }
        elseif ($j.Fiche.donneesInsuffisantes -eq $true) { $item.Etat = 'À mesurer' }
        else { $item.Etat = 'Répertoriée' }
        $items.Add($item)
        $i++
    }
    $script:UI.GrilleJeux.ItemsSource = @($items.ToArray())
    $nbVerifiees = @($script:JeuxDetectes | Where-Object { $_.Fiche }).Count
    $nbMaj = @($script:JeuxDetectes | Where-Object { $_.MajEnAttente -eq $true }).Count
    Write-Journal ('Jeux détectés : {0} (dont {1} avec fiche répertoriée, {2} avec une mise à jour Steam en attente).' -f $script:JeuxDetectes.Count, $nbVerifiees, $nbMaj)
    Update-SurveillanceIndexJeux
    if ($script:JeuxDetectes.Count -gt 0) { $script:UI.GrilleJeux.SelectedIndex = 0 }
    else {
        $script:UI.TxtFicheJeu.Text = 'Aucun jeu détecté. Les jeux installés hors des lanceurs reconnus ne sont pas listés.'
        Update-PanneauNotesJeu -Jeu $null
        Update-PanneauReglagesJeu -Jeu $null
    }
}

function Start-DetectionJeux {
    [void](Start-Tache -Nom 'Détection des jeux installés' -Code '$Sync.Resultat = @(Get-JeuxInstalles)' -ALaFin { Update-GrilleJeux -Jeux $Sync.Resultat })
}

function Export-FichesJeux {
    if (-not $script:JeuxDetectes -or $script:JeuxDetectes.Count -eq 0) { Show-Message 'Lancez d''abord la détection des jeux.'; return }
    $priorite = Get-PrioriteCourante
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Fiches de réglages - Optimiseur PC</title>')
    [void]$sb.AppendLine('<style>body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#111827}pre{white-space:pre-wrap;font-family:Consolas,monospace;font-size:13px;background:#F9FAFB;border:1px solid #E5E7EB;border-radius:6px;padding:14px}h1{font-size:20px}</style></head><body>')
    [void]$sb.AppendLine('<h1>Fiches de réglages - ' + [System.Net.WebUtility]::HtmlEncode($script:Priorites[$priorite].Libelle) + '</h1>')
    foreach ($j in $script:JeuxDetectes) {
        [void]$sb.AppendLine('<pre>' + [System.Net.WebUtility]::HtmlEncode((Get-TexteFiche -Jeu $j -Priorite $priorite)) + '</pre>')
    }
    [void]$sb.AppendLine('</body></html>')
    $fichier = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Fiches de réglages - Optimiseur PC.html'
    [IO.File]::WriteAllText($fichier, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
    Write-Journal ('Fiches exportées : ' + $fichier)
    Start-Process -FilePath $fichier
}

# ---------- Notes personnelles (C:\ProgramData\OptimiseurPC\mes_jeux.json) ----------
function Get-CleNoteJeu {
    param($Jeu)
    if (-not $Jeu) { return '' }
    return (Get-NomNormalise ([string]$Jeu.Nom))
}

function Get-NoteJeu {
    param($Jeu)
    $cle = Get-CleNoteJeu -Jeu $Jeu
    if ($cle -and $script:NotesJeux.ContainsKey($cle)) { return $script:NotesJeux[$cle] }
    return $null
}

function Read-NotesJeux {
    $script:NotesJeux = @{}
    $script:NotesJeuxInvalide = $false
    if (-not (Test-Path -LiteralPath $script:FichierNotesJeux -PathType Leaf)) { return }
    try {
        $texte = Get-Content -LiteralPath $script:FichierNotesJeux -Raw -Encoding UTF8 -ErrorAction Stop
        if ((-not $texte) -or (-not $texte.Trim())) { return }
        $doc = $texte | ConvertFrom-Json
        $script:JeuxFicheAuto = ($doc.ficheAuto -eq $true)
        foreach ($e in @($doc.jeux)) {
            if ((-not $e) -or (-not $e.cle)) { continue }
            $script:NotesJeux[[string]$e.cle] = @{ Nom = [string]$e.nom; Profil = [string]$e.profilRetenu; Fps = [string]$e.fps
                                                   Reglages = [string]$e.reglages; Date = [string]$e.date }
        }
        if ($script:NotesJeux.Count -gt 0) { Write-Journal ('Notes personnelles de jeux chargées : {0} jeu(x).' -f $script:NotesJeux.Count) }
    } catch {
        $script:NotesJeuxInvalide = $true
        Write-Journal ('Notes personnelles de jeux illisibles ({0}) : {1}. Le fichier sera conservé sous un autre nom au prochain enregistrement.' -f $script:FichierNotesJeux, $_.Exception.Message)
    }
}

function Save-NotesJeux {
    # Un fichier illisible n'est jamais écrasé : il est d'abord copié sous un autre nom
    if ($script:NotesJeuxInvalide -and (Test-Path -LiteralPath $script:FichierNotesJeux -PathType Leaf)) {
        $copie = $script:FichierNotesJeux + '.illisible_' + (Get-Date).ToString('yyyyMMdd_HHmmss', [Globalization.CultureInfo]::InvariantCulture)
        Copy-Item -LiteralPath $script:FichierNotesJeux -Destination $copie -Force -ErrorAction Stop
        Write-Journal ('Ancien fichier de notes illisible conservé : ' + $copie)
        $script:NotesJeuxInvalide = $false
    }
    $liste = @(foreach ($cle in @($script:NotesJeux.Keys | Sort-Object)) {
        $n = $script:NotesJeux[$cle]
        [ordered]@{ cle = [string]$cle; nom = [string]$n.Nom; profilRetenu = [string]$n.Profil; fps = [string]$n.Fps; reglages = [string]$n.Reglages; date = [string]$n.Date }
    })
    $doc = [ordered]@{ version = 1; ficheAuto = [bool]$script:JeuxFicheAuto; jeux = $liste }
    $json = ConvertTo-Json -InputObject $doc -Depth 6
    [IO.File]::WriteAllText($script:FichierNotesJeux, $json, [Text.Encoding]::UTF8)
}

function Update-PanneauNotesJeu {
    param($Jeu)
    $script:UI.ComboJeuxProfilRetenu.SelectedIndex = 0
    if (-not $Jeu) {
        $script:JeuxNotesCleAffichee = $null
        $script:UI.TxtJeuxNoteJeu.Text = 'Sélectionnez un jeu dans la liste.'
        $script:UI.TxtJeuxNoteFps.Text = ''
        $script:UI.TxtJeuxNoteReglages.Text = ''
        $script:UI.TxtJeuxNoteEtat.Text = ''
        $script:UI.BtnJeuxEnregistrerNote.IsEnabled = $false
        return
    }
    $script:JeuxNotesCleAffichee = Get-CleNoteJeu -Jeu $Jeu
    $n = Get-NoteJeu -Jeu $Jeu
    $script:UI.TxtJeuxNoteJeu.Text = 'Mes notes : ' + [string]$Jeu.Nom
    $script:UI.BtnJeuxEnregistrerNote.IsEnabled = $true
    $profil = ''; $fps = ''; $reglages = ''
    if ($n) { $profil = [string]$n.Profil; $fps = [string]$n.Fps; $reglages = [string]$n.Reglages }
    $script:UI.TxtJeuxNoteFps.Text = $fps
    $script:UI.TxtJeuxNoteReglages.Text = $reglages
    foreach ($ci in $script:UI.ComboJeuxProfilRetenu.Items) {
        if ([string]$ci.Tag -eq $profil) { $script:UI.ComboJeuxProfilRetenu.SelectedItem = $ci }
    }
    if ($n) { $script:UI.TxtJeuxNoteEtat.Text = 'Dernier enregistrement : ' + (Format-DateNoteJeu $n.Date) + '. Videz les champs puis enregistrez pour effacer ces notes.' }
    else { $script:UI.TxtJeuxNoteEtat.Text = 'Aucune note pour ce jeu.' }
}

function Save-NoteJeuSelectionne {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { Show-Message 'Sélectionnez d''abord un jeu dans la liste.'; return }
    $cle = Get-CleNoteJeu -Jeu $jeu
    if (-not $cle) { Show-Message 'Le nom de ce jeu ne permet pas d''enregistrer des notes.' -Avertissement; return }
    $profil = ''
    $ci = $script:UI.ComboJeuxProfilRetenu.SelectedItem
    if ($ci -and $ci.Tag) { $profil = [string]$ci.Tag }
    $fps = ([string]$script:UI.TxtJeuxNoteFps.Text).Trim()
    $reglages = ([string]$script:UI.TxtJeuxNoteReglages.Text).Trim()
    if ((-not $profil) -and (-not $fps) -and (-not $reglages)) {
        if (-not $script:NotesJeux.ContainsKey($cle)) { Show-Message 'Rien à enregistrer : les champs sont vides.'; return }
        if (-not (Confirm-Action ('Effacer les notes enregistrées pour {0} ?' -f $jeu.Nom))) { return }
        $script:NotesJeux.Remove($cle)
        $action = 'Notes effacées : '
    } else {
        $script:NotesJeux[$cle] = @{ Nom = [string]$jeu.Nom; Profil = $profil; Fps = $fps; Reglages = $reglages
                                     Date = (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture) }
        $action = 'Notes enregistrées : '
    }
    Save-NotesJeux
    Write-Journal ($action + [string]$jeu.Nom + ' (' + $script:FichierNotesJeux + ')')
    $script:JeuxNotesCleAffichee = $null
    Show-FicheSelectionnee
}

# ---------- Base de fiches externe (jeux.json à côté du script ou dans C:\ProgramData\OptimiseurPC) ----------
function Import-FichierFichesJeux {
    param([string]$Chemin)
    $entrees = @()
    try {
        $texte = Get-Content -LiteralPath $Chemin -Raw -Encoding UTF8 -ErrorAction Stop
        if ((-not $texte) -or (-not $texte.Trim())) { throw 'fichier vide' }
        foreach ($e in ($texte | ConvertFrom-Json)) { $entrees += $e }
    } catch {
        Write-Journal ('Base de fiches externe ignorée ({0}) : JSON invalide ou illisible : {1}' -f $Chemin, $_.Exception.Message)
        return
    }
    # Forme acceptée aussi : { "jeux": [ ... ] }
    if (($entrees.Count -eq 1) -and $entrees[0] -and $entrees[0].PSObject.Properties['jeux']) { $entrees = @($entrees[0].jeux) }
    $ajoutees = 0; $remplacees = 0; $ignorees = 0
    foreach ($e in $entrees) {
        if ((-not $e) -or (-not $e.PSObject.Properties['nom']) -or (-not ([string]$e.nom).Trim())) { $ignorees++; continue }
        $e | Add-Member -NotePropertyName 'origine' -NotePropertyValue $Chemin -Force
        $cle = Get-NomNormalise ([string]$e.nom)
        $index = -1
        for ($i = 0; $i -lt $script:BaseJeux.Count; $i++) {
            if ((Get-NomNormalise ([string]$script:BaseJeux[$i].nom)) -eq $cle) { $index = $i; break }
        }
        if ($index -ge 0) { $script:BaseJeux[$index] = $e; $remplacees++ }
        else { $script:BaseJeux += $e; $ajoutees++ }
    }
    $msg = 'Base de fiches externe chargée ({0}) : {1} ajoutée(s), {2} remplacée(s)' -f $Chemin, $ajoutees, $remplacees
    if ($ignorees -gt 0) { $msg += (', {0} entrée(s) sans « nom » ignorée(s)' -f $ignorees) }
    Write-Journal ($msg + '.')
}

function Import-FichesJeuxExternes {
    $fichiers = New-Object System.Collections.Generic.List[string]
    try { if ($PSScriptRoot) { $fichiers.Add((Join-Path $PSScriptRoot $script:NomBaseJeuxExterne)) } } catch { }
    $fichiers.Add((Join-Path $script:DossierDonnees $script:NomBaseJeuxExterne))
    $vus = @{}
    # Ordre : dossier du script puis C:\ProgramData\OptimiseurPC (une fiche de ce dernier l'emporte à nom égal)
    foreach ($f in $fichiers) {
        $cle = $f.ToLowerInvariant()
        if ($vus.ContainsKey($cle)) { continue }
        $vus[$cle] = $true
        if (Test-Path -LiteralPath $f -PathType Leaf) { Import-FichierFichesJeux -Chemin $f }
    }
}

# ---------- Sauvegarde et restauration des réglages graphiques d'un jeu (copie seule, jamais d'écriture automatique) ----------
# %DOCUMENTS% désigne le dossier Documents réel (déplacé vers OneDrive le cas échéant)
function Expand-CheminJeu {
    param([string]$Chemin)
    if (-not $Chemin) { return '' }
    $documents = ''
    try { $documents = [Environment]::GetFolderPath('MyDocuments') } catch { }
    if ($documents) { $Chemin = $Chemin.Replace('%DOCUMENTS%', $documents) }
    return [Environment]::ExpandEnvironmentVariables($Chemin)
}

# Fichier (ou dossier) de réglages d'un jeu selon sa plateforme : $null si la fiche n'en connaît pas
function Resolve-FichierConfigJeu {
    param([hashtable]$Jeu)
    $f = $Jeu.Fiche
    if (-not (Test-ProprieteFiche $f 'configFichier')) { return $null }
    $entrees = @($f.configFichier | Where-Object { $_ })
    if ($entrees.Count -eq 0) { return $null }
    $candidats = @()
    foreach ($e in $entrees) {
        # Forme complète { magasin, type, chemin } ; une simple chaîne (base externe) vaut pour tous les magasins
        if ($e -is [string]) { $magasin = 'tous'; $brut = $e; $type = '' }
        else { $magasin = [string]$e.magasin; $brut = [string]$e.chemin; $type = [string]$e.type }
        if ($magasin -and ($magasin -ne 'tous') -and ($magasin -ne [string]$Jeu.Plateforme)) { continue }
        $chemin = Expand-CheminJeu $brut
        if ($chemin) { $candidats += @{ Chemin = $chemin; Type = $type } }
    }
    if ($candidats.Count -eq 0) { return @{ Chemin = ''; Existe = $false; EstDossier = $false; Aucun = $true } }
    foreach ($c in $candidats) {
        $existe = $false
        try { $existe = Test-Path -LiteralPath $c.Chemin } catch { }
        if ($existe) { return @{ Chemin = $c.Chemin; Existe = $true; EstDossier = (Test-Path -LiteralPath $c.Chemin -PathType Container); Aucun = $false } }
    }
    return @{ Chemin = $candidats[0].Chemin; Existe = $false; EstDossier = ($candidats[0].Type -eq 'dossier'); Aucun = $false }
}

function Get-DossierSauvegardesJeu {
    param([hashtable]$Jeu)
    $nom = [string]$Jeu.Nom
    foreach ($c in [IO.Path]::GetInvalidFileNameChars()) { $nom = $nom.Replace([string]$c, '_') }
    $nom = $nom.Replace('[', '_').Replace(']', '_').Trim().TrimEnd('.')
    if ($nom.Length -gt 60) { $nom = $nom.Substring(0, 60).Trim() }
    if (-not $nom) { $nom = 'jeu' }
    return (Join-Path $script:DossierSauvegardesJeux $nom)
}

# Sauvegardes d'un jeu, de la plus récente à la plus ancienne : @{ Libelle; Chemin; Nom }
function Get-SauvegardesJeu {
    param([hashtable]$Jeu)
    $dossier = Get-DossierSauvegardesJeu -Jeu $Jeu
    $res = @()
    if (-not (Test-Path -LiteralPath $dossier -PathType Container)) { return $res }
    foreach ($d in @(Get-ChildItem -LiteralPath $dossier -Directory -ErrorAction SilentlyContinue | Sort-Object -Property Name -Descending)) {
        $libelle = $d.Name
        $m = [regex]::Match($d.Name, '^(\d{4})-(\d{2})-(\d{2})_(\d{2})-(\d{2})-(\d{2})(_avant_restauration)?$')
        if ($m.Success) {
            $libelle = '{0}/{1}/{2} à {3}:{4}:{5}' -f $m.Groups[3].Value, $m.Groups[2].Value, $m.Groups[1].Value, $m.Groups[4].Value, $m.Groups[5].Value, $m.Groups[6].Value
            if ($m.Groups[7].Success) { $libelle += ' (état avant une restauration)' }
        }
        $res += @{ Libelle = $libelle; Chemin = $d.FullName; Nom = $d.Name }
    }
    return $res
}

# Copie horodatée du fichier ou du dossier de réglages ; renvoie le dossier de la sauvegarde
function Backup-ReglagesJeu {
    param([hashtable]$Jeu, [hashtable]$Config, [string]$Suffixe = '')
    $nom = (Get-Date).ToString('yyyy-MM-dd_HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture)
    if ($Suffixe) { $nom += '_' + $Suffixe }
    $dest = Join-Path (Get-DossierSauvegardesJeu -Jeu $Jeu) $nom
    [void][IO.Directory]::CreateDirectory($dest)
    Copy-Item -LiteralPath $Config.Chemin -Destination $dest -Recurse -Force -ErrorAction Stop
    return $dest
}

# Noms d'exécutables (normalisés) cités dans les alias d'une fiche
function Get-ExecutablesFicheJeu {
    param($Fiche)
    $res = @()
    if (-not $Fiche) { return $res }
    foreach ($a in @($Fiche.alias)) {
        $t = [string]$a
        if ($t -and $t.EndsWith('.exe', [StringComparison]::OrdinalIgnoreCase)) {
            $n = Get-NomNormalise $t
            if ($n.Length -ge 5) { $res += $n }
        }
    }
    return $res
}

# Dossier assez précis pour reconnaître les processus d'un jeu (ni racine de lecteur, ni dossier système commun)
function Test-DossierSurveillableJeu {
    param([string]$Dossier)
    if ((-not $Dossier) -or ($Dossier.Length -le 3)) { return $false }
    $d = $Dossier.TrimEnd('\').ToLowerInvariant()
    $communs = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:SystemRoot, $env:ProgramData, $env:USERPROFILE,
                 $env:LOCALAPPDATA, $env:APPDATA, ([string]$env:ProgramFiles + '\WindowsApps'))
    foreach ($c in $communs) { if ($c -and ($d -eq ([string]$c).TrimEnd('\').ToLowerInvariant())) { return $false } }
    return $true
}

# Noms de processus jamais examinés (liste du module et processus protégés de la base), construite une fois
function Get-ProcessusIgnoresJeux {
    if ($script:JeuxProcessusIgnoresSet.Count -eq 0) {
        foreach ($n in @($script:JeuxProcessusIgnores) + @($script:ProcessusProteges)) { if ($n) { [void]$script:JeuxProcessusIgnoresSet.Add([string]$n) } }
    }
    return ,$script:JeuxProcessusIgnoresSet
}

# Jeu en cours d'exécution ? EnCours : trouvé ; Verifiable : faux si ni dossier ni exécutable connu
function Test-JeuEnCours {
    param([hashtable]$Jeu)
    $prefixe = ''
    if (Test-DossierSurveillableJeu ([string]$Jeu.Dossier)) { $prefixe = ([string]$Jeu.Dossier).TrimEnd('\').ToLowerInvariant() + '\' }
    $exes = @(Get-ExecutablesFicheJeu -Fiche $Jeu.Fiche)
    $resultat = @{ EnCours = $false; Verifiable = [bool]($prefixe -or ($exes.Count -gt 0)) }
    if (-not $resultat.Verifiable) { return $resultat }
    $session = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    $ignores = Get-ProcessusIgnoresJeux
    $procs = [System.Diagnostics.Process]::GetProcesses()
    try {
        foreach ($p in $procs) {
            if ($p.SessionId -ne $session) { continue }
            if ($exes -contains (Get-NomNormalise ($p.ProcessName + '.exe'))) { $resultat.EnCours = $true; break }
            if ($prefixe -and (-not $ignores.Contains($p.ProcessName))) {
                $c = $null
                try { $c = $p.MainModule.FileName } catch { }
                if ($c -and $c.ToLowerInvariant().StartsWith($prefixe, [StringComparison]::Ordinal)) { $resultat.EnCours = $true; break }
            }
        }
    } finally { foreach ($p in $procs) { try { $p.Dispose() } catch { } } }
    return $resultat
}

function Update-PanneauReglagesJeu {
    param($Jeu)
    $script:UI.BtnJeuxSauverReglages.IsEnabled = $false
    $script:UI.BtnJeuxRestaurerReglages.IsEnabled = $false
    $script:UI.BtnJeuxOuvrirConfig.IsEnabled = $false
    $script:UI.ComboJeuxSauvegardes.Items.Clear()
    if ($script:AutreCompte) { $script:UI.TxtJeuxConfigEtat.Text = $script:TexteAutreCompteJeux; return }
    if (-not $Jeu) { $script:UI.TxtJeuxConfigEtat.Text = 'Sélectionnez un jeu dans la liste.'; return }
    $cfg = Resolve-FichierConfigJeu -Jeu $Jeu
    if (-not $cfg) {
        $script:UI.TxtJeuxConfigEtat.Text = ('Aucun fichier de réglages répertorié pour {0}. Jeux concernés à ce jour : Cyberpunk 2077, Red Dead Redemption 2 et Forza Horizon 5 (emplacements relevés sur PCGamingWiki), plus les fiches de la base externe qui renseignent « configFichier ».' -f $Jeu.Nom)
        return
    }
    if ($cfg.Aucun) { $script:UI.TxtJeuxConfigEtat.Text = ('Emplacement des réglages inconnu pour la version « {0} » de ce jeu.' -f $Jeu.Plateforme); return }
    $sauvegardes = @(Get-SauvegardesJeu -Jeu $Jeu)
    foreach ($s in $sauvegardes) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $s.Libelle
        $ci.Tag = $s.Chemin
        [void]$script:UI.ComboJeuxSauvegardes.Items.Add($ci)
    }
    if ($sauvegardes.Count -gt 0) { $script:UI.ComboJeuxSauvegardes.SelectedIndex = 0 }
    $type = 'Fichier'
    if ($cfg.EstDossier) { $type = 'Dossier' }
    if ($cfg.Existe) {
        $script:UI.TxtJeuxConfigEtat.Text = ("{0} de réglages : {1}`nSauvegardes disponibles : {2} (dans {3})." -f $type, $cfg.Chemin, $sauvegardes.Count, (Get-DossierSauvegardesJeu -Jeu $Jeu))
        $script:UI.BtnJeuxSauverReglages.IsEnabled = $true
        $script:UI.BtnJeuxOuvrirConfig.IsEnabled = $true
        $script:UI.BtnJeuxRestaurerReglages.IsEnabled = ($sauvegardes.Count -gt 0)
    } else {
        $script:UI.TxtJeuxConfigEtat.Text = ("{0} de réglages introuvable : {1}`nLancez le jeu une fois et modifiez un réglage pour le créer, ou vérifiez l'emplacement. Boutons désactivés." -f $type, $cfg.Chemin)
    }
}

function Backup-ReglagesJeuSelectionne {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { Show-Message 'Sélectionnez d''abord un jeu dans la liste.'; return }
    if ($script:AutreCompte) { Show-Message $script:TexteAutreCompteJeux -Avertissement; return }
    $cfg = Resolve-FichierConfigJeu -Jeu $jeu
    if ((-not $cfg) -or (-not $cfg.Existe)) { Show-Message 'Fichier de réglages introuvable pour ce jeu : rien à sauvegarder.' -Avertissement; return }
    $dest = Backup-ReglagesJeu -Jeu $jeu -Config $cfg
    Write-Journal ('Réglages de {0} sauvegardés : {1}' -f $jeu.Nom, $dest)
    Update-PanneauReglagesJeu -Jeu $jeu
    Show-Message ("Réglages sauvegardés (copie seule, rien n’a été modifié dans le jeu).`n`nCopie : {0}`n`nPour revenir à cet état plus tard : jeu fermé, choisissez cette sauvegarde puis « Restaurer »." -f $dest)
}

function Restore-ReglagesJeuSelectionne {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { Show-Message 'Sélectionnez d''abord un jeu dans la liste.'; return }
    if ($script:AutreCompte) { Show-Message $script:TexteAutreCompteJeux -Avertissement; return }
    $cfg = Resolve-FichierConfigJeu -Jeu $jeu
    if ((-not $cfg) -or (-not $cfg.Existe)) { Show-Message 'Fichier de réglages introuvable pour ce jeu : restauration impossible.' -Avertissement; return }
    $ci = $script:UI.ComboJeuxSauvegardes.SelectedItem
    if ((-not $ci) -or (-not $ci.Tag)) { Show-Message 'Choisissez d''abord la sauvegarde à restaurer.'; return }
    $source = Join-Path ([string]$ci.Tag) (Split-Path -Path $cfg.Chemin -Leaf)
    if (-not (Test-Path -LiteralPath $source)) {
        Show-Message ('Cette sauvegarde ne contient pas « {0} » : restauration impossible.' -f (Split-Path -Path $cfg.Chemin -Leaf)) -Avertissement
        return
    }
    $etat = Test-JeuEnCours -Jeu $jeu
    if ($etat.EnCours) { Show-Message ('{0} semble en cours d''exécution. Fermez le jeu, puis relancez la restauration.' -f $jeu.Nom) -Avertissement; return }
    $question = "Restaurer les réglages de {0} sauvegardés le {1} ?`n`nL’état actuel sera d’abord sauvegardé : vous pourrez y revenir avec le même bouton." -f $jeu.Nom, [string]$ci.Content
    if (-not $etat.Verifiable) { $question += "`n`nL’application ne peut pas vérifier que le jeu est fermé : fermez-le avant de continuer." }
    if (-not (Confirm-Action $question)) { return }
    $avant = Backup-ReglagesJeu -Jeu $jeu -Config $cfg -Suffixe 'avant_restauration'
    if ($cfg.EstDossier) {
        # Fichiers de la sauvegarde recopiés par-dessus ; aucun fichier n'est supprimé
        foreach ($enfant in @(Get-ChildItem -LiteralPath $source -Force -ErrorAction Stop)) {
            Copy-Item -LiteralPath $enfant.FullName -Destination $cfg.Chemin -Recurse -Force -ErrorAction Stop
        }
    } else {
        Copy-Item -LiteralPath $source -Destination $cfg.Chemin -Force -ErrorAction Stop
    }
    Write-Journal ('Réglages de {0} restaurés depuis {1} ; état précédent sauvegardé dans {2}' -f $jeu.Nom, [string]$ci.Tag, $avant)
    Update-PanneauReglagesJeu -Jeu $jeu
    Show-Message ("Réglages restaurés.`n`nL’état précédent a été sauvegardé dans :`n{0}`n`nPour l’annuler : choisissez la sauvegarde « état avant une restauration » la plus récente, puis « Restaurer »." -f $avant)
}

function Open-DossierConfigJeu {
    $jeu = Get-JeuSelectionne
    if (-not $jeu) { Show-Message 'Sélectionnez d''abord un jeu dans la liste.'; return }
    if ($script:AutreCompte) { Show-Message $script:TexteAutreCompteJeux -Avertissement; return }
    $cfg = Resolve-FichierConfigJeu -Jeu $jeu
    if ((-not $cfg) -or (-not $cfg.Existe)) { Show-Message 'Fichier de réglages introuvable pour ce jeu.' -Avertissement; return }
    if ($cfg.EstDossier) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $cfg.Chemin) }
    else { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $cfg.Chemin) }
}

# ---------- Fiche affichée au lancement d'un jeu détecté (minuterie légère, désactivée par défaut) ----------
function Update-SurveillanceIndexJeux {
    $prefixes = @()
    $exes = @{}
    for ($i = 0; $i -lt @($script:JeuxDetectes).Count; $i++) {
        $j = $script:JeuxDetectes[$i]
        $d = [string]$j.Dossier
        if (Test-DossierSurveillableJeu $d) { $prefixes += @{ Prefixe = ($d.TrimEnd('\').ToLowerInvariant() + '\'); Index = $i } }
        foreach ($exe in @(Get-ExecutablesFicheJeu -Fiche $j.Fiche)) { if (-not $exes.ContainsKey($exe)) { $exes[$exe] = $i } }
    }
    # Dossier le plus précis d'abord
    $script:JeuxPrefixesSurveilles = @($prefixes | Sort-Object -Property { $_.Prefixe.Length } -Descending)
    $script:JeuxExecutablesSurveilles = $exes
}

# Index du jeu détecté auquel appartient un processus, -1 sinon (nom d'exécutable de la fiche, puis dossier du jeu)
function Find-JeuProcessus {
    param([System.Diagnostics.Process]$Processus)
    $nomExe = Get-NomNormalise ($Processus.ProcessName + '.exe')
    if ($script:JeuxExecutablesSurveilles.ContainsKey($nomExe)) { return [int]$script:JeuxExecutablesSurveilles[$nomExe] }
    if (@($script:JeuxPrefixesSurveilles).Count -eq 0) { return -1 }
    $chemin = $null
    try { $chemin = $Processus.MainModule.FileName } catch { }
    if (-not $chemin) { return -1 }
    $c = $chemin.ToLowerInvariant()
    foreach ($p in $script:JeuxPrefixesSurveilles) {
        if ($c.StartsWith($p.Prefixe, [StringComparison]::Ordinal)) { return [int]$p.Index }
    }
    return -1
}

function Show-FicheJeuLance {
    param([int]$Index, [string]$NomProcessus)
    $jeu = $script:JeuxDetectes[$Index]
    $item = $null
    foreach ($it in @($script:UI.GrilleJeux.ItemsSource)) { if ([string]$it.Id -eq [string]$Index) { $item = $it; break } }
    if (-not $item) { return }
    Write-Journal ('Jeu lancé détecté : {0} (processus {1}). Fiche affichée dans l''onglet Jeux.' -f $jeu.Nom, $NomProcessus)
    # La fenêtre n'est pas ramenée au premier plan : le jeu garde la main
    $script:UI.Onglets.SelectedItem = $script:UI.OngletJeux
    $script:UI.TabJeuxDetail.SelectedIndex = 0
    if ([object]::ReferenceEquals($script:UI.GrilleJeux.SelectedItem, $item)) { Show-FicheSelectionnee }
    else { $script:UI.GrilleJeux.SelectedItem = $item }
    $script:UI.GrilleJeux.ScrollIntoView($item)
}

# Un passage de la minuterie : seuls les processus apparus depuis le passage précédent sont examinés
function Invoke-SurveillanceJeux {
    # Suspendue pendant les tâches de fond, sauf pendant la mesure d'une session de jeu (c'est justement le moment où un jeu démarre)
    if ($script:Tache -and (-not ($script:MesNomTacheSession -and ($script:Tache.Nom -eq $script:MesNomTacheSession)))) { return }
    if (@($script:JeuxDetectes).Count -eq 0) { return }
    $procs = $null
    try {
        $ignores = Get-ProcessusIgnoresJeux
        $procs = [System.Diagnostics.Process]::GetProcesses()
        $vivants = New-Object 'System.Collections.Generic.HashSet[int]'
        $aExaminer = New-Object 'System.Collections.Generic.List[System.Diagnostics.Process]'
        foreach ($p in $procs) {
            [void]$vivants.Add($p.Id)
            if (-not $script:JeuxPidsVus.Add($p.Id)) { continue }
            if (($p.Id -le 4) -or ($p.SessionId -ne $script:JeuxSessionCourante)) { continue }
            if ($ignores.Contains($p.ProcessName)) { continue }
            if ($aExaminer.Count -lt $script:JeuxMaxProcessusParPassage) { $aExaminer.Add($p) }
        }
        $script:JeuxPidsVus.IntersectWith($vivants)
        foreach ($p in $aExaminer) {
            $index = Find-JeuProcessus -Processus $p
            if ($index -ge 0) { Show-FicheJeuLance -Index $index -NomProcessus $p.ProcessName; break }
        }
    } catch {
        Write-Journal ('Fiche au lancement d''un jeu arrêtée après une erreur : ' + $_.Exception.Message)
        $script:JeuxInitEnCours = $true
        try { $script:UI.ChkJeuxFicheAuto.IsChecked = $false } finally { $script:JeuxInitEnCours = $false }
        if ($script:MinuterieJeux) { $script:MinuterieJeux.Stop() }
    } finally {
        if ($procs) { foreach ($p in $procs) { try { $p.Dispose() } catch { } } }
    }
}

function Set-SurveillanceJeux {
    param([bool]$Actif)
    # Choix mémorisé dans mes_jeux.json, sauf pendant le rétablissement de ce choix au démarrage
    if (-not $script:JeuxInitEnCours) {
        $script:JeuxFicheAuto = $Actif
        try { Save-NotesJeux } catch { Write-Journal ('Choix « fiche au lancement » non enregistré : ' + $_.Exception.Message) }
    }
    if (-not $Actif) {
        if ($script:MinuterieJeux) { $script:MinuterieJeux.Stop() }
        Write-Journal 'Fiche au lancement d''un jeu : désactivée.'
        return
    }
    if (-not $script:MinuterieJeux) {
        $script:MinuterieJeux = New-Object System.Windows.Threading.DispatcherTimer
        $script:MinuterieJeux.Interval = [TimeSpan]::FromSeconds([Math]::Max(20, [int]$script:JeuxIntervalleSurveillanceS))
        $script:MinuterieJeux.add_Tick({ Invoke-SurveillanceJeux })
    }
    [void](Get-ProcessusIgnoresJeux)
    $script:JeuxSessionCourante = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    # Processus déjà lancés : ignorés ; seul un jeu qui démarre ensuite affiche sa fiche
    $script:JeuxPidsVus.Clear()
    $procs = [System.Diagnostics.Process]::GetProcesses()
    try { foreach ($p in $procs) { [void]$script:JeuxPidsVus.Add($p.Id) } }
    finally { foreach ($p in $procs) { try { $p.Dispose() } catch { } } }
    $script:MinuterieJeux.Start()
    Write-Journal ('Fiche au lancement d''un jeu : activée (vérification toutes les {0} s, suspendue pendant les tâches de fond).' -f [int]$script:MinuterieJeux.Interval.TotalSeconds)
}

# Démarrage du module : base externe, notes, choix « fiche au lancement » (léger, aucun accès réseau)
function Initialize-ModuleJeux {
    try { Import-FichesJeuxExternes } catch { Write-Journal ('Base de fiches externe non chargée : ' + $_.Exception.Message) }
    Read-NotesJeux
    Update-PanneauNotesJeu -Jeu $null
    Update-PanneauReglagesJeu -Jeu $null
    if ($script:JeuxFicheAuto) {
        $script:JeuxInitEnCours = $true
        try { $script:UI.ChkJeuxFicheAuto.IsChecked = $true } finally { $script:JeuxInitEnCours = $false }
    }
}

# ---------- ROG Ally Life (rogallylife.com) ----------
# Liens ouverts par l'Explorateur : le navigateur démarre avec les droits normaux, pas en administrateur
function Open-JeuxLien {
    param([string]$Adresse)
    if (-not $Adresse) { return }
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"{0}"' -f $Adresse) -ErrorAction Stop }
    catch { Start-Process $Adresse }
    Write-Journal ('Ouverture : ' + $Adresse)
}

# Nom du jeu nettoyé pour la recherche (symboles, éditions), puis variantes plus courtes
function Get-RalRequetes {
    param([string]$Nom)
    $n = [string]$Nom
    $n = $n -replace '[™®©]', ''
    $n = $n -replace '\([^)]*\)|\[[^\]]*\]', ' '
    $n = $n -replace '(?i)\b(standard|deluxe|ultimate|gold|premium|complete|definitive|digital|enhanced|anniversary|game of the year|goty)\s+edition\b', ' '
    $n = $n -replace '(?i)\b(for windows|windows edition|pc edition)\b', ' '
    $n = ($n -replace '\s+', ' ').Trim(' ', '-', ':')
    $liste = New-Object System.Collections.Generic.List[string]
    if ($n) { $liste.Add($n) }
    $court = ($n -split '\s*[:–—]\s*|\s+-\s+')[0].Trim()
    if ($court -and ($court -ne $n)) { $liste.Add($court) }
    $mots = @($court -split ' ' | Where-Object { $_ })
    if ($mots.Count -ge 4) { $liste.Add(($mots[0..2] -join ' ')) }
    return @($liste | Select-Object -Unique)
}

function Update-PanneauRal {
    param($Jeu)
    $script:RalPages = @()
    $script:UI.GrilleJeuxRal.ItemsSource = $null
    $script:UI.BtnJeuxRalOuvrir.IsEnabled = $false
    if ($Jeu) {
        $script:UI.TxtJeuxRalRecherche.Text = (@(Get-RalRequetes -Nom $Jeu.Nom) | Select-Object -First 1)
        $script:UI.TxtJeuxRalEtat.Text = 'Cliquez sur « Chercher » (ou « Réglages ROG Ally Life » au-dessus de la liste) pour trouver la page de ce jeu.'
    } else {
        $script:UI.TxtJeuxRalEtat.Text = 'Saisissez le nom d''un jeu, puis cliquez sur « Chercher ».'
    }
}

# $Ouvrir : ouvre directement la meilleure page (réglages du jeu, Xbox Ally X en priorité)
function Start-RalRecherche {
    param([string]$Texte, [bool]$Ouvrir = $false)
    $Texte = ([string]$Texte).Trim()
    if (-not $Texte) { Show-Message 'Saisissez le nom du jeu à chercher.'; return }
    $requetes = @(Get-RalRequetes -Nom $Texte)
    if ($requetes.Count -eq 0) { $requetes = @($Texte) }
    # Cle : jeu sélectionné au moment de la demande (les résultats d'un jeu qui n'est plus sélectionné n'ouvrent rien)
    $entree = @{ Requetes = $requetes; Noms = $requetes; Ouvrir = $Ouvrir; Texte = $Texte; Cle = $script:RalJeuAffiche }
    # Tâche de fond en cours (mesure d'une session : jusqu'à 4 h) : la recherche du site s'ouvre tout de suite
    if ($script:Tache -and $Ouvrir) {
        $adresse = $script:RalAdresseRecherche -f [Uri]::EscapeDataString($requetes[0])
        $script:UI.TxtJeuxRalEtat.Text = 'Tâche « ' + $script:Tache.Nom + ' » en cours : la recherche de « ' + $requetes[0] + ' » s''ouvre directement sur le site.'
        Open-JeuxLien $adresse
        return
    }
    $script:UI.TxtJeuxRalEtat.Text = 'Recherche de « ' + $Texte + ' » sur rogallylife.com...'
    # Recherche en attente : la dernière demande remplace la précédente (une seule recherche mise en file)
    $dejaEnFile = ($null -ne $script:RalEntreeEnAttente)
    $script:RalEntreeEnAttente = $entree
    if ($script:Tache) {
        $script:UI.TxtJeuxRalEtat.Text = 'Recherche de « ' + $Texte + ' » en attente de la fin de la tâche « ' + $script:Tache.Nom + ' ».'
        if (-not $dejaEnFile) { Add-TacheEnAttente { Start-RalRechercheEnAttente } }
    } elseif (-not $dejaEnFile) { Start-RalRechercheEnAttente }
}

function Start-RalRechercheEnAttente {
    $entree = $script:RalEntreeEnAttente
    $script:RalEntreeEnAttente = $null
    if (-not $entree) { return }
    $ok = Start-Tache -Nom 'Recherche sur ROG Ally Life' -Entree $entree -Code '$Sync.Resultat = Find-RalPages -Requetes $Entree.Requetes -NomsJeu $Entree.Noms; $Sync.Resultat.Entree = $Entree' -ALaFin { Show-RalResultats -Resultat $Sync.Resultat }
    if (-not $ok) { $script:UI.TxtJeuxRalEtat.Text = 'Recherche non lancée : une autre tâche est en cours.' }
}

function Show-RalResultats {
    param($Resultat)
    if (-not $Resultat) { $script:UI.TxtJeuxRalEtat.Text = 'Recherche interrompue.'; return }
    $entree = $Resultat.Entree
    $texte = [string]$entree.Texte
    $adresseSite = $script:RalAdresseRecherche -f [Uri]::EscapeDataString($texte)
    # Jeu changé pendant la recherche : résultats affichés pour information, rien n'est ouvert
    $perime = ([string]$entree.Cle -ne [string]$script:RalJeuAffiche)
    $prefixe = ''
    if ($perime) { $prefixe = 'Résultats pour « ' + $texte + ' » (recherche lancée avant le changement de jeu). ' }
    if (-not $Resultat.Ok) {
        Write-Journal ('ROG Ally Life : recherche impossible (' + $Resultat.Erreur + ').')
        if ($perime) { $script:UI.TxtJeuxRalEtat.Text = $prefixe + 'Le site n''a pas répondu à la recherche automatique.'; return }
        $script:UI.TxtJeuxRalEtat.Text = 'Le site n''a pas répondu à la recherche automatique (' + $Resultat.Erreur + '). La recherche du site s''ouvre dans le navigateur.'
        Open-JeuxLien $adresseSite
        return
    }
    $script:RalPages = @($Resultat.Pages)
    $items = New-Object System.Collections.Generic.List[object]
    $i = 0
    foreach ($p in $script:RalPages) {
        $item = New-Object OptimiseurPC.Item
        $item.Id = [string]$i
        $item.Nom = $p.Titre
        $item.Source = $p.Appareil
        if ($p.Date) { $item.Info = $p.Date.ToString('dd/MM/yyyy') } else { $item.Info = '' }
        $item.Chemin = $p.Lien
        $items.Add($item)
        $i++
    }
    $script:UI.GrilleJeuxRal.ItemsSource = @($items.ToArray())
    $meilleure = @($script:RalPages | Where-Object { $_.Correspond -and $_.Reglages }) | Select-Object -First 1
    if ($meilleure) {
        for ($k = 0; $k -lt $script:RalPages.Count; $k++) { if ($script:RalPages[$k].Lien -eq $meilleure.Lien) { $script:UI.GrilleJeuxRal.SelectedIndex = $k; break } }
        $script:UI.TxtJeuxRalEtat.Text = $prefixe + ('{0} page(s) trouvée(s). Page retenue : {1}{2}.' -f $script:RalPages.Count, $meilleure.Titre, $(if ($meilleure.Rang -ne 1) { ' (aucune page propre à la Xbox Ally X : réglages d''un modèle voisin, à adapter)' } else { '' }))
        if ($entree.Ouvrir -and (-not $perime)) { Open-JeuxLien $meilleure.Lien }
    } elseif ($script:RalPages.Count -gt 0) {
        $script:UI.TxtJeuxRalEtat.Text = $prefixe + ('{0} page(s) trouvée(s), aucune n''est la page de réglages de « {1} » lui-même (suite, autre jeu de la série ou autre sujet). Choisissez une page dans la liste ou utilisez « Rechercher sur le site ».' -f $script:RalPages.Count, $texte)
    } else {
        $script:UI.TxtJeuxRalEtat.Text = $prefixe + 'Aucune page trouvée pour « ' + $texte + ' ». Le jeu n''est peut-être pas encore couvert : essayez un nom plus court ou « Liste des jeux Xbox Ally X ».'
        if ($entree.Ouvrir -and (-not $perime)) { Open-JeuxLien $adresseSite }
    }
    if ($Resultat.Erreur) { Write-Journal ('ROG Ally Life : requête suivante impossible (' + $Resultat.Erreur + '), pages déjà trouvées conservées.') }
    Write-Journal ('ROG Ally Life : « {0} » : {1} page(s), recherche « {2} ».' -f $texte, $script:RalPages.Count, $Resultat.Requete)
}

function Open-RalPageSelectionnee {
    $item = $script:UI.GrilleJeuxRal.SelectedItem
    if ($item -and $item.Chemin) { Open-JeuxLien $item.Chemin }
}

# Bouton de la barre de l'onglet : recherche du jeu sélectionné et ouverture directe de sa page
function Invoke-RalJeuSelectionne {
    $jeu = Get-JeuSelectionne
    $script:UI.TabJeuxDetail.SelectedItem = $script:UI.OngletJeuxRal
    if (-not $jeu) { Show-Message 'Sélectionnez d''abord un jeu dans la liste (ou saisissez son nom dans l''onglet « ROG Ally Life »).'; return }
    $script:UI.TxtJeuxRalRecherche.Text = (@(Get-RalRequetes -Nom $jeu.Nom) | Select-Object -First 1)
    Start-RalRecherche -Texte $jeu.Nom -Ouvrir $true
}
# ===== module console : ui =====
# =============================================================================
# Module console : onglet Bilan (fonctions du fil de l'interface)
# =============================================================================

# ---------- Mode Xbox : état pour la base (« Préparer une session de jeu ») et pour l'onglet ----------
# Renvoie @{ Actif; Configure; BureauCharge; Detail }. Rapide (aucune requête CIM), ne lève jamais d'exception.
# Actif : fonction documentée IsGamingFullScreenExperienceActive ($null si absente).
# Configure : valeur GamingHomeApp du registre (source communautaire, à valider).
# BureauCharge : toujours $null, faute d'indicateur fiable ; la présence d'explorer.exe n'est citée dans Detail
# qu'à titre d'indice « à valider ».
function Get-XbmEtat {
    $resultat = @{ Actif = $null; Configure = $null; BureauCharge = $null; Detail = '' }
    try {
        $brut = Get-XbmEtatBrut
        $resultat.Actif = $brut.Actif
        $resultat.Configure = $brut.Configure
        $resultat.Detail = Get-XbmTexteEtat -Brut $brut
    } catch {
        $resultat.Detail = 'État du mode Xbox non lu : ' + $_.Exception.Message
    }
    return $resultat
}

function Get-XbmTexteEtat {
    param([hashtable]$Brut)
    $lignes = @()
    if ($Brut.Actif -eq $true) { $lignes += 'Actif en ce moment : oui (fonction Windows documentée ; lecture à valider sur la console).' }
    elseif ($Brut.Actif -eq $false) { $lignes += 'Actif en ce moment : non (bureau Windows).' }
    else { $lignes += 'Actif en ce moment : inconnu (fonction Windows absente : Windows antérieur à 24H2 ou appareil sans mode Xbox).' }
    $configure = 'non lu (valeur absente)'
    if ($Brut.Configure -eq $true) {
        $application = [string]$Brut.AppAccueil
        if ($application -match '(?i)Microsoft\.GamingApp') { $application = 'application Xbox' }
        $configure = ('oui (application d’’accueil : {0})' -f $application)
    } elseif ($Brut.Configure -eq $false) { $configure = 'non' }
    $ligne = ('Configuré : {0}. Lu dans le registre (GamingConfiguration, valeur GamingHomeApp) : emplacement relevé par une source communautaire, à valider.' -f $configure)
    if ($script:AutreCompte) { $ligne += (' Attention : valeur du compte administrateur {0}, pas du compte ouvert sur la console.' -f $script:CompteAdmin) }
    $lignes += $ligne
    $indice = 'non lu'
    if ($Brut.Explorateur -eq $true) { $indice = 'oui' } elseif ($Brut.Explorateur -eq $false) { $indice = 'non' }
    $lignes += ('Bureau chargé depuis le démarrage : aucun indicateur fiable. Indice à valider : explorer.exe en cours d’’exécution : {0}.' -f $indice)
    $lignes += ('Diagnostic technique : {0}.' -f $Brut.Diagnostic)
    return ($lignes -join "`n")
}

function Update-XbmAffichage {
    $etat = Get-XbmEtat
    $script:UI.TxtXbmEtat.Text = $etat.Detail
    $couleur = $script:BilCouleurs['Information']
    if ($etat.Actif -eq $true) { $couleur = $script:BilCouleurs['Bon'] }
    elseif (($etat.Actif -eq $false) -and ($etat.Configure -eq $true)) { $couleur = $script:BilCouleurs['À voir'] }
    $script:UI.TxtXbmEtat.Foreground = Get-BilPinceau $couleur
}

# Cible et arguments du lanceur (bibliothèque Xbox ou Armoury Crate SE), construits à partir du chemin du script
function Initialize-XbmLancement {
    $script:UI.TxtXbmCible.Text = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $chemin = [string]$script:XbmCheminScript
    if ($chemin) {
        $script:UI.TxtXbmArguments.Text = ('-NoProfile -ExecutionPolicy Bypass -STA -File "{0}"' -f $chemin)
        $script:UI.TxtXbmChemin.Visibility = [System.Windows.Visibility]::Collapsed
        $script:UI.BtnXbmCopierArguments.IsEnabled = $true
    } else {
        $script:UI.TxtXbmArguments.Text = ''
        $script:UI.TxtXbmChemin.Text = 'Chemin du script introuvable (Optimiseur lancé autrement que depuis son fichier) : arguments indisponibles.'
        $script:UI.TxtXbmChemin.Visibility = [System.Windows.Visibility]::Visible
        $script:UI.BtnXbmCopierArguments.IsEnabled = $false
    }
}

function Invoke-XbmRedemarrage {
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Patientez jusqu’’à la fin avant de redémarrer.' -f $script:Tache.Nom) -Avertissement; return }
    $texte = "Redémarrer la console maintenant ?`n`nEnregistrez d’abord votre travail et quittez vos jeux : les programmes ouverts seront fermés. Si l’entrée en mode Xbox au démarrage est activée (Paramètres > Jeux > Mode Xbox), la console revient au mode Xbox avec ses optimisations."
    if (-not (Confirm-Action $texte)) { return }
    Write-Journal 'Redémarrage demandé depuis l’’onglet Bilan (mode Xbox).'
    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\shutdown.exe') -ArgumentList '/r /t 5'
}

# ---------- Affichage des lignes de contrôle ----------
function Get-BilPinceau {
    param([string]$Couleur)
    if (-not $script:BilPinceaux) { $script:BilPinceaux = @{} }
    if (-not $script:BilPinceaux.ContainsKey($Couleur)) {
        $pinceau = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($Couleur)
        $pinceau.Freeze()
        $script:BilPinceaux[$Couleur] = $pinceau
    }
    return $script:BilPinceaux[$Couleur]
}

function Get-BilCouleurEtat {
    param([string]$Etat)
    if ($Etat -and $script:BilCouleurs.ContainsKey($Etat)) { return $script:BilCouleurs[$Etat] }
    return $script:BilCouleurs['Information']
}

# Une ligne : état coloré, nom et détail, bouton d'action facultatif.
# -Systeme : onglet Système (action propre à cet onglet si elle existe ; pas de renvoi vers l'onglet lui-même).
function Add-BilLigne {
    param($Panneau, [hashtable]$Ligne, [switch]$Systeme)
    $action = [string]$Ligne.Action
    $libelle = [string]$Ligne.ActionLibelle
    if ($Systeme) {
        if ($Ligne.ActionSysteme) { $action = [string]$Ligne.ActionSysteme; $libelle = [string]$Ligne.ActionSystemeLibelle }
        elseif ($action -eq 'OngletSys') { $action = '' }
    }
    $bord = New-Object System.Windows.Controls.Border
    $bord.BorderBrush = Get-BilPinceau '#E5E7EB'
    $bord.BorderThickness = New-Object System.Windows.Thickness -ArgumentList 0, 0, 0, 1
    $bord.Padding = New-Object System.Windows.Thickness -ArgumentList 0, 8, 0, 8
    $grille = New-Object System.Windows.Controls.Grid
    $colonne0 = New-Object System.Windows.Controls.ColumnDefinition
    $colonne0.Width = New-Object System.Windows.GridLength -ArgumentList 110
    $colonne1 = New-Object System.Windows.Controls.ColumnDefinition
    $colonne1.Width = New-Object System.Windows.GridLength -ArgumentList 1, ([System.Windows.GridUnitType]::Star)
    $colonne2 = New-Object System.Windows.Controls.ColumnDefinition
    $colonne2.Width = [System.Windows.GridLength]::Auto
    $grille.ColumnDefinitions.Add($colonne0)
    $grille.ColumnDefinitions.Add($colonne1)
    $grille.ColumnDefinitions.Add($colonne2)

    $texteEtat = New-Object System.Windows.Controls.TextBlock
    $texteEtat.Text = [string]$Ligne.Etat
    $texteEtat.Foreground = Get-BilPinceau (Get-BilCouleurEtat ([string]$Ligne.Etat))
    $texteEtat.FontWeight = [System.Windows.FontWeights]::SemiBold
    $texteEtat.TextWrapping = [System.Windows.TextWrapping]::Wrap
    $texteEtat.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 0, 10, 0
    [System.Windows.Controls.Grid]::SetColumn($texteEtat, 0)
    [void]$grille.Children.Add($texteEtat)

    $textes = New-Object System.Windows.Controls.StackPanel
    $texteNom = New-Object System.Windows.Controls.TextBlock
    $texteNom.Text = [string]$Ligne.Nom
    $texteNom.FontWeight = [System.Windows.FontWeights]::SemiBold
    $texteNom.TextWrapping = [System.Windows.TextWrapping]::Wrap
    [void]$textes.Children.Add($texteNom)
    if ($Ligne.Detail) {
        $texteDetail = New-Object System.Windows.Controls.TextBlock
        $texteDetail.Text = [string]$Ligne.Detail
        $texteDetail.TextWrapping = [System.Windows.TextWrapping]::Wrap
        $texteDetail.Foreground = Get-BilPinceau '#374151'
        $texteDetail.Margin = New-Object System.Windows.Thickness -ArgumentList 0, 2, 0, 0
        [void]$textes.Children.Add($texteDetail)
    }
    [System.Windows.Controls.Grid]::SetColumn($textes, 1)
    [void]$grille.Children.Add($textes)

    if ($action) {
        $bouton = New-Object System.Windows.Controls.Button
        if ($libelle) { $bouton.Content = $libelle } else { $bouton.Content = 'Ouvrir' }
        $bouton.Tag = $action
        $bouton.Margin = New-Object System.Windows.Thickness -ArgumentList 10, 0, 0, 0
        $bouton.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        # L'action passe par une variable de script : le bloc ne dépend d'aucune variable locale de cette fonction
        $bouton.Add_Click({
            param($expediteur, $e)
            $script:BilActionDemandee = [string]$expediteur.Tag
            Invoke-Securise { Invoke-BilAction -Action $script:BilActionDemandee }
        })
        [System.Windows.Controls.Grid]::SetColumn($bouton, 2)
        [void]$grille.Children.Add($bouton)
    }
    $bord.Child = $grille
    [void]$Panneau.Children.Add($bord)
}

function Show-BilLignes {
    param($Panneau, [object[]]$Lignes, [switch]$Systeme)
    if (-not $Panneau) { return }
    $Panneau.Children.Clear()
    $choisies = @($Lignes | Where-Object { $null -ne $_ } | Sort-Object -Property { [int]$_.Ordre })
    if ($choisies.Count -eq 0) {
        $vide = New-Object System.Windows.Controls.TextBlock
        $vide.Text = 'Aucune donnée : lancez « Actualiser ».'
        $vide.Foreground = Get-BilPinceau $script:BilCouleurs['Information']
        [void]$Panneau.Children.Add($vide)
        return
    }
    foreach ($l in $choisies) {
        try { Add-BilLigne -Panneau $Panneau -Ligne $l -Systeme:$Systeme }
        catch { Write-Journal ('Bilan : ligne « {0} » non affichée ({1}).' -f $l.Nom, $_.Exception.Message) }
    }
}

function Get-BilLignesGroupe {
    param([object[]]$Lignes, [string]$Groupe)
    return @($Lignes | Where-Object { $_ -and (@($_.Groupes) -contains $Groupe) })
}

function Get-BilLigneParId {
    param([string]$Id)
    if (-not $script:BilResultat) { return $null }
    foreach ($l in @($script:BilResultat.Lignes)) { if ($l -and ([string]$l.Id -eq $Id)) { return $l } }
    return $null
}

# ---------- Navigation et actions des boutons de ligne ----------
function Select-BilSousOnglet {
    param([string]$Nom)
    $onglet = $script:UI[$Nom]
    if ($onglet) { $script:UI.OngletsBil.SelectedItem = $onglet }
}

function Select-BilOngletPrincipal {
    param([string]$Nom)
    $onglet = $script:UI[$Nom]
    if ($onglet) { $script:UI.Onglets.SelectedItem = $onglet }
    else { Show-Message 'Cet onglet n’’est pas disponible dans cette version de l’’Optimiseur.' }
}

function Invoke-BilAction {
    param([string]$Action)
    switch ($Action) {
        'OngletXbm'         { Select-BilSousOnglet 'OngletXbm'; return }
        'OngletBatVei'      { Select-BilSousOnglet 'OngletBatVei'; return }
        'OngletSys'         { Select-BilSousOnglet 'OngletSys'; return }
        'OngletEcr'         { Select-BilSousOnglet 'OngletEcr'; return }
        'OngletJeux'        { Select-BilOngletPrincipal 'OngletJeux'; return }
        'OngletConsole'     { Select-BilOngletPrincipal 'OngletConsole'; return }
        'Redemarrer'        { Invoke-XbmRedemarrage; return }
        'SysFichierEchange' { Invoke-SysRetourUsine -Quoi 'FichierEchange'; return }
        'SysCompression'    { Invoke-SysRetourUsine -Quoi 'Compression'; return }
        'SysSysMain'        { Invoke-SysRetourUsine -Quoi 'SysMain'; return }
    }
    $adresse = $null
    if ($Action -and $script:BilAdresses.ContainsKey($Action)) { $adresse = $script:BilAdresses[$Action] }
    if ($adresse) {
        # Liens https ouverts par l'Explorateur : le navigateur démarre avec les droits normaux, pas en administrateur
        if ($adresse -match '^(?i)https?://') { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $adresse) }
        else { Start-Process $adresse }
        Write-Journal ('Ouverture : ' + $adresse)
    } else {
        Write-Journal ('Bilan : action inconnue (' + $Action + ').')
    }
}

# ---------- Bilan : lancement de la tâche de fond et affichage ----------
function Initialize-BilModule {
    if ($script:XbmErreurCSharp) { Write-Journal ('Bilan : lecture du mode Xbox indisponible (compilation C# impossible : {0}). Son état sera affiché « inconnu ».' -f $script:XbmErreurCSharp) }
    if ($script:VeiErreurCSharp) { Write-Journal ('Bilan : lecture directe de l’’alimentation indisponible (compilation C# impossible : {0}) ; repli sur les classes CIM.' -f $script:VeiErreurCSharp) }
}

# Premier affichage de l'onglet : rien de long ici (les lectures se font dans la tâche de fond)
function Initialize-BilOnglet {
    Initialize-XbmLancement
    Update-XbmAffichage
    Update-SysCompte
    Update-SysSauvegarde
    $script:UI.TxtBilResume.Text = 'Analyse en cours : les contrôles s’’affichent dans quelques secondes.'
    $script:UI.TxtVeiEtat.Text = 'Lecture en cours...'
    $script:UI.TxtBatEtat.Text = 'Lecture en cours...'
    Request-BilAnalyse
}

# Met le bilan en file d'attente : il démarre dès qu'aucune autre tâche n'est en cours
function Request-BilAnalyse {
    if ($script:BilAnalyseEnAttente) { return }
    $script:BilAnalyseEnAttente = $true
    Add-TacheEnAttente { $script:BilAnalyseEnAttente = $false; Start-BilAnalyse }
    if ($script:Tache) { Set-Statut ('Bilan : actualisation à la fin de la tâche en cours ({0}).' -f $script:Tache.Nom) }
}

function Start-BilAnalyse {
    $entree = @{ ModeConsole = [bool]$script:ModeConsole; EstConsole = [bool]$script:Appareil.EstConsole
                 AutreCompte = [bool]$script:AutreCompte; CompteAdmin = [string]$script:CompteAdmin }
    $script:UI.TxtBilResume.Text = 'Analyse en cours...'
    $script:UI.TxtBilResume.Foreground = Get-BilPinceau $script:BilCouleurs['Information']
    [void](Start-Tache -Nom 'Bilan de la console' -Entree $entree -Code '$d = Get-BilDonnees; $Sync.Resultat = @{ Donnees = $d; Lignes = @(Get-BilControles -Donnees $d -Contexte $Entree) }' -ALaFin { Show-BilResultat -Resultat $Sync.Resultat })
}

function Show-BilResultat {
    param($Resultat)
    if ((-not $Resultat) -or (-not ($Resultat -is [System.Collections.IDictionary]))) {
        $script:UI.TxtBilResume.Text = 'Bilan indisponible : la tâche n’’a rien renvoyé (voir le journal).'
        return
    }
    $script:BilResultat = $Resultat
    $etapes = @(
        @{ Nom = 'avant de jouer'; Action = { Update-BilAvant } },
        @{ Nom = 'mode Xbox'; Action = { Update-XbmAffichage } },
        @{ Nom = 'batterie'; Action = { Update-BatAffichage } },
        @{ Nom = 'veille'; Action = { Update-VeiAffichage -Etat $script:BilResultat.Donnees.Veille } },
        @{ Nom = 'système'; Action = { Update-SysAffichage } },
        @{ Nom = 'écran'; Action = { Update-EcrAffichage } }
    )
    foreach ($etape in $etapes) {
        try { & $etape.Action } catch { Write-Journal ('Bilan : affichage « {0} » impossible ({1}).' -f $etape.Nom, $_.Exception.Message) }
    }
    if ($script:BilResumeTexte) { Write-Journal $script:BilResumeTexte }
}

function Update-BilAvant {
    $lignes = @()
    if ($script:BilResultat -and $script:BilResultat.Lignes) { $lignes = @($script:BilResultat.Lignes) }
    # Mises à jour Steam : lues dans le résultat de la détection du module Jeux (fil de l'interface)
    try { $lignes += Get-BilControleSteam -Jeux @($script:JeuxDetectes) } catch { Write-Journal ('Bilan : contrôle Steam impossible (' + $_.Exception.Message + ').') }
    $avant = Get-BilLignesGroupe -Lignes $lignes -Groupe 'Avant'
    Show-BilLignes -Panneau $script:UI.PanBilControles -Lignes $avant
    $compte = @{ 'À corriger' = 0; 'À voir' = 0; 'Bon' = 0; 'Information' = 0 }
    foreach ($l in $avant) { $cle = [string]$l.Etat; if ($compte.ContainsKey($cle)) { $compte[$cle] = $compte[$cle] + 1 } }
    $date = Get-Date
    if ($script:BilResultat -and $script:BilResultat.Donnees -and $script:BilResultat.Donnees.Date) { $date = [datetime]$script:BilResultat.Donnees.Date }
    $texte = ('Bilan du {0:dd/MM/yyyy} à {0:HH:mm} : {1} à corriger, {2} à voir, {3} bon(s), {4} pour information.' -f $date, $compte['À corriger'], $compte['À voir'], $compte['Bon'], $compte['Information'])
    $couleur = $script:BilCouleurs['Bon']
    if ($compte['À corriger'] -gt 0) { $couleur = $script:BilCouleurs['À corriger'] } elseif ($compte['À voir'] -gt 0) { $couleur = $script:BilCouleurs['À voir'] }
    $script:UI.TxtBilResume.Text = $texte
    $script:UI.TxtBilResume.Foreground = Get-BilPinceau $couleur
    $script:BilResumeTexte = $texte
}

# ---------- Batterie et veille ----------
function Update-BatAffichage {
    $b = $null
    if ($script:BilResultat -and $script:BilResultat.Donnees) { $b = $script:BilResultat.Donnees.Batterie }
    if (-not $b) { $script:UI.TxtBatEtat.Text = 'État non lu.'; return }
    if ($b.Presente -eq $false) { $script:UI.TxtBatEtat.Text = 'Aucune batterie détectée sur cet appareil.'; return }
    $lignes = @()
    $niveau = 'non lu'
    if ($null -ne $b.Pourcentage) { $niveau = ('{0} %' -f [int]$b.Pourcentage) }
    $secteur = 'non lu'
    if ($b.Secteur -eq $true) { $secteur = 'oui' } elseif ($b.Secteur -eq $false) { $secteur = 'non' }
    $flux = 'ni en charge ni en décharge'
    if ($b.Decharge -eq $true) {
        $flux = 'en décharge'
        if ($b.DechargeW) { $flux = ('en décharge ({0:N1} W)' -f $b.DechargeW) }
    } elseif ($b.EnCharge -eq $true) {
        $flux = 'en charge'
        if ($b.ChargeW) { $flux = ('en charge ({0:N1} W)' -f $b.ChargeW) }
    } elseif ($null -eq $b.Secteur) { $flux = 'état de charge non lu' }
    $lignes += ('Niveau : {0} ; sur secteur : {1} ; {2}.' -f $niveau, $secteur, $flux)
    if ($b.PleineWh -and $b.OrigineWh) {
        $lignes += ('Capacité actuelle : {0:N1} Wh sur {1:N1} Wh d’’origine ({2:N0} %).' -f $b.PleineWh, $b.OrigineWh, (100 * $b.PleineWh / $b.OrigineWh))
    } elseif ($b.PleineWh) {
        $lignes += ('Capacité actuelle : {0:N1} Wh (capacité d’’origine non lue).' -f $b.PleineWh)
    }
    $limite = Get-BilLigneParId 'LimiteCharge'
    if ($limite) { $lignes += ('Limite de charge à 80 % : ' + $limite.Detail) }
    $alim = Get-BilLigneParId 'Alimentation'
    if ($alim -and ($alim.Etat -eq 'À corriger')) { $lignes += $alim.Detail }
    $lignes += 'Sources : API Windows (état du secteur) et classes root\wmi BatteryStatus, BatteryFullChargedCapacity, BatteryStaticData (à valider sur la console). Relevé instantané.'
    $script:UI.TxtBatEtat.Text = ($lignes -join "`n")
}

function Update-VeiAffichage {
    param($Etat)
    if (-not $Etat) { try { $Etat = Get-VeiEtat } catch { } }
    if (-not $Etat) { $script:UI.TxtVeiEtat.Text = 'État non lu.'; return }
    $veille = 'non lue'
    if ($Etat.Hibernation -eq $true) { $veille = 'disponible' } elseif ($Etat.Hibernation -eq $false) { $veille = 'désactivée sur cet appareil' }
    $fichier = 'non lu'
    if ($Etat.FichierOctets) { $fichier = Format-Taille $Etat.FichierOctets } elseif ($Etat.FichierPresent -eq $false) { $fichier = 'absent' }
    $lignes = @(('Veille prolongée : {0} ; fichier hiberfil.sys : {1}.' -f $veille, $fichier))
    if ($null -ne $Etat.VeilleModerne) {
        $moderne = 'non'
        if ($Etat.VeilleModerne) { $moderne = 'oui' }
        $lignes += ('Veille moderne (S0, faible consommation) : {0}.' -f $moderne)
    }
    $lignes += ('Bouton d’’alimentation : sur secteur, {0} ; sur batterie, {1}.' -f (Get-VeiLibelleAction $Etat.BoutonSecteur), (Get-VeiLibelleAction $Etat.BoutonBatterie))
    $lignes += ('Lecture : {0}.' -f $Etat.Source)
    $script:UI.TxtVeiEtat.Text = ($lignes -join "`n")
    $sauvegarde = Test-Path -LiteralPath $script:VeiFichierSauvegarde
    $script:UI.BtnVeiRestaurer.IsEnabled = $sauvegarde
    $script:UI.BtnVeiAppliquer.IsEnabled = ($Etat.Hibernation -ne $false)
    $note = "Réversible : les valeurs d’origine du bouton sont sauvegardées dans C:\ProgramData\OptimiseurPC avant toute modification. L’Optimiseur n’active ni ne désactive jamais la veille prolongée elle-même."
    if ($Etat.Hibernation -eq $false) {
        $note = "La veille prolongée est désactivée sur cet appareil : l’option est inactive. L’Optimiseur ne la réactive pas ; un administrateur peut le faire avec la commande powercfg /hibernate on."
    } elseif ($sauvegarde) {
        $note = "Valeurs d’origine sauvegardées : « Rétablir le réglage d’origine » ou « Tout rétablir » les remet en place."
    }
    $script:UI.TxtVeiSauvegarde.Text = $note
}

function Invoke-VeiAppliquer {
    $etat = Get-VeiEtat
    if ($etat.Hibernation -eq $false) { Show-Message "La veille prolongée est désactivée sur cet appareil : le bouton d’alimentation ne peut pas y être réglé. Rien n’est modifié." -Avertissement; return }
    $secteur = [bool]$script:UI.ChkVeiSecteur.IsChecked
    $cible = 'sur batterie'
    if ($secteur) { $cible = 'sur batterie et sur secteur' }
    $texte = ("Régler l’appui sur le bouton d’alimentation sur « veille prolongée » ({0}) ?`n`nRéglage actuel : sur secteur, {1} ; sur batterie, {2}.`n`nUne fois en veille prolongée, la console ne consomme rien ; la reprise est plus lente qu’après une veille simple. Les valeurs d’origine sont sauvegardées et peuvent être rétablies (« Rétablir le réglage d’origine » ou « Tout rétablir »)." -f $cible, (Get-VeiLibelleAction $etat.BoutonSecteur), (Get-VeiLibelleAction $etat.BoutonBatterie))
    if (-not (Confirm-Action $texte)) { return }
    $ok = Set-VeiBoutonAlimentation -Batterie $true -Secteur $secteur -Fichier $script:VeiFichierSauvegarde
    Receive-FileMessages
    Update-VeiAffichage
    if (Get-SysResultatBool $ok) { Show-Message ("Bouton d’alimentation réglé sur la veille prolongée ({0}). Retour en arrière : « Rétablir le réglage d’origine »." -f $cible) }
    else { Show-Message 'Réglage non appliqué ou incomplet : le détail figure dans le journal.' -Avertissement }
}

function Invoke-VeiRestaurer {
    if (-not (Test-Path -LiteralPath $script:VeiFichierSauvegarde)) { Show-Message 'Aucune sauvegarde du bouton d’’alimentation : rien à rétablir.'; return }
    if (-not (Confirm-Action "Rétablir le réglage d’origine du bouton d’alimentation, sur secteur et sur batterie ?")) { return }
    $ok = Restore-VeiBoutonAlimentation -Fichier $script:VeiFichierSauvegarde
    Receive-FileMessages
    Update-VeiAffichage
    if (Get-SysResultatBool $ok) { Show-Message "Réglage d’origine du bouton d’alimentation rétabli." }
    else { Show-Message 'Rétablissement incomplet : le détail figure dans le journal ; la sauvegarde est conservée.' -Avertissement }
}

# ---------- Système ----------
function Update-SysAffichage {
    $lignes = @()
    if ($script:BilResultat -and $script:BilResultat.Lignes) { $lignes = @($script:BilResultat.Lignes) }
    Show-BilLignes -Panneau $script:UI.PanSysMemoire -Lignes (Get-BilLignesGroupe -Lignes $lignes -Groupe 'SysMemoire') -Systeme
    Show-BilLignes -Panneau $script:UI.PanSysReglages -Lignes (Get-BilLignesGroupe -Lignes $lignes -Groupe 'SysReglages') -Systeme
    Show-BilLignes -Panneau $script:UI.PanSysVersions -Lignes (Get-BilLignesGroupe -Lignes $lignes -Groupe 'SysVersions') -Systeme
    Update-SysSauvegarde
    Update-SysCompte
}

function Update-SysSauvegarde {
    $existe = Test-Path -LiteralPath $script:SysFichierSauvegarde
    $script:UI.BtnSysRestaurer.IsEnabled = $existe
    if ($existe) {
        $script:UI.TxtSysSauvegarde.Text = "Des réglages mémoire ont été remis au réglage d’usine par l’Optimiseur ; leur état d’avant est sauvegardé dans C:\ProgramData\OptimiseurPC. « Revenir à l’état d’avant » ou « Tout rétablir » le remet en place (redémarrage nécessaire)."
        $script:UI.TxtSysSauvegarde.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $script:UI.TxtSysSauvegarde.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

function Update-SysCompte {
    if ($script:AutreCompte) {
        $script:UI.TxtSysCompte.Text = ('Les valeurs lues dans HKEY_CURRENT_USER (Mode Jeu, jeux en fenêtre, fréquence variable, mode Xbox configuré) sont celles du compte administrateur {0}, pas celles du compte ouvert sur la console.' -f $script:CompteAdmin)
        $script:UI.TxtSysCompte.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $script:UI.TxtSysCompte.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

# Retour au réglage d'usine (seulement proposé quand un réglage anormal est détecté) : confirmation, tâche, journal
function Invoke-SysRetourUsine {
    param([string]$Quoi)
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Patientez jusqu’’à la fin.' -f $script:Tache.Nom) -Avertissement; return }
    $entree = @{ Fichier = $script:SysFichierSauvegarde }
    switch ($Quoi) {
        'FichierEchange' {
            if (-not (Confirm-Action "Rétablir la gestion automatique du fichier d’échange (réglage d’usine de Windows) ?`n`nWindows choisira lui-même sa taille ; l’effet est complet au prochain redémarrage. La configuration actuelle est sauvegardée et peut être remise avec « Revenir à l’état d’avant »." )) { return }
            [void](Start-Tache -Nom 'Fichier d’’échange : réglage d’’usine' -Entree $entree -Code '$Sync.Resultat = Reset-SysFichierEchange -Fichier $Entree.Fichier' -ALaFin { Show-SysRetour -Resultat $Sync.Resultat -Libelle 'gestion automatique du fichier d’’échange' })
        }
        'Compression' {
            if (-not (Confirm-Action "Réactiver la compression mémoire (réglage par défaut de Windows) ?`n`nL’effet est complet après redémarrage. L’état actuel est sauvegardé et peut être remis avec « Revenir à l’état d’avant »." )) { return }
            [void](Start-Tache -Nom 'Compression mémoire : réglage par défaut' -Entree $entree -Code '$Sync.Resultat = Reset-SysCompression -Fichier $Entree.Fichier' -ALaFin { Show-SysRetour -Resultat $Sync.Resultat -Libelle 'compression mémoire réactivée' })
        }
        'SysMain' {
            if (-not (Confirm-Action "Remettre le service SysMain en démarrage automatique et le démarrer (réglage par défaut de Windows) ?`n`nLa configuration actuelle est sauvegardée et peut être remise avec « Revenir à l’état d’avant »." )) { return }
            [void](Start-Tache -Nom 'Service SysMain : réglage par défaut' -Entree $entree -Code '$Sync.Resultat = Reset-SysMain -Fichier $Entree.Fichier' -ALaFin { Show-SysRetour -Resultat $Sync.Resultat -Libelle 'service SysMain en démarrage automatique' })
        }
    }
}

# Résultat d'une tâche : dernière valeur booléenne renvoyée (protection contre une sortie parasite)
function Get-SysResultatBool {
    param($Resultat)
    foreach ($r in @(@($Resultat) | Select-Object -Last 1)) { if ($r -is [bool]) { return $r } }
    return $false
}

function Show-SysRetour {
    param($Resultat, [string]$Libelle)
    if (Get-SysResultatBool $Resultat) {
        Show-Message ("Réglage d’usine rétabli : {0}.`n`nRedémarrez la console pour un effet complet. L’état d’avant est sauvegardé : « Revenir à l’état d’avant » ou « Tout rétablir » le remet en place." -f $Libelle)
    } else {
        Show-Message ("Réglage d’usine non rétabli ou incomplet : {0}. Le détail figure dans le journal." -f $Libelle) -Avertissement
    }
    Update-SysSauvegarde
    Request-BilAnalyse
}

function Invoke-SysRestaurer {
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Patientez jusqu’’à la fin.' -f $script:Tache.Nom) -Avertissement; return }
    if (-not (Test-Path -LiteralPath $script:SysFichierSauvegarde)) { Show-Message 'Aucune sauvegarde des réglages mémoire : rien à rétablir.'; Update-SysSauvegarde; return }
    $texte = "Remettre les réglages mémoire dans leur état d’avant l’Optimiseur ?`n`nSi le fichier d’échange était réglé à la main, la compression mémoire désactivée ou SysMain désactivé, ils le redeviendront : ces états sont déconseillés. Redémarrage nécessaire."
    if (-not (Confirm-Action $texte)) { return }
    [void](Start-Tache -Nom 'Réglages mémoire : état d’’avant' -Entree @{ Fichier = $script:SysFichierSauvegarde } -Code '$Sync.Resultat = Restore-SysMemoire -Fichier $Entree.Fichier' -ALaFin {
        if (Get-SysResultatBool $Sync.Resultat) { Show-Message 'Réglages mémoire remis dans leur état d’’avant. Redémarrez la console pour un effet complet.' }
        else { Show-Message 'Rétablissement incomplet : le détail figure dans le journal ; la sauvegarde restante est conservée.' -Avertissement }
        Update-SysSauvegarde
        Request-BilAnalyse
    })
}

# Réparation de Gaming Services (option avancée) : double confirmation, point de restauration, procédure Microsoft
function Invoke-SysReparationGaming {
    if ($script:Tache) { Show-Message ('Une tâche est en cours : {0}. Patientez jusqu’’à la fin.' -f $script:Tache.Nom) -Avertissement; return }
    $xbox = Get-XbmEtat
    if ($xbox.Actif -eq $true) {
        Show-Message "Le mode Xbox est actif : son application d’accueil dépend de Gaming Services. Passez d’abord par le bureau Windows, fermez vos jeux, puis relancez la réparation." -Avertissement
        return
    }
    $texte = "Réparer Gaming Services selon la procédure officielle de Microsoft (KB5004327) ?`n`nÉtapes :`n1. création d’un point de restauration (sans lui, rien n’est fait) ;`n2. désinstallation de Gaming Services pour tous les comptes ;`n3. suppression des clés de service GamingServices et GamingServicesNet ;`n4. ensuite, vous redémarrez la console et réinstallez Gaming Services depuis l’application Xbox (bannière « Installer ») ou le Microsoft Store.`n`nJusqu’à la réinstallation, l’application Xbox, le Game Pass et le mode Xbox ne fonctionnent plus normalement. Fermez vos jeux et attendez la fin des téléchargements. Continuer ?"
    if (-not (Confirm-Action $texte)) { return }
    if (-not (Confirm-Action "Dernière confirmation : désinstaller Gaming Services maintenant ?`n`nL’opération s’annule par la réinstallation de Gaming Services (application Xbox ou Microsoft Store) ; le point de restauration rétablit les réglages du système, pas forcément l’application.")) { return }
    Write-Journal 'Réparation de Gaming Services demandée (double confirmation donnée).'
    [void](Start-Tache -Nom 'Réparation de Gaming Services' -Code '$Sync.Resultat = Invoke-SysReparationGamingServices' -ALaFin { Show-SysResultatGaming -Resultat $Sync.Resultat })
}

function Show-SysResultatGaming {
    param($Resultat)
    $r = $null
    foreach ($element in @($Resultat)) { if ($element -is [System.Collections.IDictionary]) { $r = $element } }
    if ((-not $r) -or (-not $r.Point)) {
        Show-Message "Réparation annulée : le point de restauration n’a pas pu être créé, rien n’a été désinstallé. Activez la protection du système (carte « Point de restauration » de l’onglet Maintenance), puis recommencez." -Avertissement
        return
    }
    $texte = ("Réparation de Gaming Services : {0} paquet(s) désinstallé(s), {1} clé(s) de service supprimée(s), {2} erreur(s) (détail dans le journal).`n`nÉtapes suivantes :`n1. redémarrez la console ;`n2. ouvrez l’application Xbox : une bannière propose d’installer Gaming Services, choisissez « Installer » (sinon : Microsoft Store, recherche « Gaming Services ») ;`n3. une fois l’installation terminée, relancez vos jeux.`n`nEn cas de problème, réinstallez Gaming Services (application Xbox ou Microsoft Store). Le point de restauration créé juste avant rétablit les réglages du système, pas forcément l’application (Maintenance, « Ouvrir la restauration du système »).`n`nRedémarrer maintenant ?" -f $r.Paquets, $r.Cles, $r.Erreurs)
    if (Confirm-Action $texte) {
        Write-Journal 'Redémarrage demandé après la réparation de Gaming Services.'
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\shutdown.exe') -ArgumentList '/r /t 5'
    } else {
        Write-Journal 'Gaming Services : pensez à redémarrer, puis à le réinstaller depuis l’’application Xbox ou le Microsoft Store.'
    }
}

# ---------- Écran ----------
function Update-EcrAffichage {
    $ligne = Get-BilLigneParId 'Frequence'
    if (-not $ligne) { $script:UI.TxtEcrEtat.Text = 'Fréquence non lue.'; return }
    $texte = 'Fréquence actuelle : ' + [string]$ligne.Detail
    $ecrans = $null
    if ($script:BilResultat.Donnees) { $ecrans = $script:BilResultat.Donnees.Ecrans }
    if ($ecrans -and ([int]$ecrans -gt 1)) { $texte += (' Écrans actifs : {0} (la valeur lue concerne l’’écran principal).' -f $ecrans) }
    $script:UI.TxtEcrEtat.Text = $texte
    $script:UI.TxtEcrEtat.Foreground = Get-BilPinceau (Get-BilCouleurEtat ([string]$ligne.Etat))
}
# ===== module mesure : ui =====
# ---------- Module Mesure : fonctions d'interface (fil de l'interface uniquement) ----------
function Set-MesCouleur {
    param($Controle, [string]$Niveau)
    $code = $script:MesCouleurs[$Niveau]
    if (-not $code) { $code = $script:MesCouleurs['neutre'] }
    $Controle.Foreground = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($code)
}

# Ouvre un dossier du module dans l'Explorateur (créé s'il manque), en sélectionnant un fichier si possible
function Open-MesDossier {
    param([string]$Dossier, [string]$Selection)
    if (-not (Test-Path -LiteralPath $Dossier)) { [void](New-Item -ItemType Directory -Path $Dossier -Force) }
    if ($Selection -and (Test-Path -LiteralPath $Selection)) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"{0}"' -f $Selection) }
    else { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $Dossier) }
}

function Get-MesHorodatage {
    return (Get-Date).ToString('yyyy-MM-dd_HH-mm-ss', [Globalization.CultureInfo]::InvariantCulture)
}

# ---------- Réglages du module (petit fichier JSON) ----------
function Read-MesReglages {
    $r = @{ AsusActif = $false }
    try {
        if (Test-Path -LiteralPath $script:MesFichierReglages) {
            $j = (Get-Content -LiteralPath $script:MesFichierReglages -Raw -Encoding UTF8) | ConvertFrom-Json
            if ($j -and ($null -ne $j.AsusActif)) { $r.AsusActif = [bool]$j.AsusActif }
        }
    } catch { Write-Journal ('Réglages du module Mesure illisibles, valeurs par défaut utilisées (' + $_.Exception.Message + ').') }
    return $r
}

function Save-MesReglages {
    $json = @{ AsusActif = [bool]$script:AsusActif } | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($script:MesFichierReglages, $json, [Text.Encoding]::UTF8)
}

# ---------- Chargement de l'onglet (première ouverture) ----------
function Initialize-MesOnglet {
    $reglages = Read-MesReglages
    $script:AsusActif = [bool]$reglages.AsusActif
    $script:UI.ChkAsusActiver.IsChecked = $script:AsusActif
    Update-AsusEtat
    Update-MesListeSessions
    Initialize-MesDurees
    Update-MesPresentMon
    Update-MesListeProcessus
    Update-MesPasses
    $script:UI.TxtStoAlerte.Text = 'Appuyez sur « Lire les lecteurs » pour afficher le tableau.'
    Set-MesCouleur $script:UI.TxtStoAlerte 'neutre'
    if (@($script:MesErreursCompilation).Count -gt 0) {
        Write-Journal ('Module Mesure : composant(s) non compilé(s), fonctions concernées indisponibles : ' + (@($script:MesErreursCompilation) -join ' | '))
    }
}

# ---------- Relevé technique ----------
function Start-RelReleve {
    $jeuxParLecteur = @{}
    foreach ($j in @($script:JeuxDetectes)) {
        $l = Get-StoLettreJeu -Jeu $j
        if (-not $l) { $l = '?' }
        $jeuxParLecteur[$l] = 1 + [int]$jeuxParLecteur[$l]
    }
    $entree = @{
        Version = [string]$script:AppVersion; Dossier = $script:RelDossierReleves; DossierDonnees = $script:DossierDonnees
        DossierMesures = $script:MesDossierMesures; DossierRapports = $script:DiagDossierRapports; DossierOutils = $script:MesDossierOutils
        FichierDebits = $script:StoFichierDebits; FichierChargeur = $script:StoFichierChargeur; FichierAsus = $script:AsusFichierLectures
        AutreCompte = [bool]$script:AutreCompte; SidSession = [string](Get-SidSessionInteractive)
        ModeConsole = [bool]$script:ModeConsole; EstConsole = [bool]$script:Appareil.EstConsole; Modele = [string]$script:Appareil.Modele
        Onglets = @($script:OngletsCharges.Keys | ForEach-Object { [string]$_ }); NbJeux = @($script:JeuxDetectes).Count
        JeuxParLecteur = ((@($jeuxParLecteur.Keys | Sort-Object | ForEach-Object { '{0}: {1}' -f $_, $jeuxParLecteur[$_] })) -join ', ')
        AsusActif = [bool]$script:AsusActif; ErreursCompilation = @($script:MesErreursCompilation)
    }
    $ok = Start-Tache -Nom 'Relevé technique' -Code 'Get-RelReleveTechnique -Entree $Entree' -Entree $entree -ALaFin { Show-RelResultat }
    if ($ok) {
        $script:UI.TxtRelEtat.Text = 'Relevé en cours (une à trois minutes). Vous pouvez suivre son avancement dans le journal.'
        Set-MesCouleur $script:UI.TxtRelEtat 'neutre'
    }
}

function Show-RelResultat {
    $r = $Sync.Resultat
    if ((-not ($r -is [hashtable])) -or (-not $r.Fichier)) {
        $script:UI.TxtRelEtat.Text = 'Le relevé n''a pas pu être enregistré : voir le journal.'
        Set-MesCouleur $script:UI.TxtRelEtat 'alerte'
        return
    }
    $script:RelDernierFichier = [string]$r.Fichier
    $script:UI.TxtRelEtat.Text = ('Relevé enregistré : {0} ({1}). Relisez-le avant de l''envoyer et répondez aux questions de sa dernière partie.' -f $r.Fichier, (Format-Taille ([double]$r.Octets)))
    Set-MesCouleur $script:UI.TxtRelEtat 'ok'
}

function Copy-RelChemin {
    $chemin = $script:RelDernierFichier
    if (-not $chemin) {
        # Aucun relevé pendant cette séance : le plus récent du dossier, sinon le dossier lui-même
        $chemin = $script:RelDossierReleves
        if (Test-Path -LiteralPath $script:RelDossierReleves) {
            $dernier = @(Get-ChildItem -LiteralPath $script:RelDossierReleves -Filter 'releve_*.txt' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending | Select-Object -First 1)
            if ($dernier.Count -gt 0) { $chemin = $dernier[0].FullName }
        }
    }
    Set-PressePapiers $chemin
    Write-Journal ('Chemin copié dans le presse-papiers : ' + $chemin)
}

# ---------- Mesure d'une session ----------
function Start-MesSession {
    if ($script:MesSessionEnCours) { Show-Message 'Une mesure est déjà en cours.'; return }
    if ($script:Tache) { Show-Message ('Une tâche est déjà en cours : {0}. Attendez sa fin avant de démarrer la mesure.' -f $script:Tache.Nom) -Avertissement; return }
    $texte = "La mesure relève toutes les 2 secondes les zones thermiques, le processeur, la mémoire et la batterie, et toutes les 10 secondes l'occupation du circuit graphique (lecture plus coûteuse), jusqu'à ce que vous appuyiez sur « Terminer » (4 heures au plus).`n`nPendant la mesure, les autres fonctions qui travaillent en arrière-plan (relevé, rapports, vérification du chargeur, test de débit, PresentMon) sont refusées jusqu'à la fin de la mesure : l'application n'exécute qu'une tâche de fond à la fois. La détection des jeux lancés continue."
    if ($script:AsusActif) { $texte += "`n`nOption Capteurs ASUS active : la température et les ventilateurs ASUS seront aussi relevés (toutes les 6 secondes, lecture seule)." }
    if (-not (Confirm-Action ($texte + "`n`nDémarrer la mesure ?"))) { return }
    $fichier = Join-Path $script:MesDossierMesures ('session_{0}.csv' -f (Get-MesHorodatage))
    $Sync.MesArret = $false
    $Sync.MesDirect = ''
    $entree = @{ Fichier = $fichier; Intervalle = $script:MesIntervalleSession; DureeMax = $script:MesDureeMaxSession; AsusActif = [bool]$script:AsusActif; AsusPeriode = $script:MesAsusPeriode }
    $ok = Start-Tache -Nom $script:MesNomTacheSession -Code 'Invoke-MesSession -Entree $Entree' -Entree $entree -ALaFin { Complete-MesSession }
    if (-not $ok) { return }
    $script:MesSessionEnCours = $true
    $script:MesFichierSessionCourant = $fichier
    $script:MesDebutSession = Get-Date
    $script:UI.BtnMesDemarrer.IsEnabled = $false
    $script:UI.BtnMesTerminer.IsEnabled = $true
    $script:UI.TxtMesEtat.Text = 'Mesure démarrée : lancez le jeu, puis revenez appuyer sur « Terminer ».'
    Set-MesCouleur $script:UI.TxtMesEtat 'ok'
    $script:UI.TxtMesDirect.Text = ''
    if (-not $script:MesMinuterie) {
        $script:MesMinuterie = New-Object System.Windows.Threading.DispatcherTimer
        $script:MesMinuterie.Interval = [TimeSpan]::FromSeconds(1)
        # Le corps de Update-MesDirect est entièrement protégé (try/catch) : pas de boîte de message répétée chaque seconde
        $script:MesMinuterie.Add_Tick({ Update-MesDirect })
    }
    $script:MesMinuterie.Start()
}

function Stop-MesSession {
    if (-not $script:MesSessionEnCours) { return }
    # La tâche n'est plus en cours (annulée, minuterie d'affichage arrêtée) : remise en état directe
    if (-not ($script:Tache -and ($script:Tache.Nom -eq $script:MesNomTacheSession))) { Complete-MesSession; return }
    $Sync.MesArret = $true
    $script:UI.BtnMesTerminer.IsEnabled = $false
    $script:UI.TxtMesEtat.Text = 'Arrêt demandé : enregistrement du dernier relevé et calcul du résumé...'
    Set-MesCouleur $script:UI.TxtMesEtat 'neutre'
}

# Minuterie de l'interface : affiche le dernier relevé ; détecte aussi une mesure annulée (bouton « Annuler la tâche »)
function Update-MesDirect {
    try {
        if (-not $script:MesSessionEnCours) {
            if ($script:MesMinuterie) { $script:MesMinuterie.Stop() }
            return
        }
        $enCours = $script:Tache -and ($script:Tache.Nom -eq $script:MesNomTacheSession)
        if (-not $enCours) { Complete-MesSession; return }
        if (-not $Sync.MesArret) {
            $duree = (Get-Date) - $script:MesDebutSession
            $script:UI.TxtMesEtat.Text = ('Mesure en cours depuis {0} h {1:00} min {2:00} s. Appuyez sur « Terminer » à la fin de la partie.' -f [math]::Floor($duree.TotalHours), $duree.Minutes, $duree.Seconds)
        }
        $direct = [string]$Sync.MesDirect
        if ($direct) { $script:UI.TxtMesDirect.Text = $direct }
    } catch {
        if ($script:MesMinuterie) { $script:MesMinuterie.Stop() }
        Write-Journal ('Mesure : affichage en direct interrompu (' + $_.Exception.Message + '). La mesure continue.')
    }
}

# Fin de mesure (normale ou annulée) : boutons, résumé, liste des sessions. Exécutée une seule fois.
function Complete-MesSession {
    if (-not $script:MesSessionEnCours) { return }
    $script:MesSessionEnCours = $false
    if ($script:MesMinuterie) { $script:MesMinuterie.Stop() }
    $script:UI.BtnMesDemarrer.IsEnabled = $true
    $script:UI.BtnMesTerminer.IsEnabled = $false
    $fichier = $script:MesFichierSessionCourant
    $r = $Sync.Resultat
    $resume = ''
    if (($r -is [hashtable]) -and $r.Resume -and ([string]$r.Fichier -eq [string]$fichier)) {
        $resume = [string]$r.Resume
        $script:UI.TxtMesEtat.Text = ('Mesure terminée : {0} relevé(s) enregistrés dans {1}.' -f $r.Releves, $fichier)
        Set-MesCouleur $script:UI.TxtMesEtat 'ok'
    } elseif ($fichier -and (Test-Path -LiteralPath $fichier)) {
        $script:UI.TxtMesEtat.Text = 'Mesure interrompue. Les relevés déjà enregistrés sont conservés et résumés ci-dessous : ' + $fichier
        Set-MesCouleur $script:UI.TxtMesEtat 'attention'
        try { $resume = Get-MesResumeSession -Fichier $fichier } catch { $resume = 'Résumé impossible : ' + $_.Exception.Message }
    } else {
        $script:UI.TxtMesEtat.Text = 'Mesure interrompue avant le premier relevé : aucun fichier enregistré.'
        Set-MesCouleur $script:UI.TxtMesEtat 'attention'
    }
    if ($resume) { $script:UI.TxtMesResume.Text = $resume }
    Update-MesListeSessions
}

function Update-MesListeSessions {
    $fichiers = @()
    if (Test-Path -LiteralPath $script:MesDossierMesures) {
        $fichiers = @(Get-ChildItem -LiteralPath $script:MesDossierMesures -Filter 'session_*.csv' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending)
    }
    $combos = @($script:UI.ComboMesSessionA, $script:UI.ComboMesSessionB)
    foreach ($combo in $combos) { $combo.Items.Clear() }
    foreach ($f in $fichiers) {
        foreach ($combo in $combos) {
            # Un élément WPF ne peut appartenir qu'à une seule liste : un élément par liste
            $ci = New-Object System.Windows.Controls.ComboBoxItem
            $ci.Content = ('{0}   ({1})' -f $f.Name, (Format-Taille ([double]$f.Length)))
            $ci.Tag = $f.FullName
            [void]$combo.Items.Add($ci)
        }
    }
    if ($fichiers.Count -ge 1) { $script:UI.ComboMesSessionB.SelectedIndex = 0; $script:UI.ComboMesSessionA.SelectedIndex = 0 }
    if ($fichiers.Count -ge 2) { $script:UI.ComboMesSessionA.SelectedIndex = 1 }
    if ($fichiers.Count -eq 0) { $script:UI.TxtMesComparaison.Text = 'Aucune session enregistrée pour l''instant.' }
    else { $script:UI.TxtMesComparaison.Text = ('{0} session(s) enregistrée(s). Par défaut : A = l''avant-dernière, B = la dernière.' -f $fichiers.Count) }
}

function Format-MesEcartTexte {
    param($Ecart)
    if ($null -eq $Ecart) { return 'n.d.' }
    $d = [double]$Ecart
    $t = $d.ToString('+0.0;-0.0;0.0') + ' %'
    if ([math]::Abs($d) -lt 3) { $t += ' (non significatif)' }
    return $t
}

function Show-MesComparaison {
    $a = $script:UI.ComboMesSessionA.SelectedItem
    $b = $script:UI.ComboMesSessionB.SelectedItem
    if ((-not $a) -or (-not $b)) { Show-Message 'Choisissez deux sessions (A et B).'; return }
    if ([string]$a.Tag -eq [string]$b.Tag) { Show-Message 'Choisissez deux sessions différentes.'; return }
    $c = Get-MesComparaison -FichierA ([string]$a.Tag) -FichierB ([string]$b.Tag)
    $items = @(foreach ($l in @($c.Lignes)) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = [string]$l.Libelle
        $item.Description = Format-MesAffichage $l.MedA
        $item.Etat = Format-MesAffichage $l.MedB
        $item.Info = Format-MesEcartTexte $l.EcartMed
        $item.Avis = Format-MesAffichage $l.MaxA
        $item.Source = Format-MesAffichage $l.MaxB
        $item.Cle = Format-MesEcartTexte $l.EcartMax
        $item
    })
    $script:UI.GrilleMesComparaison.ItemsSource = @($items)
    $texte = ('A : {0} ({1}, {2} relevés). B : {3} ({4}, {5} relevés).' -f [IO.Path]::GetFileName([string]$a.Tag), (Format-MesDuree $c.DureeA), $c.NA, [IO.Path]::GetFileName([string]$b.Tag), (Format-MesDuree $c.DureeB), $c.NB)
    if ((-not [double]::IsNaN($c.DureeA)) -and (-not [double]::IsNaN($c.DureeB)) -and ([math]::Max($c.DureeA, $c.DureeB) -gt 0)) {
        if ([math]::Abs($c.DureeA - $c.DureeB) / [math]::Max($c.DureeA, $c.DureeB) -gt 0.2) { $texte += ' Attention : durées très différentes, la comparaison des maximums et des températures est moins fiable.' }
    }
    $script:UI.TxtMesComparaison.Text = $texte
    Write-Journal ('Comparaison de sessions : ' + $texte)
}

# ---------- Images par seconde : journal AMD ----------
function Start-MesAnalyseAmd {
    param([string]$Fichier)
    if (-not $Fichier) { $Fichier = Find-MesJournalAmd }
    if (-not $Fichier) {
        $script:UI.TxtMesAmdResultat.Text = "Aucun journal (fichier .csv) trouvé dans les dossiers AMD\CN des comptes de cette console.`nVérifiez que l'enregistrement a bien été démarré puis arrêté dans AMD Software, ou choisissez le fichier avec « Choisir un fichier… » si vous avez changé le dossier d'enregistrement."
        return
    }
    $r = Get-MesAnalyseJournalAmd -Fichier $Fichier
    if ($r.Reconnu) {
        $script:UI.TxtMesAmdResultat.Text = [string]$r.Texte
        if ($null -ne $r.Moyenne) { Add-MesPasse -Source 'AMD Software' -Moyenne $r.Moyenne -BasUnPourCent $r.Bas1 -Fichier $Fichier }
        Write-Journal ('Journal AMD analysé : ' + $Fichier)
    } else {
        $script:UI.TxtMesAmdResultat.Text = ([string]$r.Texte + "`n`nFichier : " + $Fichier + "`nLigne d'en-tête : " + [string]$r.EnTete + "`n`nLe format de ce journal n'est pas encore connu de l'application. Créez un relevé technique (sous-onglet Relevé technique) : il contient la première ligne de ce fichier. Joignez si possible le fichier lui-même au relevé.")
        Write-Journal ('Journal AMD non reconnu : ' + $Fichier)
    }
}

function Select-MesFichierAmd {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Journal de performances d''AMD Software'
    $dlg.Filter = 'Journaux CSV (*.csv)|*.csv|Tous les fichiers (*.*)|*.*'
    $dernier = Find-MesJournalAmd
    if ($dernier) { $dlg.InitialDirectory = Split-Path -Path $dernier -Parent }
    elseif ($env:LOCALAPPDATA -and (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'AMD\CN'))) { $dlg.InitialDirectory = Join-Path $env:LOCALAPPDATA 'AMD\CN' }
    if ($dlg.ShowDialog($script:Fenetre)) { Start-MesAnalyseAmd -Fichier $dlg.FileName }
}

function Open-MesDossierAmd {
    $dernier = Find-MesJournalAmd
    if ($dernier) { Open-MesDossier -Dossier (Split-Path -Path $dernier -Parent) -Selection $dernier; return }
    $defaut = $null
    if ($env:LOCALAPPDATA) { $defaut = Join-Path $env:LOCALAPPDATA 'AMD\CN' }
    if ($defaut -and (Test-Path -LiteralPath $defaut)) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $defaut); return }
    Show-Message "Aucun dossier AMD\CN trouvé pour l'instant : il est créé par AMD Software au premier enregistrement."
}

# ---------- Passes (AMD ou PresentMon) ----------
function Add-MesPasse {
    param([string]$Source, $Moyenne, $BasUnPourCent, [string]$Fichier)
    [void]$script:MesPasses.Add(@{ Heure = Get-Date; Source = $Source; Moyenne = $Moyenne; Bas1 = $BasUnPourCent; Fichier = [IO.Path]::GetFileName($Fichier) })
    Update-MesPasses
}

function Update-MesPasses {
    $n = $script:MesPasses.Count
    if ($n -eq 0) { $script:UI.TxtMesPasses.Text = 'Aucune passe.'; return }
    $lignes = New-Object 'System.Collections.Generic.List[string]'
    for ($i = 0; $i -lt $n; $i++) {
        $p = $script:MesPasses[$i]
        $lignes.Add(('Passe {0} ({1:HH:mm}, {2}) : moyenne {3} fps ; 1 % bas {4} fps ; {5}' -f ($i + 1), $p.Heure, $p.Source, (Format-MesAffichage $p.Moyenne), (Format-MesAffichage $p.Bas1), $p.Fichier))
    }
    if ($n -ge 2) {
        $ecart = Get-MesEcart -A $script:MesPasses[$n - 2].Moyenne -B $script:MesPasses[$n - 1].Moyenne
        $lignes.Add('Écart de la dernière passe par rapport à la précédente (moyenne) : ' + (Format-MesEcartTexte $ecart))
    }
    if ($n -ge 3) {
        $moy = Get-MesStatistiques -Valeurs @($script:MesPasses[$n - 3].Moyenne, $script:MesPasses[$n - 2].Moyenne, $script:MesPasses[$n - 1].Moyenne)
        $bas = Get-MesStatistiques -Valeurs @($script:MesPasses[$n - 3].Bas1, $script:MesPasses[$n - 2].Bas1, $script:MesPasses[$n - 1].Bas1)
        $med = 'n.d.'
        $medBas = 'n.d.'
        if ($moy) { $med = Format-MesAffichage $moy.Mediane }
        if ($bas) { $medBas = Format-MesAffichage $bas.Mediane }
        $lignes.Add(('Médiane des trois dernières passes : moyenne {0} fps ; 1 % bas {1} fps (à comparer à la médiane de trois passes d''un autre réglage).' -f $med, $medBas))
    }
    $script:UI.TxtMesPasses.Text = ($lignes -join [Environment]::NewLine)
}

# ---------- Images par seconde : PresentMon (outil déposé par l'utilisateur) ----------
function Get-MesExePresentMon {
    if (-not (Test-Path -LiteralPath $script:MesDossierOutils)) { return $null }
    $f = @(Get-ChildItem -LiteralPath $script:MesDossierOutils -Filter 'PresentMon*.exe' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending)
    if ($f.Count -gt 0) { return $f[0].FullName }
    return $null
}

function Initialize-MesDurees {
    $combo = $script:UI.ComboMesPmDuree
    $combo.Items.Clear()
    foreach ($d in $script:MesDureesPresentMon) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = ('{0} min ({1} s)' -f ($d / 60), $d)
        $ci.Tag = $d
        [void]$combo.Items.Add($ci)
        if ($d -eq $script:MesDureePresentMonDefaut) { $combo.SelectedItem = $ci }
    }
}

function Update-MesPresentMon {
    $exe = Get-MesExePresentMon
    $actif = [bool]$exe
    $script:UI.ComboMesPmProcessus.IsEnabled = $actif
    $script:UI.ComboMesPmDuree.IsEnabled = $actif
    $script:UI.BtnMesPmLancer.IsEnabled = $actif
    if ($actif) {
        $script:UI.TxtMesPmEtat.Text = 'Exécutable trouvé : ' + [IO.Path]::GetFileName($exe) + '. Choisissez le processus du jeu (le jeu doit être lancé) et la durée.'
        Set-MesCouleur $script:UI.TxtMesPmEtat 'ok'
    } else {
        $script:UI.TxtMesPmEtat.Text = ('Carte inactive : aucun fichier PresentMon*.exe dans {0}. Déposez-y vous-même l''exécutable console, puis appuyez sur « Actualiser la liste ».' -f $script:MesDossierOutils)
        Set-MesCouleur $script:UI.TxtMesPmEtat 'neutre'
    }
}

# Processus ayant une fenêtre (jeux en cours), hors composants protégés de Windows
function Update-MesListeProcessus {
    $combo = $script:UI.ComboMesPmProcessus
    $saisi = [string]$combo.Text
    $combo.Items.Clear()
    $vus = @{}
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.MainWindowHandle -ne [IntPtr]::Zero) -and ($script:ProcessusProteges -notcontains $_.ProcessName) } | Sort-Object -Property WorkingSet64 -Descending)) {
        $nom = $p.ProcessName + '.exe'
        if ($vus.ContainsKey($nom)) { continue }
        $vus[$nom] = $true
        [void]$combo.Items.Add($nom)
    }
    if ($saisi) { $combo.Text = $saisi }
    elseif ($combo.Items.Count -gt 0) { $combo.SelectedIndex = 0 }
}

function Start-MesPresentMon {
    $exe = Get-MesExePresentMon
    if (-not $exe) { Update-MesPresentMon; Show-Message ('Aucun exécutable PresentMon*.exe dans {0}.' -f $script:MesDossierOutils) -Avertissement; return }
    $processus = ([string]$script:UI.ComboMesPmProcessus.Text).Trim()
    if (-not $processus) { Show-Message 'Choisissez ou saisissez le processus du jeu (par exemple jeu.exe).'; return }
    if ($processus -notmatch '(?i)\.exe$') { $processus += '.exe' }
    # Nom de fichier seul : aucun chemin ni guillemet (il est passé en argument à PresentMon)
    if ($processus -notmatch '^[^\\/:*?"<>|]+$') { Show-Message 'Nom de processus invalide : indiquez seulement le nom du fichier, par exemple jeu.exe.' -Avertissement; return }
    $duree = $script:MesDureePresentMonDefaut
    $sel = $script:UI.ComboMesPmDuree.SelectedItem
    if ($sel -and $sel.Tag) { $duree = [int]$sel.Tag }
    $texte = ("PresentMon (outil tiers d'Intel, licence MIT) va observer {0} pendant {1} secondes, sans fenêtre.`n`nAprès avoir confirmé, revenez tout de suite dans le jeu, sur la scène de test. Pendant la capture, les autres tâches de fond attendent.`n`nLancer la capture ?" -f $processus, $duree)
    if (-not (Confirm-Action $texte)) { return }
    $fichier = Join-Path $script:MesDossierMesures ('presentmon_{0}.csv' -f (Get-MesHorodatage))
    $entree = @{ Exe = $exe; Processus = $processus; Duree = $duree; Fichier = $fichier; NomSession = 'OptimiseurPC_PresentMon' }
    $ok = Start-Tache -Nom 'Capture PresentMon' -Code 'Invoke-MesPresentMon -Entree $Entree' -Entree $entree -ALaFin { Show-MesResultatPresentMon }
    if ($ok) { $script:UI.TxtMesPmResultat.Text = ('Capture en cours ({0} s) : revenez dans le jeu.' -f $duree) }
}

function Show-MesResultatPresentMon {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtMesPmResultat.Text = 'Aucun résultat : voir le journal.'; return }
    $script:UI.TxtMesPmResultat.Text = [string]$r.Texte
    if ($r.Reconnu -and ($null -ne $r.Moyenne)) { Add-MesPasse -Source 'PresentMon' -Moyenne $r.Moyenne -BasUnPourCent $r.Bas1 -Fichier ([string]$r.Fichier) }
}

# ---------- Diagnostic ----------
function Start-DiagRapport {
    param([string]$Genre)
    $duree = 0
    $libelle = 'Rapport de veille'
    if ($Genre -eq 'batterie') { $duree = $script:DiagJoursBatterie; $libelle = 'Rapport de batterie' }
    elseif ($Genre -eq 'energie') {
        $duree = $script:DiagDureeEnergie
        $libelle = 'Rapport d''énergie'
        if (-not (Confirm-Action "Le rapport d'énergie observe la console pendant 60 secondes. Fermez le jeu et laissez la console au repos pendant ce temps.`n`nLancer le rapport ?")) { return }
    }
    $fichier = Join-Path $script:DiagDossierRapports ('{0}_{1}.html' -f $Genre, (Get-MesHorodatage))
    $ok = Start-Tache -Nom $libelle -Code 'Invoke-DiagRapport -Entree $Entree' -Entree @{ Genre = $Genre; Fichier = $fichier; Duree = $duree } -ALaFin { Show-DiagRapport }
    if ($ok) {
        $script:UI.TxtDiagEtat.Text = $libelle + ' en cours...'
        Set-MesCouleur $script:UI.TxtDiagEtat 'neutre'
    }
}

function Show-DiagRapport {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtDiagEtat.Text = 'Aucun résultat : voir le journal.'; return }
    if ($r.Existe) {
        $script:UI.TxtDiagEtat.Text = 'Rapport enregistré et ouvert : ' + $r.Fichier
        Set-MesCouleur $script:UI.TxtDiagEtat 'ok'
        Write-Journal ('Rapport enregistré : ' + $r.Fichier)
        try { Start-Process -FilePath ([string]$r.Fichier) } catch { Write-Journal ('Ouverture du rapport impossible : ' + $_.Exception.Message) }
    } else {
        $script:UI.TxtDiagEtat.Text = ('Le rapport n''a pas été produit (code {0}). Réponse de Windows : {1}' -f $r.Code, $r.Sortie)
        Set-MesCouleur $script:UI.TxtDiagEtat 'attention'
    }
}

function Start-DiagSsd {
    $ok = Start-Tache -Nom 'Santé des disques' -Code 'Get-DiagSanteSsd' -ALaFin { Show-DiagSsd }
    if ($ok) { $script:UI.TxtDiagSsd.Text = 'Lecture en cours...'; Set-MesCouleur $script:UI.TxtDiagSsd 'neutre' }
}

function Get-DiagLibelle {
    param($Valeur, [hashtable]$Codes)
    if ($null -eq $Valeur) { return '' }
    $n = 0
    if ([int]::TryParse([string]$Valeur, [ref]$n) -and $Codes.ContainsKey($n)) { return $Codes[$n] }
    return [string]$Valeur
}

function Show-DiagSsd {
    $liste = @($Sync.Resultat)
    $alertes = New-Object 'System.Collections.Generic.List[string]'
    $items = @(foreach ($d in $liste) {
        if (-not ($d -is [hashtable])) { continue }
        $type = Get-DiagLibelle $d.Type @{ 0 = 'non précisé'; 3 = 'HDD'; 4 = 'SSD'; 5 = 'SCM' }
        $sante = Get-DiagLibelle $d.Sante @{ 0 = 'Healthy'; 1 = 'Warning'; 2 = 'Unhealthy'; 5 = 'Unknown' }
        $item = New-Object OptimiseurPC.Item
        $item.Nom = [string]$d.Nom
        $item.Description = ('{0}, {1}, {2}' -f $type, $d.Bus, (Format-Taille ([double]$d.Taille)))
        $item.Etat = $sante
        if ($sante -eq 'Healthy') { $item.Etat = 'Bon' } elseif ($sante -eq 'Warning') { $item.Etat = 'À surveiller' } elseif ($sante -eq 'Unhealthy') { $item.Etat = 'Mauvais' }
        $item.Info = 'n.c.'
        if ($null -ne $d.Usure) { $item.Info = ('{0} %' -f $d.Usure); if ([double]$d.Usure -ge 90) { $alertes.Add(('{0} : usure de {1} % de la durée de vie prévue.' -f $d.Nom, $d.Usure)) } }
        $item.Avis = 'n.c.'
        if (($null -ne $d.Temperature) -and ([double]$d.Temperature -gt 0)) {
            $item.Avis = ('{0} °C' -f $d.Temperature)
            if (($null -ne $d.TemperatureMax) -and ([double]$d.TemperatureMax -gt 0)) { $item.Avis += (' (seuil {0} °C)' -f $d.TemperatureMax) }
        }
        $item.Source = 'n.c.'
        if ($null -ne $d.Heures) { $item.Source = [string]$d.Heures }
        $item.Cle = ('lecture {0}, écriture {1}' -f $(if ($null -ne $d.ErreursLecture) { $d.ErreursLecture } else { 'n.c.' }), $(if ($null -ne $d.ErreursEcriture) { $d.ErreursEcriture } else { 'n.c.' }))
        if (([double]$d.ErreursLecture -gt 0) -or ([double]$d.ErreursEcriture -gt 0)) { $alertes.Add(('{0} : erreurs non corrigées signalées par le disque.' -f $d.Nom)) }
        if ($item.Etat -eq 'Mauvais' -or $item.Etat -eq 'À surveiller') { $alertes.Add(('{0} : état « {1} » selon Windows.' -f $d.Nom, $item.Etat)) }
        $item
    })
    $script:UI.GrilleDiagSsd.ItemsSource = @($items)
    if (@($items).Count -eq 0) { $script:UI.TxtDiagSsd.Text = 'Aucun disque lu : voir le journal.'; Set-MesCouleur $script:UI.TxtDiagSsd 'attention' }
    elseif ($alertes.Count -gt 0) { $script:UI.TxtDiagSsd.Text = ($alertes -join ' ') + ' Sauvegardez vos données importantes.'; Set-MesCouleur $script:UI.TxtDiagSsd 'alerte' }
    else { $script:UI.TxtDiagSsd.Text = 'Aucune anomalie signalée par les compteurs disponibles.'; Set-MesCouleur $script:UI.TxtDiagSsd 'ok' }
}

function Show-DiagTrim {
    $t = Get-DiagTrim
    $lignes = New-Object 'System.Collections.Generic.List[string]'
    $niveau = 'ok'
    foreach ($v in @($t.Valeurs)) {
        $fs = [string]$v.Fs
        if (-not $fs) { $fs = 'Système de fichiers non précisé' }
        if ($v.Valeur -eq 0) { $lignes.Add(('{0} : TRIM actif (DisableDeleteNotify = 0).' -f $fs)) }
        elseif ($v.Valeur -eq 1) {
            $lignes.Add(('{0} : TRIM désactivé (DisableDeleteNotify = 1). Sur un SSD, le TRIM est normalement actif ; un autre outil a pu le couper.' -f $fs))
            if ($fs -ne 'ReFS') { $niveau = 'attention' }
        }
        else { $lignes.Add(('{0} : valeur {1} non répertoriée.' -f $fs, $v.Valeur)); $niveau = 'attention' }
    }
    if ($lignes.Count -eq 0) {
        $lignes.Add('Réponse de Windows sans valeur chiffrée reconnue. Réponse brute : ' + $t.Brut)
        $niveau = 'neutre'
    }
    $script:UI.TxtDiagTrim.Text = ($lignes -join [Environment]::NewLine)
    Set-MesCouleur $script:UI.TxtDiagTrim $niveau
}

# Millisecondes de l'événement 100 -> texte en secondes (« n.d. » si absent)
function Format-DiagSecondes {
    param($Millisecondes)
    $t = Format-MesAffichage ([double]$Millisecondes / 1000) 'N1'
    if ($t -ne 'n.d.') { $t += ' s' }
    return $t
}

function Show-DiagDemarrages {
    $liste = @()
    try { $liste = @(Get-DiagDemarrages -Max 10) }
    catch {
        $script:UI.GrilleDiagDemarrages.ItemsSource = @()
        $script:UI.TxtDiagDemarrages.Text = 'Aucun événement lu : ' + $_.Exception.Message
        return
    }
    $totaux = New-Object 'System.Collections.Generic.List[double]'
    $items = @(foreach ($d in $liste) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = ([DateTime]$d.Date).ToString('dd/MM/yyyy HH:mm')
        $item.Info = Format-DiagSecondes $d.Total
        $item.Etat = Format-DiagSecondes $d.Principal
        $item.Description = Format-DiagSecondes $d.Apres
        if (-not [double]::IsNaN([double]$d.Total)) { $totaux.Add([double]$d.Total / 1000) }
        $item
    })
    $script:UI.GrilleDiagDemarrages.ItemsSource = @($items)
    $s = Get-MesStatistiques -Valeurs $totaux
    if ($s) { $script:UI.TxtDiagDemarrages.Text = ('{0} démarrage(s) lu(s) ; durée totale médiane : {1} s. Comparez avant et après une modification des programmes au démarrage.' -f $s.N, (Format-MesAffichage $s.Mediane)) }
    else { $script:UI.TxtDiagDemarrages.Text = 'Aucune durée lisible dans les événements.' }
}

# ---------- Chargeur et stockage ----------
function Start-StoChargeur {
    $texte = "La vérification dure 3 minutes. Lancez-la pendant une partie exigeante, en mode Turbo, chargeur branché : après avoir confirmé, revenez tout de suite dans le jeu. Pendant ce temps, les autres tâches de fond attendent.`n`nLancer la vérification ?"
    if (-not (Confirm-Action $texte)) { return }
    $entree = @{ Duree = $script:StoDureeChargeur; Intervalle = $script:StoIntervalleChargeur; Journal = $script:StoFichierChargeur }
    $ok = Start-Tache -Nom 'Vérification du chargeur' -Code 'Invoke-StoVerifChargeur -Entree $Entree' -Entree $entree -ALaFin { Show-StoChargeur }
    if ($ok) {
        $script:UI.TxtStoChargeur.Text = 'Vérification en cours (3 minutes) : revenez dans le jeu.'
        Set-MesCouleur $script:UI.TxtStoChargeur 'neutre'
    }
}

function Show-StoChargeur {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtStoChargeur.Text = 'Aucun résultat : voir le journal.'; return }
    $script:UI.TxtStoChargeur.Text = [string]$r.Verdict
    $niveau = 'ok'
    if ($r.Niveau -eq 'alerte') { $niveau = 'alerte' } elseif ($r.Niveau -eq 'info') { $niveau = 'attention' }
    Set-MesCouleur $script:UI.TxtStoChargeur $niveau
    Write-Journal ('Vérification du chargeur : ' + $r.Verdict)
}

# Lettre du lecteur d'un jeu détecté : champ Lecteur (format exact non connu) ou, à défaut, dossier d'installation
function Get-StoLettreJeu {
    param($Jeu)
    if ($null -eq $Jeu) { return $null }
    $lecteur = [string]$Jeu.Lecteur
    if ($lecteur -match '([A-Za-z]):') { return $matches[1].ToUpperInvariant() }
    if ($lecteur -match '^\s*([A-Za-z])\s*$') { return $matches[1].ToUpperInvariant() }
    $dossier = [string]$Jeu.Dossier
    if ($dossier -match '^\s*([A-Za-z]):') { return $matches[1].ToUpperInvariant() }
    return $null
}

function Start-StoLecteurs {
    $ok = Start-Tache -Nom 'Lecture des lecteurs' -Code 'Get-StoLecteurs' -ALaFin { Show-StoLecteurs }
    if ($ok) { $script:UI.TxtStoAlerte.Text = 'Lecture en cours...'; Set-MesCouleur $script:UI.TxtStoAlerte 'neutre' }
}

function Show-StoLecteurs {
    $liste = @(@($Sync.Resultat) | Where-Object { $_ -is [hashtable] })
    $jeux = @{}
    foreach ($j in @($script:JeuxDetectes)) {
        $l = Get-StoLettreJeu -Jeu $j
        if ($l) { $jeux[$l] = 1 + [int]$jeux[$l] }
    }
    $systeme = ([string]$env:SystemDrive).Substring(0, 1).ToUpperInvariant()
    $alertes = New-Object 'System.Collections.Generic.List[string]'
    $script:StoLecteursLus = @{}
    $combo = $script:UI.ComboStoLecteur
    $combo.Items.Clear()
    $items = @(foreach ($d in $liste) {
        $amovible = ($d.TypeLecteur -eq 'Removable') -or (@('SD', 'MMC', 'USB') -contains [string]$d.Bus)
        $script:StoLecteursLus[$d.Lettre] = @{ Amovible = $amovible; Fs = $d.Fs }
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $d.Lettre + ':'
        if ($d.Etiquette) { $item.Nom += ' (' + $d.Etiquette + ')' }
        $genre = 'fixe'
        if ($amovible) { $genre = 'amovible' }
        $item.Description = $genre
        if ($d.Bus) { $item.Description += ', bus ' + $d.Bus }
        if ($d.Disque) { $item.Description += ', ' + $d.Disque }
        $item.Etat = [string]$d.Fs
        $item.Cle = [string][int]$jeux[$d.Lettre]
        if (-not $d.Pret) {
            $item.Info = ''
            $item.Source = ''
            $item.Avis = 'Lecteur non prêt (carte absente ?).'
            $item
            continue
        }
        $item.Info = Format-Taille ([double]$d.Taille)
        $item.Source = Format-Taille ([double]$d.Libre)
        if ([double]$d.Taille -gt 0) { $item.Source += (' ({0:N0} %)' -f (100 * [double]$d.Libre / [double]$d.Taille)) }
        if ($amovible -and ($d.Fs -ne 'NTFS')) {
            $item.Avis = 'Pas en NTFS : ASUS l’’exige pour installer des jeux sur la carte.'
            $alertes.Add(('Le lecteur {0}: (amovible) est en {1} : ASUS impose NTFS pour y installer des jeux. Le formatage efface tout son contenu ; l’’Optimiseur ne le fait pas.' -f $d.Lettre, $d.Fs))
        } elseif ($amovible) {
            $item.Avis = 'NTFS : conforme. Préférez la carte pour les jeux légers.'
        } elseif ($d.Lettre -eq $systeme) {
            $item.Avis = 'SSD interne (lecteur système) : à préférer pour les gros jeux AAA.'
        } else {
            $item.Avis = 'Lecteur fixe.'
        }
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = ('{0}:  {1}, {2}, {3} libres' -f $d.Lettre, $genre, $d.Fs, (Format-Taille ([double]$d.Libre)))
        $ci.Tag = $d.Lettre
        [void]$combo.Items.Add($ci)
        $item
    })
    $script:UI.GrilleStoLecteurs.ItemsSource = @($items)
    if ($combo.Items.Count -gt 0) { $combo.SelectedIndex = 0 }
    if ($alertes.Count -gt 0) {
        $script:UI.TxtStoAlerte.Text = ($alertes -join ' ')
        Set-MesCouleur $script:UI.TxtStoAlerte 'alerte'
    } else {
        $texte = 'Aucune carte amovible hors NTFS. Conseil : gros jeux AAA sur le SSD interne, jeux légers sur la carte.'
        if (@($script:JeuxDetectes).Count -eq 0) { $texte += ' (Jeux non encore détectés : ouvrez l’’onglet Jeux puis relisez les lecteurs.)' }
        $script:UI.TxtStoAlerte.Text = $texte
        Set-MesCouleur $script:UI.TxtStoAlerte 'ok'
    }
}

function Start-StoDebit {
    $sel = $script:UI.ComboStoLecteur.SelectedItem
    if (-not $sel) { Show-Message 'Lisez d''abord les lecteurs (bouton « Lire les lecteurs »), puis choisissez-en un.'; return }
    $lettre = [string]$sel.Tag
    $amovible = $false
    if ($script:StoLecteursLus -and $script:StoLecteursLus.ContainsKey($lettre)) { $amovible = [bool]$script:StoLecteursLus[$lettre].Amovible }
    $texte = ("Le test écrit un fichier temporaire de {0} Mo à la racine de {1}:, le relit sans passer par le cache de Windows, puis le supprime. Il est refusé si l'espace libre est insuffisant. Durée : quelques secondes à une minute." -f $script:StoTailleTestMo, $lettre)
    if ($amovible) { $texte += "`n`nAttention : chaque écriture use un peu une carte mémoire. Ne répétez pas ce test sans raison." }
    if (-not (Confirm-Action ($texte + "`n`nLancer le test ?"))) { return }
    $entree = @{ Lettre = $lettre; TailleMo = $script:StoTailleTestMo; MargeMo = $script:StoMargeLibreMo; Journal = $script:StoFichierDebits }
    $ok = Start-Tache -Nom 'Test de débit' -Code 'Invoke-StoTestDebit -Entree $Entree' -Entree $entree -ALaFin { Show-StoDebit }
    if ($ok) { $script:UI.TxtStoDebit.Text = ('Test en cours sur {0}:...' -f $lettre); Set-MesCouleur $script:UI.TxtStoDebit 'neutre' }
}

function Show-StoDebit {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtStoDebit.Text = 'Aucun résultat : voir le journal.'; return }
    if ($r.Refus) { $script:UI.TxtStoDebit.Text = [string]$r.Refus; Set-MesCouleur $script:UI.TxtStoDebit 'attention'; return }
    $texte = ('{0} ({1}, {2}) : écriture {3} Mo/s ; lecture {4} Mo/s (fichier de {5} Mo, sans cache, supprimé après le test).' -f $r.Lettre, $r.TypeLecteur, $r.Fs, (Format-MesAffichage $r.Ecriture), (Format-MesAffichage $r.Lecture), $script:StoTailleTestMo)
    if ($r.TypeLecteur -eq 'Removable') {
        $texte += (' Repère : environ {0} Mo/s relevés par un utilisateur du forum ROG sur le lecteur de carte intégré (mesure communautaire, non confirmée par ASUS).' -f $script:StoRepereCarteMoS)
    }
    $script:UI.TxtStoDebit.Text = $texte
    Set-MesCouleur $script:UI.TxtStoDebit 'ok'
    Write-Journal ('Test de débit : ' + $texte)
}

# ---------- Capteurs ASUS (expérimental, lecture seule) ----------
function Update-AsusEtat {
    $compile = [bool]('OptimiseurPC.AsusAcpi' -as [type])
    $script:UI.ChkAsusActiver.IsEnabled = $compile
    $script:UI.BtnAsusLire.IsEnabled = ($compile -and $script:AsusActif)
    if (-not $compile) {
        $script:UI.TxtAsusEtat.Text = 'Option indisponible : le composant de lecture n’’a pas pu être compilé (détail dans le journal).'
        Set-MesCouleur $script:UI.TxtAsusEtat 'neutre'
    } elseif ($script:AsusActif) {
        $script:UI.TxtAsusEtat.Text = 'Option active : lecture seule, valeurs à valider. Appuyez sur « Lire les capteurs ».'
        Set-MesCouleur $script:UI.TxtAsusEtat 'attention'
    } else {
        $script:UI.TxtAsusEtat.Text = 'Option inactive (réglage par défaut).'
        Set-MesCouleur $script:UI.TxtAsusEtat 'neutre'
    }
}

function Set-AsusOption {
    $coche = [bool]$script:UI.ChkAsusActiver.IsChecked
    if ($coche -and (-not $script:AsusActif)) {
        $texte = "Option expérimentale.`n`nLa lecture passe par une interface ASUS non documentée, décrite par le projet libre G-Helper. L'Optimiseur n'y fait que des lectures et n'écrit jamais dans le matériel. Les valeurs ne sont pas validées sur la ROG Xbox Ally X : comparez chacune au moniteur du Command Center.`n`nActiver la lecture des capteurs ASUS ?"
        if (-not (Confirm-Action $texte)) { $script:UI.ChkAsusActiver.IsChecked = $false; return }
    }
    $script:AsusActif = $coche
    try { Save-MesReglages } catch { Write-Journal ('Réglage non enregistré (' + $_.Exception.Message + ') : il vaudra pour cette séance seulement.') }
    Update-AsusEtat
    if ($coche) { Write-Journal 'Capteurs ASUS : option activée (lecture seule). Pour revenir en arrière, décochez la case.' }
    else { Write-Journal 'Capteurs ASUS : option désactivée.' }
}

function Start-AsusLecture {
    if (-not $script:AsusActif) { Show-Message 'Cochez d''abord « Activer la lecture des capteurs ASUS ».'; return }
    $ok = Start-Tache -Nom 'Lecture des capteurs ASUS' -Code 'Invoke-AsusLecture -Entree $Entree' -Entree @{ Journal = $script:AsusFichierLectures } -ALaFin { Show-AsusResultat }
    if ($ok) { $script:UI.TxtAsusEtat.Text = 'Lecture en cours...' }
}

function Show-AsusResultat {
    $r = $Sync.Resultat
    if (-not ($r -is [hashtable])) { $script:UI.TxtAsusEtat.Text = 'Aucun résultat : voir le journal.'; return }
    if ([int]$r.Presence -ne 0) {
        $script:UI.GrilleAsusCapteurs.ItemsSource = @()
        $script:UI.TxtAsusEtat.Text = 'Lecture impossible : ' + (Get-AsusTexteErreur -Code ([int]$r.Presence)) + '. Aucune valeur n’’est affichée.'
        Set-MesCouleur $script:UI.TxtAsusEtat 'attention'
        return
    }
    $items = @(foreach ($m in @($r.Mesures)) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = [string]$m.Nom
        $item.Info = [string]$m.Texte
        $item.Description = ''
        if ($null -ne $m.Brut) { $item.Description = ('0x{0:X8}' -f [int]$m.Brut) }
        $item.Etat = [string]$m.Statut
        $item.Avis = 'À comparer au moniteur du Command Center'
        $item
    })
    $script:UI.GrilleAsusCapteurs.ItemsSource = @($items)
    $script:UI.TxtAsusEtat.Text = ('Lecture faite à {0:HH:mm:ss} (lecture seule). Valeurs à valider : comparez chacune au moniteur du Command Center.' -f (Get-Date))
    Set-MesCouleur $script:UI.TxtAsusEtat 'attention'
}
# ===== module reseau : ui =====
# ---------- Module Réseau : fonctions d'interface (fil de l'interface uniquement) ----------

# Voyant : 0 = bon (vert), 1 = à voir (orange), 2 = à corriger (rouge), 3 = information (gris)
function Set-ResVoyant {
    param($Controle, [string]$Texte, [int]$Niveau = 3)
    $couleurs = @('#067647', '#B54708', '#B42318', '#4B5563')
    if (($Niveau -lt 0) -or ($Niveau -gt 3)) { $Niveau = 3 }
    $Controle.Text = $Texte
    $Controle.Foreground = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($couleurs[$Niveau])
}

function New-ResDossier {
    if (-not (Test-Path -LiteralPath $script:ResDossier)) { New-Item -ItemType Directory -Path $script:ResDossier -Force | Out-Null }
}

# Lit un fichier de sauvegarde JSON du module ; $null s'il est absent ou illisible
function Read-WifiSauvegarde {
    param([string]$Fichier)
    if (-not (Test-Path -LiteralPath $Fichier)) { return $null }
    $s = $null
    try { foreach ($o in (Get-Content -LiteralPath $Fichier -Raw -Encoding UTF8 | ConvertFrom-Json)) { $s = $o } } catch { }
    return $s
}

# Ouvre une adresse par l'Explorateur : le navigateur (ou Steam) démarre avec les droits de l'utilisateur et non en
# administrateur (comportement de l'Explorateur, à valider sur la console) ; repli : Start-Process direct.
function Open-ResLien {
    param([string]$Adresse)
    if (-not $Adresse) { return }
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"{0}"' -f $Adresse) -ErrorAction Stop }
    catch { Start-Process $Adresse }
    Write-Journal ('Ouverture : ' + $Adresse)
}

function Get-WifiTexteEtat {
    param([int]$Etat)
    switch ($Etat) {
        0 { return 'pas prête' }
        1 { return 'connectée' }
        2 { return 'réseau ad hoc formé' }
        3 { return 'déconnexion en cours' }
        4 { return 'déconnectée' }
        5 { return 'association en cours' }
        6 { return 'recherche de réseaux' }
        7 { return 'authentification en cours' }
        default { return 'inconnu' }
    }
}

function Format-WifiBooleen {
    param([int]$Valeur, [string]$Oui, [string]$Non)
    if ($Valeur -eq 1) { return $Oui }
    if ($Valeur -eq 0) { return $Non }
    return 'non lu'
}

function Get-WifiNomEconomie {
    param($Valeur)
    if ($null -eq $Valeur) { return 'inconnu' }
    $v = [int]$Valeur
    if ($v -lt 0) { return 'non lu' }
    if ($script:WifiNomsEconomie.ContainsKey($v)) { return ('{0} ({1})' -f $script:WifiNomsEconomie[$v], $v) }
    return ('valeur {0}' -f $v)
}

# Débit de la lecture temps réel : unité non documentée ; on retient l'interprétation (kbit/s ou Mbit/s) la plus
# proche de la vitesse de liaison donnée par Windows, sinon un seuil [déduction, à valider sur la console]
function Get-WifiDebitTempsReelMbps {
    param([double]$Brut, [double]$ReferenceMbps)
    if ($Brut -le 0) { return -1 }
    if ($ReferenceMbps -gt 0) {
        $ecartKbps = [Math]::Abs([Math]::Log(($Brut / 1000) / $ReferenceMbps))
        $ecartMbps = [Math]::Abs([Math]::Log($Brut / $ReferenceMbps))
        if ($ecartKbps -lt $ecartMbps) { return $Brut / 1000 }
        return $Brut
    }
    if ($Brut -ge 10000) { return $Brut / 1000 }
    return $Brut
}

# ---------- Chargement de l'onglet ----------
function Initialize-ResOnglet {
    $script:UI.TxtResGuideWifi.Text = $script:ResTexteGuideWifi
    $script:UI.TxtNuageGuide.Text = $script:NuageTexteGuide
    $script:UI.TxtNuageBetterXcloud.Text = $script:NuageTexteBetterXcloud
    $script:UI.TxtNuageDistance.Text = $script:NuageTexteDistance
    $script:UI.TxtResStation.Text = $script:ResTexteStation
    $script:UI.TxtWifiPilotes.Text = 'Pilotes non encore lus.' + [Environment]::NewLine + [Environment]::NewLine + $script:WifiTextePilotes
    Initialize-NuageTiers
    Update-WifiModeFlux
    Update-WifiAlimentation
    Update-WifiBandeChoix
    if ($script:WifiErreurCompilation) {
        Write-Journal ('Réseau : lecture native du Wi-Fi indisponible (compilation C#) : ' + $script:WifiErreurCompilation)
    }
    # Lecture lente (pilotes, propriétés avancées) dans une tâche de fond, dès que la voie est libre
    Add-TacheEnAttente { Start-WifiLecture }
}

# ---------- Wi-Fi : lecture et affichage ----------
function Start-WifiLecture {
    $lancee = [bool](Start-Tache -Nom 'Lecture du Wi-Fi' -Code '$Sync.Resultat = Get-WifiEtat' -ALaFin { Show-WifiEtat -Etat $Sync.Resultat })
    if ($lancee) { Set-ResVoyant -Controle $script:UI.TxtWifiVerdict -Texte 'Lecture en cours...' -Niveau 3 }
}

function Get-WifiInterfacePrincipale {
    param([hashtable]$Etat)
    $liste = @($Etat.Interfaces)
    $w = @($liste | Where-Object { $_.EtatInterface -eq 1 }) | Select-Object -First 1
    if (-not $w) { $w = $liste | Select-Object -First 1 }
    return $w
}

function Show-WifiEtat {
    param($Etat)
    if (-not $Etat) {
        Set-ResVoyant -Controle $script:UI.TxtWifiVerdict -Texte 'Lecture impossible : voir le journal.' -Niveau 3
        return
    }
    $script:WifiDernierEtat = $Etat
    $nl = [Environment]::NewLine
    $w = Get-WifiInterfacePrincipale -Etat $Etat
    $adapt = $null
    if ($w) { $adapt = @($Etat.Adaptateurs | Where-Object { $_.Guid -eq ([string]$w.Guid).ToLowerInvariant() }) | Select-Object -First 1 }
    if (-not $adapt) { $adapt = @($Etat.Adaptateurs | Where-Object { $_.Support -eq 9 }) | Select-Object -First 1 }
    $ethernet = @($Etat.Adaptateurs | Where-Object { ($_.Support -eq 14) -and $_.Connecte })
    $route = $Etat.Route
    $routeEthernet = $false
    if ($route -and ($route.Index -ge 0)) { $routeEthernet = (@($ethernet | Where-Object { $_.Index -eq $route.Index }).Count -gt 0) }

    $lignes = New-Object System.Collections.ArrayList
    $localisation = $false
    $bande = $null
    $qualite = -1
    $rssi = $null
    $connecte = $false
    $refMbps = 0
    if ($adapt -and ($adapt.Reception -gt 0)) { $refMbps = $adapt.Reception / 1000000 }

    if ($w) {
        $connecte = ($w.EtatInterface -eq 1)
        $nomWindows = ''
        if ($adapt) { $nomWindows = ' (nom Windows : « ' + $adapt.Nom + ' »)' }
        [void]$lignes.Add('Carte Wi-Fi : ' + $w.Description + $nomWindows)
        [void]$lignes.Add('État : ' + (Get-WifiTexteEtat $w.EtatInterface))
    } elseif ($adapt) {
        $connecte = [bool]$adapt.Connecte
        [void]$lignes.Add(('Carte Wi-Fi : {0} (nom Windows : « {1} »), {2}' -f $adapt.Description, $adapt.Nom, $(if ($connecte) { 'connectée' } else { 'non connectée' })))
    }

    if ($w -and $connecte) {
        # Réseau, norme et débits : connexion en cours (autorisation de localisation exigée depuis Windows 11 24H2)
        if ($w.CodeConnexion -eq 0) {
            [void]$lignes.Add(('Réseau : {0} (profil « {1} »)' -f $w.Ssid, $w.Profil))
        } elseif ($w.CodeConnexion -eq 5) {
            $localisation = $true
            [void]$lignes.Add('Réseau, norme et débits de la connexion : non lus. Windows exige l''autorisation de localisation : bouton « Paramètres de localisation » (Paramètres > Confidentialité et sécurité > Localisation), puis « Lire / actualiser ».')
        } else {
            [void]$lignes.Add('Réseau : non lu (' + (Get-WifiTexteCode $w.CodeConnexion) + ').')
        }
        # Bande : fréquence de la lecture temps réel, sinon canal et norme
        $frequence = -1
        if ($w.CodeTempsReel -eq 0) { $frequence = [long]$w.TempsReelFrequenceBrute }
        $phy = [int]$w.Phy
        if (($phy -le 0) -and ($w.CodeTempsReel -eq 0)) { $phy = [int]$w.TempsReelPhy }
        $canal = -1
        if ($w.CodeCanal -eq 0) { $canal = [long]$w.Canal }
        $bande = Get-WifiBande -FrequenceBrute $frequence -Canal $canal -Phy $phy
        if ($bande.Bande) {
            if ($bande.Source -eq 'fréquence') { [void]$lignes.Add(('Bande : {0} GHz (fréquence {1} MHz, lecture temps réel)' -f $bande.Bande, $bande.FrequenceMhz)) }
            else { [void]$lignes.Add(('Bande : {0} GHz (déduite du canal {1} et de la norme)' -f $bande.Bande, $canal)) }
        } elseif ($bande.Note) {
            [void]$lignes.Add('Bande : indéterminée (' + $bande.Note + ').')
        } else {
            [void]$lignes.Add(('Bande : non lue (lecture temps réel : {0} ; canal : {1}).' -f (Get-WifiTexteCode $w.CodeTempsReel), (Get-WifiTexteCode $w.CodeCanal)))
        }
        if ($canal -gt 0) { [void]$lignes.Add('Canal : ' + $canal) }
        $norme = Get-WifiNorme $phy
        if ($norme) { [void]$lignes.Add('Norme : ' + $norme) }
        # Signal : qualité 0-100 % (0 % = -100 dBm, 100 % = -50 dBm selon Microsoft) et RSSI
        if ($w.CodeConnexion -eq 0) { $qualite = [int]$w.QualiteSignal }
        elseif ($w.CodeTempsReel -eq 0) { $qualite = [int]$w.TempsReelQualite }
        if ($w.TempsReelRssiLu) { $rssi = [int]$w.TempsReelRssi } elseif ($w.CodeRssi -eq 0) { $rssi = [int]$w.Rssi }
        $texteSignal = 'Signal : '
        if ($qualite -ge 0) { $texteSignal += ('{0} % (environ {1:N0} dBm)' -f $qualite, (-100 + $qualite / 2.0)) } else { $texteSignal += 'qualité non lue' }
        if ($null -ne $rssi) { $texteSignal += ('; RSSI lu : {0} dBm' -f $rssi) }
        [void]$lignes.Add($texteSignal)
        # Débits de liaison
        if (($w.CodeConnexion -eq 0) -and ($w.DebitReceptionKbps -ge 0)) {
            [void]$lignes.Add(('Débits de liaison (API Wi-Fi) : réception {0:N0} Mbit/s, émission {1:N0} Mbit/s' -f ($w.DebitReceptionKbps / 1000), ($w.DebitEmissionKbps / 1000)))
        } elseif (($w.CodeTempsReel -eq 0) -and ($w.TempsReelReception -gt 0)) {
            $rx = Get-WifiDebitTempsReelMbps -Brut $w.TempsReelReception -ReferenceMbps $refMbps
            $tx = Get-WifiDebitTempsReelMbps -Brut $w.TempsReelEmission -ReferenceMbps $refMbps
            [void]$lignes.Add(('Débits de liaison (lecture temps réel, unité déduite, à valider) : réception {0:N0} Mbit/s, émission {1:N0} Mbit/s' -f $rx, $tx))
        }
        if ($w.TempsReelLargeurBrute -gt 0) { [void]$lignes.Add('Largeur de canal (valeur brute, unité non documentée) : ' + $w.TempsReelLargeurBrute) }
        [void]$lignes.Add(('Balayage en arrière-plan : {0} ; mode diffusion multimédia : {1} (relus par l''API)' -f (Format-WifiBooleen $w.BalayageActif 'actif' 'coupé'), (Format-WifiBooleen $w.ModeDiffusion 'actif' 'inactif')))
    }
    if ($adapt) {
        if ($adapt.Reception -gt 0) { [void]$lignes.Add(('Vitesse de liaison (carte réseau Windows) : réception {0:N0} Mbit/s, émission {1:N0} Mbit/s' -f ($adapt.Reception / 1000000), ($adapt.Emission / 1000000))) }
        $case = switch ([string]$adapt.CaseEconomie) {
            'Enabled'     { 'cochée' }
            'Disabled'    { 'décochée' }
            'Unsupported' { 'non proposée par le pilote' }
            default       { 'non lue (onglet souvent absent sur les appareils en veille moderne)' }
        }
        [void]$lignes.Add('Case « Autoriser l''ordinateur à éteindre ce périphérique » (lecture seule) : ' + $case)
    }
    if ($route -and $route.Passerelle) { [void]$lignes.Add(('Route par défaut : passerelle {0} via « {1} »' -f $route.Passerelle, $route.Interface)) }
    if ($ethernet.Count -gt 0) {
        $t = 'Ethernet connecté : ' + (($ethernet | ForEach-Object { $_.Nom }) -join ', ')
        if ($routeEthernet) { $t += ' ; la route par défaut passe par lui : priorité au câble.' } else { $t += ' ; la route par défaut ne passe pas par lui.' }
        [void]$lignes.Add($t)
    }
    if ($Etat.Geolocalisation -eq 'Disabled') { [void]$lignes.Add('Service de géolocalisation (lfsvc) désactivé : la lecture du Wi-Fi pourrait en souffrir (non documenté). Il n''est pas conseillé de le désactiver.') }
    if ($Etat.ApiCode -ne 0) {
        $raison = Get-WifiTexteCode $Etat.ApiCode
        if ($Etat.ApiCode -eq -2) { $raison += ' ' + $script:WifiErreurCompilation }
        [void]$lignes.Add('API Wi-Fi native : non disponible (' + $raison + ' ' + $Etat.ApiMessage + '). Repli : carte réseau Windows.')
    } elseif ($w) {
        [void]$lignes.Add(('Lecture du {0}. Codes de l''API : connexion en cours {1}, temps réel {2}, canal {3}, RSSI {4}.' -f $Etat.Date, $w.CodeConnexion, $w.CodeTempsReel, $w.CodeCanal, $w.CodeRssi))
    }
    if ($Etat.ErreurAdaptateurs) { [void]$lignes.Add('Cartes réseau non lues : ' + $Etat.ErreurAdaptateurs) }

    # Verdict
    $niveau = 3
    $verdict = ''
    if ($routeEthernet) {
        $niveau = 0; $verdict = 'Bon : Ethernet actif, la connexion passe par le câble.'
    } elseif ((-not $w) -and (-not $adapt)) {
        $verdict = 'Aucune carte Wi-Fi détectée sur cet appareil.'
    } elseif (-not $connecte) {
        $verdict = 'Wi-Fi non connecté.'
    } else {
        $signalFaible = ((($qualite -ge 0) -and ($qualite -lt $script:WifiSeuilsSignal.QualiteFaible)) -or (($qualite -lt 0) -and ($null -ne $rssi) -and ($rssi -lt $script:WifiSeuilsSignal.RssiFaible)))
        $texteQualite = 'non lu'
        if ($qualite -ge 0) { $texteQualite = [string]$qualite + ' %' } elseif ($null -ne $rssi) { $texteQualite = [string]$rssi + ' dBm' }
        if ($bande -and ($bande.Bande -eq '2,4')) {
            $niveau = 2; $verdict = 'À corriger : connexion en 2,4 GHz. Connectez la console au réseau 5 GHz ou 6 GHz de la box (guide dans « Optimiser le Wi-Fi »).'
        } elseif ($signalFaible) {
            $niveau = 1; $verdict = ('À voir : signal faible ({0}). Rapprochez-vous de la box ou du point d''accès principal.' -f $texteQualite)
        } elseif ($bande -and (@('5', '6') -contains $bande.Bande)) {
            $niveau = 0; $verdict = ('Bon : {0} GHz, signal {1}.' -f $bande.Bande, $texteQualite)
        } else {
            $niveau = 1; $verdict = 'À voir : bande non déterminée (détail ci-dessous).'
        }
    }
    if ($localisation) { $verdict += ' Certaines valeurs manquent : autorisation de localisation requise.' }
    Set-ResVoyant -Controle $script:UI.TxtWifiVerdict -Texte $verdict -Niveau $niveau
    $script:UI.TxtWifiDetails.Text = ($lignes -join $nl)
    Write-Journal ('Wi-Fi : ' + $verdict)

    # Liaison utilisée, rappelée dans l'onglet Lecture à distance (P4-13)
    if ($routeEthernet) { Set-ResVoyant -Controle $script:UI.TxtResEthernet -Texte 'Ethernet actif : la route par défaut passe par le câble (priorité au câble).' -Niveau 0 }
    elseif ($ethernet.Count -gt 0) { Set-ResVoyant -Controle $script:UI.TxtResEthernet -Texte 'Ethernet connecté, mais la route par défaut ne passe pas par lui : vérifiez la station d''accueil.' -Niveau 1 }
    else { Set-ResVoyant -Controle $script:UI.TxtResEthernet -Texte 'Aucune liaison Ethernet : connexion en Wi-Fi.' -Niveau 3 }

    # Pilotes MediaTek
    $p = New-Object System.Collections.ArrayList
    if (@($Etat.Pilotes).Count -gt 0) {
        foreach ($d in @($Etat.Pilotes)) { [void]$p.Add(('{0} ({1}) : version {2} du {3}' -f $d.Nom, $d.Classe, $d.Version, $d.Date)) }
    } else {
        if ($Etat.ErreurPilotes) { [void]$p.Add('Pilotes non lus : ' + $Etat.ErreurPilotes) } else { [void]$p.Add('Aucun pilote MediaTek trouvé (carte d''une autre marque, ou console non concernée).') }
        if ($adapt -and $adapt.Pilote) { [void]$p.Add(('Pilote de la carte Wi-Fi (Windows) : {0} {1} du {2}' -f $adapt.Fournisseur, $adapt.Pilote, $adapt.DatePilote)) }
    }
    $script:UI.TxtWifiPilotes.Text = ($p -join $nl) + $nl + $nl + $script:WifiTextePilotes

    Show-WifiProprietes -Etat $Etat
}

# Grille des propriétés avancées et repérage de la bande préférée par mot-clé de registre
function Show-WifiProprietes {
    param($Etat)
    $script:WifiProprieteBande = $null
    $items = foreach ($pr in @($Etat.Proprietes)) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $pr.Nom
        $item.Info = $pr.Valeur
        $item.Cle = $pr.MotCle
        $item.Description = (@($pr.Affichages) -join ' | ')
        if ($pr.MotCle -match $script:WifiMotifBande) {
            $item.Avis = 'Bande préférée : réglage guidé possible ci-dessous.'
            if (-not $script:WifiProprieteBande) { $script:WifiProprieteBande = $pr }
        } elseif ($pr.MotCle -match $script:WifiMotifItinerance) {
            $item.Avis = 'Itinérance : non modifiée (aucune valeur conseillée par MediaTek ou ASUS).'
        } elseif ($pr.MotCle -match $script:WifiMotifMimo) {
            $item.Avis = 'Économie d''énergie MIMO : non modifiée. MSI conseille « No SMPS » sur d''autres portables (2023), sans source MediaTek.'
        }
        $item
    }
    $script:UI.GrilleWifiProprietes.ItemsSource = @($items | Where-Object { $_ })
    Update-WifiBandeChoix
}

function Update-WifiBandeChoix {
    $combo = $script:UI.ComboWifiBande
    $combo.Items.Clear()
    $combo.IsEnabled = $false
    $script:UI.BtnWifiBandeAppliquer.IsEnabled = $false
    $sauvegarde = Read-WifiSauvegarde -Fichier $script:WifiFichierBande
    $script:UI.BtnWifiBandeRestaurer.IsEnabled = [bool]$sauvegarde
    $suite = ''
    if ($sauvegarde) { $suite = (' Valeur d''origine sauvegardée le {0} : « {1} ».' -f ([string]$sauvegarde.Date).Replace('T', ' '), [string]$sauvegarde.Affichage) }
    $p = $script:WifiProprieteBande
    if (-not $p) {
        if (-not $script:WifiDernierEtat) { $script:UI.TxtWifiBande.Text = 'Bande préférée : lisez d''abord l''état du Wi-Fi.' + $suite; return }
        if ($script:WifiDernierEtat.ErreurProprietes) { $script:UI.TxtWifiBande.Text = 'Propriétés avancées non lues : ' + $script:WifiDernierEtat.ErreurProprietes + $suite; return }
        $script:UI.TxtWifiBande.Text = 'Bande préférée : aucune propriété reconnue sur ce pilote (mot-clé de registre attendu, à valider sur la console). Rien n''est réglable ici : créez plutôt un réseau 5 ou 6 GHz distinct sur la box.' + $suite
        return
    }
    $affichages = @($p.Affichages)
    $valeurs = @($p.ValeursRegistre)
    if (($valeurs.Count -eq 0) -or ($valeurs.Count -ne $affichages.Count)) {
        $script:UI.TxtWifiBande.Text = ('Bande préférée trouvée (« {0} », mot-clé {1}) mais sans liste de valeurs : non réglable ici.' -f $p.Nom, $p.MotCle) + $suite
        return
    }
    for ($i = 0; $i -lt $valeurs.Count; $i++) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = [string]$affichages[$i]
        $ci.Tag = [string]$valeurs[$i]
        [void]$combo.Items.Add($ci)
        if (@($p.ValeurRegistre) -contains [string]$valeurs[$i]) { $combo.SelectedItem = $ci }
    }
    $combo.IsEnabled = $true
    $script:UI.BtnWifiBandeAppliquer.IsEnabled = $true
    $script:UI.TxtWifiBande.Text = ('Bande préférée trouvée : « {0} » (mot-clé {1}), valeur actuelle « {2} ». Choisissez la valeur qui mentionne 6 GHz si la box le propose, sinon 5 GHz.' -f $p.Nom, $p.MotCle, $p.Valeur) + $suite
}

function Set-WifiBandeChoisie {
    $p = $script:WifiProprieteBande
    $ci = $script:UI.ComboWifiBande.SelectedItem
    if ((-not $p) -or (-not $ci) -or (-not $script:WifiDernierEtat) -or (-not $script:WifiDernierEtat.NomWifi)) { Show-Message 'Lisez l''état du Wi-Fi puis choisissez une valeur dans la liste.'; return }
    if (@($p.ValeurRegistre) -contains [string]$ci.Tag) { Show-Message 'Cette valeur est déjà en place.'; return }
    $texte = "Régler « {0} » sur « {1} » ?`n`nLa carte Wi-Fi redémarre : coupure de quelques secondes (le mode flux, s'il est actif, s'arrête). La valeur d'origine (« {2} ») est sauvegardée dans {3} et peut être rétablie avec « Rétablir la valeur d'origine » ou « Tout rétablir ».`n`nAucune source MediaTek ne garantit l'effet : le pilote peut ignorer ce réglage (cas signalé en 2023)." -f $p.Nom, [string]$ci.Content, $p.Valeur, $script:WifiFichierBande
    if (-not (Confirm-Action $texte)) { return }
    Write-Journal ('Bande préférée : réglage demandé ({0} = {1}).' -f $p.MotCle, [string]$ci.Content)
    $entree = @{ Nom = $script:WifiDernierEtat.NomWifi; MotCle = $p.MotCle; Valeur = [string]$ci.Tag; Fichier = $script:WifiFichierBande }
    [void](Start-Tache -Nom 'Réglage de la bande préférée' -Entree $entree -Code 'try { Set-WifiBandePreferee -Nom $Entree.Nom -MotCle $Entree.MotCle -Valeur $Entree.Valeur -Fichier $Entree.Fichier } catch { Write-Log (''Bande préférée : échec du réglage : '' + $_.Exception.Message) }; Start-Sleep -Seconds 4; $Sync.Resultat = Get-WifiEtat' -ALaFin { Show-WifiEtat -Etat $Sync.Resultat; Update-WifiModeFlux })
}

# Rétablissement de la bande d'origine (bouton ou « Tout rétablir ») : en tâche de fond, dès que la voie est libre
function Restore-WifiBande {
    param([switch]$SansConfirmation)
    if (-not (Test-Path -LiteralPath $script:WifiFichierBande)) {
        if (-not $SansConfirmation) { Show-Message 'Aucune valeur d''origine sauvegardée : rien à rétablir.' }
        return
    }
    if (-not $SansConfirmation) {
        $s = Read-WifiSauvegarde -Fichier $script:WifiFichierBande
        if (-not (Confirm-Action ('Rétablir la bande préférée d''origine (« {0} ») ? La carte Wi-Fi redémarre : coupure de quelques secondes.' -f [string]$s.Affichage))) { return }
    }
    Add-TacheEnAttente {
        [void](Start-Tache -Nom 'Rétablissement de la bande préférée' -Entree @{ Fichier = $script:WifiFichierBande } -Code 'try { Restore-WifiBandePreferee -Fichier $Entree.Fichier } catch { Write-Log (''Bande préférée : rétablissement impossible : '' + $_.Exception.Message) }; Start-Sleep -Seconds 4; $Sync.Resultat = Get-WifiEtat' -ALaFin {
            if ($script:OngletsCharges.ContainsKey('OngletReseau')) { Show-WifiEtat -Etat $Sync.Resultat; Update-WifiModeFlux }
        })
    }
}

# ---------- Mode flux (P4-03) ----------
function Update-WifiModeFlux {
    $type = 'OptimiseurPC.WifiNatif' -as [type]
    if (-not $type) {
        Set-ResVoyant -Controle $script:UI.TxtWifiModeFlux -Texte ('Mode flux indisponible : lecture native du Wi-Fi non compilée. ' + $script:WifiErreurCompilation) -Niveau 3
        $script:UI.BtnWifiModeFluxActiver.IsEnabled = $false
        $script:UI.BtnWifiModeFluxDesactiver.IsEnabled = $false
        return
    }
    $actif = [bool]$type::ModeFluxActif
    $script:UI.BtnWifiModeFluxDesactiver.IsEnabled = $actif
    if ($actif) {
        $depuis = ''
        if ($script:WifiModeFluxDepuis) { $depuis = ' depuis ' + $script:WifiModeFluxDepuis.ToString('HH:mm') }
        # État relu : après une déconnexion, Windows a rétabli le balayage et coupé le mode diffusion
        $perdu = $false
        try {
            $relu = $type::Lire()
            if ($relu.Code -eq 0) {
                $w = @($relu.Interfaces | Where-Object { [string]$_.Guid -eq [string]$type::InterfaceModeFlux }) | Select-Object -First 1
                if ((-not $w) -or ($w.EtatInterface -ne 1) -or (($w.BalayageActif -eq 1) -and ($w.ModeDiffusion -eq 0))) { $perdu = $true }
            }
        } catch { }
        if ($perdu) {
            Set-ResVoyant -Controle $script:UI.TxtWifiModeFlux -Texte 'Mode flux : demandé, mais l''état relu montre que Windows l''a rétabli (déconnexion ou reconnexion du Wi-Fi). Cliquez sur « Activer le mode flux » pour le réappliquer.' -Niveau 1
        } else {
            Set-ResVoyant -Controle $script:UI.TxtWifiModeFlux -Texte ('Mode flux : actif{0}. Il le reste tant que l''Optimiseur est ouvert et que le Wi-Fi reste connecté ; Windows le rétablit seul à la déconnexion.' -f $depuis) -Niveau 0
        }
    } else {
        Set-ResVoyant -Controle $script:UI.TxtWifiModeFlux -Texte 'Mode flux : inactif.' -Niveau 3
    }
}

function Enable-WifiModeFlux {
    $type = 'OptimiseurPC.WifiNatif' -as [type]
    if (-not $type) { Show-Message ('Mode flux non disponible sur cet appareil (lecture native du Wi-Fi non compilée).' + [Environment]::NewLine + $script:WifiErreurCompilation) -Avertissement; return }
    $lecture = $type::Lire()
    if ($lecture.Code -ne 0) { Show-Message ('API Wi-Fi de Windows indisponible : {0}.' -f (Get-WifiTexteCode $lecture.Code)) -Avertissement; return }
    $cible = @($lecture.Interfaces | Where-Object { $_.EtatInterface -eq 1 }) | Select-Object -First 1
    if (-not $cible) { Show-Message 'Aucune connexion Wi-Fi active : le mode flux ne s''applique qu''à une connexion en cours.'; return }
    $texte = "Activer le mode flux sur « {0} » ?`n`n- balayage Wi-Fi en arrière-plan coupé ;`n- mode « diffusion multimédia » du pilote activé.`n`nRéglages temporaires : Windows les rétablit à la déconnexion du Wi-Fi ; l'Optimiseur les rétablit avec « Désactiver le mode flux », avec « Tout rétablir » et à sa fermeture. Gain non mesuré sur la console : comparez un test de connexion avant et après." -f $cible.Description
    if (-not (Confirm-Action $texte)) { return }
    # Sauvegarde : état relu avant l'activation, noté dans le journal (réglage temporaire, rien n'est écrit sur le disque)
    Write-Journal ('Mode flux : état avant activation sur « {0} » : balayage en arrière-plan {1}, mode diffusion {2}.' -f $cible.Description, (Format-WifiBooleen $cible.BalayageActif 'actif' 'coupé'), (Format-WifiBooleen $cible.ModeDiffusion 'actif' 'inactif'))
    if ($type::ModeFluxActif) { [void]$type::DesactiverModeFlux() }
    $r = $type::ActiverModeFlux([string]$cible.Guid)
    if ($r.CodeOuverture -ne 0) {
        Write-Journal ('Mode flux : ouverture de l''API Wi-Fi impossible ({0}) {1}' -f (Get-WifiTexteCode $r.CodeOuverture), $r.Message)
        Show-Message ('Le mode flux n''a pas pu être activé : {0}.' -f (Get-WifiTexteCode $r.CodeOuverture)) -Avertissement
        Update-WifiModeFlux
        return
    }
    Write-Journal ('Mode flux : balayage en arrière-plan coupé : {0} ; mode diffusion multimédia : {1}. {2}' -f (Get-WifiTexteCode $r.CodeBalayage), (Get-WifiTexteCode $r.CodeDiffusion), $r.Message)
    if ($type::ModeFluxActif) {
        $script:WifiModeFluxDepuis = Get-Date
        Write-Journal 'Mode flux actif pour la session. Retour : « Désactiver le mode flux », déconnexion du Wi-Fi ou fermeture de l''Optimiseur.'
        # Relecture de contrôle (l'état relu peut refléter l'ensemble des programmes clients : à valider sur la console)
        $verif = $type::Lire()
        $v = @($verif.Interfaces | Where-Object { $_.Guid -eq $cible.Guid }) | Select-Object -First 1
        if ($v) { Write-Journal ('Mode flux, relecture par l''API : balayage en arrière-plan {0}, mode diffusion {1} (à valider).' -f (Format-WifiBooleen $v.BalayageActif 'actif' 'coupé'), (Format-WifiBooleen $v.ModeDiffusion 'actif' 'inactif')) }
    } else {
        Show-Message ('Le pilote a refusé les deux réglages (balayage : {0} ; mode diffusion : {1}). Rien n''a été modifié.' -f (Get-WifiTexteCode $r.CodeBalayage), (Get-WifiTexteCode $r.CodeDiffusion)) -Avertissement
    }
    Update-WifiModeFlux
}

function Disable-WifiModeFlux {
    param([switch]$Silencieux)
    $type = 'OptimiseurPC.WifiNatif' -as [type]
    if (-not $type) { return }
    if (-not $type::ModeFluxActif) {
        if (-not $Silencieux) { Show-Message 'Le mode flux n''est pas actif.' }
        Update-WifiModeFlux
        return
    }
    $r = $type::DesactiverModeFlux()
    $texte = 'Mode flux désactivé : balayage en arrière-plan rétabli : {0} ; mode diffusion désactivé : {1}.' -f (Get-WifiTexteCode $r.CodeBalayage), (Get-WifiTexteCode $r.CodeDiffusion)
    if (($r.CodeBalayage -eq 5023) -or ($r.CodeDiffusion -eq 5023)) { $texte += ' Le Wi-Fi s''était déconnecté entre-temps : Windows avait déjà rétabli ces réglages.' }
    Write-Journal $texte
    $script:WifiModeFluxDepuis = $null
    Update-WifiModeFlux
}

# ---------- Économie d'énergie de la carte Wi-Fi sur secteur (P4-04) ----------
function Update-WifiAlimentation {
    $v = Get-WifiAlimentationValeurs -SousGroupe $script:WifiGuidSousGroupe -Reglage $script:WifiGuidEconomie
    $sauvegarde = Read-WifiSauvegarde -Fichier $script:WifiFichierAlimentation
    $script:UI.BtnWifiAlimRestaurer.IsEnabled = [bool]$sauvegarde
    if (($v.Code -ne 0) -or ($v.Secteur -lt 0)) {
        Set-ResVoyant -Controle $script:UI.TxtWifiAlimentation -Texte ('Réglage « Mode économie d''énergie » de la carte sans fil introuvable dans le mode d''alimentation actif ({0}) : non disponible sur cet appareil.' -f (Get-WifiTexteCode $v.Code)) -Niveau 3
        $script:UI.BtnWifiAlimAppliquer.IsEnabled = $false
        return
    }
    $script:UI.BtnWifiAlimAppliquer.IsEnabled = ($v.Secteur -ne 0)
    $texte = 'Sur secteur : {0} ; sur batterie : {1} (jamais modifié par l''Optimiseur).' -f (Get-WifiNomEconomie $v.Secteur), (Get-WifiNomEconomie $v.Batterie)
    if ($v.Source -eq 'powercfg') { $texte += ' Lecture de repli par powercfg.' }
    if ($sauvegarde) {
        $texte += (' Valeur d''origine sur secteur, sauvegardée le {0} : {1}.' -f ([string]$sauvegarde.Date).Replace('T', ' '), (Get-WifiNomEconomie $sauvegarde.Secteur))
        if ($v.Secteur -ne 0) { $texte += ' La valeur a changé depuis le réglage (changement de mode d''alimentation ou Armoury Crate ?).' }
    }
    $niveau = 1
    if ($v.Secteur -eq 0) { $niveau = 0 }
    Set-ResVoyant -Controle $script:UI.TxtWifiAlimentation -Texte $texte -Niveau $niveau
}

function Set-WifiAlimentationSecteur {
    $v = Get-WifiAlimentationValeurs -SousGroupe $script:WifiGuidSousGroupe -Reglage $script:WifiGuidEconomie
    if (($v.Code -ne 0) -or ($v.Secteur -lt 0)) { Show-Message 'Réglage introuvable dans le mode d''alimentation actif : non disponible sur cet appareil.' -Avertissement; return }
    if ($v.Secteur -eq 0) { Show-Message 'La carte Wi-Fi est déjà en performances maximales sur secteur : rien à faire.'; Update-WifiAlimentation; return }
    if ([string]$v.Schema -notmatch '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') { Show-Message 'Mode d''alimentation actif non identifié : sans lui, la valeur d''origine ne pourrait pas être rétablie. Rien n''a été modifié.' -Avertissement; return }
    # Une sauvegarde faite sur un autre mode d'alimentation ne permettrait pas de rétablir celui-ci : refus
    if (Test-Path -LiteralPath $script:WifiFichierAlimentation) {
        $existante = $null
        try { $existante = (Get-Content -LiteralPath $script:WifiFichierAlimentation -Raw -Encoding UTF8) | ConvertFrom-Json } catch { }
        if ($existante -and ([string]$existante.Schema -ine [string]$v.Schema)) {
            Show-Message 'Une valeur d''origine a été sauvegardée sur un autre mode d''alimentation Windows. Rétablissez d''abord la valeur d''origine (bouton « Rétablir la valeur d''origine » ou « Tout rétablir »), puis recommencez.' -Avertissement
            return
        }
    }
    $texte = "Régler la carte Wi-Fi sur « performances maximales » sur secteur ?`n`nValeur actuelle sur secteur : {0}. La valeur sur batterie ({1}) n'est pas modifiée.`nLa valeur d'origine est sauvegardée dans {2} et peut être rétablie avec « Rétablir la valeur d'origine » ou « Tout rétablir ».`n`nEffet attendu : latence possiblement plus régulière sur secteur, consommation un peu plus élevée ; gain non mesuré sur la console." -f (Get-WifiNomEconomie $v.Secteur), (Get-WifiNomEconomie $v.Batterie), $script:WifiFichierAlimentation
    if (-not (Confirm-Action $texte)) { return }
    # Sauvegarde AVANT l'écriture ; la première valeur d'origine est conservée (un second réglage ne l'écrase pas)
    if (-not (Test-Path -LiteralPath $script:WifiFichierAlimentation)) {
        New-ResDossier
        $sauvegarde = @{ Schema = $v.Schema; Secteur = $v.Secteur; Batterie = $v.Batterie; Date = (Get-Date).ToString('s') }
        [IO.File]::WriteAllText($script:WifiFichierAlimentation, ($sauvegarde | ConvertTo-Json -Depth 6), [Text.Encoding]::UTF8)
        Write-Journal ('Carte Wi-Fi : valeur d''origine sur secteur sauvegardée ({0}) dans {1}' -f (Get-WifiNomEconomie $v.Secteur), $script:WifiFichierAlimentation)
    }
    $sortie = & powercfg.exe /setacvalueindex SCHEME_CURRENT $script:WifiGuidSousGroupe $script:WifiGuidEconomie 0 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Journal ('Carte Wi-Fi : échec du réglage sur secteur (powercfg, code {0}) : {1}' -f $LASTEXITCODE, (($sortie | Out-String).Trim()))
        Show-Message 'Le réglage n''a pas pu être appliqué : voir le journal.' -Avertissement
        Update-WifiAlimentation
        return
    }
    $sortie = & powercfg.exe /setactive SCHEME_CURRENT 2>&1
    $apres = Get-WifiAlimentationValeurs -SousGroupe $script:WifiGuidSousGroupe -Reglage $script:WifiGuidEconomie
    Write-Journal ('Carte Wi-Fi : sur secteur, {0} (relu) ; sur batterie, {1} (inchangé). Retour : « Rétablir la valeur d''origine » ou « Tout rétablir ».' -f (Get-WifiNomEconomie $apres.Secteur), (Get-WifiNomEconomie $apres.Batterie))
    Update-WifiAlimentation
}

function Restore-WifiAlimentation {
    param([switch]$SansConfirmation)
    $s = Read-WifiSauvegarde -Fichier $script:WifiFichierAlimentation
    if (-not $s) {
        if (-not $SansConfirmation) { Show-Message 'Aucune valeur d''origine sauvegardée : rien à rétablir.' }
        return
    }
    $schema = [string]$s.Schema
    $valeur = -1
    try { $valeur = [int]$s.Secteur } catch { }
    # Contrôle de la sauvegarde avant de la transmettre à powercfg (GUID et valeur 0 à 3 uniquement)
    if (($schema -notmatch '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') -or ($valeur -lt 0) -or ($valeur -gt 3)) {
        Write-Journal ('Carte Wi-Fi : sauvegarde illisible, rien n''a été modifié : ' + $script:WifiFichierAlimentation)
        if (-not $SansConfirmation) { Show-Message 'Sauvegarde illisible : rien n''a été modifié (voir le journal).' -Avertissement }
        return
    }
    if (-not $SansConfirmation) {
        if (-not (Confirm-Action ('Rétablir la valeur d''origine de la carte Wi-Fi sur secteur ({0}) ?' -f (Get-WifiNomEconomie $valeur)))) { return }
    }
    $sortie = & powercfg.exe /setacvalueindex $schema $script:WifiGuidSousGroupe $script:WifiGuidEconomie $valeur 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Journal ('Carte Wi-Fi : rétablissement impossible (powercfg, code {0}) : {1}. La sauvegarde est conservée.' -f $LASTEXITCODE, (($sortie | Out-String).Trim()))
        if (-not $SansConfirmation) { Show-Message 'Rétablissement impossible : voir le journal. La sauvegarde est conservée.' -Avertissement }
        return
    }
    $sortie = & powercfg.exe /setactive SCHEME_CURRENT 2>&1
    Remove-Item -LiteralPath $script:WifiFichierAlimentation -Force -ErrorAction SilentlyContinue
    Write-Journal ('Carte Wi-Fi : valeur d''origine rétablie sur secteur ({0}).' -f (Get-WifiNomEconomie $valeur))
    Update-WifiAlimentation
}

# ---------- Test de connexion (P4-02) ----------
function Start-ResTest {
    $Sync.ResArretTest = $false
    $entree = @{ Duree = $script:ResTestDureeS; Periode = $script:ResTestPeriodeMs; Delai = $script:ResTestDelaiMaxMs; Cibles = $script:ResCiblesInternet; Seuils = $script:ResSeuils }
    $lance = [bool](Start-Tache -Nom $script:ResNomTacheTest -Entree $entree -Code '$Sync.Resultat = Measure-ResConnexion -DureeSecondes $Entree.Duree -PeriodeMs $Entree.Periode -DelaiMaxMs $Entree.Delai -CiblesInternet $Entree.Cibles -Seuils $Entree.Seuils' -ALaFin { Show-ResTest -Resultat $Sync.Resultat })
    if ($lance) { Set-ResVoyant -Controle $script:UI.TxtResVerdict -Texte ('Test en cours ({0} s) : gardez la console immobile, dans les conditions de jeu.' -f $script:ResTestDureeS) -Niveau 3 }
}

function Stop-ResTest {
    if ($script:Tache -and ($script:Tache.Nom -eq $script:ResNomTacheTest)) {
        $Sync.ResArretTest = $true
        Write-Journal 'Test de connexion : arrêt demandé (résultat partiel affiché).'
    } else {
        Show-Message 'Aucun test de connexion en cours.'
    }
}

function Show-ResTest {
    param($Resultat)
    if (-not $Resultat) { Set-ResVoyant -Controle $script:UI.TxtResVerdict -Texte 'Test sans résultat : voir le journal.' -Niveau 3; return }
    $nl = [Environment]::NewLine
    $texte = (@($Resultat.Lignes) -join $nl)
    # Résultat courant, puis les trois tests précédents de la séance (comparaison avant / après un réglage)
    $affiche = $texte
    if ($script:ResTestsPrecedents.Count -gt 0) {
        $affiche += $nl + $nl + '----- Tests précédents (comparaison avant / après) -----'
        foreach ($ancien in $script:ResTestsPrecedents) { $affiche += $nl + $nl + $ancien }
    }
    $script:UI.TxtResResultat.Text = $affiche
    $script:ResTestsPrecedents.Insert(0, $texte)
    while ($script:ResTestsPrecedents.Count -gt 3) { $script:ResTestsPrecedents.RemoveAt(3) }
    $libelles = @('Bon : aucun seuil indicatif dépassé.', 'À voir : un ou plusieurs repères dépassés (détail ci-dessous).', 'À corriger : pertes ou absence de réponse (détail ci-dessous).')
    $niveau = [int]$Resultat.Niveau
    if (($niveau -lt 0) -or ($niveau -gt 2)) { $niveau = 1 }
    $verdict = $libelles[$niveau]
    if ($Resultat.Interrompu) { $verdict += ' Test interrompu avant la fin.' }
    Set-ResVoyant -Controle $script:UI.TxtResVerdict -Texte $verdict -Niveau $niveau
    try {
        New-ResDossier
        [IO.File]::AppendAllText($script:ResFichierTests, $texte + $nl + $nl, [Text.Encoding]::UTF8)
    } catch { Write-Journal ('Historique des tests non enregistré : ' + $_.Exception.Message) }
}

# ---------- Avant une session de streaming (P4-11) ----------
function Start-ResAvantSession {
    $lance = [bool](Start-Tache -Nom 'Contrôle du trafic de fond' -Entree @{ Duree = $script:ResDureeTraficS } -Code '$Sync.Resultat = Get-ResTraficFond -DureeSecondes $Entree.Duree' -ALaFin { Show-ResAvantSession -Resultat $Sync.Resultat })
    if ($lance) { Set-ResVoyant -Controle $script:UI.TxtResAvantVerdict -Texte 'Contrôle en cours (quelques secondes)...' -Niveau 3 }
}

# Jeux détectés par le module Jeux dont une mise à jour est en attente (clé MajEnAttente, si elle existe)
function Get-ResJeuxMajEnAttente {
    $noms = @()
    foreach ($j in @($script:JeuxDetectes)) {
        if ($null -eq $j) { continue }
        $maj = $null
        try { $maj = $j.MajEnAttente } catch { }
        if ($maj -eq $true) { $noms += ('{0} ({1})' -f $j.Nom, $j.Plateforme) }
    }
    return $noms
}

function Show-ResAvantSession {
    param($Resultat)
    if (-not $Resultat) { Set-ResVoyant -Controle $script:UI.TxtResAvantVerdict -Texte 'Contrôle sans résultat : voir le journal.' -Niveau 3; return }
    $nl = [Environment]::NewLine
    $niveau = 0
    $l = New-Object System.Collections.ArrayList
    [void]$l.Add(('Contrôle du {0:dd/MM/yyyy HH:mm} (lecture seule : rien n''a été arrêté)' -f (Get-Date)))
    [void]$l.Add('')
    # 1. Windows Update et Microsoft Store
    if ($null -eq $Resultat.Do) { [void]$l.Add('Windows Update et Microsoft Store (optimisation de la distribution) : non lus (' + $Resultat.DoErreur + ').') }
    elseif ($Resultat.Do -gt 0) { $niveau = 1; [void]$l.Add('À voir - Windows Update ou Microsoft Store : ' + $Resultat.DoDetail + '. Mettez Windows Update en pause (bouton « Windows Update ») ; dans l''application Xbox ou le Store, suspendez les téléchargements.') }
    else { [void]$l.Add('Windows Update et Microsoft Store : aucun téléchargement en cours (statut à valider sur la console).') }
    # 2. BITS
    if ($null -eq $Resultat.Bits) { [void]$l.Add('Transferts en arrière-plan (BITS) : non lus (' + $Resultat.BitsErreur + ').') }
    elseif ($Resultat.Bits -gt 0) { $niveau = 1; [void]$l.Add(('À voir - transferts en arrière-plan (BITS) en cours : {0} ({1}).' -f $Resultat.Bits, $Resultat.BitsDetail)) }
    else { [void]$l.Add('Transferts en arrière-plan (BITS) : aucun en cours.') }
    # 3. Mises à jour de jeux en attente (module Jeux)
    $majs = @(Get-ResJeuxMajEnAttente)
    if (@($script:JeuxDetectes).Count -eq 0) { [void]$l.Add('Mises à jour de jeux : jeux non encore détectés (onglet Jeux) : non vérifiées.') }
    elseif ($majs.Count -gt 0) {
        $niveau = 1
        $liste = (@($majs | Select-Object -First 8) -join ', ')
        if ($majs.Count -gt 8) { $liste += ', ...' }
        [void]$l.Add(('À voir - {0} jeu(x) avec une mise à jour en attente : {1}. Si Steam est ouvert, il peut la télécharger pendant la session : mettez ses téléchargements en pause (bouton « Téléchargements Steam »).' -f $majs.Count, $liste))
    } else { [void]$l.Add('Mises à jour de jeux : aucune en attente parmi les jeux détectés.') }
    # 4. Trafic reçu
    if ($null -eq $Resultat.Mbps) { [void]$l.Add('Trafic reçu : non mesuré (' + $Resultat.TraficErreur + ').') }
    elseif ($Resultat.Mbps -ge $script:ResSeuilTraficMbps) { $niveau = 1; [void]$l.Add(('À voir - {0:N1} Mbit/s reçus en moyenne pendant {1} s alors qu''aucun flux n''est lancé : un téléchargement est probablement actif (repère indicatif : {2} Mbit/s).' -f $Resultat.Mbps, $Resultat.DureeS, $script:ResSeuilTraficMbps)) }
    else { [void]$l.Add(('Trafic reçu : {0:N1} Mbit/s en moyenne pendant {1} s : trafic de fond faible.' -f $Resultat.Mbps, $Resultat.DureeS)) }
    # 5. Lanceurs ouverts
    if (@($Resultat.Lanceurs).Count -gt 0) { [void]$l.Add('Lanceurs ouverts : ' + (@($Resultat.Lanceurs) -join ', ') + '. Un lanceur ouvert peut démarrer une mise à jour : fermez ceux dont vous n''avez pas besoin.') }
    else { [void]$l.Add('Lanceurs ouverts : aucun parmi ceux reconnus.') }
    [void]$l.Add('')
    [void]$l.Add('À faire aussi :')
    [void]$l.Add('- Application Xbox : ses téléchargements de jeux passent en principe par l''optimisation de la distribution (ligne 1, à valider) ; vérifiez sa file de téléchargements.')
    [void]$l.Add('- Console Xbox : suspendez ses téléchargements (une option Insider permet de les poursuivre pendant un flux).')
    [void]$l.Add('- Puis « Préparer une session de jeu » et un test de connexion (onglet Test de connexion).')
    $script:UI.TxtResAvantSession.Text = ($l -join $nl)
    if ($niveau -eq 0) { Set-ResVoyant -Controle $script:UI.TxtResAvantVerdict -Texte 'Bon : aucun trafic de fond notable détecté.' -Niveau 0 }
    else { Set-ResVoyant -Controle $script:UI.TxtResAvantVerdict -Texte 'À voir : du trafic de fond peut gêner le flux (détail ci-dessous).' -Niveau 1 }
    Write-Journal ('Avant une session de streaming : ' + $script:UI.TxtResAvantVerdict.Text)
}

function Open-ResTelechargementsSteam {
    if (-not (Test-Path -LiteralPath 'Registry::HKEY_CLASSES_ROOT\steam')) { Show-Message 'Steam ne semble pas installé sur ce PC.'; return }
    Open-ResLien -Adresse 'steam://open/downloads'
}

# ---------- Jeu en nuage et lecture à distance (P4-08, P4-09, P4-10) ----------
function Initialize-NuageTiers {
    $items = foreach ($t in $script:NuageTiers) {
        $item = New-Object OptimiseurPC.Item
        $item.Nom = $t.Nom
        $item.Description = $t.Forme
        $item.Etat = $t.Maintenance
        $item.Info = $t.Apport
        $item.Source = $t.Risques
        $item.Avis = $t.Avis
        $item.Chemin = [string]$script:ResLiens[$t.Lien]
        $item
    }
    $script:UI.GrilleNuageTiers.ItemsSource = @($items)
}

# Ouvre l'application Xbox pour PC par son identifiant de paquet (aucune élévation : application empaquetée)
function Start-NuageAppXbox {
    $paquet = $null
    try { $paquet = @(Get-AppxPackage -Name $script:NuagePaquetXbox -ErrorAction Stop) | Select-Object -First 1 } catch { }
    if (-not $paquet) { try { $paquet = @(Get-AppxPackage -AllUsers -Name $script:NuagePaquetXbox -ErrorAction Stop) | Select-Object -First 1 } catch { } }
    if (-not $paquet) { Show-Message 'Application Xbox introuvable : ouvrez-la depuis le menu Démarrer, ou installez-la depuis le Microsoft Store.'; return }
    $id = 'App'
    try {
        $manifeste = Get-AppxPackageManifest -Package $paquet.PackageFullName -ErrorAction Stop
        $app = @($manifeste.Package.Applications.Application) | Select-Object -First 1
        if ($app -and $app.Id) { $id = [string]$app.Id }
    } catch { }
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('shell:AppsFolder\{0}!{1}' -f $paquet.PackageFamilyName, $id)
    Write-Journal ('Application Xbox ouverte ({0}!{1}).' -f $paquet.PackageFamilyName, $id)
}

# Empreinte SHA-256 d'un fichier téléchargé, à comparer à celle publiée par le projet (lecture seule)
function Get-NuageEmpreinte {
    $dialogue = New-Object Microsoft.Win32.OpenFileDialog
    $dialogue.Title = 'Fichier téléchargé à vérifier'
    $dialogue.Filter = 'Installeurs et archives (*.exe;*.msi;*.msix;*.zip)|*.exe;*.msi;*.msix;*.zip|Tous les fichiers (*.*)|*.*'
    if (-not $dialogue.ShowDialog($script:Fenetre)) { return }
    $h = Get-FileHash -LiteralPath $dialogue.FileName -Algorithm SHA256 -ErrorAction Stop
    Write-Journal ('Empreinte SHA-256 de {0} : {1}' -f $dialogue.FileName, $h.Hash)
    try { Set-PressePapiers $h.Hash } catch { }
    Show-Message ("Empreinte SHA-256 de :`n{0}`n`n{1}`n`n(copiée dans le presse-papiers et notée dans le journal)`n`nComparez-la à celle publiée sur la page des versions du projet. Si elles diffèrent, n'installez pas le fichier." -f $dialogue.FileName, $h.Hash)
}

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

# ===== module jeux : handlers =====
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
# ===== module console : handlers =====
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
# ===== module mesure : handlers =====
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
# ===== module reseau : handlers =====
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
