# ---------- Module Mesure : types C# (lecture des capteurs ASUS, test de débit, essai du mode Xbox) ----------
# Trois blocs indépendants : l'échec de compilation de l'un n'empêche ni les autres ni le démarrage de l'application.
# Toute fonction qui les utilise teste d'abord la présence du type ('OptimiseurPC.AsusAcpi' -as [type]).
# Les erreurs de compilation sont gardées ici (le fichier globales.ps1 est inséré après celui-ci).
$script:MesErreursCompilation = @()

# Lecture seule des capteurs ASUS par le périphérique \\.\ATKACPI. Protocole décrit par le projet libre G-Helper
# (fichier AsusACPI.cs, consulté le 26/11/2026) ; code écrit pour l'Optimiseur, sans reprise du code de G-Helper.
# Seule la méthode de lecture DSTS est envoyée : la méthode d'écriture (DEVS) n'est volontairement PAS implémentée.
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

# Test de débit séquentiel : fichier écrit puis relu sans cache système (FILE_FLAG_NO_BUFFERING), tampon aligné
# sur la page mémoire (VirtualAlloc), blocs de 4 Mio. Le fichier est supprimé par l'appelant (bloc finally).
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

# Essai n° 6 du relevé : la fonction du mode Xbox est lue par le module Console (Get-XbmEtatBrut), avec son
# témoin de sécurité ; aucun type propre au module Mesure n'est nécessaire.

# Compilation protégée : en cas d'échec, l'application démarre et la fonction concernée affiche « non disponible »
try {
    if (-not ('OptimiseurPC.AsusAcpi' -as [type])) { Add-Type -TypeDefinition $CodeCSharpAsus -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch { $script:MesErreursCompilation += @('capteurs ASUS : ' + $_.Exception.Message) }
try {
    if (-not ('OptimiseurPC.StoDebit' -as [type])) { Add-Type -TypeDefinition $CodeCSharpStoDebit -Language CSharp -IgnoreWarnings -ErrorAction Stop }
} catch { $script:MesErreursCompilation += @('test de débit : ' + $_.Exception.Message) }
