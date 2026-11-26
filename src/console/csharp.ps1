# ----- Module console : état du mode Xbox (API Windows documentée, appelée par P/Invoke) -----
# Fonction IsGamingFullScreenExperienceActive, ensemble d'API api-ms-win-gaming-experience-l1-1-0 (documentation
# développeur Xbox, « Handheld launchers »). Signature non publiée : l'exemple officiel l'appelle sans argument et
# teste le résultat comme un booléen. Pour rester sûr si la fonction attendait un pointeur de sortie, elle reçoit un
# tampon de 8 octets (argument ignoré sur x64 si elle n'en prend pas). API absente : chargement dynamique.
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
try {
    if (-not ('OptimiseurPC.XbmEtat' -as [type])) { Add-Type -TypeDefinition $CodeCSharpXbm -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch {
    $script:XbmErreurCSharp = $_.Exception.Message
}

# ----- Module console : alimentation (lecture seule, API powrprof documentées) -----
# PowerGetActiveScheme, PowerReadACValueIndex, PowerReadDCValueIndex : lecture du réglage par GUID, sans texte traduit.
# GetPwrCapabilities : octets 6 (SystemS4, veille prolongée), 8 (HiberFilePresent), 20 (AoAc, veille moderne),
# d'après la structure SYSTEM_POWER_CAPABILITIES de la documentation Microsoft (consultée le 26/11/2026).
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
try {
    if (-not ('OptimiseurPC.VeiAlimentation' -as [type])) { Add-Type -TypeDefinition $CodeCSharpVei -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch {
    $script:VeiErreurCSharp = $_.Exception.Message
}
