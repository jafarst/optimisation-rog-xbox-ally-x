# ---------- Module Réseau : types C# (API Wi-Fi native wlanapi.dll, lecture du plan d'alimentation powrprof.dll) ----------
# Toute fonction qui les utilise teste d'abord la présence du type ('OptimiseurPC.WifiNatif' -as [type]).
# Un échec de compilation n'empêche pas l'application de démarrer : il est noté dans $script:WifiErreurCompilation.
# Structures lues par décalages après copie dans un tableau géré (aucune structure marshalée) ; décalages
# calculés pour un alignement sur 4 octets (aucun membre de 8 octets) : voir NOTES.md.
# Opcodes : ordre de l'énumération WLAN_INTF_OPCODE (Microsoft Learn, consulté le 26/11/2026).
$script:WifiErreurCompilation = ''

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

# Compilation protégée : en cas d'échec, l'application démarre et les fonctions Wi-Fi natives affichent « non disponible »
try {
    if (-not ('OptimiseurPC.WifiNatif' -as [type])) { Add-Type -TypeDefinition $CodeCSharpWifi -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch { $script:WifiErreurCompilation = $_.Exception.Message }
